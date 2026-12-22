import {parseSpecifications,type Specification} from '../masters/item-specification.ts';
export type ItemScope={legalEntityId:string;siteId:string;warehouseId:string};
type Result={code:string;description:string|null;version:string;active:boolean;tracking:string;uom:string;specification:Specification|null;
 itemGroups:string[];availableMicro:string;versions:{state:string;version_code:string}[]};
export type Match=Omit<Result,'versions'>&{versions:string[]};
export type StockItem={code:string;description:string|null;productVersion:string;tracking:string;uom:string};
export type ReadItems=(api:'phase1-direct'|'phase1-inventory',command:unknown,signal:AbortSignal)=>Promise<unknown>;
export const changed='The item or version changed. Search again and check its specification.';
const invalid='Incomplete item directory. Refresh the search.';
const present=(x:unknown):x is string=>typeof x==='string'&&!!x.trim()&&!/[\x00-\x1f\x7f]/.test(x);
const scopeFields=(s:ItemScope)=>({hostEntity:s.legalEntityId,hostSite:s.siteId,hostWarehouse:s.warehouseId});
export async function findItems(read:ReadItems,scope:ItemScope,query:string,after:string,signal:AbortSignal,allowBrowse=false){
 const q=query.trim();
 if((!present(q)&&!(allowBrowse&&q===''))||q.length>80)throw Error('Enter a code, name, make, model or rating.');
 signal.throwIfAborted();
 const data=await read('phase1-direct',{action:'LIST',kind:'ITEM',...scopeFields(scope),query:q,after},signal) as {state:string;kind:string;rows:Result[]};
 signal.throwIfAborted();
 if(data?.state!=='LIST_VERIFIED'||data.kind!=='ITEM'||!Array.isArray(data.rows)||data.rows.length>101)throw Error(invalid);
 let cursor=after;
 const rows=data.rows.map((r):Match=>{
  if(!r||!present(r.code)||r.code<=cursor||typeof r.active!=='boolean'||!present(r.uom)||!present(r.version)||
     !['NONE','BATCH','SERIAL','BATCH_SERIAL'].includes(r.tracking)||!(r.description===null||typeof r.description==='string')||
     !Array.isArray(r.versions)||!r.versions.every(v=>v&&present(v.version_code)&&present(v.state))||
     !Array.isArray(r.itemGroups)||!r.itemGroups.every(present)||typeof r.availableMicro!=='string'||!/^\d{1,38}$/.test(r.availableMicro))throw Error(invalid);
  cursor=r.code;
  if(new Set(r.versions.map(v=>v.version_code)).size!==r.versions.length)throw Error(invalid);
  const versions=r.active?r.versions.filter(v=>v.state==='ACTIVE').map(v=>v.version_code):[];
  return {code:r.code,description:r.description,active:r.active,tracking:r.tracking,uom:r.uom,version:r.version,versions,
   itemGroups:r.itemGroups,availableMicro:r.availableMicro,specification:r.specification==null?null:parseSpecifications(r.specification)};
 });
 return {items:rows.slice(0,100),next:rows.length>100?rows[99].code:'',lookahead:rows[100]?.code};
}
// Stock search can return fewer than 100 entries even when the directory matches a make or rating.
export function needsOutwardDirectory(finder:boolean,count:number,query:string){
 return finder&&(count===100||query.trim().length>0);
}
// The stock catalogue has no cursor. Extend the dropdown only from the scoped
// directory. A directory option must still pass checkSelection before use.
export async function outwardExtras(read:ReadItems,scope:ItemScope,query:string,initial:StockItem[],signal:AbortSignal){
 const seen=new Set(initial.map(i=>JSON.stringify([i.code,i.productVersion])));
 const extra:(StockItem&{match:Match})[]=[];
 let after='',expected:string|undefined;
 for(let page=0;page<50;page++){
  const result=await findItems(read,scope,query,after,signal,true);
  signal.throwIfAborted();
  if(expected&&result.items[0]?.code!==expected)throw Error(invalid);
  for(const match of result.items){
   if(!match.active||match.code.length>80)continue;
   for(const productVersion of match.versions){
    if(!seen.has(JSON.stringify([match.code,productVersion]))){
     const {code,description,uom,tracking}=match;
     extra.push({code,description,uom,tracking,productVersion,match});
    }
   }
  }
  if(!result.next)return extra;
  after=result.next;expected=result.lookahead;
 }
 throw Error(invalid);
}
// Revalidate both the approved directory revision and the stock catalogue. Never guess a version.
export async function checkSelection(read:ReadItems,scope:ItemScope,pick:Match,productVersion:string,signal:AbortSignal):Promise<StockItem>{
 if(!pick.active||pick.code.length>80||!pick.versions.includes(productVersion))throw Error(changed);
 const latest=(await findItems(read,scope,pick.code,'',signal)).items.find(x=>x.code===pick.code);
 if(!latest?.active||latest.version!==pick.version||latest.uom!==pick.uom||latest.tracking!==pick.tracking||
    latest.description!==pick.description||!latest.versions.includes(productVersion)||JSON.stringify(latest.specification)!==JSON.stringify(pick.specification))throw Error(changed);
 const r=await read('phase1-inventory',{action:'CATALOG',...scopeFields(scope),query:pick.code},signal) as {state:string;items:StockItem[]};
 signal.throwIfAborted();
 if(r?.state!=='CATALOG_VERIFIED'||!Array.isArray(r.items)||r.items.length>101)throw Error(changed);
 const exact=r.items.slice(0,100).filter(i=>i.code===pick.code&&i.productVersion===productVersion);
 if(exact.length!==1||exact[0].uom!==pick.uom||exact[0].tracking!==pick.tracking||exact[0].description!==pick.description)throw Error(changed);
 return {code:pick.code,productVersion,uom:pick.uom,tracking:pick.tracking,description:pick.description};
}
export function specifications(item:Match){
 const s=item.specification;
 if(!s)return [];
 return [
  ...[['Type',s.componentType],['Make',s.make],['Model',s.model],['Part number',s.partNumber]].filter(([,v])=>v),
  ...s.properties.map(r=>[r.parameter,r.value]),...[...s.dimensions,...s.ratings].map(r=>[r.parameter,r.value+' '+r.unit])
 ];
}
