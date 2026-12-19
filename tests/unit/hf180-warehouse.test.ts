import test from 'node:test';
import assert from 'node:assert/strict';
import {checkPositions,initialWarehouse,readWarehouse,selectPositions,stockTotals,warehouseWorkbook,type Position} from '../../lib/hft/stores/warehouse-statement.ts';
import {reviewWorkbookXml} from '../../lib/hft/masters/p3-xlsx-transfer.ts';
const scope={hostEntity:'H',hostSite:'S',hostWarehouse:'W'};
const account=(id:number,fields:Partial<Position>={}):Position=>({
 accountId:String(id).padStart(5,'0'),accountVersion:'1',code:'PART',description:'=1+1',productVersion:'V1',uom:'kg',tracking:'NONE',
 locationId:'BIN1',batch:'',serial:'',bucket:'AVAILABLE',condition:'GOOD',custodianEmployeeId:'',custodianHomeEntity:null,
 quantityMicro:'3100001',reservedMicro:'1000002',serialState:null,serialWarehouseId:null,serialRegistryVersion:null,serialBatchNo:null,...fields
});
const unit={tracking:'BATCH_SERIAL',batch:'LOT',serial:'SN',serialState:'AVAILABLE',serialWarehouseId:'W',serialBatchNo:'LOT',serialRegistryVersion:'1',uom:'Each',quantityMicro:'1000000',reservedMicro:'0'};
test('HF180 exact additions partition stock without merging units or versions',()=>{
 const other={reservedMicro:'0',quantityMicro:'400000'};
 const rows=checkPositions([account(1),account(2,{...other,bucket:'CUSTODY',custodianEmployeeId:'E',custodianHomeEntity:'HOME'}),
  account(3,{...other,bucket:'QUARANTINE',condition:'QUARANTINE'}),account(4,{...other,bucket:'DAMAGED',condition:'DAMAGED'}),
  account(5,{...other,bucket:'INSTALLED'}),account(6,{...other,productVersion:'V2'}),account(7,unit),
  account(8,{quantityMicro:'0',reservedMicro:'0'}),account(9,{reservedMicro:'3100001'})],'W');
 const totals=stockTotals(rows);assert.equal(totals.length,3);
 const kg=totals.find(t=>t.p.productVersion==='V1'&&t.p.uom==='kg')!;
 assert.deepEqual([kg.count,kg.free,kg.held,kg.custody,kg.damage,kg.quarantine,kg.other],[7800002n,2099999n,4100003n,400000n,400000n,400000n,400000n]);
 for(const t of totals)assert.equal(t.count,t.free+t.held+t.custody+t.damage+t.quarantine+t.other);
 assert.equal(selectPositions(rows,{...initialWarehouse,status:'Has unreserved'}).length,3);
 assert.equal(selectPositions(rows,{...initialWarehouse,query:'HOME E',status:'Custody'}).length,1);
 assert.equal(selectPositions(rows,{...initialWarehouse,by:'Serial',query:'sn'}).length,0);
 assert.equal(selectPositions(rows,{...initialWarehouse,by:'Batch',query:'LOT'}).length,1);
 assert.equal(selectPositions(rows,{...initialWarehouse,status:'Damage or quarantine'}).length,2);
});
test('HF180 partial or conflicting serial identities never become unreserved after filtering',()=>{
 const rows=checkPositions([account(1,unit),account(2,{...unit,productVersion:'V2',locationId:'BIN2'}),
  account(3,{...unit,code:'OTHER'}),account(4,{...unit,quantityMicro:'0',locationId:'BIN3',serialState:'DISPATCHED'})],'W');
 assert.equal(rows[2].free,1000000n);assert.equal(rows[3].state,'Zero');
 const selected=selectPositions(rows,{...initialWarehouse,bin:'BIN1',status:'Check'});
 assert.equal(selected.length,1);assert.equal(stockTotals(selected)[0].count,0n);assert.match(selected[0].issues.join(),/multiple/);
 for(const f of [{serialBatchNo:'WRONG'},{serialState:'MISSING'},{serialWarehouseId:'Z'},{serialRegistryVersion:null},
  {batch:''},{serial:''},{tracking:'NONE'},{condition:'DAMAGED'},{locationId:''},{custodianEmployeeId:'E'},
  {quantityMicro:'500000'},{reservedMicro:'500000'},{reservedMicro:'2000000'},{bucket:'CUSTODY'}]){
  const [x]=checkPositions([account(1,{...unit,...f})],'W');
  assert.equal(x.state,'Check');assert.equal(x.free,0n);
 }
 assert.throws(()=>checkPositions([account(1,{quantityMicro:'-1'})],'W'));
 assert.throws(()=>checkPositions([account(1),account(1)],'W'));
});
test('HF180 cursor boundaries, page lookahead and two full reads protect the warehouse statement',async()=>{
 const list=Array.from({length:201},(_,i)=>account(i+1)),signal=new AbortController().signal;
 const run=async(change=0)=>{
  let calls=0;
  const result=await readWarehouse(async body=>{
   const {after,...cmd}=body as {after:string};
   assert.deepEqual(cmd,{...scope,action:'BALANCES',query:'',locationId:''});
   const rows=list.filter(p=>p.accountId>after).slice(0,101);calls++;
   if(calls===change)rows[0]={...rows[0],accountVersion:'2'};
   return {state:'BALANCES_VERIFIED',rows};
  },scope,signal);
  assert.equal(calls,6);return result;
 };
 assert.equal((await run()).length,201);await assert.rejects(run(2),/changed/);await assert.rejects(run(4),/changed/);
 await assert.rejects(readWarehouse(async()=>({state:'BALANCES_VERIFIED',rows:list.slice(0,101)}),scope,signal),/incomplete/);
 await assert.rejects(readWarehouse(async()=>({state:'DENIED',rows:[]}),scope,signal));
 await assert.rejects(readWarehouse(async()=>({state:'BALANCES_VERIFIED',rows:list}),scope,signal));
 let page=0;
 await assert.rejects(readWarehouse(async()=>({state:'BALANCES_VERIFIED',rows:Array.from({length:101},(_,i)=>account(page*100+i+1)) ,page:page++}),scope,signal),/3,500/);
 const c=new AbortController();c.abort();let sent=false;
 await assert.rejects(readWarehouse(async()=>{sent=true;},scope,c.signal));assert.equal(sent,false);
});
test('HF180 export preserves exact identity, quantities and scope as literal text',async()=>{
 const rows=checkPositions([account(1),account(2,{...unit,serialBatchNo:'WRONG'}),account(3,{quantityMicro:'9223372036854775807'})],'W');
 const bytes=warehouseWorkbook(rows,scope,'2026-12-16 01:00',initialWarehouse,4);
 const xml=[...(await reviewWorkbookXml(bytes)).values()].join('');
 for(const token of ['3 of 4','Items','Original batch differs','LOT','9223372036854.775807','=1+1','00002'])assert.ok(xml.includes(token),token);
 assert.doesNotMatch(xml,/<f[ >]/);
});
