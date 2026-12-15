import {formatQuantity as q} from '../domain/quantity.ts';
import {reportWorkbook,type ReportSheet} from '../masters/p3-xlsx-transfer.ts';

export type ReceiptScope={hostEntity:string;hostSite:string;hostWarehouse:string};
export type InvoiceLine={invoiceLineId:string;invoiceId:string;supplierId:string;supplierName:string;invoiceNumber:string;invoiceDate:string;status:string;lineNumber:number;code:string;productVersion:string;uom:string;tracking:string;orderedMicro:string;receivedMicro:string;remainingMicro:string};
export type Receipt={requestId:string;operatorId:string;recordedAt:string;locationId:string;batch:string;serial:string;result:{
 action:string;state:string;requestId:string;commandId?:string;stockChanged:boolean;code:string;productVersion:string;uom:string;
 invoiceLineId:string;deliveredMicro:string;quantityMicro:string;rejectedMicro:string;grnId:string;receiptId:string|null;
 physicalReceiptId:string;qcNote:string;movementDate?:string;reference?:string;remarks?:string;photoSha256?:string
}};
type Read=(p:unknown,signal:AbortSignal)=>Promise<unknown>;
const refresh='Receipt history changed or is incomplete. Refresh the report before using these figures.';
export async function readReceipts(read:Read,scope:ReceiptScope,signal:AbortSignal){
 async function scan<T extends {invoiceLineId?:string;requestId?:string}>(action:'INVOICES'|'RECEIPTS'){
  const rows:T[]=[];
  let after='';
  for(let page=0;page<20;page++){
   signal.throwIfAborted();
   const v=await read({action,...scope,after,...(action==='INVOICES'?{query:''}:{})},signal) as {state:string;rows:T[]};
   signal.throwIfAborted();
   if(v.state!==action+'_VERIFIED'||!Array.isArray(v.rows)||v.rows.length>101)throw Error(refresh);
   for(const row of v.rows.slice(0,100)){
    const id=action==='INVOICES'?row.invoiceLineId:row.requestId;
    if(!id||id<=after)throw Error(refresh);
    rows.push(row);after=id;
   }
   if(v.rows.length<=100)return rows;
  }
  throw Error('More than 2,000 invoice lines or receipt lines. A partial report has been withheld.');
 }
 const snapshot=()=>Promise.all([scan<InvoiceLine>('INVOICES'),scan<Receipt>('RECEIPTS')]);
 const first=await snapshot();
 if(JSON.stringify(first)!==JSON.stringify(await snapshot()))throw Error(refresh);
 return reconcileReceipts(...first);
}
function qty(v:string){
 if(typeof v!=='string'||!/^(0|[1-9]\d{0,18})$/.test(v))throw Error(refresh);
 return BigInt(v);
}
export function reconcileReceipts(lines:InvoiceLine[],receipts:Receipt[]){
 const byLine=new Map<string,Receipt[]>(),seen=new Set<string>(),acceptedIds=new Set<string>(),acceptedSerials=new Map<string,number>();
 for(const l of lines){
  if(!l.invoiceLineId||byLine.has(l.invoiceLineId))throw Error(refresh);
  byLine.set(l.invoiceLineId,[]);
 }
 const serialKey=(r:Receipt)=>JSON.stringify([r.result.code,r.serial]);
 for(const r of receipts){
  const group=byLine.get(r.result.invoiceLineId);
  if(!group||!r.requestId||seen.has(r.requestId)||r.result.requestId!==r.requestId)throw Error(refresh);
  seen.add(r.requestId);group.push(r);
  if(r.result.stockChanged){
   if(!r.result.receiptId||acceptedIds.has(r.result.receiptId))throw Error(refresh);
   acceptedIds.add(r.result.receiptId);
   if(r.serial)acceptedSerials.set(serialKey(r),(acceptedSerials.get(serialKey(r))??0)+1);
  }
 }
 return lines.map(line=>{
  const events=byLine.get(line.invoiceLineId)!.sort((a,b)=>a.recordedAt.localeCompare(b.recordedAt));
  const ordered=qty(line.orderedMicro),remaining=qty(line.remainingMicro),registered=qty(line.receivedMicro);
  let delivered=0n,accepted=0n,rejected=0n;
  const notes=new Set<string>(),grns=new Set<string>();
  if(line.status!=='VERIFIED'||!ordered||!line.code||!line.productVersion||!line.uom)notes.add('Check invoice status or item identity');
  for(const r of events){
   const v=r.result,a=qty(v.quantityMicro),d=qty(v.deliveredMicro),b=qty(v.rejectedMicro);
   if(v.code!==line.code||v.productVersion!==line.productVersion||v.uom!==line.uom)throw Error(refresh);
   if(!v.grnId||!v.physicalReceiptId||grns.has(v.grnId)||!v.qcNote)notes.add('Check GRN or QC evidence');
   grns.add(v.grnId);
   if(!d||d!==a+b||v.stockChanged!==(a>0n)||v.action!=='RECEIVE'||v.state!=='COMMITTED'||
      (a>0n?v.commandId!==r.requestId:!!(v.commandId||v.receiptId)))notes.add('Check QC split or stock posting');
   if(!r.locationId||!!r.batch!==line.tracking.includes('BATCH')||!!r.serial!==line.tracking.includes('SERIAL')||
      (r.serial&&(d!==1000000n||(acceptedSerials.get(serialKey(r))??0)>1)))notes.add('Check bin, batch or serial');
   delivered+=d;accepted+=a;rejected+=b;
  }
  if(accepted!==registered||ordered!==registered+remaining)notes.add('Accepted or outstanding quantity differs from the invoice register');
  const status=notes.size?'Check':remaining===0n?'Complete':accepted>0n?'Partial':events.length?'Rejected only':'Awaiting delivery';
  return {line,events,ordered,delivered,accepted,rejected,remaining,registered,status,notes:[...notes]};
 }).sort((a,b)=>b.line.invoiceDate.localeCompare(a.line.invoiceDate)||a.line.invoiceId.localeCompare(b.line.invoiceId)||a.line.lineNumber-b.line.lineNumber);
}
export type ReceiptRow=ReturnType<typeof reconcileReceipts>[number];
export const clearReceipts={term:'',by:'All fields',status:'',from:'',through:''};
export function selectReceipts(rows:ReceiptRow[],f:typeof clearReceipts){
 const term=f.term.trim();
 return rows.filter(({line:l,events,status,rejected,remaining})=>{
  if(f.from&&l.invoiceDate<f.from||f.through&&l.invoiceDate>f.through)return false;
  if(f.status==='QC rejects'?!rejected:f.status==='Outstanding'?!remaining:f.status&&f.status!==status)return false;
  if(!term)return true;
  if(f.by==='Serial')return events.some(r=>r.serial===term);
  if(f.by==='Batch')return events.some(r=>r.batch===term);
  if(f.by==='Item')return l.code===term;
  return [l.supplierId,l.supplierName,l.invoiceNumber,l.code,l.productVersion,l.invoiceLineId,...events.flatMap(r=>
   [r.requestId,r.result.physicalReceiptId,r.result.grnId,r.result.receiptId,r.result.reference,r.locationId,r.serial,r.batch,r.operatorId,r.result.qcNote])]
   .some(v=>v?.toLowerCase().includes(term.toLowerCase()));
 });
}
export function receiptTotals(rows:ReceiptRow[]){
 const sums=new Map<string,{ordered:bigint;delivered:bigint;accepted:bigint;rejected:bigint;remaining:bigint}>();
 for(const r of rows){
  if(r.notes.length)continue;
  const sum=sums.get(r.line.uom)??{ordered:0n,delivered:0n,accepted:0n,rejected:0n,remaining:0n};
  for(const k of ['ordered','delivered','accepted','rejected','remaining'] as const)sum[k]+=r[k];
  sums.set(r.line.uom,sum);
 }
 return Array.from(sums.entries());
}
export function receiptSheets(rows:ReceiptRow[],scope:ReceiptScope,at:string,f:typeof clearReceipts):ReportSheet[]{
 if(!rows.length)throw Error('No matching invoice lines.');
 const prefix=['Invoice','Invoice date','Line','Supplier ID','Supplier','Item','Version','UOM'];
 const fields=(l:InvoiceLine)=>[l.invoiceNumber,l.invoiceDate,String(l.lineNumber),l.supplierId,l.supplierName,l.code,l.productVersion,l.uom];
 return [
  {name:'Overview',rows:[['Receiving reconciliation','Singapore test'],['Warehouse',[scope.hostEntity,scope.hostSite,scope.hostWarehouse].join(' / ')],['Report time IST',at],
   ['Invoice dates',(f.from||'First')+' to '+(f.through||'latest')],['Search',f.by+' · '+(f.term||'All')],['Status',f.status||'All'],
   ['Invoice lines',String(rows.length)],['Excluded from totals',String(rows.filter(r=>r.notes.length).length)],
   ['Basis','All deliveries for matching lines. Rejected units do not reduce the outstanding quantity.'],
   ['Scope','Direct supplier receiving only. Quantities describe receipts, not current on-hand stock.']]},
  {name:'Totals',rows:[['UOM','Ordered','Delivered','Accepted','Rejected','Outstanding'],...receiptTotals(rows).map(([u,s])=>[u,q(s.ordered),q(s.delivered),q(s.accepted),q(s.rejected),q(s.remaining)])],numeric:[1,2,3,4,5]},
  {name:'Invoice_lines',rows:[[...prefix,'Ordered','Delivered','Accepted','Rejected','Outstanding','Registered accepted','Status','Checks','Invoice ID','Invoice line ID'],
   ...rows.map(r=>[...fields(r.line),q(r.ordered),q(r.delivered),q(r.accepted),q(r.rejected),q(r.remaining),q(r.registered),r.status,r.notes.join(' / '),r.line.invoiceId,r.line.invoiceLineId])],numeric:[8,9,10,11,12,13]},
  {name:'GRN_QC',rows:[[...prefix,'Delivery','Date','Bin','Batch','Serial','Delivered','Accepted','Rejected','QC note','Stock changed','Operator','Recorded at','Reference','Remarks','GRN ID','Receipt ID','Request ID','Invoice line ID','Photo SHA-256'],
   ...rows.flatMap(({line,events})=>events.map(r=>{const v=r.result;return [...fields(line),v.physicalReceiptId,v.movementDate??'',r.locationId,r.batch,r.serial,q(qty(v.deliveredMicro)),q(qty(v.quantityMicro)),q(qty(v.rejectedMicro)),v.qcNote,v.stockChanged?'Yes':'No',r.operatorId,r.recordedAt,v.reference??'',v.remarks??'',v.grnId,v.receiptId??'',r.requestId,line.invoiceLineId,v.photoSha256??''];}))],numeric:[13,14,15]}
 ];
}
export const receiptWorkbook=(...args:Parameters<typeof receiptSheets>)=>reportWorkbook(receiptSheets(...args));
