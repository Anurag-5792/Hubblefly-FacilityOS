import {validWayNumber} from '../stores/eway-number.ts';
import {createHash,randomUUID} from 'node:crypto';
import {lockedSource,newRoute,linkedReference,type Route} from '../stores/eway.ts';
import {clearRequest,compareStatus,cancelPayload,generatedNumber,cancellationAck,synthetic,type Reason,type Trial,type TrialRecord} from '../stores/eway-clear.ts';

type Env=Readonly<Record<string,string|undefined>>;
type Scope={hostEntity:string;hostSite:string;hostWarehouse:string};
type UserInput=Scope&{code:string;revision:number;lockId:string;operation:'CHECK'|'GENERATE'|'CANCEL'|'READY';confirmed?:boolean;number?:string;reason?:Reason;remark?:string;route?:Route};
type Command=Record<string,string>;
type Access=(command:Command)=>Promise<Record<string,unknown>>;
type Row={code:string;record:TrialRecord&{trialOwner?:boolean}};
const origin='https://api-sandbox.clear.in/einv/';
const deny=():never=>{throw Error('HF187_DENIED');};
export async function runTrial(input:UserInput,env:Env,read:Access,journal:Access,send:typeof fetch=fetch){
 const {hostEntity,hostSite,hostWarehouse,code,lockId,revision,operation,number='',reason,remark,route}=input;
 if(!['READY','CHECK','GENERATE','CANCEL'].includes(operation)||typeof code!=='string'||typeof lockId!=='string'||!lockId||!Number.isSafeInteger(revision)||typeof number!=='string')return deny();
 const scope={hostEntity,hostSite,hostWarehouse};
 const list=await read({action:'DISPATCH_DRAFT_LIST',...scope,query:code,offset:'0'});
 if(list.state!=='DISPATCH_DRAFTS_VERIFIED'||list.canPost!==true||!Array.isArray(list.rows))return deny();
 const rows=(list.rows as Row[]).filter(x=>x.code===code);
 if(rows.length!==1)return deny();
 const r=rows[0].record,inv=lockedSource(r,code,scope);
 if(!r.trialOwner||!synthetic(r)||inv.lockId!==lockId||r.revision!==revision||r.state==='DISPATCHED')return deny();
 const token=env.HFT_CLEAR_SANDBOX_TOKEN;
 if(env.VERCEL_ENV!=='preview'||env.VERCEL_GIT_COMMIT_REF!=='engineering/hft-r1-employee-login-101'||env.HFT_ENVIRONMENT!=='retained-stores-nonproduction'||
    env.HFT_LIVE_POSTING_ENABLED!=='false'||env.HFT_CLEAR_SANDBOX_LOCK_ID!==lockId||!token||!/^[!-~]{12,4096}$/.test(token))return {state:'DISABLED'};
 if(operation==='READY')return {state:'READY'};
 if(input.confirmed!==true)return deny();
 const request=async (url:string,method:string,payload?:unknown)=>{
  const res=await send(origin+url,{method,redirect:'error',cache:'no-store',signal:AbortSignal.timeout(12000),
   headers:{'Content-Type':'application/json','X-Cleartax-Auth-Token':token,Gstin:r.document.consignorGstin},
   body:payload===undefined?undefined:JSON.stringify(payload)});
  if(res.status!==200||!res.body)return deny();
  const reader=res.body.getReader(),parts:Uint8Array[]=[];let total=0;
  try{
   for(;;){
    const x=await reader.read();if(x.done)break;
    total+=x.value.length;if(total>262144){await reader.cancel();return deny();}
    parts.push(x.value);
   }
  }finally{reader.releaseLock();}
  return JSON.parse(Buffer.concat(parts).toString('utf8')) as unknown;
 };
 let last=r.trial;
 if(last&&last.lockId!==lockId)return deny();
 async function write(phase:Trial['phase'],n:string,detail:unknown,rsn=''){
  const requestId=randomUUID();
  const result=await journal({...scope,kind:'EWAY_TRIAL',action:'EWAY_TRIAL',code,requestId,expectedVersion:String(revision),lockId,
   previousId:last?.requestId??'',phase,number:n,reason:rsn,fingerprint:createHash('sha256').update(JSON.stringify(detail)).digest('hex')});
  const value=result.after as Trial;
  if(result.state!=='COMMITTED'||result.durable!==true||result.requestId!==requestId||value?.requestId!==requestId||
   value.lockId!==lockId||value.phase!==phase||value.number!==n)return deny();
  last=value;
 }
 async function check(n:string){
  if(!validWayNumber(n))return deny();
  const raw=await request('v1/ewaybill/sync?ewb_number='+n,'GET');
  return compareStatus(r,raw,n);
 }
 if(operation==='GENERATE'){
  if(last||!route||number||typeof route!=='object'||Array.isArray(route))return deny();
  const keys=Object.keys(newRoute(r.document)) as (keyof Route)[];
  if(keys.length!==Object.keys(route).length||keys.some(k=>typeof route[k]!=='string'||route[k].length>100||/[\x00-\x1f]/.test(route[k])))return deny();
  const payload=clearRequest(r,route,true),irn=!!r.source?.irn;
  await write('GENERATING','',payload);
  const raw=await request(irn?'v2/eInvoice/ewaybill':'bulk/v3/ewaybill/generate',irn?'POST':'PUT',payload);
  const n=generatedNumber(r,raw),status=await check(n);
  if(status.cancelled)return deny();
  await write('GENERATED',n,status);
  return {state:'SANDBOX',status};
 }
 const existing=linkedReference(r)?.number||r.document.ewayBillNo;
 if(!validWayNumber(number)||number!==(last?.phase==='GENERATING'?number:last?.number||existing))return deny();
 if(operation==='CHECK'){
  const status=await check(number);
  // Recover an ambiguous acknowledgement with an identity-bound read only.
  if(last?.phase==='GENERATING'&&!status.cancelled)await write('GENERATED',number,status);
  if(last?.phase==='CANCELLING'&&status.cancelled)await write('CANCELLED',number,status,last.reason);
  return {state:'SANDBOX',status};
 }
 if(last?.phase!=='GENERATED'||!reason||!remark||existing||r.eway)return deny();
 const payload=cancelPayload(number,reason,remark);
 const prior=await check(number);
 if(prior.cancelled||prior.expired)return deny();
 await write('CANCELLING',number,payload,reason);
 const raw=await request('v2/eInvoice/ewaybill/cancel','POST',payload);
 cancellationAck(r,number,raw);
 const status=await check(number);
 if(!status.cancelled)return deny();
 await write('CANCELLED',number,status,reason);
 return {state:'SANDBOX',status};
}
