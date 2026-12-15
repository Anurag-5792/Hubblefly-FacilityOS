import {test} from 'node:test';
import assert from 'node:assert/strict';
import {emptyDispatchDocument,emptyDispatchLine,parseDispatchDocument} from '../../lib/hft/stores/dispatch-document.ts';
import {captureSerial,dispatchInputs} from '../../lib/hft/stores/completion.ts';
import {valueLine,money,challanCheck} from '../../lib/hft/stores/challan.ts';
const line={...emptyDispatchLine(),itemCode:'PART-167',productVersion:'STOCK',quantity:'2',uom:'Nos',hsn:'8534',taxableValue:'38.25',taxDetails:'IGST:18:0'};
const doc={...emptyDispatchDocument(),documentType:'TAX_INVOICE',documentDate:'2026-12-10',documentNumber:'INV/168/01',consignorName:'Sender',consignorAddress:'Origin',consigneeName:'Recipient',consigneeAddress:'Destination',transportMode:'ROAD',placeOfSupply:'Location',movementReason:'Job work',lines:[line]};
test('invoice requires a date, number and destination. Standalone generation is disabled',()=>{
 assert.deepEqual(parseDispatchDocument(doc),doc);
 for(const patch of [{documentNumber:''},{documentDate:''},{documentType:'ISSUE_CHALLAN'},{placeOfSupply:' '},{transportMode:'NOT_DECIDED'},{ewayBillDate:'2026-12-15'}])
  assert.throws(()=>parseDispatchDocument({...doc,...patch}));
 assert.equal(challanCheck(doc),'');
 assert.throws(()=>parseDispatchDocument({...doc,documentNumber:'tdc/2627/000001'}));
});
test('line validation and paise by tax component',()=>{
 for(const patch of [{hsn:'12345'},{hsn:''},{taxDetails:'NONE'},{taxableValue:''},{quantity:'0'},{serial:'SN1'}])assert.throws(()=>parseDispatchDocument({...doc,lines:[{...line,...patch}]}));
 const taxLine={...line,taxDetails:'SGST:9:1'};
 const supply={...doc,movementReason:'Notified supply',movementReference:'Test',lines:[taxLine]};
 assert.deepEqual(parseDispatchDocument(supply),supply);
 assert.equal(valueLine({...line,taxDetails:'NONE'},false).tax,0n);
 assert.deepEqual(valueLine(taxLine,true).taxes.map(t=>[t.name,t.amount]),[['CGST',344n],['SGST',344n],['Cess',38n]]);
 assert.equal(valueLine({...taxLine,taxDetails:'IGST:18:0'},true).tax,689n);
 assert.equal(valueLine({...taxLine,taxDetails:'UTGST:2.5:0'},true).tax,192n);
 for(const taxDetails of ['','NONE','CGST:9:0','IGST:-4:0','IGST:100.001:0','SGST:50.01:0','UTGST:1:101'])assert.throws(()=>parseDispatchDocument({...supply,lines:[{...taxLine,taxDetails}]}));
 assert.equal(money(123456789n),'12,34,567.89');
 assert.equal(money(valueLine({...line,taxDetails:'NONE',taxableValue:'999999999999999.99'},false).base),'99,99,99,99,99,99,999.99');
});

test('a single available serial still needs an exact entry and cannot be picked twice',()=>{
 const option={accountId:'account-168',version:'1',locationId:'BIN',batch:'B-01',serial:'SN-A',freeMicro:'1000000'};
 const required={line:1,code:'P-168',name:'Part',productVersion:'V1',uom:'Nos',tracking:'BATCH_SERIAL',quantityMicro:'1000000',held:false,batch:'',serial:'',options:[option]};
 assert.deepEqual(dispatchInputs([required]),{});
 assert.deepEqual(dispatchInputs([{...required,tracking:'BATCH',options:[{...option,serial:''}]}]),{});
 assert.ok(captureSerial(required,{},'SN-WRONG').error);
 assert.ok(captureSerial({...required,held:true},{},'SN-A').error);
 const chosen=captureSerial(required,{},'SN-A');
 assert.equal(chosen.key,'1-account-168');
 assert.ok(captureSerial({...required,line:2},{[chosen.key!]:'1'},'SN-A').error);
});
