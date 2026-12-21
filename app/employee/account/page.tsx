'use client';
import {custodyRecipient} from '../../recipient-display';
import {scheduleSessionExpiry} from '../../session-expiry';
import SummaryCards from '../../summary-cards';
import Link from 'next/link';
import {WorkspaceShell,accountNavigation} from '../../workspace-shell';
import styles from '../../administration.module.css';
import {permissionLabel} from '../../../lib/hft/ui-reuse/access-labels.ts';
import {useCallback,useEffect,useRef,useState} from 'react';
import StoresAccess from './stores-access';
import {loadProductContext,WorkspaceDenied,type ProductContext} from '../../product-session';
type Context=ProductContext&{state:'PENDING_ROLE'|'ROLE_ASSIGNED';fullName:string;email:string};
import type {EmployeeDirectoryRow,EmailTarget as Target} from '../../../lib/hft/live/employee-login-backend.ts';
class AccessError extends Error {constructor(message:string,readonly status:number){super(message);}}
async function request(body:unknown,signal?:AbortSignal){
 const response=await fetch('/api/hft/employee-account',{method:'POST',credentials:'same-origin',cache:'no-store',headers:{'Content-Type':'application/json'},body:JSON.stringify(body),signal});
 const data=await response.json();if(!response.ok)throw new AccessError(data.code??'HF101_SOURCE_UNAVAILABLE',response.status);return data;
}
export default function EmployeeAccount(){
 const [context,setContext]=useState<Context|null>(null),[message,setMessage]=useState('Checking employee access…'),[busy,setBusy]=useState(false);
 const [warehouse,setWarehouse]=useState(''),[employee,setEmployee]=useState(''),[target,setTarget]=useState<Target|null>(null),[email,setEmail]=useState(''),[reason,setReason]=useState('');
 const [directory,setDirectory]=useState<EmployeeDirectoryRow[]|null>(null),[search,setSearch]=useState(''),[recover,setRecover]=useState(false),[evidence,setEvidence]=useState(''),[confirmed,setConfirmed]=useState(false);
 const clearRecovery=useCallback(()=>{setRecover(false);setEvidence('');setConfirmed(false);},[]);
 const generation=useRef(0),controller=useRef<AbortController|null>(null),locked=useRef(false);
 function begin(){if(locked.current)return null;locked.current=true;controller.current?.abort();controller.current=new AbortController();setBusy(true);return {n:++generation.current,signal:controller.current.signal};}
 function end(n:number){if(n===generation.current){locked.current=false;setBusy(false);}}
 const clear=useCallback(()=>{setContext(null);setTarget(null);setEmail('');setReason('');setWarehouse('');setEmployee('');setDirectory(null);setSearch('');clearRecovery();},[clearRecovery]);
 async function refresh(){const run=begin();if(!run)return;clear();try{const c=await loadProductContext(run.signal,true) as Context|null;if(run.n!==generation.current)return;
  if(!c){setMessage('Sign in with your registered email. Your session is missing or expired.');return;}
  if(!['PENDING_ROLE','ROLE_ASSIGNED'].includes(c.state)||!Array.isArray(c.scopes)||!Array.isArray(c.registrationWarehouses)||c.expiresAt<=Date.now()/1000)throw Error('HF101_CONTEXT_INVALID');
  setContext(c);setWarehouse(c.registrationWarehouses[0]??'');setMessage(c.sharedScopes?.length?'Signed in. Shared-company operational assignment verified.':c.state==='PENDING_ROLE'?'Signed in. Home account verified; check operational assignments.':'Signed in. Current role permissions verified.');
 }catch(e){if(run.n===generation.current)setMessage(e instanceof WorkspaceDenied?e.message:'Unable to check account access. Retry before signing in again.');}finally{end(run.n);}}
 useEffect(()=>{void refresh();return()=>{generation.current++;controller.current?.abort();locked.current=false;};},[]); // eslint-disable-line react-hooks/exhaustive-deps
 useEffect(()=>{if(!context)return;return scheduleSessionExpiry(context.expiresAt,()=>{generation.current++;controller.current?.abort();locked.current=false;setBusy(false);clear();setMessage('Session expired. Sign in again.');});},[context,clear]);
 async function searchDirectory(){const run=begin();if(!run)return;setDirectory(null);setTarget(null);clearRecovery();setEmail('');setReason('');
  try{const data=await request({action:'DIRECTORY',warehouseId:warehouse,query:search.trim()},run.signal);
   if(run.n!==generation.current)return;if(data.state!=='DIRECTORY_VERIFIED'||!Array.isArray(data.employees)||data.employees.length>30)throw Error('HF101_DIRECTORY_INVALID');
   setDirectory(data.employees);setMessage('Canonical employee directory loaded. Up to 30 matching employees.');
  }catch(e){if(run.n===generation.current){if(e instanceof AccessError&&(e.status===401||e.status===403))clear();setMessage('Employee directory unavailable. Refresh authorized access.');}}finally{end(run.n);}
 }
 async function lookup(selected=employee.trim()){const run=begin();if(!run)return;setEmployee(selected);setTarget(null);setEmail('');setReason('');clearRecovery();try{const data=await request({action:'TARGET',employeeId:selected,warehouseId:warehouse},run.signal);if(run.n!==generation.current)return;
  setTarget(data.target);setEmail(data.target.email??'');setMessage('Employee registration read from the canonical source.');
 }catch(e){if(run.n===generation.current){if(e instanceof AccessError&&(e.status===401||e.status===403))clear();setMessage('Employee or scope not admitted. Verify the canonical employee/person binding and your current access.');}}finally{end(run.n);}}
 async function save(){if(!target||!context)return;const run=begin();if(!run)return;try{const data=await request({action:'REGISTER',employeeId:target.employeeId,warehouseId:warehouse,email:email.trim(),version:target.version,reason},run.signal);if(run.n!==generation.current)return;
  if(data.state!=='SAVED_VERIFIED')throw Error('HF101_COMMIT_UNCONFIRMED');setTarget(data.target);setEmail(data.target.email??'');setReason('');setDirectory(null);setMessage('Employee email saved and independently read back. No role was granted.');
 }catch(e){if(run.n===generation.current){if(e instanceof AccessError&&e.status===401)clear();setTarget(null);setEmail('');setReason('');setMessage('Registration rejected or unconfirmed. Reload the employee before any further change.');}}finally{end(run.n);}}
 async function rebind(){if(!target?.bound||!context||!confirmed)return;const run=begin();if(!run)return;
  try{const data=await request({action:'REBIND',employeeId:target.employeeId,warehouseId:warehouse,email:email.trim(),version:target.version,employeeVersion:target.employeeVersion,reason,evidenceSha256:evidence.trim(),confirm:true},run.signal);
   if(run.n!==generation.current)return;
   if(data.state!=='REBIND_VERIFIED'||data.target.bound!==false)throw Error('HF101_COMMIT_UNCONFIRMED');
   setTarget(data.target);setEmail(data.target.email??'');setReason('');setDirectory(null);clearRecovery();
   setMessage('Provider replacement authorized and read back. Old provider blocked; employee must verify the registered email again. No role was granted.');
  }catch(e){if(run.n===generation.current){if(e instanceof AccessError&&e.status===401)clear();setTarget(null);setDirectory(null);setEmail('');setReason('');clearRecovery();setMessage(e instanceof Error&&e.message==='HF101_REBIND_REVOKE_ROLES_FIRST'?'Revoke all current and scheduled roles before provider replacement.':'Replacement rejected or unconfirmed. Reload the employee before retrying.');}}finally{end(run.n);}
 }
 async function signOut(){const run=begin();if(!run)return;clear();try{const r=await fetch('/api/hft/live-masters/signout',{method:'POST',credentials:'same-origin',cache:'no-store'});if(!r.ok)throw Error('SIGNOUT');setMessage('Signed out.');}catch{if(run.n===generation.current)setMessage('Sign-out unconfirmed. Close this tab.');}finally{end(run.n);}}
 const canRoles=!!context?.scopes.some(s=>s.permissions.includes('roles.read'));
 return <WorkspaceShell session={context} title="Employee account" section="Administration / Employee account" description="Manage your registered identity and review your verified employee access." active="/employee/account" links={accountNavigation(canRoles,context?.masterReadEnabled===true&&context.registrationWarehouses.length>0,!!context&&(context.registrationWarehouses.length>0||context.employeeMasterEnabled===true&&context.scopes.some(s=>s.permissions.includes('module.EMPLOYEES.read'))),!!context&&(context.masterReadEnabled===true&&context.registrationWarehouses.length>0||context.governedMastersEnabled===true&&(context.registrationWarehouses.length>0||context.scopes.some(s=>s.permissions.includes('module.ITEMS.read')||s.permissions.includes('module.SUPPLIERS.read')))),context?.qrMediaEnabled===true&&context.scopes.some(s=>s.permissions.length>0),context?.grnWorkflowAvailable===true&&context.scopes.some(s=>s.permissions.length>0),context?.stockReadEnabled===true&&context.scopes.some(s=>s.permissions.includes('stock.read')),context?.employeeCountEnabled===true&&context.scopes.some(s=>s.permissions.includes('stock.read')))}
  actions={context?<><button type="button" disabled={busy} onClick={()=>void refresh()}>Refresh access</button><button type="button" disabled={busy} onClick={()=>void signOut()}>Sign out</button></>:null}>
 {context&&<SummaryCards label="Verified account summary" cards={[
  {label:'Home company',value:context.legalEntityId},
  {label:'Home scopes',value:context.scopes.length},
  {label:'Shared operational scopes',value:context.sharedScopes?.length??'—'},
  {label:'Registration warehouses',value:context.registrationWarehouses.length}
 ]}/>}
 <div className={styles.stack}>
 <div className={styles.notice} role="status" aria-live="polite" aria-busy={busy}><p>{busy?'Verifying employee access…':message}</p></div>
 <div className={styles.accountGrid}>
 <section className="panel"><h2>Account identity</h2>{!context?<><p>Use your registered corporate email to open your employee workspace.</p><a className={styles.primary} href="/api/hft/live-masters/auth/start?return=employee">Sign in with Google</a> <button type="button" disabled={busy} onClick={()=>void refresh()}>Retry access check</button></>:<>
 <h3>{context.fullName}</h3><p>{context.email}</p><dl className={styles.scope}><div><dt>Employee ID</dt><dd>{context.employeeId}</dd></div><div><dt>Legal entity</dt><dd>{context.legalEntityId}</dd></div><div><dt>Site</dt><dd>{context.siteId}</dd></div><div><dt>Access status</dt><dd>{context.sharedScopes?.length?'Operational assignment active':context.state==='PENDING_ROLE'?'No home-company role assigned':'Role assigned'}</dd></div></dl></>}</section>
 {context&&<section className="panel"><h2>My access</h2>{context.state==='PENDING_ROLE'&&!context.sharedScopes?.length?<p>{context.phase1DirectEnabled&&context.sharedScopes===undefined?'Shared-company access could not be verified. Refresh your account.':'No active operational assignments returned.'}</p>:<>{context.scopes.map(s=><div key={s.warehouseId}><h3>Warehouse: {s.warehouseId}</h3><ul className={styles.permissions}>{s.permissions.map(p=><li key={p} title={p} className={styles.permission}>{permissionLabel(p)}</li>)}</ul></div>)}
 {context.sharedScopes?.map(x=><div key={JSON.stringify([x.legalEntityId,x.siteId,x.warehouseId,x.role])}><h3>Operational warehouse: {x.warehouseId}</h3><p>{x.legalEntityId} / {x.siteId} · {(x.roles??[x.role]).map(r=>r.replaceAll('_',' ')).join(', ')}</p>{(x.roles??[x.role]).includes('STORES_IN_CHARGE')&&<StoresAccess account={context} scope={x}/>}</div>)}{canRoles&&<Link className={styles.primary} href="/settings/users-roles">Open Users &amp; Roles</Link>}<p className="masters-help">Stock posting and other business modules require separate operational admission.</p></>}</section>}
 </div>
  {context&&context.registrationWarehouses.length>0&&<section className="panel"><h2>Employee email registration</h2><p>Owner Admin only. Search the canonical Employee Master, then register or edit a verified employee’s email. Registration does not grant a business role.</p>
 <form className={styles.form+' '+styles.formRow} onSubmit={e=>{e.preventDefault();void lookup();}}><label>Administration warehouse <select value={warehouse} disabled={busy} onChange={e=>{setWarehouse(e.target.value);setTarget(null);setDirectory(null);setEmail('');setReason('');clearRecovery();}}>{context.registrationWarehouses.map(w=><option key={w}>{w}</option>)}</select></label> <label>Employee ID <input value={employee} required maxLength={128} disabled={busy} onChange={e=>{setEmployee(e.target.value);setTarget(null);setEmail('');setReason('');clearRecovery();}}/></label> <button disabled={busy}>Find employee</button></form>
 <form className={styles.form+' '+styles.searchRow} onSubmit={e=>{e.preventDefault();void searchDirectory();}}><label>Search canonical employees <input value={search} maxLength={80} disabled={busy} onChange={e=>setSearch(e.target.value)} placeholder="Employee ID or name"/></label> <button disabled={busy}>Search employees</button></form>
 {directory&&<div className={styles.directory}><h3>Canonical Employee Master</h3>{directory.length===0?<p>No matching records in this authorized site.</p>:<div className={styles.tableWrap}><table><thead><tr><th>Employee</th><th>Department / designation</th><th>Registered email</th><th>Registration</th><th>Action</th></tr></thead><tbody>{directory.map(row=><tr key={row.employeeId}><td>{row.fullName} · {row.employeeId}</td><td>{row.department} / {row.designation}</td><td>{row.email??'—'}</td><td>{custodyRecipient(row.employeeId,row.department,row.designation)&&row.registrationStatus==='BINDING_REQUIRED'?'Custody only · No login required':row.registrationStatus.replaceAll('_',' ')}</td><td>{custodyRecipient(row.employeeId,row.department,row.designation)&&row.registrationStatus==='BINDING_REQUIRED'?<span>Recipient only</span>:<button type="button" disabled={busy||!row.active||row.registrationStatus==='BINDING_REQUIRED'||row.registrationStatus==='BINDING_CHANGED'} onClick={()=>void lookup(row.employeeId)}>Select {row.employeeId}</button>}</td></tr>)}</tbody></table></div>}<small>Only employees who need access require onboarding. Custody records alone do not grant access. Inactive employees cannot register or sign in.</small></div>}
 {target&&<form className={styles.form+' '+styles.editor} onSubmit={e=>{e.preventDefault();if(recover)void rebind();else void save();}}><h3>{target.fullName} ({target.employeeId})</h3><p>{target.bound?'Provider identity already bound; email changes preserve that subject.':'Provider identity will bind after verified first sign-in.'}</p><label>Registered email <input type="email" required maxLength={254} value={email} disabled={busy} onChange={e=>setEmail(e.target.value)}/></label> <label>Reason <input required minLength={8} maxLength={500} value={reason} disabled={busy} onChange={e=>setReason(e.target.value)}/></label> {target.bound&&<p><button type="button" disabled={busy} onClick={()=>{setRecover(v=>!v);setEvidence('');setConfirmed(false);}}>{recover?'Cancel provider replacement':'Replace provider identity'}</button></p>}
 {recover&&<div className={styles.recovery}><p role="alert">This retires the old Google subject permanently and invalidates its sessions. Revoke every current and scheduled role first. Independently verify the employee and new mailbox; retain the recovery record.</p><label>Recovery evidence SHA-256 <input required pattern="[0-9a-f]{64}" maxLength={64} disabled={busy} value={evidence} onChange={e=>setEvidence(e.target.value)}/></label><label className={styles.check}><input type="checkbox" checked={confirmed} disabled={busy} onChange={e=>setConfirmed(e.target.checked)}/>I authorize this verified provider replacement.</label></div>}
 <button className={styles.primary} disabled={busy||reason.trim().length<8||(recover&&(!confirmed||!/^[0-9a-f]{64}$/.test(evidence)||evidence==='0'.repeat(64)))}>{recover?'Authorize provider replacement':'Save email'}</button></form>}</section>}

 </div></WorkspaceShell>;
}

