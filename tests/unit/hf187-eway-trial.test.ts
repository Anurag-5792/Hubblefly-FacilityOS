import test from 'node:test';
import assert from 'node:assert/strict';
import {randomUUID} from 'node:crypto';
import {parseDispatchDocument,emptyDispatchDocument,emptyDispatchLine} from '../../lib/hft/stores/dispatch-document.ts';
import {validWayNumber} from '../../lib/hft/stores/eway-number.ts';
import {newRoute,readWayResponse} from '../../lib/hft/stores/eway.ts';
import {compareStatus,generatedNumber,clearRequest,cancellationAck,cancelPayload,type TrialRecord,type Trial} from '../../lib/hft/stores/eway-clear.ts';
import {runTrial} from '../../lib/hft/live/eway-trial.ts';

const lockId=randomUUID(),n='123456789012',irn='a'.repeat(64);
const scope={hostEntity:'FIX',hostSite:'SITE',hostWarehouse:'WH'};
const env={HFT_CLEAR_SANDBOX_LOCK_ID:lockId,HFT_CLEAR_SANDBOX_TOKEN:randomUUID(),HFT_LIVE_POSTING_ENABLED:'false',
 HFT_ENVIRONMENT:'retained-stores-nonproduction',VERCEL_ENV:'preview',VERCEL_GIT_COMMIT_REF:'engineering/hft-r1-employee-login-101'};
const invoice={code:'EXAMPLE',number:'TEST-187',date:'2026-01-02',revision:'2',lockId,lockedAt:'',lockedBy:'',employer:'',entity:'FIX',site:'SITE',warehouse:'WH'};
const input={...scope,code:invoice.code,revision:2,lockId,confirmed:true};
const document={...emptyDispatchDocument(),documentType:'TAX_INVOICE',documentNumber:invoice.number,documentDate:invoice.date,transportMode:'ROAD',
 consignorGstin:'06AAFCD5862R017',consigneeGstin:'24AAFCD5862R005',consignorName:'Test sender',consignorAddress:'Test origin',consigneeName:'Test buyer',consigneeAddress:'Test delivery',freight:'30.00',
 lines:[{...emptyDispatchLine(),hsn:'8534',itemCode:'PART',quantity:'1',uom:'PCS',taxDetails:'IGST:18:0',taxableValue:'100'}]};
const route={...newRoute(document),distance:'300',vehicleType:'R',vehicle:'HR26AB1234',transporterName:'Test carrier',fromPlace:'Gurugram',fromPin:'122001',toPlace:'Ahmedabad',toPin:'380001'};
const lookup={EwbNumber:Number(n),EwbStatus:'GENERATED',DocumentType:'INV',DocumentDate:'02/01/2026',DocumentNumber:invoice.number,FromGstin:document.consignorGstin,UserGstin:document.consignorGstin,ToGstin:document.consigneeGstin,
 TotalInvoiceValue:'148.000',EwbDate:'02/01/2026 12:30:00 AM',ValidUpto:'30/12/2099 11:59:59 PM',Irn:irn};
const gen={Irn:irn,govt_response:{Irn:irn,Success:'Y',Status:'GENERATED',EwbNo:Number(n)}};
function sample(bill=n){
 const record:TrialRecord&{trialOwner:boolean}={trialOwner:true,invoice,document,source:{irn},revision:2,state:'LOCKED'};
 const calls:string[]=[],writes:string[]=[];
 const read=async()=>({state:'DISPATCH_DRAFTS_VERIFIED',rows:[{code:invoice.code,record}],canPost:true});
 const journal=async (p:Record<string,string>)=>{
  assert.equal(p.previousId,record.trial?.requestId??'');
  assert.equal(JSON.stringify(p).includes(env.HFT_CLEAR_SANDBOX_TOKEN),false);
  record.trial={...p,phase:p.phase as Trial['phase'],number:p.number,lockId:p.lockId,requestId:p.requestId,recordedAt:'',reason:p.reason};
  writes.push(p.phase);
  return {after:record.trial,durable:true,state:'COMMITTED',requestId:p.requestId};
 };
 let cancelled=false;
 const send:typeof fetch=async(url,init)=>{
  assert.equal(init?.redirect,'error');
  assert.ok(String(url).startsWith('https://api-sandbox.clear.in/einv/'));
  calls.push(init?.method+' '+String(url).split('/einv/')[1]);
  if(init?.method==='GET')return Response.json({...lookup,EwbNumber:Number(bill),Irn:record.source?.irn??null,EwbStatus:cancelled?'CANCELLED':'GENERATED'});
  if(String(url).endsWith('/cancel')){
   cancelled=true;
   return Response.json({ewbStatus:'CANCELLED',ewbNumber:Number(bill),gstin:document.consignorGstin,irn,errorDetails:null});
  }
  const body=JSON.parse(String(init?.body));
  assert.equal(body.length,1);
  if(init?.method==='PUT')return Response.json([{ewb_status:'GENERATED',ewb_request:body[0],govt_response:{Success:'Y',Status:'GENERATED',EwbNo:bill}}]);
  assert.equal(body[0].Irn,irn);
  return Response.json([{...gen,govt_response:{...gen.govt_response,EwbNo:Number(bill)}}]);
 };
 return {read,journal,record,send,calls,writes};
}
const generate={...input,operation:'GENERATE' as const,route},cancel={...input,operation:'CANCEL' as const,reason:'DUPLICATE' as const,remark:'Test duplicate',number:n};
test('IRN generation, independent sync, cancellation with preflight and readback',async()=>{
 const {read,journal,send,writes,calls}=sample();
 const go=(p:Parameters<typeof runTrial>[0])=>runTrial(p,env,read,journal,send);
 assert.equal((await go(generate)).status?.issuedAt,'2026-01-02T00:30:00');
 await assert.rejects(go(generate));await assert.rejects(go({...cancel,confirmed:false}));
 await assert.rejects(go({...cancel,number:'123456789015'}));
 assert.equal((await go(cancel)).status?.cancelled,true);
 await assert.rejects(go(cancel));
 assert.deepEqual(writes,['GENERATING','GENERATED','CANCELLING','CANCELLED']);
 const get='GET v1/ewaybill/sync?ewb_number='+n;
 assert.deepEqual(calls,['POST v2/eInvoice/ewaybill',get,get,'POST v2/eInvoice/ewaybill/cancel',get]);
});
test('non-IRN single outward shipment retains goods, tax and separate freight',async()=>{
 const {record,read,journal,send,calls}=sample();delete record.source;
 const req=clearRequest(record,route,true)[0];
 if(!('ItemList' in req))throw Error('Wrong schema');
 assert.equal(req.TotalInvoiceAmount,148);assert.equal(req.ItemList[0].IgstAmt,18);assert.equal(req.OtherAmount,30);
 assert.equal((await runTrial(generate,env,read,journal,send)).status?.number,n);
 assert.equal(calls[0],'PUT bulk/v3/ewaybill/generate');
});
test('wrong branch, missing secrets, real invoices, stock roles, stale locks and unconfirmed requests make no call',async()=>{
 const {record,read,journal,send,calls,writes}=sample();
 for(const patch of [{HFT_CLEAR_SANDBOX_TOKEN:''},{VERCEL_ENV:'production'},{HFT_LIVE_POSTING_ENABLED:'true'},{VERCEL_GIT_COMMIT_REF:'other'},{HFT_CLEAR_SANDBOX_LOCK_ID:'other'}])
  assert.equal((await runTrial(generate,{...env,...patch},read,journal,send)).state,'DISABLED');
 for(const patch of [{lockId:'wrong'},{confirmed:false},{revision:1},{route:{...route,vehicle:''}}])
  await assert.rejects(runTrial({...generate,...patch},env,read,journal,send));
 record.trialOwner=false;await assert.rejects(runTrial(generate,env,read,journal,send));
 record.trialOwner=true;record.document={...document,consignorGstin:'07AAFCD5862R007'};
 await assert.rejects(runTrial(generate,env,read,journal,send));
 assert.deepEqual([calls,writes],[[],[]]);
});
test('a lost reply does not resend, recovery uses the full invoice identity',async()=>{
 const {read,journal,send,writes,calls}=sample();
 await assert.rejects(runTrial(generate,env,read,journal,async()=>{throw Error('timeout');}));
 await assert.rejects(runTrial(generate,env,read,journal,send));
 assert.deepEqual(calls,[]);
 assert.equal((await runTrial({...input,operation:'CHECK',number:n},env,read,journal,send)).status?.number,n);
 assert.deepEqual(writes,['GENERATING','GENERATED']);assert.equal(calls.length,1);
});
test('mismatched, ambiguous, rejected and expired responses never authorize cancellation',async()=>{
 const {record,read,journal,send,writes}=sample();
 for(const patch of [{EwbNo:'123456789014'},{Irn:'wrong'},{FromGstin:'wrong'},{ToGstin:'wrong'},{TotalInvoiceValue:'148.01'},{DocumentDate:'12/03/2026'},{RejectStatus:'Y'},{EwbStatus:'UNKNOWN'},{ErrorDetails:[{}]},{ValidUpto:'31/04/2026 10:00:00 AM'}])
  assert.throws(()=>compareStatus(record,{...lookup,...patch},n));
 assert.throws(()=>generatedNumber(record,[gen,gen]));assert.throws(()=>generatedNumber(record,[{...gen,errorDetails:{}}]));
 assert.throws(()=>cancellationAck(record,n,{ewbStatus:'CANCELLED',gstin:document.consignorGstin,irn,ewbNumber:'123456789013'}));
 assert.throws(()=>cancelPayload(n,'OTHER' as 'OTHERS','anything'));
 await runTrial(generate,env,read,journal,send);
 await assert.rejects(runTrial(cancel,env,read,journal,async()=>Response.json({...lookup,ValidUpto:'02/01/2026 01:00:00 AM'})));
 assert.deepEqual(writes,['GENERATING','GENERATED']);
});

test('unsure cancellation is reconciled with a read, never a second POST',async()=>{
 const {read,journal,send,writes}=sample();
 await runTrial(generate,env,read,journal,send);
 let sent=0;
 const lost:typeof fetch=async(url,init)=>{
  const response=await send(url,init);
  if(init?.method==='POST'){sent++;throw Error('lost');}
  return response;
 };
 await assert.rejects(runTrial(cancel,env,read,journal,lost));
 await assert.rejects(runTrial(cancel,env,read,journal,lost));
 assert.equal((await runTrial({...input,operation:'CHECK',number:n},env,read,journal,lost)).status?.cancelled,true);
 assert.equal(sent,1);
 assert.deepEqual(writes,['GENERATING','GENERATED','CANCELLING','CANCELLED']);
});
test('no provider write without committed local intent or a matching current bill',async()=>{
 const {read,journal,send,calls,writes}=sample();
 await assert.rejects(runTrial(generate,env,read,async()=>({state:'COMMITTED',durable:false}),send));
 assert.equal(calls.length,0);
 await runTrial(generate,env,read,journal,send);
 for(const bad of [Response.json({errorDetails:{}}),new Response('bad',{status:502}),Response.json({...lookup,DocumentNumber:'OTHER'})]){
  await assert.rejects(runTrial(cancel,env,read,journal,async()=>bad));
 }
 assert.deepEqual(writes,['GENERATING','GENERATED']);
});

test('HF188 preserves the full bill across invoice entry, decoded response, request, lookup and cancellation',async()=>{
 for(const bill of ['123456789012','12345678901234','99999999999999']){
  const {read,journal,send,writes,calls,record}=sample(bill);
  const paper={...document,movementReason:'Sale',placeOfSupply:'Gujarat',ewayBillDate:'2026-01-02',ewayBillNo:bill,lines:[{...document.lines[0],productVersion:'V1'}]};
  assert.equal(parseDispatchDocument(paper).ewayBillNo,bill);
  assert.equal(readWayResponse(JSON.stringify({Irn:irn,EwbNo:Number(bill),EwbDt:lookup.EwbDate,EwbValidTill:lookup.ValidUpto}),record).number,bill);
  assert.equal((await runTrial(generate,env,read,journal,send)).status?.number,bill);
  assert.equal(record.trial?.number,bill);
  assert.equal(cancelPayload(bill,'DUPLICATE','Test duplicate').ewbNo,Number(bill));
  if(bill.length===14)await assert.rejects(runTrial({...cancel,number:bill.slice(0,12)},env,read,journal,send));
  assert.equal((await runTrial({...cancel,number:bill},env,read,journal,send)).status?.cancelled,true);
  assert.deepEqual(writes,['GENERATING','GENERATED','CANCELLING','CANCELLED']);
  assert.equal(calls.filter(x=>x.endsWith('ewb_number='+bill)).length,3);
 }
});
test('HF188 recovery uses 14 digits, rejects partial or overlong values and cannot reissue',async()=>{
 const bill='12345678901234';
 const {read,journal,send,calls,writes,record}=sample(bill);
 await assert.rejects(runTrial(generate,env,read,journal,async()=>{throw Error('reply lost');}));
 for(const bad of ['12345678901','1234567890123','123456789012345','01234567890123','1234567890123X',bill+'\n']){
  assert.equal(validWayNumber(bad),false);
  assert.throws(()=>cancelPayload(bad,'DUPLICATE','Test duplicate'));
  assert.throws(()=>generatedNumber(record,[{...gen,govt_response:{...gen.govt_response,EwbNo:bad}}]));
  await assert.rejects(runTrial({...input,operation:'CHECK',number:bad},env,read,journal,send));
 }
 assert.deepEqual(calls,[]);
 assert.equal((await runTrial({...input,operation:'CHECK',number:bill},env,read,journal,send)).status?.number,bill);
 await assert.rejects(runTrial(generate,env,read,journal,send));
 assert.deepEqual(calls,['GET v1/ewaybill/sync?ewb_number='+bill]);
 assert.deepEqual(writes,['GENERATING','GENERATED']);
});
