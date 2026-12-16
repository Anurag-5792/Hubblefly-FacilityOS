import {validWayNumber} from './eway-number.ts';
import {valueLine,freightPaise} from './challan.ts';
import {prepareWayRequest,istNow,checkReference,linkedReference,type WayRecord,type Route} from './eway.ts';

export const reasons={DUPLICATE:'Duplicate',DATA_ENTRY_MISTAKE:'Data entry error',ORDER_CANCELLED:'Order cancelled',OTHERS:'Other'};
export type Reason=keyof typeof reasons;
export type Trial={phase:'GENERATING'|'GENERATED'|'CANCELLING'|'CANCELLED';number:string;lockId:string;requestId:string;recordedAt:string;reason:string};
export type TrialRecord=WayRecord&{trial?:Trial};
export const synthetic=(r:WayRecord)=>/^TEST-[A-Z0-9-]{1,11}$/.test(r.document.documentNumber)
 &&r.document.consignorGstin==='06AAFCD5862R017'&&r.document.consigneeGstin==='24AAFCD5862R005';
export function cancelPayload(number:string,reason:Reason,remark:string){
 if(!validWayNumber(number)||!Object.hasOwn(reasons,reason)||typeof remark!=='string'||!/^[\x20-\x7e]{5,100}$/.test(remark.trim()))
  throw Error('Choose a reason and enter 5 to 100 plain-text characters.');
 return {ewbNo:Number(number),cancelRsnCode:reason,cancelRmrk:remark.trim()};
}
const date=(s:string)=>s.split('-').reverse().join('/');
const paise=(v:bigint)=>Number(v)/100;
export function clearRequest(r:WayRecord,t:Route,confirmed:boolean,now=istNow()){
 const p=prepareWayRequest(r,t,confirmed,now);
 if('Irn' in p&&p.Irn)return [p];
 if(!('itemList' in p)||!p.itemList)throw Error('Missing goods.');
 const d=r.document;
 if(!d.consigneeGstin)throw Error('The test connector requires a registered buyer.');
 if(!p.transporterName)throw Error('Enter a transporter name for Clear.');
 const SellerDtls={Gstin:p.fromGstin,LglNm:p.fromTrdName,Addr1:p.fromAddr1,Addr2:p.fromAddr2,Loc:p.fromPlace,Pin:String(p.fromPincode),Stcd:p.fromGstin.slice(0,2)};
 const BuyerDtls={Gstin:p.toGstin,LglNm:p.toTrdName,Addr1:p.toAddr1,Addr2:p.toAddr2,Loc:p.toPlace,Pin:String(p.toPincode),Stcd:p.toGstin.slice(0,2),Pos:p.toGstin.slice(0,2)};
 return [{DocumentNumber:p.docNo,DocumentDate:p.docDate,DocumentType:'INV',SupplyType:'Outward',SubSupplyType:'Supply',TransactionType:'Regular',
  SellerDtls,BuyerDtls,DispDtls:{...SellerDtls,Nm:p.fromTrdName},ExpShipDtls:BuyerDtls,
  TransMode:({ROAD:'Road',RAIL:'Rail',AIR:'Air',SHIP:'Ship'} as Record<string,string>)[d.transportMode],Distance:Number(p.transDistance),
  ...p.transporterId&&{TransId:p.transporterId},...p.transporterName&&{TransName:p.transporterName},
  ...p.transDocNo&&{TransDocNo:p.transDocNo,TransDocDt:p.transDocDate},...p.vehicleNo&&{VehNo:p.vehicleNo,VehType:p.vehicleType==='R'?'REGULAR':'ODC'},
  TotalInvoiceAmount:p.totInvValue,TotalCgstAmount:p.cgstValue,TotalSgstAmount:p.sgstValue,TotalIgstAmount:p.igstValue,TotalCessAmount:p.cessValue,
  TotalCessNonAdvolAmount:0,TotalAssessableAmount:p.totalValue,OtherAmount:p.otherValue,
  ItemList:p.itemList.map((item,i)=>{
   const v=valueLine(d.lines[i],true),tax=(name:string)=>paise(v.taxes.find(t=>t.name===name)?.amount??0n);
   return {SlNo:i+1,IsServc:'N',ProdName:item.productName,PrdDesc:item.productDesc,HsnCd:String(item.hsnCode),Qty:item.quantity,Unit:item.qtyUnit,
    AssAmt:item.taxableAmount,IgstRt:item.igstRate,CgstRt:item.cgstRate,SgstRt:item.sgstRate,CesRt:item.cessRate,
    IgstAmt:tax('IGST'),CgstAmt:tax('CGST'),SgstAmt:tax('SGST')+tax('UTGST'),CesAmt:tax('Cess'),TotItemVal:paise(v.base+v.tax)};
  })}];
}
type Obj=Record<string,unknown>;
function object(v:unknown):Obj{
 if(!v||typeof v!=='object'||Array.isArray(v))throw Error('Expected one decoded response.');
 const x=v as Obj;
 for(const k of ['ErrorDetails','errorDetails','error_details','error','errors','Errors','Error','ErrorCode','error_code'])
  if(x[k]!=null&&!(Array.isArray(x[k])&&x[k].length===0))throw Error('The provider returned an error. Check the original response.');
 return x;
}
function single(x:Obj,...names:string[]){
 const values=new Set(names.filter(k=>x[k]!=null).map(k=>{
  if(typeof x[k]!=='string'&&typeof x[k]!=='number')throw Error('Unexpected response field.');
  return String(x[k]);
 }));
 if(values.size>1)throw Error('Conflicting response fields.');
 return [...values][0]??'';
}
function time(v:unknown){
 const s=String(v),m=/^(\d{2})\/(\d{2})\/(20\d{2}) (\d{1,2}):(\d\d):(\d\d)(?: (AM|PM))?$/i.exec(s);
 if(!m)return s.replace(' ','T');
 let h=Number(m[4]);
 if(m[7]){
  if(h<1||h>12)throw Error('Invalid clock time.');
  h=h%12+(m[7].toUpperCase()==='PM'?12:0);
 }
 return m[3]+'-'+m[2]+'-'+m[1]+'T'+String(h).padStart(2,'0')+':'+m[5]+':'+m[6];
}
export function generatedNumber(r:WayRecord,data:unknown){
 if(!Array.isArray(data)||data.length!==1)throw Error('Expected one generation result.');
 const x=object(data[0]),g=object(x.govt_response),irn=r.source?.irn;
 if(g.Success!=='Y'||g.Status!=='GENERATED'||x.ewb_status!=null&&x.ewb_status!=='GENERATED')throw Error('Generation was not acknowledged.');
 if(irn){
  if(x.Irn!==irn||single(g,'Irn','IRN')!==irn)throw Error('Different IRN.');
 }else{
  const q=object(x.ewb_request);
  if(q.DocumentType!=='INV'||q.DocumentNumber!==r.document.documentNumber||q.DocumentDate!==date(r.document.documentDate)||
    object(q.SellerDtls).Gstin!==r.document.consignorGstin||object(q.BuyerDtls).Gstin!==r.document.consigneeGstin)throw Error('Invoice mismatch.');
 }
 const n=single(g,'EwbNo','EwbNumber');
 if(!validWayNumber(n))throw Error('No usable bill number.');
 return n;
}
export function cancellationAck(r:WayRecord,n:string,v:unknown){
 const x=object(v);
 if(!validWayNumber(n)||x.ewbStatus!=='CANCELLED'||x.gstin!==r.document.consignorGstin||single(x,'ewbNumber','ewbNo')!==n||
   (x.irn??'')!==(r.source?.irn??''))throw Error('Cancellation acknowledgement does not match.');
}
function money(v:unknown){
 const s=String(v);
 if(!/^\d{1,14}(?:\.\d{1,2}0*)?$/.test(s))throw Error('Check invoice total in the response.');
 const [w,f='']=s.split('.');
 return BigInt(w+f.padEnd(2,'0').slice(0,2));
}
// Comparing an uploaded file is local evidence only. It never creates an official status.
export function compareStatus(r:WayRecord,data:unknown,expected:string,now=istNow()){
 const x=object(data),d=r.document,n=single(x,'EwbNumber','EwbNo'),irn=r.source?.irn??'';
 if(!r.invoice||r.invoice.number!==d.documentNumber||r.invoice.date!==d.documentDate||n!==expected||!expected||x.DocumentType!=='INV'||x.DocumentNumber!==d.documentNumber||x.DocumentDate!==date(d.documentDate)
  ||!d.consignorGstin||x.FromGstin!==d.consignorGstin||x.UserGstin!==d.consignorGstin||x.ToGstin!==(d.consigneeGstin||'URP')
  ||single(x,'Irn','IRN')!==irn)throw Error('Bill number, parties, document or IRN do not match the locked invoice.');
 if(x.RejectStatus==='Y'||(x.RejectStatus!=null&&x.RejectStatus!=='N')||(x.EwbStatus!=='GENERATED'&&x.EwbStatus!=='CANCELLED')
  ||(x.EwbStatus==='GENERATED'&&x.CancelDate))throw Error('The provider did not return a usable bill status.');
 const total=d.lines.reduce((sum,line)=>{const v=valueLine(line,true);return sum+v.base+v.tax;},freightPaise(d));
 if(money(x.TotalInvoiceValue)!==total)throw Error('Invoice totals differ. Check tax and freight.');
 const ref={number:n,issuedAt:time(x.EwbDate),validUntil:time(x.ValidUpto),method:'JSON' as const};
 const error=checkReference({...r,document:{...d,ewayBillValidUntil:''}},ref,now);
 if(error)throw Error(error);
 const linked=linkedReference(r);
 if(r.eway&&!linked||linked&&(linked.number!==n||linked.issuedAt!==ref.issuedAt))throw Error('The linked reference differs.');
 const cancelled=x.EwbStatus==='CANCELLED';
 return {...ref,cancelled,expired:ref.validUntil<=now,expiryChanged:!!(linked?linked.validUntil!==ref.validUntil:d.ewayBillValidUntil&&d.ewayBillValidUntil!==ref.validUntil.slice(0,10)),
  cancellationChanged:!!linked&&(linked.event==='CANCEL')!==cancelled};
}
