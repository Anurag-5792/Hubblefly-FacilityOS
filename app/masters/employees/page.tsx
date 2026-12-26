'use client';
import {ActionDialog} from '../../action-dialog';
import {scheduleSessionExpiry} from '../../session-expiry';
import SummaryCards from '../../summary-cards';
import Link from 'next/link';
import {useCallback,useEffect,useRef,useState} from 'react';
import {WorkspaceShell,accountNavigation} from '../../workspace-shell';
import s from '../../administration.module.css';
import {ReadOnlyEmployeeDirectory} from './read-only-directory';

type Access={employeeId:string;legalEntityId:string;siteId:string;expiresAt:number;employeeMasterEnabled?:boolean;masterReadEnabled?:boolean;registrationWarehouses:string[];scopes:{warehouseId:string;permissions:string[]}[]};
type Employee={record_id:string;version:number|string;active:boolean;values:{fullName:string;department:string;designation:string;siteId:string}};
type Change={request_id:string;record_id:string;operation:string;expected_version:number|string;state:string;reason:string;requester_subject:string;payload_sha256:string;policy_revision?:string;proposed_values?:Record<string,string>};
type Target={employeeId:string;fullName:string;email:string|null;version:number;employeeVersion:number;bound:boolean};
type Editor={operation:'CREATE'|'EDIT'|'ACTIVATE';recordId:string;expectedVersion:string;fullName:string;department:string;designation:string;reason:string};
type Intent='LIST'|'GET'|'REQUESTS'|'REVIEW_QUEUE';
const endpoint='/api/hft/employee-master',account='/api/hft/employee-account',marker='hf111.employee-master.unconfirmed';
const emptyEditor:Editor={operation:'CREATE',recordId:'',expectedVersion:'0',fullName:'',department:'',designation:'',reason:''};
const messages:Record<string,string>={
 HF111_ACCESS_DENIED:'Your current employee role or governed scope does not allow this operation.',
 HF111_TARGET_PERSON_EVIDENCE_REQUIRED:'Independent verified person evidence has not been admitted. Complete the governance enrollment before binding.',
 HF111_INDEPENDENT_REVIEW_REQUIRED:'The maker cannot approve their own request. A separately qualified reviewer must decide.',
 HF111_REVISION_OR_STATE_CONFLICT:'The record or request has changed. Reload the canonical source.',
 HF111_COMMIT_UNCONFIRMED:'The server could not confirm the committed outcome. Check the original request before any retry.',
 HF101_SESSION_REQUIRED:'Your session is no longer valid. Sign in again.',
 HF111_SOURCE_UNAVAILABLE:'The protected employee backend is unavailable or has not been admitted.',
 HF111_INPUT_DENIED:'Check the required fields and exact employee ID.'
};
class Failure extends Error{constructor(readonly status:number,readonly code:string){super(messages[code]??'The request was rejected or could not be verified.');}}
async function post(path:string,payload:unknown,signal:AbortSignal){
 const r=await fetch(path,{method:'POST',credentials:'same-origin',cache:'no-store',headers:{'Content-Type':'application/json'},body:JSON.stringify(payload),signal});
 const v=await r.json();if(!r.ok)throw new Failure(r.status,String(v.code??''));return v;
}
function warehouses(a:Access){return [...new Set([...a.registrationWarehouses,...a.scopes.filter(x=>x.permissions.includes('module.EMPLOYEES.read')).map(x=>x.warehouseId)])];}
function authorized(a:Access,w:string,permission:string){return a.registrationWarehouses.includes(w)||a.scopes.some(x=>x.warehouseId===w&&x.permissions.includes(permission)&&x.permissions.includes('module.EMPLOYEES.read'));}
export default function EmployeeMaster(){
 const [readOnly,setReadOnly]=useState(false);
 const [access,setAccess]=useState<Access|null>(null),[warehouse,setWarehouse]=useState(''),[search,setSearch]=useState('');
 const [rows,setRows]=useState<Employee[]|null>(null),[requests,setRequests]=useState<Change[]|null>(null),[queue,setQueue]=useState<Change[]|null>(null);
 const [selected,setSelected]=useState<Employee|null>(null),[editor,setEditor]=useState<Editor|null>(null),[target,setTarget]=useState<Target|null>(null);
 const [review,setReview]=useState<Change|null>(null),[reason,setReason]=useState(''),[evidence,setEvidence]=useState(''),[email,setEmail]=useState('');
 const [message,setMessage]=useState('Checking verified employee access…'),[busy,setBusy]=useState(false),[pending,setPending]=useState('');
 const control=useRef<AbortController|null>(null),locked=useRef(false),generation=useRef(0);
 const clearDetail=()=>{setSelected(null);setEditor(null);setTarget(null);setReview(null);setReason('');setEvidence('');setEmail('');};
 const invalidate=useCallback(()=>{generation.current++;control.current?.abort();locked.current=false;},[]);
 const forget=useCallback(()=>{invalidate();setBusy(false);setAccess(null);setWarehouse('');setRows(null);setRequests(null);setQueue(null);setSelected(null);setEditor(null);setTarget(null);setReview(null);setReason('');setEvidence('');setEmail('');},[invalidate]);
 const begin=()=>{if(locked.current)return null;locked.current=true;control.current?.abort();control.current=new AbortController();setBusy(true);return {n:++generation.current,signal:control.current.signal};};
 const end=(n:number)=>{if(generation.current===n){locked.current=false;setBusy(false);}};
 function report(e:unknown){if(e instanceof Failure&&(e.status===401||e.status===403))forget();setMessage(e instanceof Error?e.message:'Protected service unavailable.');}
 useEffect(()=>{const c=new AbortController();
  try{setPending(sessionStorage.getItem(marker)??'');}catch{setPending('Browser reconciliation storage unavailable');}
  post(account,{action:'CONTEXT'},c.signal).then((a:Access)=>{
   if(c.signal.aborted)return;
   if(a.employeeMasterEnabled!==true&&Array.isArray(a.registrationWarehouses)&&a.registrationWarehouses.length>0&&Number.isSafeInteger(a.expiresAt)&&a.expiresAt>Date.now()/1000){setReadOnly(true);return;}
   if(a.employeeMasterEnabled!==true||!Array.isArray(a.registrationWarehouses)||!Array.isArray(a.scopes)||!Number.isSafeInteger(a.expiresAt)||a.expiresAt<=Date.now()/1000||!warehouses(a).length)throw Error('Employee Master access has not been admitted.');
   setAccess(a);setWarehouse(warehouses(a)[0]);setMessage('Employee access verified. Search canonical employees or open the review queue.');
  }).catch(e=>{if(!c.signal.aborted){forget();setMessage(e.message);}});
  return()=>{c.abort();invalidate();};
 },[forget,invalidate]);
 useEffect(()=>{if(!access)return;return scheduleSessionExpiry(access.expiresAt,()=>{forget();setMessage('Session expired. Sign in again.');});},[access,forget]);
 const scope=access&&warehouse?{legalEntityId:access.legalEntityId,siteId:access.siteId,warehouseId:warehouse}:null;
 const owner=!!access?.registrationWarehouses.includes(warehouse),canCreate=!!access&&authorized(access,warehouse,'module.EMPLOYEES.create'),canUpdate=!!access&&authorized(access,warehouse,'module.EMPLOYEES.update');
 async function read(intent:Intent,id?:string,q=search.trim()){
  if(!scope)return;const run=begin();if(!run)return;
  if(intent==='LIST'){setRows(null);clearDetail();}else if(intent==='GET')clearDetail();else if(intent==='REQUESTS')setRequests(null);else{setQueue(null);setReview(null);}
  try{
   const v=await post(endpoint,{action:'READ',payload:{intent,kind:'EMPLOYEE',...scope,search:intent==='LIST'?q:'',...(id?{recordId:id}:{})}},run.signal);
   if(run.n!==generation.current)return;
   if(v.state!=='AVAILABLE'||!Array.isArray(v.records)||v.records.length>50)throw Error('Canonical readback unavailable.');
   if(intent==='LIST')setRows(v.records);
   else if(intent==='GET'){if(v.records.length!==1||v.records[0].record_id!==id)throw Error('Employee not found in current scope.');setSelected(v.records[0]);}
   else if(intent==='REQUESTS')setRequests(v.records);else setQueue(v.records);
   setMessage('Canonical records verified. Up to 50 records per query.');
  }catch(e){if(run.n===generation.current)report(e);}finally{end(run.n);}
 }
 useEffect(()=>{if(access&&warehouse)void read('LIST',undefined,'');},[access,warehouse]); // eslint-disable-line react-hooks/exhaustive-deps
 function recordPending(id:string){sessionStorage.setItem(marker,id);setPending(id);}
 function clearPending(){sessionStorage.removeItem(marker);setPending('');}
 async function mutate(path:string,payload:unknown,id:string,success:(v:Record<string,unknown>)=>void){
  if(pending||!scope)return;const run=begin();if(!run)return;
  try{recordPending(id);}catch{setPending('Browser reconciliation storage unavailable');setMessage('Cannot safely track this operation. No request sent.');end(run.n);return;}
  try{
   const v=await post(path,payload,run.signal);if(run.n!==generation.current)return;
   success(v);clearPending();
  }catch(e){if(run.n===generation.current){
   if(e instanceof Failure&&[400,401,403,415,422].includes(e.status)||e instanceof Failure&&['HF111_TARGET_PERSON_EVIDENCE_REQUIRED','HF111_INDEPENDENT_REVIEW_REQUIRED','HF111_REVISION_OR_STATE_CONFLICT'].includes(e.code)){try{clearPending();}catch{/* keep marker */}}
   report(e);
   if(!(e instanceof Failure))setMessage('Request outcome could not be confirmed. Reconcile the original request before any new mutation.');
  }}finally{end(run.n);}
 }
 function submit(){
  if(!editor||!scope)return;const id=crypto.randomUUID(),op=editor.operation;
  const payload={contractVersion:'HFT-R1-P3-MASTER-V1',requestId:id,kind:'EMPLOYEE',operation:op,...scope,recordId:editor.recordId,expectedVersion:editor.expectedVersion,reason:editor.reason.trim(),values:op==='ACTIVATE'?{}:{fullName:editor.fullName.trim(),department:editor.department.trim(),designation:editor.designation.trim(),siteId:scope.siteId}};
  void mutate(endpoint,{action:'SUBMIT',payload},id,v=>{if(v.state!=='PENDING_APPROVAL'||v.requestId!==id)throw Error('Request not verified.');setEditor(null);setRows(null);setSelected(null);setRequests(null);setMessage('Request saved and read back. Awaiting independent approval. Open My requests to track it.');});
 }
 function decide(decision:'APPROVED'|'DENIED'){
  if(!review||!scope||!review.policy_revision||!window.confirm('Record this independent decision?'))return;
  const payload={decisionVersion:'HFT-R1-P3-EMPLOYEE-DECISION-V1',requestId:review.request_id,requestPayloadSha256:review.payload_sha256,recordId:review.record_id,expectedVersion:String(review.expected_version),policyRevision:review.policy_revision,decision,evidenceSha256:evidence.trim(),reason:reason.trim(),...scope};
  void mutate(endpoint,{action:'DECIDE',payload},review.request_id,v=>{if(!['APPLIED','DENIED'].includes(String(v.state))||v.requestId!==review.request_id)throw Error('Decision not verified.');setReview(null);setQueue(null);setRows(null);setSelected(null);setReason('');setEvidence('');setMessage(v.state==='APPLIED'?'Independent approval applied and canonical employee readback verified. Refresh the list.':'Independent denial recorded.');});
 }
 function bind(){
  if(!scope||!selected)return;const id=crypto.randomUUID();
  const payload={requestId:id,kind:'EMPLOYEE',...scope,recordId:selected.record_id,expectedVersion:String(selected.version),reason:reason.trim()};
  void mutate(endpoint,{action:'BIND',payload},id,v=>{if(v.state!=='BINDING_VERIFIED'||v.employeeId!==selected.record_id||v.rolesGranted!==false||!v.target)throw Error('Binding not verified.');const t=v.target as Target;setTarget(t);setEmail(t.email??'');setReason('');setMessage('Independently admitted identity bound and read back. Register the verified email next; no role was granted.');});
 }
 async function loadEmail(){
  if(!scope||!selected)return;const run=begin();if(!run)return;
  setTarget(null);setEmail('');setReason('');
  try{const v=await post(account,{action:'TARGET',employeeId:selected.record_id,warehouseId:scope.warehouseId},run.signal);
   if(run.n!==generation.current)return;
   if(v.state!=='TARGET_VERIFIED'||v.target?.employeeId!==selected.record_id||String(v.target.employeeVersion)!==String(selected.version))throw Error('Employee revision or identity changed. Reload before registration.');
   setTarget(v.target);setEmail(v.target.email??'');setMessage('Canonical email registration loaded.');
  }catch(e){if(run.n===generation.current)report(e);}finally{end(run.n);}
 }
 function register(){
  if(!target||!scope)return;
  void mutate(account,{action:'REGISTER',employeeId:target.employeeId,warehouseId:scope.warehouseId,email:email.trim(),version:target.version,reason:reason.trim()},crypto.randomUUID(),v=>{
   if(v.state!=='SAVED_VERIFIED'||!v.target||(v.target as Target).employeeId!==target.employeeId)throw Error('Registration not verified.');
   setTarget(v.target as Target);setReason('');setMessage('Email saved and independently read back. Employee must sign in with the registered verified email before role assignment.');
  });
 }
 const disabled=busy||!!pending;
 if(readOnly)return <ReadOnlyEmployeeDirectory/>;
 return <WorkspaceShell session={access} title="Employee Master" section="Administration / Employee Master" description="Governed employee records, independent approvals and verified identity onboarding." active="/masters/employees" links={accountNavigation(!!access?.scopes.some(x=>x.permissions.includes('roles.read')),access?.masterReadEnabled===true&&!!access.registrationWarehouses.length,true)}
 actions={access?<button className={s.primary} disabled={disabled||!canCreate} onClick={()=>{clearDetail();setEditor({...emptyEditor});}}>Add Employee</button>:undefined}>
 {access&&!rows&&<SummaryCards label="Directory scope" cards={[
  {label:'Company',value:access.legalEntityId,note:access.siteId},
  {label:'Warehouse',value:warehouse||'Select scope'},
  {label:'Review queue loaded',value:queue?.length??'—',note:'Current authorized scope'},
  {label:'Unconfirmed request',value:pending?'Check status':'None',critical:!!pending}
 ]}/>}
 {access&&rows&&<SummaryCards label="Employee search summary" cards={[
  {label:'Employees returned',value:rows.length,note:'Current search result'},
  {label:'Active in result',value:rows.filter(r=>r.active).length},
  {label:'Inactive in result',value:rows.filter(r=>!r.active).length},
  {label:'Review queue loaded',value:queue?.length??'—'}
 ]}/>}
 <div className={s.stack}>
 <div className={s.notice} role="status" aria-live="polite" aria-busy={busy}>{busy?'Verifying protected employee service…':message} {!access&&<Link href="/employee/account">Open employee account</Link>}</div>
 {pending&&<section className="panel"><h2>Unconfirmed operation</h2><p>Original request reference: <strong>{pending}</strong>. Search the employee and inspect My requests or the review queue before proceeding. Do not resubmit an uncertain change.</p><button disabled={busy||!access} onClick={()=>{if(window.confirm('Confirm that the original outcome has been independently reconciled.')){try{clearPending();setMessage('Reconciliation acknowledged. Refresh the source before editing.');}catch{setMessage('Tracking storage unavailable.');}}}}>Acknowledge reconciled outcome</button></section>}
 {access&&scope&&<>
 <section className="panel"><h2>Employee directory</h2><p>{scope.legalEntityId} / {scope.siteId}</p>
 <form className={s.form+' '+s.formRow} onSubmit={e=>{e.preventDefault();void read('LIST');}}>
 <label>Authorized warehouse<select disabled={busy} value={warehouse} onChange={e=>{setWarehouse(e.target.value);setRows(null);setRequests(null);setQueue(null);clearDetail();}}>{warehouses(access).map(w=><option key={w}>{w}</option>)}</select></label>
 <label>Employee ID search<input value={search} maxLength={80} disabled={busy} onChange={e=>setSearch(e.target.value)} placeholder="Employee ID or part of ID"/></label><button disabled={busy}>Search employees</button></form>
 <div className={s.actions}><button disabled={busy} onClick={()=>void read('LIST',undefined,'')}>Refresh directory</button><button disabled={busy} onClick={()=>void read('REQUESTS')}>My requests</button><button disabled={busy} onClick={()=>void read('REVIEW_QUEUE')}>Independent review queue</button></div>
 {rows&&<div className={s.directory}><p>{rows.length} matching employees. Maximum 50 per query.</p><div className={s.tableWrap}><table><thead><tr><th>Employee ID</th><th>Name</th><th>Department</th><th>Designation</th><th>Status</th><th>Revision</th><th>Action</th></tr></thead><tbody>{rows.map(r=><tr key={r.record_id}><td>{r.record_id}</td><td>{r.values.fullName}</td><td>{r.values.department}</td><td>{r.values.designation}</td><td>{r.active?'Active':'Inactive'}</td><td>{r.version}</td><td><button disabled={busy} onClick={()=>void read('GET',r.record_id)}>Open {r.record_id}</button></td></tr>)}</tbody></table></div>{!rows.length&&<p>No matching employees in this scope.</p>}</div>}
 </section>
 {selected&&<section className="panel"><h2>{selected.values.fullName}</h2><p>{selected.record_id} · {selected.active?'Active':'Inactive'} · Revision {selected.version}</p><div className={s.actions}>
 <button disabled={disabled||!canUpdate||selected.record_id===access.employeeId} onClick={()=>{setTarget(null);setEditor({operation:'EDIT',recordId:selected.record_id,expectedVersion:String(selected.version),...selected.values,reason:''});}}>Edit employee</button>
 {!selected.active&&<button disabled={disabled||!canUpdate||selected.record_id===access.employeeId} onClick={()=>{setTarget(null);setEditor({operation:'ACTIVATE',recordId:selected.record_id,expectedVersion:String(selected.version),...selected.values,reason:''});}}>Request activation</button>}
 </div>
 {selected.active&&owner&&selected.record_id!==access.employeeId&&<div className={s.editor}><h3>Identity and email onboarding</h3><p>Bind only independently admitted person evidence. No subject, person identity or role may be invented by this screen.</p><div className={s.form}><label>Onboarding reason<input maxLength={300} value={reason} disabled={disabled} onChange={e=>setReason(e.target.value)}/></label><div className={s.actions}><button type="button" disabled={disabled||reason.trim().length<8} onClick={bind}>Bind verified identity</button><button type="button" disabled={busy} onClick={()=>void loadEmail()}>Load email registration</button></div>
 {target&&<form className={s.form} onSubmit={e=>{e.preventDefault();register();}}><p>{target.bound?'Provider identity already linked.':'Verified provider identity will link on first sign-in.'}</p><label>Registered email<input type="email" maxLength={254} required value={email} disabled={disabled} onChange={e=>setEmail(e.target.value)}/></label><button className={s.primary} disabled={disabled||reason.trim().length<8}>Save email registration</button></form>}
 <Link href="/settings/users-roles">Open Users &amp; Roles after verified first sign-in</Link></div></div>}
 </section>}
 {editor&&<ActionDialog title={editor.operation==='CREATE'?'Add Employee':editor.operation==='EDIT'?'Edit Employee':'Activate employee'} busy={busy} message={message} close={()=>setEditor(null)}><p>Submit a governed request. The record changes only after independent approval.</p>
 <form className={s.form} onSubmit={e=>{e.preventDefault();submit();}}>
 <label>Employee ID<input required pattern={"[A-Z0-9][A-Z0-9._\\-]{1,63}"} maxLength={64} disabled={disabled||editor.operation!=='CREATE'} value={editor.recordId} onChange={e=>setEditor({...editor,recordId:e.target.value})}/></label>
 {editor.operation!=='ACTIVATE'&&<>{(['fullName','department','designation'] as const).map(k=><label key={k}>{k==='fullName'?'Full name':k==='department'?'Department':'Designation'}<input required maxLength={160} value={editor[k]} disabled={disabled} onChange={e=>setEditor({...editor,[k]:e.target.value})}/></label>)}</>}
 <label>Change reason<textarea required minLength={8} maxLength={300} value={editor.reason} disabled={disabled} onChange={e=>setEditor({...editor,reason:e.target.value})}/></label>
 <div className={s.actions}><button className={s.primary} disabled={disabled||editor.reason.trim().length<8}>Submit for approval</button><button type="button" disabled={busy} onClick={()=>setEditor(null)}>Cancel</button></div></form></ActionDialog>}
 {requests&&<section className="panel"><h2>My requests</h2><div className={s.tableWrap}><table><thead><tr><th>Employee</th><th>Operation</th><th>Status</th><th>Reason</th><th>Request reference</th></tr></thead><tbody>{requests.map(x=><tr key={x.request_id}><td>{x.record_id}</td><td>{x.operation}</td><td>{x.state.replaceAll('_',' ')}</td><td>{x.reason}</td><td>{x.request_id}</td></tr>)}</tbody></table></div>{!requests.length&&<p>No requests found.</p>}</section>}
 {queue&&<section className="panel"><h2>Independent review queue</h2><p>Only requests for which your current person and policy qualify are returned by PostgreSQL.</p><div className={s.tableWrap}><table><thead><tr><th>Employee</th><th>Operation</th><th>Maker</th><th>Reason</th><th>Action</th></tr></thead><tbody>{queue.map(x=><tr key={x.request_id}><td>{x.record_id}</td><td>{x.operation}</td><td>{x.requester_subject}</td><td>{x.reason}</td><td><button disabled={disabled||!canUpdate} onClick={()=>{clearDetail();setReview(x);}}>Review request</button></td></tr>)}</tbody></table></div>{!queue.length&&<p>No eligible pending approvals.</p>}</section>}
 {review&&<section className="panel"><h2>Review {review.record_id}</h2><p>{review.operation} · Expected revision {review.expected_version} · Policy revision {review.policy_revision}</p><dl className={s.scope}>{Object.entries(review.proposed_values??{}).map(([k,v])=><div key={k}><dt>{k==='fullName'?'Full name':k}</dt><dd>{v}</dd></div>)}</dl><div className={s.form}><label>Independent evidence SHA-256<input required maxLength={64} value={evidence} disabled={disabled} onChange={e=>setEvidence(e.target.value)}/></label><label>Decision reason<textarea required minLength={8} maxLength={300} value={reason} disabled={disabled} onChange={e=>setReason(e.target.value)}/></label><div className={s.actions}><button className={s.primary} disabled={disabled||reason.trim().length<8||! /^[0-9a-f]{64}$/.test(evidence)||evidence==='0'.repeat(64)} onClick={()=>decide('APPROVED')}>Approve and apply</button><button disabled={disabled||reason.trim().length<8||! /^[0-9a-f]{64}$/.test(evidence)||evidence==='0'.repeat(64)} onClick={()=>decide('DENIED')}>Deny request</button></div></div></section>}
 </>}
 </div></WorkspaceShell>;
}
