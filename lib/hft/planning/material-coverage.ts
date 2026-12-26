import {formatQuantity, parseQuantity} from '../domain/quantity.ts';
import type {PortfolioRow} from './portfolio-demand.ts';

type Identity={itemCode:string;productVersion:string;uom:string};
type Allocation={modelId:string;units:number;protect:number};
type Requirement=PortfolioRow&Identity;
export const materialKey=(r:Identity)=>JSON.stringify([r.itemCode,r.productVersion,r.uom]);
const requireValue=(v:boolean)=>{if(!v)throw Error('Incomplete or inconsistent component snapshot. Refresh planning.');};

// Estimate complete kits from gross leaf demand. Never add ready assemblies to their own components.
// No mutation of the warehouse, holds, reservations, incoming supply or the verified source report.
export function materialCoverage(order:Allocation[],requirements:Requirement[],stock:(Identity&{available:string})[],omitShared=false,excluded:ReadonlySet<string>=new Set()){
 const amounts=new Map<string,bigint>(),targets=new Map<string,number>();
 requireValue(order.length>0&&order.length<=6);
 for(const {modelId,units,protect} of order){
  requireValue(!!modelId&&!targets.has(modelId)&&Number.isSafeInteger(units)&&units>0&&units<=100000&&Number.isSafeInteger(protect)&&protect>=0&&protect<=units);
  targets.set(modelId,units);
 }
 for(const r of stock){
  const key=materialKey(r);requireValue(!amounts.has(key));amounts.set(key,parseQuantity(r.available));
 }
 const parts=new Map<string,{rate:Map<string,bigint>;code:string;free:bigint;shared:boolean;uom:string;version:string}>();
 for(const r of requirements){
  const key=materialKey(r),free=amounts.get(key);
  if(free===undefined)throw Error('Missing stock identity. Refresh planning.');
  requireValue(!parts.has(key)&&r.childRevisionId===null&&r.contributions.length>0);
  const rate=new Map<string,bigint>();let total=0n;
  for(const c of r.contributions){
   const count=BigInt(targets.get(c.modelId)??0),amount=parseQuantity(c.required);
   requireValue(!rate.has(c.modelId)&&amount>0n&&count>0n&&amount%count===0n);
   rate.set(c.modelId,amount/count);total+=amount;
  }
  requireValue(total===parseQuantity(r.required));
  parts.set(key,{rate,free,shared:rate.size>1,code:r.itemCode,version:r.productVersion,uom:r.uom});
 }
 requireValue(parts.size===amounts.size);
 for(const k of excluded)requireValue(parts.has(k));
 const included=[...parts].filter(([k,p])=>!excluded.has(k)&&(!omitShared||!p.shared)).map(([,p])=>p);
 // Reduce the requested quantities to their smallest whole-number mix.
 const gcd=(a:number,b:number):number=>b===0?a:gcd(b,a%b);
 const divisor=order.map(x=>x.units).reduce(gcd);
 const ratio=order.map(x=>x.units/divisor);
 let bundles:bigint|null=null;
 const limiting:string[]=[];
 for(const p of included){
  const perBundle=order.reduce((q,x,i)=>q+BigInt(ratio[i])*(p.rate.get(x.modelId)??0n),0n);
  const capacity=p.free/perBundle;
  if(bundles===null||capacity<bundles){bundles=capacity;limiting.length=0;}
  if(capacity===bundles)limiting.push(p.code+' / '+p.version);
 }
 const rows=order.map(({modelId,units,protect})=>{
  requireValue([...parts.values()].some(p=>p.rate.has(modelId)));
  return {modelId,units,protect,protectedKits:0,covered:0,assessed:included.some(p=>p.rate.has(modelId)),limiter:''};
 });
 // Allocate the requested protected kits first, then the remaining targets in the chosen order.
 // A kit uses every included part. A shortage does not consume pieces for incomplete kits.
 for(const pass of [0,1]){
  for(const row of rows){
   if(!row.assessed)continue;
   let possible=BigInt(pass===0?row.protect:row.units-row.covered);
   for(const p of included){
    const rate=p.rate.get(row.modelId);if(!rate)continue;
    if(p.free/rate<possible){possible=p.free/rate;row.limiter=p.code+' / '+p.version;}
   }
   for(const p of included)p.free-=possible*(p.rate.get(row.modelId)??0n);
   row.covered+=Number(possible);
   if(pass===0)row.protectedKits=row.covered;
  }
 }
 const mixed=rows.every(x=>x.assessed)&&bundles!==null?{
  ratio,counts:ratio.map(n=>BigInt(n)*bundles!),total:BigInt(ratio.reduce((a,b)=>a+b))*bundles,limiting
 }:null;
 return {mixed,rows,shared:[...parts.values()].filter(p=>p.shared).length,
  balances:[...parts.entries()].map(([k,p])=>({code:p.code,version:p.version,uom:p.uom,shared:p.shared,excluded:excluded.has(k)||(omitShared&&p.shared),initial:formatQuantity(amounts.get(k)!),used:formatQuantity(amounts.get(k)!-p.free),remaining:formatQuantity(p.free)}))};
}

