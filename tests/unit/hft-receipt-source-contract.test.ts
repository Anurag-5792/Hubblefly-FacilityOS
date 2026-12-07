import test from 'node:test';
import assert from 'node:assert/strict';
import {validateReceiptSource,prepareIssuedReceive,assertReceiptSourceBatch} from '../../lib/hft/stores/receipt-source-contract.ts';
const id='11111111-1111-4111-8111-111111111111',doc='22222222-2222-4222-8222-222222222222',receipt='33333333-3333-4333-8333-333333333333',fragment='44444444-4444-4444-8444-444444444444',posting='55555555-5555-4555-8555-555555555555';
const scope={legalEntityId:'HFT',siteId:'SITE',warehouseId:'WH1'};
const request={contractVersion:'HFT-R1-STORES-P0-PREPARE-V1',kind:'IN',...scope,itemCode:'PART1',productVersion:'V1',controlType:'BATCH',quantity:'2.5',uom:'EA',serialNo:'',batchNo:'LOT1',leafLocationId:'BIN1',grnId:doc.toUpperCase(),receiptKey:'FRAG1',supplierId:'SUP1',invoiceNumber:'INV1',qcState:'ACCEPTED',qcEvidenceId:'QC1'};
const batch={state:'CANONICAL_RECEIPT_SOURCE_RECORDED',requestId:id,grnId:doc,sourceRevision:'3',issuedSourceRevision:'2',durable:true,stockChanged:false,postingAuthorized:false,receipts:[{receiptId:receipt,fragmentId:fragment,sourceActionKey:'FRAG1:1',posted:false,request}]};
test('strict source issuance only, no browser quantity or approval injection',()=>{
 const cmd={warehouseId:scope.warehouseId,action:'ISSUE_RECEIPT_SOURCE',requestId:id,grnId:doc,confirm:true,reason:'Fixture receipt source',evidenceSha256:'a'.repeat(64),fragments:[{fragmentId:fragment,expectedInspectionId:id,leafLocationId:'BIN1'}]};
 assert.equal(validateReceiptSource(cmd).payload.action,'ISSUE_RECEIPT_SOURCE');assert.throws(()=>validateReceiptSource({...cmd,fragments:[...cmd.fragments,...cmd.fragments]}));assert.throws(()=>validateReceiptSource({...cmd,fragments:[{...cmd.fragments[0],quantity:'5'}]}));assert.throws(()=>validateReceiptSource({...cmd,confirm:false}));
});
test('exact original P0 RECEIVE transport, fresh independent posting ID, no authority inference',()=>{
 assert.equal(assertReceiptSourceBatch(batch,scope,id),batch);const p=prepareIssuedReceive(batch,scope,id,receipt,posting);
 assert.equal(p.requestId,posting);assert.equal(p.quantity,'2.5');assert.equal(p.kind,'IN');
 assert.throws(()=>prepareIssuedReceive(batch,scope,id,receipt,id));assert.throws(()=>prepareIssuedReceive({...batch,receipts:[{...batch.receipts[0],posted:true}]},scope,id,receipt,posting));assert.throws(()=>assertReceiptSourceBatch({...batch,postingAuthorized:true},scope,id));assert.throws(()=>assertReceiptSourceBatch({...batch,receipts:[{...batch.receipts[0],request:{...request,warehouseId:'OTHER'}}]},scope,id));
});
