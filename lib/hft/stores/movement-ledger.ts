import {formatQuantity,formatSignedQuantity} from '../domain/quantity.ts';
import {reportWorkbook} from '../masters/p3-xlsx-transfer.ts';

export type MovementScope={hostEntity:string;hostSite:string;hostWarehouse:string};
export type MovementOperation={requestId:string;action:string;actor:string;operatorId?:string;recordedAt:string;result:Record<string,unknown>};
export type MovementReader=(body:unknown,signal:AbortSignal)=>Promise<unknown>;
type Leg={entryId:string;accountId:string|null;bucket:string;location:string|null;deltaMicro:string;beforeVersion:string|null;afterVersion:string|null;beforeMicro:string|null;afterMicro:string|null;siteId?:string;warehouseId?:string};
const unavailable='Movement history changed or was incomplete. Refresh the report.';
const actions=['OPENING','TRANSFER','WAREHOUSE_TRANSFER','COUNT','RECONCILE_COUNT','INVOICE_LINE','RECEIVE','ISSUE','RETURN','BUILD','SHIP','CONSUME','ASSEMBLE','DISPATCH'];
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/;
const clean=(v:unknown,max=500)=>typeof v==='string'&&v.length<=max&&!/[\x00-\x08\x0b\x0c\x0e-\x1f\x7f]/.test(v);
const micro=(v:unknown)=>typeof v==='string'&&/^-?(0|[1-9]\d{0,37})$/.test(v);
const object=(v:unknown):v is Record<string,unknown>=>!!v&&typeof v==='object'&&!Array.isArray(v);

function validate(input:unknown,after:string):MovementOperation{
 if(!object(input))throw Error(unavailable);const x=input as unknown as MovementOperation;
 if(!clean(x.requestId,36)||!uuid.test(x.requestId)||x.requestId<=after||!actions.includes(x.action)||!clean(x.actor,256)||
   !(x.operatorId===undefined||clean(x.operatorId,128))||!clean(x.recordedAt,64)||!Number.isFinite(Date.parse(x.recordedAt))||!object(x.result))throw Error(unavailable);
 for(const name of ['code','productVersion','uom','locationId','batch','serial','reference','groupRequestId','movementDate']){
  const v=x.result[name];if(v!==undefined&&!clean(v,name==='reference'?256:128))throw Error(unavailable);
 }
 for(const name of ['quantityMicro','varianceMicro']){const v=x.result[name];if(v!==undefined&&!micro(v))throw Error(unavailable);}
 if(x.result.movements!==undefined){
  if(!Array.isArray(x.result.movements)||x.result.movements.length!==2)throw Error(unavailable);
  for(const value of x.result.movements){
   if(!object(value))throw Error(unavailable);
   const account=value.accountId,location=value.location;
   if(!clean(value.entryId,24)||!(account===null||typeof account==='string'&&clean(account,36)&&uuid.test(account))||!clean(value.bucket,40)||
    !(location===null||typeof location==='string'&&clean(location,128))||!micro(value.deltaMicro)||
    !['beforeVersion','afterVersion','beforeMicro','afterMicro'].every(n=>value[n]===null||micro(value[n])))throw Error(unavailable);
  }
 }
 return x;
}

export async function readMovementLedger(reader:MovementReader,scope:MovementScope,signal:AbortSignal){
 async function scan(){
  const rows:MovementOperation[]=[];let after='',lookahead='';
  for(let page=0;page<50;page++){
   signal.throwIfAborted();const data=await reader({action:'HISTORY',...scope,query:'',after},signal) as {state:string;rows:unknown[]};signal.throwIfAborted();
   if(data?.state!=='HISTORY_VERIFIED'||!Array.isArray(data.rows)||data.rows.length>101)throw Error(unavailable);
   if(lookahead&&JSON.stringify(data.rows[0])!==lookahead)throw Error(unavailable);
   for(const input of data.rows.slice(0,100)){const row=validate(input,after);rows.push(row);after=row.requestId;}
   if(data.rows.length<101)return rows;lookahead=JSON.stringify(data.rows[100]);
  }
  throw Error('More than 5,000 operations. No partial report was produced.');
 }
 const first=await scan();if(JSON.stringify(first)!==JSON.stringify(await scan()))throw Error(unavailable);verifyGroups(first);return first;
}

function verifyGroups(rows:MovementOperation[]){
 if(new Set(rows.map(x=>x.requestId)).size!==rows.length)throw Error(unavailable);
 const byId=new Map(rows.map(x=>[x.requestId,x]));
 for(const parent of rows.filter(x=>['BUILD','SHIP'].includes(x.action))){
  const lines=parent.result.lines;if(!Array.isArray(lines)||!lines.length||lines.some(x=>!object(x)||typeof x.requestId!=='string'||!clean(x.requestId,36)||!uuid.test(x.requestId)))throw Error(unavailable);
  const ids=lines.map(x=>String((x as Record<string,unknown>).requestId));if(new Set(ids).size!==ids.length)throw Error(unavailable);
  const expected=parent.action==='BUILD'?new Set(['CONSUME','ASSEMBLE']):new Set(['DISPATCH']);
  for(const id of ids){const child=byId.get(id);if(!child||!expected.has(child.action)||child.result.groupRequestId!==parent.requestId)throw Error(unavailable);}
  const children=rows.filter(x=>x.result.groupRequestId===parent.requestId);if(children.length!==ids.length||children.some(x=>!ids.includes(x.requestId)))throw Error(unavailable);
 }
 for(const child of rows.filter(x=>['CONSUME','ASSEMBLE','DISPATCH'].includes(x.action))){
  const id=child.result.groupRequestId;if(typeof id!=='string'||!clean(id,36)||!uuid.test(id)||!byId.has(id))throw Error(unavailable);
 }
}

export const movementFilter={query:'',kind:'All operations'};
export function movementLabel(action:string){return ({BUILD:'Assembly group',SHIP:'Dispatch group',CONSUME:'Component consumption',ASSEMBLE:'Assembly output',DISPATCH:'Dispatched stock',OPENING:'Opening',RECEIVE:'Inward',ISSUE:'Outward',RETURN:'Return',TRANSFER:'Bin transfer',WAREHOUSE_TRANSFER:'Warehouse transfer',COUNT:'Physical count',RECONCILE_COUNT:'Count reconciliation',INVOICE_LINE:'Invoice line'} as Record<string,string>)[action]??action.replaceAll('_',' ');}
export function selectMovements(rows:MovementOperation[],filter:typeof movementFilter){
 const terms=filter.query.trim().toLowerCase().split(/\s+/).filter(Boolean);
 return rows.filter(row=>{
  const parent=['BUILD','SHIP'].includes(row.action),stock=row.result.stockChanged===true&&!parent;
  const family=filter.kind;
  if(family==='Stock postings'&&!stock||family==='Workflow groups'&&!parent||family==='Manufacturing'&&!['BUILD','CONSUME','ASSEMBLE'].includes(row.action)||
    family==='Dispatch'&&!['SHIP','DISPATCH'].includes(row.action)||family==='Inward'&&row.action!=='RECEIVE'||family==='Outward'&&row.action!=='ISSUE'||
    family==='Returns'&&row.action!=='RETURN'||family==='Transfers'&&!['TRANSFER','WAREHOUSE_TRANSFER'].includes(row.action)||
    family==='Counts'&&!['COUNT','RECONCILE_COUNT'].includes(row.action)||family==='Opening'&&row.action!=='OPENING')return false;
  if(!terms.length)return true;const r=row.result,legs=Array.isArray(r.movements)?r.movements:[];
  const hay=[row.requestId,row.action,movementLabel(row.action),row.actor,row.operatorId,row.recordedAt,r.code,r.productVersion,r.uom,r.locationId,r.batch,r.serial,r.reference,r.groupRequestId,r.movementDate,
    ...legs.flatMap(x=>object(x)?[x.accountId,x.bucket,x.location,x.siteId,x.warehouseId]:[])].join(' ').toLowerCase();
  return terms.every(t=>hay.includes(t));
 });
}

const qty=(v:unknown)=>micro(v)?formatQuantity(BigInt(v as string)):'';
const signed=(v:unknown)=>micro(v)?formatSignedQuantity(BigInt(v as string)):'';
export function movementWorkbook(rows:MovementOperation[],scope:MovementScope,at:string,filter:typeof movementFilter,total:number){
 const legs=rows.flatMap(row=>(Array.isArray(row.result.movements)?row.result.movements:[]).map(value=>({row,value:value as unknown as Leg})));
 const count=(action:string)=>rows.filter(x=>x.action===action).length;
 return reportWorkbook([
  {name:'Scope',review:{widths:[30,88],filter:false},rows:[['Complete movement ledger','Read-only evidence'],['Company',scope.hostEntity],['Site',scope.hostSite],['Warehouse',scope.hostWarehouse],['Read completed',at+' IST'],['Selection',rows.length+' of '+total+' operations'],['Type filter',filter.kind],['Search',filter.query||'All'],['Rule','BUILD and SHIP are workflow groups. Their child operations contain the stock postings and are kept separate to prevent double counting.']]},
  {name:'Summary',numeric:[1],rows:[['Operation','Records'],['Selected',String(rows.length)],['Stock postings',String(rows.filter(x=>x.result.stockChanged===true&&!['BUILD','SHIP'].includes(x.action)).length)],['Movement entries',String(legs.length)],...actions.map(x=>[movementLabel(x),String(count(x))])]},
  {name:'Operations',numeric:[5],rows:[['Request ID','Group request ID','Operation','Item code','Product version','Quantity','UOM','Location','Batch','Serial','Employee','Reference','Movement date','Recorded at','Operator','Stock changed','Movement entries'],...rows.map(x=>{const r=x.result;return [x.requestId,String(r.groupRequestId??''),movementLabel(x.action),String(r.code??''),String(r.productVersion??''),qty(r.varianceMicro??r.quantityMicro),String(r.uom??''),String(r.locationId??''),String(r.batch??''),String(r.serial??''),String(r.employeeId??''),String(r.reference??''),String(r.movementDate??''),x.recordedAt,x.operatorId??'',String(r.stockChanged===true),String(Array.isArray(r.movements)?r.movements.length:0)];})]},
  {name:'Entries',numeric:[7,11,12],rows:[['Request ID','Group request ID','Operation','Item code','Product version','Entry ID','Account ID','Signed quantity','UOM','Bucket','Location','Before quantity','After quantity','Before version','After version','Site','Warehouse'],...legs.map(({row,value})=>[row.requestId,String(row.result.groupRequestId??''),movementLabel(row.action),String(row.result.code??''),String(row.result.productVersion??''),value.entryId,value.accountId??'EXTERNAL',signed(value.deltaMicro),String(row.result.uom??''),value.bucket,value.location??'',signed(value.beforeMicro),signed(value.afterMicro),value.beforeVersion??'',value.afterVersion??'',value.siteId??scope.hostSite,value.warehouseId??scope.hostWarehouse]) ]}
 ]);
}
