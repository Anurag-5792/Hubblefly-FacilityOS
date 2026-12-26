import test from 'node:test';
import assert from 'node:assert/strict';
import {validateGrnWorkflow,assertCommittedGrnReadback} from '../../lib/hft/stores/grn-workflow-contract.ts';
const warehouseId='WH1',requestId='11111111-1111-4111-8111-111111111111',invoiceId='22222222-2222-4222-8222-222222222222',invoiceLineId='33333333-3333-4333-8333-333333333333',grnId='44444444-4444-4444-8444-444444444444';
const cmd={warehouseId,action:'CREATE_GRN',requestId,invoiceId,physicalReceiptId:'DELIVERY1',reason:'Fixture receipt only',evidenceSha256:'a'.repeat(64),lines:[{invoiceLineId,productVersion:'V1',quantity:'2.50'}]};
test('strict canonical draft request and independent actual quantities',()=>{
 const x=validateGrnWorkflow(cmd);assert.equal(x.warehouseId,warehouseId);assert.deepEqual(x.payload.lines,[{invoiceLineId,productVersion:'V1',quantity:'2.5'}]);
 for(const y of [{...cmd,stockChanged:true},{...cmd,lines:[cmd.lines[0],cmd.lines[0]]},{...cmd,lines:[{...cmd.lines[0],quantity:'0'}]},{...cmd,lines:[{...cmd.lines[0],approved:true}]}])assert.throws(()=>validateGrnWorkflow(y));
 assert.equal(validateGrnWorkflow({warehouseId,action:'LOOKUP_INVOICE',supplierId:'SUP1',invoiceNumber:'inv1'}).payload.invoiceNumber,'INV1');
});
test('fresh exact persisted GRN readback not a posting success',()=>{
 const p=validateGrnWorkflow(cmd).payload,flags={durable:true,stockChanged:false,postingAuthorized:false},receipt={state:'REQUEST_RECORDED',requestId,grnId,action:'CREATE_GRN',observationId:null,...flags},doc={state:'GRN_READ',grnId,invoiceId,physicalReceiptId:'DELIVERY1',lines:[{invoiceLineId,productVersion:'V1',orderedMicro:'2500000'}],...flags};
 assert.equal(assertCommittedGrnReadback(p,receipt,receipt,doc),doc);
 assert.throws(()=>assertCommittedGrnReadback(p,receipt,{...receipt,requestId:'wrong'},doc));
 assert.throws(()=>assertCommittedGrnReadback(p,receipt,receipt,{...doc,postingAuthorized:true}));
 assert.throws(()=>assertCommittedGrnReadback(p,receipt,receipt,{...doc,lines:[{...doc.lines[0],orderedMicro:'3000000'}]}));
});
