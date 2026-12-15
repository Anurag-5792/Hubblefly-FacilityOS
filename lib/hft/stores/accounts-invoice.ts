import {emptyDispatchDocument,emptyDispatchLine,type DispatchDocument} from './dispatch-document.ts';
import {freightPaise,valueLine} from './challan.ts';

export type InvoiceFacts={number:string;date:string;seller:string;buyer:string;total:string;count:string;irn:string};
export type Original=InvoiceFacts&{kind:'PDF'|'JSON'|'QR'|'PNG'|'JPG';sha256:string;body:string};
export type ReadLine={name:string;unit:string;qty:string;hsn:string;value:string;tax:string};
export type Reading={page:number;direction:'outward'|'inward'|'unknown';facts:InvoiceFacts;doc:DispatchDocument;lines:ReadLine[];warnings:string[];structured:boolean};
export type Word=[number,number,string];

function blank(page=1):Reading{
 return {page,direction:'unknown',facts:{number:'',date:'',seller:'',buyer:'',total:'',count:'',irn:''},doc:{...emptyDispatchDocument(),documentType:'TAX_INVOICE',movementReason:'Supply against invoice'},lines:[],warnings:[],structured:false};
}
const txt=(v:unknown)=>typeof v==='string'||typeof v==='number'?String(v).trim():'';
const obj=(v:unknown)=>v&&typeof v==='object'&&!Array.isArray(v)?v as Record<string,unknown>:{};
const plain=(s:string)=>s.replaceAll(',','').replace(/^0+(?=\d)/,'');
function price(v:unknown){
 const s=plain(txt(v));
 return /^\d{1,14}(\.\d{1,2})?$/.test(s)?s.split('.')[0]+'.'+(s.split('.')[1]??'').padEnd(2,'0'):'';
}
function date(v:unknown){
 const s=txt(v),m=/^(\d{1,2})[-/]([a-z]{3}|\d\d?)[-/](\d{4}|\d{2})$/i.exec(s);
 const month=m&&isNaN(+m[2])?String('jan feb mar apr may jun jul aug sep oct nov dec'.split(' ').indexOf(m[2].toLowerCase())+1):m?.[2]??'';
 const d=m?[m[3].length===2?'20'+m[3]:m[3],month.padStart(2,'0'),m[1].padStart(2,'0')].join('-'):s;
 return /^20\d\d-\d\d-\d\d$/.test(d)&&Number.isFinite(Date.parse(d))&&new Date(d).toISOString().slice(0,10)===d?d:'';
}
const home=/\bhubb[li]e\s*fly\s+technologies\b/i;
function sync(r:Reading){
 const {doc:d,facts:f}=r;
 d.documentNumber=f.number;d.documentDate=f.date;d.consignorGstin=f.seller;d.consigneeGstin=f.buyer;
 if(home.test(d.consignorName))r.direction='outward';
 else if(home.test(d.consigneeName))r.direction='inward';
 d.lines=r.lines.length?r.lines.map(l=>({...emptyDispatchLine(),hsn:l.hsn,quantity:l.qty,taxableValue:l.value,taxDetails:l.tax||'IGST::0'})):[{...emptyDispatchLine(),taxDetails:'IGST::0'}];
 return r;
}
const invalid=()=>{throw Error('Use an invoice QR or GST invoice JSON. Payment codes, links and unrelated QR codes cannot start an invoice.');};
function unwrap(raw:string):Record<string,unknown>{
 let s=raw.trim();
 const identifiers:Record<string,string>={};
 const collect=(name:string,input:unknown)=>{
  if(input==null||input==='')return;
  const value=name==='Irn'?txt(input).toLowerCase():txt(input);
  if(!value||identifiers[name]&&identifiers[name]!==value)throw Error('Conflicting identifiers in the Accounts file. Check the original.');
  identifiers[name]=value;
 };
 for(let n=0;n<6;n++){
  const jws=/^[\w-]+={0,2}\.([\w-]+={0,2})\.[\w-]+={0,2}$/.exec(s);
  let v;
  try{
   if(jws)s=new TextDecoder('utf-8',{fatal:true}).decode(Uint8Array.from(atob(jws[1].replaceAll('-','+').replaceAll('_','/')),x=>x.charCodeAt(0)));
   v=JSON.parse(s);
  }catch{return invalid();}
  if(Array.isArray(v)){if(v.length!==1)throw Error('Choose one invoice JSON at a time.');v=v[0];}
  const o=obj(v);
  // Some responses carry the IRN and e-way details outside SignedInvoice.
  collect('Irn',o.Irn);collect('Irn',o.IRN);
  for(const key of ['EwbNo','EwbDt','EwbValidTill'])collect(key,o[key]);
  if(o.DocDtls||o.DocNo)return {...o,...identifiers};
  const next=o.SignedInvoice??o.data??o.SignedQRCode;
  if(!next)return invalid();
  s=typeof next==='string'?next:JSON.stringify(next);
 }
 return invalid();
}
const addr=(o:Record<string,unknown>)=>[o.Addr1,o.Addr2,o.Loc,o.Pin].map(txt).filter(Boolean).join(', ');
export function readStructured(raw:string):Reading{
 const v=unwrap(raw),r=blank(),d=r.doc,f=r.facts,head=obj(v.DocDtls),a=obj(v.SellerDtls),b=obj(v.BuyerDtls),ship=obj(v.ShipDtls),road=obj(v.EwbDtls);
 const items=Array.isArray(v.ItemList)?v.ItemList:null;
 if(txt(head.Typ??v.DocTyp).toUpperCase()!=='INV')throw Error('Only a tax invoice can be used. Credit and debit notes are excluded.');
 f.number=txt(head.No??v.DocNo);f.date=date(head.Dt??v.DocDt);
 f.seller=txt(a.Gstin??v.SellerGstin).toUpperCase();f.buyer=txt(b.Gstin??v.BuyerGstin).toUpperCase();
 if(f.buyer==='URP')f.buyer='';
 f.irn=txt(v.Irn??v.IRN).toLowerCase();
 f.total=price(obj(v.ValDtls).TotInvVal??v.TotInvVal);f.count=txt(items?.length??v.ItemCnt);
 if(!/^[A-Za-z0-9][A-Za-z0-9/-]{0,15}$/.test(f.number)||!f.date||!f.total||!/^\d{2}[A-Z0-9]{13}$/.test(f.seller)||
    (f.buyer&&!/^[A-Z0-9]{15}$/.test(f.buyer))||!/^[1-9]\d{0,3}$/.test(f.count)||((!items||f.irn)&&!/^[a-f0-9]{64}$/.test(f.irn)))return invalid();
 d.consignorName=txt(a.LglNm);d.consignorAddress=addr(a);
 d.consigneeName=txt(ship.LglNm)||txt(b.LglNm);d.consigneeAddress=addr(ship)||addr(b);d.placeOfSupply=txt(b.Pos);
 if(addr(ship)&&addr(ship)!==addr(b))r.warnings.push('Ship-to and bill-to differ. Verify the delivery party and its GSTIN before saving.');
 d.transportMode=['NOT_DECIDED','ROAD','RAIL','AIR','SHIP'][Number(road.TransMode)]??'NOT_DECIDED';
 d.vehicleNo=txt(road.VehNo);d.transporterName=txt(road.TransName);d.transporterId=txt(road.TransId);
 d.transportDocumentNo=txt(road.TransDocNo);d.transportDocumentDate=date(road.TransDocDt);
 if(v.EwbNo){
  const number=txt(v.EwbNo),issued=date(txt(v.EwbDt).split(/[T ]/)[0]),end=date(txt(v.EwbValidTill).split(/[T ]/)[0]);
  if(!/^[1-9]\d{11}$/.test(number)||!issued||issued<f.date||(v.EwbValidTill&&(!end||end<issued)))
   throw Error('Check the existing e-way bill number and dates in the Accounts response.');
  d.ewayBillNo=number;d.ewayBillDate=issued;d.ewayBillValidUntil=end;
  r.warnings.push('Existing e-way bill found. Verify the number and dates against Accounts.');
 }
 for(const entry of items??[]){
  const l=obj(entry),rate=txt(l.GstRt),split=Number(l.CgstAmt)>0||Number(l.SgstAmt)>0;
  if(txt(l.IsServ)==='Y')throw Error('Service lines need Accounts review. They cannot be issued from stock.');
  const tax=rate&&Number.isFinite(+rate)?(split?'SGST:'+Number(rate)/2:'IGST:'+rate)+':'+(txt(l.CesRt)||'0'):'';
  r.lines.push({name:txt(l.PrdDesc)||txt(l.Barcde),hsn:txt(l.HsnCd),value:price(l.AssAmt),qty:txt(l.Qty),unit:txt(l.Unit),tax});
 }
 r.structured=true;
 r.warnings.push('Check against Accounts. QR and JSON signatures are not authenticated here.');
 if(!items)r.warnings.push('Summary only. Upload the corresponding invoice for line details or enter each line from the original.');
 return sync(r);
}
export function sourceCheck(f:InvoiceFacts,d:DispatchDocument){
 if((f.number&&f.number.toUpperCase()!==d.documentNumber.toUpperCase())||(f.date&&f.date!==d.documentDate)||(f.seller&&f.seller!==d.consignorGstin)||(f.buyer&&f.buyer!==d.consigneeGstin))return 'Number, date or GSTIN differs from the source. Check the original.';
 if(f.count&&+f.count!==d.lines.length)return 'The source contains '+f.count+' lines. Match all of them before saving.';
 if(f.total){
  try{
   const total=d.lines.reduce((s,l)=>{const v=valueLine(l,true);return s+v.base+v.tax;},freightPaise(d));
   const diff=total-BigInt(f.total.replace('.',''));
   if(diff>50n||diff< -50n)return 'Amounts differ from the Accounts total of ₹'+f.total+'. Check tax and charges before saving.';
  }catch{return 'Complete taxable values, rates and freight to check the source total.';}
 }
 return '';
}
export function combine(summary:Reading,full:Reading){
 const a=summary.facts,b=full.facts;
 if(!b.number||!b.date||!b.total||!b.seller||(a.buyer&&!b.buyer)||!full.lines.length||Object.keys(a).some(k=>{
  const key=k as keyof InvoiceFacts;
  return a[key]&&b[key]&&a[key].toUpperCase()!==b[key].toUpperCase();
 })||+a.count!==full.lines.length)throw Error('Invoice and QR do not match or details are incomplete. Check the invoice number, date, GSTIN, total and lines.');
 const doc={...full.doc};
 for(const field of ['ewayBillNo','ewayBillDate','ewayBillValidUntil'] as const){
  if(summary.doc[field]&&doc[field]&&summary.doc[field]!==doc[field])throw Error('The e-way bill details on the invoice and QR differ.');
  doc[field]||=summary.doc[field];
 }
 return sync({...full,doc,structured:true,warnings:[...full.warnings,...summary.warnings.filter(w=>!w.startsWith('Summary'))],facts:{...b,...a,irn:a.irn||b.irn,buyer:a.buyer||b.buyer}});
}

// Cluster the PDF text layer by baseline before reading columns. Never infer a catalogue identity.
function rows(words:Word[]){
 const groups:Word[][]=[];
 for(const word of [...words].sort((a,b)=>a[1]-b[1])){
  const last=groups.at(-1);
  if(!last||word[1]-last[0][1]>5)groups.push([word]);else last.push(word);
 }
 return groups.map(line=>line.sort((a,b)=>a[0]-b[0]).map(w=>w[2]).join(' ').replace(/\s+/g,' ').trim());
}
function amountInWords(text:string){
 const words=/\bRupees ([a-z -]+?) Only\b/i.exec(text)?.[1];
 if(!words)return;
 const nums='zero one two three four five six seven eight nine ten eleven twelve thirteen fourteen fifteen sixteen seventeen eighteen nineteen'.split(' ');
 const tens='zero ten twenty thirty forty fifty sixty seventy eighty ninety'.split(' ');
 let part=0,sum=0;
 for(const word of words.toLowerCase().split(/[- ]+/)){
  if(nums.includes(word))part+=nums.indexOf(word);
  else if(tens.includes(word))part+=10*tens.indexOf(word);
  else if(word==='hundred')part*=100;
  else if(word==='thousand'||word==='lakh'){sum+=part*(word==='lakh'?100000:1000);part=0;}
  else if(word!=='and')return;
 }
 return sum+part;
}
export function readPage(words:Word[],page:number):Reading{
 const r=blank(page),d=r.doc,f=r.facts,all=rows(words),text=all.join('\n');
 if(/\b(?:credit|debit)\s+note\b/i.test(text.slice(0,200)))throw Error('Choose a tax invoice. Credit and debit notes cannot be issued.');
 const byLabel=(label:RegExp)=>{
  const found=words.find(w=>label.test(w[2]));
  if(!found)return '';
  return words.filter(w=>w[1]>found[1]+5&&w[1]<found[1]+32&&Math.abs(w[0]-found[0])<28).sort((a,b)=>a[1]-b[1])[0]?.[2]??'';
 };
 const header=words.find(w=>/^Invoice No\.?$/i.test(w[2]));
 if(header&&/Consignee\s*\(Ship to\)/i.test(text)){
  const left=rows(words.filter(w=>w[0]<header[0]-3&&w[1]<400));
  const top=left.findIndex(t=>/consignee.*ship to/i.test(t)),bottom=left.findIndex(t=>/buyer.*bill to/i.test(t));
  const party=(a:string[])=>{
   const name=a.shift()??'';
   const gst=a.join(' ').match(/GSTIN(?:\/UIN)?\s*:?\s*([0-9A-Z]{15})\b/i)?.[1]??'';
   const state=a.join(' ').match(/State Name\s*:\s*([^,]+)/i)?.[1]??'';
   return {name,gst,state,address:a.filter(x=>!/^GSTIN|^State Name|^Description of Goods/i.test(x)).join(' ')};
  };
  if(top>0&&bottom>top){
   const seller=party(left.slice(0,top).filter(x=>!/^tax invoice$/i.test(x))),ship=party(left.slice(top+1,bottom)),bill=party(left.slice(bottom+1));
   d.consignorName=seller.name;d.consignorAddress=seller.address;f.seller=seller.gst;
   d.consigneeName=ship.name;d.consigneeAddress=ship.address;f.buyer=ship.gst;d.placeOfSupply=bill.state||ship.state;
   if(bill.name!==ship.name||bill.gst!==ship.gst)r.warnings.push('Bill-to differs from ship-to. Confirm the delivery address, GSTIN and place of supply.');
  }
  f.number=byLabel(/^Invoice No\.?$/i);f.date=date(byLabel(/^Dated$/i));
  f.total=price(text.match(/^Total .*?₹?\s*([\d,]+\.\d\d)$/im)?.[1]);
  const charge=price(text.match(/^Freight(?: Charges)?[^\n]*?\s([\d,]+\.\d\d)$/im)?.[1]);
  if(charge){d.freight=charge;r.warnings.push('Freight is separate from goods. Confirm the printed tax and freight with Accounts.');}
  for(const s of all){
   const m=/^\d+\s+(.+?)\s+(?:(\d{4}|\d{6}|\d{8})\s+)?([\d.]+)\s*%\s+([\d,.]+)\s*([a-z.]+)\s+[\d,.]+\s+[a-z.]+\s+([\d,.]+)$/i.exec(s);
   if(!m)continue;
   const tax=/output\s+igst/i.test(text)?'IGST:'+m[3]+':0':/output\s+cgst/i.test(text)?'SGST:'+Number(m[3])/2+':0':'';
   r.lines.push({name:m[1],hsn:m[2]??'',qty:plain(m[4]),unit:m[5],value:price(m[6]),tax});
  }
  if(r.lines.some(l=>!l.hsn))r.warnings.push('HSN missing on the invoice. Confirm the code with Accounts before locking.');
  if(r.lines.length&&f.total)f.count=String(r.lines.length);
 }else{
  const no=text.match(/Invoice No\.?\s*:?\s*([A-Z0-9][A-Z0-9/-]{2,30})/i)??text.match(/^\s*:\s*([A-Z0-9-]+\/[\w/-]+)/im);
  f.number=no?.[1]??'';
  f.date=date(text.match(/(?:Date|Datte|Dated)\s*:?\s*(\d{1,2}\/\d{1,2}\/\d{4})/i)?.[1]);
  f.total=price(text.match(/(?:^Total |Total Invoice Value[^\n]*?\s)([\d,]+\.\d\d)$/im)?.[1]);
  if(home.test(text)){
   const seller=all.filter(s=>!/original for|^tax invoice/i.test(s));
   d.consignorName=[seller[0],/^(technologies|industries|enterprises|private limited)$/i.test(seller[1])?seller[1]:''].join(' ').trim();
   d.consigneeName=all.find(x=>home.test(x))??'';
   r.direction=home.test(d.consignorName)?'outward':'inward';
  }
  for(const s of all){
   const basic=/^(.+?)\s+([\d,]+\.\d{1,3})\s+[\d,]+\.\d{2}\s+[\d.]+\s*%\s+[\d,.]+\s+\S+$/i.exec(s);
   const withHsn=/^(.+?)\s+(\d{6,8})\s+([\d,.]+)\s*(Nos|pcs|kg|set)\s+[\d,.]+\s+\S+$/i.exec(s);
   if(basic||withHsn)r.lines.push({name:basic?.[1]??withHsn![1],hsn:withHsn?.[2]??'',qty:plain(basic?.[2]??withHsn![3]),unit:withHsn?.[4]??'',value:'',tax:''});
  }
  const wordsTotal=amountInWords(text);
  if(wordsTotal!==undefined&&f.total&&wordsTotal!==Number(f.total))r.warnings.push('Amount in words ₹'+wordsTotal+' differs from numeric total ₹'+f.total+'. Resolve with Accounts.');
  const qty=text.match(/T\.?\s*Qty\s*:\s*(\d+)/i)?.[1],sum=r.lines.reduce((a,l)=>a+Number(l.qty),0);
  if(qty&&sum!==Number(qty))r.warnings.push('Printed quantity '+qty+' differs from line sum '+sum+'. Resolve with the supplier.');
  r.warnings.push('Check the scan against the original, especially the invoice number, date, item names and quantities. Text recognition can change letters and digits.');
 }
 if(!f.number||!r.lines.length)r.warnings.push('Incomplete text layer. Enter missing information from the original.');
 return sync(r);
}
