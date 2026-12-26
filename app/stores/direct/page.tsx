'use client';
import {ActionDialog,ActionStatus,Confirmation,useListPosition} from '../../action-dialog';
import {scheduleSessionExpiry} from '../../session-expiry';
import SummaryCards,{SummaryHeader} from '../../summary-cards';
import ItemFinder from './item-finder';
import SavedCountSearch from './saved-count-search';
import {transferDestinations,transferSnapshot,shelfReceipt,readDestination,nextDestinationCursor} from '../../../lib/hft/stores/balance-navigation';
import {Suspense,useEffect,useState,useRef} from 'react';
import {useSearchParams} from 'next/navigation';
import {normalizeStoresView,storesTab} from '../../../lib/hft/stores/direct-workspace-navigation';
import {WorkspaceShell,accountNavigation} from '../../workspace-shell';
import {loadProductContext,type ProductContext} from '../../product-session';
import {parseQuantity,formatSignedQuantity} from '../../../lib/hft/domain/quantity';
import s from '../../administration.module.css';
import {EmptyRows,StatePill,type ListState} from '../../operational-ui';
import ReceivingWorkspace from './receiving-workspace';
import InventoryActions from '../inventory-actions';
import CustodyWorkspace from './custody-workspace';
import IssueWorkspace from './issue-workspace';
import EmployeeRecipientPicker from './employee-recipient-picker';
import InventorySourceReconciliation from './inventory-source-reconciliation';
import MovementPhoto from './movement-photo';
import MovementEvidenceFields,{newMovementDetails} from './movement-evidence-fields';
import MasterWorkbook from '../../masters/direct/master-workbook';
import {downloadWorkbook} from '../../masters/direct/workbook-download';
import WarehouseReport from './warehouse-report';
import InventoryAgingReport from './inventory-aging-report';
import StockReplayReport from './stock-replay-report';
import MovementReport from './movement-report';
type Scope={legalEntityId:string;siteId:string;warehouseId:string;roles:string[]};
type Account={accountId:string;code:string;description:string|null;productVersion:string;uom:string;tracking:string;locationId:string;batch:string;serial:string;bucket:string;condition:string;custodianEmployeeId:string;custodianHomeEntity:string|null;quantityMicro:string;reservedMicro:string;accountVersion:string;serialState:string|null;serialWarehouseId:string|null;serialRegistryVersion:string|null};
type Item={code:string;description:string|null;productVersion:string;uom:string;tracking:string};
type Location={locationId:string;parentId:string|null};
type Supplier={code:string;name:string};
type Recipient={code:string;name:string;homeEntity:string};
type Operation={requestId:string;action:string;actor:string;operatorId?:string;recordedAt:string;result:Record<string,unknown>};
type Pending={requestId:string;hostEntity:string;hostSite:string;hostWarehouse:string};
type Editor={namedRecipient?:string;action:'OPENING'|'TRANSFER'|'WAREHOUSE_TRANSFER'|'COUNT'|'ISSUE';account?:Account;item?:Item;locationId:string;destinationLocation:string;quantity:string;batch:string;serial:string;destinationScope:string;employeeId:string;recipientHomeEntity:string;purpose:string;workOrderId:string;physicalConfirmed:boolean;countEvidence?:string};
const blank:Editor={action:'OPENING',locationId:'',destinationLocation:'',quantity:'',batch:'',serial:'',destinationScope:'',employeeId:'',recipientHomeEntity:'',purpose:'',workOrderId:'',physicalConfirmed:false};
const scopeKey=(x:Pick<Scope,'legalEntityId'|'siteId'|'warehouseId'>)=>JSON.stringify([x.legalEntityId,x.siteId,x.warehouseId]);
const itemKey=(x:Item)=>JSON.stringify([x.code,x.productVersion]);
function amount(x:unknown){try{return typeof x==='string'?formatSignedQuantity(BigInt(x)):'—';}catch{return '—';}}
const messageFor:Record<string,string>={HF135_NAME_EXISTS:'This name is already recorded. Refresh and select the existing recipient. For namesakes, confirm identity with the owner.',HF159_MOVEMENT_EVIDENCE_DENIED:'Check the actual movement date, reference and remarks.',HF159_QR_MOVEMENT_MISMATCH:'The registered QR does not match the selected item, tracking identity or warehouse, or was revoked.',HF159_PHOTO_DENIED:'Choose a valid smaller photograph.',HF133_SESSION_REQUIRED:'Sign in again.',HF133_ACCESS_DENIED:'Your role or warehouse does not permit this action.',HF133_REVISION_OR_DUPLICATE:'The account changed or this operation already exists. Reload before saving.',HF133_OPENING_CLOSED:'Opening admission is closed for this item in this warehouse because it already has operational stock history. Use verified count reconciliation for existing stock.',HF133_INSUFFICIENT_AVAILABLE:'Insufficient unreserved stock.',HF133_ITEM_UOM_VERSION_TRACKING_DENIED:'Check the active item version, exact UOM, batch or serial.',HF133_LEAF_REQUIRED:'Choose a storage position, not a rack or area parent.',HF133_LOCATION_DENIED:'The location or an ancestor is inactive or missing.',HF133_QUANTITY_OR_HOLD_DENIED:'Check the positive quantity and active stock holds.',HF137_SERIAL_COUNT_CONFLICT:'Serial is registered in another position, condition or custody. No adjustment was posted. Check the physical identity and registry.',HF137_SERIAL_NOT_REGISTERED:'This serial is not registered against the item version. Use genuine opening stock or receiving to admit a new identity.',HF133_COUNT_REFERENCE_DENIED:'The count is missing or has already been reconciled.',HF133_IDENTICAL_LOCATION_DENIED:'Select a different destination.',HF133_SERIAL_STATE_DENIED:'The serial is not available in this warehouse.',HF134_INVOICE_INPUT_DENIED:'Check the supplier, actual invoice details and ordered quantity.',HF134_RECEIPT_INPUT_DENIED:'Check delivery reference and QC observations.',HF134_RECEIPT_CEILING:'Delivery and accepted quantities must be within the outstanding invoice line.',HF135_RETURN_CEILING:'Return quantity exceeds this original issue’s outstanding custody.',HF135_RETURN_INPUT_DENIED:'Check return quantity, condition and inspection note.',HF135_ISSUE_INPUT_DENIED:'Check employee, purpose and quantity.',HF135_SERIAL_ISSUE_DENIED:'Serial is not available for issue.',HF135_SERIAL_RETURN_DENIED:'Serial is not in the original employee custody.',HF136_SERIAL_TRANSFER_DENIED:'Serial is not available in the source warehouse.',HF136_DESTINATION_SCOPE_DENIED:'You need transfer permission in both the source and destination warehouses.',HF133_INPUT_DENIED:'Check the selected item and quantity fields.',HF133_COMMIT_UNCONFIRMED_NO_RETRY:'The original result needs confirmation. Do not resubmit.'};
class Failure extends Error{constructor(readonly status:number,readonly code:string){super(status===401?'Sign in with your registered email. Your session is missing or expired.':status===403?'Warehouse access denied. Check your assignment.':messageFor[code]??'Inventory service unavailable.');}}
async function post(body:unknown,signal?:AbortSignal){
 const r=await fetch('/api/hft/phase1-inventory',{method:'POST',credentials:'same-origin',cache:'no-store',headers:{'Content-Type':'application/json'},body:JSON.stringify(body),signal});const v=await r.json();
 if(!r.ok)throw new Failure(r.status,String(v.code));return v;
}
function ShelfDestination({operation,scope,disabled,openBalance}:{operation:Operation;scope:Scope;disabled:boolean;openBalance:(code:string,location:string,cursors:string[],accountId:string)=>void}){
 const [page,setPage]=useState<string[]|null>(null);
 const receipt=shelfReceipt(operation.action,operation.result);
 const [status,setStatus]=useState(''),[loading,setLoading]=useState(false);
 const active=useRef<AbortController|null>(null);
 useEffect(()=>()=>active.current?.abort(),[]);
 if(!receipt)return null;
 return <div><small>{receipt.from} → {receipt.to} · At posting: {amount(receipt.toQty)} {receipt.uom}</small><br/>
  <button type="button" disabled={disabled||loading} onClick={async()=>{
   active.current?.abort();
   const c=new AbortController();active.current=c;setPage(null);setLoading(true);setStatus('Checking…');
   try{
    const stock=await readDestination(receipt,{hostEntity:scope.legalEntityId,hostSite:scope.siteId,hostWarehouse:scope.warehouseId},post,c.signal);
    if(c.signal.aborted)return;
    setPage(stock.cursors);
    setStatus(['Current stock at '+receipt.to+': '+amount(stock.quantity)+' '+receipt.uom,stock.batch&&'Batch '+stock.batch,stock.serial&&'Serial '+stock.serial].filter(Boolean).join(' · '));
   }catch{if(!c.signal.aborted)setStatus('Destination stock could not be verified. Check Location balances. Do not repeat the transfer.');}
   finally{if(!c.signal.aborted)setLoading(false);}
  }}>Check destination stock</button>
  <div role="status">{status}</div>
  {page&&<button type="button" disabled={disabled||loading} onClick={()=>openBalance(receipt.code,receipt.to,page,receipt.accountId)}>Open destination balance</button>}</div>;
}
export default function DirectInventory(){
 return <Suspense fallback={<WorkspaceShell title="Inventory & Stores" section="Operations / Inventory" description="Loading your assigned workspace" active="/stores/direct" links={[]} session={null}><p role="status">Loading inventory workspace…</p></WorkspaceShell>}><DirectInventoryWorkspace/></Suspense>;
}
function freeStock(a:Account,warehouse:string){
 if(a.bucket!=='AVAILABLE'||a.condition!=='GOOD'||a.custodianEmployeeId||!warehouse||a.serial&&(a.serialState!=='AVAILABLE'||a.serialWarehouseId!==warehouse))return 0n;
 try{const q=BigInt(a.quantityMicro)-BigInt(a.reservedMicro);return q>0n?q:0n;}catch{return 0n;}
}
function DirectInventoryWorkspace(){
 const searchParams=useSearchParams(),view=normalizeStoresView(searchParams.get('view'));const requestedScope=searchParams.get('scope')??'';const requestedItem=searchParams.get('item')??'';const initialItem=/^[A-Za-z0-9][A-Za-z0-9._:-]{1,127}$/.test(requestedItem)?requestedItem:'';const startInward=searchParams.get('start')==='inward';const queueQC=view==='invoices'&&!startInward&&searchParams.get('queue')==='qc';const rawQr=searchParams.get('qr')??'';const initialQr=/^HFTQ2-[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/.test(rawQr)?rawQr:'';const openingFromRegister=searchParams.get('admit')==='opening'&&!!initialItem;
 const [lastMovement,setLastMovement]=useState('');
 const [lastTransfer,setLastTransfer]=useState<{scopeKey:string;code:string;location:string}|null>(null);
 const [destinationId,setDestinationId]=useState('');
 function showBalances(item:string,location='',page:string[]=[],accountId=''){
  const term=item.slice(0,80);
  setQuery(term);setSearch(term);setLocationFilter(location);setDestinationId(accountId);setCursors(page);setTab('BALANCES');setRefresh(n=>n+1);
 }
 const [accessRetry,retryAccess]=useState(0);
 const [ctx,setCtx]=useState<ProductContext|null>(null),[scopes,setScopes]=useState<Scope[]>([]),[selected,setSelected]=useState('');
 const [tab,setTab]=useState<'BALANCES'|'HISTORY'|'INVOICES'|'CUSTODY'|'SOURCE'|'ISSUE'>(storesTab(view)),[query,setQuery]=useState(''),[search,setSearch]=useState(''),[locationFilter,setLocationFilter]=useState(''),[cursors,setCursors]=useState<string[]>([]),[more,setMore]=useState(false),[refresh,setRefresh]=useState(0);
 const [manualLaunch,setManualLaunch]=useState<{kind:'inward'|'outward';id:number}|null>(null);
 const [listState,setListState]=useState<ListState>('loading');
 const [accounts,setAccounts]=useState<Account[]>([]),[history,setHistory]=useState<Operation[]>([]),[items,setItems]=useState<Item[]>([]),[locations,setLocations]=useState<Location[]>([]),[suppliers,setSuppliers]=useState<Supplier[]>([]),[recipients,setRecipients]=useState<Recipient[]>([]),[destinationLocations,setDestinationLocations]=useState<Location[]>([]),[catalogFilter,setCatalogFilter]=useState(''),[catalogSearch,setCatalogSearch]=useState(initialItem.slice(0,80));
 const [editor,setEditor]=useState<Editor|null>(null),[openingImport,setOpeningImport]=useState(false),[importRunning,setImportRunning]=useState(false),[busy,setBusy]=useState(false),[pending,setPending]=useState<Pending|null>(null),[message,setMessage]=useState('Checking authorized inventory access…');
 const [quickEvidence,setQuickEvidence]=useState(()=>newMovementDetails()),[quickPhotoBusy,setQuickPhotoBusy]=useState(false);
 const lock=useRef(false),work=useRef<AbortController|null>(null),openingLinkApplied=useRef(''),openingItemApplied=useRef('');
 const scope=scopes.find(x=>scopeKey(x)===selected),canManage=!!scope&&scope.roles.some(r=>['OWNER_ADMIN','STORES_IN_CHARGE'].includes(r)),canCount=!!scope&&scope.roles.some(r=>['OWNER_ADMIN','STORES_IN_CHARGE','STORES_OPERATOR','STORES_CHECKER','INVENTORY_AUDITOR'].includes(r));
 const finder=!!ctx?.phase1DirectEnabled&&!!scope&&(canManage||!!ctx.sharedScopes?.some(x=>scopeKey(x)===selected));
 const canIssue=!!scope&&scope.roles.some(r=>['OWNER_ADMIN','STORES_IN_CHARGE','STORES_OPERATOR'].includes(r));
 const transferTargets=transferDestinations(scopes,scope);
 const after=cursors[cursors.length-1]??'';
 function setAfter(cursor:string){setDestinationId('');setCursors(previous=>cursor?[...previous,cursor]:previous.length?[]:previous);}
 const custodyNames=new Map(recipients.map(r=>[JSON.stringify([r.homeEntity,r.code]),r.name+' ('+r.code+')'] as const));
 const destinationScope=transferTargets.find(x=>scopeKey(x)===editor?.destinationScope);
 const destinationScopeKey=editor?.action==='WAREHOUSE_TRANSFER'?editor.destinationScope:'';
 const params=scope?{hostEntity:scope.legalEntityId,hostSite:scope.siteId,hostWarehouse:scope.warehouseId}:null;
 useEffect(()=>{const c=new AbortController();try{const raw=sessionStorage.getItem('hf133.pending');if(raw)setPending(JSON.parse(raw));}catch{setMessage('Reconciliation storage unavailable.');}
  (async()=>{const a=await loadProductContext(c.signal,true);if(!a)throw Error('Sign in with your registered email. Your session is missing or expired.');if(!a.phase1InventoryEnabled)throw Error('Inventory access is not enabled. Check your assignment.');
   const v=await post({action:'CONTEXT'},c.signal);if(v.state!=='CONTEXT_VERIFIED'||!Array.isArray(v.scopes)||!v.scopes.length)throw Error('No active inventory scope.');
   if(c.signal.aborted)return;setCtx(a);setScopes(v.scopes);const chosen=requestedScope?v.scopes.find((x:Scope)=>scopeKey(x)===requestedScope):v.scopes[0];if(!chosen){setSelected('');throw Error('Requested warehouse is not authorized. Return to Inventory and select an authorized warehouse.');}setSelected(scopeKey(chosen));setMessage('Warehouse '+chosen.warehouseId+' selected.');
  })().catch(e=>{if(!c.signal.aborted)setMessage(e.message);});return()=>{c.abort();work.current?.abort();};
 },[requestedScope,accessRetry]);
 useEffect(()=>{if(!ctx)return;return scheduleSessionExpiry(ctx.expiresAt,()=>{work.current?.abort();setCtx(null);setLastMovement('');setScopes([]);setAccounts([]);setHistory([]);setEditor(null);setMessage('Session expired. Sign in again.');});},[ctx]);
 useEffect(()=>{const sc=scopes.find(x=>scopeKey(x)===selected);if(!sc)return;const c=new AbortController();setItems([]);setLocations([]);setSuppliers([]);setRecipients([]);
  post({action:'CATALOG',hostEntity:sc.legalEntityId,hostSite:sc.siteId,hostWarehouse:sc.warehouseId,query:catalogSearch},c.signal).then(v=>{if(c.signal.aborted)return;if(v.state!=='CATALOG_VERIFIED'||!Array.isArray(v.items)||!Array.isArray(v.locations)||!Array.isArray(v.suppliers)||!Array.isArray(v.recipients))throw Error('Master data could not be verified.');setItems(v.items.slice(0,100));setLocations(v.locations.slice(0,1000));setSuppliers(v.suppliers.slice(0,1000));setRecipients(v.recipients.slice(0,1000));}).catch(e=>{if(!c.signal.aborted)setMessage(e.message);});return()=>c.abort();
 },[selected,scopes,catalogSearch,refresh]);
 useEffect(()=>{const sc=scopes.find(x=>scopeKey(x)===selected);if(!sc||tab==='INVOICES'||tab==='CUSTODY'||tab==='SOURCE'||tab==='ISSUE')return;const c=new AbortController();setAccounts([]);setHistory([]);setMore(false);setListState('loading');
  post({action:tab,hostEntity:sc.legalEntityId,hostSite:sc.siteId,hostWarehouse:sc.warehouseId,query:search,after,...(tab==='BALANCES'?{locationId:locationFilter}:{})},c.signal).then(v=>{
   if(c.signal.aborted)return;if(v.state!==(tab==='BALANCES'?'BALANCES_VERIFIED':'HISTORY_VERIFIED')||!Array.isArray(v.rows)||v.rows.length>101)throw Error('Inventory readback unavailable.');
   if(tab==='BALANCES'){
    const next=nextDestinationCursor(v.rows,destinationId,cursors);
    if(next){setCursors([...cursors,next]);return;}
    setAccounts(v.rows.slice(0,100));
   }else setHistory(v.rows.slice(0,100));
   setMore(v.rows.length>100);setListState('ready');
   setMessage(tab==='BALANCES'&&destinationId&&!v.rows.slice(0,100).some((a:Account)=>a.accountId===destinationId)
    ?'Transfer destination not located. Check Operation history before taking any action. Do not repeat the transfer.'
    :v.rows.length?'Records loaded.':'No matching records.');
  }).catch(e=>{if(!c.signal.aborted){setAccounts([]);setHistory([]);setListState('error');setMessage(e.message);}});return()=>c.abort();
 },[selected,scopes,tab,search,locationFilter,after,refresh,destinationId,cursors]);
 useEffect(()=>{setDestinationLocations([]);if(!destinationScopeKey)return;const target=scopes.find(x=>scopeKey(x)===destinationScopeKey);if(!target)return;const c=new AbortController();
  post({action:'CATALOG',hostEntity:target.legalEntityId,hostSite:target.siteId,hostWarehouse:target.warehouseId,query:''},c.signal).then(v=>{if(c.signal.aborted)return;if(v.state!=='CATALOG_VERIFIED'||!Array.isArray(v.locations))throw Error('Destination storage positions unavailable.');setDestinationLocations(v.locations.slice(0,1000));}).catch(e=>{if(!c.signal.aborted)setMessage(e.message);});return()=>c.abort();
 },[destinationScopeKey,scopes,refresh]);
 async function write(action:string,code:string,fields:Record<string,string>,requestId=crypto.randomUUID(),deferRefresh=false){
  if(!params||pending||lock.current)return false;
  const original={...params,requestId};
  try{sessionStorage.setItem('hf133.pending',JSON.stringify(original));}catch{setMessage('Cannot safely track this operation. Nothing submitted.');return false;}
  setPending(original);lock.current=true;setBusy(true);const c=new AbortController();work.current=c;
  try{const v=await post({...params,kind:'INVENTORY',action,code,requestId,...fields},c.signal);if(c.signal.aborted)return false;
   if(v.state!=='COMMITTED'||v.durable!==true||v.requestId!==requestId)throw Error('The saved result needs confirmation.');
   sessionStorage.removeItem('hf133.pending');setPending(null);if(!deferRefresh){if(action==='TRANSFER'){
    showBalances(code,fields.destinationLocation,[],shelfReceipt(action,v)?.accountId);
   }else if(editor?.account)rememberPosition();else setAfter('');if(action==='ISSUE'&&tab==='ISSUE'){setManualLaunch(null);setTab('BALANCES');}setEditor(null);if(action!=='TRANSFER')setRefresh(x=>x+1);}
   if(!deferRefresh&&['RECEIVE','ISSUE','RETURN','TRANSFER','WAREHOUSE_TRANSFER'].includes(action)){
    const verb=action==='RECEIVE'?(v.stockChanged?'QC accepted':'QC rejected, no stock added'):action==='ISSUE'?'Issued':action==='RETURN'?'Returned · '+fields.condition:'Transferred to '+[fields.destinationWarehouseId,fields.destinationLocation].filter(Boolean).join(' / ');
    const transfer=action==='TRANSFER'||action==='WAREHOUSE_TRANSFER';
    const snapshot=transfer?transferSnapshot(v.movements,fields.sourceAccountId,fields.destinationLocation):null;
    setLastTransfer(transfer?{scopeKey:action==='WAREHOUSE_TRANSFER'&&destinationScope?scopeKey(destinationScope):selected,code,location:fields.destinationLocation}:null);
    const receipt=snapshot?'At posting: '+snapshot.from+' → '+amount(snapshot.fromQty)+' '+fields.uom+' / '+snapshot.to+' → '+amount(snapshot.toQty)+' '+fields.uom:'';
    setLastMovement([verb,code,fields.quantity+' '+fields.uom,receipt,action==='RECEIVE'?'Delivered '+fields.deliveredQuantity+' '+fields.uom:'',requestId].filter(Boolean).join(' · '));
   }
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
 const moving=editor?.account&&['ISSUE','TRANSFER','WAREHOUSE_TRANSFER'].includes(editor.action)?editor.account:null;
 const limit=moving?freeStock(moving,scope?.warehouseId??''):0n;
 let requested=0n;
 if(moving&&editor?.quantity){try{requested=parseQuantity(editor.quantity);}catch{/* show validation below */}}
 const invalidMove=!!moving&&(requested<=0n||requested>limit||!!moving.serial&&requested!==1000000n);
 function submit(){
  if(invalidMove)return;
  if(!editor||(editor.action==='OPENING'||editor.action==='COUNT'&&!editor.account)&&!editor.physicalConfirmed||editor.action==='ISSUE'&&(quickPhotoBusy||!quickEvidence.date))return;
  if(editor.action==='OPENING'&&editor.item){void write('OPENING',editor.item.code,{productVersion:editor.item.productVersion,uom:editor.item.uom,quantity:editor.quantity,locationId:editor.locationId,batch:editor.batch,serial:editor.serial});}
  else if(editor.action==='COUNT'&&!editor.account&&editor.item?.tracking==='BATCH'&&editor.countEvidence?.trim()){void write('COUNT',editor.item.code,{productVersion:editor.item.productVersion,uom:editor.item.uom,locationId:editor.locationId,batch:editor.batch,quantity:editor.quantity,countEvidence:editor.countEvidence.trim()});}
  else if(editor.action==='WAREHOUSE_TRANSFER'&&editor.account){if(!destinationScope||!destinationLocations.some(x=>x.locationId===editor.destinationLocation))return;const a=editor.account;void write(editor.action,a.code,{sourceAccountId:a.accountId,expectedVersion:a.accountVersion,uom:a.uom,quantity:editor.quantity,destinationLocation:editor.destinationLocation,destinationSiteId:destinationScope.siteId,destinationWarehouseId:destinationScope.warehouseId});}
  else if(editor.account){const a=editor.account;void write(editor.action,a.code,{sourceAccountId:a.accountId,expectedVersion:a.accountVersion,uom:a.uom,quantity:editor.quantity,...(editor.action==='TRANSFER'?{destinationLocation:editor.destinationLocation}:editor.action==='ISSUE'?{...(editor.namedRecipient!==undefined?{recipientName:editor.namedRecipient.trim()}:{employeeId:editor.employeeId,recipientHomeEntity:editor.recipientHomeEntity}),purpose:editor.purpose,workOrderId:editor.workOrderId,movementDetails:JSON.stringify({...quickEvidence,reference:quickEvidence.reference||editor.workOrderId.trim()})}:{})});}
 }
 useEffect(()=>{setManualLaunch(null);setTab(storesTab(view));setAfter('');setEditor(null);setOpeningImport(false);if(view==='issue'||view==='invoices'||openingFromRegister)setCatalogSearch(initialItem.slice(0,80));},[view,initialItem,initialQr,startInward,requestedScope,openingFromRegister]);
 useEffect(()=>{if(!openingFromRegister||!canManage||!requestedScope||selected!==requestedScope||openingLinkApplied.current===requestedScope+':'+initialItem)return;openingLinkApplied.current=requestedScope+':'+initialItem;setTab('BALANCES');setCatalogSearch(initialItem.slice(0,80));setCatalogFilter(initialItem.slice(0,80));setEditor({...blank});setMessage('Review the verified current physical quantity, good condition, exact location and tracking before admitting opening stock.');},[openingFromRegister,canManage,requestedScope,selected,initialItem]);
 const canMutate=!!ctx&&!busy&&!pending&&!importRunning;
 const owner=!!ctx?.registrationWarehouses.length;
 const disable=busy||!!pending||importRunning;
 const editorOpen=!!editor,absentCount=editor?.action==='COUNT'&&!editor.account;
 useEffect(()=>{if(!openingFromRegister||!editorOpen||!requestedScope||selected!==requestedScope||openingItemApplied.current===requestedScope+':'+initialItem)return;const matches=items.filter(x=>x.code===initialItem);if(matches.length===1){openingItemApplied.current=requestedScope+':'+initialItem;setEditor(old=>old?.action==='OPENING'&&!old.item?{...old,item:matches[0]}:old);}},[openingFromRegister,editorOpen,requestedScope,selected,initialItem,items]);
 const rememberPosition=useListPosition(listState);
 return <WorkspaceShell session={ctx} title="Inventory & Stores" section="Operations / Inventory" description="Opening stock, receipts, issues, returns, transfers and counts." active={tab==='ISSUE'?'/stores/issue':tab==='INVOICES'?(queueQC?'/stores/grn':'/stores/receiving'):tab==='HISTORY'?'/stores/inventory':view==='count'&&tab==='BALANCES'?'/stores/count':'/stores/direct'} links={[...accountNavigation(owner,ctx?.masterReadEnabled===true,owner,owner,ctx?.qrMediaEnabled===true,ctx?.grnWorkflowAvailable===true,ctx?.stockReadEnabled===true,ctx?.employeeCountEnabled===true),{label:'Employee & master administration',href:'/masters/direct',icon:'people'},{label:'Inventory operations',href:'/stores/direct',icon:'warehouse'}]}>
 <ActionStatus.Provider value={{busy,message}}><SummaryHeader>
 {ctx&&scope&&(tab==='BALANCES'||tab==='HISTORY')&&listState==='ready'&&<SummaryCards label="Current inventory page summary" cards={tab==='BALANCES'?[
  {label:'Stock accounts on page',value:accounts.length,note:more?'More matching records available':'Current filtered page'},
  {label:'Distinct item codes on page',value:new Set(accounts.map(a=>a.code)).size},
  {label:'Available codes on page',value:new Set(accounts.filter(a=>freeStock(a,scope.warehouseId)>0n).map(a=>a.code)).size,note:'Good stock after reservations'},
  {label:'Serial identities on page',value:new Set(accounts.filter(a=>a.serial).map(a=>a.serial)).size},
  {label:'Locations on page',value:new Set(accounts.map(a=>a.locationId)).size}
 ]:[{label:'Operations on page',value:history.length,note:more?'More matching records available':'Current filtered page'},
  {label:'Opening on page',value:history.filter(h=>h.action==='OPENING').length},
  {label:'Inward on page',value:history.filter(h=>h.action==='RECEIVE').length},
  {label:'Outward on page',value:history.filter(h=>h.action==='ISSUE').length}]}/>}
 <div className={s.stack}>
 {view==='count'&&tab==='BALANCES'&&<p className={s.notice}>Physical count: select an existing balance and use Count. For first-time inventory, admit opening stock before routine movements.</p>}
 <div className={s.notice} role="status" aria-live="polite" aria-busy={busy||((tab==='BALANCES'||tab==='HISTORY')&&listState==='loading')}>{busy?'Saving or confirming the original operation…':message}</div>
 {!ctx&&message!=='Checking dispatch preparation access…'&&message!=='Checking authorized inventory access…'&&<div className={s.actions}>
 <button type="button" onClick={()=>retryAccess(n=>n+1)}>Retry access check</button>
 <a href="/employee/account">Check employee access</a>
 {message.includes('Sign in')&&<a href="/api/hft/live-masters/auth/start?return=employee">Sign in with Google</a>}</div>}
 {lastMovement&&<Confirmation key={lastMovement}>{lastMovement}</Confirmation>}
 {lastMovement&&<section className={s.notice} aria-label="Last confirmed movement"><strong>{lastMovement}</strong>
 {lastTransfer&&ctx&&scope&&canManage&&<>{lastTransfer.scopeKey===selected?
  <button type="button" disabled={disable} onClick={()=>showBalances(lastTransfer.code)}>View item across all positions</button>:
  transferTargets.some(t=>scopeKey(t)===lastTransfer.scopeKey)&&<button type="button" disabled={disable} onClick={()=>{setSelected(lastTransfer.scopeKey);showBalances(lastTransfer.code,lastTransfer.location);}}>View destination warehouse</button>}</>}
 <button type="button" onClick={()=>setLastMovement('')}>Dismiss</button></section>}
 {pending&&<section className="panel"><h2>Original operation</h2><p>{pending.requestId}</p><button type="button" disabled={busy} onClick={()=>void reconcileOriginal()}>Confirm original result</button></section>}
 {ctx&&scope&&<>
 <section className="panel"><div className={s.workspaceToolbar}><div><h2>Warehouse operations</h2><p>{scope.roles.map(x=>x.replaceAll('_',' ')).join(', ')}</p></div><label className={s.scopeField}>Operational scope<select value={selected} disabled={disable} onChange={e=>{setSelected(e.target.value);setLastMovement('');setMessage('');setAfter('');setEditor(null);setOpeningImport(false);setLocationFilter('');}}>{scopes.map(x=><option key={scopeKey(x)} value={scopeKey(x)}>{x.legalEntityId} / {x.siteId} / {x.warehouseId}</option>)}</select></label></div>
 <InventoryActions onInward={()=>{setEditor(null);setOpeningImport(false);setAfter('');setCatalogSearch('');setCatalogFilter('');setManualLaunch(x=>({kind:'inward',id:(x?.id??0)+1}));setTab('INVOICES');}} onOutward={()=>{setEditor(null);setOpeningImport(false);setAfter('');setCatalogSearch('');setCatalogFilter('');setManualLaunch(x=>({kind:'outward',id:(x?.id??0)+1}));setTab('ISSUE');}} inward={scope.roles.some(r=>['OWNER_ADMIN','STORES_IN_CHARGE','STORES_OPERATOR','PROCUREMENT'].includes(r))?scope:null} outward={canIssue?scope:null} mis={canManage&&ctx.phase1DirectEnabled?scope:null} disabled={disable||quickPhotoBusy}/>
 <div className={s.tabBar} role="group" aria-label="Inventory workspaces"><button type="button" disabled={importRunning} aria-pressed={tab==='BALANCES'} onClick={()=>{if(tab==='HISTORY')setLocationFilter('');setTab('BALANCES');setAfter('');}}>Location balances</button>{canIssue&&<button type="button" disabled={disable} aria-pressed={tab==='ISSUE'} onClick={()=>{setEditor(null);setOpeningImport(false);setAfter('');setCatalogSearch('');setTab('ISSUE');}}>Issue Material / SFG</button>}<button type="button" disabled={importRunning} aria-pressed={tab==='HISTORY'} onClick={()=>{setTab('HISTORY');setAfter('');}}>Operation history</button><button type="button" disabled={importRunning} aria-pressed={tab==='INVOICES'} onClick={()=>{setTab('INVOICES');setEditor(null);setAfter('');}}>Procurement / GRN &amp; QC</button><button type="button" disabled={importRunning} aria-pressed={tab==='CUSTODY'} onClick={()=>{setTab('CUSTODY');setEditor(null);setAfter('');}}>Employee custody / returns</button>{canManage&&<button type="button" disabled={importRunning||!!pending} aria-pressed={tab==='SOURCE'} onClick={()=>{setTab('SOURCE');setEditor(null);setOpeningImport(false);setAfter('');}}>Inventory register</button>}</div><div className={s.commandBar}>{canManage&&<button type="button" className={s.primary} disabled={!canMutate} onClick={()=>{setTab('BALANCES');setCatalogSearch('');setCatalogFilter('');setEditor({...blank});}}>Admit opening stock</button>}{canManage&&<button type="button" disabled={!canMutate} onClick={()=>{setTab('BALANCES');setOpeningImport(false);setCatalogSearch('');setCatalogFilter('');setEditor({...blank,action:'COUNT',countEvidence:''});}}>Count unrecorded batch/location</button>}{canManage&&<button type="button" disabled={!canMutate} onClick={()=>{setOpeningImport(x=>!x);setEditor(null);setTab('BALANCES');}}>Excel opening import</button>}</div>
 {openingImport&&canManage&&params&&<MasterWorkbook key={selected} kind="OPENING" scope={params} disabled={busy||!!pending} onRunning={setImportRunning} onCommitted={()=>{setAfter('');setRefresh(x=>x+1);}} save={async command=>{const {action,kind,code,requestId,hostEntity,hostSite,hostWarehouse,...fields}=command;if(kind!=='INVENTORY'||action!=='OPENING'||hostEntity!==params.hostEntity||hostSite!==params.hostSite||hostWarehouse!==params.hostWarehouse)return false;return write(action,code,fields,requestId,true);}}/>}
 {tab==='ISSUE'?canIssue?<ActionDialog title="Manual outward" close={()=>{setManualLaunch(null);setTab('BALANCES');}}><SummaryHeader><IssueWorkspace catalogSearch={catalogSearch} finder={finder} key={selected+':'+initialItem+':'+initialQr+':'+(manualLaunch?.kind==='outward'?manualLaunch.id:0)} initialItem={manualLaunch?.kind==='outward'?'':initialItem} initialQr={manualLaunch?.kind==='outward'?'':initialQr} scope={scope} items={items} recipients={recipients} refresh={refresh} disabled={!canMutate} onSearchItems={setCatalogSearch} write={write}/></SummaryHeader></ActionDialog>:<section className="panel"><h2>Issue Material / SFG</h2><p>This warehouse requires an authorized Stores issue role.</p></section>:tab==='SOURCE'?canManage?<InventorySourceReconciliation key={selected+':'+initialItem+':'+searchParams.get('recordType')} initialType={searchParams.get('recordType')??'ALL'} initialItem={initialItem} scope={scope}/>:<p>Inventory register requires Stores In-Charge or Owner Admin.</p>:tab==='INVOICES'?<ReceivingWorkspace initialQueue={queueQC&&manualLaunch?.kind!=='inward'} finder={finder} key={String(queueQC)+':'+selected+':'+initialItem+':'+initialQr+':'+startInward+':'+(manualLaunch?.kind==='inward'?manualLaunch.id:0)} initialItem={manualLaunch?.kind==='inward'?'':initialItem} initialQr={manualLaunch?.kind==='inward'?'':initialQr} startInward={manualLaunch?.kind==='inward'||startInward} scope={scope} items={items} locations={locations} suppliers={suppliers} refresh={refresh} disabled={!canMutate} write={write} onSearchItems={setCatalogSearch} onSupplierCreated={supplier=>setSuppliers(previous=>[...previous.filter(x=>x.code!==supplier.code),supplier].sort((a,b)=>a.code.localeCompare(b.code)))}/>:tab==='CUSTODY'?<CustodyWorkspace key={selected} scope={scope} refresh={refresh} disabled={!canMutate} write={write}/>:<>
 <form className={s.form+' '+s.searchRow} onSubmit={e=>{e.preventDefault();setSearch(query.trim());setAfter('');setRefresh(n=>n+1);}}><label>Item search<input placeholder="Search item code or description" value={query} maxLength={80} onChange={e=>setQuery(e.target.value)}/></label>{tab==='BALANCES'&&<label>Location<select value={locationFilter} onChange={e=>{setLocationFilter(e.target.value);setAfter('');}}><option value="">All positions</option>{locations.map(l=><option key={l.locationId}>{l.locationId}</option>)}</select></label>}<button>Search / refresh</button></form>
 {tab==='BALANCES'&&params&&<div className={s.actions}>
  {locationFilter&&<button type="button" disabled={disable} onClick={()=>showBalances(query.trim())}>Search all positions</button>}
  <WarehouseReport key={selected} scope={params} read={post} disabled={disable}/>
  <InventoryAgingReport key={selected+':aging'} scope={params} read={post} disabled={disable}/>
  <StockReplayReport key={selected+':replay'} scope={params} read={post} disabled={disable}/>
  {finder&&!editor&&<ItemFinder key={selected+':balances'} scope={scope} initial={query} disabled={disable} balances choose={i=>{setQuery(i.code);setSearch(i.code);setAfter('');setLocationFilter('');setRefresh(x=>x+1);}}/>}
 </div>}
 {tab==='HISTORY'&&params&&<div className={s.actions}><MovementReport key={selected} scope={params} read={post} disabled={disable}/></div>}
 {tab==='BALANCES'&&canManage&&<p aria-label="Transfer access"><strong>From {scope.warehouseId}</strong> · {transferTargets.length?
  <>Warehouse transfer destinations: {transferTargets.map(t=>t.siteId+' / '+t.warehouseId).join(', ')}</>:
  'Only shelf transfers are available. No other warehouse is authorized for this transfer.'}</p>}
 {tab==='BALANCES'&&canManage&&ctx.phase1DirectEnabled&&<SavedCountSearch key={selected} scope={scope} query={query} disabled={disable} choose={code=>showBalances(code)}/>}
 {tab==='BALANCES'?<div className={s.tableWrap}><table><thead><tr><th>Item name</th><th>Item code / version</th><th>Location</th><th>Batch / serial</th><th>Bucket / custodian</th><th>Quantity</th><th>Reserved</th><th>Free stock</th><th>Actions</th></tr></thead><tbody>{!accounts.length&&<EmptyRows columns={9} state={listState} title="No stock balances in this view" description="Check the selected warehouse and filters. Initial stock must be admitted against genuine active item identities."/>}{accounts.map(a=><tr key={a.accountId}><td className={s.itemName}>{a.description||'Name not recorded'}</td><td><span className={s.recordCode}>{a.code}</span> / {a.productVersion}</td><td>{a.locationId}{destinationId===a.accountId&&<><br/><mark>Transfer destination</mark></>}</td><td>{[a.batch,a.serial].filter(Boolean).join(' / ')||'—'}{a.serial&&a.serialState&&<><br/><small>Serial: {a.serialState} · {a.serialWarehouseId}</small></>}</td><td><StatePill active={a.bucket==='AVAILABLE'}>{a.bucket.replaceAll('_',' ')}</StatePill>{a.custodianEmployeeId?' · '+(custodyNames.get(JSON.stringify([a.custodianHomeEntity,a.custodianEmployeeId]))||a.custodianEmployeeId)+(a.custodianHomeEntity?' / '+a.custodianHomeEntity:''):''}</td><td className={s.quantity}>{amount(a.quantityMicro)} {a.uom}</td><td>{amount(a.reservedMicro)}</td><td className={s.quantity}>{amount(freeStock(a,scope.warehouseId).toString())} {a.uom}</td><td>{a.bucket==='AVAILABLE'&&<>{canManage&&<button type="button" disabled={!canMutate||freeStock(a,scope.warehouseId)===0n} onClick={()=>setEditor({...blank,action:'TRANSFER',account:a,quantity:a.serial?'1':''})}>Transfer</button>}{canManage&&transferTargets.length>0&&<button type="button" disabled={!canMutate||freeStock(a,scope.warehouseId)===0n} onClick={()=>setEditor({...blank,action:'WAREHOUSE_TRANSFER',account:a,quantity:a.serial?'1':''})}>Warehouse transfer</button>}{canCount&&<button type="button" disabled={!canMutate} onClick={()=>setEditor({...blank,action:'COUNT',account:a})}>Count</button>}{canIssue&&<button type="button" disabled={!canMutate||quickPhotoBusy||freeStock(a,scope.warehouseId)===0n} onClick={()=>{setQuickEvidence(newMovementDetails());setQuickPhotoBusy(false);setEditor({...blank,action:'ISSUE',account:a});}}>Issue</button>}</>}</td></tr>)}</tbody></table></div>:
 <div className={s.tableWrap}><table><thead><tr><th>Operation</th><th>Item</th><th>Quantity / variance</th><th>Recorded</th><th>Reference</th><th>Action</th></tr></thead><tbody>{!history.length&&<EmptyRows columns={6} state={listState} title="No recorded operations in this view" description="Completed inventory operations appear here after verified posting."/>}{history.map(h=><tr key={h.requestId}><td>{h.action.replaceAll('_',' ')}{typeof h.result.serialDisposition==='string'&&<><br/><small>{String(h.result.serialNumber??'')} · {h.result.serialDisposition}</small></>}{h.action==='WAREHOUSE_TRANSFER'&&<><br/><small>Destination: {String(h.result.destinationSiteId??'')} / {String(h.result.destinationWarehouseId??'')} / {String(h.result.destinationLocation??'')}</small></>}</td><td>{String(h.result.code??'')} / {String(h.result.productVersion??'')}</td><td>{amount(h.result.varianceMicro??h.result.quantityMicro)} {String(h.result.uom??'')}</td><td>{new Date(h.recordedAt).toLocaleString()}<br/><small>Operator: {h.operatorId??'Not recorded'}</small>{typeof h.result.movementDate==='string'&&<><br/><small>Movement: {h.result.movementDate}</small></>}</td><td><small>{h.requestId}</small>{typeof h.result.entryMethod==='string'&&<><br/>{h.result.entryMethod==='REGISTERED_QR'?'Registered QR':'Manual'}</>}{['ISSUE','RECEIVE'].includes(h.action)&&typeof h.result.entryMethod!=='string'&&<><br/><small>Entry method not recorded</small></>}{typeof h.result.reference==='string'&&h.result.reference&&<><br/>{h.result.reference}</>}{typeof h.result.remarks==='string'&&h.result.remarks&&<><br/><small>{h.result.remarks}</small></>}{typeof h.result.countEvidence==='string'&&<><br/><small>Count evidence: {h.result.countEvidence}</small></>}{typeof h.result.photoSha256==='string'&&<MovementPhoto scope={scope} requestId={h.requestId} digest={h.result.photoSha256}/>}</td><td>{h.action==='TRANSFER'&&<ShelfDestination key={selected+':'+h.requestId} scope={scope} operation={h} disabled={disable} openBalance={showBalances}/>}{canManage&&h.action==='COUNT'&&<button type="button" disabled={!canMutate} onClick={()=>{if(window.confirm('Reconcile this recorded count? Any later stock movement will invalidate the observation.'))void write('RECONCILE_COUNT',String(h.result.code),{countRequestId:h.requestId});}}>Reconcile count</button>}</td></tr>)}</tbody></table></div>}
 <p className={s.pageMeta}>{listState==='ready'?'Page '+(cursors.length+1)+' · Showing '+(tab==='BALANCES'?accounts.length:history.length)+' records on this page.':'Record list not yet verified.'} {more?'Additional matching records available.':''}</p>
 {tab==='BALANCES'&&accounts.length>0&&params&&<button type="button" disabled={disable} onClick={()=>downloadWorkbook('HFT-OS-balances-current-page',['company','site','warehouse','item_code','product_version','uom','location','batch','serial','bucket','condition','quantity','reserved','account_version'],accounts.map(a=>[params.hostEntity,params.hostSite,params.hostWarehouse,a.code,a.productVersion,a.uom,a.locationId,a.batch,a.serial,a.bucket,a.condition,amount(a.quantityMicro),amount(a.reservedMicro),a.accountVersion]))}>Export current balances page</button>}
 {after&&<button type="button" disabled={disable||listState==='loading'} onClick={()=>{setDestinationId('');setCursors(xs=>xs.slice(0,-1));}}>Previous page</button>}{more&&<button type="button" disabled={disable||listState!=='ready'} onClick={()=>setAfter(tab==='BALANCES'?accounts[accounts.length-1].accountId:history[history.length-1].requestId)}>Next page</button>}{after&&<button type="button" onClick={()=>setAfter('')}>First page</button>}
 </>}
 </section>
 {editor&&<ActionDialog id="inventory-operation-editor" title={editor.action==='OPENING'?'Opening stock':editor.action==='COUNT'?'Record physical count':editor.action==='ISSUE'?'Issue material':editor.action==='WAREHOUSE_TRANSFER'?'Inter-warehouse transfer':'Transfer stock'} close={()=>setEditor(null)} busy={busy} message={message}>
 {(editor.action==='OPENING'||absentCount)&&<><p>{absentCount?'Record verified good-condition batch stock at an exact position with no existing account. An empty reference account is created with the observation; no stock is available until an authorized reconciliation. Any later movement invalidates the observation.':'Enter physically observed, previously unposted stock. Opening admission remains available for untouched items. Once an item has operational movement history in this warehouse, reconcile its actual existing stock instead.'}</p><form className={s.form} onSubmit={e=>{e.preventDefault();setCatalogSearch(catalogFilter.trim());}}><label>Filter admitted item versions<input value={catalogFilter} maxLength={80} onChange={e=>setCatalogFilter(e.target.value)}/></label><button type="submit">Find item</button></form>
 {finder&&!absentCount&&<ItemFinder key={selected+':opening'} scope={scope} initial={catalogFilter} disabled={disable} choose={i=>{setCatalogFilter(i.code);setCatalogSearch(i.code);setEditor({...blank,item:i});}}/>}</>}
 <form className={s.form} onSubmit={e=>{e.preventDefault();submit();}}>
 {editor.action==='OPENING'||absentCount?<>
 <label>Item / actual version<select required value={editor.item?itemKey(editor.item):''} onChange={e=>setEditor({...editor,item:items.find(x=>itemKey(x)===e.target.value),batch:'',serial:''})}><option value="">Select an active version</option>{items.filter(i=>!absentCount||i.tracking==='BATCH').map(i=><option key={itemKey(i)} value={itemKey(i)}>{i.description||'Name not recorded'} — {i.code} / {i.productVersion}</option>)}</select></label>
 <label>Storage position<select required value={editor.locationId} onChange={e=>setEditor({...editor,locationId:e.target.value})}><option value="">Select</option>{locations.map(l=><option key={l.locationId}>{l.locationId}</option>)}</select></label>
 {(editor.item?.tracking==='BATCH'||editor.item?.tracking==='BATCH_SERIAL')&&<label>Batch<input required value={editor.batch} onChange={e=>setEditor({...editor,batch:e.target.value})}/></label>}
 {(editor.item?.tracking==='SERIAL'||editor.item?.tracking==='BATCH_SERIAL')&&<label>Serial<input required value={editor.serial} onChange={e=>setEditor({...editor,serial:e.target.value})}/></label>}
 </>:<p><strong>{editor.account?.description||'Name not recorded'}</strong> · {editor.account?.code} / {editor.account?.productVersion} · {editor.account?.locationId} · Recorded {amount(editor.account?.quantityMicro)} {editor.account?.uom}</p>}
 {moving&&<div className={s.notice} role="status">
 <strong>{moving.locationId} · {amount(limit.toString())} {moving.uom} free</strong>
 {moving.batch&&<span> · Batch {moving.batch}</span>}{moving.serial&&<span> · Serial {moving.serial}</span>}
 {editor.quantity&&<p>{invalidMove?(moving.serial?'Enter 1 for this serial.':'Enter a positive quantity within free stock.'):'Free after posting at source: '+amount((limit-requested).toString())+' '+moving.uom}</p>}
 </div>}
 {editor.action==='ISSUE'&&<>
 <button type="button" disabled={!canMutate||quickPhotoBusy} onClick={()=>{setQuickEvidence(old=>({...old,photoBase64:''}));setEditor({...editor,namedRecipient:editor.namedRecipient===undefined?'':undefined,employeeId:'',recipientHomeEntity:''});}}>{editor.namedRecipient===undefined?'Issue by name':'Existing recipient'}</button>
 {editor.namedRecipient!==undefined?<><label>Recipient full name<input required minLength={2} maxLength={100} disabled={!canMutate} value={editor.namedRecipient} onChange={e=>setEditor({...editor,namedRecipient:e.target.value})}/></label>
 <p>Posting deducts stock immediately. No employee code or login required for the recipient.</p>
 {recipients.filter(r=>r.name.trim().toLowerCase()===editor.namedRecipient?.trim().toLowerCase()).map(r=><button type="button" key={JSON.stringify([r.homeEntity,r.code])} disabled={!canMutate||quickPhotoBusy} onClick={()=>setEditor({...editor,namedRecipient:undefined,employeeId:r.code,recipientHomeEntity:r.homeEntity})}>Select {r.name} · {r.homeEntity} · {r.code}</button>)}</>:<EmployeeRecipientPicker scope={scope} recipients={recipients} disabled={!canMutate} value={editor.employeeId?JSON.stringify([editor.recipientHomeEntity,editor.employeeId]):''} onChange={value=>{const x=recipients.find(r=>JSON.stringify([r.homeEntity,r.code])===value);if(x?.code!==editor.employeeId||x?.homeEntity!==editor.recipientHomeEntity){setQuickEvidence(old=>({...old,photoBase64:""}));setQuickPhotoBusy(false);}setEditor({...editor,employeeId:x?.code??'',recipientHomeEntity:x?.homeEntity??''});}}/>}<label>Purpose<input required maxLength={240} value={editor.purpose} onChange={e=>setEditor({...editor,purpose:e.target.value})}/></label><label>Work order (optional)<input maxLength={128} value={editor.workOrderId} onChange={e=>setEditor({...editor,workOrderId:e.target.value})}/></label><MovementEvidenceFields key={(editor.account?.accountId??'quick-issue')+':'+editor.recipientHomeEntity+':'+editor.employeeId} value={quickEvidence} onChange={setQuickEvidence} disabled={!canMutate} onBusy={setQuickPhotoBusy}/></>}
 {(editor.action==='TRANSFER'||editor.action==='WAREHOUSE_TRANSFER')&&<div className={s.actions}>
  {transferTargets.length?<label>Transfer type<select disabled={!canMutate} value={editor.action} onChange={e=>setEditor({...editor,action:e.target.value==='WAREHOUSE_TRANSFER'?'WAREHOUSE_TRANSFER':'TRANSFER',destinationScope:'',destinationLocation:''})}>
   <option value="TRANSFER">Between shelves in {scope.warehouseId}</option>
   <option value="WAREHOUSE_TRANSFER">To another authorized warehouse</option>
  </select></label>:<p>Only shelf transfers are available. No other warehouse is authorized for this transfer.</p>}
 </div>}
 {editor.action==='WAREHOUSE_TRANSFER'&&<><p>Post only after the actual physical movement has completed at the destination. Both warehouse scopes must be authorized.</p><label>Destination warehouse<select required value={editor.destinationScope} onChange={e=>setEditor({...editor,destinationScope:e.target.value,destinationLocation:''})}><option value="">Select destination</option>{transferTargets.map(x=><option key={scopeKey(x)} value={scopeKey(x)}>{x.siteId} / {x.warehouseId}</option>)}</select></label><label>Destination position<select required value={editor.destinationLocation} onChange={e=>setEditor({...editor,destinationLocation:e.target.value})}><option value="">Select position</option>{destinationLocations.map(x=><option key={x.locationId}>{x.locationId}</option>)}</select></label></>}
 {editor.action==='TRANSFER'&&<label>Destination<select required value={editor.destinationLocation} onChange={e=>setEditor({...editor,destinationLocation:e.target.value})}><option value="">Select</option>{locations.filter(l=>l.locationId!==editor.account?.locationId).map(l=><option key={l.locationId}>{l.locationId}</option>)}</select></label>}
 <label>{editor.action==='COUNT'?'Observed quantity':'Quantity'} ({editor.item?.uom??editor.account?.uom??'UOM'})<input required inputMode="decimal" pattern="(0|[1-9][0-9]*)(\.[0-9]{1,6})?" value={editor.quantity} onChange={e=>setEditor({...editor,quantity:e.target.value})}/></label>
 {editor.action==='COUNT'&&<>{editor.account&&(editor.account.batch||editor.account.serial)&&<p>{[editor.account.batch&&'Batch '+editor.account.batch,editor.account.serial&&'Serial '+editor.account.serial].filter(Boolean).join(' · ')}</p>}<p>Saving a count records the actual observation and reference balance. It does not post an adjustment. Reconcile from operation history.</p>{editor.account?.serial&&<p>Count this exact serial only: 0 if absent or 1 if physically present. Reconciliation marks a missing registered unit or restores the same missing identity. Do not use counts to create new serial numbers or move stock from another location.</p>}</>}
 {absentCount&&<label>Count evidence / source reference<textarea required maxLength={500} value={editor.countEvidence??''} onChange={e=>setEditor({...editor,countEvidence:e.target.value})} placeholder="Physical count record or approved reconciliation reference"/></label>}
 {absentCount&&<label className={s.check}><input type="checkbox" required checked={editor.physicalConfirmed} onChange={e=>setEditor({...editor,physicalConfirmed:e.target.checked})}/>I verified this good-condition batch and position against physical stock and the prior record; it is not included in another balance.</label>}
 {editor.action==='OPENING'&&<label className={s.check}><input type="checkbox" required checked={editor.physicalConfirmed} onChange={e=>setEditor({...editor,physicalConfirmed:e.target.checked})}/>I have verified the actual unposted, good-condition quantity at cut-over, its storage position, UOM and tracking identity. Historical movements have been reconciled and will not be counted twice.</label>}
 <div className={s.actions}><button type="submit" className={s.primary} disabled={!canMutate||invalidMove||editor.action==='WAREHOUSE_TRANSFER'&&(!destinationScope||!destinationLocations.some(x=>x.locationId===editor.destinationLocation))||absentCount&&(!editor.item||editor.item.tracking!=='BATCH'||!editor.physicalConfirmed||!editor.countEvidence?.trim())||editor.action==='OPENING'&&(!editor.item||!editor.physicalConfirmed)||editor.action==='ISSUE'&&(quickPhotoBusy||!quickEvidence.date)}>{editor.action==='TRANSFER'||editor.action==='WAREHOUSE_TRANSFER'?'Post transfer':editor.action==='ISSUE'?'Post material issue':editor.action==='COUNT'?'Save observation':'Save operation'}</button><button type="button" onClick={()=>setEditor(null)} disabled={busy}>Cancel</button></div>
 </form></ActionDialog>}
 </>}
 </div></SummaryHeader></ActionStatus.Provider></WorkspaceShell>;
}
