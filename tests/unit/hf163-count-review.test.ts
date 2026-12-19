import test from 'node:test';
import assert from 'node:assert/strict';
import {reviewCounts,fetchCountReview,type CountSource,type RegisterName,type Page} from '../../lib/hft/stores/count-review.ts';
import {directWorkbookExport,readDirectImportMatrix} from '../../lib/hft/masters/p3-xlsx-transfer.ts';

const scope={legalEntityId:'C',siteId:'S',warehouseId:'W'};
const digest='b'.repeat(64);
function row(sheet:RegisterName,n:number,date:string,bin='A'):CountSource{
 const sourceValues:string[]=Array(24).fill('');
 sourceValues[sheet==='Opening'?9:sheet==='HFT'?4:8]=bin;
 return {sheet,row:n,name:'Sample',dimensions:'NA',date,quantity:'1',code:'TEST',sourceValues,location:bin,masterUom:null};
}
function page(rows:CountSource[],total=rows.length):Page{
 return {state:'SOURCE_VERIFIED',sourceRevision:'2026-02-02T00:00:00Z',snapshotSha256:digest,summary:{counts:{Opening:total,IN:0,Out:0,HFT:0}},rows};
}
test('check each possible count date and bin, keep same-day and unknown unresolved',()=>{
 const r=reviewCounts([row('Opening',2,'2026-01-01'),row('Opening',3,'2026-01-03'),row('Opening',4,'2026-02-31','B'),row('IN',2,'2026-01-02'),row('IN',3,'2026-01-01'),row('Out',2,'2026-01-05'),row('Out',3,'2025-12-31'),row('HFT',2,'2026-01-07','B'),row('HFT',3,'2026-01-02','C'),row('HFT',4,''),{...row('IN',4,'2026-01-07'),dimensions:'10mm'}]);
 assert.equal(r.openingRows,3);assert.equal(r.missingDates.length,1);
 assert.deepEqual(r.rows.map(m=>m.reason),['Multiple possible cutoffs','Same day · check sequence','After count','Before count','Count date missing','Location conflict','Movement date missing','No opening match']);
 assert.deepEqual(r.rows[0].openingRows,[2,3]);assert.deepEqual(r.rows[4].openingRows,[4]);
});
test('separate issue lines remain visible even when identical, no automatic netting',()=>{
 const r=reviewCounts([row('Opening',2,'2026-01-01'),row('HFT',3,'2026-01-02'),{...row('Out',9,'2026-01-02'),name:'  SAMPLE ',dimensions:''}]);
 assert.equal(r.rows.length,2);assert.deepEqual(r.rows[0].related,['Out 9']);assert.deepEqual(r.rows[1].related,['HFT 3']);
});
test('carry scope into every read and retain the 101st row exactly once',async()=>{
 const opening=Array.from({length:201},(_,i)=>row('Opening',i+2,'2026-01-01'));
 const requests:string[]=[];
 const r=await fetchCountReview(scope,async body=>{
  assert.equal(body.hostWarehouse,'W');assert.equal(body.hostEntity,'C');assert.equal(body.hostSite,'S');assert.equal(body.action,'SOURCE_RECONCILIATION');
  requests.push(body.sheet+body.offset);const start=Number(body.offset);
  return page(body.sheet==='Opening'?opening.slice(start,start+101):[],opening.length);
 },digest);
 assert.equal(r.openingRows,201);assert.deepEqual(requests,['Opening0','Opening100','Opening200','IN0','Out0','HFT0']);
});
test('fail closed for a new digest, changed capture, incomplete reads and duplicate row identities',async()=>{
 const opening=row('Opening',2,'2026-01-01');
 await assert.rejects(fetchCountReview(scope,async()=>page([]),'0'.repeat(64)),/changed/);
 await assert.rejects(fetchCountReview(scope,async b=>({...page([]),sourceRevision:b.sheet==='IN'?'2026-02-04':'2026-02-03'}),digest),/changed/);
 await assert.rejects(fetchCountReview(scope,async()=>page([opening],2),digest),/incomplete/);
 await assert.rejects(fetchCountReview(scope,async()=>page([opening,opening]),digest),/identity/);
 await assert.rejects(fetchCountReview(scope,async()=>page([row('Out',2,'')]),digest),/identity/);
 await assert.rejects(fetchCountReview(scope,async()=>{throw new Error('cancelled');},digest),/cancelled/);
});
test('management export keeps distinct units, fractional quantities and literal text',async()=>{
 const matrix=[['Company','Warehouse','Unit','Value','Label'],['C','W','kg','2.5','A & B'],['C','W','Nos','1','=1+1']];
 assert.deepEqual(await readDirectImportMatrix(directWorkbookExport(matrix[0],matrix.slice(1))),matrix);
});
