'use client';
import {scheduleSessionExpiry} from '../../session-expiry';
import SummaryCards from '../../summary-cards';
import {useEffect,useState,useRef} from 'react';
import {WorkspaceShell,accountNavigation} from '../../workspace-shell';
import s from '../../administration.module.css';
import {validateP0Operation} from '../../../lib/hft/stores/p0-operations';
type Context={legalEntityId:string;siteId:string;expiresAt:number;scopes:{warehouseId:string;permissions:string[]}[];employeeCountEnabled?:boolean;masterReadEnabled?:boolean;stockReadEnabled?:boolean;registrationWarehouses?:string[];employeeMasterEnabled?:boolean;governedMastersEnabled?:boolean;qrMediaEnabled?:boolean;grnWorkflowAvailable?:boolean};
const empty={itemCode:'',productVersion:'',controlType:'NONE',quantity:'',uom:'',serialNo:'',batchNo:'',leafLocationId:'',sessionId:'',stockEpoch:'',lineId:'',condition:'GOOD',inventoryState:'LOOSE',evidenceId:''};
const marker='hf121.count.unconfirmed';
export default function CountPage(){
 const [ctx,setCtx]=useState<Context|null>(null),[warehouse,setWarehouse]=useState(''),[form,setForm]=useState(empty),[message,setMessage]=useState('Checking authorized employee access…'),[busy,setBusy]=useState(false),[pending,setPending]=useState(''),[result,setResult]=useState<Record<string,unknown>|null>(null);
 const current=useRef<AbortController|null>(null),lock=useRef(false);
 useEffect(()=>{const c=new AbortController();try{setPending(sessionStorage.getItem(marker)||'');}catch{setPending('Local reconciliation unavailable');}
 fetch('/api/hft/employee-account',{method:'POST',credentials:'same-origin',cache:'no-store',headers:{'Content-Type':'application/json'},body:JSON.stringify({action:'CONTEXT'}),signal:c.signal}).then(async r=>{if(!r.ok)throw Error('Sign in or verify your role.');const a:Context=await r.json();if(c.signal.aborted)return;const w=a.scopes?.find(x=>x.permissions.includes('stock.read'));if(!w||a.employeeCountEnabled!==true||a.expiresAt<=Date.now()/1000)throw Error('No admitted count scope.');setCtx(a);setWarehouse(w.warehouseId);setMessage('Use an existing governed count session, epoch and evidence reference.');}).catch(e=>{if(!c.signal.aborted)setMessage(e.message);});return()=>{c.abort();current.current?.abort();};},[]);
 useEffect(()=>{if(!ctx)return;return scheduleSessionExpiry(ctx.expiresAt,()=>{current.current?.abort();setCtx(null);setResult(null);setMessage('Session expired. Sign in again.');});},[ctx]);
 async function submit(){
  if(!ctx||lock.current||pending)return;
  let p;try{p=validateP0Operation({contractVersion:'HFT-R1-STORES-P0-PREPARE-V1',kind:'COUNT',requestId:crypto.randomUUID(),legalEntityId:ctx.legalEntityId,siteId:ctx.siteId,warehouseId:warehouse,...form});}catch(e){setMessage(e instanceof Error?e.message:'Check the count fields.');return;}
  lock.current=true;setBusy(true);setResult(null);try{sessionStorage.setItem(marker,p.requestId);setPending(p.requestId);}catch{lock.current=false;setBusy(false);setMessage('Cannot safely track original operation. No request sent.');return;}
  const c=new AbortController();current.current=c;
  try{const r=await fetch('/api/hft/employee-count',{method:'POST',credentials:'same-origin',cache:'no-store',headers:{'Content-Type':'application/json'},body:JSON.stringify(p),signal:c.signal});const v=await r.json();if(c.signal.aborted)return;
   if(!r.ok){if([400,401,403,415,422].includes(r.status)){sessionStorage.removeItem(marker);setPending('');if(r.status===401||r.status===403)setCtx(null);setMessage('Count rejected. Verify current scope and approved count session.');}else setMessage('Original outcome needs reconciliation. Do not repeat this count.');return;}
   if(v.state!=='COUNT_OBSERVATION_COMMITTED'||v.requestId!==p.requestId||v.stockChanged!==false||v.postingAuthorized!==false||v.durable!==true)throw Error('Result unconfirmed.');
   sessionStorage.removeItem(marker);setPending('');setResult(v);setMessage('Count observation committed and independently read back. No stock balance changed.');
  }catch{if(!c.signal.aborted)setMessage('Original outcome needs reconciliation. Do not repeat this count.');}
  finally{lock.current=false;if(!c.signal.aborted)setBusy(false);}
 }
 return <WorkspaceShell session={ctx} title="Physical count" section="Stores / Physical count" description="Record observed quantity against an already governed count snapshot. Variances are evidence only." active="/stores/count" links={[...accountNavigation(!!ctx?.scopes.some(x=>x.permissions.includes('roles.read')),ctx?.masterReadEnabled===true&&!!ctx.registrationWarehouses?.length,ctx?.employeeMasterEnabled===true,ctx?.governedMastersEnabled===true,ctx?.qrMediaEnabled===true,ctx?.grnWorkflowAvailable===true,ctx?.stockReadEnabled===true),{label:'Physical count',href:'/stores/count',icon:'box'}]}>
 {ctx&&<SummaryCards label="Count session summary" cards={[
  {label:'Warehouse',value:warehouse||'Select'},
  {label:'Original operation',value:pending?'Needs reconciliation':'No pending request',critical:!!pending},
  {label:'Count result',value:result?'Observation returned':'Not recorded',note:'Observation is not a stock adjustment'}
 ]}/>}
 <div className={s.notice} role="status" aria-live="polite">{message}</div>
 {pending&&<section className="panel"><h2>Original operation on hold</h2><p>Reference: {pending}. Reconcile independently before another submission.</p><button disabled={busy||!ctx} onClick={()=>{if(window.confirm('Confirm that the original outcome has been independently reconciled.')){sessionStorage.removeItem(marker);setPending('');}}}>Acknowledge reconciled outcome</button></section>}
 {ctx&&<section className="panel"><h2>Count observation</h2><p>This screen cannot create a count session or approve a stock adjustment.</p>
 <form className={s.form} onSubmit={e=>{e.preventDefault();void submit();}}>
 <label>Warehouse<select value={warehouse} disabled={busy||!!pending} onChange={e=>setWarehouse(e.target.value)}>{ctx.scopes.filter(x=>x.permissions.includes('stock.read')).map(x=><option key={x.warehouseId}>{x.warehouseId}</option>)}</select></label>
 {Object.keys(empty).filter(k=>!['controlType','condition','inventoryState'].includes(k)).map(k=><label key={k}>{({itemCode:'Item code',productVersion:'Manufacturing version',quantity:'Observed quantity',uom:'Literal UOM',serialNo:'Serial number',batchNo:'Batch number',leafLocationId:'Leaf location',sessionId:'Governed count session',stockEpoch:'Stock epoch',lineId:'Count line',evidenceId:'Evidence reference'} as Record<string,string>)[k]}<input required={!['serialNo','batchNo'].includes(k)} maxLength={128} value={form[k as keyof typeof form]} disabled={busy||!!pending} onChange={e=>setForm(x=>({...x,[k]:e.target.value}))}/></label>)}
 {(['controlType','condition','inventoryState'] as const).map(k=><label key={k}>{k}<select value={form[k]} disabled={busy||!!pending} onChange={e=>setForm(x=>({...x,[k]:e.target.value}))}>{(k==='controlType'?['NONE','BATCH','SERIAL']:k==='condition'?['GOOD','DAMAGED','QUARANTINE']:['LOOSE','INSTALLED_WIP','QUARANTINE','OTHER']).map(v=><option key={v}>{v}</option>)}</select></label>)}
 <button className={s.primary} disabled={busy||!!pending}>Record observed quantity</button></form>
 {result&&<div className={s.notice}><p>Reference quantity: {String(result.referenceQuantity)} · Observed: {String(result.quantity)} · Variance: {String(result.variance)}</p><p>Committed count reference: {String(result.requestId)}. No stock adjustment.</p></div>}</section>}
 </WorkspaceShell>;
}
