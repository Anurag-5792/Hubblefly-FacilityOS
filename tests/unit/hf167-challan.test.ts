import {test} from 'node:test';
import assert from 'node:assert/strict';
import {emptyDispatchDocument,emptyDispatchLine,parseDispatchDocument} from '../../lib/hft/stores/dispatch-document.ts';
import {valueLine,money,challanCheck} from '../../lib/hft/stores/challan.ts';
const line={...emptyDispatchLine(),itemCode:'PART-167',productVersion:'STOCK',quantity:'2',uom:'Nos',hsn:'8534',taxableValue:'38.25',taxDetails:'NONE'};
const doc={...emptyDispatchDocument(),documentType:'ISSUE_CHALLAN',consignorName:'Sender',consignorAddress:'Origin',consigneeName:'Recipient',consigneeAddress:'Destination',transportMode:'ROAD',placeOfSupply:'Location',movementReason:'Job work',lines:[line]};
test('a saved test challan must be unnumbered and cannot reserve a date or cover an ineligible purpose',()=>{
 assert.deepEqual(parseDispatchDocument(doc),doc);
 for(const patch of [{documentNumber:'X'},{documentDate:'2026-12-15'},{movementReason:'Invoice'},{movementReason:'Other than supply'},{movementReason:'Notified supply'},{placeOfSupply:' '},{transportMode:'NOT_DECIDED'},{ewayBillDate:'2026-12-15'}])
  assert.throws(()=>parseDispatchDocument({...doc,...patch}));
 assert.equal(challanCheck({...doc,movementReason:'Other than supply',remarks:'Repair'}),'');
 assert.throws(()=>parseDispatchDocument({...doc,documentType:'TAX_INVOICE',documentNumber:'tdc/2627/000001'}));
});
test('line validation and paise by tax component',()=>{
 for(const patch of [{hsn:'12345'},{hsn:''},{taxDetails:'SGST:9:0'},{taxableValue:''},{quantity:'0'},{serial:'SN1'}])assert.throws(()=>parseDispatchDocument({...doc,lines:[{...line,...patch}]}));
 const taxLine={...line,taxDetails:'SGST:9:1'};
 const supply={...doc,movementReason:'Notified supply',movementReference:'Test',lines:[taxLine]};
 assert.deepEqual(parseDispatchDocument(supply),supply);
 assert.equal(valueLine(line,false).tax,0n);
 assert.deepEqual(valueLine(taxLine,true).taxes.map(t=>[t.name,t.amount]),[['CGST',344n],['SGST',344n],['Cess',38n]]);
 assert.equal(valueLine({...taxLine,taxDetails:'IGST:18:0'},true).tax,689n);
 assert.equal(valueLine({...taxLine,taxDetails:'UTGST:2.5:0'},true).tax,192n);
 for(const taxDetails of ['','NONE','CGST:9:0','IGST:-4:0','IGST:100.001:0','SGST:50.01:0','UTGST:1:101'])assert.throws(()=>parseDispatchDocument({...supply,lines:[{...taxLine,taxDetails}]}));
 assert.equal(money(123456789n),'12,34,567.89');
 assert.equal(money(valueLine({...line,taxableValue:'999999999999999.99'},false).base),'99,99,99,99,99,99,999.99');
});
