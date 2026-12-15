import test from 'node:test';
import assert from 'node:assert/strict';
import {randomUUID} from 'node:crypto';
import {readReviewMatrix,validateReview,reviewHeader,catalogueGaps,reviewExport,type ReviewDirectory,type ReviewItem} from '../../lib/hft/planning/bom-review.ts';
import {largePlanningRequest} from '../../lib/hft/planning/bom-limits.ts';
import {parsePhase1Command} from '../../lib/hft/live/phase1-direct-contract.ts';
import {directWorkbookExport,readDirectImportMatrix} from '../../lib/hft/masters/p3-xlsx-transfer.ts';

const scope={hostEntity:'COMPANY',hostSite:'SITE',hostWarehouse:'WAREHOUSE'};
const id=randomUUID(),models=[{modelId:id,name:'Model',variant:'One'}];
const item:ReviewItem={itemCode:'PART-1',versionCode:'V1',description:'Test component',tracking:'BATCH',uom:'Nos'};
const dir:ReviewDirectory={items:[item],models,revisions:[]};
const header=()=>{const h=Array<string>(32).fill('');h.splice(0,11,...reviewHeader);h[31]='Verify before use';return h;};
function part(code='PART-1',qty='1',decision='Keep'){
 const r=Array<string>(32).fill('');r[0]='Test component';r[1]=code;r[3]='Nos';r[4]=qty;r[10]=decision;return r;
}
const file=(...rows:string[][])=>readReviewMatrix([[],header(),...rows]);
test('HF173 · preserves source cells, exact quantities, exclusions and all-or-none drafts',()=>{
 const first=part('PART-1','1.250000'),second=part('PART-2','TBD','Review');
 const sheet=file(first,[],second,part('PART-3','4','Exclude'));
 const v=validateReview(sheet,dir,0,id);
 assert.equal(v.excluded,1);assert.equal(v.blocked,1);assert.deepEqual(v.lines,[]);
 assert.equal(v.rows[1].cell,'E5');assert.match(v.rows[1].issues.join(' '),/K5.*active catalogue.*E5/);
 assert.equal(validateReview(file(first),dir,0,'').ready,false);
 assert.equal(validateReview(file(first),dir,0,id).lines[0].quantity,'1.25');
 assert.equal(validateReview(file(first),dir,1,id).ready,false);
 assert.equal(validateReview(file(part('PART-1','','Keep')),dir,1,id).blocked,1);
 assert.equal(validateReview(file(part(),part('PART-1','1','Exclude')),dir,0,id).ready,true);
});
test('HF173 · rejects unit guessing, shared identities across models, unchecked notes and invalid quantities',()=>{
 const v=(r:string[])=>validateReview(file(r),dir,0,id);
 for(const q of ['0','1e2','-2','0.0000001','9999999999999999','TBD',' 1','  '])assert.equal(v(part('PART-1',q)).ready,false,q);
 for(const [col,val] of [[0,''],[1,'PART-1 '],[3,'nos'],[3,'Pcs'],[10,'Pending'],[31,'Check design']] as const){
  const r=part();r[col]=val;assert.equal(v(r).ready,false);
 }
 const second=part('PART-1','');second[5]='1';
 const repeated=validateReview(file(part(),second),dir,0,id);
 assert.equal(repeated.rows.length,1);assert.match(repeated.rows[0].issues[0],/row 4/);
 assert.equal(validateReview(file(part('PART-1','1.5')),{...dir,items:[{...item,tracking:'BATCH_SERIAL'}]},0,id).ready,false);
});
test('HF173 · requires an explicit active version and applicable child revision',()=>{
 const child=randomUUID();
 const d:ReviewDirectory={...dir,items:[item,{...item,versionCode:'V2'}],revisions:[{subjectKind:'SFG',revisionId:child,bomId:randomUUID(),revision:1,latest:true,active:true,modelIds:[id],itemCode:item.itemCode,versionCode:'V1',droneModelId:null}]};
 const sheet=file(part());
 assert.equal(validateReview(sheet,d,0,id).ready,false);
 assert.equal(validateReview(sheet,d,0,id,{3:{version:'V1'}}).ready,false);
 const choices={3:{version:'V1',child}};
 assert.equal(validateReview(sheet,d,0,id,choices).lines[0].childRevisionId,child);
 d.revisions[0].modelIds=[randomUUID()];
 assert.equal(validateReview(sheet,d,0,id,choices).ready,false);
 assert.equal(validateReview(sheet,d,0,id,{3:{version:'V2'}}).lines[0].childRevisionId,null);
});
test('HF173 · code gap report retains every variant and exports as literal Excel text',async()=>{
 const a=part('PART-2'),b=part('PART-2');a[0]='=1+2';b[2]='Large';b[13]='77, 98';
 const sheet=file(a,b,part('PART-3','1','Exclude'),part());
 const gaps=catalogueGaps(sheet,dir);
 assert.equal(gaps.count,1);assert.equal(gaps.rows.length,2);
 assert.equal(gaps.rows[1][7],'77, 98');assert.equal(gaps.rows[1][8],'3');
 const report=reviewExport(sheet,validateReview(sheet,dir,0,id),0);
 assert.equal(report.rows[0][2],'E3');
 assert.equal((await readDirectImportMatrix(directWorkbookExport(gaps.headers,gaps.rows)))[1][2],'=1+2');
});
test('HF173 · large sheets and requests stay bounded without changing unrelated actions',()=>{
 const rows=Array.from({length:200},(_,i)=>part('PART-'+i));
 const items=rows.map(r=>({...item,itemCode:r[1]})),codes=items.map(i=>i.itemCode);
 const v=validateReview(file(...rows),{...dir,items},0,id);
 assert.equal(v.lines.length,200);
 assert.throws(()=>file(...rows,part()));assert.throws(()=>readReviewMatrix([[],['wrong'],part()]));
 const h=header();h[5]=h[4];assert.throws(()=>readReviewMatrix([[],h,part()]));
 const read={...scope,action:'PLAN_DIRECTORY',query:'',codes:JSON.stringify(codes)};
 assert.equal(parsePhase1Command(read).codes,read.codes);
 for(const x of [{...read,query:'AAA'},{...read,codes:'["AA","AA"]'},{...read,codes:JSON.stringify([...codes,'AA'])},{...read,codes:'["part with spaces"]'}])assert.throws(()=>parsePhase1Command(x));
 const command={...scope,action:'BOM_CREATE',kind:'PLANNING',requestId:randomUUID(),code:'BOM',expectedVersion:'0'};
 const make=(lines:typeof v.lines)=>({...command,payload:JSON.stringify({subjectKind:'DRONE',droneModelId:id,priorRevisionId:null,itemCode:null,versionCode:null,modelIds:[id],lines})});
 assert.equal(JSON.parse(parsePhase1Command(make(v.lines)).payload).lines.length,200);
 assert.throws(()=>parsePhase1Command(make([...v.lines,v.lines[0]])));
 assert.ok(largePlanningRequest(command.action)&&largePlanningRequest('BOM_REVISE')&&largePlanningRequest(read.action,read.codes));
 for(const act of ['BOM_ACTIVATE','DRONE_CREATE','CREATE','PLAN_DIRECTORY','DISPATCH_DRAFT_SAVE'])assert.equal(largePlanningRequest(act),false);
});
