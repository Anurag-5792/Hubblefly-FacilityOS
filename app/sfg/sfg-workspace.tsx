'use client';
import {scheduleSessionExpiry} from '../session-expiry';
import SummaryCards from '../summary-cards';
import {useEffect,useState} from 'react';
import {StockCompletion} from '../stores/stock-completion';
import Link from 'next/link';
import {WorkspaceShell,accountNavigation} from '../workspace-shell';
import {loadProductContext,type ProductContext} from '../product-session';
import {formatQuantity} from '../../lib/hft/domain/quantity';
import {EmptyRows,StatePill,type ListState} from '../operational-ui';
import s from '../administration.module.css';
type Scope={legalEntityId:string;siteId:string;warehouseId:string};
type Revision={revisionId:string;revision:number;activated:boolean;latest:boolean};
type Item={code:string;description:string;productVersion:string;uom:string;tracking:string;goodMicro:string;availableMicro:string;custodyMicro:string;revisions:Revision[]};
type Design={row:number;status:string;code:string;name:string;family:string;stage:string;note:string};
type Component={row:number;status:string;parentCode:string;parentName:string;name:string;quantity:string;uom:string;childCode:string;definitionStatus:string;itemReference:string;note:string};
type Source={sourceTitle:string;designs:Design[];components:Component[]};
const key=(x:Scope)=>JSON.stringify([x.legalEntityId,x.siteId,x.warehouseId]);
const qty=(x:string)=>{try{return formatQuantity(BigInt(x));}catch{return '—';}};
const allowedRoles=['STORES_IN_CHARGE','STORES_OPERATOR','INVENTORY_AUDITOR','VIEWER','PROCUREMENT','QC_INSPECTOR','PLANNING_VIEWER'];
export default function SfgWorkspace(){
 const [canPost,setCanPost]=useState(false);
 const [ctx,setCtx]=useState<ProductContext|null>(null),[scopes,setScopes]=useState<Scope[]>([]),[selected,setSelected]=useState(''),[items,setItems]=useState<Item[]>([]),[source,setSource]=useState<Source|null>(null),[sourceRevision,setSourceRevision]=useState(''),[canEdit,setCanEdit]=useState(false),[state,setState]=useState<ListState>('loading'),[notice,setNotice]=useState('Checking authorized SFG access…'),[query,setQuery]=useState(''),[filter,setFilter]=useState(''),[offset,setOffset]=useState(0),[more,setMore]=useState(false),[refresh,setRefresh]=useState(0),[design,setDesign]=useState('');
 const scope=scopes.find(x=>key(x)===selected),scopeEntity=scope?.legalEntityId,scopeSite=scope?.siteId,scopeWarehouse=scope?.warehouseId;
 useEffect(()=>{const c=new AbortController();loadProductContext(c.signal).then(a=>{if(!a||!a.phase1DirectEnabled)throw Error('Sign in to an authorized SFG workspace.');const list:Scope[]=[];
  const add=(x:Scope)=>{if(!list.some(y=>key(y)===key(x)))list.push({legalEntityId:x.legalEntityId,siteId:x.siteId,warehouseId:x.warehouseId});};
  for(const w of a.registrationWarehouses)add({legalEntityId:a.legalEntityId,siteId:a.siteId,warehouseId:w});
  for(const x of a.scopes)if(x.permissions.includes('stock.read')||x.permissions.includes('planning.read'))add({legalEntityId:a.legalEntityId,siteId:a.siteId,warehouseId:x.warehouseId});
  for(const x of a.sharedScopes??[])if((x.roles??[x.role]).some(r=>allowedRoles.includes(r)))add(x);
  if(!list.length)throw Error('No active SFG scope.');if(!c.signal.aborted){setCtx(a);setScopes(list);setSelected(key(list[0]));}
 }).catch(e=>{if(!c.signal.aborted){setState('error');setNotice(e.message);}});return()=>c.abort();},[]);
 useEffect(()=>{if(!ctx)return;return scheduleSessionExpiry(ctx.expiresAt,()=>{setCtx(null);setScopes([]);setItems([]);setSource(null);setCanEdit(false);setState('error');setNotice('Session expired. Sign in again.');});},[ctx]);
 useEffect(()=>{if(!scopeEntity||!scopeSite||!scopeWarehouse)return;const c=new AbortController();setItems([]);setSource(null);setCanEdit(false);setState('loading');setNotice('Reading live SFG stock and definition status…');
  fetch('/api/hft/phase1-direct',{method:'POST',credentials:'same-origin',cache:'no-store',headers:{'Content-Type':'application/json'},body:JSON.stringify({action:'SFG_DIRECTORY',hostEntity:scopeEntity,hostSite:scopeSite,hostWarehouse:scopeWarehouse,query:filter,offset:String(offset)}),signal:c.signal}).then(async r=>{const v=await r.json();if(c.signal.aborted)return;if(!r.ok||v.state!=='SFG_DIRECTORY_VERIFIED'||!Array.isArray(v.items)||v.items.length>101)throw Error('SFG directory unavailable or access denied.');
   setCanPost(v.canPost===true);setItems(v.items.slice(0,100));setMore(v.items.length>100);setCanEdit(v.canEditDefinitions===true);setSource(v.source&&Array.isArray(v.source.designs)&&Array.isArray(v.source.components)?v.source:null);setSourceRevision(typeof v.sourceRevision==='string'?v.sourceRevision:'');setState('ready');setNotice('Live stock and definition status verified. Source designs are not manufacturing releases.');
  }).catch(e=>{if(!c.signal.aborted){setItems([]);setSource(null);setState('error');setNotice(e.message);}});return()=>c.abort();
 },[scopeEntity,scopeSite,scopeWarehouse,filter,offset,refresh]);
 const shownDesigns=source?.designs??[];
 const visibleComponents=(source?.components??[]).filter(x=>design!==''&&(x.parentCode===design||!x.parentCode&&x.parentName===design));
 return <WorkspaceShell session={ctx} title="SFG Management" section="Planning / SFG Management" description="Manage actual assembly identities, stock, custody and released definitions." active="/sfg" links={accountNavigation(!!ctx?.registrationWarehouses.length)}>
 {ctx&&scope&&state==='ready'&&<SummaryCards label="SFG page summary" cards={[
  {label:'SFG identities on page',value:items.length,note:more?'More matching records available':'Current filtered page'},
  {label:'With available stock on page',value:items.filter(i=>BigInt(i.availableMicro)>0n).length},
  {label:'With activated BOM on page',value:items.filter(i=>i.revisions.some(r=>r.activated)).length},
  {label:'Reference designs captured',value:source?.designs.length??'—',note:'Source review, not admitted stock'}
 ]}/>}
 <div className={s.stack}><div className={s.notice} role="status" aria-busy={state==='loading'}>{notice}</div>
 {ctx&&scope&&<><section className="panel"><div className={s.workspaceToolbar}><div><h2>SFG register and stock</h2><p>Live warehouse balances, not design quantities or proposed opening stock.</p></div><label>Workspace<select value={selected} onChange={e=>{setSelected(e.target.value);setItems([]);setSource(null);setDesign('');setOffset(0);}}>{scopes.map(x=><option key={key(x)} value={key(x)}>{x.legalEntityId} / {x.siteId} / {x.warehouseId}</option>)}</select></label></div>
 <div className={s.actions}><Link href="/masters/direct">Manage item identities</Link>{canEdit&&<Link href={'/sfg/definitions?scope='+encodeURIComponent(selected)}>Manage SFG definitions</Link>}<Link href={'/stores/direct?view=balances&scope='+encodeURIComponent(selected)}>Inventory balances</Link><Link href={'/stores/direct?view=custody&scope='+encodeURIComponent(selected)}>Employee custody / returns</Link></div>
 <form className={s.form+' '+s.searchRow} onSubmit={e=>{e.preventDefault();setFilter(query.trim());setOffset(0);setRefresh(x=>x+1);}}><label>Search assembly<input maxLength={80} value={query} onChange={e=>setQuery(e.target.value)} placeholder="Assembly code or name"/></label><button>Search / refresh</button></form>
 <div className={s.tableWrap}><table><thead><tr><th>Assembly / version</th><th>Tracking</th><th>Good stock</th><th>Unreserved available</th><th>Employee custody</th><th>BOM status</th><th>Actions</th></tr></thead><tbody>{!items.length&&<EmptyRows columns={7} state={state} title="No admitted SFG identities" description="Create the actual item master and active stock identity first."/>}{items.map(i=><tr key={i.code+':'+i.productVersion}><td><strong>{i.description||'Name not recorded'}</strong><br/>{i.code}<br/><small>{i.productVersion}</small></td><td>{i.tracking}</td><td>{qty(i.goodMicro)} {i.uom}</td><td>{qty(i.availableMicro)} {i.uom}</td><td>{qty(i.custodyMicro)} {i.uom}</td><td>{i.revisions.length?<><StatePill active={i.revisions.some(r=>r.activated)}>{i.revisions.some(r=>r.activated)?'Released revision exists':'Draft only'}</StatePill><br/><small>Latest r{i.revisions.find(r=>r.latest)?.revision??'—'}{i.revisions.find(r=>r.latest)?.activated?' · activated':' · not activated'}</small></>:<StatePill active={false}>Not defined</StatePill>}</td><td><Link href={'/stores/direct?view=issue&item='+encodeURIComponent(i.code)+'&scope='+encodeURIComponent(selected)}>Issue</Link>{canEdit&&<> · <Link href={'/sfg/definitions?item='+encodeURIComponent(i.code)+'&scope='+encodeURIComponent(selected)}>BOM</Link></>} · <Link href="/stores/identity">QR</Link>
 {canPost&&i.revisions.filter(r=>r.activated).sort((a,b)=>b.revision-a.revision).slice(0,1).map(r=>
   <StockCompletion key={selected+i.code+r.revisionId} mode="BUILD" scope={scope} code={i.code} revision={r.revisionId} actor={ctx.legalEntityId+'/'+ctx.employeeId} onPosted={()=>setRefresh(x=>x+1)}/>)}
 </td></tr>)}</tbody></table></div>
 <div className={s.actions}>{more&&<button onClick={()=>setOffset(x=>x+100)}>Next page</button>}{offset>0&&<button onClick={()=>setOffset(0)}>First page</button>}</div></section>
 <section className="panel"><h2>Source design references</h2><p>Design and candidate records retained from the inventory workbook. Unverified components, missing mappings and quantities must be resolved before creating or activating the actual BOM. This section never creates stock.</p>
 {source?<><p>{source.sourceTitle} · {new Date(sourceRevision).toLocaleString()}</p><div className={s.tableWrap}><table><thead><tr><th>Source row</th><th>Assembly</th><th>Family</th><th>Source stage</th><th>Review</th></tr></thead><tbody>{shownDesigns.map(x=><tr key={x.row}><td>{x.row}</td><td>{x.code||'Code unresolved'}<br/>{x.name}</td><td>{x.family}</td><td>{x.status} · {x.stage}</td><td><button type="button" onClick={()=>setDesign(x.code||x.name)}>Review source components</button></td></tr>)}</tbody></table></div>
 {design&&<><h3>Source component review</h3><div className={s.tableWrap}><table><thead><tr><th>Source row</th><th>Component</th><th>Source qty / UOM</th><th>Candidate code</th><th>Review status</th></tr></thead><tbody>{visibleComponents.map(x=><tr key={x.row}><td>{x.row}</td><td>{x.name}</td><td>{x.quantity||'Unverified'} / {x.uom||'Unverified'}</td><td>{x.childCode||x.itemReference||'Not mapped'}</td><td>{x.definitionStatus}<br/><small>{x.note}</small></td></tr>)}</tbody></table></div></>}
 </>:<p>No retained source design register for this workspace.</p>}</section>
 <section className="panel"><h2>Assembly completion</h2><p>Release a bill of materials to enable Complete assembly. Select the parts used, then enter the finished batch or serial and its bin. Parts in employee custody must be returned to Stores before use in this workflow.</p></section></>}
 </div></WorkspaceShell>;
}
