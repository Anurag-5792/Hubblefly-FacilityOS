import assert from 'node:assert/strict';
import test from 'node:test';
import {readPage,readStructured,combine,sourceCheck,type Word} from '../../lib/hft/stores/accounts-invoice.ts';
import {parseDispatchDocument} from '../../lib/hft/stores/dispatch-document.ts';
const code={SellerGstin:'06AAAAA1111A1Z0',BuyerGstin:'27AAAAA2222A1Z0',DocNo:'TEST/169',DocTyp:'INV',DocDt:'14/12/2026',TotInvVal:118,ItemCnt:1,MainHsnCode:'8534',Irn:'f'.repeat(64)};
const invoice={DocDtls:{No:code.DocNo,Dt:code.DocDt,Typ:'INV'},SellerDtls:{Gstin:code.SellerGstin,LglNm:'Test seller',Addr1:'Factory'},BuyerDtls:{Gstin:code.BuyerGstin,LglNm:'Test buyer',Addr1:'Test address',Pos:'27'},ItemList:[{PrdDesc:'Fixture part',Unit:'NOS',Qty:1,HsnCd:'8534',AssAmt:100,GstRt:18,IgstAmt:18}],ValDtls:{TotInvVal:118},EwbDtls:{TransMode:'1'}};
function token(v:unknown){return 'e30.'+Buffer.from(JSON.stringify({data:JSON.stringify(v)})).toString('base64url')+'.Zml4dHVyZQ';}
test('GST summary supplies no goods or inventory identity, matches only corresponding full JSON',()=>{
 const a=readStructured(token(code)),b=readStructured(JSON.stringify([{SignedInvoice:token(invoice)}]));
 assert.equal(a.lines.length,0);assert.equal(a.doc.lines[0].hsn,'');assert.equal(a.facts.date,'2026-12-14');
 const {doc,facts}=combine(a,b);assert.equal(facts.irn,code.Irn);assert.equal(doc.lines[0].itemCode,'');assert.equal(doc.transportMode,'ROAD');
 assert.equal(sourceCheck(facts,doc),'');
 assert.ok(sourceCheck(facts,{...doc,freight:'11'}));assert.ok(sourceCheck(facts,{...doc,lines:[]}));
 for(const v of [{DocNo:'DIFF'},{BuyerGstin:'26BBBBB1111B1Z8'},{ItemCnt:3},{DocDt:'15/12/2026'},{TotInvVal:950}])assert.throws(()=>combine(readStructured(token({...code,...v})),b));
});
test('reject links, payment codes, credit notes, malformed or bundled invoices',()=>{
 for(const x of ['upi://pay?pa=test','https://example.org','test.x.y',JSON.stringify([invoice,invoice]),...([{DocDt:'31/02/2026'},{DocTyp:'CRN'},{Irn:'short'},{TotInvVal:-7}]).map(v=>token({...code,...v}))])assert.throws(()=>readStructured(x));
});
test('text PDF: invoice, dated columns, separate freight, no manufactured HSN, no auto picks',()=>{
 const words:Word[]=[[20,20,'Sample seller'],[20,34,'Sample plant'],[20,51,'GSTIN/UIN: '+code.SellerGstin],[20,85,'Consignee (Ship to)'],[20,105,'Sample buyer'],[20,124,'Sample street'],[20,148,'State Name : State, Code : 09'],[20,173,'Buyer (Bill to)'],[20,195,'Sample buyer'],[20,215,'State Name : State, Code : 09'],[460,40,'Invoice No.'],[460,53,'TEST/169'],[682,40,'Dated'],[682,54,'14-Dec-26'],[10,380,'1 Fixture part 18 % 1 Nos 100.00 Nos 100.00'],[50,419,'Freight Charges - 18% 25.00'],[75,440,'Output IGST@18% 18 % 18.00'],[105,654,'Total 1 Nos ₹ 143.00']];
 const r=readPage(words,1);
 assert.equal(r.doc.freight,'25.00');assert.equal(r.doc.documentDate,'2026-12-14');assert.equal(r.lines.length,1);
 assert.equal(r.lines[0].hsn,'');assert.ok(r.warnings.some(t=>t.includes('HSN missing')));assert.equal(sourceCheck(r.facts,r.doc),'');
 const d={...r.doc,transportMode:'ROAD',lines:[{...r.doc.lines[0],hsn:'8534',itemCode:'PART-A',productVersion:'V1',uom:'Nos'}]};
 assert.equal(parseDispatchDocument(d).freight,'25.00');
 for(const freight of ['-1','1.330','1e3'])assert.throws(()=>parseDispatchDocument({...d,freight}));
});
test('scanned purchases keep independent pages and flag inconsistent quantities or amounts in words',()=>{
 const page=(a:string[],n:number)=>readPage(a.map((s,i)=>[30,25*i,s]),n);
 const one=page(['Supplier Co','Invoice No. : TEST-001 Date 06/10/2026','Part A 2.00 50.00 18% 18.00 100.00','Rupees One Hundred Twenty Only','Total 118.00'],1);
 const two=page(['Second Co','Invoice No. : TEST-002 Date 08/10/2026','Part B 12345678 05.00 Nos 50.00 250.00','Sub Total (T.Qty:6) 250.00','Total Invoice Value 295.00'],2);
 assert.equal(one.facts.number,'TEST-001');assert.equal(two.facts.number,'TEST-002');assert.equal(two.lines[0].qty,'5.00');
 assert.ok(one.warnings.some(w=>w.includes('₹120 differs')));assert.ok(two.warnings.some(w=>w.includes('line sum 5')));
});
