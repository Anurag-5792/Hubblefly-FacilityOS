import test from 'node:test';
import assert from 'node:assert/strict';
import {randomUUID} from 'node:crypto';
import {emptyDispatchDocument,emptyDispatchLine} from '../../lib/hft/stores/dispatch-document.ts';
import {eventCommand,istNow,newRoute,prepareWayRequest,wayStatus,linkedReference,linkCommand,readWayResponse,type WayRecord,type LinkedWay} from '../../lib/hft/stores/eway.ts';
import {parsePhase1Command} from '../../lib/hft/live/phase1-direct-contract.ts';
import {readStructured} from '../../lib/hft/stores/accounts-invoice.ts';
const scope={hostEntity:'TEST',hostSite:'SITE',hostWarehouse:'WH'},code='INV-TEST';
const doc={...emptyDispatchDocument(),documentType:'TAX_INVOICE',documentNumber:'TEST/174',documentDate:'2026-10-01',transportMode:'ROAD',
 consignorName:'Synthetic factory',consigneeName:'Synthetic buyer',consignorAddress:'Plant',consigneeAddress:'Office',consignorGstin:'06AAAAA1111A1Z0',consigneeGstin:'27BBBBB1111B1Z0',freight:'10.25',
 lines:[{...emptyDispatchLine(),taxableValue:'100.75',taxDetails:'IGST:18:1',quantity:'1.25',hsn:'8534',itemCode:'TEST-A',uom:'Nos'}]};
const irn='a'.repeat(64);
const inv={code,number:doc.documentNumber,date:doc.documentDate,revision:'2',lockId:randomUUID(),lockedAt:'2026-10-01',lockedBy:'EMP',employer:'TEST',entity:'TEST',site:'SITE',warehouse:'WH'};
const record:WayRecord={invoice:inv,revision:2,state:'LOCKED',document:doc,source:{irn}};
const route={...newRoute(doc),vehicle:'HR-26 AB 1234',distance:'202',vehicleType:'R',fromPlace:'City A',fromPin:'123456',toPlace:'City B',toPin:'234567'};
const now='2026-10-02T12:00:00';
const response={Irn:irn,EwbNo:123456789012,EwbDt:'2026-10-01 10:00:00',EwbValidTill:'2026-10-03 23:59:00'};
test('HF174 · accounts wrapper carries the IRN and existing bill into the invoice without overwriting a different IRN',()=>{
 const head={SellerGstin:doc.consignorGstin,BuyerGstin:doc.consigneeGstin,DocNo:doc.documentNumber,DocTyp:'INV',DocDt:'01/10/2026',TotInvVal:118,ItemCnt:1};
 const raw=JSON.stringify({...response,SignedInvoice:JSON.stringify(head)});
 const r=readStructured(raw);
 assert.equal(r.facts.irn,irn);assert.equal(r.doc.ewayBillNo,'123456789012');assert.equal(r.doc.ewayBillDate,'2026-10-01');assert.equal(r.doc.ewayBillValidUntil,'2026-10-03');
 assert.throws(()=>readStructured(JSON.stringify({...response,data:{...head,IRN:'b'.repeat(64)}})),/Conflicting/);
 assert.throws(()=>readStructured(JSON.stringify({...response,EwbDt:'',data:head})),/existing e-way/);
});
test('HF174 · IRN requests contain transport only and preserve locked fields',()=>{
 const before=JSON.stringify(record);
 assert.deepEqual(prepareWayRequest(record,route,true,now),{Irn:irn,Distance:202,TransMode:'1',VehNo:'HR26AB1234',VehType:'R'});
 for(const [mode,n] of [['RAIL','2'],['AIR','3'],['SHIP','4']]){
  const by={...record,document:{...doc,transportMode:mode}};
  assert.throws(()=>prepareWayRequest(by,route,true,now),/transport document/);
  assert.deepEqual(prepareWayRequest(by,{...route,documentNo:'AW-12',documentDate:'2026-10-02'},true,now),
   {Irn:irn,Distance:202,TransMode:n,TransDocNo:'AW-12',TransDocDt:'02/10/2026'});
 }
 for(const patch of [{state:'DRAFT'},{state:'DISPATCHED'},{source:{irn:'x'}},{document:{...doc,ewayBillNo:'123456789012'}},{document:{...doc,vehicleNo:'OTHER'}}])
  assert.throws(()=>prepareWayRequest({...record,...patch},route,true,now));
 for(const patch of [{distance:''},{distance:'4001'},{distance:'1.5'},{vehicle:'12'},{vehicleType:''},{transporterId:'short'}])
  assert.throws(()=>prepareWayRequest(record,{...route,...patch},true,now));
 assert.throws(()=>prepareWayRequest(record,route,false,now));assert.equal(JSON.stringify(record),before);
});
test('HF174 · regular outward data reconciles each tax in paise and refuses unsupported units or lost precision',()=>{
 const manual={...record,source:undefined},data=prepareWayRequest(manual,route,true,now);
 assert.ok('itemList' in data);
 assert.equal(data.docNo,inv.number);assert.equal(data.totalValue,100.75);assert.equal(data.igstValue,18.14);assert.equal(data.cessValue,1.01);
 assert.equal(data.otherValue,10.25);assert.equal(data.totInvValue,130.15);
 assert.equal(data.itemList[0].qtyUnit,'NOS');assert.equal(data.itemList[0].quantity,1.25);
 for(const line of [{uom:'UNKNOWN'},{quantity:'0.001'},{taxDetails:'SGST:9:0'},{hsn:'9999'}])
  assert.throws(()=>prepareWayRequest({...manual,document:{...doc,lines:[{...doc.lines[0],...line}]}},route,true,now));
 assert.throws(()=>prepareWayRequest(manual,{...route,toPin:route.fromPin},true,now));
});
test('HF174 · reject unbound, failed, conflicting or mistimed responses and convert both clock formats',()=>{
 const read=(v:unknown)=>readWayResponse(JSON.stringify(v),record,now);
 const x=read({Status:1,Data:response});
 assert.deepEqual(x,{method:'JSON',number:'123456789012',issuedAt:'2026-10-01T10:00:00',validUntil:'2026-10-03T23:59:00'});
 for(const bad of [{Irn:''},{Irn:'f'.repeat(64)},{status:0},{EwbNo:123},{EwbDt:'2026-09-01 10:00:00'},{EwbDt:'2026-10-31 00:00:00'},{EwbValidTill:'2026-10-01 09:00:00'},{EwbValidTill:'2026-11-31 09:00:00'},{ewayBillNo:222333444555},{DocNo:'OTHER'}])
  assert.throws(()=>read({...response,...bad}));
 assert.throws(()=>read({status:0,data:response}));
 const withDoc=read({docNo:inv.number,docDate:'01/10/2026',fromGstin:doc.consignorGstin,ewayBillNo:x.number,ewayBillDate:'01/10/2026 12:10:00 AM',validUpto:'05/10/2026 12.20:00 PM'});
 assert.equal(withDoc.issuedAt,'2026-10-01T00:10:00');assert.equal(withDoc.validUntil,'2026-10-05T12:20:00');
 assert.throws(()=>readWayResponse('x'.repeat(65537),record,now));
});
test('HF174 · exact locked revision and scope, display expiry in IST, no mutation payload',()=>{
 const ref=readWayResponse(JSON.stringify(response),record,now),id=randomUUID();
 const request=linkCommand(record,code,scope,ref,id);
 assert.deepEqual(parsePhase1Command(request),request);
 for(const patch of [{document:doc},{payload:'{}'},{number:'x'},{irn:'wrong'},{method:'VERIFIED'}])assert.throws(()=>parsePhase1Command({...request,...patch}));
 assert.throws(()=>linkCommand(record,code,{...scope,hostWarehouse:'OTHER'},ref,id));
 assert.throws(()=>linkCommand({...record,revision:3},code,scope,ref,id));
 const eway:LinkedWay={...request,status:'EXTERNAL_UNVERIFIED',recordedAt:now,recordedBy:'EMP',employer:'TEST'};
 const saved={...record,eway};
 assert.equal(wayStatus(saved,now),'Recorded');
 assert.equal(wayStatus(saved,istNow(Date.parse('2026-10-02T18:30:00Z'))),'Expires today');
 assert.equal(wayStatus(saved,eway.validUntil),'Past recorded expiry');
 assert.equal(linkedReference({...saved,eway:{...eway,lockId:randomUUID()}}),null);
 assert.throws(()=>linkCommand(saved,code,scope,ref,id));
});

test('HF176 e-way reference chains reject missing links, wrong scope and reactivation',()=>{
 const root:LinkedWay={...linkCommand(record,code,scope,readWayResponse(JSON.stringify(response),record,now),randomUUID()),status:'EXTERNAL_UNVERIFIED',recordedAt:now,recordedBy:'EMP',employer:'TEST'};
 const saved={...record,eway:root};
 const extension={number:root.number,issuedAt:root.issuedAt,method:'ENTRY' as const,event:'EXTEND' as const,validUntil:'2026-10-05T15:00:00',reason:'Extended externally',reference:'Accounts file 1'};
 const command=eventCommand(saved,code,scope,extension,randomUUID(),now);
 assert.deepEqual(parsePhase1Command(command),command);
 assert.throws(()=>parsePhase1Command({...command,status:'APPROVED'}));
 assert.throws(()=>eventCommand(saved,code,scope,{...extension,validUntil:root.validUntil},randomUUID(),now));
 assert.throws(()=>eventCommand(saved,code,{...scope,hostSite:'XX'},extension,randomUUID(),now));
 const next={...root,...extension,sequence:1,previousId:root.requestId,rootId:root.requestId,requestId:command.requestId};
 const full={...record,eway:next,ewayHistory:[root,next]};
 assert.equal(wayStatus(full,now),'Recorded');
 assert.equal(wayStatus({...full,ewayHistory:[next]},now),'Check reference');
 const closed={...next,sequence:2,event:'CANCEL' as const,previousId:next.requestId,requestId:randomUUID()};
 const end={...record,eway:closed,ewayHistory:[root,next,closed]};
 assert.equal(wayStatus(end,now),'Reported cancelled');
 assert.throws(()=>eventCommand(end,code,scope,extension,randomUUID(),now));
});
