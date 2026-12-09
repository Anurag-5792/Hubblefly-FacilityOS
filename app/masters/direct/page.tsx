'use client';
import {useEffect,useState,useRef} from 'react';
import {WorkspaceShell,accountNavigation} from '../../workspace-shell';
import {loadProductContext,type ProductContext} from '../../product-session';
import {ordinaryRoles,type DirectKind} from '../../../lib/hft/live/phase1-direct-contract';
import s from '../../administration.module.css';
import MasterWorkbook from './master-workbook';
import {downloadWorkbook} from './workbook-download';
type Scope={legalEntityId:string;siteId:string;warehouseId:string;role?:string};
type ItemVersion={version_code:string;identity_kind:string;state:string;introduced_at:string;created_by:string;phase1_creation_request_id:string|null;phase1_state_request_id:string|null};
type Row={versions?:ItemVersion[];displayName?:string;parentLocation?:string;leaf?:boolean;code:string;version:string;active:boolean;homeEntity?:string;homeSite?:string;fullName?:string;department?:string;designation?:string;email?:string;bound?:boolean;sharedRole?:string;sharedRevision?:string;sharedActive?:boolean;description?:string;uom?:string;tracking?:string;legalName?:string};
const blank={code:'',fullName:'',department:'',designation:'',email:'',homeEntity:'',homeLegalName:'',homeSite:'EMPLOYMENT-ADMIN',ordinaryRole:'STORES_OPERATOR',description:'',uom:'',tracking:'NONE',legalName:'',displayName:'',parentLocation:'',productVersion:'STOCK',identityKind:'STOCK',versionState:'ACTIVE'};
const scopeKey=(x:Scope)=>JSON.stringify([x.legalEntityId,x.siteId,x.warehouseId]);
const errorText:Record<string,string>={HF132_SESSION_REQUIRED:'Sign in again.',HF132_ACCESS_DENIED:'Your current role does not allow this operation.',HF132_REVISION_OR_DUPLICATE:'This record already exists or changed. Reload before saving.',HF132_OPEN_CUSTODY_DENIED:'Return outstanding employee custody before deactivation.',HF132_HOME_EMPLOYER_SITE_REQUIRED:'Select an admitted home employer and site.',HF132_INPUT_DENIED:'Check the required fields.',HF138_IDENTITY_KIND_CONFLICT:'An ordinary stock identity and revision-specific identities cannot be mixed for the same item.',HF138_LOCATION_PARENT_DENIED:'Select an active parent with no existing stock account. Existing storage positions cannot become rack parents.',HF138_VERSION_LIMIT:'Maximum versions for this item reached.',HF138_VERSION_IMMUTABLE:'Existing stock identities cannot be rewritten.',HF141_VERSION_DEPENDENCY_DENIED:'Retirement blocked by stock, serial identity, open invoice or active BOM dependency.',HF141_LOCATION_PARENT_DENIED:'Choose an active parent outside this subtree, without stock history.',HF141_LOCATION_HISTORY_DENIED:'A location with stock history in its subtree cannot be moved or deactivated.',HF141_LOCATION_CHILDREN_DENIED:'Deactivate the active child locations first.',HF141_WAREHOUSE_INPUT_DENIED:'Confirm initial scoped Owner Admin access and enter a unique warehouse code.',HF132_COMMIT_UNCONFIRMED_NO_RETRY:'The original save outcome needs confirmation. Do not submit again.'};
class Failure extends Error{constructor(readonly status:number,readonly code:string){super(errorText[code]??'Service unavailable.');}}
async function request(body:unknown,signal?:AbortSignal){
 const r=await fetch('/api/hft/phase1-direct',{method:'POST',credentials:'same-origin',cache:'no-store',headers:{'Content-Type':'application/json'},body:JSON.stringify(body),signal});const v=await r.json();
 if(!r.ok)throw new Failure(r.status,String(v.code));return v;
}
export default function DirectMasterPage(){
 const [context,setContext]=useState<ProductContext|null>(null),[scopes,setScopes]=useState<Scope[]>([]),[selected,setSelected]=useState(''),[kind,setKind]=useState<DirectKind>('EMPLOYEE');
 const [rows,setRows]=useState<Row[]>([]),[query,setQuery]=useState(''),[search,setSearch]=useState(''),[after,setAfter]=useState(''),[more,setMore]=useState(false),[revision,setRevision]=useState(0);
 const [form,setForm]=useState(blank),[editing,setEditing]=useState<Row|null>(null),[open,setOpen]=useState(false),[shared,setShared]=useState(false),[busy,setBusy]=useState(false),[message,setMessage]=useState('Checking employee access…');
 const [versionItem,setVersionItem]=useState<Row|null>(null),[versionKind,setVersionKind]=useState('STOCK'),[newVersion,setNewVersion]=useState(''),[versionState,setVersionState]=useState('ACTIVE'),[importOpen,setImportOpen]=useState(false),[importRunning,setImportRunning]=useState(false);
 const [pending,setPending]=useState<{requestId:string;hostEntity:string;hostSite:string;hostWarehouse:string}|null>(null);
 const locked=useRef(false),work=useRef<AbortController|null>(null);
 const scope=scopes.find(x=>scopeKey(x)===selected),owner=!!context&&!!scope&&!scope.role&&context.registrationWarehouses.includes(scope.warehouseId)&&scope.legalEntityId===context.legalEntityId&&scope.siteId===context.siteId;
 const params=scope?{hostEntity:scope.legalEntityId,hostSite:scope.siteId,hostWarehouse:scope.warehouseId}:null;
 useEffect(()=>{const c=new AbortController();try{const raw=sessionStorage.getItem('hf132.pending');if(raw)setPending(JSON.parse(raw));}catch{setMessage('Browser reconciliation storage unavailable.');}
  (async()=>{const a=await loadProductContext(c.signal);if(!a||a.phase1DirectEnabled!==true)throw Error('Sign in or contact your administrator.');
   const result=await request({action:'CONTEXT'},c.signal);if(result.state!=='CONTEXT_VERIFIED'||!Array.isArray(result.sharedScopes))throw Error('Access could not be confirmed.');
   const own=a.registrationWarehouses.map(warehouseId=>({legalEntityId:a.legalEntityId,siteId:a.siteId,warehouseId}));
   const list:Scope[]=[...own,...result.sharedScopes];if(!list.length)throw Error('No assigned workspace access.');
   if(c.signal.aborted)return;setContext(a);setScopes(list);setSelected(scopeKey(list[0]));setKind(own.length?'EMPLOYEE':'ITEM');setMessage('Select a record or add a new one.');
  })().catch(e=>{if(!c.signal.aborted)setMessage(e.message);});return()=>{c.abort();work.current?.abort();};
 },[]);
 useEffect(()=>{if(!context)return;const t=setTimeout(()=>{work.current?.abort();setContext(null);setScopes([]);setRows([]);setOpen(false);setMessage('Session expired. Sign in again.');},Math.max(0,context.expiresAt*1000-Date.now()));return()=>clearTimeout(t);},[context]);
 useEffect(()=>{if(!scope)return;const c=new AbortController();setRows([]);setMore(false);
  request({action:'LIST',hostEntity:scope.legalEntityId,hostSite:scope.siteId,hostWarehouse:scope.warehouseId,kind,query:search,after},c.signal).then(v=>{
   if(c.signal.aborted)return;if(v.state!=='LIST_VERIFIED'||v.kind!==kind||!Array.isArray(v.rows)||v.rows.length>101)throw Error('Directory could not be verified.');
   setRows(v.rows.slice(0,100));setMore(v.rows.length>100);setMessage(v.rows.length?'Records loaded.':'No matching records.');
  }).catch(e=>{if(!c.signal.aborted){setRows([]);setMessage(e.message);}});return()=>c.abort();
 // selected resolves the complete immutable scope from the current context.
 // eslint-disable-next-line react-hooks/exhaustive-deps
 },[selected,kind,search,after,revision,scopes]);
 function setField(k:keyof typeof blank,v:string){setForm(x=>({...x,[k]:v}));}
 function reset(){setVersionItem(null);setOpen(false);setEditing(null);setShared(false);setForm(blank);}
 function edit(r:Row){setEditing(r);setShared(!!r.homeEntity&&r.homeEntity!==scope?.legalEntityId);setForm({...blank,code:r.code,fullName:r.fullName??'',department:r.department??'',designation:r.designation??'',email:r.email??'',homeEntity:r.homeEntity??'',homeSite:r.homeSite??'',ordinaryRole:r.sharedRole??'STORES_OPERATOR',description:r.description??'',uom:r.uom??'',tracking:r.tracking??'NONE',legalName:r.legalName??'',displayName:r.displayName??'',parentLocation:r.parentLocation??''});setOpen(true);}
 async function submit(action:string){
  if(!owner||!params||locked.current||pending||importRunning)return;
  const p:Record<string,string>={...params,kind,action,code:form.code,requestId:crypto.randomUUID(),expectedVersion:editing?(['SHARE_ROLE','REVOKE_SHARED'].includes(action)?editing.sharedRevision??'0':editing.version):'0'};
  if(kind==='EMPLOYEE'){
   if(['CREATE','CREATE_SHARED','EDIT'].includes(action))Object.assign(p,{fullName:form.fullName,department:form.department,designation:form.designation});
   if(['CREATE','CREATE_SHARED'].includes(action))p.email=form.email.trim().toLowerCase();
   if(['CREATE_SHARED','SHARE_ROLE','REVOKE_SHARED'].includes(action))p.homeEntity=form.homeEntity;
   if(action==='CREATE_SHARED')Object.assign(p,{homeSite:form.homeSite,homeLegalName:form.homeLegalName});
   if(action==='CREATE_SHARED'||action==='SHARE_ROLE')p.ordinaryRole=form.ordinaryRole;
  }else if(kind==='ITEM'){p.description=form.description;if(action==='CREATE')Object.assign(p,{uom:form.uom,tracking:form.tracking});}
  else if(kind==='SUPPLIER')p.legalName=form.legalName;
  else if(kind==='LOCATION'){if(['CREATE','EDIT'].includes(action))p.displayName=form.displayName;if(['CREATE','LOCATION_MOVE'].includes(action))p.parentLocation=form.parentLocation;}
  else {p.displayName=form.displayName;if(action==='CREATE'){if(!window.confirm('Create this warehouse in the selected company and site, and grant your existing Owner Admin identity access only to this new warehouse?'))return;p.grantCreatorOwner='YES';}}
  await saveCommand(p);
 }
 async function saveCommand(p:Record<string,string>):Promise<boolean>{
  if(!owner||!params||locked.current||pending||p.hostEntity!==params.hostEntity||p.hostSite!==params.hostSite||p.hostWarehouse!==params.hostWarehouse)return false;
  const original={requestId:p.requestId,...params};
  try{sessionStorage.setItem('hf132.pending',JSON.stringify(original));}catch{setMessage('Cannot safely track the save. Nothing submitted.');return false;}
  setPending(original);locked.current=true;setBusy(true);const c=new AbortController();work.current=c;
  try{const v=await request(p,c.signal);if(c.signal.aborted)return false;if(v.state!=='COMMITTED'||v.durable!==true||v.requestId!==p.requestId)throw Error('Save not confirmed.');
   sessionStorage.removeItem('hf132.pending');setPending(null);reset();setAfter('');setRevision(x=>x+1);setMessage(p.kind==='WAREHOUSE'&&p.action==='CREATE'?'Warehouse and scoped Owner Admin assignment saved. Reload the workspace to select the new warehouse or assign other employees in Users & Roles.':'Saved and read back from the database.');return true;
  }catch(e){if(c.signal.aborted)return false;
   if(e instanceof Failure&&[400,401,403,415,422].includes(e.status)){sessionStorage.removeItem('hf132.pending');setPending(null);}
   if(e instanceof Failure&&e.code==='HF132_REVISION_OR_DUPLICATE'){sessionStorage.removeItem('hf132.pending');setPending(null);}
   setMessage(e instanceof Error?e.message:'Save outcome unconfirmed.');return false;
  }finally{locked.current=false;if(!c.signal.aborted)setBusy(false);}
 }
 async function reconcile(){
  if(!pending||locked.current)return;locked.current=true;setBusy(true);const c=new AbortController();work.current=c;
  try{const v=await request({action:'RECONCILE',...pending},c.signal);if(c.signal.aborted)return;
   if(v.state==='COMMITTED'&&v.requestId===pending.requestId){sessionStorage.removeItem('hf132.pending');setPending(null);reset();setRevision(x=>x+1);setMessage('Original operation confirmed committed.');}
   else setMessage('Original operation not found. Reload and resolve before repeating.');
  }catch(e){if(!c.signal.aborted)setMessage(e instanceof Error?e.message:'Readback unavailable.');}finally{locked.current=false;if(!c.signal.aborted)setBusy(false);}
 }
 const field=(k:keyof typeof blank,label:string,required=true,type='text')=><label>{label}<input type={type} value={form[k]} required={required} disabled={busy||importRunning||!!pending||(k==='code'||k==='homeEntity')&&!!editing} onChange={e=>setField(k,e.target.value)}/></label>;
 const crossEdit=!!editing&&shared;
 const versionRow=versionItem?rows.find(x=>x.code===versionItem.code)??versionItem:null;
 async function saveVersion(action:'CREATE_VERSION'|'ACTIVATE_VERSION'|'RETIRE_VERSION',v?:ItemVersion){if(!params||!versionRow)return;const fields=action==='CREATE_VERSION'?{productVersion:versionKind==='STOCK'?'STOCK':newVersion,identityKind:versionKind,versionState}:{productVersion:v?.version_code??''};await saveCommand({...params,kind:'ITEM',action,code:versionRow.code,requestId:crypto.randomUUID(),expectedVersion:versionRow.version,...fields} as Record<string,string>);}

 return <WorkspaceShell session={context} title="Employee & master administration" section="Masters / Administration" description="Manage employee accounts, shared operational access, items and suppliers." active="/masters/direct" links={[...accountNavigation(owner,context?.masterReadEnabled===true,owner,owner,context?.qrMediaEnabled===true,context?.grnWorkflowAvailable===true,context?.stockReadEnabled===true,context?.employeeCountEnabled===true),{label:'Employee & master administration',href:'/masters/direct',icon:'people'}]}>
  <div className={s.stack}><div className={s.notice} role="status" aria-live="polite">{message}</div>
  {pending&&<div className={s.notice}><p>Original save: {pending.requestId}</p><button type="button" disabled={busy} onClick={()=>void reconcile()}>Confirm original save</button></div>}
  {context&&scope&&<section className="panel"><h2>Records</h2><label>Workspace <select value={selected} disabled={busy||importRunning||!!pending} onChange={e=>{setSelected(e.target.value);setKind(scopes.find(x=>scopeKey(x)===e.target.value)?.role?'ITEM':'EMPLOYEE');setAfter('');reset();}}>{scopes.map(x=><option key={scopeKey(x)} value={scopeKey(x)}>{x.legalEntityId} / {x.siteId} / {x.warehouseId}{x.role?' · '+x.role.replaceAll('_',' '):''}</option>)}</select></label>
  <div className={s.actions}>{(['EMPLOYEE','ITEM','SUPPLIER','LOCATION','WAREHOUSE'] as const).filter(x=>owner||!['EMPLOYEE','WAREHOUSE'].includes(x)).map(x=><button type="button" key={x} aria-pressed={kind===x} disabled={busy||importRunning||!!pending} onClick={()=>{setKind(x);setAfter('');reset();}}>{x==='EMPLOYEE'?'Employees':x==='ITEM'?'Items':x==='SUPPLIER'?'Suppliers':x==='LOCATION'?'Locations':'Warehouse'}</button>)}</div>
  <form className={s.form+' '+s.searchRow} onSubmit={e=>{e.preventDefault();setAfter('');setSearch(query.trim());setRevision(x=>x+1);}}><label>Search<input value={query} maxLength={80} onChange={e=>setQuery(e.target.value)}/></label><button>Search</button></form>
  {owner&&<button className={s.primary} type="button" disabled={busy||importRunning||!!pending} onClick={()=>{reset();setOpen(true);}}>Add {kind.toLowerCase()}</button>}{owner&&['ITEM','SUPPLIER','LOCATION'].includes(kind)&&<button type="button" disabled={busy||importRunning||!!pending} onClick={()=>setImportOpen(x=>!x)}>Excel import</button>}
  <div className={s.tableWrap}><table><thead><tr><th>Code</th><th>Name / description</th><th>Details</th><th>Status</th><th>Version</th>{owner&&<th>Action</th>}</tr></thead><tbody>{rows.map(r=><tr key={(r.homeEntity??'')+r.code}><td>{r.code}</td><td>{r.fullName??r.description??r.legalName??r.displayName}</td><td>{kind==='EMPLOYEE'?<>{r.homeEntity} · {r.department} · {r.designation}<br/>{r.email??'Email not registered'}<br/>{r.sharedRole?('Shared: '+r.sharedRole.replaceAll('_',' ')):(r.bound?'Google linked':'Awaiting first login')}</>:kind==='ITEM'?<>{r.uom} · {r.tracking}<br/>{r.versions?.filter(v=>v.state==='ACTIVE').length??0} active stock identities</>:kind==='LOCATION'?(r.leaf?'Storage position':'Structural parent')+(r.parentLocation?' · '+r.parentLocation:''):''}</td><td>{r.active?'Active':'Inactive'}{r.sharedRole&&(!r.sharedActive?' · Host access revoked':' · Shared access')}</td><td>{r.version}</td>{owner&&<td><button type="button" disabled={busy||importRunning||!!pending||r.code===context.employeeId||(!r.active&&kind!=='LOCATION')} onClick={()=>edit(r)}>{r.homeEntity&&r.homeEntity!==scope.legalEntityId?'Shared role':'Edit'}</button>{kind==='ITEM'&&r.active&&<button type="button" disabled={busy||importRunning||!!pending} onClick={()=>{reset();setVersionItem(r);setVersionKind('STOCK');setNewVersion('');setVersionState('ACTIVE');}}>Stock identities</button>}</td>}</tr>)}</tbody></table></div>
  {more&&<button type="button" onClick={()=>setAfter(rows[rows.length-1].code)}>Next 100 records</button>}{after&&<button type="button" onClick={()=>setAfter('')}>First page</button>}
  {rows.length>0&&kind!=='EMPLOYEE'&&params&&<button type="button" disabled={busy||importRunning||!!pending} onClick={()=>{const headers=['company','site','warehouse','code','name_or_description','uom','tracking','parent','active','master_revision','stock_identities'];downloadWorkbook('HFT-OS-'+kind.toLowerCase()+'-current-page',headers,rows.map(r=>[params.hostEntity,params.hostSite,params.hostWarehouse,r.code,r.description??r.legalName??r.displayName??'',r.uom??'',r.tracking??'',r.parentLocation??'',String(r.active),r.version,(r.versions??[]).map(v=>v.version_code+':'+v.state).join('; ')]));}}>Export current page to Excel</button>}
  {importOpen&&owner&&params&&['ITEM','SUPPLIER','LOCATION'].includes(kind)&&<MasterWorkbook key={selected+kind} kind={kind as 'ITEM'|'SUPPLIER'|'LOCATION'} scope={params} disabled={busy||!!pending} save={saveCommand} onRunning={setImportRunning}/>}
  </section>}
  {versionRow&&owner&&<section className="panel"><h2>Stock identities — {versionRow.code}</h2><p>Ordinary stock uses STOCK. Revision-specific stock uses an actual revision code. Neither action approves a BOM or manufacturing revision. Existing identity codes are immutable.</p><div className={s.tableWrap}><table><thead><tr><th>Identity</th><th>Type</th><th>State</th><th>Created</th><th>History / action</th></tr></thead><tbody>{versionRow.versions?.map(v=><tr key={v.version_code}><td>{v.version_code}</td><td>{v.identity_kind.replaceAll('_',' ')}</td><td>{v.state}</td><td>{new Date(v.introduced_at).toLocaleString()}</td><td><small>{v.phase1_creation_request_id??'Existing version'}</small>{v.phase1_state_request_id&&v.phase1_state_request_id!==v.phase1_creation_request_id&&<><br/><small>Latest state change: {v.phase1_state_request_id}</small></>}{v.state==='ACTIVE'&&v.identity_kind!=='LEGACY_ENGINEERING'&&<button type="button" disabled={busy||importRunning||!!pending} onClick={()=>{if(window.confirm('Retire this stock identity? Existing stock, serial or planning dependencies will block retirement. Historic ledger entries remain unchanged.'))void saveVersion('RETIRE_VERSION',v);}}>Retire</button>}{v.state==='DRAFT'&&v.identity_kind!=='LEGACY_ENGINEERING'&&<button type="button" disabled={busy||importRunning||!!pending} onClick={()=>void saveVersion('ACTIVATE_VERSION',v)}>Activate</button>}</td></tr>)}</tbody></table></div><form className={s.form} onSubmit={e=>{e.preventDefault();void saveVersion('CREATE_VERSION');}}><label>Identity type<select value={versionKind} onChange={e=>setVersionKind(e.target.value)}><option value="STOCK">Ordinary stock (not revisioned)</option><option value="STOCK_REVISION">Revision-specific stock</option></select></label>{versionKind==='STOCK_REVISION'&&<label>Actual stock revision code<input required pattern="[A-Z0-9][A-Z0-9._-]{0,63}" value={newVersion} onChange={e=>setNewVersion(e.target.value)}/></label>}<label>Initial state<select value={versionState} onChange={e=>setVersionState(e.target.value)}><option value="ACTIVE">Active</option><option value="DRAFT">Draft</option></select></label><button className={s.primary} disabled={busy||importRunning||!!pending}>Create stock identity</button><button type="button" onClick={()=>setVersionItem(null)}>Close</button></form></section>}
  {open&&owner&&<section className="panel"><h2>{editing?crossEdit?'Manage shared role':'Edit record':'Create record'}</h2><form className={s.form} onSubmit={e=>{e.preventDefault();void submit(editing?crossEdit?'SHARE_ROLE':'EDIT':shared?'CREATE_SHARED':'CREATE');}}>
   {field('code',kind==='EMPLOYEE'?'Employee code':'Code')}
   {kind==='EMPLOYEE'&&<>{!editing&&<label className={s.check}><input type="checkbox" checked={shared} onChange={e=>setShared(e.target.checked)}/>Employed by another company</label>}
    {!crossEdit&&<>{field('fullName','Full name')}{field('department','Department')}{field('designation','Designation')}{!editing&&field('email','Google sign-in email',true,'email')}</>}
    {shared&&<>{field('homeEntity','Employer code')}{!editing&&<>{field('homeLegalName','Employer legal name')}{field('homeSite','Home site (EMPLOYMENT-ADMIN is non-operational)')}</>}<label>Host operational role<select value={form.ordinaryRole} onChange={e=>setField('ordinaryRole',e.target.value)}>{ordinaryRoles.map(r=><option key={r} value={r}>{r.replaceAll('_',' ')}</option>)}</select></label></>}
   </>}
   {kind==='ITEM'&&<>{field('description','Description')}{!editing?<>{field('uom','Literal UOM')}<label>Tracking<select value={form.tracking} onChange={e=>setField('tracking',e.target.value)}>{['NONE','BATCH','SERIAL'].map(v=><option key={v}>{v}</option>)}</select></label></>:<p>Unit and tracking are preserved: {form.uom} / {form.tracking}.</p>}</>}
   {kind==='SUPPLIER'&&field('legalName','Supplier legal name')}{(kind==='LOCATION'||kind==='WAREHOUSE')&&field('displayName','Display name')}{kind==='LOCATION'&&field('parentLocation','Parent location code (blank for top level)',false)}{kind==='WAREHOUSE'&&!editing&&<p>New warehouse belongs to the selected company and site. Creation grants your existing Owner Admin identity access to this exact new warehouse. Additional users can be assigned from Users & Roles.</p>}
   <div className={s.actions}><button className={s.primary} disabled={busy||importRunning||!!pending}>Save</button><button type="button" onClick={reset} disabled={busy}>Cancel</button>{editing&&kind==='LOCATION'&&<>{editing.active&&<button type="button" disabled={busy||importRunning||!!pending} onClick={()=>{if(window.confirm('Move this unused location or subtree to the entered parent? Existing stock history blocks this action.'))void submit('LOCATION_MOVE');}}>Move location</button>}<button type="button" disabled={busy||importRunning||!!pending} onClick={()=>{if(window.confirm(editing.active?'Deactivate this unused location?':'Reactivate this location?'))void submit(editing.active?'LOCATION_DEACTIVATE':'LOCATION_REACTIVATE');}}>{editing.active?'Deactivate':'Reactivate'}</button></>}{editing&&kind==='EMPLOYEE'&&<button type="button" disabled={busy||importRunning||!!pending} onClick={()=>{if(window.confirm(crossEdit?'Revoke this host assignment?':'Deactivate this employee account?'))void submit(crossEdit?'REVOKE_SHARED':'DEACTIVATE');}}>{crossEdit?'Revoke host access':'Deactivate'}</button>}</div>
  </form></section>}
  </div>
 </WorkspaceShell>;
}
