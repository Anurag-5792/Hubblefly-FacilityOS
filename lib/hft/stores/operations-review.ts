import {parseQuantity,formatQuantity} from '../domain/quantity.ts';
import type {RequiredLine,PostedLine} from './completion.ts';
import type {DispatchLine} from './dispatch-document.ts';

export function receiptReview(delivered:string,accepted:string,remainingMicro:string,tracking:string){
 if(!delivered||!accepted)return {ok:false,message:'Enter delivered and accepted quantities.'};
 try{
  const d=parseQuantity(delivered),a=parseQuantity(accepted),left=BigInt(remainingMicro);
  if(d<=0n||d>left)return {ok:false,message:'Delivery must be positive and within the outstanding quantity.'};
  if(a>d)return {ok:false,message:'Accepted quantity exceeds delivery.'};
  if(tracking.includes('SERIAL')&&(d!==1000000n||(a!==1000000n&&a!==0n)))return {ok:false,message:'Record one serial at a time and accept either zero or one.'};
  return {ok:true,message:'Into stock '+formatQuantity(a)+' · Rejected '+formatQuantity(d-a)+' · Outstanding after QC '+formatQuantity(left-a)};
 }catch{return {ok:false,message:'Check the quantities. Use up to six decimal places.'};}
}

// Component rows may refer to the same identity. Count each bin/lot account only once.
export function assemblyCoverage(lines:RequiredLine[],units:string){
 if(!lines.length||!/^[1-9]\d{0,6}$/.test(units))return null;
 const n=BigInt(units),pool=new Map<string,{code:string;need:bigint;lots:Map<string,bigint>;hold:boolean}>();
 for(const line of lines){
  const key=JSON.stringify([line.code,line.productVersion,line.uom]);
  const p=pool.get(key)??{code:line.code,need:0n,lots:new Map<string,bigint>(),hold:false};
  // Lot restrictions are per-line. Aggregating differently restricted pools could overstate capacity.
  if(line.batch||line.serial)return null;
  p.need+=BigInt(line.quantityMicro);p.hold||=line.held;
  for(const o of line.options){
   const v=BigInt(o.freeMicro);
   if(v<0n||(p.lots.has(o.accountId)&&p.lots.get(o.accountId)!==v))return null;
   p.lots.set(o.accountId,v);
  }
  pool.set(key,p);
 }
 let max:bigint|null=null,limiter='';
 for(const p of pool.values()){
  if(p.need<=0n||p.need%n)return null;
  const free=p.hold?0n:[...p.lots.values()].reduce((a,b)=>a+b,0n);
  const count=free/(p.need/n);
  if(max===null||count<max){max=count;limiter=p.code;}
 }
 return max===null?null:{kits:max.toString(),limiter,short:max<n};
}

export function matchesShipment(lines:DispatchLine[],picks:PostedLine[]){
 if(!Array.isArray(lines)||!lines.length||!Array.isArray(picks)||!picks.length)return false;
 try{
  const seen=new Set<string>(),totals=lines.map(()=>0n);
  for(const p of picks){
   if(p.stockKind!=='DISPATCH'||!Number.isInteger(p.line)||!p.requestId||seen.has(p.requestId)||!p.locationId)return false;
   const l=lines[p.line-1],q=BigInt(p.quantityMicro);
   if(!l||q<=0n||p.code!==l.itemCode||p.productVersion!==l.productVersion||p.uom!==l.uom||
    (l.batch&&l.batch!==p.batch)||(l.serial&&l.serial!==p.serial)||(p.serial&&q!==1000000n))return false;
   totals[p.line-1]+=q;seen.add(p.requestId);
  }
  return lines.every((l,i)=>parseQuantity(l.quantity)===totals[i]);
 }catch{return false;}
}
