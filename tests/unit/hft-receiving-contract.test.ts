import test from 'node:test';
import assert from 'node:assert/strict';
import {validateReceiving,assertReceivingReadback} from '../../lib/hft/stores/receiving-contract.ts';
const id='11111111-1111-4111-8111-111111111111',other='22222222-2222-4222-8222-222222222222';
const base={warehouseId:'WH1',requestId:id,reason:'Fixture original evidence',evidenceSha256:'a'.repeat(64)};
test('invoice admission normalizes exact source only, forbids counters or approval injection',()=>{
 const cmd={...base,action:'SUBMIT_INVOICE',supplierId:'SUP1',invoiceNumber:'inv-1',invoiceDate:'2026-01-01',lines:[{itemCode:'PART1',productVersion:'V1',uom:'EA',quantity:'2.50'}]};
 const p=validateReceiving(cmd);assert.equal(p.payload.invoiceNumber,'INV-1');assert.deepEqual(p.payload.lines,[{itemCode:'PART1',productVersion:'V1',uom:'EA',quantity:'2.5'}]);
 assert.throws(()=>validateReceiving({...cmd,lines:[{...cmd.lines[0],receivedMicro:'1'}]}));
 assert.throws(()=>validateReceiving({...base,action:'VERIFY_INVOICE',invoiceId:other,confirm:false}));
});
test('partial inspection and reinspection have exact evidence and explicit authority',()=>{
 const p={...base,action:'INSPECT_FRAGMENT',grnId:other,lineNo:1,fragmentKey:'F1',quantity:'1',batchNo:'B1',serialNo:'',result:'PASS',evidenceReference:'QC1'};
 assert.equal(validateReceiving(p).payload.quantity,'1');assert.throws(()=>validateReceiving({...p,approved:true}));
 const f={...base,action:'REINSPECT_FRAGMENT',fragmentId:other,expectedInspectionId:id,result:'PASS',evidenceReference:'QC2'};
 assert.throws(()=>validateReceiving({...f,quantity:'2'}));assert.throws(()=>validateReceiving({...base,action:'RELEASE_FRAGMENT',fragmentId:other,expectedInspectionId:id,confirm:false}));
});
test('independent readback must confirm actual disposition and no stock authority',()=>{
 const flags={durable:true,stockChanged:false,postingAuthorized:false},p={requestId:id,action:'RELEASE_FRAGMENT'},r={state:'RECEIVING_REQUEST_RECORDED',requestId:id,action:p.action,grnId:id,fragmentId:other,inspectionId:id,revision:1,result:'PASS',...flags},v={state:'FRAGMENTS_READ',grnId:id,fragments:[{fragmentId:other,inspectionId:id,revision:1,result:'PASS',released:true}],...flags};
 assert.equal(assertReceivingReadback(p,r,r,v),v);assert.throws(()=>assertReceivingReadback(p,r,r,{...v,fragments:[{...v.fragments[0],released:false}]}));assert.throws(()=>assertReceivingReadback(p,r,r,{...v,postingAuthorized:true}));
});

test('receiving preserves literal mixed-case canonical UOM',()=>{
 const cmd={...base,action:'SUBMIT_INVOICE',supplierId:'SUP1',invoiceNumber:'INV-1',invoiceDate:'2026-01-01',lines:[{itemCode:'PART1',productVersion:'V1',uom:'mL',quantity:'1'}]};
 assert.deepEqual(validateReceiving(cmd).payload.lines,cmd.lines);
 assert.throws(()=>validateReceiving({...cmd,lines:[{...cmd.lines[0],uom:' mL'}]}));
});
