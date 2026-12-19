import {parseQuantity,formatQuantity} from '../domain/quantity.ts';
import type {Reading} from './accounts-invoice.ts';
import type {InvoiceLine,ReceiptScope} from './receipt-register.ts';
import {reportWorkbook,type ReportSheet} from '../masters/p3-xlsx-transfer.ts';

type Header={supplierId:string;invoiceNumber:string;invoiceDate:string};
type Selection=Header&{quantity:string;lineNumber:string};
export type SavedPurchase=Pick<InvoiceLine,'lineNumber'|'orderedMicro'|'code'|'productVersion'|'uom'|'invoiceDate'|'status'>;
export const sourceCount=(r:Reading)=>r.lines.length||Number(r.facts.count)||0;
export const purchaseKey=(x:Header)=>JSON.stringify([x.supplierId,x.invoiceNumber]);
const unit=(v:string)=>v.trim().toUpperCase();
function quantity(value:string){
 try{return parseQuantity(value).toString();}catch{return '';}
}
export function nextMissing(count:number,saved:number[],current:number){
 const done=new Set(saved);
 for(let index=1;index<=count;index++){
  const n=(current+index-1)%count+1;
  if(!done.has(n))return n;
 }
 return 0;
}
export function purchaseChecks(r:Reading,selected:Selection,itemUnit:string){
 const issues:string[]=[],src=r.lines[+selected.lineNumber-1];
 const f=r.facts;
 if(f.number&&f.number!==selected.invoiceNumber)issues.push('Reference differs from the source.');
 if(f.date&&f.date!==selected.invoiceDate)issues.push('Date differs from the source.');
 if(src?.qty&&(!quantity(src.qty)||quantity(src.qty)!==quantity(selected.quantity)))issues.push('Source quantity is '+src.qty+'. Check the entered quantity.');
 if(src?.unit&&itemUnit&&unit(src.unit)!==unit(itemUnit))issues.push('Source unit '+src.unit+' differs from '+itemUnit+'. Check the pack or unit conversion. No conversion was applied.');
 return issues;
}
export async function existingPurchases(read:(p:unknown,signal:AbortSignal)=>Promise<unknown>,scope:ReceiptScope,header:Header,signal:AbortSignal){
 const matched:SavedPurchase[]=[];
 const numbers=new Set<number>();
 let after='';
 for(let i=0;i<20;i++){
  signal.throwIfAborted();
  const result=await read({action:'INVOICES',...scope,query:header.invoiceNumber.slice(0,80),after},signal) as {state:string;rows:InvoiceLine[]};
  signal.throwIfAborted();
  if(result.state!=='INVOICES_VERIFIED'||!Array.isArray(result.rows)||result.rows.length>101)throw Error('Unable to check existing lines.');
  for(const row of result.rows.slice(0,100)){
   if(!row.invoiceLineId||row.invoiceLineId<=after)throw Error('Invoice list changed. Check again.');
   after=row.invoiceLineId;
   if(row.supplierId!==header.supplierId||row.invoiceNumber!==header.invoiceNumber)continue;
   if(numbers.has(row.lineNumber))throw Error('Duplicate line references. Check the supplier register.');
   numbers.add(row.lineNumber);matched.push(row);
  }
  if(result.rows.length<=100)return matched.sort((a,b)=>a.lineNumber-b.lineNumber);
 }
 throw Error('Too many matching invoice references. Review the register first.');
}
export function purchaseSheets(r:Reading,h:Header,scope:ReceiptScope,saved:SavedPurchase[]):ReportSheet[]{
 const summary=[['Supplier invoice review','Reference information'],['Warehouse',[scope.hostEntity,scope.hostSite,scope.hostWarehouse].join(' / ')],['Page',String(r.page)],
  ['Source supplier',r.doc.consignorName],['Supplier GSTIN',r.facts.seller],['Selected supplier code',h.supplierId],['Invoice on source',r.facts.number],['Entered reference',h.invoiceNumber],
  ['Source date',r.facts.date],['Entered date',h.invoiceDate],['Source total INR',r.facts.total],['IRN',r.facts.irn],['Lines expected',String(sourceCount(r)||'Unknown')],
  ['Use','Manual review only. A saved reference does not establish receipt or QC. No unit conversions inferred.'],
  ...r.warnings.map(w=>['Check',w])];
 const index=new Map(saved.map(x=>[x.lineNumber,x]));
 const ids=[...new Set([...Array.from({length:sourceCount(r)},(_,i)=>i+1),...index.keys()])].sort((a,b)=>a-b);
 const lines=ids.map(n=>{
  const src=r.lines[n-1],x=index.get(n),qty=x?formatQuantity(BigInt(x.orderedMicro)):'';
  const checks=x?purchaseChecks(r,{...h,lineNumber:String(n),quantity:qty,invoiceDate:x.invoiceDate},x.uom):[];
  if(!src)checks.push('Verify details against original.');
  return [String(n),src?.name??'',src?.hsn??'',src?.qty??'',src?.unit??'',x?.code??'',x?.productVersion??'',qty,x?.uom??'',x?.invoiceDate??'',x?.status??'Not registered',checks.join(' '),''];
 });
 return [{name:'Review',review:{widths:[32,90],filter:false},rows:summary},{name:'Lines',review:{widths:[12,33,14,18,14,21,15,18,15,18,21,52,38],answersFrom:12},rows:[['Line','Source item','HSN','Source quantity','Unit','Saved item code','Version','Saved quantity','UOM','Saved date','Status','Check','Accounts response'],...lines]}];
}
export const purchaseWorkbook=(...args:Parameters<typeof purchaseSheets>)=>reportWorkbook(purchaseSheets(...args));
