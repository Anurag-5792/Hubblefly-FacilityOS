/** Bounded read-only multi-model demand from the existing approved BOM reader.
 * No inventory, capacity, reservation, purchasing or production-write authority. */
import {parseQuantity,formatQuantity} from '../domain/quantity.ts';
import {sameScope} from '../roles/role-assignment.ts';
import {assertFreshRequirements} from './management-report.ts';
import type {RequirementsCatalog,RequirementsResult,RequirementsRow,EffectiveModel,ScopeName} from './requirements.ts';
import type {Scope} from '../roles/role-assignment.ts';
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const sha=/^[0-9a-f]{64}$/;
const MAX=9223372036854775807n;
export const PORTFOLIO_LIMIT=6;
export type PortfolioSelection=Readonly<{modelId:string;revisionId:string;units:number}>;
export type PortfolioRow=RequirementsRow&{contributions:{modelId:string;required:string}[]};
export type PortfolioResult={state:'PORTFOLIO_VERIFIED';scope:Scope;scopeName:ScopeName;asOf:string;catalogEpoch:string;
 models:{model:EffectiveModel;units:number;sourceEpoch:string}[];grossLeaf:PortfolioRow[];assemblies:PortfolioRow[];
 stockAdmitted:false;capacity:null;coverage:null;readiness:'NOT_ASSESSABLE'};
export function parsePortfolioSelection(raw:unknown):PortfolioSelection[]{
 if(!Array.isArray(raw)||raw.length<1||raw.length>PORTFOLIO_LIMIT)throw Error('MIS_PORTFOLIO_SELECTION_DENIED');
 const selected=raw.map(x=>{
  if(!x||typeof x!=='object'||Array.isArray(x)||Object.keys(x).length!==3||
   typeof x.modelId!=='string'||!uuid.test(x.modelId)||typeof x.revisionId!=='string'||!uuid.test(x.revisionId)||
   !Number.isSafeInteger(x.units)||x.units<1||x.units>100000)throw Error('MIS_PORTFOLIO_SELECTION_DENIED');
  return {modelId:x.modelId as string,revisionId:x.revisionId as string,units:x.units as number};
 });
 if(new Set(selected.map(x=>x.modelId)).size!==selected.length)throw Error('MIS_PORTFOLIO_DUPLICATE_MODEL');
 return selected;
}
export function assertPortfolioCatalog(expectedEpoch:string,before:RequirementsCatalog,after:RequirementsCatalog){
 if(!sha.test(expectedEpoch)||expectedEpoch==='0'.repeat(64)||before.state!=='CATALOG'||after.state!=='CATALOG'||
  before.stockAdmitted!==false||after.stockAdmitted!==false||before.sourceEpoch!==expectedEpoch||after.sourceEpoch!==expectedEpoch||
  !sameScope(before.scope,after.scope)||JSON.stringify(before.scopeName)!==JSON.stringify(after.scopeName)||
  JSON.stringify(before.models)!==JSON.stringify(after.models)||Date.parse(after.asOf)<Date.parse(before.asOf))
  throw Error('MIS_PORTFOLIO_CATALOG_CHANGED');
}
export function portfolioDemand(catalog:RequirementsCatalog,selected:readonly PortfolioSelection[],initial:readonly RequirementsResult[],fresh:readonly RequirementsResult[],closing:RequirementsCatalog):PortfolioResult{
 const selection=parsePortfolioSelection(selected);
 assertPortfolioCatalog(catalog.sourceEpoch,catalog,closing);
 if(initial.length!==selection.length||fresh.length!==selection.length)throw Error('MIS_PORTFOLIO_SOURCE_INCOMPLETE');
 type Aggregate={row:PortfolioRow;quantity:bigint};
 const leaves=new Map<string,Aggregate>(),assemblies=new Map<string,Aggregate>(),uoms=new Map<string,string>();
 const models:PortfolioResult['models']=[];
 let rows=0;
 for(let i=0;i<selection.length;i++){
  const pick=selection[i],r=assertFreshRequirements(initial[i],fresh[i]),model=catalog.models.find(m=>m.id===pick.modelId);
  if(!model||model.revisionId!==pick.revisionId||JSON.stringify(model)!==JSON.stringify(r.model)||
   !sameScope(catalog.scope,r.scope)||JSON.stringify(catalog.scopeName)!==JSON.stringify(r.scopeName)||r.units!==pick.units||
   Date.parse(r.asOf)<Date.parse(catalog.asOf)||Date.parse(r.asOf)>Date.parse(closing.asOf))throw Error('MIS_PORTFOLIO_SOURCE_CHANGED');
  models.push({model:r.model,units:r.units,sourceEpoch:r.sourceEpoch});
  for(const section of ['grossLeaf','assemblies'] as const){
   const target=section==='grossLeaf'?leaves:assemblies,seen=new Set<string>();
   for(const line of r[section]){
    if(++rows>20000||!line.itemCode||!line.productVersion||!line.uom||
     (section==='grossLeaf'?line.childRevisionId!==null:typeof line.childRevisionId!=='string'||!uuid.test(line.childRevisionId)))
     throw Error('MIS_PORTFOLIO_ROW_DENIED');
    const identity=JSON.stringify([line.itemCode,line.productVersion]),priorUom=uoms.get(identity);
    if(priorUom!==undefined&&priorUom!==line.uom)throw Error('MIS_PORTFOLIO_LITERAL_UOM_CONFLICT');
    uoms.set(identity,line.uom);
    const k=JSON.stringify([line.itemCode,line.productVersion,line.uom,line.childRevisionId]);
    if(seen.has(k))throw Error('MIS_PORTFOLIO_DUPLICATE_ROW');seen.add(k);
    const qty=parseQuantity(line.required),prior=target.get(k),total=(prior?.quantity??0n)+qty;
    if(qty<=0n||total>MAX)throw Error('MIS_PORTFOLIO_QUANTITY_DENIED');
    const contributions=[...(prior?.row.contributions??[]),{modelId:pick.modelId,required:formatQuantity(qty)}];
    target.set(k,{quantity:total,row:{itemCode:line.itemCode,productVersion:line.productVersion,uom:line.uom,
     childRevisionId:line.childRevisionId,required:formatQuantity(total),available:null,shortage:null,contributions}});
   }
  }
 }
 const ordered=(m:Map<string,Aggregate>)=>[...m].sort(([x],[y])=>x.localeCompare(y)).map(([,v])=>v.row);
 return {state:'PORTFOLIO_VERIFIED',scope:catalog.scope,scopeName:catalog.scopeName,asOf:closing.asOf,catalogEpoch:catalog.sourceEpoch,
  models,grossLeaf:ordered(leaves),assemblies:ordered(assemblies),stockAdmitted:false,capacity:null,coverage:null,readiness:'NOT_ASSESSABLE'};
}
