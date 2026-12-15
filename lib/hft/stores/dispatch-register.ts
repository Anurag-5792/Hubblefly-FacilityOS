import {formatQuantity} from '../domain/quantity.ts';
import {reportWorkbook,type ReportSheet} from '../masters/p3-xlsx-transfer.ts';
import {freightPaise,valueLine,verifiedChallan,type IssuedChallan} from './challan.ts';
import {lockedSource,linkedReference,wayStatus,type WayRecord} from './eway.ts';
import type {PostedLine} from './completion.ts';
import type {DispatchLine} from './dispatch-document.ts';

export type TraceRow={code:string;record:WayRecord&{
 source?:{irn:string;total?:string;sha256?:string};stockChanged:boolean;releaseId?:string;releasedAt?:string;
 challanId?:string;challan?:IssuedChallan;picks?:PostedLine[];
}};
export type RegisterScope={hostEntity:string;hostSite:string;hostWarehouse:string};
type Read=(p:unknown,signal:AbortSignal)=>Promise<unknown>;
const changed='The dispatch register changed while loading. Refresh and try again.';
export async function readRegister(read:Read,scope:RegisterScope,signal:AbortSignal){
 async function scan(){
  const list:TraceRow[]=[];
  for(let offset=0;offset<2000;offset+=100){
   signal.throwIfAborted();
   const v=await read({action:'DISPATCH_DRAFT_LIST',...scope,query:'',offset:String(offset)},signal) as {state:string;rows:TraceRow[]};
   signal.throwIfAborted();
   if(v.state!=='DISPATCH_DRAFTS_VERIFIED'||!Array.isArray(v.rows)||v.rows.length>101)throw Error('Unable to read the full warehouse dispatch register.');
   for(const x of v.rows.slice(0,100)){
    if(!x?.code||x.code<=(list.at(-1)?.code??'')||!Array.isArray(x.record?.document?.lines))throw Error(changed);
    list.push(x);
   }
   if(v.rows.length<=100)return list;
  }
  throw Error('More than 2,000 documents in this warehouse. No partial report was created.');
 }
 const list=await scan();
 // Re-read every register, including a single page: each API call is its own database snapshot.
 if(JSON.stringify(list)!==JSON.stringify(await scan()))throw Error(changed);
 return list;
}
const dec=(v:bigint)=>(v<0n?'-':'')+String((v<0n?-v:v)/100n)+'.'+String((v<0n?-v:v)%100n).padStart(2,'0');
const amount=(value:string)=>BigInt(value.split('.')[0])*100n+BigInt((value.split('.')[1]??'').padEnd(2,'0'));
const empty=()=>({base:0n,CGST:0n,SGST:0n,UTGST:0n,IGST:0n,Cess:0n});
type TaxAmounts=ReturnType<typeof empty>;
const components=['base','CGST','SGST','UTGST','IGST','Cess'] as const;
const names=['Taxable INR','CGST INR','SGST INR','UTGST INR','IGST INR','Cess INR'];
function amounts(l:DispatchLine){
 const v=valueLine(l,true),t=empty();t.base=v.base;
 for(const x of v.taxes)t[x.name as keyof TaxAmounts]+=x.amount;
 return t;
}
const taxCells=(v:TaxAmounts)=>components.map(k=>dec(v[k]));
const sum=(v:TaxAmounts)=>components.reduce((a,k)=>a+v[k],0n);
export function dispatchReport(rows:TraceRow[],scope:RegisterScope,now:string){
 const invoices=rows.filter(x=>x.record.document.documentType==='TAX_INVOICE');
 const occurrences=new Map<string,number>();
 for(const {record:r} of invoices){
  for(const key of [r.invoice?.lockId,r.releaseId,...(r.picks??[]).map(p=>p.requestId)])if(key)occurrences.set(key,(occurrences.get(key)??0)+1);
 }
 return invoices.map(x=>{
  const {record:r,code}=x,d=r.document,linked=linkedReference(r),ewb=linked?.number||d.ewayBillNo;
  const tax=empty(),issues:string[]=[],checks:string[]=[];
  if(r.state==='DRAFT')issues.push('Invoice is still a draft.');
  else try{lockedSource(r,code,scope);}catch{issues.push('Invoice lock or warehouse mismatch.');}
  if(!d.lines.length)issues.push('No invoice lines.');
  const lines=d.lines.map((l,index)=>{
   try{
    const values=amounts(l);
    for(const k of components)tax[k]+=values[k];
    return values;
   }catch{issues.push('Check values on line '+(index+1)+'.');return null;}
  });
  let freight=0n,calculated=lines.length>0&&lines.every(Boolean);
  try{freight=freightPaise(d);}catch{calculated=false;issues.push('Freight is invalid.');}
  const total=sum(tax)+freight,raw=r.source?.total??'';
  const source=/^(?:0|[1-9]\d{0,14})(?:\.\d{1,2})?$/.test(raw)?amount(raw):null;
  if(raw&&source===null)issues.push('Original total is unreadable.');
  if(calculated&&source!==null&&source!==total)issues.push('Calculated total differs from Accounts.');
  if(source===null&&!raw)checks.push('No Accounts total in the attached source.');
  const dispatched=r.state==='DISPATCHED';
  if(dispatched){
   if(!verifiedChallan(r,code,{legalEntityId:scope.hostEntity,siteId:scope.hostSite,warehouseId:scope.hostWarehouse}))issues.push('Check the link between the challan, invoice and goods issued.');
   const serials=new Set<string>();
   for(const p of r.picks??[]){
    const line=d.lines[p.line-1] as (DispatchLine&{tracking?:string})|undefined;
    const serialKey=JSON.stringify([p.code,p.productVersion,p.serial]);
    if((line?.tracking?.includes('SERIAL')&&!p.serial)||(line?.tracking?.includes('BATCH')&&!p.batch)||(p.serial&&serials.has(serialKey)))issues.push('Check tracking on line '+p.line+'.');
    if(p.serial)serials.add(serialKey);
   }
  }else if(r.stockChanged||r.releaseId||r.picks?.length||r.challan)issues.push('Unexpected posting against an unissued invoice.');
  if([r.invoice?.lockId,r.releaseId,...(r.picks??[]).map(p=>p.requestId)].some(k=>k&&(occurrences.get(k)??0)>1))issues.push('Repeated lock, release or stock movement ID.');
  if(r.eway&&!linked)issues.push('E-way bill reference does not match the invoice.');
  if(ewb)checks.push(linked?.event==='CANCEL'?'E-way bill reported cancelled · unverified.':'External e-way bill is unverified.');
  const status=issues.length?'Check':dispatched?'Issued':'Awaiting issue';
  return {x,lines,tax,freight,total,source,calculated,status,ewb,expiry:wayStatus(r,now),notes:[...new Set([...issues,...checks])]};
 });
}
export type Entry=ReturnType<typeof dispatchReport>[number];
export type Filter={by:'all'|'serial'|'batch'|'item';term:string;from:string;through:string;stage:string};
export const noFilter:Filter={by:'all',term:'',from:'',through:'',stage:''};
export function selectEntries(entries:Entry[],f:Filter){
 const value=f.term.trim();
 return entries.filter(e=>{
  const r=e.x.record,d=r.document;
  if((f.from&&d.documentDate<f.from)||(f.through&&(!d.documentDate||d.documentDate>f.through))||(f.stage&&f.stage!==e.status))return false;
  if(!value)return true;
  if(f.by==='serial')return r.picks?.some(p=>p.serial===value);
  if(f.by==='batch')return r.picks?.some(p=>p.batch===value);
  if(f.by==='item')return d.lines.some(l=>l.itemCode===value);
  return [e.x.code,d.documentNumber,d.consigneeName,r.challan?.number,e.ewb,...(r.ewayHistory??[]).map(t=>t.number),r.source?.irn,...d.lines.map(l=>l.itemCode),
   ...(r.picks??[]).flatMap(p=>[p.serial,p.batch,p.requestId])].some(t=>t?.toLowerCase().includes(value.toLowerCase()));
 });
}
export function summary(entries:Entry[]){
 const issued=entries.filter(r=>r.status==='Issued');
 return {issued:issued.length,amount:issued.reduce((n,e)=>n+e.total,0n),held:entries.filter(e=>e.status==='Check').length,waiting:entries.filter(e=>e.status==='Awaiting issue').length};
}

export function dispatchSheets(entries:Entry[],scope:RegisterScope,now:string,filter:Filter):ReportSheet[]{
 if(!entries.length)throw Error('No matching invoices.');
 const total=summary(entries);
 const overview=[
  ['Singapore test · Dispatch reconciliation','Value'],
  ['Entity',scope.hostEntity],['Site',scope.hostSite],['Warehouse',scope.hostWarehouse],['Loaded at · IST',now.replace('T',' ')],
  ['Invoice date from',filter.from||'All'],['Through',filter.through||'All'],['Stage',filter.stage||'All'],['Find by',filter.by],['Search',filter.term],
  ['Invoices in this file',String(entries.length)],['Issued',String(total.issued)],['Issued value · INR',dec(total.amount)],['Awaiting issue',String(total.waiting)],['Check',String(total.held)],
  ['Basis','Issued value includes only matched stock issues and linked challans. It excludes drafts, pending issues and exceptions.'],
  ['Serial and batch searches','The file contains all lines and movements for each matching invoice. Use Invoices for totals.'],
  ['Evidence','External bill numbers and source files are unverified. The Eway_history tab preserves every recorded correction, extension and cancellation. HFT-OS did not submit or verify any government request.']
 ];
 const invoices=[['Reference','Invoice','Invoice date','Consignee','Seller GSTIN','Buyer GSTIN','Stage','Dispatch state','Challan','Challan date','Release ID','Invoice lock ID','IRN','EWB · unverified','EWB status · IST',
  ...names,'Freight INR','Invoice total INR','Accounts total INR','Difference INR','Issued value INR','Notes','Original SHA256']];
 const goods=[['Reference','Invoice','Line','Item','Version','Item name','Tracking','HSN','Billed quantity','Unit','Tax treatment',...names,'Goods incl. tax INR']];
 const posted=[['Reference','Invoice','Challan','Invoice line','Item','Version','Location','Batch','Serial','Issued quantity','Unit','Movement ID','Release ID','Recorded at','Stage']];
 const ewayHistory=[['Reference','Invoice','Sequence','Event · unverified','E-way bill · unverified','Issued · IST','Valid until · IST','Accounts reference','Reason','Recorded by','Employer','Recorded at','Request ID','Previous request','Root request','Invoice lock ID','Chain check','Government verification','HFT-OS submission']];
 for(const entry of entries){
  const r=entry.x.record,d=r.document,ref=[entry.x.code,d.documentNumber],c=r.challan;
  const {tax,source,total,freight,status,lines}=entry;
  const calc=entry.calculated;
  invoices.push([...ref,d.documentDate,d.consigneeName,d.consignorGstin,d.consigneeGstin,status,r.state,c?.number??'',c?.date??'',r.releaseId??'',r.invoice?.lockId??'',r.source?.irn??'',entry.ewb,entry.expiry,
   ...(calc?[...taxCells(tax),dec(freight),dec(total)]:Array<string>(8).fill('')),source!==null?dec(source):'',calc&&source!==null?dec(total-source):'',status==='Issued'?dec(total):'',entry.notes.join(' '),r.source?.sha256??'']);
  d.lines.forEach((l,index)=>{
   const row=l as DispatchLine&{itemName?:string;tracking?:string},v=lines[index];
   goods.push([...ref,String(index+1),l.itemCode,l.productVersion,row.itemName??'',row.tracking??'',l.hsn,l.quantity,l.uom,l.taxDetails,...(v?[...taxCells(v),dec(sum(v))]:Array<string>(7).fill(''))]);
  });
  for(const p of r.picks??[])posted.push([...ref,c?.number??'',String(p.line),p.code,p.productVersion,p.locationId,p.batch,p.serial,
   formatQuantity(BigInt(p.quantityMicro)),p.uom,p.requestId,r.releaseId??'',r.releasedAt??'',status]);
  const history=r.ewayHistory??(r.eway?[r.eway]:[]),chain=history.length&&linkedReference(r)?'Matched':'Check';
  for(const h of history)ewayHistory.push([...ref,String(h.sequence??0),h.event?({CORRECT:'Entry corrected',EXTEND:'Expiry extended',CANCEL:'Reported cancelled'} as const)[h.event]:'Linked',
   h.number,h.issuedAt,h.validUntil,h.reference??'',h.reason??'',h.recordedBy,h.employer,h.recordedAt,h.requestId,h.previousId??'',h.rootId??h.requestId,h.lockId,chain,'External reference unverified','NOT SUBMITTED BY HFT-OS']);
 }
 return [{name:'Overview',rows:overview},{name:'Invoices',rows:invoices,numeric:Array.from({length:11},(_,i)=>i+15)},
  {name:'Goods',rows:goods,numeric:[2,8,11,12,13,14,15,16,17]},{name:'Stock_issues',rows:posted,numeric:[3,9]},
  {name:'Eway_history',rows:ewayHistory,numeric:[2]}];
}
export function dispatchWorkbook(entries:Entry[],scope:RegisterScope,now:string,filter:Filter){
 return reportWorkbook(dispatchSheets(entries,scope,now,filter));
}
