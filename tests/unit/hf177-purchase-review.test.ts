import test from 'node:test';
import assert from 'node:assert/strict';
import {readStructured} from '../../lib/hft/stores/accounts-invoice.ts';
import {existingPurchases,nextMissing,purchaseChecks,purchaseSheets,purchaseWorkbook,sourceCount} from '../../lib/hft/stores/purchase-review.ts';
const sample=readStructured(JSON.stringify({DocDtls:{Typ:'INV',No:'PUR/177',Dt:'01/11/2026'},SellerDtls:{Gstin:'06AAAAA1111A1Z0',LglNm:'Test vendor'},BuyerDtls:{Gstin:'27AAAAA2222A1Z0',LglNm:'Hubblefly Technologies'},ItemList:[{PrdDesc:'=SYNTHETIC',Qty:'1.25',Unit:'KG',HsnCd:'8534',GstRt:18,AssAmt:100}],ValDtls:{TotInvVal:118}}));
const scope={hostEntity:'HFT',hostSite:'SITE',hostWarehouse:'WH'};
const header={supplierId:'SUP',invoiceNumber:'PUR/177',invoiceDate:'2026-11-01'};
const row={...header,invoiceLineId:'A',lineNumber:1,orderedMicro:'1250000',code:'ZZ',productVersion:'V1',uom:'kg',status:'VERIFIED'};
test('HF177 purchase quantities stay literal and review can be returned without posting',()=>{
 assert.equal(sourceCount(sample),1);
 const fields={...header,quantity:'1.250000',lineNumber:'1'};
 assert.deepEqual(purchaseChecks(sample,fields,'kg'),[]);
 assert.equal(purchaseChecks(sample,{...fields,quantity:'2',invoiceNumber:'X',invoiceDate:'2026-11-02'},'Nos').length,4);
 const sheets=purchaseSheets(sample,header,scope,[row]);
 assert.equal(sheets[1].rows[1][7],'1.25');assert.equal(sheets[1].rows[1][11],'');
 const raw=new TextDecoder().decode(purchaseWorkbook(sample,header,scope,[row]));
 assert.ok(raw.includes('Accounts response')&&raw.includes('=SYNTHETIC')&&!raw.includes('<f>'));
});
test('HF177 skip existing lines, wrap to earlier gaps, stop on completion',()=>{
 assert.equal(nextMissing(3,[1,3],3),2);assert.equal(nextMissing(3,[2],2),3);
 assert.equal(nextMissing(3,[3,1,2],3),0);assert.equal(nextMissing(0,[],1),0);
});
test('HF177 exact supplier reference across pages, duplicate and stale cursor refusal',async()=>{
 const c=new AbortController(),rows=Array.from({length:100},(_,i)=>({...row,invoiceLineId:String(100+i),supplierId:'OTHER'}));
 const final={...row,invoiceLineId:'201'};
 const read=async (p:unknown)=>({state:'INVOICES_VERIFIED',rows:(p as {after:string}).after?[final]:[...rows,final]});
 assert.deepEqual(await existingPurchases(read,scope,header,c.signal),[final]);
 await assert.rejects(existingPurchases(async()=>({state:'INVOICES_VERIFIED',rows:[row,{...row,invoiceLineId:'B'}]}),scope,header,c.signal));
 await assert.rejects(existingPurchases(async()=>({state:'INVOICES_VERIFIED',rows:[...rows,final]}),scope,header,c.signal));
 c.abort();await assert.rejects(existingPurchases(read,scope,header,c.signal));
});
