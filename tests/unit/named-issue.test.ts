import {test} from 'node:test';
import assert from 'node:assert/strict';
import {parseInventoryCommand as parse} from '../../lib/hft/stores/phase1-inventory-contract.ts';
const base={hostEntity:'HFT',hostSite:'HFT-BILASPUR',hostWarehouse:'HFT-STORE',action:'ISSUE',kind:'INVENTORY',requestId:'e961099f-2921-42de-adb5-57014117ba6e',code:'ITEM-01',quantity:'1',uom:'Nos',sourceAccountId:'9ea137b7-5b9e-4c0c-8b2a-aefef4a8a689',expectedVersion:'1',purpose:'Assembly',workOrderId:''};
test('named issues keep a stable custody key without accepting a caller-selected employee',()=>{
 const input={...base,recipientName:' Test   Recipient '};
 const p=parse(input);
 assert.equal(p.employeeId,'CUST-E961099F292142DEADB557014117BA6E');
 assert.equal(p.recipientName,'Test Recipient');
 assert.equal(p.quantityMicro,'1000000');
 assert.deepEqual(parse(input),p);
 for(const change of [{employeeId:'DD01'},{recipientHomeEntity:'OTHER'},{recipientName:' '},{recipientName:'001'},{recipientName:'a'.repeat(101)},{quantity:'0'},{action:'RETURN'}])assert.throws(()=>parse({...input,...change}));
 assert.equal(parse({...base,employeeId:'DD01'}).employeeId,'DD01');
});
