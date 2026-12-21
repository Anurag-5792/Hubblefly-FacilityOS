'use client';
import {ActionDialog} from '../../action-dialog';
import {scheduleSessionExpiry} from '../../session-expiry';
import SummaryCards from '../../summary-cards';
import Link from 'next/link';
import {useCallback,useEffect,useRef,useState} from 'react';
import {CatalogWorkspace} from '../catalog/catalog-workspace';
import {WorkspaceShell,accountNavigation} from '../../workspace-shell';
import s from '../../administration.module.css';

type Kind='SUPPLIER'|'ITEM'|'ITEM_VERSION';
type Intent='LIST'|'GET'|'REQUESTS'|'REVIEW_QUEUE';
type Scope={legalEntityId:string;siteId:string;warehouseId:string};
type Access={employeeId:string;legalEntityId:string;siteId:string;expiresAt:number;governedMastersEnabled?:boolean;manufacturingVersionsEnabled?:boolean;masterReadEnabled?:boolean;employeeMasterEnabled?:boolean;registrationWarehouses:string[];scopes:{warehouseId:string;permissions:string[]}[]};
type Row={record_id:string;version:number|string;active:boolean;kind:Kind;values:Record<string,string>};
type Change={request_id:string;record_id:string;kind:Kind;operation:string;expected_version:number|string;state:string;reason:string;requester_subject:string;payload_sha256:string;policy_revision?:string;proposed_values?:Record<string,string>};
type Editor={operation:'CREATE'|'EDIT'|'ACTIVATE'|'DEACTIVATE';recordId:string;itemCode:string;versionCode:string;expectedVersion:string;legalName:string;description:string;uom:string;controlType:string;reason:string};
const endpoint='/api/hft/governed-masters',account='/api/hft/employee-account',marker='hf112.governed-master.unconfirmed';
const titles={SUPPLIER:'Supplier Master',ITEM:'Item Master',ITEM_VERSION:'Manufacturing versions'};
const moduleFor=(k:Kind)=>k==='SUPPLIER'?'SUPPLIERS':'ITEMS';
const fresh:Editor={operation:'CREATE',recordId:'',expectedVersion:'0',itemCode:'',versionCode:'',legalName:'',description:'',uom:'',controlType:'NONE',reason:''};
const messages:Record<string,string>={
 HF111_ACCESS_DENIED:'Your current employee role or governed scope does not permit this operation.',
 HF111_INDEPENDENT_REVIEW_REQUIRED:'A separately qualified reviewer must decide this request. Self-approval is not permitted.',
 HF111_REVISION_OR_STATE_CONFLICT:'The record or request has changed. Reload the canonical source.',
 HF111_COMMIT_UNCONFIRMED:'The original operation needs reconciliation before another mutation.',
 HF101_SESSION_REQUIRED:'Session expired or revoked. Sign in again.',
 HF111_SOURCE_UNAVAILABLE:'The protected master service is unavailable or not yet admitted.',
 HF111_INPUT_DENIED:'Check the required fields, literal UOM and identifier format.',
 HF112_ITEM_DESCRIPTION_ONLY:'Existing UOM and tracking type must remain unchanged. Reload the item revision.',
 HF112_MASTER_ACTION_DENIED:'This action is outside the admitted master workflow.',
 HF112_PROTECTED_HISTORY:'Existing protected item history prevents this edit under the current P3 policy.',
 HF113_APPROVED_PRIMARY_REQUIRED:'Exactly one approved primary image is required before version activation.',
 HF113_CANONICAL_ITEM_REQUIRED:'Create the canonical item before creating its manufacturing version.',
 HF113_EXISTING_VERSION_HISTORY_REQUIRED:'This inherited version needs independently admitted lifecycle history.',
 HF113_VERSION_OPERATIONAL_HISTORY_HOLD:'Retirement is held because the item has protected operational history.',
 HF113_VERSION_ACTION_DENIED:'This manufacturing-version transition is not admitted.'
};
class Failure extends Error{constructor(readonly status:number,readonly code:string){super(messages[code]??'The protected request was rejected or unavailable.');}}
async function post(path:string,payload:unknown,signal:AbortSignal){
 const r=await fetch(path,{method:'POST',credentials:'same-origin',cache:'no-store',headers:{'Content-Type':'application/json'},body:JSON.stringify(payload),signal});
 const v=await r.json();if(!r.ok)throw new Failure(r.status,String(v.code??''));return v;
}
function warehouses(a:Access,k:Kind){if(k==='ITEM_VERSION'&&a.manufacturingVersionsEnabled!==true)return [];return [...new Set([...a.registrationWarehouses,...a.scopes.filter(x=>x.permissions.includes('module.'+moduleFor(k)+'.read')).map(x=>x.warehouseId)])];}
function authorized(a:Access,k:Kind,w:string,action:string){return a.registrationWarehouses.includes(w)||a.scopes.some(x=>x.warehouseId===w&&x.permissions.includes('module.'+moduleFor(k)+'.'+action)&&x.permissions.includes('module.'+moduleFor(k)+'.read'));}
export default function GovernedMasters(){
 const [readOnly,setReadOnly]=useState(false);
 const [access,setAccess]=useState<Access|null>(null),[kind,setKind]=useState<Kind>('SUPPLIER'),[warehouse,setWarehouse]=useState(''),[search,setSearch]=useState('');
 const [rows,setRows]=useState<Row[]|null>(null),[requests,setRequests]=useState<Change[]|null>(null),[queue,setQueue]=useState<Change[]|null>(null);
 const [selected,setSelected]=useState<Row|null>(null),[editor,setEditor]=useState<Editor|null>(null),[review,setReview]=useState<Change|null>(null);
 const [reason,setReason]=useState(''),[evidence,setEvidence]=useState(''),[message,setMessage]=useState('Checking verified employee access…'),[busy,setBusy]=useState(false),[pending,setPending]=useState('');
 const control=useRef<AbortController|null>(null),locked=useRef(false),generation=useRef(0);
 const clearDetail=()=>{setSelected(null);setEditor(null);setReview(null);setReason('');setEvidence('');};
 const invalidate=useCallback(()=>{generation.current++;control.current?.abort();locked.current=false;},[]);
 const forget=useCallback(()=>{invalidate();setBusy(false);setAccess(null);setWarehouse('');setRows(null);setRequests(null);setQueue(null);setSelected(null);setEditor(null);setReview(null);setReason('');setEvidence('');},[invalidate]);
 const begin=()=>{if(locked.current)return null;locked.current=true;control.current?.abort();control.current=new AbortController();setBusy(true);return {n:++generation.current,signal:control.current.signal};};
 const end=(n:number)=>{if(generation.current===n){locked.current=false;setBusy(false);}};
 function report(e:unknown){if(e instanceof Failure&&(e.status===401||e.status===403))forget();setMessage(e instanceof Error?e.message:'Protected service unavailable.');}
 useEffect(()=>{const c=new AbortController();
  try{setPending(sessionStorage.getItem(marker)??'');}catch{setPending('Browser reconciliation storage unavailable');}
  post(account,{action:'CONTEXT'},c.signal).then((a:Access)=>{
   if(c.signal.aborted)return;
   if(a.governedMastersEnabled!==true&&a.masterReadEnabled===true&&Array.isArray(a.registrationWarehouses)&&a.registrationWarehouses.length>0&&Number.isSafeInteger(a.expiresAt)&&a.expiresAt>Date.now()/1000){setReadOnly(true);return;}
   if(a.governedMastersEnabled!==true||!Array.isArray(a.registrationWarehouses)||!Array.isArray(a.scopes)||!Number.isSafeInteger(a.expiresAt)||a.expiresAt<=Date.now()/1000)throw Error('Governed master access has not been admitted.');
   const k=warehouses(a,'SUPPLIER').length?'SUPPLIER':'ITEM';
   if(!warehouses(a,k).length)throw Error('No governed master scope is assigned.');
   setKind(k);setAccess(a);setWarehouse(warehouses(a,k)[0]);setMessage('Employee access verified.');
  }).catch(e=>{if(!c.signal.aborted){forget();setMessage(e.message);}});
  return()=>{c.abort();invalidate();};
 },[forget,invalidate]);
 useEffect(()=>{if(!access)return;return scheduleSessionExpiry(access.expiresAt,()=>{forget();setMessage('Session expired. Sign in again.');});},[access,forget]);
 const scope:Scope|null=access&&warehouse?{legalEntityId:access.legalEntityId,siteId:access.siteId,warehouseId:warehouse}:null;
 const canCreate=!!access&&authorized(access,kind,warehouse,'create'),canUpdate=!!access&&authorized(access,kind,warehouse,'update');
 async function read(intent:Intent,id?:string,q=search.trim()){
  if(!scope)return;const run=begin();if(!run)return;
  if(intent==='LIST'){setRows(null);clearDetail();}else if(intent==='GET')clearDetail();else if(intent==='REQUESTS')setRequests(null);else{setQueue(null);setReview(null);}
  try{
   const v=await post(endpoint,{action:'READ',payload:{intent,kind,...scope,search:intent==='LIST'?q:'',...(id?{recordId:id}:{})}},run.signal);
   if(run.n!==generation.current)return;
   if(v.state!=='AVAILABLE'||!Array.isArray(v.records)||v.records.length>50||v.records.some((x:{kind?:string})=>x.kind!==kind))throw Error('Canonical readback unavailable.');
   if(intent==='LIST')setRows(v.records);
   else if(intent==='GET'){if(v.records.length!==1||v.records[0].record_id!==id)throw Error('Record not found in current scope.');setSelected(v.records[0]);}
   else if(intent==='REQUESTS')setRequests(v.records);else setQueue(v.records);
   setMessage('Canonical records verified. Up to 50 records per query.');
  }catch(e){if(run.n===generation.current)report(e);}finally{end(run.n);}
 }
 useEffect(()=>{if(access&&warehouse)void read('LIST',undefined,'');},[access,warehouse,kind]); // eslint-disable-line react-hooks/exhaustive-deps
 function clearPending(){sessionStorage.removeItem(marker);setPending('');}
 async function mutate(payload:unknown,id:string,success:(v:Record<string,unknown>)=>void){
  if(pending||!scope)return;const run=begin();if(!run)return;
  try{sessionStorage.setItem(marker,id);setPending(id);}catch{setPending('Browser reconciliation storage unavailable');setMessage('Cannot safely track this operation. No request sent.');end(run.n);return;}
  try{const v=await post(endpoint,payload,run.signal);if(run.n!==generation.current)return;success(v);clearPending();}
  catch(e){if(run.n===generation.current){
   if(e instanceof Failure&&([400,401,403,415,422].includes(e.status)||['HF111_INDEPENDENT_REVIEW_REQUIRED','HF111_REVISION_OR_STATE_CONFLICT','HF112_ITEM_DESCRIPTION_ONLY','HF112_MASTER_ACTION_DENIED','HF112_PROTECTED_HISTORY','HF113_APPROVED_PRIMARY_REQUIRED','HF113_CANONICAL_ITEM_REQUIRED','HF113_EXISTING_VERSION_HISTORY_REQUIRED','HF113_VERSION_OPERATIONAL_HISTORY_HOLD','HF113_VERSION_ACTION_DENIED'].includes(e.code))){try{clearPending();}catch{/* preserve marker */}}
   report(e);if(!(e instanceof Failure))setMessage('Outcome not confirmed. Reconcile the original request before another mutation.');
  }}finally{end(run.n);}
 }
 async function submit(){
  if(!editor||!scope||pending||locked.current)return;const id=crypto.randomUUID(),op=editor.operation;
  let recordId=editor.recordId;
  if(kind==='ITEM_VERSION'){
   const run=begin();if(!run)return;
   try{
    const chunks=['HFT-R1-P3-ITEM-VERSION-IDENTITY-V1',scope.legalEntityId,editor.itemCode,editor.versionCode].map(x=>new TextEncoder().encode(x));
    const bytes=new Uint8Array(chunks.reduce((sum,x)=>sum+4+x.length,0));const view=new DataView(bytes.buffer);let offset=0;
    for(const chunk of chunks){view.setUint32(offset,chunk.length);offset+=4;bytes.set(chunk,offset);offset+=chunk.length;}
    const digest=await crypto.subtle.digest('SHA-256',bytes);
    if(run.n!==generation.current)return;
    recordId=Array.from(new Uint8Array(digest),x=>x.toString(16).padStart(2,'0')).join('').toUpperCase();
   }catch(e){if(run.n===generation.current)report(e);return;}finally{end(run.n);}
  }
  const values=kind==='ITEM_VERSION'?{itemCode:editor.itemCode,versionCode:editor.versionCode}:op==='ACTIVATE'?{}:kind==='SUPPLIER'?{legalName:editor.legalName.trim()}:{uom:editor.uom,controlType:editor.controlType,description:editor.description.trim()};
  const payload={contractVersion:kind==='ITEM_VERSION'?'HFT-R1-P3-ITEM-VERSION-V3':kind==='ITEM'?'HFT-R1-P3-ITEM-DESCRIPTION-V2':'HFT-R1-P3-MASTER-V1',requestId:id,kind,operation:op,...scope,recordId,expectedVersion:editor.expectedVersion,reason:editor.reason.trim(),values};
  void mutate({action:'SUBMIT',payload},id,v=>{if(v.state!=='PENDING_APPROVAL'||v.requestId!==id)throw Error('Request not verified.');setEditor(null);setRows(null);setSelected(null);setRequests(null);setMessage('Request saved and read back. Awaiting independent approval.');});
 }
 function decide(decision:'APPROVED'|'DENIED'){
  if(!review||!scope||!review.policy_revision||!window.confirm('Record this independent decision?'))return;
  const payload={decisionVersion:'HFT-R1-P3-NONEMPLOYEE-DECISION-V1',kind,requestId:review.request_id,requestPayloadSha256:review.payload_sha256,recordId:review.record_id,expectedVersion:String(review.expected_version),policyRevision:review.policy_revision,decision,evidenceSha256:evidence.trim(),reason:reason.trim(),...scope};
  void mutate({action:'DECIDE',payload},review.request_id,v=>{if(!['APPLIED','DENIED'].includes(String(v.state))||v.requestId!==review.request_id||v.kind!==kind)throw Error('Decision not verified.');setReview(null);setQueue(null);setRows(null);setSelected(null);setReason('');setEvidence('');setMessage(v.state==='APPLIED'?'Independent approval applied and canonical master readback verified. Refresh the list.':'Independent denial recorded.');});
 }
 function edit(op:'EDIT'|'ACTIVATE'|'DEACTIVATE'){if(!selected)return;setEditor({...fresh,operation:op,recordId:selected.record_id,expectedVersion:String(selected.version),itemCode:selected.values.itemCode??'',versionCode:selected.values.versionCode??'',legalName:selected.values.legalName??'',description:selected.values.description??'',uom:selected.values.uom??'',controlType:selected.values.controlType??'NONE'});}
 function switchKind(k:Kind){if(!access||!warehouses(access,k).length||k===kind)return;setKind(k);setWarehouse(warehouses(access,k).includes(warehouse)?warehouse:warehouses(access,k)[0]);setSearch('');setRows(null);setRequests(null);setQueue(null);clearDetail();}
 const disabled=busy||!!pending;
 const label=kind==='ITEM_VERSION'?'Version':kind==='ITEM'?'Item':'Supplier';
 const displayName=(r:Row)=>kind==='ITEM_VERSION'?r.values.itemCode+' / '+r.values.versionCode:kind==='ITEM'?r.values.description??'Description not recorded':r.values.legalName;
 const displayCode=(r:Row)=>kind==='ITEM_VERSION'?r.values.versionCode:r.record_id;
 const state=(r:Row)=>kind==='ITEM_VERSION'?r.values.state:r.active?'Active':'Inactive';
 const requestCode=(r:Change)=>r.kind==='ITEM_VERSION'&&r.proposed_values?r.proposed_values.itemCode+' / '+r.proposed_values.versionCode:r.record_id;
 const operation=(op:string)=>kind==='ITEM_VERSION'&&op==='DEACTIVATE'?'RETIRE':op;
 if(readOnly)return <CatalogWorkspace governed/>;
 return <WorkspaceShell session={access} title="Governed masters" section={'Masters / '+titles[kind]} description="Work with canonical item descriptions and supplier records. Independent approval and stock controls remain enforced." active="/masters/governed" links={accountNavigation(!!access?.scopes.some(x=>x.permissions.includes('roles.read')),access?.masterReadEnabled===true&&!!access.registrationWarehouses.length,access?.employeeMasterEnabled===true,true)}
 actions={access?<button className={s.primary} disabled={disabled||!canCreate} onClick={()=>{clearDetail();setEditor({...fresh});}}>Add {label}</button>:undefined}>
 {access&&!rows&&<SummaryCards label="Directory scope" cards={[
  {label:'Company',value:access.legalEntityId,note:access.siteId},
  {label:'Warehouse',value:warehouse||'Select scope'},
  {label:'Review queue loaded',value:queue?.length??'—',note:'Current authorized scope'},
  {label:'Unconfirmed request',value:pending?'Check status':'None',critical:!!pending}
 ]}/>}
 {access&&rows&&<SummaryCards label="Governed master search summary" cards={[
  {label:'Records returned',value:rows.length,note:'Current search result'},
  {label:'My requests loaded',value:requests?.length??'—'},
  {label:'Independent queue loaded',value:queue?.length??'—'}
 ]}/>}
 <div className={s.stack}>
 <div className={s.notice} role="status" aria-live="polite" aria-busy={busy}>{busy?'Verifying protected master service…':message} {!access&&<Link href="/employee/account">Open employee account</Link>}</div>
 {pending&&<section className="panel"><h2>Unconfirmed operation</h2><p>Reference: <strong>{pending}</strong>. Inspect the original request and current revision before attempting another mutation.</p><button disabled={busy||!access} onClick={()=>{if(window.confirm('Confirm that the original outcome has been independently reconciled.')){try{clearPending();setMessage('Reconciliation acknowledged. Refresh the source before editing.');}catch{setMessage('Tracking storage unavailable.');}}}}>Acknowledge reconciled outcome</button></section>}
 {access&&scope&&<>
 <section className="panel"><div className={s.actions}>{(['SUPPLIER','ITEM',...(access.manufacturingVersionsEnabled?['ITEM_VERSION' as const]:[])] as const).map(k=><button key={k} aria-pressed={kind===k} className={kind===k?s.primary:s.secondary} disabled={busy||!warehouses(access,k).length} onClick={()=>switchKind(k)}>{titles[k]}</button>)}</div><h2>{titles[kind]}</h2><p>{scope.legalEntityId} / {scope.siteId}. {kind==='ITEM_VERSION'?'Create typed manufacturing versions in Draft. Activation requires approved primary media. Retirement currently requires no operational history.':kind==='ITEM'?'New items remain inactive until separately approved manufacturing-version and media requirements are satisfied. Existing UOM and tracking are preserved on description edits.':'New suppliers remain inactive until independent activation approval.'}</p>
 <form className={s.form+' '+s.formRow} onSubmit={e=>{e.preventDefault();void read('LIST');}}>
 <label>Authorized warehouse<select disabled={busy} value={warehouse} onChange={e=>{setWarehouse(e.target.value);setRows(null);setRequests(null);setQueue(null);clearDetail();}}>{warehouses(access,kind).map(w=><option key={w}>{w}</option>)}</select></label>
 <label>Search records<input value={search} maxLength={80} disabled={busy} onChange={e=>setSearch(e.target.value)} placeholder="Code or recorded name"/></label><button disabled={busy}>Search records</button></form>
 <div className={s.actions}><button disabled={busy} onClick={()=>void read('LIST',undefined,'')}>Refresh directory</button><button disabled={busy} onClick={()=>void read('REQUESTS')}>My requests</button><button disabled={busy} onClick={()=>void read('REVIEW_QUEUE')}>Independent review queue</button></div>
 {rows&&<div className={s.directory}><p>{rows.length} records. Maximum 50 per query.</p><div className={s.tableWrap}><table><thead><tr><th>Code</th><th>Name / description</th>{kind==='ITEM'&&<><th>UOM</th><th>Tracking</th></>}{kind==='ITEM_VERSION'&&<th>Approved primary</th>}<th>Status</th><th>Revision</th><th>Action</th></tr></thead><tbody>{rows.map(r=><tr key={r.record_id}><td>{displayCode(r)}</td><td>{displayName(r)}</td>{kind==='ITEM'&&<><td>{r.values.uom}</td><td>{r.values.controlType}</td></>}{kind==='ITEM_VERSION'&&<td>{r.values.approvedPrimaryCount}</td>}<td>{state(r)}</td><td>{r.version}</td><td><button disabled={busy} onClick={()=>void read('GET',r.record_id)}>Open {displayCode(r)}</button></td></tr>)}</tbody></table></div>{!rows.length&&<p>No matching records in this scope.</p>}</div>}</section>
 {selected&&<section className="panel"><h2>{displayName(selected)}</h2><p>{displayCode(selected)} · {state(selected)} · Revision {selected.version}</p><div className={s.actions}>{kind!=='ITEM_VERSION'&&<button disabled={disabled||!canUpdate} onClick={()=>edit('EDIT')}>Edit {label}</button>}{kind==='ITEM_VERSION'&&selected.values.state==='DRAFT'&&<button disabled={disabled||!canUpdate} onClick={()=>edit('ACTIVATE')}>Request version activation</button>}{kind==='ITEM_VERSION'&&selected.values.state==='ACTIVE'&&<button disabled={disabled||!canUpdate} onClick={()=>edit('DEACTIVATE')}>Request version retirement</button>}{kind==='SUPPLIER'&&!selected.active&&<button disabled={disabled||!canUpdate} onClick={()=>edit('ACTIVATE')}>Request activation</button>}</div></section>}
 {editor&&<ActionDialog title={editor.operation==='CREATE'?'Add '+label:editor.operation==='EDIT'?'Edit '+label:editor.operation==='DEACTIVATE'?'Retire version':kind==='ITEM_VERSION'?'Activate version':'Activate supplier'} busy={busy} message={message} close={()=>setEditor(null)}><p>Submit a governed request. Only independent approval changes the canonical record.</p>
 <form className={s.form} onSubmit={e=>{e.preventDefault();void submit();}}>
 <>{kind==='ITEM_VERSION'?<><label>Canonical item code<input required pattern={"[A-Z0-9][A-Z0-9._\\-]{1,63}"} maxLength={64} disabled={disabled||editor.operation!=='CREATE'} value={editor.itemCode} onChange={e=>setEditor({...editor,itemCode:e.target.value})}/></label><label>Manufacturing version code<input required pattern={"[A-Z0-9][A-Z0-9._\\-]{0,63}"} maxLength={64} disabled={disabled||editor.operation!=='CREATE'} value={editor.versionCode} onChange={e=>setEditor({...editor,versionCode:e.target.value})}/></label></>:<label>Record code<input required pattern={"[A-Z0-9][A-Z0-9._\\-]{1,63}"} maxLength={64} disabled={disabled||editor.operation!=='CREATE'} value={editor.recordId} onChange={e=>setEditor({...editor,recordId:e.target.value})}/></label>}</>
 {kind!=='ITEM_VERSION'&&editor.operation!=='ACTIVATE'&&(kind==='SUPPLIER'?<label>Supplier legal name<input required maxLength={160} value={editor.legalName} disabled={disabled} onChange={e=>setEditor({...editor,legalName:e.target.value})}/></label>:<>
 <label>Item description<input required maxLength={160} value={editor.description} disabled={disabled} onChange={e=>setEditor({...editor,description:e.target.value})}/></label><label>Literal UOM<input required maxLength={64} value={editor.uom} readOnly={editor.operation==='EDIT'} disabled={disabled} onChange={e=>setEditor({...editor,uom:e.target.value})}/></label><label>Tracking type<select value={editor.controlType} disabled={disabled||editor.operation==='EDIT'} onChange={e=>setEditor({...editor,controlType:e.target.value})}><option>NONE</option><option>BATCH</option><option>SERIAL</option></select></label></>)}
 <label>Change reason<textarea required minLength={8} maxLength={300} value={editor.reason} disabled={disabled} onChange={e=>setEditor({...editor,reason:e.target.value})}/></label><div className={s.actions}><button className={s.primary} disabled={disabled||editor.reason.trim().length<8}>Submit for approval</button><button type="button" disabled={busy} onClick={()=>setEditor(null)}>Cancel</button></div></form></ActionDialog>}
 {requests&&<section className="panel"><h2>My requests</h2><div className={s.tableWrap}><table><thead><tr><th>Code</th><th>Operation</th><th>Status</th><th>Reason</th><th>Reference</th></tr></thead><tbody>{requests.map(x=><tr key={x.request_id}><td>{requestCode(x)}</td><td>{operation(x.operation)}</td><td>{x.state.replaceAll('_',' ')}</td><td>{x.reason}</td><td>{x.request_id}</td></tr>)}</tbody></table></div>{!requests.length&&<p>No requests found.</p>}</section>}
 {queue&&<section className="panel"><h2>Independent review queue</h2><p>Only currently eligible pending requests are returned by PostgreSQL.</p><div className={s.tableWrap}><table><thead><tr><th>Code</th><th>Operation</th><th>Maker</th><th>Reason</th><th>Action</th></tr></thead><tbody>{queue.map(x=><tr key={x.request_id}><td>{requestCode(x)}</td><td>{operation(x.operation)}</td><td>{x.requester_subject}</td><td>{x.reason}</td><td><button disabled={disabled||!canUpdate} onClick={()=>{clearDetail();setReview(x);}}>Review request</button></td></tr>)}</tbody></table></div>{!queue.length&&<p>No eligible pending approvals.</p>}</section>}
 {review&&<section className="panel"><h2>Review {requestCode(review)}</h2><p>{operation(review.operation)} · Expected revision {review.expected_version} · Policy revision {review.policy_revision}</p><dl className={s.scope}>{Object.entries(review.proposed_values??{}).map(([k,v])=><div key={k}><dt>{k==='legalName'?'Legal name':k==='controlType'?'Tracking type':k}</dt><dd>{v}</dd></div>)}</dl><div className={s.form}><label>Independent evidence SHA-256<input maxLength={64} value={evidence} disabled={disabled} onChange={e=>setEvidence(e.target.value)}/></label><label>Decision reason<textarea minLength={8} maxLength={300} value={reason} disabled={disabled} onChange={e=>setReason(e.target.value)}/></label><div className={s.actions}><button className={s.primary} disabled={disabled||reason.trim().length<8||! /^[0-9a-f]{64}$/.test(evidence)||evidence==='0'.repeat(64)} onClick={()=>decide('APPROVED')}>Approve and apply</button><button disabled={disabled||reason.trim().length<8||! /^[0-9a-f]{64}$/.test(evidence)||evidence==='0'.repeat(64)} onClick={()=>decide('DENIED')}>Deny request</button></div></div></section>}
 </>}
 </div></WorkspaceShell>;
}
