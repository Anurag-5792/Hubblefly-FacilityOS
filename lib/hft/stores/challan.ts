import type {DispatchDocument,DispatchLine} from './dispatch-document.ts';
import type {PostedLine} from './completion.ts';
import {matchesShipment} from './operations-review.ts';

export type InvoiceLink={code:string;number:string;date:string;revision:string;lockId:string;lockedAt:string;lockedBy:string;employer:string;entity:string;site:string;warehouse:string};
export type IssuedChallan={invoiceNumber:string;invoiceDate:string;invoiceRevision:string;invoiceLockId:string;challanId:string;number:string;date:string;releaseId:string;revision:string;issuer:string;employer:string;entity:string;site:string;warehouse:string;code:string};

const taxSpec=/^(IGST|SGST|UTGST):((?:0|[1-9][0-9]?|100)(?:\.[0-9]{1,3})?):((?:0|[1-9][0-9]?|100)(?:\.[0-9]{1,3})?)$/;
function fixed(value:string,places:number){
 const [whole,part='']=value.split('.');
 return BigInt(whole+part.padEnd(places,'0'));
}
export function money(paise:bigint){
 return (paise/100n).toLocaleString('en-IN')+'.'+String(paise%100n).padStart(2,'0');
}
// Amounts use paise. Round each tax separately, with rates in thousandths of a percent.
export function valueLine(line:DispatchLine,supply:boolean){
 if(!/^(0|[1-9]\d{0,14})(\.\d{1,2})?$/.test(line.taxableValue))throw Error('Enter the taxable line value in rupees.');
 const base=fixed(line.taxableValue,2);
 const taxes:{name:string;rate:string;amount:bigint}[]=[];
 if(supply){
  const t=taxSpec.exec(line.taxDetails);
  if(!t||fixed(t[2],3)>(t[1]==='IGST'?100000n:50000n)||fixed(t[3],3)>100000n)throw Error('Check GST and cess percentages.');
  const add=(name:string,rate:string)=>taxes.push({name,rate,amount:(base*fixed(rate,3)+50000n)/100000n});
  if(t[1]!=='IGST')add('CGST',t[2]);
  add(t[1],t[2]);
  if(fixed(t[3],3)>0n)add('Cess',t[3]);
 }else if(line.taxDetails!=='NONE')throw Error('Review the movement type and tax treatment.');
 return {base,taxes,tax:taxes.reduce((t,x)=>t+x.amount,0n)};
}
export function freightPaise(d:DispatchDocument){
 if(!d.freight)return 0n;
 if(!/^(0|[1-9]\d{0,11})(\.\d{1,2})?$/.test(d.freight))throw Error('Check freight.');
 return fixed(d.freight,2);
}
export function challanCheck(d:DispatchDocument):string{
 if(/^HFTD\//i.test(d.documentNumber.trim()))return 'HFTD is reserved for issued delivery challans.';
 if(/^TDC\//i.test(d.documentNumber.trim()))return 'TDC is reserved for generated test challans.';
 if(d.documentType==='ISSUE_CHALLAN')return 'Create a challan from a locked outward invoice.';
 if(d.documentType!=='TAX_INVOICE')return '';
 if(!/^[A-Za-z0-9][A-Za-z0-9/-]{0,15}$/.test(d.documentNumber)||!d.documentDate)return 'Enter an invoice number of up to 16 letters, digits, slashes or hyphens and an invoice date.';
 try{freightPaise(d);}catch{return 'Enter the separate freight charge in rupees and paise.';}
 if(!d.placeOfSupply.trim()||d.transportMode==='NOT_DECIDED')return 'Complete the place of supply and transport mode.';
 if(!d.ewayBillNo&&(d.ewayBillDate||d.ewayBillValidUntil))return 'Include the existing e-way bill number or clear its dates.';
 if(!d.lines.length||d.lines.length>12)return 'Use 1 to 12 goods lines.';
 for(const [i,l] of d.lines.entries()){
  if(!/^(\d{4}|\d{6}|\d{8})$/.test(l.hsn))return 'Line '+(i+1)+' needs a 4, 6 or 8 digit HSN code.';
  if(l.batch||l.serial)return 'Select batches and serials when issuing stock.';
  try{valueLine(l,true);}catch(e){return 'Line '+(i+1)+' · '+(e as Error).message;}
 }
 return '';
}
type BoundPick=PostedLine&{reference?:string;revision?:string;groupRequestId?:string;challan?:IssuedChallan};
type RecordInfo={invoice?:InvoiceLink;challanId?:string;document:DispatchDocument;revision:number;state:string;stockChanged:boolean;releaseId?:string;picks?:BoundPick[];challan?:IssuedChallan};
export function verifiedChallan(record:RecordInfo,code:string,scope:{legalEntityId:string;siteId:string;warehouseId:string}){
 const {document:d,picks:p,challan:c}=record;
 const inv=record.invoice;
 if(!c||d.documentType!=='TAX_INVOICE'||!inv?.lockId||!record.challanId||inv.code!==code||
  inv.number!==d.documentNumber||inv.date!==d.documentDate||inv.revision!==String(record.revision-1)||
  inv.entity!==scope.legalEntityId||inv.site!==scope.siteId||inv.warehouse!==scope.warehouseId||
  c.invoiceNumber!==inv.number||c.invoiceDate!==inv.date||c.invoiceLockId!==inv.lockId||
  c.invoiceRevision!==inv.revision||c.challanId!==record.challanId||c.date<inv.date||
  record.state!=='DISPATCHED'||!record.stockChanged||!record.releaseId||
  c.releaseId!==record.releaseId||c.code!==code||c.revision!==String(record.revision)||!c.issuer||!c.employer||
  c.entity!==scope.legalEntityId||c.site!==scope.siteId||c.warehouse!==scope.warehouseId||
  !/^(?:TDC|HFTD)\/\d{4}\/\d{6}$/.test(c.number)||!/^20\d\d-\d\d-\d\d$/.test(c.date)||
  !p?.length||!matchesShipment(d.lines,p)||challanCheck(d))return null;
 const date=new Date(c.date+'T00:00:00Z');
 if(!Number.isFinite(date.getTime())||date.toISOString().slice(0,10)!==c.date)return null;
 const fy=date.getUTCFullYear()-(date.getUTCMonth()<3?1:0);
 if(!c.number.slice(c.number.indexOf('/')+1).startsWith(String(fy).slice(-2)+String(fy+1).slice(-2)+'/')||c.number.endsWith('/000000'))return null;
 if(!p[0].challan||Object.keys(c).some(k=>p[0].challan?.[k as keyof IssuedChallan]!==c[k as keyof IssuedChallan])||
   p.some(l=>l.reference!==c.number||l.revision!==c.revision||l.groupRequestId!==c.releaseId))return null;
 return c;
}

