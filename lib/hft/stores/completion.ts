import {formatQuantity,parseQuantity} from '../domain/quantity.ts';

export type PickOption={accountId:string;version:string;locationId:string;batch:string;serial:string;freeMicro:string};
export type RequiredLine={tracking?:string;line:number;code:string;name:string;productVersion:string;uom:string;quantityMicro:string;held:boolean;options:PickOption[];batch:string;serial:string};
export type CompletionPlan={invoice?:{lockId:string;number:string;revision:string};challanId?:string;scope:string[];revision:string;code:string;reference:string;consignee:string;lines:RequiredLine[];locations:string[];output?:{tracking:string;name:string;productVersion:string;quantityMicro:string;uom:string;revisionNo:number}};
export type PostedLine={code:string;name:string;productVersion:string;locationId:string;batch:string;serial:string;uom:string;quantityMicro:string;requestId:string;stockKind:string;line:number};
export const selectionKey=(line:number,id:string)=>line+'-'+id;
export const humanQty=(q:string)=>formatQuantity(BigInt(q));

// A single source is unambiguous. Multiple bins, lots or serials require the operator to choose.
export function suggestedPicks(lines:RequiredLine[]){
 const used=new Map<string,bigint>(),input:Record<string,string>={};
 for(const line of lines){
  if(line.options.length!==1||line.held)continue;
  const o=line.options[0],remaining=BigInt(o.freeMicro)-(used.get(o.accountId)??0n);
  const q=BigInt(line.quantityMicro);
  if(remaining>=q){
   input[selectionKey(line.line,o.accountId)]=formatQuantity(q);
   used.set(o.accountId,(used.get(o.accountId)??0n)+q);
  }
 }
 return input;
}
export function reviewPicks(lines:RequiredLine[],input:Record<string,string>){
 const picks:{line:string;accountId:string;version:string;quantity:string}[]=[];
 const used=new Map<string,bigint>();
 const errors:Record<number,string>={};
 for(const line of lines){
  let sum=0n,capacity=0n;
  const required=BigInt(line.quantityMicro);
  for(const opt of line.options){
   capacity+=BigInt(opt.freeMicro);
   const quantity=input[selectionKey(line.line,opt.accountId)]?.trim();
   if(!quantity)continue;
   let value:bigint;
   try{value=parseQuantity(quantity);}
   catch{errors[line.line]='Enter a positive quantity with up to six decimals.';continue;}
   if(!value)continue;
   if(opt.serial&&value!==1000000n)errors[line.line]='Select one unit per serial.';
   const total=(used.get(opt.accountId)??0n)+value;
   if(total>BigInt(opt.freeMicro))errors[line.line]='This stock is over-allocated. Check the other lines too.';
   used.set(opt.accountId,total);sum+=value;
   picks.push({line:String(line.line),accountId:opt.accountId,version:opt.version,quantity:formatQuantity(value)});
  }
  if(line.held)errors[line.line]='Stock is on hold.';
  else if(capacity<required)errors[line.line]='Short by '+formatQuantity(required-capacity)+' '+line.uom+' in eligible stock.';
  else if(!errors[line.line]&&sum!==required)errors[line.line]=sum>required?'Over the required quantity.':'Select '+formatQuantity(required-sum)+' '+line.uom+' more.';
 }
 return {picks,errors,ready:lines.length>0&&picks.length>0&&picks.length<=512&&!Object.keys(errors).length};
}

// Dispatch requires deliberate selection of every tracked identity, even with one candidate.
export function dispatchInputs(lines:RequiredLine[]){
 return suggestedPicks(lines.filter(l=>!l.tracking?.includes('BATCH')&&!l.tracking?.includes('SERIAL')&&!l.options.some(o=>o.serial||o.batch)));
}
export function captureSerial(line:RequiredLine,input:Record<string,string>,raw:string){
 const serial=raw.trim(),matches=line.options.filter(o=>serial&&o.serial===serial&&BigInt(o.freeMicro)>=1000000n);
 if(line.held||matches.length!==1)return {error:'Serial unavailable for this line. Check the item, version, stock and warehouse.'};
 const account=matches[0].accountId;
 if(Object.entries(input).some(([key,q])=>key.endsWith('-'+account)&&q==='1'))return {error:'This serial has already been selected.'};
 const count=line.options.filter(o=>input[selectionKey(line.line,o.accountId)]==='1').length;
 if(BigInt(count)*1000000n>=BigInt(line.quantityMicro))return {error:'All serials for this line are already selected.'};
 return {error:'',key:selectionKey(line.line,account)};
}
