type Scope={legalEntityId:string;siteId:string;warehouseId:string;roles:string[]};
const manages=(scope:Scope)=>scope.roles.some(r=>r==='STORES_IN_CHARGE'||r==='OWNER_ADMIN');

export function transferDestinations(scopes:Scope[],source:Scope|undefined){
 if(!source||!manages(source))return [];
 return scopes.filter(x=>x.legalEntityId===source.legalEntityId&&x.warehouseId!==source.warehouseId&&manages(x));
}

export function countMatches(row:{row:number;no?:string;code:string;name:string;size:string;catalogueName:string;label:string;location:string;batch:string},query:string){
 const fields=[String(row.row),row.no??'',row.code,row.name,row.size,row.catalogueName,row.label,row.location,row.batch].map(v=>v.toLowerCase());
 // Only normalize references for discovery. Always use the original item code for stock reads.
 const compact=(v:string)=>v.replace(/[\s_‐‑–-]+/gu,'');
 return query.toLowerCase().trim().split(/\s+/).every(part=>{
  const key=compact(part);
  return fields.some(field=>field.includes(part)||(key.length>0&&compact(field).includes(key)));
 });
}

// Use the committed entries only. Never calculate an apparent balance from the requested quantity.
export function transferSnapshot(entries:unknown,sourceId:string,destination:string){
 if(!Array.isArray(entries)||entries.length!==2)return null;
 const source=entries.find(x=>x?.accountId===sourceId);
 const target=entries.find(x=>x?.accountId&&x.accountId!==sourceId&&x.location===destination);
 if(!source||!target||typeof source.location!=='string'||!source.location||
    ![source.afterMicro,target.afterMicro,target.deltaMicro].every(v=>typeof v==='string'&&/^\d{1,19}$/.test(v))||
    target.deltaMicro==='0'||source.deltaMicro!=='-'+target.deltaMicro)return null;
 return {from:source.location as string,fromQty:source.afterMicro as string,to:destination,toQty:target.afterMicro as string};
}

// An older transfer must remain traceable after the transient receipt is gone.
export function shelfReceipt(action:string,result:Record<string,unknown>){
 const {movements,code,productVersion,uom,quantityMicro}=result;
 if(action!=='TRANSFER'||result.stockChanged!==true||!Array.isArray(movements)||movements.length!==2||
    typeof code!=='string'||!code||typeof productVersion!=='string'||!productVersion||typeof uom!=='string'||!uom||
    typeof quantityMicro!=='string'||!(/^[1-9]\d{0,18}$/).test(quantityMicro))return null;
 const source=movements.find(m=>m?.deltaMicro==='-'+quantityMicro);
 const target=movements.find(m=>m?.deltaMicro===quantityMicro);
 if(typeof source?.accountId!=='string'||!source.accountId||typeof target?.accountId!=='string'||!target.accountId||
    typeof target.location!=='string'||!target.location||source.location===target.location)return null;
 const receipt=transferSnapshot(movements,source.accountId,target.location);
 return receipt?{...receipt,code,productVersion,uom,accountId:target.accountId as string}:null;
}

type Receipt=NonNullable<ReturnType<typeof shelfReceipt>>;
type Warehouse={hostEntity:string;hostSite:string;hostWarehouse:string};
export async function readDestination(receipt:Receipt,scope:Warehouse,read:(body:unknown,signal:AbortSignal)=>Promise<unknown>,signal:AbortSignal){
 let after='';
 const cursors:string[]=[];
 const unavailable='Destination stock could not be verified. Check Location balances before taking any action.';
 for(let page=0;page<30;page++){
  signal.throwIfAborted();
  const response=await read({...scope,action:'BALANCES',locationId:receipt.to,query:receipt.code.slice(0,80),after},signal) as {state:string;rows:Record<string,unknown>[]};
  signal.throwIfAborted();
  if(response?.state!=='BALANCES_VERIFIED'||!Array.isArray(response.rows)||response.rows.length>101)throw Error(unavailable);
  for(const row of response.rows.slice(0,100)){
   if(typeof row?.accountId!=='string'||row.accountId<=after)throw Error(unavailable);
   after=row.accountId;
   if(after!==receipt.accountId)continue;
   if(row.code!==receipt.code||row.productVersion!==receipt.productVersion||row.locationId!==receipt.to||
      row.uom!==receipt.uom||row.bucket!=='AVAILABLE'||typeof row.quantityMicro!=='string'||!/^\d{1,19}$/.test(row.quantityMicro)||
      typeof row.batch!=='string'||typeof row.serial!=='string')throw Error(unavailable);
   return {quantity:row.quantityMicro,batch:row.batch,serial:row.serial,cursors};
  }
  if(response.rows.length<=100)break;
  cursors.push(after);
 }
 throw Error(unavailable);
}

// A 101st row signals another page. Only the first 100 rows are rendered.
export function nextDestinationCursor(rows:{accountId:string}[],target:string,cursors:string[]){
 if(!target||rows.length!==101||cursors.length>=29)return '';
 let last=cursors.at(-1)??'';
 for(const row of rows.slice(0,100)){
  if(typeof row?.accountId!=='string'||row.accountId<=last||row.accountId===target)return '';
  last=row.accountId;
 }
 return last;
}
