import test from 'node:test';
import assert from 'node:assert/strict';
import {parseInventoryCommand} from '../../lib/hft/stores/phase1-inventory-contract.ts';
import {clearReceipts,readReceipts,reconcileReceipts,receiptSheets,receiptWorkbook,selectReceipts,receiptTotals,type Receipt} from '../../lib/hft/stores/receipt-register.ts';
const line={invoiceLineId:'L1',invoiceId:'INV',supplierId:'S1',supplierName:'Sample',invoiceNumber:'INV-176',invoiceDate:'2026-09-01',status:'VERIFIED',lineNumber:1,code:'AB',productVersion:'V1',uom:'Nos',tracking:'BATCH_SERIAL',orderedMicro:'2000000',receivedMicro:'1000000',remainingMicro:'1000000'};
const scope={hostEntity:'TEST',hostSite:'SITE',hostWarehouse:'WH'};
const make=(id:string,ok:boolean):Receipt=>({requestId:id,operatorId:'QC',recordedAt:'2026-09-02',locationId:'B1',batch:'B-1',serial:id,result:{
 action:'RECEIVE',state:'COMMITTED',requestId:id,stockChanged:ok,commandId:ok?id:undefined,code:'AB',productVersion:'V1',uom:'Nos',invoiceLineId:'L1',deliveredMicro:'1000000',quantityMicro:ok?'1000000':'0',rejectedMicro:ok?'0':'1000000',grnId:'G'+id,receiptId:ok?'R'+id:null,physicalReceiptId:'DEL'+id,qcNote:'=TEST()'}});
const pass=make('S123',true),fail=make('S234',false);
test('HF176 QC rejects remain outstanding and exact tracking brings back the full invoice line',()=>{
 const rows=reconcileReceipts([line,{...line,invoiceLineId:'L2',lineNumber:2,uom:'kg',orderedMicro:'1',remainingMicro:'1',receivedMicro:'0'}],[pass,fail]);
 assert.equal(rows[0].status,'Partial');assert.equal(rows[1].status,'Awaiting delivery');
 assert.deepEqual(receiptTotals(rows).map(([u,s])=>[u,s.remaining]),[['Nos',1000000n],['kg',1n]]);
 const selected=selectReceipts(rows,{...clearReceipts,by:'Serial',term:'S234',status:'QC rejects'});
 assert.equal(selected[0].events.length,2);
 assert.equal(selectReceipts(rows,{...clearReceipts,by:'Serial',term:'S23'}).length,0);
 assert.equal(selectReceipts(rows,{...clearReceipts,from:'2026-10-01'}).length,0);
 const tabs=receiptSheets(rows,scope,'now',clearReceipts);
 assert.equal(tabs[3].rows.length,3);assert.equal(tabs[3].rows[2][17],'No');
 const raw=new TextDecoder().decode(receiptWorkbook(rows,scope,'now',clearReceipts));
 assert.ok(raw.includes('=TEST()')&&!raw.includes('<f>'));
});
test('HF176 inconsistent, orphaned, duplicate and incompatible entries never inflate totals',()=>{
 for(const data of [[pass,pass],[make('X',true),{...pass,result:{...pass.result,invoiceLineId:'L3'}}],[{...pass,result:{...pass.result,uom:'kg'}}]])assert.throws(()=>reconcileReceipts([line],data));
 for(const receipts of [[],[{...pass,serial:''}],[{...pass,result:{...pass.result,rejectedMicro:'1'}}]]){
  const rows=reconcileReceipts([line],receipts);
  assert.equal(rows[0].status,'Check');assert.deepEqual(receiptTotals(rows),[]);
 }
});
test('HF176 scope, cursor, changed pages and aborts',async()=>{
 const payload={action:'RECEIPTS',...scope,after:''};
 assert.deepEqual(parseInventoryCommand(payload),payload);
 assert.throws(()=>parseInventoryCommand({...payload,query:'x'}));
 let i=0;
 const read=async(p:unknown)=> (p as {action:string}).action==='INVOICES'?{state:'INVOICES_VERIFIED',rows:[line]}:{state:'RECEIPTS_VERIFIED',rows:++i>1?[pass,fail]:[pass]};
 await assert.rejects(readReceipts(read,scope,new AbortController().signal),/changed/);
 assert.equal((await readReceipts(read,scope,new AbortController().signal))[0].accepted,1000000n);
 await assert.rejects(readReceipts(read,scope,AbortSignal.abort()));
});
