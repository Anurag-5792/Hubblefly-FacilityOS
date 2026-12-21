'use client';
import {ActionDialog} from '../../action-dialog';
import {scheduleSessionExpiry} from '../../session-expiry';
import SummaryCards from '../../summary-cards';
import {challanCheck,type InvoiceLink,type IssuedChallan} from '../../../lib/hft/stores/challan';
import DispatchReport from './dispatch-report';
import WayPanel,{WayBadge,WaySummary,due} from './eway-panel';
import {istNow,linkedReference,linkCommand,eventCommand,wayStatus,type WayEvent,type LinkedWay,type WayReference} from '../../../lib/hft/stores/eway';
import {ChallanPrint,TaxInputs,DraftTotals,ChallanReview} from './challan';
import {InvoiceIntake,SourceFacts} from '../invoice-intake';
import intake from '../invoice-intake.module.css';
import {sourceCheck,type Reading,type Original} from '../../../lib/hft/stores/accounts-invoice';
import {hash} from '../../../lib/hft/stores/invoice-reader';
import css from './challan.module.css';
import {DispatchPrint} from './dispatch-print';
import {useEffect,useRef,useState} from 'react';
import {StockCompletion} from '../stock-completion';
import {humanQty,type PostedLine} from '../../../lib/hft/stores/completion';
import Link from 'next/link';
import {WorkspaceShell,accountNavigation} from '../../workspace-shell';
import {loadProductContext,type ProductContext} from '../../product-session';
import {documentFields,lineFields,emptyDispatchDocument,emptyDispatchLine,parseDispatchDocument,type DispatchDocument,type DispatchLine,type DraftField,type LineField} from '../../../lib/hft/stores/dispatch-document';
import {downloadWorkbook} from '../../masters/direct/workbook-download';
import s from '../../administration.module.css';
type Scope={legalEntityId:string;siteId:string;warehouseId:string};
type Item={code:string;description:string;productVersion:string;uom:string;tracking:string};
type Saved={code:string;record:{eway?:LinkedWay;ewayHistory?:LinkedWay[];source?:Omit<Original,'body'>&{requestId:string};revision:number;state:'DRAFT'|'DISPATCHED'|'LOCKED'|'CHALLAN_READY';invoice?:InvoiceLink;challanId?:string;stockChanged:boolean;challan?:IssuedChallan;releaseId?:string;releasedAt?:string;picks?:PostedLine[];externalEwayBillStatus:string;document:Omit<DispatchDocument,'lines'>&{lines:(DispatchLine&{itemName:string;tracking:string})[]}}};
type Pending={attachment?:boolean;requestId:string;hostEntity:string;hostSite:string;hostWarehouse:string;actorEntity?:string;actorEmployee?:string;command?:{code:string;expectedVersion:string;payload:string}};
type Change='LOCK_INVOICE'|'CREATE_CHALLAN';
const stage=(payload:string)=>{const t=JSON.parse(payload).transition;return t==='LOCK_INVOICE'?'LOCKED':t==='CREATE_CHALLAN'?'CHALLAN_READY':'DRAFT';};
const notes:Record<string,string>={
 HF176_EVENT_STALE:'This reference changed or was closed. Reopen the latest invoice.',
 HF176_EVENT_INPUT:'Check the type of update, dates and locked invoice details.',
 HF174_EWAY_INPUT:'Check the reference and timestamps.',
 HF174_EWAY_BINDING:'The invoice or revision differs. Close this window and refresh the register.',
 HF174_EWAY_TIME:'Check the issue and expiry times in IST.',
 HF174_EWAY_DUPLICATE:'The invoice or number already has a reference. Refresh and search by bill number.',
 HF169_SOURCE_INVALID:'Check the invoice file format and size.',
 HF169_SOURCE_MISMATCH:'Check the number, GSTIN, date and line count against the original invoice.',
 HF169_TOTAL_MISMATCH:'The total differs from the original. Check value, freight and tax.',
 HF169_SOURCE_DUPLICATE:'This file or IRN has already been recorded. Search for the original invoice.',
 HF168_INVOICE_DUPLICATE:'Another invoice with this number is already locked for this company and financial year.',
 HF168_INVOICE_ITEM:'An item has changed. Reopen and save the invoice with the current item version.',
 HF168_INVOICE_DATE:'The invoice date is in the future. Check the date before locking.',
 HF168_INVOICE_STATE:'The invoice must be saved and locked in sequence. Refresh the register.',
 HF132_REVISION_OR_DUPLICATE:'The saved revision changed. Refresh the register before continuing.'
};
const key=(x:Scope)=>JSON.stringify([x.legalEntityId,x.siteId,x.warehouseId]),itemKey=(x:Item)=>JSON.stringify([x.code,x.productVersion]),storage='hf156.dispatch.pending';
const titles:Record<DraftField,string>={documentType:'Document type',documentNumber:'Outward invoice number',documentDate:'Invoice date',consignorName:'Consignor legal name',consignorAddress:'Consignor address',consignorGstin:'Consignor GSTIN (if applicable)',consigneeName:'Consignee legal name',consigneeAddress:'Delivery address',consigneeGstin:'Consignee GSTIN / UIN',placeOfSupply:'Place of supply',movementReason:'Reason for movement',transportMode:'Transport mode',transporterName:'Transporter name',transporterId:'Transporter ID',vehicleNo:'Vehicle registration',transportDocumentNo:'LR / transport document number',transportDocumentDate:'Transport document date',ewayBillNo:'Existing e-way bill number',ewayBillDate:'E-way bill date',ewayBillValidUntil:'Recorded validity date',movementReference:'Planned movement / external reference',remarks:'Remarks'};
const dates=['documentDate','transportDocumentDate','ewayBillDate','ewayBillValidUntil'];
const lineTitles={quantity:'Invoice quantity',hsn:'HSN code',taxableValue:'Taxable value (INR)',taxDetails:'Tax rates and amounts / details',batch:'Planned batch',serial:'Planned serial'} as const;
class Failure extends Error{constructor(readonly status:number,readonly code:string){super(code);}}
async function post(path:string,p:unknown,signal?:AbortSignal){const r=await fetch(path,{method:'POST',credentials:'same-origin',cache:'no-store',headers:{'Content-Type':'application/json',...((p as {source?:string}).source?{'x-hft-invoice':'attach'}:{})},body:JSON.stringify(p),signal});const v=await r.json();if(!r.ok)throw new Failure(r.status,String(v.code??'SOURCE_UNAVAILABLE'));return v;}
const readDispatch=(p:unknown,signal:AbortSignal)=>post('/api/hft/phase1-direct',p,signal);
export default function DispatchWorkspace(){
 const [report,showReport]=useState(false);
 const [capture,setCapture]=useState<{reading:Reading;file:Original}|null>(null),[checked,setChecked]=useState(false);
 const [way,setWay]=useState<Saved|null>(null),[focus,setFocus]=useState(false),[now,setNow]=useState(()=>istNow());
 useEffect(()=>{const t=setInterval(()=>setNow(istNow()),30000);return()=>clearInterval(t);},[]);
 const [review,setReview]=useState<Saved|null>(null);
 const [listState,setListState]=useState<'loading'|'ready'|'failed'>('loading');
 const [lookupState,setLookupState]=useState(''),[itemRetry,retryItems]=useState(0);
 const [canPost,setCanPost]=useState(false);
 const [accessRetry,retryAccess]=useState(0);
 const [ctx,setCtx]=useState<ProductContext|null>(null),[scopes,setScopes]=useState<Scope[]>([]),[selected,setSelected]=useState(''),[rows,setRows]=useState<Saved[]>([]),[items,setItems]=useState<Item[]>([]),[query,setQuery]=useState(''),[filter,setFilter]=useState(''),[offset,setOffset]=useState(0),[more,setMore]=useState(false),[refresh,setRefresh]=useState(0),[itemQuery,setItemQuery]=useState(''),[itemSearch,setItemSearch]=useState(''),[editor,setEditor]=useState<{code:string;revision:number;document:DispatchDocument}|null>(null),[pending,setPending]=useState<Pending|null>(null),[busy,setBusy]=useState(false),[message,setMessage]=useState('Checking dispatch preparation access…');
 const lock=useRef(false),mounted=useRef(true);const scope=scopes.find(x=>key(x)===selected),he=scope?.legalEntityId,hs=scope?.siteId,hw=scope?.warehouseId;
 const params=scope?{hostEntity:scope.legalEntityId,hostSite:scope.siteId,hostWarehouse:scope.warehouseId}:null;
 useEffect(()=>{mounted.current=true;const c=new AbortController();try{const raw=sessionStorage.getItem(storage);if(raw)setPending(JSON.parse(raw));}catch{setMessage('Original operation tracking unavailable.');}
  loadProductContext(c.signal,true).then(a=>{if(!a)throw Error('Sign in with your registered email. Your session is missing or expired.');if(!a.phase1DirectEnabled)throw Error('Dispatch access is not enabled. Check your assignment.');const list:Scope[]=[];const add=(x:Scope)=>{if(!list.some(y=>key(y)===key(x)))list.push(x);};
   for(const w of a.registrationWarehouses)add({legalEntityId:a.legalEntityId,siteId:a.siteId,warehouseId:w});for(const x of a.scopes)if(x.permissions.includes('stores.transfer'))add({legalEntityId:a.legalEntityId,siteId:a.siteId,warehouseId:x.warehouseId});for(const x of a.sharedScopes??[])if((x.roles??[x.role]).includes('STORES_IN_CHARGE'))add(x);
   if(!list.length)throw Error('No authorized dispatch scope.');const requested=new URLSearchParams(window.location.search).get('scope');
   const target=requested?list.find(x=>key(x)===requested):list[0];
   if(!target)throw Error('Requested warehouse is not authorized for dispatch. Check employee access.');
   if(!c.signal.aborted){setCtx(a);setScopes(list);setSelected(key(target));}
  }).catch(e=>{if(!c.signal.aborted)setMessage(e.message);});return()=>{mounted.current=false;c.abort();};},[accessRetry]);
 useEffect(()=>{if(!ctx)return;return scheduleSessionExpiry(ctx.expiresAt,()=>{showReport(false);setWay(null);setReview(null);setCtx(null);setScopes([]);setRows([]);setEditor(null);setCapture(null);setChecked(false);setItems([]);setMessage('Session expired. Sign in again.');});},[ctx]);
 useEffect(()=>{if(!he||!hs||!hw)return;const c=new AbortController();setRows([]);setCanPost(false);setListState('loading');setMore(false);setFocus(false);setWay(null);setMessage('Loading document preparations…');post('/api/hft/phase1-direct',{action:'DISPATCH_DRAFT_LIST',hostEntity:he,hostSite:hs,hostWarehouse:hw,query:filter,offset:String(offset)},c.signal).then(v=>{if(c.signal.aborted)return;if(v.state!=='DISPATCH_DRAFTS_VERIFIED'||!Array.isArray(v.rows)||v.rows.length>101)throw Error('Document list unavailable.');setListState('ready');setCanPost(v.canPost===true);setRows(v.rows.slice(0,100));setMore(v.rows.length>100);setMessage('Only the final stock issue deducts inventory. Search by invoice or challan number.');}).catch(e=>{if(!c.signal.aborted){setListState('failed');
    if(e instanceof Failure&&e.status===401){setCtx(null);setScopes([]);setMessage('Sign in with your registered email. Your session is missing or expired.');}
    else setMessage(e instanceof Failure&&e.status===403?'Dispatch access denied. Check your warehouse assignment.':'Dispatch documents unavailable. Use Search / refresh to retry.');}});return()=>c.abort();},[he,hs,hw,filter,offset,refresh]);
 const editing=!!editor;
 useEffect(()=>{
  if(!he||!hs||!hw||!editing)return;
  const c=new AbortController();setItems([]);setLookupState('Finding items…');
  post('/api/hft/phase1-inventory',{action:'CATALOG',hostEntity:he,hostSite:hs,hostWarehouse:hw,query:itemSearch},c.signal).then(v=>{
   if(c.signal.aborted)return;
   if(v.state!=='CATALOG_VERIFIED'||!Array.isArray(v.items))throw Error('Lookup failed');
   setItems(v.items.slice(0,100));
   setLookupState(v.items.length>100?'First 100 matches. Refine your search.':v.items.length?v.items.length+' matching identities':'No matching items. Try a different code or name.');
  }).catch(()=>{if(!c.signal.aborted)setLookupState('Item lookup unavailable. Select Find item to retry.');});
  return()=>c.abort();
 },[he,hs,hw,itemSearch,itemRetry,editing]);
 function findItem(){setItemSearch(itemQuery.trim());retryItems(v=>v+1);}


 async function lookup(r:Reading){
  if(!params||!ctx||!canPost||lock.current)throw Error('Refresh the dispatch register.');
  const f=r.facts;
  lock.current=true;setBusy(true);
  try{
   const res=await post('/api/hft/phase1-direct',{action:'DISPATCH_DRAFT_LIST',...params,query:f.number,offset:'0'});
   if(!mounted.current||ctx.expiresAt*1000<=Date.now()||res.state!=='DISPATCH_DRAFTS_VERIFIED'||!Array.isArray(res.rows)||res.rows.length>100)throw Error('Refine the search in the register before adding another invoice.');
   const matches=(res.rows as Saved[]).filter(x=>{
    const d=x.record.document;
    return d.documentType==='TAX_INVOICE'&&d.documentNumber.toUpperCase()===f.number.toUpperCase()&&(!f.date||f.date===d.documentDate);
   });
   if(!matches.length)return false;
   if(matches.length!==1)throw Error('Several invoices match. Check the register before continuing.');
   const row=matches[0];
   if((f.irn&&row.record.source?.irn&&f.irn!==row.record.source.irn)||sourceCheck(f,row.record.document))throw Error('An existing invoice has different details. Check the original record before continuing.');
   setQuery(row.code);setFilter(row.code);setOffset(0);setRows([row]);setRefresh(n=>n+1);
   return true;
  }finally{lock.current=false;if(mounted.current)setBusy(false);}
 }
 async function readInvoice(reading:Reading,file?:Original){
  if(!file||!ctx||ctx.expiresAt*1000<=Date.now()||!canPost||lock.current||pending||editing)return;
  setCapture({reading,file});setChecked(false);setItemQuery('');setItemSearch('');
  setMessage('Check the original and select the actual item for each line. Saving the draft attaches the original without issuing stock.');
  setEditor({code:'INV-'+crypto.randomUUID().slice(0,12).toUpperCase(),revision:0,document:reading.doc});
 }
 async function download(x:Saved){
  const meta=x.record.source;
  if(!meta||!params||lock.current)return;
  lock.current=true;setBusy(true);
  try{
   const v=await post('/api/hft/phase1-direct',{action:'DISPATCH_SOURCE',code:x.code,requestId:meta.requestId,...params});
   const bytes=Uint8Array.from(atob(v.body),c=>c.charCodeAt(0));
   if(v.state!=='INVOICE_SOURCE_VERIFIED'||v.code!==x.code||v.source?.requestId!==meta.requestId||await hash(bytes)!==meta.sha256||!ctx||ctx.expiresAt*1000<=Date.now())throw Error();
   const a=document.createElement('a');
   a.href=URL.createObjectURL(new Blob([bytes],{type:'application/octet-stream'}));
   a.download='Accounts-'+x.code+'.'+(meta.kind==='QR'?'txt':meta.kind.toLowerCase());
   a.click();setTimeout(()=>URL.revokeObjectURL(a.href),30000);
  }catch{setMessage('Original file could not be verified. Refresh and retry.');}
  finally{lock.current=false;if(mounted.current)setBusy(false);}
 }
 async function recordWay(ref:WayReference|WayEvent,id:string){
  if(!way||!params||!ctx||!canPost||ctx.expiresAt<=Date.now()/1000||pending||lock.current)throw Error('Refresh the register before recording a bill.');
  const command='event' in ref?eventCommand(way.record,way.code,params,ref,id):linkCommand(way.record,way.code,params,ref,id);
  lock.current=true;setBusy(true);
  try{
   let result;
   try{result=await post('/api/hft/phase1-direct',command);}
   catch(e){
    if(e instanceof Failure&&e.status<500)throw Error(notes[e.code]??'Unable to record this reference. Check access and refresh.');
    // A lost write response must be reconciled with the same request ID.
    try{result=await post('/api/hft/phase1-direct',{action:'RECONCILE',...params,requestId:id});}
    catch{throw Error('Save unconfirmed. Refresh and search for the bill before retrying.');}
   }
   const history=way.record.ewayHistory??(way.record.eway?[way.record.eway]:[]);
   const confirmed=result?.after&&linkedReference({...way.record,eway:result.after,ewayHistory:[...history,result.after]});
   if(result?.state!=='COMMITTED'||result.requestId!==id||result.code!==way.code||result.kind!==command.kind||result.action!==command.action||
     !confirmed||('event' in ref&&(confirmed.event!==ref.event||confirmed.reason!==ref.reason.trim()||confirmed.reference!==ref.reference.trim()))||confirmed.requestId!==id||confirmed.number!==ref.number||confirmed.method!==ref.method||confirmed.issuedAt!==ref.issuedAt||confirmed.validUntil!==ref.validUntil)
    throw Error('Save unconfirmed. Refresh and search for the bill before retrying.');
   if(mounted.current){setWay(null);setNow(istNow());setRefresh(n=>n+1);}
  }finally{lock.current=false;if(mounted.current)setBusy(false);}
 }
 function beginInvoice(){
  setCapture(null);setChecked(false);setItemQuery('');setItemSearch('');
  setMessage('Enter the outward invoice once. Select the actual batches and serials at dispatch.');
  setEditor({code:'INV-'+crypto.randomUUID().slice(0,12).toUpperCase(),revision:0,document:{...emptyDispatchDocument(),documentType:'TAX_INVOICE',movementReason:'Supply against invoice',lines:[{...emptyDispatchLine(),taxDetails:'IGST::0'}]}});
 }
 function field(k:DraftField,v:string){setChecked(false);setEditor(e=>e?{...e,document:{...e.document,[k]:v}}:null);}
 function line(i:number,p:Partial<DispatchLine>){setChecked(false);setEditor(e=>e?{...e,document:{...e.document,lines:e.document.lines.map((l,j)=>j===i?{...l,...p}:l)}}:null);}
 function edit(x:Saved){setItemQuery('');setItemSearch('');setCapture(null);setChecked(false);const {lines,...rest}=x.record.document;setEditor({code:x.code,revision:x.record.revision,document:{...rest,lines:lines.map(l=>Object.fromEntries(Object.keys(lineFields).map(k=>[k,l[k as LineField]])) as DispatchLine)}});}
 async function save(){
  if(!editor||!params||pending||lock.current||!ctx||ctx.expiresAt<=Date.now()/1000)return;
  if(capture&&!checked){setMessage('Confirm the invoice against Accounts.');return;}
  const err=challanCheck(editor.document)||(capture&&sourceCheck(capture.file,editor.document));
  if(err){setMessage(err);return;}
  if(new TextEncoder().encode(JSON.stringify(editor.document)).length>6500){setMessage('This draft is too long. Shorten descriptions. Keep the entire invoice together.');return;}
  let doc:DispatchDocument;try{doc=parseDispatchDocument(editor.document);if(!/^[A-Za-z0-9][A-Za-z0-9._:-]{1,127}$/.test(editor.code)||JSON.stringify(doc).length>6500)throw Error('invalid');}catch{setMessage('Check required party details, actual item identities, quantities and date formats.');return;}
  await submitDocument(editor.code,editor.revision,JSON.stringify(doc));
 }
 function advance(x:Saved,transition:Change){
  if(!canPost||editing)return;
  if(transition==='CREATE_CHALLAN'&&/^TEST-/i.test(x.record.document.documentNumber.trim())){setMessage('Test invoices cannot issue stock. Use a real invoice.');return;}
  setReview(null);void submitDocument(x.code,x.record.revision,JSON.stringify({transition}));
 }
 async function submitDocument(code:string,revision:number,payload:string){
  if(!ctx||!params||pending||lock.current||ctx.expiresAt<=Date.now()/1000)return;
  lock.current=true;setBusy(true);
  const attachment=revision===0&&capture?JSON.stringify(capture.file):'';
  const p:Pending={...(attachment?{attachment:true}:{}),requestId:crypto.randomUUID(),...params,actorEntity:ctx.legalEntityId,actorEmployee:ctx.employeeId,command:{code,expectedVersion:String(revision),payload}};
  try{if(sessionStorage.getItem(storage)){setMessage('Resolve the previous operation first.');return;}sessionStorage.setItem(storage,JSON.stringify(p));setPending(p);
   const v=await post('/api/hft/phase1-direct',{action:'DISPATCH_DRAFT_SAVE',kind:'DISPATCH_DOCUMENT',...p.command,requestId:p.requestId,...params,...(attachment?{source:attachment}:{})});
   if(!mounted.current)return;if(v.state!=='COMMITTED'||v.durable!==true||v.requestId!==p.requestId||v.kind!=='DISPATCH_DOCUMENT'||v.code!==code||v.after?.revision!==revision+1||v.after?.state!==stage(payload)||v.after?.stockChanged!==false)throw Error('Original save unconfirmed.');
   sessionStorage.removeItem(storage);setPending(null);setEditor(null);setCapture(null);setChecked(false);setQuery(v.after.document.documentNumber);setFilter(v.after.document.documentNumber);setOffset(0);setRows([]);setRefresh(n=>n+1);setMessage('Invoice record updated. Stock unchanged.');
  }catch(e){if(!mounted.current)return;if(e instanceof Failure&&([400,401,403,413,415,422].includes(e.status)||e.code==='HF132_REVISION_OR_DUPLICATE')){sessionStorage.removeItem(storage);setPending(null);setMessage(notes[e.code]??'Check the invoice details, item quantities and access. Serial-tracked quantities must be whole units.');}else setMessage('Original save may have committed. Confirm its result before resubmitting.');}finally{lock.current=false;if(mounted.current)setBusy(false);}
 }
 async function reconcile(){
  if(!params||!pending||!ctx||lock.current||pending.hostEntity!==params.hostEntity||pending.hostSite!==params.hostSite||pending.hostWarehouse!==params.hostWarehouse)return;
  if(pending.command&&(pending.actorEntity!==ctx.legalEntityId||pending.actorEmployee!==ctx.employeeId)){setMessage('Sign in as the original employee to recover this save.');return;}
  lock.current=true;setBusy(true);
  try{
   const fields={requestId:pending.requestId,...params};
   let v=await post('/api/hft/phase1-direct',{action:'RECONCILE',...fields});
   if(!mounted.current)return;
   if(v.state==='NOT_FOUND'){
    if(pending.attachment){
     sessionStorage.removeItem(storage);setPending(null);
     setMessage('Upload not found. Check the register before submitting again with the original attached.');return;
    }
    if(!pending.command){setMessage('Legacy request not found. Refresh the saved draft list before discarding the old local tracking record.');return;}
    v=await post('/api/hft/phase1-direct',{action:'DISPATCH_DRAFT_SAVE',kind:'DISPATCH_DOCUMENT',...pending.command,...fields});
    if(!mounted.current)return;
    if(v.durable!==true)throw Error('Retry not confirmed');
   }
   if(v.state==='COMMITTED'&&v.requestId===pending.requestId&&v.kind==='DISPATCH_DOCUMENT'&&(!pending.command||(v.code===pending.command.code&&v.after?.revision===Number(pending.command.expectedVersion)+1&&v.after?.state===stage(pending.command.payload)&&v.after?.stockChanged===false))){
    sessionStorage.removeItem(storage);setPending(null);setEditor(null);setCapture(null);setChecked(false);setQuery(v.code);setFilter(v.code);setOffset(0);setRefresh(n=>n+1);setMessage('Original document save confirmed.');
   }else setMessage('Original result not confirmed. Do not create a duplicate draft.');
  }catch(e){if(mounted.current){if(e instanceof Failure&&([400,403,413,415,422].includes(e.status)||e.code==='HF132_REVISION_OR_DUPLICATE')){sessionStorage.removeItem(storage);setPending(null);setMessage(notes[e.code]??'Operation declined. Check the saved revision.');}else setMessage('Original result unavailable. Confirm again to retry the same request.');}}
  finally{lock.current=false;if(mounted.current)setBusy(false);}
 }
 async function discardLegacy(){
  if(!params||!pending||pending.command||lock.current||pending.hostEntity!==params.hostEntity||pending.hostSite!==params.hostSite||pending.hostWarehouse!==params.hostWarehouse)return;
  if(!window.confirm('Discard only the old local tracking record if the server still has no record? Inspect saved drafts before creating a replacement.'))return;
  lock.current=true;setBusy(true);
  try{const v=await post('/api/hft/phase1-direct',{action:'RECONCILE',requestId:pending.requestId,...params});if(!mounted.current)return;if(v.state==='NOT_FOUND'){sessionStorage.removeItem(storage);setPending(null);setEditor(null);setCapture(null);setChecked(false);setRefresh(n=>n+1);setMessage('Old local tracking removed after server returned not found. Inspect saved drafts.');}else setMessage('Original request may have committed. Confirm it before continuing.');}catch{if(mounted.current)setMessage('Cannot confirm old request.');}finally{lock.current=false;if(mounted.current)setBusy(false);}
 }
 function exportReceipt(x:Saved){
  const d=x.record.document;
  if(!x.record.picks?.length||!x.record.releaseId)return;
  downloadWorkbook('HFT-OS-Dispatch-'+x.code,['Status','Stock posting ID','Posted at','Draft reference','Revision','Document type','Invoice no.','Invoice date','Locked revision','Invoice lock ID','Challan no.','Challan date','From','To','Destination','Transport mode','Vehicle','External e-way bill reference (unverified)','EWB issued IST','EWB expires IST','EWB status','Line','Item name','Item code','Version','Quantity','UOM','Bin','Batch','Serial','Movement ID'],
    x.record.picks.map(l=>['DISPATCHED - INTERNAL STOCK RECORD',x.record.releaseId!,x.record.releasedAt??'',x.code,String(x.record.revision),d.documentType,d.documentNumber,d.documentDate,x.record.invoice?.revision??'',x.record.invoice?.lockId??'',x.record.challan?.number??'',x.record.challan?.date??'',d.consignorName,d.consigneeName,d.consigneeAddress,d.transportMode,d.vehicleNo,linkedReference(x.record)?.number||d.ewayBillNo,linkedReference(x.record)?.issuedAt||d.ewayBillDate,linkedReference(x.record)?.validUntil||d.ewayBillValidUntil,wayStatus(x.record),String(l.line),l.name,l.code,l.productVersion,humanQty(l.quantityMicro),l.uom,l.locationId,l.batch,l.serial,l.requestId]));
 }
 function exportDraft(x:Saved){const d=x.record.document,keys=Object.keys(documentFields) as DraftField[];downloadWorkbook('HFT-OS-Dispatch-DRAFT-'+x.code,['Status','Reference','Revision',...keys.map(k=>titles[k]),'Separate freight (invoice)','Item name','Item code','Version','UOM','Tracking','Quantity','HSN','Taxable value','Tax details','Planned batch','Planned serial'],d.lines.map(l=>['DRAFT - NOT FOR TRANSPORT',x.code,String(x.record.revision),...keys.map(k=>d[k]),d.freight??'',l.itemName,l.itemCode,l.productVersion,l.uom,l.tracking,l.quantity,l.hsn,l.taxableValue,l.taxDetails,l.batch,l.serial]));}
 const disabled=busy||!!pending;
 return <WorkspaceShell session={ctx} title="Dispatch documents" section="Operations / Dispatch documents" description="Outward tax invoices and linked delivery challans" active="/stores/dispatch" links={accountNavigation(!!ctx?.registrationWarehouses.length)}>
 {ctx&&scope&&listState!=='ready'&&<SummaryCards label="Dispatch preparation" cards={[
  {label:'Warehouse',value:hw,note:hs},{label:'Document',value:editor?'Editing':review?'Review':'Register'},
  {label:'Pending confirmation',value:pending?'Check status':'None',critical:!!pending}
 ]}/>}
 {ctx&&scope&&listState==='ready'&&<SummaryCards label="Dispatch register page summary" cards={[
  {label:'Documents on page',value:rows.length,note:more?'More matching records available':'Current filtered page'},
  {label:'Drafts on page',value:rows.filter(r=>r.record.state==='DRAFT').length},
  {label:'Locked / challan ready on page',value:rows.filter(r=>r.record.state==='LOCKED'||r.record.state==='CHALLAN_READY').length},
  {label:'Dispatched on page',value:rows.filter(r=>r.record.state==='DISPATCHED').length}
 ]}/>}
 <div className={s.stack}><div className={s.notice} role="status">{message}</div>
 {!ctx&&message!=='Checking dispatch preparation access…'&&message!=='Checking authorized inventory access…'&&<div className={s.actions}>
 <button type="button" onClick={()=>retryAccess(n=>n+1)}>Retry access check</button>
 <a href="/employee/account">Check employee access</a>
 {message.includes('Sign in')&&<a href="/api/hft/live-masters/auth/start?return=employee">Sign in with Google</a>}</div>}<section className="panel"><h2>Invoice to dispatch</h2><ol className={css.steps}><li>Save outward invoice</li><li>Review and lock</li><li>Create delivery challan</li><li>Issue stock and print</li></ol><p>Stock is deducted once when you issue the challan. Previewing or reprinting does not move stock. Link any required external e-way bill before issue. No government submission or verification occurs. <a href="https://ewaybillgst.gov.in/" target="_blank" rel="noreferrer">Official e-way bill portal</a>.</p></section>
 {ctx&&scope&&<><section className="panel"><label>Warehouse<select value={selected} disabled={busy||editing} onChange={e=>{setRows([]);setItems([]);setCanPost(false);setSelected(e.target.value);setEditor(null);setCapture(null);setChecked(false);setOffset(0);}}>{scopes.map(x=><option key={key(x)} value={key(x)}>{x.legalEntityId} / {x.siteId} / {x.warehouseId}</option>)}</select></label>
 {pending&&<div className={s.notice}>Original request requires confirmation. <button type="button" disabled={busy||pending.hostEntity!==he||pending.hostSite!==hs||pending.hostWarehouse!==hw} onClick={()=>void reconcile()}>Confirm / retry original document save</button>{!pending.command&&<button type="button" disabled={busy||pending.hostEntity!==he||pending.hostSite!==hs||pending.hostWarehouse!==hw} onClick={()=>void discardLegacy()}>Clear legacy tracking after verification</button>}</div>}
 <form className={s.form+' '+s.searchRow} onSubmit={e=>{e.preventDefault();setFilter(query.trim());setOffset(0);setRefresh(x=>x+1);}}><label>Search invoice, IRN, challan, consignee or e-way bill<input value={query} maxLength={80} onChange={e=>setQuery(e.target.value)}/></label><button>Search / refresh</button></form>
 {report&&params&&<DispatchReport key={'report:'+selected} scope={params} read={readDispatch} close={()=>showReport(false)} openInvoice={code=>{
  showReport(false);setFilter(code);setQuery(code);setOffset(0);setRefresh(n=>n+1);
 }}/>}
 {way&&params&&<WayPanel reload={()=>{setWay(null);setRefresh(n=>n+1);}} key={selected+way.code+way.record.revision} row={way} scope={params} canPost={canPost} busy={busy} close={()=>setWay(null)} save={recordWay}/>}
 <WaySummary rows={rows} now={now} focus={focus} onFocus={setFocus}/>
 {canPost&&!editing&&<InvoiceIntake key={'intake:'+selected} disabled={disabled} onRead={readInvoice} lookup={lookup}/>}
 <div className={s.actions}>
 <button type="button" disabled={disabled||editing} onClick={()=>showReport(true)}>Find serial / Accounts report</button>
 {canPost&&!editing&&<button type="button" disabled={disabled} onClick={beginInvoice}>Enter from paper</button>}</div>
 <div className={s.tableWrap}><table><thead><tr><th>Invoice / date</th><th>Consignee</th><th>Challan</th><th>Stage</th><th>Actions</th></tr></thead><tbody>
 {listState!=='ready'&&<tr><td colSpan={5}>{listState==='loading'?'Loading invoices…':'Register unavailable. Use Search / refresh to retry.'}</td></tr>}
 {listState==='ready'&&!rows.length&&<tr><td colSpan={5}>No saved invoices or dispatches in this view.</td></tr>}
 {listState==='ready'&&focus&&!rows.some(x=>due(x.record,now))&&<tr><td colSpan={5}>No recorded expiries in this view.</td></tr>}
 {rows.filter(x=>!focus||due(x.record,now)).map(x=>{
  const r=x.record,d=r.document,invoice=d.documentType==='TAX_INVOICE',m=disabled||editing;
  return <tr key={x.code}><td><strong>{d.documentNumber||x.code}</strong><br/>{d.documentDate}<br/><small>{x.code} · r{r.revision}</small></td>
   <td>{d.consigneeName}<br/><small>{d.placeOfSupply}</small></td>
   <td>{r.challan?.number??(r.state==='CHALLAN_READY'?'Number on issue':'—')}<br/>{r.challan?.date}</td>
   <td><b>{{DRAFT:'Draft',LOCKED:'Invoice locked',CHALLAN_READY:'Challan ready',DISPATCHED:'Dispatched'}[r.state]}</b><WayBadge record={r} now={now}/></td>
   <td><div className={s.actions}>
    {invoice&&r.invoice&&<button type="button" disabled={m} onClick={()=>setWay(x)}>E-way bill</button>}
    {r.source&&<button type="button" disabled={m} onClick={()=>void download(x)}>Download original</button>}
    {invoice&&<button type="button" disabled={m} onClick={()=>setReview(x)}>{r.state==='DRAFT'&&canPost?'Review and lock':'View invoice'}</button>}
    {r.state==='DISPATCHED'?<>
      {r.challan?<ChallanPrint record={r} code={x.code} scope={scope}/>:<DispatchPrint receipt={r} code={x.code} warehouse={[scope.legalEntityId,scope.siteId,scope.warehouseId].join(" / ")}/>}
      <button type="button" onClick={()=>exportReceipt(x)}>Export stock receipt</button>
     </>:r.state==='DRAFT'?<>
      {invoice&&canPost&&<button type="button" disabled={m} onClick={()=>edit(x)}>Edit invoice</button>}
      <button type="button" onClick={()=>exportDraft(x)}>Export draft</button>
     </>:r.state==='LOCKED'&&canPost?<button type="button" className={s.primary} disabled={m} onClick={()=>advance(x,'CREATE_CHALLAN')}>Create delivery challan</button>:
      r.state==='CHALLAN_READY'&&r.invoice&&r.challanId&&canPost&&<StockCompletion key={selected+x.code+r.revision} mode="SHIP" challan={d} invoice={r.invoice} challanId={r.challanId} scope={scope} actor={ctx.legalEntityId+'/'+ctx.employeeId} code={x.code} revision={String(r.revision)} disabled={m} onPosted={()=>{setRows([]);setRefresh(n=>n+1);}}/>}
   </div></td></tr>;
 })}</tbody></table></div>{more&&<button onClick={()=>setOffset(x=>x+100)}>Next page</button>}{offset>0&&<button type="button" disabled={busy} onClick={()=>setOffset(x=>Math.max(0,x-100))}>Previous page</button>}{offset>=200&&<button type="button" disabled={busy} onClick={()=>setOffset(0)}>First page</button>}</section>
 {review&&<dialog className={css.invoiceDialog} aria-label="Outward invoice" ref={el=>{if(el&&!el.open)el.showModal();}} onCancel={()=>setReview(null)}>
  <h2>Outward tax invoice · {review.record.document.documentNumber}</h2>
  <p>{review.record.invoice?'Locked revision '+review.record.invoice.revision+' · '+review.record.invoice.lockedBy+' · '+review.record.invoice.lockedAt:'Draft · r'+review.record.revision}</p>
  {review.record.source&&<p className={intake.summary}>Accounts · {review.record.source.kind} {review.record.source.irn&&' · IRN '+review.record.source.irn} {review.record.source.total&&' · ₹'+review.record.source.total}</p>}
  <ChallanReview doc={review.record.document} invoiceView/>
  {review.record.eway&&<WayBadge record={review.record} now={now}/>}
  {review.record.challan&&<p>Delivery challan {review.record.challan.number} · {review.record.challan.date}</p>}
  {review.record.state==='DRAFT'&&<p className={css.note}>Check names, addresses, transport and all invoice lines. Locking freezes this revision for one full dispatch. It does not deduct stock.</p>}
  <div className={s.actions}>{canPost&&review.record.state==='DRAFT'&&<button disabled={disabled} className={s.primary} onClick={()=>advance(review,'LOCK_INVOICE')}>Lock invoice</button>}<button onClick={()=>setReview(null)}>Close</button></div>
 </dialog>}
 {editor&&<ActionDialog title="Outward tax invoice draft" busy={busy} message={message} close={()=>{setEditor(null);setCapture(null);setChecked(false);}}>
 {capture&&<SourceFacts reading={capture.reading}/>}
 <p className={css.note}>Enter invoice and transport details once. The challan will use the locked invoice. Enter GSTIN or UIN for registered parties. Use a zero rate for an applicable zero tax amount.</p><form className={s.form} onSubmit={e=>{e.preventDefault();void save();}}><div className={css.fields}>
 {(Object.keys(documentFields) as DraftField[]).filter(k=>k!=='documentType').map(k=>{
   const required=['documentNumber','documentDate','consignorName','consignorAddress','consigneeName','consigneeAddress','movementReason','placeOfSupply','transportMode'].includes(k);
   return <label key={k}>{titles[k]}{required?' *':''}
    {k==='transportMode'?<select required disabled={disabled} value={editor.document[k]==='NOT_DECIDED'?'':editor.document[k]} onChange={e=>field(k,e.target.value)}>
      <option value="">Choose transport mode</option>{['ROAD','RAIL','AIR','SHIP'].map(v=><option key={v}>{v}</option>)}</select>:
     <input disabled={disabled} required={required} type={dates.includes(k)?'date':'text'} maxLength={k==='ewayBillNo'?undefined:k==='documentNumber'?16:documentFields[k]} value={editor.document[k]} onChange={e=>field(k,k.endsWith('Gstin')?e.target.value.toUpperCase():e.target.value)}/>}
    </label>;
 })}</div>
 <div className={s.commandBar}><label>Find active item or SFG<input value={itemQuery} maxLength={80} onChange={e=>setItemQuery(e.target.value)} onKeyDown={e=>{if(e.key==='Enter'&&!e.nativeEvent.isComposing){e.preventDefault();if(!disabled)findItem();}}}/></label><button type="button" disabled={disabled} onClick={findItem}>Find item</button><span role="status">{lookupState}</span></div>
 <label>Separate freight as printed (INR)<input inputMode="decimal" disabled={disabled} maxLength={15} value={editor.document.freight??''} onChange={e=>{const freight=e.target.value;setChecked(false);setEditor(v=>v?{...v,document:{...v.document,freight:freight||undefined}}:null);}}/></label>
 <h3>Invoice lines</h3>{editor.document.lines.map((l,i)=><div key={i} className={s.workbookPanel+' '+css.line}>{capture?.reading.lines[i]&&<p className={intake.summary}><b>Accounts · {capture.reading.lines[i].name}</b><br/>{capture.reading.lines[i].qty} {capture.reading.lines[i].unit}</p>}<label>Item name / identity<select required disabled={disabled} value={l.itemCode?JSON.stringify([l.itemCode,l.productVersion]):''} onChange={e=>{const x=items.find(x=>itemKey(x)===e.target.value);if(!e.target.value)line(i,{itemCode:'',productVersion:'',uom:'',batch:'',serial:''});else if(x)line(i,{itemCode:x.code,productVersion:x.productVersion,uom:x.uom,batch:'',serial:''});}}><option value="">Select actual active item identity</option>{l.itemCode&&!items.some(x=>itemKey(x)===JSON.stringify([l.itemCode,l.productVersion]))&&<option value={JSON.stringify([l.itemCode,l.productVersion])}>{l.itemCode} / {l.productVersion}</option>}{items.map(x=><option key={itemKey(x)} value={itemKey(x)}>{x.description} — {x.code} / {x.productVersion}</option>)}</select></label><p>UOM: {l.uom||'Select item'}</p>{(Object.keys(lineTitles) as (keyof typeof lineTitles)[]).filter(k=>!['batch','serial','taxDetails'].includes(k)).map(k=><label key={k}>{k==='taxableValue'?'Taxable line value (INR)':lineTitles[k]}{' *'}<input disabled={disabled} required value={l[k]} maxLength={lineFields[k]} onChange={e=>line(i,{[k]:e.target.value})}/></label>)}{<TaxInputs disabled={disabled} line={l} change={taxDetails=>line(i,{taxDetails})}/>}<button type="button" disabled={disabled||editor.document.lines.length===1} onClick={()=>setEditor(e=>e?{...e,document:{...e.document,lines:e.document.lines.filter((_,j)=>i!==j)}}:null)}>Remove line</button></div>)}
 {<DraftTotals doc={editor.document}/>}
 {capture&&<div className={intake.summary}>
  {sourceCheck(capture.file,editor.document)&&<p className={intake.alert}>{sourceCheck(capture.file,editor.document)}</p>}
  <label><input type="checkbox" disabled={disabled} checked={checked} onChange={e=>setChecked(e.target.checked)}/>I checked the parties, items, units and total against the original Accounts invoice.</label>
 </div>}

 <div className={s.actions}><button type="button" disabled={disabled||editor.document.lines.length>=12} onClick={()=>setEditor(e=>e?{...e,document:{...e.document,lines:[...e.document.lines,{...emptyDispatchLine(),taxDetails:'IGST::0'}]}}:null)}>Add document line</button><button className={s.primary} disabled={disabled||!!capture&&(!checked||!!sourceCheck(capture.file,editor.document))}>Save invoice draft</button><button type="button" disabled={busy} onClick={()=>{setEditor(null);setCapture(null);setChecked(false);}}>Cancel</button></div></form></ActionDialog>}
 <section className="panel"><h2>Stock and handover</h2><p>One locked invoice covers one full dispatch. At issue, scan or type each serial and choose the actual batch and bin for other tracked items. Print from the posted row.</p><Link href="/stores/issue">Internal material issue</Link> · <Link href="/stores/direct">Inventory & Stores</Link></section></>}
 </div></WorkspaceShell>;
}



