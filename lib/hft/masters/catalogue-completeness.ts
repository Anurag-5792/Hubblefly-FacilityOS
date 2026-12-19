import {formatQuantity as quantity} from '../domain/quantity.ts';
import {batteryProperties,batteryRatings,findParam,isBattery,keyName,measureText,parseSpecifications,type Specification} from './item-specification.ts';
import {reportWorkbook} from './p3-xlsx-transfer.ts';

export type CatalogueScope={hostEntity:string;hostSite:string;hostWarehouse:string};
type Version={version_code:string;identity_kind:string;state:string};
export type CatalogueItem={
 code:string;description:string|null;uom:string;tracking:string;active:boolean;version:string;availableMicro:string;
 itemGroups:string[];versions:Version[];specification:Specification|null;
};
export type CatalogueReader=(body:unknown,signal:AbortSignal)=>Promise<unknown>;
const unavailable='Catalogue changed or was incomplete. Refresh the report.';
const tracking=['NONE','BATCH','SERIAL','BATCH_SERIAL'];
const text=(v:unknown)=>typeof v==='string'&&!/[\x00-\x1f\x7f]/.test(v);
const positive=(v:unknown)=>typeof v==='string'&&/^(0|[1-9]\d{0,37})$/.test(v);

function validate(row:unknown,after:string):CatalogueItem{
 if(!row||typeof row!=='object'||Array.isArray(row))throw Error(unavailable);
 const r=row as CatalogueItem;
 if(!text(r.code)||!r.code||r.code<=after||!(r.description===null||text(r.description))||!text(r.uom)||!r.uom||
   !tracking.includes(r.tracking)||typeof r.active!=='boolean'||!positive(r.version)||!positive(r.availableMicro)||
   !Array.isArray(r.itemGroups)||!r.itemGroups.every(v=>text(v)&&!!v.trim())||new Set(r.itemGroups).size!==r.itemGroups.length||
   !Array.isArray(r.versions)||!r.versions.every(v=>v&&text(v.version_code)&&!!v.version_code&&text(v.identity_kind)&&!!v.identity_kind&&text(v.state)&&!!v.state)||
   new Set(r.versions.map(v=>v.version_code)).size!==r.versions.length)throw Error(unavailable);
 return {...r,specification:r.specification==null?null:parseSpecifications(r.specification)};
}

export async function readCatalogue(reader:CatalogueReader,scope:CatalogueScope,signal:AbortSignal){
 async function scan(){
  const items:CatalogueItem[]=[];let after='',lookahead='';
  for(let page=0;page<50;page++){
   signal.throwIfAborted();
   const data=await reader({action:'LIST',...scope,kind:'ITEM',query:'',after,itemGroup:''},signal) as {state:string;kind:string;rows:unknown[]};
   signal.throwIfAborted();
   if(data?.state!=='LIST_VERIFIED'||data.kind!=='ITEM'||!Array.isArray(data.rows)||data.rows.length>101)throw Error(unavailable);
   if(lookahead&&JSON.stringify(data.rows[0])!==lookahead)throw Error(unavailable);
   for(const input of data.rows.slice(0,100)){
    const item=validate(input,after);items.push(item);after=item.code;
   }
   if(data.rows.length<101)return items;
   lookahead=JSON.stringify(data.rows[100]);
  }
  throw Error('More than 5,000 catalogue items. No partial report was produced.');
 }
 const first=await scan();
 if(JSON.stringify(first)!==JSON.stringify(await scan()))throw Error(unavailable);
 return first;
}

const param=(s:Specification,n:string)=>!!findParam(s.ratings,n)||!!findParam(s.properties,n);
const typeOf=(x:CatalogueItem)=>x.specification?.componentType.trim()||'Unclassified';
const inferredType=(x:CatalogueItem)=>[x.description,x.specification?.componentType].join(' ').toLowerCase();
export type CatalogueCheck=ReturnType<typeof checkCatalogue>[number];
export function checkCatalogue(items:CatalogueItem[]){
 if(new Set(items.map(x=>x.code)).size!==items.length)throw Error(unavailable);
 return items.map(item=>{
  const issues:string[]=[],prompts:string[]=[],s=item.specification,activeVersions=item.versions.filter(v=>v.state==='ACTIVE');
  if(!item.active)issues.push('Inactive item');
  if(!activeVersions.length)issues.push('No active stock identity');
  if(!item.itemGroups.length)issues.push('Missing item category');
  if(!s)issues.push('No structured specifications');
  else{
   if(!s.componentType)issues.push('Missing component type');
   if(!s.make)issues.push('Missing make');
   if(!s.model)issues.push('Missing model');
   if(!s.partNumber)issues.push('Missing manufacturer part number');
   if(isBattery(s)){
    for(const field of batteryProperties)if(!findParam(s.properties,field))prompts.push(field);
    for(const [field] of batteryRatings)if(!findParam(s.ratings,field))prompts.push(field);
   }else{
    const kind=inferredType(item);
    if(/\besc\b|speed controller/.test(kind)){
     for(const field of ['Current','Voltage'])if(!param(s,field)&&!s.ratings.some(r=>keyName(r.parameter).includes(keyName(field))))prompts.push(field);
    }else if(/\bmotor\b/.test(kind)){
     for(const field of ['KV','Voltage','Current','Power'])if(!param(s,field)&&!s.ratings.some(r=>keyName(r.parameter).includes(keyName(field))))prompts.push(field);
    }
   }
  }
  const described=inferredType(item);
  if(!s&&/\bbatter(?:y|ies)\b|\blipo\b|\bli-ion\b/.test(described))prompts.push(...batteryProperties,...batteryRatings.map(([name])=>name));
  if(!s&&(/\besc\b|speed controller/.test(described)))prompts.push('Current','Voltage');
  else if(!s&&/\bmotor\b/.test(described))prompts.push('KV','Voltage','Current','Power');
  if(prompts.length)issues.push('Unverified suggested fields');
  const status=!item.active?'Inactive':issues.length?'Needs review':'Complete';
  return {item,activeVersions,issues,prompts,status,type:typeOf(item)};
 });
}

export const emptyCatalogueFilter={query:'',status:'Needs review',type:'All types',tracking:'All tracking'};
export function selectCatalogue(rows:CatalogueCheck[],filter:typeof emptyCatalogueFilter){
 const terms=filter.query.trim().toLowerCase().split(/\s+/).filter(Boolean);
 return rows.filter(row=>{
  const {item,issues,status,type}=row;
  if(filter.status==='Needs review'&&status!=='Needs review'||filter.status==='Complete'&&status!=='Complete'||
    filter.status==='Inactive'&&status!=='Inactive'||filter.status.startsWith('Missing ')&&!issues.includes(filter.status))return false;
  if(filter.status==='No structured specifications'&&!issues.includes('No structured specifications'))return false;
  if(filter.status==='No active stock identity'&&!issues.includes('No active stock identity'))return false;
  if(filter.status==='Unverified suggested fields'&&!issues.includes('Unverified suggested fields'))return false;
  if(filter.type!=='All types'&&type!==filter.type)return false;
  if(filter.tracking!=='All tracking'&&item.tracking!==filter.tracking)return false;
  if(!terms.length)return true;
  const s=item.specification,hay=[item.code,item.description,item.uom,item.tracking,item.itemGroups.join(' '),type,
   s?.make,s?.model,s?.partNumber,...(s?.properties??[]).flatMap(x=>[x.parameter,x.value]),
   ...(s?.ratings??[]).flatMap(x=>[x.parameter,x.value,x.unit]),...(s?.dimensions??[]).flatMap(x=>[x.parameter,x.value,x.unit])].join(' ').toLowerCase();
  return terms.every(term=>hay.includes(term));
 });
}

export function catalogueWorkbook(rows:CatalogueCheck[],scope:CatalogueScope,at:string,filter:typeof emptyCatalogueFilter,total:number){
 const count=(match:(x:CatalogueCheck)=>boolean)=>rows.filter(match).length;
 return reportWorkbook([
  {name:'Scope',review:{widths:[30,86],filter:false},rows:[['Catalogue completeness','Read-only review'],['Company',scope.hostEntity],['Site',scope.hostSite],['Warehouse',scope.hostWarehouse],['Read completed',at+' IST'],['Selection',rows.length+' of '+total+' items'],['Status filter',filter.status],['Type filter',filter.type],['Tracking filter',filter.tracking],['Search',filter.query||'All'],['Rules','Recorded values are evidence. Suggested fields are review prompts only and never inferred values.'],['Stock','Available quantity is the directory value across active identities. It is not authority to issue stock.']]},
  {name:'Summary',numeric:[1],rows:[['Check','Items'],['Selected',String(rows.length)],['Needs review',String(count(x=>x.status==='Needs review'))],['Complete',String(count(x=>x.status==='Complete'))],['Inactive',String(count(x=>x.status==='Inactive'))],['Missing item category',String(count(x=>x.issues.includes('Missing item category')))],['No structured specifications',String(count(x=>x.issues.includes('No structured specifications')))],['No active stock identity',String(count(x=>x.issues.includes('No active stock identity')))],['Unverified suggested fields',String(count(x=>x.prompts.length>0))]]},
  {name:'Items',numeric:[12],rows:[['Code','Description','UOM','Tracking','Active','Master revision','Active stock identities','All stock identities','Item category','Component type','Make','Model','Available quantity','Review status','Recorded issues','Suggested fields to verify','Part number','Properties','Ratings','Dimensions'],
   ...rows.map(({item,activeVersions,issues,prompts,status,type})=>[item.code,item.description??'',item.uom,item.tracking,String(item.active),item.version,activeVersions.map(v=>v.version_code).join(' | '),item.versions.map(v=>v.version_code+':'+v.state).join(' | '),item.itemGroups.join(' / '),type,item.specification?.make??'',item.specification?.model??'',quantity(BigInt(item.availableMicro)),status,issues.join(' | '),prompts.join(' | '),item.specification?.partNumber??'',item.specification?.properties.map(x=>x.parameter+' = '+x.value).join(' | ')??'',measureText(item.specification?.ratings),measureText(item.specification?.dimensions)])]}
 ]);
}
