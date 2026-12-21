'use client';
import {custodyRecipient} from '../../recipient-display';
import {scheduleSessionExpiry} from '../../session-expiry';
import Link from 'next/link';
import {useEffect,useState} from 'react';
import {WorkspaceShell,accountNavigation} from '../../workspace-shell';
import s from '../../administration.module.css';
import SummaryCards from '../../summary-cards';
type Context={phase1DirectEnabled?:boolean;employeeId:string;fullName:string;email:string;legalEntityId:string;siteId:string;expiresAt:number;registrationWarehouses:string[];masterReadEnabled?:boolean};
type Row={employeeId:string;fullName:string;department:string|null;designation:string|null;active:boolean;email:string|null;registrationStatus:string};
async function read(body:unknown,signal:AbortSignal){
 const r=await fetch('/api/hft/employee-account',{method:'POST',credentials:'same-origin',cache:'no-store',headers:{'Content-Type':'application/json'},body:JSON.stringify(body),signal});
 if(!r.ok)throw Error(r.status===401?'Sign in again to continue.':r.status===403?'Current role or scope does not allow directory access.':'Canonical employee directory unavailable.');
 return r.json();
}
function context(v:Context):Context{
 if(!v||typeof v.employeeId!=='string'||typeof v.fullName!=='string'||typeof v.email!=='string'||typeof v.legalEntityId!=='string'||typeof v.siteId!=='string'||!Array.isArray(v.registrationWarehouses)||!v.registrationWarehouses.length||v.registrationWarehouses.some(w=>typeof w!=='string')||!Number.isSafeInteger(v.expiresAt)||v.expiresAt<=Date.now()/1000)throw Error('Owner Admin directory access is required.');
 return v;
}
export function ReadOnlyEmployeeDirectory(){
 const [access,setAccess]=useState<Context|null>(null),[warehouse,setWarehouse]=useState(''),[query,setQuery]=useState(''),[search,setSearch]=useState(''),[refresh,setRefresh]=useState(0);
 const [rows,setRows]=useState<Row[]|null>(null),[message,setMessage]=useState('Checking verified employee access…');
 useEffect(()=>{const c=new AbortController();setRows(null);setAccess(null);setMessage('Reading canonical employee directory…');
  (async()=>{
   const a=context(await read({action:'CONTEXT'},c.signal));
   const w=warehouse||a.registrationWarehouses[0];
   if(!a.registrationWarehouses.includes(w))throw Error('Current warehouse access is no longer authorized.');
   const result=await read({action:'DIRECTORY',warehouseId:w,query:search},c.signal);
   if(result.state!=='DIRECTORY_VERIFIED'||!Array.isArray(result.employees)||result.employees.length>30||result.employees.some((x:Row)=>!x||typeof x.employeeId!=='string'||x.employeeId===a.employeeId||typeof x.fullName!=='string'||typeof x.active!=='boolean'||typeof x.registrationStatus!=='string'))throw Error('Employee directory readback could not be verified.');
   if(c.signal.aborted||a.expiresAt<=Date.now()/1000)return;
   const own:Row={employeeId:a.employeeId,fullName:a.fullName,department:null,designation:null,active:true,email:a.email,registrationStatus:'VERIFIED CURRENT ACCOUNT'};
   const term=search.toLowerCase(),matchesOwn=own.employeeId.toLowerCase().includes(term)||own.fullName.toLowerCase().includes(term);
   setAccess(a);setRows([...(matchesOwn?[own]:[]),...result.employees]);setMessage('Canonical employee directory verified.');
  })().catch(e=>{if(!c.signal.aborted){setAccess(null);setRows(null);setMessage(e instanceof Error?e.message:'Directory unavailable.');}});
  return()=>c.abort();
 },[warehouse,search,refresh]);
 useEffect(()=>{if(!access)return;return scheduleSessionExpiry(access.expiresAt,()=>{setAccess(null);setRows(null);setMessage('Session expired. Sign in again.');});},[access]);
 return <WorkspaceShell session={access} title="Employee Master" section="Administration / Employee Master" description="Search the existing authorized employee directory." active="/masters/employees" links={accountNavigation(!!access,access?.masterReadEnabled===true,true,access?.masterReadEnabled===true)}>
 {access&&rows&&<SummaryCards label="Employee directory summary" cards={[
  {label:'Employees in results',value:rows.filter(x=>!custodyRecipient(x.employeeId,x.department,x.designation)).length,note:'Selected site and search'},
  {label:'Active employees',value:rows.filter(x=>x.active&&!custodyRecipient(x.employeeId,x.department,x.designation)).length,note:'Within these results'},
  {label:'Custody only',value:rows.filter(x=>custodyRecipient(x.employeeId,x.department,x.designation)).length,note:'Named stock recipients'},
  {label:'Warehouse',value:warehouse||access.registrationWarehouses[0],note:access.siteId}
 ]}/>}
 <div className={s.stack}>
 <div className={s.notice}><strong>Read-only access</strong><p>This directory is for lookup. {access?.phase1DirectEnabled&&<Link href={'/masters/direct?directory=EMPLOYEE&scope='+encodeURIComponent(JSON.stringify([access.legalEntityId,access.siteId,warehouse||access.registrationWarehouses[0]]))}>Manage employees in Master data</Link>}</p></div>
 <div className={s.notice} role="status" aria-live="polite">{message} {!access&&<Link href="/employee/account">Open employee account</Link>}</div>
 {access&&rows&&<section className="panel"><h2>Employee directory</h2><p>{access.legalEntityId} / {access.siteId}</p>
 <form className={s.form+' '+s.formRow} onSubmit={e=>{e.preventDefault();setRows(null);setSearch(query.trim());setRefresh(x=>x+1);}}>
 <label>Authorized warehouse<select value={warehouse||access.registrationWarehouses[0]} onChange={e=>{setRows(null);setWarehouse(e.target.value);}}>{access.registrationWarehouses.map(w=><option key={w}>{w}</option>)}</select></label>
 <label>Employee name or ID<input value={query} maxLength={80} onChange={e=>setQuery(e.target.value)}/></label><button>Search employees</button></form>
 <p>{rows.length} matching records returned. Up to 30 other employees plus your verified account.</p>
 <div className={s.tableWrap}><table><thead><tr><th>Employee ID</th><th>Name</th><th>Department</th><th>Designation</th><th>Status</th><th>Registration</th></tr></thead><tbody>{rows.map(x=><tr key={x.employeeId}><td>{x.employeeId}</td><td>{x.fullName}</td><td>{x.department??'Not returned'}</td><td>{x.designation??'Not returned'}</td><td>{x.active?'Active':'Inactive'}</td><td>{custodyRecipient(x.employeeId,x.department,x.designation)&&x.registrationStatus==='BINDING_REQUIRED'?'Custody only · No login required':x.registrationStatus.replaceAll('_',' ')}</td></tr>)}</tbody></table></div>
 {!rows.length&&<p>No matching employee records in this scope.</p>}
 <div className={s.actions}><button type="button" onClick={()=>{setRows(null);setRefresh(x=>x+1);}}>Refresh directory</button><Link href="/employee/account">Employee account and email registration</Link><Link href="/settings/users-roles">Users &amp; Roles</Link></div>
 </section>}</div></WorkspaceShell>;
}
