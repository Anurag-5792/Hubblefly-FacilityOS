import {validWayNumber} from './eway-number.ts';
import type {DispatchDocument} from './dispatch-document.ts';
import {freightPaise,valueLine,type InvoiceLink} from './challan.ts';

export type WayReference={number:string;issuedAt:string;validUntil:string;method:'JSON'|'ENTRY'};
export type WayEvent=WayReference&{event:'CORRECT'|'EXTEND'|'CANCEL';reference:string;reason:string};
export type LinkedWay=WayReference&Partial<WayEvent>&{sequence?:number;previousId?:string;rootId?:string;invoiceNumber:string;invoiceDate:string;irn:string;lockId:string;status:'EXTERNAL_UNVERIFIED';recordedAt:string;recordedBy:string;employer:string;requestId:string};
export type WayRecord={invoice?:InvoiceLink;revision:number;state:string;document:DispatchDocument;source?:{irn:string};eway?:LinkedWay;ewayHistory?:LinkedWay[]};
export type Route={distance:string;vehicleType:string;vehicle:string;transporterId:string;transporterName:string;documentNo:string;documentDate:string;fromPlace:string;fromPin:string;toPlace:string;toPin:string;toState:string};
export const newRoute=(d:DispatchDocument):Route=>({
 distance:'',vehicleType:'',vehicle:d.vehicleNo,transporterId:d.transporterId,transporterName:d.transporterName,
 documentNo:d.transportDocumentNo,documentDate:d.transportDocumentDate,fromPlace:'',fromPin:'',toPlace:'',toPin:'',toState:d.consigneeGstin.slice(0,2)
});
export const istNow=(time=Date.now())=>new Date(time+19800000).toISOString().slice(0,19);
function validStamp(s:string){
 if(!/^20\d{2}-\d\d-\d\dT\d\d:\d\d:\d\d$/.test(s))return false;
 const ms=Date.parse(s+'Z');
 return Number.isFinite(ms)&&new Date(ms).toISOString().slice(0,19)===s;
}
export function lockedSource(r:WayRecord,code:string,scope:{hostEntity:string;hostSite:string;hostWarehouse:string}){
 const i=r.invoice,d=r.document;
 if(!i?.lockId||d.documentType!=='TAX_INVOICE'||!['LOCKED','CHALLAN_READY','DISPATCHED'].includes(r.state)||
    i.number!==d.documentNumber||i.date!==d.documentDate||i.code!==code||
    i.entity!==scope.hostEntity||i.site!==scope.hostSite||i.warehouse!==scope.hostWarehouse||
    Number(i.revision)+(r.state==='LOCKED'?0:1)!==r.revision)throw Error('Refresh the dispatch register to verify the locked invoice.');
 return i;
}
export function checkReference(r:WayRecord,x:WayReference,now=istNow()){
 if(!r.invoice||r.state==='DRAFT'||r.document.documentType!=='TAX_INVOICE')return 'Lock the outward tax invoice first.';
 if(!validWayNumber(x.number))return 'Enter a 12- or 14-digit e-way bill number.';
 if(!validStamp(x.issuedAt)||!validStamp(x.validUntil))return 'Enter both dates and times in IST.';
 if(x.issuedAt<r.invoice.date||x.issuedAt>now)return 'Check the issue time against the invoice date and current time.';
 if(x.validUntil<=x.issuedAt)return 'The validity must end after the issue time.';
 const d=r.document;
 if((d.ewayBillNo&&d.ewayBillNo!==x.number)||(d.ewayBillDate&&d.ewayBillDate!==x.issuedAt.slice(0,10))||
    (d.ewayBillValidUntil&&d.ewayBillValidUntil!==x.validUntil.slice(0,10)))return 'This reference differs from the locked invoice.';
 return '';
}
function consistent(r:WayRecord,x:LinkedWay,previous?:LinkedWay){
 const i=r.invoice;
 if(!i||x.status!=='EXTERNAL_UNVERIFIED'||x.lockId!==i.lockId||x.invoiceNumber!==i.number||x.invoiceDate!==i.date||
    x.irn!==(r.source?.irn??''))return false;
 if(!previous)return !x.event&&!x.sequence&&!checkReference(r,x,'2099-12-31T23:59:59');
 return !!x.event&&x.method==='ENTRY'&&x.previousId===previous.requestId&&x.sequence===(previous.sequence??0)+1&&
  x.rootId===(previous.rootId??previous.requestId)&&!eventError(r,previous,x as WayEvent,'2099-12-31T23:59:59');
}
function eventError(r:WayRecord,prior:LinkedWay,next:WayEvent,now:string){
 if(prior.event==='CANCEL'||!['CORRECT','EXTEND','CANCEL'].includes(next.event))return 'This reference is closed.';
 if((next.reason?.trim().length??0)<5||(next.reference?.trim().length??0)<2)return 'Add an Accounts reference and a reason of at least five characters.';
 const same=next.number===prior.number&&next.issuedAt===prior.issuedAt;
 if(next.event==='CORRECT'&&same&&prior.validUntil===next.validUntil)return 'Change at least one value to correct the entry.';
 if(next.event!=='CORRECT'&&!same)return 'Keep the current bill number and issue time.';
 if(next.event==='EXTEND'&&next.validUntil<=prior.validUntil)return 'Enter the later expiry shown by Accounts.';
 if(next.event==='CANCEL'&&next.validUntil!==prior.validUntil)return 'Keep the expiry for a cancelled reference.';
 const preserve=next.event!=='CORRECT'||next.validUntil===prior.validUntil;
 return checkReference(preserve?{...r,document:{...r.document,ewayBillValidUntil:''}}:r,next,now);
}
export function linkedReference(r:WayRecord){
 const x=r.eway;
 if(!x)return null;
 const history=r.ewayHistory??[x],last=history.at(-1);
 if(!last||!history.every((h,n)=>consistent(r,h,history[n-1]))||
    new Set(history.map(h=>h.requestId)).size!==history.length||
    (Object.keys({...last,...x}) as (keyof LinkedWay)[]).some(k=>last[k]!==x[k]))return null;
 return x;
}
export function eventCommand(r:WayRecord,code:string,scope:{hostEntity:string;hostSite:string;hostWarehouse:string},next:WayEvent,requestId:string,now=istNow()){
 const invoice=lockedSource(r,code,scope),prior=linkedReference(r);
 if(!prior)throw Error('Refresh the e-way bill history.');
 const error=eventError(r,prior,next,now);
 if(error)throw Error(error);
 return {...scope,action:'DISPATCH_EWAY_EVENT',kind:'DISPATCH_EWAY_EVENT',requestId,code,lockId:invoice.lockId,expectedVersion:String(r.revision),
  previousId:prior.requestId,event:next.event,reason:next.reason.trim(),reference:next.reference.trim(),
  number:next.number,issuedAt:next.issuedAt,validUntil:next.validUntil};
}
export function wayStatus(r:WayRecord,now=istNow()){
 const x=linkedReference(r);
 if(r.eway&&!x)return 'Check reference';
 if(!x)return r.document.ewayBillNo?'Invoice reference':'No reference';
 if(x.event==='CANCEL')return 'Reported cancelled';
 if(x.validUntil<=now)return 'Past recorded expiry';
 if(x.validUntil.slice(0,10)===now.slice(0,10))return 'Expires today';
 return 'Recorded';
}
function timestamp(value:unknown){
 const raw=String(value??'').trim();
 const m=/^(\d\d)\/(\d\d)\/(20\d\d)\s+(\d{1,2})[:.](\d\d)(?::(\d\d))?(?:\s+(AM|PM))?$/i.exec(raw);
 if(m){
  let h=Number(m[4]);
  if(m[7]){
   if(h<1||h>12)return '';
   h=h%12+(m[7].toUpperCase()==='PM'?12:0);
  }
  return m[3]+'-'+m[2]+'-'+m[1]+'T'+String(h).padStart(2,'0')+':'+m[5]+':'+(m[6]??'00');
 }
 return raw.replace(' ','T');
}
const object=(x:unknown):x is Record<string,unknown>=>!!x&&typeof x==='object'&&!Array.isArray(x);
const dmy=(date:string)=>date.split('-').reverse().join('/');
export function readWayResponse(text:string,r:WayRecord,now=istNow()):WayReference{
 if(text.length>65536)throw Error('Use a response under 64 KB.');
 let raw:unknown;
 try{raw=JSON.parse(text);}catch{throw Error('Choose a readable JSON response.');}
 if(!object(raw))throw Error('Choose a single decoded e-way bill response.');
 const result='data' in raw?raw.data:'Data' in raw?raw.Data:raw;
 if(!object(result)||['error','ErrorDetails','errors'].some(k=>raw[k]||result[k])||
    [raw.status,raw.Status,result.status,result.Status].some(x=>x!=null&&!['1','true','success'].includes(String(x).toLowerCase())))throw Error('Use one successful, decoded response.');
 const fields=(names:string[])=>{
  const values=[...new Set([raw,result].flatMap(obj=>names.map(k=>obj[k]).filter(v=>v!=null&&v!=='').map(v=>{
   if(typeof v!=='string'&&typeof v!=='number')throw Error('Invalid response field.');
   return String(v).trim();
  })))];
  if(values.length>1)throw Error('Conflicting fields in the response.');
  return values[0]??'';
 };
 const irn=fields(['Irn','IRN','irn']).toLowerCase(),number=fields(['docNo','DocNo','invoiceNumber']);
 const date=fields(['docDate','DocDate','invoiceDate']),seller=fields(['fromGstin','SellerGstin','sellerGstin']);
 const d=r.document;
 if((irn&&irn!==r.source?.irn)||(number&&number!==d.documentNumber)||(date&&![d.documentDate,dmy(d.documentDate)].includes(date))||(seller&&seller!==d.consignorGstin))
  throw Error('The response identifies a different invoice.');
 if(!irn&&!(seller&&date&&number))throw Error('No matching IRN or complete invoice identity. Check the original and use manual entry.');
 const ref:WayReference={number:fields(['EwbNo','ewayBillNo','ewbNo']),issuedAt:timestamp(fields(['EwbDt','ewayBillDate','ewbDt'])),validUntil:timestamp(fields(['EwbValidTill','validUpto','ewbValidTill'])),method:'JSON'};
 const message=checkReference(r,ref,now);
 if(message)throw Error(message);
 return ref;
}

export function linkCommand(r:WayRecord,code:string,scope:{hostEntity:string;hostSite:string;hostWarehouse:string},ref:WayReference,requestId:string){
 const inv=lockedSource(r,code,scope),message=checkReference(r,ref);
 if(r.eway||message)throw Error(message||'Check the existing linked reference.');
 return {...scope,kind:'DISPATCH_EWAY',action:'DISPATCH_EWAY_LINK',requestId,code,expectedVersion:String(r.revision),lockId:inv.lockId,
  invoiceNumber:inv.number,invoiceDate:inv.date,irn:r.source?.irn??'',method:ref.method,number:ref.number,issuedAt:ref.issuedAt,validUntil:ref.validUntil};
}

// Decoded test payloads only. No API session, credentials, filing or stock command.
const uqcs:Record<string,string>={NOS:'NOS',PCS:'PCS',PIECES:'PCS',SET:'SET',SETS:'SET',KGS:'KGS',KG:'KGS',GMS:'GMS',MTR:'MTR',METER:'MTR',METRE:'MTR',LTR:'LTR',LITRE:'LTR',BOX:'BOX',BAG:'BAG',ROL:'ROL',ROLL:'ROL',PAIR:'PRS',PRS:'PRS',PACK:'PAC',PAC:'PAC',UNIT:'UNT',UNT:'UNT'};
const rupees=(p:bigint)=>{
 if(p>999999999999999n)throw Error('Amount exceeds the exact export range.');
 return Number(p)/100;
};
function party(name:string,address:string,place:string,pin:string){
 if(!name.trim()||name.length>100||!address.trim()||address.length>240)throw Error('Check invoice party names and addresses before export.');
 if(!place.trim()||place.length>50||!/^[1-9]\d{5}$/.test(pin))throw Error('Enter each city and six-digit PIN.');
 return {name,line1:address.slice(0,120),line2:address.slice(120),place:place.trim(),pin:Number(pin)};
}
export function prepareWayRequest(r:WayRecord,t:Route,confirmed:boolean,now=istNow()){
 const i=r.invoice,d=r.document,irn=r.source?.irn??'';
 if(!i||!i.lockId||i.number!==d.documentNumber||i.date!==d.documentDate||d.documentType!=='TAX_INVOICE'||!['LOCKED','CHALLAN_READY'].includes(r.state))throw Error('Choose a locked invoice before dispatch.');
 if(d.ewayBillNo||r.eway)throw Error('Check the existing e-way bill before preparing another request.');
 if(!confirmed)throw Error('Confirm the route and invoice type.');
 if(!d.lines.length||d.lines.some(l=>!/^(\d{4}|\d{6}|\d{8})$/.test(l.hsn)||l.hsn.startsWith('99')))throw Error('Only goods invoices with item HSN codes are supported.');
 const mode=({ROAD:'1',RAIL:'2',AIR:'3',SHIP:'4'} as Record<string,string>)[d.transportMode];
 const road=mode==='1',vehicle=t.vehicle.toUpperCase().replace(/[\s-]/g,'');
 if(!mode)throw Error('Check the locked transport mode.');
 if(!/^(?:0|[1-9]\d{0,3})$/.test(t.distance)||Number(t.distance)>4000)throw Error('Use a whole distance from 0 to 4,000 km.');
 if(t.transporterId&&!/^\d{2}[0-9A-Z]{13}$/.test(t.transporterId))throw Error('Check the 15-character transporter ID.');
 if(t.transporterName&&(t.transporterName.length<3||t.transporterName.length>100||t.transporterName.includes('"')))throw Error('Check the transporter name.');
 if(road&&(!/^[A-Z0-9]{4,15}$/.test(vehicle)||!['R','O'].includes(t.vehicleType)))throw Error('Enter the vehicle number and choose its type.');
 if(!road||t.documentNo||t.documentDate){
  if(!/^[a-zA-Z0-9/-]{1,15}$/.test(t.documentNo)||!validStamp(t.documentDate+'T00:00:00')||t.documentDate<d.documentDate||t.documentDate>now.slice(0,10))throw Error('Check the transport document number and date against the invoice.');
 }
 for(const [field,value] of [['transporterName',t.transporterName],['transporterId',t.transporterId],['transportDocumentNo',t.documentNo],['transportDocumentDate',t.documentDate],['vehicleNo',t.vehicle]] as const){
  if(d[field]&&d[field]!==value)throw Error('The transport details differ from the locked invoice.');
 }
 if(irn){
  if(!/^[0-9a-f]{64}$/i.test(irn))throw Error('The Accounts IRN is incomplete.');
  return {Irn:irn,Distance:Number(t.distance),TransMode:mode,...t.transporterId&&{TransId:t.transporterId},...t.transporterName&&{TransName:t.transporterName},
   ...t.documentNo&&{TransDocNo:t.documentNo,TransDocDt:dmy(t.documentDate)},...road&&{VehNo:vehicle,VehType:t.vehicleType}};
 }
 // Regular domestic outward supply only. Never infer a tax exemption or an IRN.
 const gst=/^(?!00)\d{2}[A-Z0-9]{13}$/;
 if(!gst.test(d.consignorGstin)||d.consigneeGstin&&!gst.test(d.consigneeGstin))throw Error('Check the GSTIN on the locked invoice.');
 if(!/^(?!00)\d{2}$/.test(t.toState)||d.consigneeGstin&&d.consigneeGstin.slice(0,2)!==t.toState)throw Error('Check the destination state code.');
 const from=party(d.consignorName,d.consignorAddress,t.fromPlace,t.fromPin),to=party(d.consigneeName,d.consigneeAddress,t.toPlace,t.toPin);
 if(from.pin===to.pin&&(Number(t.distance)<1||Number(t.distance)>100))throw Error('Use the actual distance between 1 and 100 km for identical PINs.');
 const fromState=Number(d.consignorGstin.slice(0,2)),toState=Number(t.toState);
 let base=0n,tax=0n;
 const amounts:Record<string,bigint>={CGST:0n,SGST:0n,IGST:0n,Cess:0n};
 const itemList=d.lines.map((l,index)=>{
  const productName=(l as typeof l&{itemName?:string}).itemName||l.itemCode,qtyUnit=uqcs[l.uom.toUpperCase()];
  if(!qtyUnit||productName.length>100||l.itemCode.length>100||!/^\d{1,6}(\.\d{1,2}0*)?$/.test(l.quantity)||Number(l.quantity)<=0||l.hsn.startsWith('0'))throw Error('Check line '+(index+1)+' HSN, name, unit and quantity. No conversion or rounding was applied.');
  const v=valueLine(l,true);
  const rates:Record<string,number>={CGST:0,SGST:0,IGST:0,Cess:0};
  for(const x of v.taxes){
   const key=x.name==='UTGST'?'SGST':x.name;
   rates[key]=Number(x.rate);amounts[key]+=x.amount;
  }
  if((fromState===toState&&rates.IGST>0)||(fromState!==toState&&rates.CGST>0))throw Error('Review state codes and tax type on line '+(index+1)+'.');
  base+=v.base;tax+=v.tax;
  return {productName,productDesc:l.itemCode,hsnCode:Number(l.hsn),quantity:Number(l.quantity),qtyUnit,
   cgstRate:rates.CGST,sgstRate:rates.SGST,igstRate:rates.IGST,cessRate:rates.Cess,cessNonadvol:0,taxableAmount:rupees(v.base)};
 });
 const extra=freightPaise(d);
 return {supplyType:'O',subSupplyType:'1',subSupplyDesc:'',docType:'INV',docNo:i.number,docDate:dmy(i.date),transactionType:1,
  fromGstin:d.consignorGstin,fromTrdName:from.name,fromAddr1:from.line1,fromAddr2:from.line2,fromPlace:from.place,fromPincode:from.pin,fromStateCode:fromState,actFromStateCode:fromState,
  toGstin:d.consigneeGstin||'URP',toTrdName:to.name,toAddr1:to.line1,toAddr2:to.line2,toPlace:to.place,toPincode:to.pin,toStateCode:toState,actToStateCode:toState,
  otherValue:rupees(extra),totalValue:rupees(base),cgstValue:rupees(amounts.CGST),sgstValue:rupees(amounts.SGST),igstValue:rupees(amounts.IGST),
  cessValue:rupees(amounts.Cess),cessNonAdvolValue:0,totInvValue:rupees(base+tax+extra),transporterId:t.transporterId,transporterName:t.transporterName,
  transDocNo:t.documentNo,transMode:mode,transDistance:t.distance,transDocDate:dmy(t.documentDate),vehicleNo:road?vehicle:'',vehicleType:road?t.vehicleType:'',itemList};
}
