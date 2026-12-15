import test from 'node:test';
import assert from 'node:assert/strict';
import {emptyDispatchDocument,emptyDispatchLine} from '../../lib/hft/stores/dispatch-document.ts';
import {readRegister,dispatchReport,dispatchSheets,dispatchWorkbook,noFilter,selectEntries,summary,type TraceRow} from '../../lib/hft/stores/dispatch-register.ts';
import {reportWorkbook} from '../../lib/hft/masters/p3-xlsx-transfer.ts';
const scope={hostEntity:'TEST',hostSite:'SITE',hostWarehouse:'WH'},now='2026-10-12T12:00:00';
const identity={entity:'TEST',site:'SITE',warehouse:'WH',employer:'TEST',code:'REF-001'};
const invoice={...identity,number:'INV/175',date:'2026-10-01',revision:'2',lockId:'lock',lockedAt:'2026-10-01',lockedBy:'OP'};
const challan={...identity,invoiceNumber:invoice.number,invoiceDate:invoice.date,invoiceRevision:'2',invoiceLockId:invoice.lockId,challanId:'doc',number:'TDC/2627/000001',date:'2026-10-02',releaseId:'rel',revision:'3',issuer:'OP'};
function fixture():TraceRow{
 const line={...emptyDispatchLine(),itemCode:'ITEM-1',productVersion:'V1',uom:'Nos',quantity:'2',hsn:'8534',taxDetails:'IGST:18:0',taxableValue:'500',tracking:'BATCH_SERIAL'};
 const doc={...emptyDispatchDocument(),documentType:'TAX_INVOICE',documentNumber:invoice.number,documentDate:invoice.date,consignorName:'Test',consigneeName:'=TEST()',placeOfSupply:'City',transportMode:'ROAD',freight:'150',lines:[line]};
 const picks=['001','002'].map((serial,i)=>({code:'ITEM-1',productVersion:'V1',name:'Item',stockKind:'DISPATCH',quantityMicro:'1000000',uom:'Nos',locationId:'A',batch:'009',serial,line:1,requestId:'mov-'+i,groupRequestId:'rel',revision:'3',reference:challan.number,challan}));
 const root={method:'ENTRY' as const,number:'123456789012',issuedAt:'2026-10-02T10:00:00',validUntil:'2026-10-04T23:59:00',invoiceNumber:invoice.number,invoiceDate:invoice.date,irn:'',lockId:invoice.lockId,status:'EXTERNAL_UNVERIFIED' as const,recordedAt:'2026-10-02T10:01:00',recordedBy:'OP',employer:'TEST',requestId:'ewb-root'};
 const latest={...root,event:'EXTEND' as const,sequence:1,previousId:root.requestId,rootId:root.requestId,validUntil:'2026-10-15T23:59:00',reference:'Accounts note 175',reason:'Validity extended externally',requestId:'ewb-extension',recordedAt:'2026-10-03T10:01:00'};
 return {code:identity.code,record:{state:'DISPATCHED',stockChanged:true,revision:3,document:doc,invoice,challan,challanId:'doc',releaseId:'rel',source:{irn:'',total:'740.00'},picks,eway:latest,ewayHistory:[root,latest]}};
}
test('HF175 · two serials share one billed value, a single freight charge and two distinct stock movements',()=>{
 const rows=dispatchReport([fixture()],scope,now);
 assert.deepEqual(summary(rows),{issued:1,amount:74000n,waiting:0,held:0});
 assert.equal(selectEntries(rows,{...noFilter,by:'serial',term:'001'}).length,1);
 assert.equal(selectEntries(rows,{...noFilter,by:'serial',term:'01'}).length,0);
 assert.equal(selectEntries(rows,{...noFilter,by:'batch',term:'009'}).length,1);
 assert.equal(selectEntries(rows,{...noFilter,by:'item',term:'ITEM-1'}).length,1);
 assert.equal(selectEntries(rows,{...noFilter,through:'2026-09-30'}).length,0);
 const tabs=dispatchSheets(rows,scope,now,noFilter);
 assert.deepEqual(tabs.map(t=>t.rows.length),[18,2,2,3,3]);
 assert.equal(tabs[1].rows[1][22],'740.00');assert.equal(tabs[1].rows[1][24],'0.00');
 assert.equal(tabs[3].rows[2][8],'002');
 assert.equal(tabs[4].rows[1][3],'Linked');assert.equal(tabs[4].rows[2][3],'Expiry extended');
 assert.equal(tabs[4].rows[2][16],'Matched');assert.equal(tabs[4].rows[2][18],'NOT SUBMITTED BY HFT-OS');
 const bytes=dispatchWorkbook(rows,scope,now,noFilter),xml=new TextDecoder().decode(bytes);
 assert.deepEqual([...bytes.slice(0,2)],[80,75]);assert.ok(xml.includes('=TEST()'));assert.ok(xml.includes('t="n"><v>740.00</v>'));assert.ok(xml.includes('>001</t>'));
 assert.ok(!xml.includes('<f>'));
 assert.throws(()=>reportWorkbook([{name:'Bad',rows:[['Total'],['=SUM()']],numeric:[0]}]));
});
test('HF175 · omit mismatched source, broken posting, repeated serial, missing batch and mismatched warehouse from issued totals',()=>{
 for(const reason of ['source','posting','serial','batch','warehouse']){
  const row=fixture(),r=row.record;
  if(reason==='source')r.source!.total='741.00';
  if(reason==='posting')r.picks![1].quantityMicro='2000000';
  if(reason==='serial')r.picks![1].serial='001';
  if(reason==='batch')r.picks![1].batch='';
  const report=dispatchReport([row],reason==='warehouse'?{...scope,hostWarehouse:'OTHER'}:scope,now);
  assert.equal(report[0].status,'Check');assert.equal(summary(report).amount,0n);
  assert.equal(dispatchSheets(report,scope,now,noFilter)[1].rows[1][25],'');
 }
 assert.equal(summary(dispatchReport([fixture(),fixture()],scope,now)).held,2);
 const row=fixture();
 Object.assign(row.record,{state:'LOCKED',revision:2,stockChanged:false,releaseId:undefined,picks:undefined,challanId:undefined,challan:undefined});
 assert.equal(summary(dispatchReport([row],scope,now)).waiting,1);
 row.record.state='DRAFT';assert.equal(summary(dispatchReport([row],scope,now)).held,1);
});
test('HF175 · full scoped read keeps row 101, checks second pass and fails on drift',async()=>{
 const data=Array.from({length:101},(_,i)=>({...fixture(),code:'TEST-'+String(i+100)}));
 const signal=new AbortController().signal;
 let pages=0,change=false;
 const read=async(p:unknown)=>{
  const q=p as {offset:string};
  assert.deepEqual(q,{...scope,action:'DISPATCH_DRAFT_LIST',query:'',offset:pages%2===0?'0':'100'});
  pages++;
  const rows=data.slice(Number(q.offset),Number(q.offset)+101);
  if(change&&pages===4)rows[0]={...rows[0],code:'Z'};
  return {state:'DISPATCH_DRAFTS_VERIFIED',rows};
 };
 const rows=await readRegister(read,scope,signal);
 assert.equal(rows.length,101);assert.equal(rows[100].code,'TEST-200');
 pages=0;change=true;
 await assert.rejects(()=>readRegister(read,scope,signal),/changed/);
 pages=0;change=false;
 const single=async(p:unknown)=>{
  const q=p as {offset:string};assert.equal(q.offset,'0');pages++;
  return {state:'DISPATCH_DRAFTS_VERIFIED',rows:pages===1?[data[0]]:[{...data[0],code:'DRIFT'}]};
 };
 await assert.rejects(()=>readRegister(single,scope,signal),/changed/);
 await assert.rejects(()=>readRegister(read,scope,AbortSignal.abort()));
});
