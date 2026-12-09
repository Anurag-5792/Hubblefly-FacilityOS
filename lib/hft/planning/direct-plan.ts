import {parseQuantity,formatQuantity} from '../domain/quantity.ts';
import {calculateRequirements,parseRequirementsCatalog,type RequirementsRow} from './requirements.ts';
import {portfolioDemand,parsePortfolioSelection,type PortfolioSelection} from './portfolio-demand.ts';
import type {Scope} from '../roles/role-assignment.ts';
type StockRow={itemCode:string;productVersion:string;uom:string;availableMicro:string};
export type ShortageRow=Omit<RequirementsRow,'available'|'shortage'>&{available:string;shortage:string};
const MAX=9223372036854775807n;
const key=(r:{itemCode:string;productVersion:string;uom:string})=>JSON.stringify([r.itemCode,r.productVersion,r.uom]);
export function directPlan(raw:unknown,scope:Scope,selection:PortfolioSelection[]){
 if(!raw||typeof raw!=='object')throw Error('HF139_SOURCE_DENIED');
 const x=raw as {state:string;catalog:unknown;sources:unknown[];stock:StockRow[]};
 if(x.state!=='PLANNING_SOURCE'||!Array.isArray(x.sources)||!Array.isArray(x.stock)||x.stock.length>10000)throw Error('HF139_SOURCE_DENIED');
 const catalog=parseRequirementsCatalog(x.catalog,scope);
 if(!selection.length){if(x.sources.length||x.stock.length)throw Error('HF139_SOURCE_DENIED');return {catalog,portfolio:null,grossLeaf:[] as ShortageRow[],assemblies:[] as ShortageRow[]};}
 const picks=parsePortfolioSelection(selection);
 if(x.sources.length!==picks.length)throw Error('HF139_SOURCE_DENIED');
 const results=picks.map((p,i)=>calculateRequirements(x.sources[i],scope,p.modelId,p.units));
 const portfolio=portfolioDemand(catalog,picks,results,results,catalog);
 const stock=new Map<string,bigint>();
 for(const r of x.stock){
  if(!r||typeof r.itemCode!=='string'||typeof r.productVersion!=='string'||typeof r.uom!=='string'||typeof r.availableMicro!=='string'||!/^(0|[1-9]\d{0,18})$/.test(r.availableMicro))throw Error('HF139_STOCK_DENIED');
  const k=key(r),q=BigInt(r.availableMicro);if(q>MAX||stock.has(k))throw Error('HF139_STOCK_DENIED');stock.set(k,q);
 }
 const report=(rows:RequirementsRow[]):ShortageRow[]=>rows.map(r=>{const available=stock.get(key(r));if(available===undefined)throw Error('HF139_STOCK_IDENTITY_MISSING');const required=parseQuantity(r.required);return {...r,available:formatQuantity(available),shortage:formatQuantity(required>available?required-available:0n)};});
 return {catalog,portfolio,grossLeaf:report(portfolio.grossLeaf),assemblies:report(portfolio.assemblies)};
}
