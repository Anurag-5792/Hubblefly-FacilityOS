'use client';
import {useEffect,useRef,useState} from 'react';
import Link from 'next/link';
import {loadProductContext,type ProductContext,type SharedOperationalScope} from '../../product-session';
import styles from '../../administration.module.css';

const expired='Sign in with your registered email. Then refresh access.';
const denied='Access denied. Check your warehouse assignment with the administrator.';
async function read(service:string,payload:Record<string,string>,signal:AbortSignal){
 const res=await fetch('/api/hft/'+service,{method:'POST',credentials:'same-origin',cache:'no-store',signal,headers:{'Content-Type':'application/json'},body:JSON.stringify(payload)});
 if(!res.ok)throw Error(res.status===401?expired:res.status===403?denied:'Service unavailable. Retry the access check.');
 return res.json();
}
export default function StoresAccess({account,scope}:{account:ProductContext;scope:SharedOperationalScope}){
 const [result,setResult]=useState(''),[busy,setBusy]=useState(false),[ok,setOk]=useState(false);
 const current=useRef<AbortController|null>(null);
 useEffect(()=>()=>{current.current?.abort();},[]);
 const {legalEntityId,siteId,warehouseId}=scope;
 async function check(){
  if(current.current)return;
  const c=new AbortController();current.current=c;
  setOk(false);setBusy(true);setResult('Checking current employee and warehouse…');
  const limit=setTimeout(()=>c.abort('timeout'),20000);
  try{
   const fresh=await loadProductContext(c.signal,true);
   if(!fresh)throw Error(expired);
   if(fresh.employeeId!==account.employeeId||fresh.legalEntityId!==account.legalEntityId||fresh.siteId!==account.siteId)throw Error('Signed-in employee changed. Refresh access.');
   if(!fresh.phase1InventoryEnabled||!fresh.phase1DirectEnabled)throw Error('Stores services unavailable. Refresh access.');
   const same=(x:{legalEntityId:string;siteId:string;warehouseId:string})=>x.legalEntityId===legalEntityId&&x.siteId===siteId&&x.warehouseId===warehouseId;
   if(!fresh.sharedScopes)throw Error('Shared assignments unavailable. Refresh access.');
   if(!fresh.sharedScopes.some(x=>same(x)&&(x.roles??[x.role]).includes('STORES_IN_CHARGE')))throw Error(denied);
   const context=await read('phase1-inventory',{action:'CONTEXT'},c.signal);
   if(context.state!=='CONTEXT_VERIFIED'||!Array.isArray(context.scopes)||!context.scopes.some((x:SharedOperationalScope)=>same(x)&&x.roles?.includes('STORES_IN_CHARGE')))throw Error('Inventory assignment could not be verified. Refresh access.');
   const list=await read('phase1-direct',{action:'DISPATCH_DRAFT_LIST',hostEntity:legalEntityId,hostSite:siteId,hostWarehouse:warehouseId,query:'',offset:'0'},c.signal);
   if(list.state!=='DISPATCH_DRAFTS_VERIFIED'||!Array.isArray(list.rows))throw Error('Dispatch register unavailable. Retry the access check.');
   if(c.signal.aborted)return;
   if(list.canPost!==true)throw Error('Inventory verified. Dispatch posting permission was not confirmed.');
   setResult('Inventory access and dispatch permission verified for '+warehouseId+'. No stock moved.');
   setOk(true);
  }catch(e){
   if(c.signal.aborted&&c.signal.reason!=='timeout')return;
   setResult(c.signal.aborted?'Access check timed out. Retry.':e instanceof Error&&!(e instanceof TypeError||e instanceof SyntaxError)?e.message:'Connection unavailable. Retry the access check.');
  }finally{clearTimeout(limit);current.current=null;if(!c.signal.aborted||c.signal.reason==='timeout')setBusy(false);}
 }
 return <div>
  <button type="button" disabled={busy} onClick={()=>void check()}>Check Stores access</button>
  <p role="status" aria-live="polite">{result}</p>
  {ok&&<div className={styles.actions}><Link href={'/stores/direct?scope='+encodeURIComponent(JSON.stringify([legalEntityId,siteId,warehouseId]))}>Open inventory</Link> <Link href={'/stores/dispatch?scope='+encodeURIComponent(JSON.stringify([legalEntityId,siteId,warehouseId]))}>Open dispatch register</Link></div>}
  {result===expired&&<a href="/api/hft/live-masters/auth/start?return=employee">Sign in with Google</a>}
 </div>;
}
