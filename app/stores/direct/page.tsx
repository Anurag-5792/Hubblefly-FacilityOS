'use client';
import {useEffect,useState,useRef} from 'react';
import {WorkspaceShell,accountNavigation} from '../../workspace-shell';
import {loadProductContext,type ProductContext} from '../../product-session';
import {formatSignedQuantity} from '../../../lib/hft/domain/quantity';
import s from '../../administration.module.css';
import ReceivingWorkspace from './receiving-workspace';
import CustodyWorkspace from './custody-workspace';
type Scope={legalEntityId:string;siteId:string;warehouseId:string;roles:string[]};
type Account={accountId:string;code:string;description:string|null;productVersion:string;uom:string;tracking:string;locationId:string;batch:string;serial:string;bucket:string;condition:string;custodianEmployeeId:string;quantityMicro:string;reservedMicro:string;accountVersion:string;serialState:string|null;serialWarehouseId:string|null;serialRegistryVersion:string|null};
type Item={code:string;description:string|null;productVersion:string;uom:string;tracking:string};
type Location={locationId:string;parentId:string|null};
type Supplier={code:string;name:string};
type Operation={requestId:string;action:string;actor:string;recordedAt:string;result:Record<string,unknown>};
type Pending={requestId:string;hostEntity:string;hostSite:string;hostWarehouse:string};
type Editor={action:'OPENING'|'TRANSFER'|'WAREHOUSE_TRANSFER'|'COUNT'|'ISSUE';account?:Account;item?:Item;locationId:string;destinationLocation:string;quantity:string;batch:string;serial:string;destinationScope:string;employeeId:string;purpose:string;workOrderId:string};
const blank:Editor={action:'OPENING',locationId:'',destinationLocation:'',quantity:'',batch:'',serial:'',destinationScope:'',employeeId:'',purpose:'',workOrderId:''};
const scopeKey=(x:Scope)=>JSON.stringify([x.legalEntityId,x.siteId,x.warehouseId]);
const itemKey=(x:Item)=>JSON.stringify([x.code,x.productVersion]);
function amount(x:unknown){try{return typeof x==='string'?formatSignedQuantity(BigInt(x)):'—';}catch{return '—';}}
const messageFor:Record<string,string>={HF133_SESSION_REQUIRED:'Sign in again.',HF133_ACCESS_DENIED:'Your role or warehouse does not permit this action.',HF133_REVISION_OR_DUPLICATE:'The account changed or this operation already exists. Reload before saving.',HF133_OPENING_CLOSED:'Opening stock is closed for this warehouse because operational movements have begun.',HF133_INSUFFICIENT_AVAILABLE:'Insufficient unreserved stock.',HF133_ITEM_UOM_VERSION_TRACKING_DENIED:'Check the active item version, exact UOM, batch or serial.',HF133_LEAF_REQUIRED:'Choose a storage position, not a rack or area parent.',HF133_LOCATION_DENIED:'The location or an ancestor is inactive or missing.',HF133_QUANTITY_OR_HOLD_DENIED:'Check the positive quantity and active stock holds.',HF137_SERIAL_COUNT_CONFLICT:'Serial is registered in another position, condition or custody. No adjustment was posted. Check the physical identity and registry.',HF137_SERIAL_NOT_REGISTERED:'This serial is not registered against the item version. Use genuine opening stock or receiving to admit a new identity.',HF133_COUNT_REFERENCE_DENIED:'The count is missing or has already been reconciled.',HF133_IDENTICAL_LOCATION_DENIED:'Select a different destination.',HF133_SERIAL_STATE_DENIED:'The serial is not available in this warehouse.',HF134_INVOICE_INPUT_DENIED:'Check the supplier, actual invoice details and ordered quantity.',HF134_RECEIPT_INPUT_DENIED:'Check delivery reference and QC observations.',HF134_RECEIPT_CEILING:'Delivery and accepted quantities must be within the outstanding invoice line.',HF135_RETURN_CEILING:'Return quantity exceeds this original issue’s outstanding custody.',HF135_RETURN_INPUT_DENIED:'Check return quantity, condition and inspection note.',HF135_ISSUE_INPUT_DENIED:'Check employee, purpose and quantity.',HF135_SERIAL_ISSUE_DENIED:'Serial is not available for issue.',HF135_SERIAL_RETURN_DENIED:'Serial is not in the original employee custody.',HF136_SERIAL_TRANSFER_DENIED:'Serial is not available in the source warehouse.',HF136_DESTINATION_SCOPE_DENIED:'You need transfer permission in both the source and destination warehouses.',HF133_INPUT_DENIED:'Check the selected item and quantity fields.',HF133_COMMIT_UNCONFIRMED_NO_RETRY:'The original result needs confirmation. Do not resubmit.'};
class Failure extends Error{constructor(readonly status:number,readonly code:string){super(messageFor[code]??'Inventory service unavailable.');}}
async function post(body:unknown,signal?:AbortSignal){
 const r=await fetch('/api/hft/phase1-inventory',{method:'POST',credentials:'same-origin',cache:'no-store',headers:{'Content-Type':'application/json'},body:JSON.stringify(body),signal});const v=await r.json();
 if(!r.ok)throw new Failure(r.status,String(v.code));return v;
}
export default function DirectInventory(){
 const [ctx,setCtx]=useState<ProductContext|null>(null),[scopes,setScopes]=useState<Scope[]>([]),[selected,setSelected]=useState('');
 const [tab,setTab]=useState<'BALANCES'|'HISTORY'|'INVOICES'|'CUSTODY'>('BALANCES'),[query,setQuery]=useState(''),[search,setSearch]=useState(''),[locationFilter,setLocationFilter]=useState(''),[after,setAfter]=useState(''),[more,setMore]=useState(false),[refresh,setRefresh]=useState(0);
 const [accounts,setAccounts]=useState<Account[]>([]),[history,setHistory]=useState<Operation[]>([]),[items,setItems]=useState<Item[]>([]),[locations,setLocations]=useState<Location[]>([]),[suppliers,setSuppliers]=useState<Supplier[]>([]),[recipients,setRecipients]=useState<Supplier[]>([]),[destinationLocations,setDestinationLocations]=useState<Location[]>([]),[catalogFilter,setCatalogFilter]=useState(''),[catalogSearch,setCatalogSearch]=useState('');
 const [editor,setEditor]=useState<Editor|null>(null),[busy,setBusy]=useState(false),[pending,setPending]=useState<Pending|null>(null),[message,setMessage]=useState('Checking authorized inventory access…');
 const lock=useRef(false),work=useRef<AbortController|null>(null);
 const scope=scopes.find(x=>scopeKey(x)===selected),canManage=!!scope&&scope.roles.some(r=>['OWNER_ADMIN','STORES_IN_CHARGE'].includes(r)),canCount=!!scope&&scope.roles.some(r=>['OWNER_ADMIN','STORES_IN_CHARGE','STORES_OPERATOR','STORES_CHECKER','INVENTORY_AUDITOR'].includes(r));
 const canIssue=!!scope&&scope.roles.some(r=>['OWNER_ADMIN','STORES_IN_CHARGE','STORES_OPERATOR'].includes(r));
 const transferTargets=scope?scopes.filter(x=>x.legalEntityId===scope.legalEntityId&&x.warehouseId!==scope.warehouseId&&x.roles.some(r=>['OWNER_ADMIN','STORES_IN_CHARGE'].includes(r))):[];
 const destinationScope=transferTargets.find(x=>scopeKey(x)===editor?.destinationScope);
 const destinationScopeKey=editor?.action==='WAREHOUSE_TRANSFER'?editor.destinationScope:'';
 const params=scope?{hostEntity:scope.legalEntityId,hostSite:scope.siteId,hostWarehouse:scope.warehouseId}:null;
 useEffect(()=>{const c=new AbortController();try{const raw=sessionStorage.getItem('hf133.pending');if(raw)setPending(JSON.parse(raw));}catch{setMessage('Reconciliation storage unavailable.');}
  (async()=>{const a=await loadProductContext(c.signal);if(!a||a.phase1InventoryEnabled!==true)throw Error('Inventory access is not available. Sign in or contact your administrator.');
   const v=await post({action:'CONTEXT'},c.signal);if(v.state!=='CONTEXT_VERIFIED'||!Array.isArray(v.scopes)||!v.scopes.length)throw Error('No active inventory scope.');
   if(c.signal.aborted)return;setCtx(a);setScopes(v.scopes);setSelected(scopeKey(v.scopes[0]));setMessage('Select a warehouse.');
  })().catch(e=>{if(!c.signal.aborted)setMessage(e.message);});return()=>{c.abort();work.current?.abort();};
 },[]);
 useEffect(()=>{if(!ctx)return;const t=setTimeout(()=>{work.current?.abort();setCtx(null);setScopes([]);setAccounts([]);setHistory([]);setEditor(null);setMessage('Session expired. Sign in again.');},Math.max(0,ctx.expiresAt*1000-Date.now()));return()=>clearTimeout(t);},[ctx]);
 useEffect(()=>{const sc=scopes.find(x=>scopeKey(x)===selected);if(!sc)return;const c=new AbortController();setItems([]);setLocations([]);setSuppliers([]);setRecipients([]);
  post({action:'CATALOG',hostEntity:sc.legalEntityId,hostSite:sc.siteId,hostWarehouse:sc.warehouseId,query:catalogSearch},c.signal).then(v=>{if(c.signal.aborted)return;if(v.state!=='CATALOG_VERIFIED'||!Array.isArray(v.items)||!Array.isArray(v.locations)||!Array.isArray(v.suppliers)||!Array.isArray(v.recipients))throw Error('Master data could not be verified.');setItems(v.items.slice(0,100));setLocations(v.locations.slice(0,1000));setSuppliers(v.suppliers.slice(0,1000));setRecipients(v.recipients.slice(0,1000));}).catch(e=>{if(!c.signal.aborted)setMessage(e.message);});return()=>c.abort();
 },[selected,scopes,catalogSearch,refresh]);
 useEffect(()=>{const sc=scopes.find(x=>scopeKey(x)===selected);if(!sc||tab==='INVOICES'||tab==='CUSTODY')return;const c=new AbortController();setAccounts([]);setHistory([]);setMore(false);
  post({action:tab,hostEntity:sc.legalEntityId,hostSite:sc.siteId,hostWarehouse:sc.warehouseId,query:search,after,...(tab==='BALANCES'?{locationId:locationFilter}:{})},c.signal).then(v=>{
   if(c.signal.aborted)return;if(v.state!==(tab==='BALANCES'?'BALANCES_VERIFIED':'HISTORY_VERIFIED')||!Array.isArray(v.rows)||v.rows.length>101)throw Error('Inventory readback unavailable.');
   if(tab==='BALANCES')setAccounts(v.rows.slice(0,100));else setHistory(v.rows.slice(0,100));setMore(v.rows.length>100);setMessage(v.rows.length?'Records loaded.':'No matching records.');
  }).catch(e=>{if(!c.signal.aborted){setAccounts([]);setHistory([]);setMessage(e.message);}});return()=>c.abort();
 },[selected,scopes,tab,search,locationFilter,after,refresh]);
 useEffect(()=>{setDestinationLocations([]);if(!destinationScopeKey)return;const target=scopes.find(x=>scopeKey(x)===destinationScopeKey);if(!target)return;const c=new AbortController();
  post({action:'CATALOG',hostEntity:target.legalEntityId,hostSite:target.siteId,hostWarehouse:target.warehouseId,query:''},c.signal).then(v=>{if(c.signal.aborted)return;if(v.state!=='CATALOG_VERIFIED'||!Array.isArray(v.locations))throw Error('Destination storage positions unavailable.');setDestinationLocations(v.locations.slice(0,1000));}).catch(e=>{if(!c.signal.aborted)setMessage(e.message);});return()=>c.abort();
 },[destinationScopeKey,scopes,refresh]);
 async function write(action:string,code:string,fields:Record<string,string>){
  if(!params||pending||lock.current)return false;
  const requestId=crypto.randomUUID(),original={...params,requestId};
  try{sessionStorage.setItem('hf133.pending',JSON.stringify(original));}catch{setMessage('Cannot safely track this operation. Nothing submitted.');return false;}
  setPending(original);lock.current=true;setBusy(true);const c=new AbortController();work.current=c;
  try{const v=await post({...params,kind:'INVENTORY',action,code,requestId,...fields},c.signal);if(c.signal.aborted)return false;
   if(v.state!=='COMMITTED'||v.durable!==true||v.requestId!==requestId)throw Error('The saved result needs confirmation.');
   sessionStorage.removeItem('hf133.pending');setPending(null);setEditor(null);setAfter('');setRefresh(x=>x+1);
   setMessage(v.stockChanged===true?'Stock movement committed and read back.':action==='INVOICE_LINE'?'Invoice line committed and read back.':action==='RECEIVE'?'QC rejection recorded. Stock unchanged.':'Observation or reconciliation saved. Stock unchanged.');return true;
  }catch(e){if(c.signal.aborted)return false;
   if(e instanceof Failure&&([400,401,403,415,422].includes(e.status)||e.code==='HF133_REVISION_OR_DUPLICATE')){sessionStorage.removeItem('hf133.pending');setPending(null);}
   setMessage(e instanceof Error?e.message:'Original outcome unconfirmed.');return false;
  }finally{lock.current=false;if(!c.signal.aborted)setBusy(false);}
 }
 async function reconcileOriginal(){
  if(!pending||lock.current)return;lock.current=true;setBusy(true);const c=new AbortController();work.current=c;
  try{const v=await post({action:'RECONCILE',...pending},c.signal);if(c.signal.aborted)return;
   if(v.state==='COMMITTED'&&v.requestId===pending.requestId){sessionStorage.removeItem('hf133.pending');setPending(null);setEditor(null);setRefresh(x=>x+1);setMessage('Original committed operation confirmed.');}
   else setMessage('No committed record found. Resolve the original operation before resubmission.');
  }catch(e){if(!c.signal.aborted)setMessage(e instanceof Error?e.message:'Original readback unavailable.');}finally{lock.current=false;if(!c.signal.aborted)setBusy(false);}
 }
 function submit(){
  if(!editor)return;
  if(editor.action==='OPENING'&&editor.item){void write('OPENING',editor.item.code,{productVersion:editor.item.productVersion,uom:editor.item.uom,quantity:editor.quantity,locationId:editor.locationId,batch:editor.batch,serial:editor.serial});}
  else if(editor.action==='WAREHOUSE_TRANSFER'&&editor.account){if(!destinationScope)return;const a=editor.account;void write(editor.action,a.code,{sourceAccountId:a.accountId,expectedVersion:a.accountVersion,uom:a.uom,quantity:editor.quantity,destinationLocation:editor.destinationLocation,destinationSiteId:destinationScope.siteId,destinationWarehouseId:destinationScope.warehouseId});}
  else if(editor.account){const a=editor.account;void write(editor.action,a.code,{sourceAccountId:a.accountId,expectedVersion:a.accountVersion,uom:a.uom,quantity:editor.quantity,...(editor.action==='TRANSFER'?{destinationLocation:editor.destinationLocation}:editor.action==='ISSUE'?{employeeId:editor.employeeId,purpose:editor.purpose,workOrderId:editor.workOrderId}:{})});}
 }
 const canMutate=!!ctx&&!busy&&!pending;
 const owner=!!ctx?.registrationWarehouses.length;
 const disable=busy||!!pending;
 return <WorkspaceShell session={ctx} title="Inventory operations" section="Stores / Inventory" description="Opening stock, receipts, issues, returns, transfers and counts." active="/stores/direct" links={[...accountNavigation(owner,ctx?.masterReadEnabled===true,owner,owner,ctx?.qrMediaEnabled===true,ctx?.grnWorkflowAvailable===true,ctx?.stockReadEnabled===true,ctx?.employeeCountEnabled===true),{label:'Employee & master administration',href:'/masters/direct',icon:'people'},{label:'Inventory operations',href:'/stores/direct',icon:'warehouse'}]}>
 <div className={s.stack}>
 <div className={s.notice} role="status" aria-live="polite">{message}</div>
 {pending&&<section className="panel"><h2>Original operation</h2><p>{pending.requestId}</p><button type="button" disabled={busy} onClick={()=>void reconcileOriginal()}>Confirm original result</button></section>}
 {ctx&&scope&&<>
 <section className="panel"><h2>Warehouse</h2><label>Operational scope <select value={selected} disabled={disable} onChange={e=>{setSelected(e.target.value);setAfter('');setEditor(null);setLocationFilter('');}}>{scopes.map(x=><option key={scopeKey(x)} value={scopeKey(x)}>{x.legalEntityId} / {x.siteId} / {x.warehouseId}</option>)}</select></label>
 <p>{scope.roles.map(x=>x.replaceAll('_',' ')).join(', ')}</p>
 <div className={s.actions}><button type="button" aria-pressed={tab==='BALANCES'} onClick={()=>{setTab('BALANCES');setAfter('');}}>Location balances</button><button type="button" aria-pressed={tab==='HISTORY'} onClick={()=>{setTab('HISTORY');setAfter('');}}>Operation history</button><button type="button" aria-pressed={tab==='INVOICES'} onClick={()=>{setTab('INVOICES');setEditor(null);setAfter('');}}>Procurement / GRN &amp; QC</button><button type="button" aria-pressed={tab==='CUSTODY'} onClick={()=>{setTab('CUSTODY');setEditor(null);setAfter('');}}>Employee custody / returns</button>{canManage&&<button type="button" className={s.primary} disabled={!canMutate} onClick={()=>{setTab('BALANCES');setCatalogSearch('');setCatalogFilter('');setEditor({...blank});}}>Admit opening stock</button>}</div>
 {tab==='INVOICES'?<ReceivingWorkspace key={selected} scope={scope} items={items} locations={locations} suppliers={suppliers} refresh={refresh} disabled={!canMutate} write={write} onSearchItems={setCatalogSearch}/>:tab==='CUSTODY'?<CustodyWorkspace key={selected} scope={scope} refresh={refresh} disabled={!canMutate} write={write}/>:<>
 <form className={s.form+' '+s.searchRow} onSubmit={e=>{e.preventDefault();setSearch(query.trim());setAfter('');setRefresh(n=>n+1);}}><label>Item search<input value={query} maxLength={80} onChange={e=>setQuery(e.target.value)}/></label>{tab==='BALANCES'&&<label>Location<select value={locationFilter} onChange={e=>{setLocationFilter(e.target.value);setAfter('');}}><option value="">All positions</option>{locations.map(l=><option key={l.locationId}>{l.locationId}</option>)}</select></label>}<button>Search / refresh</button></form>
 {tab==='BALANCES'?<div className={s.tableWrap}><table><thead><tr><th>Item / version</th><th>Location</th><th>Batch / serial</th><th>Bucket</th><th>Quantity</th><th>Reserved</th><th>Actions</th></tr></thead><tbody>{accounts.map(a=><tr key={a.accountId}><td>{a.code} / {a.productVersion}<br/>{a.description}</td><td>{a.locationId}</td><td>{a.batch||a.serial||'—'}{a.serial&&a.serialState&&<><br/><small>Serial: {a.serialState} · {a.serialWarehouseId}</small></>}</td><td>{a.bucket}{a.custodianEmployeeId?' · '+a.custodianEmployeeId:''}</td><td>{amount(a.quantityMicro)} {a.uom}</td><td>{amount(a.reservedMicro)}</td><td>{a.bucket==='AVAILABLE'&&<>{canManage&&<button type="button" disabled={!canMutate||a.quantityMicro==='0'} onClick={()=>setEditor({...blank,action:'TRANSFER',account:a})}>Transfer</button>}{canManage&&transferTargets.length>0&&<button type="button" disabled={!canMutate||a.quantityMicro==='0'} onClick={()=>setEditor({...blank,action:'WAREHOUSE_TRANSFER',account:a})}>Warehouse transfer</button>}{canCount&&<button type="button" disabled={!canMutate} onClick={()=>setEditor({...blank,action:'COUNT',account:a})}>Count</button>}{canIssue&&<button type="button" disabled={!canMutate||a.quantityMicro==='0'} onClick={()=>setEditor({...blank,action:'ISSUE',account:a})}>Issue</button>}</>}</td></tr>)}</tbody></table></div>:
 <div className={s.tableWrap}><table><thead><tr><th>Operation</th><th>Item</th><th>Quantity / variance</th><th>Recorded</th><th>Reference</th><th>Action</th></tr></thead><tbody>{history.map(h=><tr key={h.requestId}><td>{h.action.replaceAll('_',' ')}{typeof h.result.serialDisposition==='string'&&<><br/><small>{String(h.result.serialNumber??'')} · {h.result.serialDisposition}</small></>}{h.action==='WAREHOUSE_TRANSFER'&&<><br/><small>Destination: {String(h.result.destinationSiteId??'')} / {String(h.result.destinationWarehouseId??'')} / {String(h.result.destinationLocation??'')}</small></>}</td><td>{String(h.result.code??'')} / {String(h.result.productVersion??'')}</td><td>{amount(h.result.varianceMicro??h.result.quantityMicro)} {String(h.result.uom??'')}</td><td>{new Date(h.recordedAt).toLocaleString()}</td><td><small>{h.requestId}</small></td><td>{canManage&&h.action==='COUNT'&&<button type="button" disabled={!canMutate} onClick={()=>{if(window.confirm('Reconcile this recorded count? Any later stock movement will invalidate the observation.'))void write('RECONCILE_COUNT',String(h.result.code),{countRequestId:h.requestId});}}>Reconcile count</button>}</td></tr>)}</tbody></table></div>}
 <p>Showing {tab==='BALANCES'?accounts.length:history.length} records in this page. {more?'Additional matching records available.':''}</p>
 {more&&<button type="button" onClick={()=>setAfter(tab==='BALANCES'?accounts[accounts.length-1].accountId:history[history.length-1].requestId)}>Next page</button>}{after&&<button type="button" onClick={()=>setAfter('')}>First page</button>}
 </>}
 </section>
 {editor&&<section className="panel"><h2>{editor.action==='OPENING'?'Opening stock':editor.action==='COUNT'?'Record physical count':editor.action==='ISSUE'?'Issue material':editor.action==='WAREHOUSE_TRANSFER'?'Inter-warehouse transfer':'Transfer stock'}</h2>
 {editor.action==='OPENING'&&<><p>Enter physically observed, previously unposted stock. Opening admission closes once operational movements begin.</p><form className={s.form} onSubmit={e=>{e.preventDefault();setCatalogSearch(catalogFilter.trim());}}><label>Filter admitted item versions<input value={catalogFilter} maxLength={80} onChange={e=>setCatalogFilter(e.target.value)}/></label><button type="submit">Find item</button></form></>}
 <form className={s.form} onSubmit={e=>{e.preventDefault();submit();}}>
 {editor.action==='OPENING'?<>
 <label>Item / actual version<select required value={editor.item?itemKey(editor.item):''} onChange={e=>setEditor({...editor,item:items.find(x=>itemKey(x)===e.target.value),batch:'',serial:''})}><option value="">Select an active version</option>{items.map(i=><option key={itemKey(i)} value={itemKey(i)}>{i.code} / {i.productVersion} — {i.description??''}</option>)}</select></label>
 <label>Storage position<select required value={editor.locationId} onChange={e=>setEditor({...editor,locationId:e.target.value})}><option value="">Select</option>{locations.map(l=><option key={l.locationId}>{l.locationId}</option>)}</select></label>
 {editor.item?.tracking==='BATCH'&&<label>Batch<input required value={editor.batch} onChange={e=>setEditor({...editor,batch:e.target.value})}/></label>}
 {editor.item?.tracking==='SERIAL'&&<label>Serial<input required value={editor.serial} onChange={e=>setEditor({...editor,serial:e.target.value})}/></label>}
 </>:<p>{editor.account?.code} / {editor.account?.productVersion} · {editor.account?.locationId} · Recorded {amount(editor.account?.quantityMicro)} {editor.account?.uom}</p>}
 {editor.action==='ISSUE'&&<><label>Recipient employee<select required value={editor.employeeId} onChange={e=>setEditor({...editor,employeeId:e.target.value})}><option value="">Select employee in this company / site</option>{recipients.map(x=><option key={x.code} value={x.code}>{x.code} — {x.name}</option>)}</select></label><label>Purpose<input required maxLength={240} value={editor.purpose} onChange={e=>setEditor({...editor,purpose:e.target.value})}/></label><label>Work order (optional)<input maxLength={128} value={editor.workOrderId} onChange={e=>setEditor({...editor,workOrderId:e.target.value})}/></label></>}
 {editor.action==='WAREHOUSE_TRANSFER'&&<><p>Post only after the actual physical movement has completed at the destination. Both warehouse scopes must be authorized.</p><label>Destination warehouse<select required value={editor.destinationScope} onChange={e=>setEditor({...editor,destinationScope:e.target.value,destinationLocation:''})}><option value="">Select destination</option>{transferTargets.map(x=><option key={scopeKey(x)} value={scopeKey(x)}>{x.siteId} / {x.warehouseId}</option>)}</select></label><label>Destination position<select required value={editor.destinationLocation} onChange={e=>setEditor({...editor,destinationLocation:e.target.value})}><option value="">Select position</option>{destinationLocations.map(x=><option key={x.locationId}>{x.locationId}</option>)}</select></label></>}
 {editor.action==='TRANSFER'&&<label>Destination<select required value={editor.destinationLocation} onChange={e=>setEditor({...editor,destinationLocation:e.target.value})}><option value="">Select</option>{locations.filter(l=>l.locationId!==editor.account?.locationId).map(l=><option key={l.locationId}>{l.locationId}</option>)}</select></label>}
 <label>{editor.action==='COUNT'?'Observed quantity':'Quantity'} ({editor.item?.uom??editor.account?.uom??'UOM'})<input required inputMode="decimal" pattern="(0|[1-9][0-9]*)(\.[0-9]{1,6})?" value={editor.quantity} onChange={e=>setEditor({...editor,quantity:e.target.value})}/></label>
 {editor.action==='COUNT'&&<><p>Saving a count records the actual observation and reference balance. It does not post an adjustment. Reconcile from operation history.</p>{editor.account?.serial&&<p>Count this exact serial only: 0 if absent or 1 if physically present. Reconciliation marks a missing registered unit or restores the same missing identity. Do not use counts to create new serial numbers or move stock from another location.</p>}</>}
 <div className={s.actions}><button type="submit" className={s.primary} disabled={!canMutate||editor.action==='OPENING'&&!editor.item}>Save {editor.action==='COUNT'?'observation':'operation'}</button><button type="button" onClick={()=>setEditor(null)} disabled={busy}>Cancel</button></div>
 </form></section>}
 </>}
 </div></WorkspaceShell>;
}
