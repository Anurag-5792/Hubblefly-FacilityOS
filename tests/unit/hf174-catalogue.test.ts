import test from 'node:test';
import assert from 'node:assert/strict';
import {readReviewMatrix,reviewHeader,validateReview,catalogueGaps} from '../../lib/hft/planning/bom-review.ts';
import {readCatalogue,compareCatalogue,matchesCatalogueSearch,type DirectoryItem} from '../../lib/hft/planning/catalogue-match.ts';
import {emptySpecifications} from '../../lib/hft/masters/item-specification.ts';

function source(name:string,fields:Record<number,string>={}){
 const row=Array<string>(32).fill('');
 row[0]=name;row[1]='PROPOSED';row[3]='Nos';row[4]='1';row[10]='Keep';
 return Object.assign(row,fields);
}
function file(...rows:string[][]){
 const header=Array<string>(32).fill('');header.splice(0,11,...reviewHeader);header[31]='Verify before use';
 return readReviewMatrix([[],header,...rows]);
}
const stock=(code:string,description:string,extra:Partial<DirectoryItem>={}):DirectoryItem=>({code,description,tracking:'NONE',uom:'Nos',active:true,versions:[{version_code:'V1',state:'ACTIVE'}],...extra});
const esc=stock('ESC-A','T-Motor AIR ESC 40 A',{specification:{...emptySpecifications(),componentType:'ESC',make:'T-Motor',model:'Air 40A',ratings:[{parameter:'Current',value:'40',unit:'A'},{parameter:'Peak current',value:'60',unit:'A'}]}});
test('HF174 · suggest active codes only, retain source cells and keep draft blocked',()=>{
 const sheet=file(source('Electronic Speed Controller (ESC)',{2:'40 amphere',16:'T Motor',26:'40',27:'60'}),source('ESC',{1:'ANOTHER'}));
 const comparisons=compareCatalogue(sheet,[esc,{...esc,code:'OLD',active:false},{...esc,code:'PCS',uom:'Pcs'},{...esc,code:'HOLD',versions:[]}],new Set());
 const dir={items:[],revisions:[],comparisons,models:[{modelId:'m',name:'Drone',variant:'Alpha'}]};
 const r=validateReview(sheet,dir,0,'m');
 assert.deepEqual(r.lines,[]);assert.equal(r.ready,false);assert.equal(r.rows[0].code,'PROPOSED');
 assert.deepEqual(r.rows[0].suggestions.map(s=>s.code),['ESC-A']);
 assert.match(r.rows[0].suggestions[0].verify,/row 4/);
 const gaps=catalogueGaps(sheet,dir);assert.equal(gaps.rows[0][13],'ESC-A');
 assert.match(gaps.rows[0][14],/Air 40A/);assert.equal(gaps.rows[0][0],'3');
 assert.ok(matchesCatalogueSearch('t motor 40A ESC',esc.description!));
 assert.equal(matchesCatalogueSearch('4A ESC',esc.description!),false);
});
test('HF174 · conflicting make, model, continuous and peak ratings cannot quietly match',()=>{
 for(const fields of [{16:'Different'},{17:'Air 20A'},{26:'60'},{27:'40'},{26:'4.0'}] as Record<number,string>[]){
  const sheet=file(source('ESC',{1:'ESC-A',...fields}));
  const comparisons=compareCatalogue(sheet,[esc],new Set(['ESC-A']));
  const report=validateReview(sheet,{items:[{itemCode:'ESC-A',versionCode:'V1',description:'ESC',tracking:'NONE',uom:'Nos'}],models:[{modelId:'m',name:'Test',variant:'Trial'}],revisions:[],comparisons},0,'m');
  assert.equal(report.ready,false);assert.match(report.rows[0].issues.join(' '),/variant/);
 }
});
test('HF174 · preserve battery units and exclude mismatched variants, accessories and size-only overlaps',()=>{
 const bat=stock('BAT','LiPo Battery 6S 16 Ah 22.2 V');
 const sheet=file(source('Li-Po Battery',{21:'6S',22:'22.2',23:'16000'}),source('LiPo Battery',{21:'16S'}),source('LiPo Battery',{23:'1600'}),source('Li-ion Battery'),source('Nut 2.5 mm'),source('Motor Arm Assembly CW'),source('ESC 4in1'),source('Electronic Speed Controller (ESC)',{2:'ESC 20ampher'}),source('Sony Alpha'));
 const c=compareCatalogue(sheet,[bat,stock('KEY','Allen Key 2.5 mm'),stock('ARM','Motor Arm Assembly CCW'),esc,stock('BAG','Camera Bag Sony Alpha')],new Set());
 assert.deepEqual([...c.keys()],[3]);assert.equal(c.get(3)?.suggestions[0].code,'BAT');
});
test('HF174 · scope every read, keep the 101st row, stop repeated pages and respect aborts',async()=>{
 const page=Array.from({length:101},(_,i)=>stock('C'+(1000+i),'Sample'));
 const signal=new AbortController().signal;
 const all=await readCatalogue(async q=>{
  const r=q as {after:string;hostWarehouse:string};
  assert.equal(r.hostWarehouse,'WH');
  return {state:'LIST_VERIFIED',kind:'ITEM',rows:page.filter(x=>x.code>r.after)};
 },{hostWarehouse:'WH'},signal);
 assert.deepEqual(all,page);
 await assert.rejects(()=>readCatalogue(async()=>({state:'LIST_VERIFIED',kind:'ITEM',rows:page}),{},signal),/Inconsistent/);
 await assert.rejects(()=>readCatalogue(async()=>({}),{},AbortSignal.abort()));
});
