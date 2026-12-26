'use client';
import {scheduleSessionExpiry} from '../../session-expiry';
import Link from 'next/link';
import SummaryCards from '../../summary-cards';
import {useEffect,useState} from 'react';
import {WorkspaceShell,accountNavigation} from '../../workspace-shell';
import styles from '../../administration.module.css';
import type {MasterReadKind,MasterReadResult} from '../../../lib/hft/live/master-read-contract.ts';
type Access={phase1DirectEnabled?:boolean;registrationWarehouses:string[];expiresAt:number;masterReadEnabled?:boolean;employeeMasterEnabled?:boolean;governedMastersEnabled?:boolean};
const titles:Record<MasterReadKind,string>={ITEM:'Item Master',LOCATION:'Location Master',SUPPLIER:'Supplier Master'};
async function request(path:string,body:unknown,signal:AbortSignal){
 const r=await fetch(path,{method:'POST',credentials:'same-origin',cache:'no-store',headers:{'Content-Type':'application/json'},body:JSON.stringify(body),signal});
 if(!r.ok)throw Error(r.status===401?'Sign in again to continue.':r.status===403?'Current role or scope does not allow this read.':'Canonical source unavailable. No records are inferred. The read gateway may not yet be activated.');
 return r.json();
}
export function CatalogWorkspace({governed=false}:{governed?:boolean}){
 const [access,setAccess]=useState<Access|null>(null),[warehouse,setWarehouse]=useState('');
 const [kind,setKind]=useState<MasterReadKind>('ITEM'),[query,setQuery]=useState(''),[search,setSearch]=useState('');
 const [after,setAfter]=useState(''),[recordId,setRecordId]=useState(''),[refresh,setRefresh]=useState(0);
 const [result,setResult]=useState<MasterReadResult|null>(null),[status,setStatus]=useState('Checking verified employee access…');
 useEffect(()=>{const c=new AbortController();
  request('/api/hft/employee-account',{action:'CONTEXT'},c.signal).then((v:Access)=>{
   if(c.signal.aborted)return;
   if(v.masterReadEnabled!==true||!Array.isArray(v.registrationWarehouses)||!v.registrationWarehouses.length||!Number.isSafeInteger(v.expiresAt))throw Error('Owner Admin master-read access is required.');
   setAccess(v);setWarehouse(v.registrationWarehouses[0]);setStatus('Loading canonical records…');
  }).catch(e=>{if(!c.signal.aborted){setAccess(null);setResult(null);setStatus(e.message);}});
  return()=>c.abort();
 },[]);
 useEffect(()=>{if(!access)return;return scheduleSessionExpiry(access.expiresAt,()=>{setAccess(null);setResult(null);setStatus('Session expired. Sign in again.');});},[access]);
 useEffect(()=>{if(!access||!warehouse)return;const c=new AbortController();setResult(null);setStatus('Loading canonical records…');
  request('/api/hft/masters/catalog',{kind,warehouseId:warehouse,query:search,after,recordId},c.signal).then(v=>{
   if(c.signal.aborted)return;
   if(v.state!=='READ_VERIFIED'||v.kind!==kind||v.warehouseId!==warehouse||!Array.isArray(v.rows))throw Error('Source readback unavailable.');
   setResult(v);setStatus('Canonical database records verified.');
  }).catch(e=>{if(!c.signal.aborted){setResult(null);setStatus(e.message);}});
  return()=>c.abort();
 },[access,warehouse,kind,search,after,recordId,refresh]);
 function clearSelection(){setQuery('');setSearch('');setAfter('');setRecordId('');setResult(null);}
 return <WorkspaceShell session={access} title={governed?"Governed masters":"Master data"} section="Masters / Canonical records" description="Read and search actual admitted master records. No inventory balance or posting authority is inferred." active={governed?"/masters/governed":"/masters/catalog"} links={accountNavigation(!!access,true,!!access,!!access)}>
 {access&&!result&&<SummaryCards label="Catalogue scope" cards={[
  {label:'Directory',value:titles[kind]},{label:'Warehouse',value:warehouse||'—'},{label:'Authorized warehouses',value:access.registrationWarehouses.length}
 ]}/>}
 {access&&result&&<SummaryCards label="Verified catalogue page summary" cards={[
  {label:'Current records',value:result.rows.length,note:result.nextAfter?'More matching records available':'Current filtered page'},
  {label:'Warehouse',value:result.warehouseId},{label:'Company',value:result.legalEntityId}
 ]}/>}
 <div className={styles.notice} role="status" aria-live="polite">{status} {!access&&<a href="/employee/account">Open employee account</a>}</div>
 {access&&<div className={styles.notice}><strong>Read-only access</strong><p>Use this catalogue for lookup. {access.phase1DirectEnabled&&result&&<Link href={'/masters/direct?directory='+kind+'&scope='+encodeURIComponent(JSON.stringify([result.legalEntityId,result.siteId,result.warehouseId]))}>Manage {kind==='ITEM'?'items':kind==='LOCATION'?'locations':'suppliers'} in Master data</Link>}</p></div>}
 {access&&<section className="panel"><div className={styles.actions}>{(['ITEM','LOCATION','SUPPLIER'] as const).filter(k=>!governed||k!=='LOCATION').map(k=><button key={k} type="button" className={k===kind?styles.primary:styles.secondary} aria-pressed={k===kind} onClick={()=>{if(k!==kind){clearSelection();setKind(k);}}}>{titles[k]}</button>)}</div>
 <h2>{titles[kind]}</h2><p>Read only. {kind==='LOCATION'?'Warehouse-scoped locations; rack grouping does not certify posting destinations.':'Entity-level master records under the selected authorized warehouse scope.'}</p>
 <form className={styles.form+' '+styles.formRow} onSubmit={e=>{e.preventDefault();setResult(null);setAfter('');setRecordId('');setSearch(query.trim());setRefresh(v=>v+1);}}>
 <label>Authorized warehouse<select value={warehouse} onChange={e=>{clearSelection();setWarehouse(e.target.value);}}>{access.registrationWarehouses.map(w=><option key={w}>{w}</option>)}</select></label>
 <label>Search records<input maxLength={80} value={query} onChange={e=>setQuery(e.target.value)} placeholder="Code or supplier name"/></label><button>Search</button></form>
 {result&&<><p>{result.legalEntityId} / {result.siteId} / {result.warehouseId} · {result.rows.length} records on this page.</p>
 <div className={styles.tableWrap}><table><thead><tr><th>Code</th><th>Name / description</th>{kind==='ITEM'&&<><th>UOM</th><th>Tracking</th></>}{kind==='LOCATION'&&<th>Parent</th>}<th>Status</th><th>Revision</th><th>Action</th></tr></thead>
 <tbody>{result.rows.map(row=><tr key={row.code}><td>{row.code}</td><td>{row.name??(kind==='ITEM'?'Description not recorded':'—')}</td>{kind==='ITEM'&&<><td>{row.uom}</td><td>{row.tracking}</td></>}{kind==='LOCATION'&&<td>{row.parent??'No parent recorded'}</td>}<td>{row.active?'Active':'Inactive'}</td><td>{row.revision}</td><td><button type="button" disabled={recordId!==''} onClick={()=>{setResult(null);setSearch('');setQuery('');setAfter('');setRecordId(row.code);}}>View</button></td></tr>)}</tbody></table></div>
 {!result.rows.length&&<p>No matching admitted records.</p>}
 <div className={styles.actions}>{(after||recordId)&&<button type="button" onClick={()=>clearSelection()}>Return to list</button>}{result.nextAfter&&<button type="button" onClick={()=>{setResult(null);setAfter(result.nextAfter!);}}>Next page</button>}</div></>}
 </section>}
 </WorkspaceShell>;
}
