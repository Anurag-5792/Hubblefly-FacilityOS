import assert from 'node:assert/strict';
import test from 'node:test';
import {compareOpening} from '../../lib/hft/stores/opening-comparison.ts';
import {validateOpening,type OpeningReview} from '../../lib/hft/stores/opening-review.ts';
import {traceOpening,traceSheets} from '../../lib/hft/stores/opening-trace.ts';
import {compactReview} from '../../lib/hft/masters/p3-xlsx-transfer.ts';
const item={row:2,no:'1',name:'Tool',size:'2 mm',code:'TL-02',qty:'5',unit:'Pcs',condition:'',location:'',date:'',tracking:'',batch:'',label:'',catalogueUnit:'',catalogueName:'',test:false,notes:''};
const receipt={row:2,sheet:'IN' as const,name:'Tool',size:'2 mm',qty:'1.25',unit:'Pcs',date:'',bin:'',possible:'2',notes:''};
function fixture():OpeningReview{return {schema:'OPENING_V1',opening:[item],movements:[receipt,{...receipt,sheet:'Out',qty:'1'},{...receipt,sheet:'HFT',qty:'0.25'}],
 variances:[],comparableMatches:1,pack:null,comparison:{current:[{name:'Tool',size:'2 mm',row:7,displayed:'3.75'}],zeroBeforeReceipt:[]}};}
test('include receipts exactly once and distinguish unknown start, missing rows and confirmed zero',()=>{
 const v=fixture();
 v.movements.push({...receipt,row:3,name:'Power bit',qty:'6'},{...receipt,row:4,name:'Gloves',qty:'20',unit:'Packets'});
 const c=v.comparison!;c.zeroBeforeReceipt=[4];
 const a=compareOpening(validateOpening(v));
 assert.equal(a.length,3);
 assert.equal(a[0].delta,'1.25');assert.equal(a[0].working,'5');
 assert.equal(a[1].opening,'—');assert.match(a[1].reason,/unknown/);
 assert.equal(a[2].opening,'0');assert.equal(a[2].delta,'—');assert.match(a[2].reason,/Absent/);
 assert.deepEqual(compareOpening(v),a);
 c.zeroBeforeReceipt=[2];assert.throws(()=>validateOpening(v),/Conflicting/);
 c.zeroBeforeReceipt=[30];assert.throws(()=>validateOpening(v),/Missing receipt/);
});
test('mixed units stay unresolved until a specific owner conversion is evidenced',()=>{
 const v=fixture();v.opening.push({...item,row:3,unit:'Pack',qty:'2'});v.movements=[];
 assert.equal(compareOpening(v)[0].working,'—');
 const c=v.comparison!;c.packRule={packRow:3,looseRow:2,piecesPerPack:4,confirmedBy:'OWNER'};
 const r=compareOpening(validateOpening(v))[0];assert.equal(r.working,'13');assert.equal(r.delta,'—');assert.ok(r.check);
 assert.equal(v.opening[1].unit,'Pack');
 v.opening[1].code='OTHER';assert.throws(()=>validateOpening(v),/pack conversion/);
});
test('reject duplicated identities, unsupported arithmetic and repeated receipts',()=>{
 const v=fixture();v.comparison!.current.push({...v.comparison!.current[0],row:8});assert.throws(()=>validateOpening(v));
 v.comparison!.current.pop();v.movements.push(receipt);assert.throws(()=>validateOpening(v));
 v.movements.pop();v.movements[0]={...receipt,qty:'1.2e1'};assert.throws(()=>validateOpening(v));
 delete v.comparison;assert.deepEqual(compareOpening(v),[]);
});
test('confirmed pairs do not clear other issues, conflicting bins or position checks',async()=>{
 const v=fixture();
 v.opening[0]={...item,location:'1 / Lower / 1 / Lower / Box / 38'};
 const m={...receipt,sheet:'Out' as const,binType:'Box',position:'1 / Lower / 5 / Lower',bin:'38',date:'2026-10-21'};
 v.movements=[{...m,row:20,separateFrom:21},{...m,row:21,separateFrom:20}];
 const payload=()=>({...validateOpening(v),revision:'2026-12-17',workbookHash:'a'.repeat(64),reviewHash:'b'.repeat(64)});
 let trace=traceOpening(payload());
 assert.deepEqual(trace.moves.map(x=>x.related),[[],[]]);
 assert.ok(trace.moves.every(x=>x.issues.some(t=>t.includes('position differs'))));
 v.movements.push({...m,row:22,sheet:'HFT',binType:'Bin'});
 trace=traceOpening(payload());
 assert.deepEqual(trace.moves[0].related,['HFT 22']);
 assert.equal(trace.moves[2].status,'Bin differs');
 const sheets=traceSheets(payload(),'TEST');
 assert.ok(sheets[0].rows.some(r=>r[0]==='Balance checks'));
 assert.ok((await compactReview(sheets)).length>0);
 delete v.movements[0].separateFrom;
 assert.throws(payload,/separate issues/);
});
