'use client';
import {scheduleSessionExpiry} from '../../session-expiry';
import SummaryCards from '../../summary-cards';
import {useEffect,useRef,useState} from 'react';
import {WorkspaceShell,accountNavigation} from '../../workspace-shell';
import s from '../../administration.module.css';
import type {VersionedReadRow} from '../../../lib/hft/persistence/ops-a2-stores-readback.ts';
type Context={legalEntityId:string;siteId:string;expiresAt:number;scopes:{warehouseId:string;permissions:string[]}[];stockReadEnabled?:boolean;masterReadEnabled?:boolean;employeeMasterEnabled?:boolean;governedMastersEnabled?:boolean;qrMediaEnabled?:boolean;grnWorkflowAvailable?:boolean;registrationWarehouses?:string[]};
type Intent='BALANCES'|'MOVEMENTS'|'CUSTODY';
type Read={intent:Intent;sourceEpoch:string;rows:(VersionedReadRow&{uom:string})[]};
async function post(path:string,p:unknown,signal:AbortSignal){const r=await fetch(path,{method:'POST',credentials:'same-origin',cache:'no-store',headers:{'Content-Type':'application/json'},body:JSON.stringify(p),signal});if(!r.ok)throw Error(r.status===401?'Sign in again.':r.status===403?'Current role or warehouse is not authorized.':'Authoritative source unavailable. Refine filters or confirm native admission.');return r.json();}
export default function InventoryPage(){
 const [ctx,setCtx]=useState<Context|null>(null),[warehouse,setWarehouse]=useState(''),[intent,setIntent]=useState<Intent>('BALANCES');
 const [item,setItem]=useState(''),[version,setVersion]=useState(''),[leaf,setLeaf]=useState(''),[employee,setEmployee]=useState('');
 const [result,setResult]=useState<Read|null>(null),[status,setStatus]=useState('Checking employee access…'),[busy,setBusy]=useState(false);
 const abort=useRef<AbortController|null>(null),epoch=useRef(0);
 useEffect(()=>{const c=new AbortController();void post('/api/hft/employee-account',{action:'CONTEXT'},c.signal).then((a:Context)=>{if(c.signal.aborted)return;const first=a.scopes?.find(x=>x.permissions.includes('stock.read'));if(!first||a.stockReadEnabled!==true||a.expiresAt<=Date.now()/1000)throw Error('No admitted inventory read scope.');setCtx(a);setWarehouse(first.warehouseId);setStatus('Choose inventory filters and load the ledger.');}).catch(e=>{if(!c.signal.aborted)setStatus(e.message);});return()=>{c.abort();abort.current?.abort();};},[]);
 useEffect(()=>{if(!ctx)return;return scheduleSessionExpiry(ctx.expiresAt,()=>{epoch.current++;abort.current?.abort();setCtx(null);setResult(null);setBusy(false);setStatus('Session expired. Sign in again.');});},[ctx]);
 const clear=()=>{epoch.current++;abort.current?.abort();setBusy(false);setResult(null);setStatus('Filters changed. Reload authoritative inventory.');};
 async function load(){if(!ctx||busy||!warehouse||intent==='CUSTODY'&&!employee)return;const ctl=new AbortController(),n=++epoch.current;abort.current?.abort();abort.current=ctl;setBusy(true);setResult(null);setStatus('Verifying canonical ledger…');
  const p={contractVersion:'HFT-R1-P0-READ-V1',intent,legalEntityId:ctx.legalEntityId,siteId:ctx.siteId,warehouseId:warehouse,itemCode:item.trim(),productVersion:version.trim(),leafLocationId:leaf.trim(),employeeId:employee.trim(),cursor:'',limit:100};
  try{const x=await post('/api/hft/employee-stock-read',p,ctl.signal);if(n!==epoch.current||ctl.signal.aborted)return;if(x.state!=='AUTHORITATIVE_READ'||x.synthetic!==false||x.durable!==true||x.intent!==intent||!Array.isArray(x.rows)||x.rows.length>100||x.rows.some((r:VersionedReadRow)=>r.legalEntityId!==p.legalEntityId||r.siteId!==p.siteId||r.warehouseId!==p.warehouseId))throw Error('Source identity not verified.');setResult(x);setStatus('Canonical ledger reconstructed and verified.');}
  catch(e){if(n===epoch.current&&!ctl.signal.aborted){setResult(null);setStatus(e instanceof Error?e.message:'Inventory unavailable.');}}finally{if(n===epoch.current)setBusy(false);}}
 const warehouses=ctx?.scopes.filter(x=>x.permissions.includes('stock.read'))??[];
 return <WorkspaceShell title="Inventory & movements" section="Stores / Inventory" description="Authoritative balances, ledger movements and employee custody. Read only; stock posting is separately governed." active="/stores/inventory" links={accountNavigation(!!ctx?.scopes.some(x=>x.permissions.includes('roles.read')),ctx?.masterReadEnabled===true&&!!ctx.registrationWarehouses?.length,ctx?.employeeMasterEnabled===true||!!ctx?.registrationWarehouses?.length,ctx?.governedMastersEnabled===true||ctx?.masterReadEnabled===true&&!!ctx.registrationWarehouses?.length,ctx?.qrMediaEnabled===true,ctx?.grnWorkflowAvailable===true,true)}>
 {ctx&&result&&<SummaryCards label="Verified inventory read summary" cards={[
  {label:'Verified records',value:result.rows.length,note:'Current query result'},
  {label:'View',value:result.intent},{label:'Warehouse',value:warehouse}
 ]}/>}
 <div className={s.notice} role="status" aria-live="polite" aria-busy={busy}>{status}</div>
 {ctx&&<section className="panel"><div className={s.actions}>{(['BALANCES','MOVEMENTS','CUSTODY'] as const).map(x=><button key={x} type="button" aria-pressed={intent===x} className={intent===x?s.primary:s.secondary} onClick={()=>{clear();setIntent(x);}}>{x==='BALANCES'?'Balances':x==='MOVEMENTS'?'Movements':'Employee custody'}</button>)}</div>
 <form className={s.form} onSubmit={e=>{e.preventDefault();void load();}}><div className={s.formRow}><label>Warehouse<select value={warehouse} disabled={busy} onChange={e=>{clear();setWarehouse(e.target.value);}}>{warehouses.map(w=><option key={w.warehouseId}>{w.warehouseId}</option>)}</select></label><label>Item code<input value={item} disabled={busy} onChange={e=>{clear();setItem(e.target.value);}}/></label><label>Manufacturing version<input value={version} disabled={busy} onChange={e=>{clear();setVersion(e.target.value);}}/></label><label>Leaf location<input value={leaf} disabled={busy} onChange={e=>{clear();setLeaf(e.target.value);}}/></label><label>Employee ID{intent==='CUSTODY'?' (required)':''}<input value={employee} disabled={busy} required={intent==='CUSTODY'} onChange={e=>{clear();setEmployee(e.target.value);}}/></label></div><button className={s.primary} disabled={busy||intent==='CUSTODY'&&!employee}>Load verified {intent.toLowerCase()}</button></form>
 <p>Up to 100 complete matching rows. Larger results require narrower filters; partial snapshots are not presented as complete.</p>
 {result&&<><p>{result.sourceEpoch} · {result.rows.length} verified records</p><div className={s.tableWrap}><table><thead><tr><th>Item / version</th><th>Location</th><th>Account</th><th>Quantity / UOM</th><th>Batch / serial</th><th>Employee</th><th>Revision</th><th>Reference / audit</th></tr></thead><tbody>{result.rows.map(r=><tr key={r.movementId}><td>{r.itemCode} / {r.productVersion}</td><td>{r.leafLocationId}</td><td>{r.accountKind} · {r.condition}</td><td>{r.quantity} {r.uom}</td><td>{r.batchNo||r.serialNo||'—'}</td><td>{r.employeeId||'—'} {r.humanAcknowledgement==='NOT_APPLICABLE'?'':r.humanAcknowledgement}</td><td>{r.accountVersion}</td><td>{r.movementId}<br/><small title={r.auditSha256}>{r.auditSha256.slice(0,16)}…</small></td></tr>)}</tbody></table></div>{!result.rows.length&&<p>No matching ledger records in this verified scope.</p>}</>}
 </section>}
 </WorkspaceShell>;
}
