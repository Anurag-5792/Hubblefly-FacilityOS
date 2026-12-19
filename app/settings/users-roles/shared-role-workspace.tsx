'use client';
import {useEffect,useRef,useState} from 'react';
import Link from 'next/link';
import {loadProductContext} from '../../product-session';
import {ordinaryRoles,ordinaryRoleSet,type OrdinaryRole} from '../../../lib/hft/live/phase1-direct-contract';
import type {Scope} from '../../../lib/hft/roles/role-assignment';
import s from '../../administration.module.css';
type Row={code:string;homeEntity:string;fullName:string;active:boolean;sharedRole?:OrdinaryRole;sharedRoles?:OrdinaryRole[];sharedRevision?:string;sharedActive?:boolean};
type Pending={requestId:string;hostEntity:string;hostSite:string;hostWarehouse:string};
type Edit={code:string;homeEntity:string;revision:string;active:boolean;roles:OrdinaryRole[];existing:boolean};
const blank:Edit={code:'',homeEntity:'',revision:'0',active:false,roles:['STORES_OPERATOR'],existing:false};
const storage='hf132.pending';
const key=(x:Pending)=>JSON.stringify([x.hostEntity,x.hostSite,x.hostWarehouse,x.requestId]);
class Denied extends Error{constructor(readonly status:number,readonly code:string){super(code);}}
async function request(body:unknown,signal?:AbortSignal){
 const r=await fetch('/api/hft/phase1-direct',{method:'POST',credentials:'same-origin',cache:'no-store',headers:{'Content-Type':'application/json'},body:JSON.stringify(body),signal});const v=await r.json();
 if(!r.ok)throw new Denied(r.status,String(v.code??'SOURCE_UNAVAILABLE'));return v;
}
export default function SharedRoleWorkspace({scope,disabled,initialQuery=''}:{scope:Scope;disabled:boolean;initialQuery?:string}){
 const {legalEntityId:hostEntity,siteId:hostSite,warehouseId:hostWarehouse}=scope;
 const [allowed,setAllowed]=useState(false),[checking,setChecking]=useState(true),[busy,setBusy]=useState(false),[rows,setRows]=useState<Row[]>([]),[more,setMore]=useState(false);
 const [filter,setFilter]=useState(initialQuery),[query,setQuery]=useState(initialQuery),[after,setAfter]=useState(''),[next,setNext]=useState(''),[refresh,setRefresh]=useState(0),[edit,setEdit]=useState<Edit|null>(null),[pending,setPending]=useState<Pending|null>(null),[storageError,setStorageError]=useState(false),[message,setMessage]=useState('Checking Owner Admin authority…');
 const locked=useRef(false),mounted=useRef(true),readController=useRef<AbortController|null>(null);
 useEffect(()=>{mounted.current=true;const c=new AbortController();
  try{const raw=sessionStorage.getItem(storage);if(raw){const p=JSON.parse(raw) as Pending;if(!p||!['requestId','hostEntity','hostSite','hostWarehouse'].every(k=>typeof p[k as keyof Pending]==='string'))throw Error('Invalid pending record');setPending(p);}}catch{setStorageError(true);setMessage('Resolve original-operation tracking before changing access.');}
  loadProductContext(c.signal).then(x=>{if(c.signal.aborted)return;
   const owner=!!x&&x.phase1DirectEnabled===true&&x.legalEntityId===hostEntity&&x.siteId===hostSite&&x.registrationWarehouses.includes(hostWarehouse);
   setAllowed(owner);setMessage(owner?'Search existing shared-company employees.':'Shared roles require Owner Admin authority in this exact host scope.');
  }).catch(()=>{if(!c.signal.aborted)setMessage('Current access could not be verified.');}).finally(()=>{if(!c.signal.aborted)setChecking(false);});
  return()=>{mounted.current=false;c.abort();readController.current?.abort();};
 },[hostEntity,hostSite,hostWarehouse]);
 useEffect(()=>{if(!allowed)return;const c=new AbortController();readController.current=c;setRows([]);setNext('');setMore(false);
  request({action:'LIST',kind:'EMPLOYEE',hostEntity,hostSite,hostWarehouse,query,after},c.signal).then(v=>{
   if(c.signal.aborted)return;if(v.state!=='LIST_VERIFIED'||v.kind!=='EMPLOYEE'||!Array.isArray(v.rows)||v.rows.length>101)throw Error('Employee directory unavailable');
   const page=v.rows.slice(0,100) as Row[];setRows(page.filter(x=>x.homeEntity&&x.homeEntity!==hostEntity));setMore(v.rows.length>100);setNext(page.at(-1)?.code??'');setMessage('Verified employee page loaded.');
  }).catch(e=>{if(!c.signal.aborted)setMessage(e instanceof Error?e.message:'Shared employees unavailable.');});return()=>c.abort();
 },[allowed,hostEntity,hostSite,hostWarehouse,query,after,refresh]);
 function choose(r:Row){try{setEdit({code:r.code,homeEntity:r.homeEntity,revision:r.sharedRevision??'0',active:r.sharedActive===true,existing:true,roles:ordinaryRoleSet(r.sharedRoles?.length?r.sharedRoles:r.sharedRole?[r.sharedRole]:['STORES_OPERATOR'])});setMessage('Edit compatible roles for this employee and warehouse.');}catch{setMessage('Existing role set is invalid; no edit opened.');}}
 const pendingMatches=!!pending&&pending.hostEntity===hostEntity&&pending.hostSite===hostSite&&pending.hostWarehouse===hostWarehouse;
 function finish(p:Pending){const raw=sessionStorage.getItem(storage);if(raw&&key(JSON.parse(raw))===key(p))sessionStorage.removeItem(storage);setPending(null);setEdit(null);setRefresh(n=>n+1);}
 async function save(revoke=false){
  if(!allowed||disabled||checking||storageError||locked.current||pending||!edit)return;
  if(!/^[A-Za-z0-9][A-Za-z0-9._:-]{1,127}$/.test(edit.code)||!/^[A-Za-z0-9][A-Za-z0-9._:-]{1,127}$/.test(edit.homeEntity)||edit.homeEntity===hostEntity){setMessage('Enter the existing employee code and actual home-company code.');return;}
  let roles:OrdinaryRole[]=[];try{if(!revoke)roles=ordinaryRoleSet(edit.roles);}catch{setMessage('Choose at least one compatible operational role. Stores maker and separate QC Inspector roles cannot be combined.');return;}
  const p={requestId:crypto.randomUUID(),hostEntity,hostSite,hostWarehouse};const action=revoke?'REVOKE_SHARED':'SHARE_ROLE';
  locked.current=true;setBusy(true);
  try{
   if(sessionStorage.getItem(storage)){setStorageError(true);setMessage('Another master operation needs reconciliation. Reopen the original workspace.');return;}
   sessionStorage.setItem(storage,JSON.stringify(p));setPending(p);
   const v=await request({...p,action,kind:'EMPLOYEE',code:edit.code,homeEntity:edit.homeEntity,expectedVersion:edit.revision,...(!revoke?{ordinaryRoles:JSON.stringify(roles)}:{})});
   if(!mounted.current)return;
   if(v.state!=='COMMITTED'||v.durable!==true||v.requestId!==p.requestId||v.kind!=='EMPLOYEE'||v.action!==action||v.code!==edit.code||v.after?.employee_id!==edit.code||v.after?.home_entity!==edit.homeEntity||v.after?.host_entity!==hostEntity||v.after?.host_site!==hostSite||v.after?.host_warehouse!==hostWarehouse||v.after?.active!==!revoke||(!revoke&&JSON.stringify(v.after?.ordinary_roles)!==JSON.stringify(roles)))throw Error('Original role change not confirmed.');
   finish(p);setMessage(revoke?'Host access revoked and read back.':'Shared roles saved and read back.');
  }catch(e){if(!mounted.current)return;
   if(e instanceof Denied&&([400,401,403,415,422].includes(e.status)||e.code==='HF132_REVISION_OR_DUPLICATE')){try{const raw=sessionStorage.getItem(storage);if(raw&&key(JSON.parse(raw))===key(p))sessionStorage.removeItem(storage);}catch{setStorageError(true);}setPending(null);setMessage(e.code==='HF132_REVISION_OR_DUPLICATE'?'Assignment changed or already exists. Search and select its current revision.':'Role change denied. Verify the existing registered employee and your authority.');}
   else setMessage('Original role change may have committed. Confirm its result before another submission.');
  }finally{locked.current=false;if(mounted.current)setBusy(false);}
 }
 async function reconcile(){
  if(!allowed||disabled||locked.current||!pendingMatches||!pending)return;locked.current=true;setBusy(true);
  try{const v=await request({action:'RECONCILE',...pending});if(!mounted.current)return;if(v.state==='COMMITTED'&&v.requestId===pending.requestId){finish(pending);setMessage('Original operation confirmed committed.');}else setMessage('Original operation not found. Resolve before repeating.');}
  catch{if(mounted.current)setMessage('Original readback unavailable. No repeat submitted.');}finally{locked.current=false;if(mounted.current)setBusy(false);}
 }
 const blocked=disabled||checking||!allowed||busy||!!pending||storageError;
 return <section className="panel" style={{marginTop:16}}>
  <h2>Shared-company role assignment</h2><p>Assign existing employee identities to this host company, site and warehouse. Select multiple compatible operational roles; administrative authority and employment records remain separate.</p>
  <p><Link href="/masters/direct">Register a new employee in Master data</Link> if the actual employee identity does not already exist.</p>
  <div className={s.notice} role="status" aria-live="polite">{busy?'Verifying original role operation…':message}</div>
  {pending&&<div className={s.notice}><p>Original request: {pending.requestId}. {pendingMatches?'Confirm before another change.':'Select its original host scope to confirm.'}</p><button type="button" disabled={!pendingMatches||busy||disabled||!allowed} onClick={()=>void reconcile()}>Confirm original role change</button></div>}
  {allowed&&<>
   <form className={s.form+' '+s.searchRow} onSubmit={e=>{e.preventDefault();setQuery(filter.trim());setAfter('');setRefresh(n=>n+1);setEdit(null);}}><label>Shared employee search<input value={filter} maxLength={80} disabled={blocked} onChange={e=>setFilter(e.target.value)} placeholder="Name or employee code"/></label><button disabled={blocked}>Search</button></form>
   <button className={s.primary} type="button" disabled={blocked} onClick={()=>setEdit({...blank,roles:[...blank.roles]})}>Assign existing employee</button>
   <div className={s.tableWrap}><table><thead><tr><th>Employee</th><th>Home company</th><th>Operational roles</th><th>Status</th><th>Action</th></tr></thead><tbody>{!rows.length&&<tr><td colSpan={5}>No shared employees on this page.</td></tr>}{rows.map(r=><tr key={r.homeEntity+':'+r.code}><td>{r.fullName} · {r.code}</td><td>{r.homeEntity}</td><td>{(r.sharedRoles??(r.sharedRole?[r.sharedRole]:[])).map(x=>x.replaceAll('_',' ')).join(', ')||'Unassigned'}</td><td>{r.sharedActive?'Active':r.sharedRevision?'Revoked':'Unassigned'} · rev {r.sharedRevision??'0'}</td><td><button type="button" disabled={blocked||!r.active} onClick={()=>choose(r)}>Manage roles</button></td></tr>)}</tbody></table></div>
   {more&&<button type="button" disabled={blocked||!next} onClick={()=>{setAfter(next);setEdit(null);}}>Next page</button>}{after&&<button type="button" disabled={blocked} onClick={()=>{setAfter('');setEdit(null);}}>First page</button>}
   {edit&&<form className={s.form} onSubmit={e=>{e.preventDefault();void save();}}>
    <h3>{edit.existing?'Change shared roles':'Assign registered employee'}</h3>
    <label>Existing employee code<input required maxLength={128} value={edit.code} disabled={blocked||edit.existing} onChange={e=>setEdit(x=>x?{...x,code:e.target.value}:null)}/></label>
    <label>Home company code<input required maxLength={128} value={edit.homeEntity} disabled={blocked||edit.existing} onChange={e=>setEdit(x=>x?{...x,homeEntity:e.target.value}:null)}/></label>
    <fieldset className={s.workbookPanel} disabled={blocked}><legend>Shared operational roles</legend>{ordinaryRoles.map(r=><label key={r} className={s.check}><input type="checkbox" checked={edit.roles.includes(r)} onChange={e=>setEdit(x=>x?{...x,roles:e.target.checked?[...x.roles,r]:x.roles.filter(y=>y!==r)}:null)}/>{r.replaceAll('_',' ')}</label>)}</fieldset>
    <div className={s.actions}><button className={s.primary} disabled={blocked||!edit.roles.length}>Save shared roles</button><button type="button" disabled={busy} onClick={()=>setEdit(null)}>Cancel</button>{edit.existing&&edit.active&&<button type="button" disabled={blocked} onClick={()=>{if(window.confirm('Revoke all host access in this exact warehouse?'))void save(true);}}>Revoke host roles</button>}</div>
   </form>}
  </>}
 </section>;
}
