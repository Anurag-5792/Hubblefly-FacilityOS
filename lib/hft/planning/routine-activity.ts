/** Read only: authorized HISTORY searches, no new database operation or write.
 * Counts committed routine RECEIVE/ISSUE, not opening, count corrections, dispatch groups or legacy tests. */
export type RoutineScope={legalEntityId:string;siteId:string;warehouseId:string};
export type RoutineRow={requestId:string;action:'RECEIVE'|'ISSUE';recordedAt:string;code:string;uom:string;quantityMicro:string;operator:string};
export type RoutineActivity={since:string;asOf:string;window:string;inward:number;outward:number;rows:RoutineRow[]};
type Reader=(body:unknown,signal:AbortSignal)=>Promise<unknown>;
const bad='Routine activity could not be completely verified. Refresh or use operation history.';
const guid=/^[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/;
const obj=(x:unknown):x is Record<string,unknown>=>!!x&&typeof x==='object'&&!Array.isArray(x);
const positive=(x:unknown):x is string=>typeof x==='string'&&/^[1-9]\d{0,37}$/.test(x);
const str=(x:unknown):x is string=>typeof x==='string'&&x.length>0&&x.length<=256;
const timestamp=(x:unknown):x is string=>typeof x==='string'&&Number.isFinite(Date.parse(x));
// First independently verified genuine opening of the owner-designated operational Stores environment.
// This is a reporting boundary only, not an authorization or an inventory change.
const hftCutover='2026-12-17T11:19:44.927Z';
export function routineWindow(scope:RoutineScope,asOf:string){
 if(!timestamp(asOf))throw Error(bad);
 if(scope.legalEntityId==='HFT'&&scope.siteId==='HFT-BILASPUR'&&scope.warehouseId==='HFT-STORE'&&Date.parse(asOf)>=Date.parse(hftCutover))
  return {since:hftCutover,window:'Since operational cutover'};
 // Other warehouses: no assumed cutover. Use the snapshot's calendar day in IST.
 const istDay=new Date(Date.parse(asOf)+330*60000).toISOString().slice(0,10);
 return {since:new Date(istDay+'T00:00:00+05:30').toISOString(),window:'Today (IST)'};
}

export async function readRoutineActivity(reader:Reader,scope:RoutineScope,asOf:string,signal:AbortSignal):Promise<RoutineActivity>{
 const {since,window}=routineWindow(scope,asOf);
 const start=Date.parse(since),end=Date.parse(asOf);
 const params={hostEntity:scope.legalEntityId,hostSite:scope.siteId,hostWarehouse:scope.warehouseId};
 async function scan(action:RoutineRow['action']){
  const rows:RoutineRow[]=[];let after='',lookahead='';
  // Exact action names constrain the existing HISTORY text search. It can return nonmatching
  // references, so filter on the returned action and never assume search means exact match.
  for(let page=0;page<20;page++){
   signal.throwIfAborted();
   const data=await reader({action:'HISTORY',...params,query:action,after},signal);
   signal.throwIfAborted();
   if(!obj(data)||data.state!=='HISTORY_VERIFIED'||!Array.isArray(data.rows)||data.rows.length>101)throw Error(bad);
   if(lookahead&&JSON.stringify(data.rows[0])!==lookahead)throw Error(bad);
   for(const v of data.rows.slice(0,100)){
    if(!obj(v)||typeof v.requestId!=='string'||!guid.test(v.requestId)||v.requestId<=after||!str(v.action)||!timestamp(v.recordedAt)||!obj(v.result))throw Error(bad);
    after=v.requestId;
    const at=Date.parse(v.recordedAt);if(v.action!==action||at<start||at>end)continue;
    const r=v.result;
    // A committed non-stock observation is not a receipt/issue. Malformed stock-changing records are not silently omitted.
    if(r.stockChanged===false)continue;
    if(r.stockChanged!==true||r.state!=='COMMITTED'||r.requestId!==v.requestId||r.commandId!==v.requestId||!str(r.code)||!str(r.uom)||!positive(r.quantityMicro)||!Array.isArray(r.movements)||r.movements.length!==2)throw Error(bad);
    const delta=r.movements.map(x=>obj(x)&&typeof x.deltaMicro==='string'&&/^-?\d{1,38}$/.test(x.deltaMicro)?BigInt(x.deltaMicro):null);
    if(delta.some(x=>x===null)||(delta[0]??0n)+(delta[1]??0n)!==0n||!delta.includes(BigInt(r.quantityMicro))||!delta.includes(-BigInt(r.quantityMicro)))throw Error(bad);
    rows.push({requestId:v.requestId,action,recordedAt:v.recordedAt,code:r.code,uom:r.uom,quantityMicro:r.quantityMicro,operator:str(v.operatorId)?v.operatorId:'Not recorded'});
   }
   if(data.rows.length<101)return rows;
   lookahead=JSON.stringify(data.rows[100]);
  }
  throw Error('Routine activity exceeds the bounded read. Open the complete operation history; no partial total was shown.');
 }
 // Verify each bounded routine-only scan twice, excluding movements after the MIS snapshot timestamp.
 const first=await Promise.all([scan('RECEIVE'),scan('ISSUE')]);
 const second=await Promise.all([scan('RECEIVE'),scan('ISSUE')]);
 if(JSON.stringify(first)!==JSON.stringify(second))throw Error(bad);
 const rows=first.flat().sort((a,b)=>Date.parse(b.recordedAt)-Date.parse(a.recordedAt)||a.requestId.localeCompare(b.requestId));
 if(new Set(rows.map(x=>x.requestId)).size!==rows.length)throw Error(bad);
 return {since,asOf,window,inward:first[0].length,outward:first[1].length,rows};
}
