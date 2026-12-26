'use client';
import {ActionDialog} from '../action-dialog';
import {scheduleSessionExpiry} from '../session-expiry';
import {useEffect,useRef,useState} from 'react';
import Link from 'next/link';
import {WorkspaceShell,accountNavigation} from '../workspace-shell';
import {loadProductContext,type ProductContext} from '../product-session';
import {BOM_LINE_LIMIT,largePlanningRequest} from '../../lib/hft/planning/bom-limits';
import {assemblyChoices} from '../../lib/hft/planning/assembly-drafts';
import reviewStyles from './bom-review.module.css';
import BomReview from './bom-review';
import {formatQuantity,parseQuantity} from '../../lib/hft/domain/quantity';
import {directPlan,type ShortageRow} from '../../lib/hft/planning/direct-plan';
import {PORTFOLIO_LIMIT,type PortfolioSelection} from '../../lib/hft/planning/portfolio-demand';
import type {Scope} from '../../lib/hft/roles/role-assignment';
import {csvCell} from '../../lib/hft/planning/management-report';
import s from '../administration.module.css';
import {EmptyRows,StatePill} from '../operational-ui';
import MixExample from './mix-example';
import PriorityCoverage from './priority-coverage';
import OperationalSummary from './operational-summary';
import SummaryCards from '../summary-cards';
type PlanningScope=Scope&{owner:boolean;planning:boolean};
const scopeKey=(x:Scope)=>JSON.stringify([x.legalEntityId,x.siteId,x.warehouseId]);
type Model={modelId:string;name:string;variant:string;revision:number};
type Revision={revisionId:string;bomId:string;revision:number;priorRevisionId:string|null;subjectKind:'DRONE'|'SFG';droneModelId:string|null;itemCode:string|null;versionCode:string|null;active:boolean;latest:boolean;modelIds?:string[]};
type Item={itemCode:string;versionCode:string;description:string|null;uom:string};
type Line={itemCode:string;versionCode:string;uom:string;quantity:string;childRevisionId:string|null};
type Directory={state:'PLANNING_DIRECTORY';models:Model[];revisions:Revision[];items:Item[]};
type Editor={subjectKind:'DRONE'|'SFG';droneModelId:string;subjectItem:string;modelIds:string[];prior:Revision|null;lines:Line[]};
type Pending={requestId:string;hostEntity:string;hostSite:string;hostWarehouse:string};
const blankLine:Line={itemCode:'',versionCode:'',uom:'',quantity:'',childRevisionId:null};
const itemKey=(x:{itemCode:string;versionCode:string})=>JSON.stringify([x.itemCode,x.versionCode]);
const blankEditor:Editor={subjectKind:'DRONE',droneModelId:'',subjectItem:'',modelIds:[],prior:null,lines:[{...blankLine}]};
const messages:Record<string,string>={
 HF173_VERSION_LIMIT:'Too many active versions. Resolve inactive catalogue entries before importing.',
 PLANNING_BOM_CANONICAL_LINE_DENIED:'An item, version or unit changed. Recheck the active catalogue.',
 PLANNING_SFG_CHILD_SCOPE_DENIED:'The assembly revision must apply to this drone.',
 PLANNING_SFG_REVISION_REQUIRED:'Choose a revision for each assembly.',
 HF139_BOM_GRAPH_NOT_ACTIVE:'Activate the linked assembly revisions first.',
 PLANNING_BOM_CYCLE:'A linked assembly refers back to itself. Check the nested BOMs.',
 HF132_ACCESS_DENIED:'Owner Admin access is required in this workspace.',HF132_REVISION_OR_DUPLICATE:'The record changed or already exists. Refresh before saving.',HF132_COMMIT_UNCONFIRMED_NO_RETRY:'The original save needs confirmation. Do not resubmit.',HF132_INPUT_DENIED:'Check the required fields and actual item identities.'};
class Failure extends Error{constructor(readonly status:number,readonly code:string){super(messages[code]??'Planning data unavailable or the selected BOM is incomplete.');}}
async function post(p:unknown,signal?:AbortSignal){
 const q=p as {action?:string;codes?:string};
 const r=await fetch('/api/hft/phase1-direct',{method:'POST',credentials:'same-origin',cache:'no-store',headers:{'Content-Type':'application/json',...(largePlanningRequest(q.action,q.codes)?{'x-hft-planning':'bom'}:{})},body:JSON.stringify(p),signal});const v=await r.json();if(!r.ok)throw new Failure(r.status,String(v.code));return v;}
export default function DirectPlanning({initialArea='MIS',sfgOnly=false,initialReview=false,initialSfgCode='',initialScope=''}:{initialArea?:'MIS'|'Models'|'BOM'|'Demand';sfgOnly?:boolean;initialReview?:boolean;initialSfgCode?:string;initialScope?:string}={}){
 const [area,setArea]=useState<'MIS'|'Models'|'BOM'|'Demand'|'Review'>(sfgOnly?'BOM':initialReview?'Review':initialArea);
 const checking=area==='Review',demand=area==='Demand';
 const [linePage,setLinePage]=useState(0);
 const onDashboard=area==='MIS'&&!sfgOnly;
 const [ctx,setCtx]=useState<ProductContext|null>(null),[warehouse,setWarehouse]=useState(''),[planningScopes,setPlanningScopes]=useState<PlanningScope[]>([]),[dir,setDir]=useState<Directory|null>(null),[catalog,setCatalog]=useState<ReturnType<typeof directPlan>['catalog']|null>(null);
 const [message,setMessage]=useState('Checking authorized management access…'),[busy,setBusy]=useState(false),[refresh,setRefresh]=useState(0),[itemQuery,setItemQuery]=useState(initialSfgCode.slice(0,80)),[itemSearch,setItemSearch]=useState(initialSfgCode.slice(0,80));
 const [modelForm,setModelForm]=useState<{model:Model|null;name:string;variant:string}|null>(null),[editor,setEditor]=useState<Editor|null>(null);
 const [conditionMode,setConditionMode]=useState<'SERVICEABLE'|'NEW_ONLY'>('SERVICEABLE'),[shortageOnly,setShortageOnly]=useState(false);
 const [planned,setPlanned]=useState<Record<string,string>>({}),[report,setReport]=useState<ReturnType<typeof directPlan>|null>(null),[pending,setPending]=useState<Pending|null>(null);
 const lock=useRef(false),work=useRef<AbortController|null>(null);
 const scope=planningScopes.find(x=>scopeKey(x)===warehouse)??null;
 const canEdit=scope?.owner===true;
 const params=scope?{hostEntity:scope.legalEntityId,hostSite:scope.siteId,hostWarehouse:scope.warehouseId}:null;
 useEffect(()=>{const c=new AbortController();try{const p=sessionStorage.getItem('hf139.pending');if(p){setPending(JSON.parse(p));if(!sfgOnly)setArea('BOM');}}catch{setMessage('Browser reconciliation storage unavailable.');}
  loadProductContext(c.signal).then(async x=>{if(!x)throw Error('Sign in to view management reports.');if(!x.phase1DirectEnabled)throw Error('No authorized planning workspace.');
   const scopes:PlanningScope[]=x.registrationWarehouses.map(w=>({legalEntityId:x.legalEntityId,siteId:x.siteId,warehouseId:w,owner:true,planning:true}));
   for(const a of x.scopes)if((a.permissions.includes('planning.read')||!sfgOnly&&a.permissions.includes('stores.transfer'))&&!scopes.some(s=>s.warehouseId===a.warehouseId))scopes.push({legalEntityId:x.legalEntityId,siteId:x.siteId,warehouseId:a.warehouseId,owner:false,planning:a.permissions.includes('planning.read')});
   const direct=x.sharedScopes!==undefined?{state:'CONTEXT_VERIFIED',sharedScopes:x.sharedScopes}:await post({action:'CONTEXT'},c.signal);if(direct.state!=='CONTEXT_VERIFIED'||!Array.isArray(direct.sharedScopes))throw Error('Planning access unavailable.');
   for(const a of direct.sharedScopes){const roles=a.roles??[a.role],existing=scopes.find(s=>scopeKey(s)===scopeKey(a));if(existing){if(roles.includes('PLANNING_VIEWER'))existing.planning=true;}else if(roles.includes('PLANNING_VIEWER')||!sfgOnly&&roles.includes('STORES_IN_CHARGE'))scopes.push({legalEntityId:a.legalEntityId,siteId:a.siteId,warehouseId:a.warehouseId,owner:false,planning:roles.includes('PLANNING_VIEWER')});}
   if(!scopes.length)throw Error('No authorized management workspace. Ask your administrator for scoped management access.');
   if(!c.signal.aborted){setCtx(x);setPlanningScopes(scopes);const chosen=initialScope?scopes.find(s=>scopeKey(s)===initialScope):scopes[0];if(!chosen){setWarehouse('');throw Error('Requested warehouse is not authorized for planning. Return to SFG management.');}setWarehouse(scopeKey(chosen));
    if(!chosen.planning&&initialArea==='Demand')setArea(current=>current==='Demand'?'MIS':current);}}).catch(e=>{if(!c.signal.aborted)setMessage(e.message);});return()=>{c.abort();work.current?.abort();};
 },[initialScope,sfgOnly,initialArea]);
 useEffect(()=>{if(!ctx)return;return scheduleSessionExpiry(ctx.expiresAt,()=>{work.current?.abort();setCtx(null);setPlanningScopes([]);setDir(null);setCatalog(null);setReport(null);setEditor(null);setMessage('Session expired. Sign in again.');});},[ctx]);
 useEffect(()=>{const selectedScope=planningScopes.find(x=>scopeKey(x)===warehouse);if(!ctx||!selectedScope||onDashboard)return;const c=new AbortController(),p={hostEntity:selectedScope.legalEntityId,hostSite:selectedScope.siteId,hostWarehouse:selectedScope.warehouseId};setDir(null);setCatalog(null);setReport(null);if(!selectedScope.planning){setMessage('Operational MIS access verified. Planning and BOM editing require their assigned roles.');return()=>c.abort();}
  if(checking){setMessage('Review a workbook against the active catalogue. No changes are made until you save a draft.');return()=>c.abort();}
  (async()=>{const d=await post({action:'PLAN_DIRECTORY',...p,query:itemSearch},c.signal);if(d.state!=='PLANNING_DIRECTORY'||![d.models,d.revisions,d.items].every(Array.isArray))throw Error('Planning directory unavailable.');
   // The exact-code directory includes applicability for every revision.
   // Reuse that read without fetching any additional catalogue items.
   if(!demand&&d.revisions.some((r:Revision)=>r.subjectKind==='SFG')){
    const full=await post({action:'PLAN_DIRECTORY',...p,query:'',codes:'[]'},c.signal);
    if(full.state!=='PLANNING_DIRECTORY'||!Array.isArray(full.revisions)||full.revisions.some((r:Revision)=>!Array.isArray(r.modelIds)))throw Error('Cannot verify assembly models. Refresh the directory.');
    d.revisions=full.revisions;
   }
   const v=demand?directPlan(await post({action:'PLAN_SOURCE',...p,selection:'[]'},c.signal),{legalEntityId:p.hostEntity,siteId:p.hostSite,warehouseId:p.hostWarehouse},[]):null;
   if(!c.signal.aborted){setDir(d);setCatalog(v?.catalog??null);setMessage(demand?(v?.catalog.models.length?'Choose active models and enter planned quantities.':'No effective drone BOMs in this warehouse.'):sfgOnly?'Assembly definitions loaded. Select a revision to review its components.':"Planning records loaded. Select a model or create a new one.");}
  })().catch(e=>{if(!c.signal.aborted)setMessage(e.message);});return()=>c.abort();
 },[ctx,warehouse,itemSearch,refresh,planningScopes,onDashboard,checking,demand,sfgOnly]);
 function clear(){setModelForm(null);setEditor(null);setLinePage(0);}
 async function save(action:string,code:string,expectedVersion:number,payload:unknown){
  if(!canEdit||!params||pending||lock.current||!ctx||ctx.expiresAt<=Date.now()/1000)return false;
  const requestId=crypto.randomUUID(),original={requestId,...params};
  try{sessionStorage.setItem('hf139.pending',JSON.stringify(original));}catch{setMessage('Cannot safely track this save. Nothing submitted.');return false;}
  setPending(original);lock.current=true;setBusy(true);const c=new AbortController();work.current=c;
  try{const v=await post({action,kind:'PLANNING',code,expectedVersion:String(expectedVersion),payload:JSON.stringify(payload),requestId,...params},c.signal);
   if(c.signal.aborted)return false;if(v.state!=='COMMITTED'||v.durable!==true||v.requestId!==requestId)throw Error('Save outcome unconfirmed.');
   sessionStorage.removeItem('hf139.pending');setPending(null);clear();setRefresh(x=>x+1);setMessage('Saved and read back from the database.');return true;
  }catch(e){if(c.signal.aborted)return false;if(e instanceof Failure&&([400,401,403,415,422].includes(e.status)||e.code==='HF132_REVISION_OR_DUPLICATE')){sessionStorage.removeItem('hf139.pending');setPending(null);}setMessage(e instanceof Error?e.message:'Save unconfirmed.');return false;}
  finally{lock.current=false;if(!c.signal.aborted)setBusy(false);}
 }
 async function reconcile(){
  if(!pending||lock.current)return;lock.current=true;setBusy(true);const c=new AbortController();work.current=c;
  try{const v=await post({action:'RECONCILE',...pending},c.signal);if(c.signal.aborted)return;if(v.state==='COMMITTED'&&v.requestId===pending.requestId){sessionStorage.removeItem('hf139.pending');setPending(null);clear();setRefresh(x=>x+1);setMessage('Original operation confirmed committed.');}else setMessage('Original operation not found. Resolve before resubmission.');}
  catch(e){if(!c.signal.aborted)setMessage(e instanceof Error?e.message:'Readback unavailable.');}finally{lock.current=false;if(!c.signal.aborted)setBusy(false);}
 }
 async function revise(r:Revision){
  if(!canEdit||!params||busy||pending||lock.current)return;lock.current=true;setBusy(true);const c=new AbortController();work.current=c;
  try{const detail=await post({action:'PLAN_DETAIL',...params,revisionId:r.revisionId},c.signal);if(c.signal.aborted)return;if(detail.state!=='PLANNING_DETAIL'||detail.revisionId!==r.revisionId||!Array.isArray(detail.lines)||!Array.isArray(detail.modelIds))throw Error('Revision unavailable.');
   setModelForm(null);setLinePage(0);setEditor({subjectKind:r.subjectKind,droneModelId:r.droneModelId??'',subjectItem:r.itemCode&&r.versionCode?itemKey({itemCode:r.itemCode,versionCode:r.versionCode}):'',modelIds:detail.modelIds,prior:r,lines:detail.lines.map((l:Omit<Line,'quantity'>&{quantityMicro:string})=>({itemCode:l.itemCode,versionCode:l.versionCode,uom:l.uom,childRevisionId:l.childRevisionId,quantity:formatQuantity(BigInt(l.quantityMicro))}))});
  }catch(e){if(!c.signal.aborted)setMessage(e instanceof Error?e.message:'Revision unavailable.');}finally{lock.current=false;if(!c.signal.aborted)setBusy(false);}
 }
 function choicesFor(draft:Editor,line:Line){
  const models=draft.subjectKind==='DRONE'?[draft.droneModelId]:draft.modelIds;
  return assemblyChoices(dir?.revisions??[],line,models,draft.subjectKind==='SFG'&&draft.subjectItem===itemKey(line));
 }
 async function saveBom(){
  if(!editor)return;let itemCode:null|string=null,versionCode:null|string=null;
  if(editor.subjectKind==='SFG'){try{[itemCode,versionCode]=JSON.parse(editor.subjectItem);}catch{setMessage('Select the exact SFG stock identity.');return;}}
  const seen=new Set<string>();
  for(const [i,line] of editor.lines.entries()){
   const key=itemKey(line);
   let valid=false;
   try{valid=line.quantity.length<=32&&parseQuantity(line.quantity)>0n;}catch{/* Show the exact row below. */}
   if(!line.itemCode||!line.versionCode||!line.uom||!valid||seen.has(key)){
    setLinePage(Math.floor(i/10));setMessage('Check component '+(i+1)+(seen.has(key)?'. This item version is repeated.':'. Select the item version and a positive quantity.'));return;
   }
   const {problem}=choicesFor(editor,line);
   if(problem){setLinePage(Math.floor(i/10));setMessage('Component '+(i+1)+'. '+problem);return;}
   seen.add(key);
  }
  const payload={subjectKind:editor.subjectKind,droneModelId:editor.subjectKind==='DRONE'?editor.droneModelId:null,itemCode,versionCode,priorRevisionId:editor.prior?.revisionId??null,modelIds:editor.subjectKind==='DRONE'?[editor.droneModelId]:editor.modelIds,lines:editor.lines};
  await save(editor.prior?'BOM_REVISE':'BOM_CREATE',editor.prior?.revisionId??'BOM',editor.prior?.revision??0,payload);
 }
 function changeLine(index:number,change:Partial<Line>){setEditor(x=>x?{...x,lines:x.lines.map((l,i)=>i===index?{...l,...change}:l)}:x);}
 const selectable=dir?.items.slice(0,100)??[];
 const displayedRevisions=dir?.revisions.filter(r=>!sfgOnly||r.subjectKind==='SFG')??[];
 const preferredSfg=selectable.filter(x=>x.itemCode===initialSfgCode);
 function modelName(id:string|null){const m=dir?.models.find(x=>x.modelId===id);return m?m.name+' / '+m.variant:id??'';}
 function selectedPlans():PortfolioSelection[]{if(!catalog)throw Error('Refresh the active model source.');const rows=catalog.models.filter(m=>!!planned[m.id]).map(m=>({modelId:m.id,revisionId:m.revisionId,units:Number(planned[m.id])}));if(!rows.length||rows.length>PORTFOLIO_LIMIT||rows.some(p=>!Number.isSafeInteger(p.units)||p.units<1||p.units>100000))throw Error('Select 1–6 models, each with 1–100,000 whole units.');return rows;}
 async function calculate(exporting=false){
  if(!scope||!params||busy||lock.current||pending)return;let selection:PortfolioSelection[];
  try{selection=selectedPlans();}catch(e){setMessage(e instanceof Error?e.message:'Invalid planned units.');return;}
  lock.current=true;setBusy(true);const c=new AbortController();work.current=c;setReport(null);
  try{const raw=await post({action:'PLAN_SOURCE',...params,selection:JSON.stringify(selection)},c.signal);if(c.signal.aborted)return;const v=directPlan(raw,scope,selection);setReport(v);setCatalog(v.catalog);setMessage('Gross material requirements and scoped unreserved stock verified.');
   if(exporting){const headings=['section','item_code','stock_identity','uom','required','available','gross_shortage','snapshot_utc'];const lines=[headings.map(csvCell).join(',')];
    for(const [section,rows] of [['GROSS_LEAF',v.grossLeaf],['ASSEMBLIES',v.assemblies]] as const)for(const row of rows)lines.push([section,row.itemCode,row.productVersion,row.uom,row.required,row.available,row.shortage,v.catalog.asOf].map(csvCell).join(','));
    const url=URL.createObjectURL(new Blob(['\uFEFF'+lines.join('\r\n')+'\r\n'],{type:'text/csv;charset=utf-8'}));const a=document.createElement('a');a.href=url;a.download='HFT-OS-material-requirements.csv';a.click();URL.revokeObjectURL(url);
   }
  }catch(e){if(!c.signal.aborted)setMessage(e instanceof Error?e.message:'Requirements unavailable.');}finally{lock.current=false;if(!c.signal.aborted)setBusy(false);}
 }
 const disabled=busy||!!pending;
 const editingBom=area==='BOM'&&!!editor;
 const reportTable=(rows:ShortageRow[])=><div className={s.tableWrap}><table><thead><tr><th>Item</th><th>Stock identity</th><th>UOM</th><th>Required</th><th>Available</th><th>Gross shortage</th></tr></thead><tbody>{rows.map(r=><tr key={JSON.stringify([r.itemCode,r.productVersion,r.uom,r.childRevisionId])}><td>{r.itemCode}</td><td>{r.productVersion}</td><td>{r.uom}</td><td>{r.required}</td><td>{r.available}</td><td>{r.shortage}</td></tr>)}</tbody></table></div>;
 const owner=!!ctx?.registrationWarehouses.length;
 const warehouseSelector=<select aria-label="Warehouse" value={warehouse} disabled={disabled} onChange={e=>{
  setWarehouse(e.target.value);setDir(null);setCatalog(null);setReport(null);setPlanned({});setItemQuery('');setItemSearch('');clear();
  if(!sfgOnly)setArea('MIS');
 }}>{planningScopes.map(w=><option key={scopeKey(w)} value={scopeKey(w)}>{w.legalEntityId} / {w.siteId} / {w.warehouseId}{w.owner?'':w.planning?' · read only':' · operations MIS'}</option>)}</select>;
 return <WorkspaceShell session={ctx} title={sfgOnly?"SFG Definitions":"Management MIS"} section={sfgOnly?"Planning / SFG Definitions":onDashboard?"Management / MIS":"Management / Planning"} description={sfgOnly?"Create, revise and activate actual assembly component definitions.":"Live inventory, transaction activity, migration coverage, drone models and BOM planning."} active={sfgOnly?"/sfg":"/mis"} links={[...accountNavigation(owner,ctx?.masterReadEnabled===true,owner,owner,ctx?.qrMediaEnabled===true,ctx?.grnWorkflowAvailable===true,ctx?.stockReadEnabled===true,ctx?.employeeCountEnabled===true),{label:'Employee & master administration',href:'/masters/direct',icon:'people'},{label:'Inventory operations',href:'/stores/direct',icon:'warehouse'},{label:'Management MIS',href:'/mis',icon:'site'}]}>
 {onDashboard&&ctx&&scope&&!pending?<OperationalSummary key={scopeKey(scope)} scope={scope} refresh={refresh} warehouse={warehouseSelector} planner={scope.planning?()=>{setArea('Models');setMessage('Loading planning records…');}:undefined} materialDemand={scope.planning?()=>{setArea('Demand');setMessage('Loading effective BOMs and stock…');}:undefined}/>:
 <div className={checking&&scope?.planning&&!pending?reviewStyles.frame:s.stack} data-bom-review={checking&&scope?.planning&&!pending?'active':undefined}><div hidden={checking&&message.startsWith('Review a workbook')} className={s.notice} role="status"  aria-live="polite">{message} {!ctx&&message.startsWith("Sign in")&&<Link href="/">Open sign-in</Link>}</div>
 {pending&&<section className="panel"><p>Original operation: {pending.requestId}</p><button disabled={busy} type="button" onClick={()=>void reconcile()}>Confirm original result</button></section>}
 {ctx&&scope&&<>
 {dir&&!checking&&<SummaryCards label="Planning summary" cards={demand&&catalog?[
  {label:'Effective drone BOMs',value:catalog.models.length,note:'Active model catalogue'},
  {label:'Models selected',value:catalog.models.filter(m=>!!planned[m.id]).length,note:'Current plan'},
  {label:'Component lines',value:report?.grossLeaf.length??'—',note:'Calculated requirements'},
  {label:'Component shortages',value:report?report.grossLeaf.filter(r=>Number(r.shortage)>0).length:'—',note:'Lines below demand',critical:!!report?.grossLeaf.some(r=>Number(r.shortage)>0)},
  {label:'Assembly shortages',value:report?report.assemblies.filter(r=>Number(r.shortage)>0).length:'—',note:'Separate from components'}
 ]:[{label:'Drone models',value:dir.models.length},{label:'BOM revisions',value:displayedRevisions.length},{label:'Active revisions',value:displayedRevisions.filter(r=>r.active).length},{label:'Active drone BOMs',value:catalog?catalog.models.length:'—',note:catalog?'Effective model catalogue':'Load Material demand to verify'}]}/>}
 <section className={checking?reviewStyles.nav:"panel"}><div className={s.actions}>
 {!sfgOnly&&<button type="button" disabled={disabled} onClick={()=>setArea('MIS')}>← Stores MIS</button>}
 <label>Warehouse{warehouseSelector}</label><button disabled={disabled} type="button" onClick={()=>setRefresh(x=>x+1)}>Refresh</button>
 </div>
 {!sfgOnly&&<div className={s.tabBar} role="group" aria-label="Planning sections">{(['Models','Review','BOM','Demand'] as const).map(x=><button key={x} type="button" aria-pressed={area===x} disabled={disabled} onClick={()=>setArea(x)}>{x==='Models'?'Drone Master':x==='BOM'?'BOM & SFG':x==='Review'?'BOM review':'Drone capacity & demand'}</button>)}</div>}
 </section>
 {sfgOnly&&<p><Link href="/sfg">Back to SFG management</Link> · <Link href={'/mis?view=models&scope='+encodeURIComponent(warehouse)}>Manage applicable drone models</Link> · <Link href={'/mis?view=bom&scope='+encodeURIComponent(warehouse)}>Drone BOMs</Link>{initialSfgCode?' · Requested assembly: '+initialSfgCode:''}</p>}

 {checking&&scope.planning&&params&&<BomReview key={warehouse+'-'+refresh} scope={params} canEdit={canEdit} disabled={disabled} read={post}
  submit={async(modelId,lines,prior)=>{
   if(await save(prior?'BOM_REVISE':'BOM_CREATE',prior?.revisionId??'BOM',prior?.revision??0,{
    subjectKind:'DRONE',droneModelId:modelId,itemCode:null,versionCode:null,priorRevisionId:prior?.revisionId??null,modelIds:[modelId],lines
   })){setArea('BOM');}
  }}/>}
 {dir&&!sfgOnly&&area==='Models'&&<section className="panel"><h2>Drone Master</h2><button disabled={disabled||!canEdit} type="button" className={s.primary} onClick={()=>{setEditor(null);setModelForm({model:null,name:'',variant:''});}}>Add drone model</button>
 <div className={s.tableWrap}><table><thead><tr><th>Model</th><th>Variant</th><th>Record revision</th><th>Action</th></tr></thead><tbody>{!dir.models.length&&<EmptyRows columns={4} state="ready" title="No drone models recorded" description="Add an actual drone model to begin BOM planning."/>}{dir.models.map(m=><tr key={m.modelId}><td>{m.name}</td><td>{m.variant}</td><td>{m.revision}</td><td><button disabled={disabled||!canEdit} type="button" onClick={()=>{setEditor(null);setModelForm({model:m,name:m.name,variant:m.variant});}}>Edit</button></td></tr>)}</tbody></table></div>
 {canEdit&&modelForm&&<ActionDialog title={modelForm.model?'Edit drone model':'Add drone model'} close={()=>setModelForm(null)} busy={busy} message={message}><form className={s.form} onSubmit={e=>{e.preventDefault();void save(modelForm.model?'DRONE_EDIT':'DRONE_CREATE',modelForm.model?.modelId??'DRONE',modelForm.model?.revision??0,{name:modelForm.name,variant:modelForm.variant});}}><label>Model name<input required maxLength={160} value={modelForm.name} onChange={e=>setModelForm({...modelForm,name:e.target.value})}/></label><label>Variant<input required maxLength={160} value={modelForm.variant} onChange={e=>setModelForm({...modelForm,variant:e.target.value})}/></label><div className={s.actions}><button className={s.primary} disabled={disabled}>Save model</button><button type="button" disabled={disabled} onClick={()=>setModelForm(null)}>Cancel</button></div></form></ActionDialog>}
 </section>}
 {dir&&area==='BOM'&&<section className="panel"><h2>{sfgOnly?"SFG BOM revisions":"BOM and SFG revisions"}</h2><p>Save the assembly draft first, then select its revision on the drone BOM for the same model. Saving a draft leaves stock unchanged. Activation is separate and requires all linked assemblies to be active.</p>
 <button type="button" disabled={disabled||editingBom||!canEdit||!dir.models.length} className={s.primary} onClick={()=>{setModelForm(null);setLinePage(0);setEditor({...blankEditor,subjectKind:sfgOnly?'SFG':'DRONE',subjectItem:sfgOnly&&preferredSfg.length===1?itemKey(preferredSfg[0]):'',lines:[{...blankLine}]});if(sfgOnly&&!initialSfgCode){setItemQuery('SFG-');setItemSearch('SFG-');}}}>{sfgOnly?'Create SFG definition':'Create BOM / SFG'}</button>
 <div className={s.tableWrap}><table><thead><tr><th>Subject</th><th>Revision</th><th>State</th><th>Actions</th></tr></thead><tbody>{!displayedRevisions.length&&<EmptyRows columns={4} state="ready" title="No BOM or SFG revisions recorded" description="Create a model and its actual component list."/>}{displayedRevisions.map(r=><tr key={r.revisionId}><td>{r.subjectKind==='DRONE'?modelName(r.droneModelId):r.itemCode+' / '+r.versionCode+' (SFG)'}</td><td>{r.revision}</td><td><StatePill active={r.active}>{r.active?'Activated':'Draft'}</StatePill>{r.latest?' · Latest':''}</td><td><button type="button" disabled={disabled||editingBom||!canEdit||!r.latest} onClick={()=>void revise(r)}>Revise</button>{canEdit&&r.latest&&!r.active&&<button type="button" disabled={disabled||editingBom} onClick={()=>{if(window.confirm('Activate this actual BOM revision? All referenced assemblies must already be activated.'))void save('BOM_ACTIVATE',r.revisionId,r.revision,{});}}>Activate</button>}</td></tr>)}</tbody></table></div>
 {canEdit&&editor&&<ActionDialog title={editor.prior?'Create successor revision '+(editor.prior.revision+1):'New BOM draft'} close={clear} busy={busy} message={message}>
 <form className={s.form} onSubmit={e=>{e.preventDefault();setItemSearch(itemQuery.trim().slice(0,80));}}><label>Search by component name or code<input placeholder="Name or item code" value={itemQuery} maxLength={80} onChange={e=>setItemQuery(e.target.value)}/></label><button disabled={disabled}>Find items</button></form>
 <small>{dir.items.length>100?'Showing the first 100 matches. Narrow your search. ':''}Search again to add another part. Your selected lines stay in this draft.</small>
 <form className={s.form} onSubmit={e=>{e.preventDefault();void saveBom();}}>
 <label>Subject type<select value={editor.subjectKind} disabled={sfgOnly||!!editor.prior||disabled} onChange={e=>setEditor({...editor,subjectKind:e.target.value as Editor['subjectKind'],droneModelId:'',subjectItem:'',modelIds:[]})}>{!sfgOnly&&<option value="DRONE">Drone</option>}<option value="SFG">Assembly / SFG</option></select></label>
 {editor.subjectKind==='DRONE'?<label>Drone model<select required disabled={!!editor.prior||disabled} value={editor.droneModelId} onChange={e=>setEditor({...editor,droneModelId:e.target.value})}><option value="">Select model</option>{dir.models.map(m=><option key={m.modelId} value={m.modelId}>{m.name} / {m.variant}</option>)}</select></label>:<>
 <label>Assembly stock identity<select required disabled={!!editor.prior||disabled} value={editor.subjectItem} onChange={e=>setEditor({...editor,subjectItem:e.target.value})}><option value="">Select exact item version</option>{editor.subjectItem&&!selectable.some(x=>itemKey(x)===editor.subjectItem)&&<option value={editor.subjectItem}>{JSON.parse(editor.subjectItem).join(' / ')}</option>}{selectable.map(x=><option key={itemKey(x)} value={itemKey(x)}>{x.description?x.description+' · ':''}{x.itemCode} / {x.versionCode}</option>)}</select></label>
 <label>Applicable model{editor.prior?'s':''}<select required multiple={!!editor.prior} value={editor.prior?editor.modelIds:editor.modelIds[0]??''} onChange={e=>setEditor({...editor,modelIds:Array.from(e.target.selectedOptions).map(x=>x.value).filter(Boolean)})}>{!editor.prior&&<option value="">Select model</option>}{dir.models.map(m=><option key={m.modelId} value={m.modelId}>{m.name} / {m.variant}</option>)}</select></label></>}
 <h3>Components · {editor.lines.length} / {BOM_LINE_LIMIT}</h3>
 {editor.lines.length>10&&<div className={s.actions}>
 <button type="button" disabled={linePage===0||disabled} onClick={()=>setLinePage(n=>n-1)}>Previous 10</button>
 <label>Components <select disabled={disabled} value={linePage} onChange={e=>setLinePage(Number(e.target.value))}>{Array.from({length:Math.ceil(editor.lines.length/10)},(_,n)=><option key={n} value={n}>{n*10+1} – {Math.min(editor.lines.length,(n+1)*10)}</option>)}</select></label>
 <button type="button" disabled={disabled||(linePage+1)*10>=editor.lines.length} onClick={()=>setLinePage(n=>n+1)}>Next 10</button></div>}
 {editor.lines.map((line,i)=>{
  if(Math.floor(i/10)!==linePage)return null;
  const child=choicesFor(editor,line);
  return <div key={i} className={s.stack}><label>Component {i+1}<select required value={line.itemCode?itemKey(line):''} onChange={e=>{const item=selectable.find(x=>itemKey(x)===e.target.value);if(item)changeLine(i,{itemCode:item.itemCode,versionCode:item.versionCode,uom:item.uom,childRevisionId:null});}}><option value="">Select actual stock identity</option>{line.itemCode&&!selectable.some(x=>itemKey(x)===itemKey(line))&&<option value={itemKey(line)}>{line.itemCode} / {line.versionCode}</option>}{selectable.map(x=><option key={itemKey(x)} value={itemKey(x)}>{x.description?x.description+' · ':''}{x.itemCode} / {x.versionCode} · {x.uom}</option>)}</select></label>
 <label>Quantity per assembly / drone ({line.uom||'UOM'})<input required inputMode="decimal" pattern="(0|[1-9][0-9]*)(\.[0-9]{1,6})?" value={line.quantity} onChange={e=>changeLine(i,{quantity:e.target.value})}/></label>
 {child.required&&<>
  <label>Child SFG revision<select value={child.selected?.revisionId??''} disabled={disabled||!child.options.length} onChange={e=>changeLine(i,{childRevisionId:e.target.value||null})}>
   <option value="">Choose an assembly revision</option>
   {child.options.map(r=><option key={r.revisionId} value={r.revisionId}>{r.itemCode} / {r.versionCode} · r{r.revision} · {r.active?'Active':'Draft'}</option>)}
  </select></label>
  {child.problem?<small role="status">{child.problem}</small>:!child.selected?.active&&<small>Linked draft. You can save now. Activation requires this exact SFG revision to be active.</small>}
 </>}
 <button type="button" disabled={disabled||editor.lines.length===1} onClick={()=>{setLinePage(Math.min(linePage,Math.floor((editor.lines.length-2)/10)));setEditor({...editor,lines:editor.lines.filter((_,j)=>j!==i)});}}>Remove line</button></div>;})}
 <div className={s.actions}><button type="button" disabled={disabled||editor.lines.length>=BOM_LINE_LIMIT} onClick={()=>{setLinePage(Math.floor(editor.lines.length/10));setEditor({...editor,lines:[...editor.lines,{...blankLine}]});}}>Add component</button><button className={s.primary} disabled={disabled}>Save draft revision</button><button type="button" disabled={disabled} onClick={()=>setEditor(null)}>Cancel</button></div>
 </form></ActionDialog>}
 </section>}
 {catalog&&!sfgOnly&&area==='Demand'&&<section className="panel"><h2>How many drones can we build?</h2><label>Stock condition<select value={conditionMode} onChange={e=>{setConditionMode(e.target.value as 'SERVICEABLE'|'NEW_ONLY');setReport(null);}}><option value="SERVICEABLE">Serviceable (includes new and used)</option><option value="NEW_ONLY">New only</option></select></label>{conditionMode==='NEW_ONLY'&&<p role="status"><strong>New-only calculation unavailable.</strong> Stock is currently classified as GOOD, not independently tagged new versus used. No estimate will be calculated from uncertain condition.</p>}<p>Enter up to six model quantities. Compare a fixed mix with priority allocation using serviceable stock. Assumes new assembly builds. Open orders and finished assemblies are not deducted from shortages.</p>
 {!catalog.models.length?<p role="status"><strong>Buildability not assessed.</strong> No activated drone BOMs in this workspace. Confirm the component quantities and activate a verified BOM before calculating.</p>:<form className={s.form} onSubmit={e=>{e.preventDefault();if(conditionMode==='SERVICEABLE')void calculate();}}>{catalog.models.map(m=><label key={m.id}>{m.name} / {m.variant} · BOM revision {m.revision}<input type="number" min="1" max="100000" step="1" value={planned[m.id]??''} disabled={disabled} onChange={e=>{setPlanned(x=>({...x,[m.id]:e.target.value}));setReport(null);}}/></label>)}<div className={s.actions}><button className={s.primary} disabled={disabled||conditionMode==='NEW_ONLY'}>Calculate mix</button><button type="button" disabled={disabled||catalog.models.length>PORTFOLIO_LIMIT} onClick={()=>{setReport(null);setPlanned(Object.fromEntries(catalog.models.map(m=>[m.id,'1'])));}}>One of each model</button><button type="button" disabled={disabled||!report} onClick={()=>void calculate(true)}>Refresh and export CSV</button></div></form>}
 {conditionMode==='SERVICEABLE'&&<MixExample/>}
 {conditionMode==='SERVICEABLE'&&report?.portfolio&&<><PriorityCoverage key={report.catalog.asOf} portfolio={report.portfolio} stock={report.grossLeaf}/><details><summary>Full BOM requirements · all components and assemblies</summary><label><input type="checkbox" checked={shortageOnly} onChange={e=>setShortageOnly(e.target.checked)}/>Show shortages only in material tables</label><p>Verified snapshot: {new Date(report.catalog.asOf).toLocaleString()}</p><h3>Gross leaf components</h3>{reportTable(shortageOnly?report.grossLeaf.filter(r=>Number(r.shortage)>0):report.grossLeaf)}<h3>Assembly demand (separate)</h3>{reportTable(shortageOnly?report.assemblies.filter(r=>Number(r.shortage)>0):report.assemblies)}</details></>}
 </section>}
 </>}
 </div>}</WorkspaceShell>;
}
