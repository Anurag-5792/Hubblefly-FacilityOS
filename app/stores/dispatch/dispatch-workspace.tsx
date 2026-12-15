'use client';
import {challanCheck,type InvoiceLink,type IssuedChallan} from '../../../lib/hft/stores/challan';
import {ChallanPrint,TaxInputs,DraftTotals,ChallanReview} from './challan';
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
type Saved={code:string;record:{revision:number;state:'DRAFT'|'DISPATCHED'|'LOCKED'|'CHALLAN_READY';invoice?:InvoiceLink;challanId?:string;stockChanged:boolean;challan?:IssuedChallan;releaseId?:string;releasedAt?:string;picks?:PostedLine[];externalEwayBillStatus:string;document:Omit<DispatchDocument,'lines'>&{lines:(DispatchLine&{itemName:string;tracking:string})[]}}};
type Pending={requestId:string;hostEntity:string;hostSite:string;hostWarehouse:string;actorEntity?:string;actorEmployee?:string;command?:{code:string;expectedVersion:string;payload:string}};
type Change='LOCK_INVOICE'|'CREATE_CHALLAN';
const stage=(payload:string)=>{const t=JSON.parse(payload).transition;return t==='LOCK_INVOICE'?'LOCKED':t==='CREATE_CHALLAN'?'CHALLAN_READY':'DRAFT';};
const notes:Record<string,string>={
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
async function post(path:string,p:unknown,signal?:AbortSignal){const r=await fetch(path,{method:'POST',credentials:'same-origin',cache:'no-store',headers:{'Content-Type':'application/json'},body:JSON.stringify(p),signal});const v=await r.json();if(!r.ok)throw new Failure(r.status,String(v.code??'SOURCE_UNAVAILABLE'));return v;}
export default function DispatchWorkspace(){
 const [review,setReview]=useState<Saved|null>(null);
 const [canPost,setCanPost]=useState(false);
 const [ctx,setCtx]=useState<ProductContext|null>(null),[scopes,setScopes]=useState<Scope[]>([]),[selected,setSelected]=useState(''),[rows,setRows]=useState<Saved[]>([]),[items,setItems]=useState<Item[]>([]),[query,setQuery]=useState(''),[filter,setFilter]=useState(''),[offset,setOffset]=useState(0),[more,setMore]=useState(false),[refresh,setRefresh]=useState(0),[itemQuery,setItemQuery]=useState(''),[itemSearch,setItemSearch]=useState(''),[editor,setEditor]=useState<{code:string;revision:number;document:DispatchDocument}|null>(null),[pending,setPending]=useState<Pending|null>(null),[busy,setBusy]=useState(false),[message,setMessage]=useState('Checking dispatch preparation access…');
 const lock=useRef(false),mounted=useRef(true);const scope=scopes.find(x=>key(x)===selected),he=scope?.legalEntityId,hs=scope?.siteId,hw=scope?.warehouseId;
 const params=scope?{hostEntity:scope.legalEntityId,hostSite:scope.siteId,hostWarehouse:scope.warehouseId}:null;
 useEffect(()=>{mounted.current=true;const c=new AbortController();try{const raw=sessionStorage.getItem(storage);if(raw)setPending(JSON.parse(raw));}catch{setMessage('Original operation tracking unavailable.');}
  loadProductContext(c.signal).then(a=>{if(!a?.phase1DirectEnabled)throw Error('Sign in to a permitted dispatch workspace.');const list:Scope[]=[];const add=(x:Scope)=>{if(!list.some(y=>key(y)===key(x)))list.push(x);};
   for(const w of a.registrationWarehouses)add({legalEntityId:a.legalEntityId,siteId:a.siteId,warehouseId:w});for(const x of a.scopes)if(x.permissions.includes('stores.transfer'))add({legalEntityId:a.legalEntityId,siteId:a.siteId,warehouseId:x.warehouseId});for(const x of a.sharedScopes??[])if((x.roles??[x.role]).includes('STORES_IN_CHARGE'))add(x);
   if(!list.length)throw Error('No authorized dispatch scope.');if(!c.signal.aborted){setCtx(a);setScopes(list);setSelected(key(list[0]));}
  }).catch(e=>{if(!c.signal.aborted)setMessage(e.message);});return()=>{mounted.current=false;c.abort();};},[]);
 useEffect(()=>{if(!ctx)return;const t=setTimeout(()=>{setReview(null);setCtx(null);setScopes([]);setRows([]);setEditor(null);setItems([]);setMessage('Session expired. Sign in again.');},Math.max(0,ctx.expiresAt*1000-Date.now()));return()=>clearTimeout(t);},[ctx]);
 useEffect(()=>{if(!he||!hs||!hw)return;const c=new AbortController();setRows([]);setMore(false);setMessage('Loading document preparations…');post('/api/hft/phase1-direct',{action:'DISPATCH_DRAFT_LIST',hostEntity:he,hostSite:hs,hostWarehouse:hw,query:filter,offset:String(offset)},c.signal).then(v=>{if(c.signal.aborted)return;if(v.state!=='DISPATCH_DRAFTS_VERIFIED'||!Array.isArray(v.rows)||v.rows.length>101)throw Error('Document list unavailable.');setCanPost(v.canPost===true);setRows(v.rows.slice(0,100));setMore(v.rows.length>100);setMessage('Only the final stock issue deducts inventory. Search by invoice or challan number.');}).catch(()=>{if(!c.signal.aborted)setMessage('Dispatch documents unavailable or access denied.');});return()=>c.abort();},[he,hs,hw,filter,offset,refresh]);
 useEffect(()=>{if(!he||!hs||!hw)return;const c=new AbortController();setItems([]);post('/api/hft/phase1-inventory',{action:'CATALOG',hostEntity:he,hostSite:hs,hostWarehouse:hw,query:itemSearch},c.signal).then(v=>{if(!c.signal.aborted&&v.state==='CATALOG_VERIFIED'&&Array.isArray(v.items))setItems(v.items.slice(0,100));}).catch(()=>{if(!c.signal.aborted)setMessage('Item lookup unavailable.');});return()=>c.abort();},[he,hs,hw,itemSearch]);
 const formRef=useRef<HTMLElement>(null),editing=!!editor;
 useEffect(()=>{if(editing)formRef.current?.scrollIntoView({block:'start'});},[editing]);
 function beginInvoice(){
  setMessage('Enter the outward invoice once. Select the actual batches and serials at dispatch.');
  setEditor({code:'INV-'+crypto.randomUUID().slice(0,12).toUpperCase(),revision:0,document:{...emptyDispatchDocument(),documentType:'TAX_INVOICE',movementReason:'Supply against invoice',lines:[{...emptyDispatchLine(),taxDetails:'IGST::0'}]}});
 }
 function field(k:DraftField,v:string){setEditor(e=>e?{...e,document:{...e.document,[k]:v}}:null);}
 function line(i:number,p:Partial<DispatchLine>){setEditor(e=>e?{...e,document:{...e.document,lines:e.document.lines.map((l,j)=>j===i?{...l,...p}:l)}}:null);}
 function edit(x:Saved){const {lines,...rest}=x.record.document;setEditor({code:x.code,revision:x.record.revision,document:{...rest,lines:lines.map(l=>Object.fromEntries(Object.keys(lineFields).map(k=>[k,l[k as LineField]])) as DispatchLine)}});}
 async function save(){
  if(!editor||!params||pending||lock.current||!ctx||ctx.expiresAt<=Date.now()/1000)return;
  const err=challanCheck(editor.document);
  if(err){setMessage(err);return;}
  if(new TextEncoder().encode(JSON.stringify(editor.document)).length>6500){setMessage('This draft is too long. Shorten descriptions or split the goods into separate drafts.');return;}
  let doc:DispatchDocument;try{doc=parseDispatchDocument(editor.document);if(!/^[A-Za-z0-9][A-Za-z0-9._:-]{1,127}$/.test(editor.code)||JSON.stringify(doc).length>6500)throw Error('invalid');}catch{setMessage('Check required party details, actual item identities, quantities and date formats.');return;}
  await submitDocument(editor.code,editor.revision,JSON.stringify(doc));
 }
 function advance(x:Saved,transition:Change){
  if(!canPost||editing)return;
  setReview(null);void submitDocument(x.code,x.record.revision,JSON.stringify({transition}));
 }
 async function submitDocument(code:string,revision:number,payload:string){
  if(!ctx||!params||pending||lock.current||ctx.expiresAt<=Date.now()/1000)return;
  lock.current=true;setBusy(true);
  const p:Pending={requestId:crypto.randomUUID(),...params,actorEntity:ctx.legalEntityId,actorEmployee:ctx.employeeId,command:{code,expectedVersion:String(revision),payload}};
  try{if(sessionStorage.getItem(storage)){setMessage('Resolve the previous operation first.');return;}sessionStorage.setItem(storage,JSON.stringify(p));setPending(p);
   const v=await post('/api/hft/phase1-direct',{action:'DISPATCH_DRAFT_SAVE',kind:'DISPATCH_DOCUMENT',...p.command,requestId:p.requestId,...params});
   if(!mounted.current)return;if(v.state!=='COMMITTED'||v.durable!==true||v.requestId!==p.requestId||v.kind!=='DISPATCH_DOCUMENT'||v.code!==code||v.after?.revision!==revision+1||v.after?.state!==stage(payload)||v.after?.stockChanged!==false)throw Error('Original save unconfirmed.');
   sessionStorage.removeItem(storage);setPending(null);setEditor(null);setQuery(v.after.document.documentNumber);setFilter(v.after.document.documentNumber);setOffset(0);setRows([]);setRefresh(n=>n+1);setMessage('Invoice record updated. Stock unchanged.');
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
    if(!pending.command){setMessage('Legacy request not found. Refresh the saved draft list before discarding the old local tracking record.');return;}
    v=await post('/api/hft/phase1-direct',{action:'DISPATCH_DRAFT_SAVE',kind:'DISPATCH_DOCUMENT',...pending.command,...fields});
    if(!mounted.current)return;
    if(v.durable!==true)throw Error('Retry not confirmed');
   }
   if(v.state==='COMMITTED'&&v.requestId===pending.requestId&&v.kind==='DISPATCH_DOCUMENT'&&(!pending.command||(v.code===pending.command.code&&v.after?.revision===Number(pending.command.expectedVersion)+1&&v.after?.state===stage(pending.command.payload)&&v.after?.stockChanged===false))){
    sessionStorage.removeItem(storage);setPending(null);setEditor(null);setQuery(v.code);setFilter(v.code);setOffset(0);setRefresh(n=>n+1);setMessage('Original document save confirmed.');
   }else setMessage('Original result not confirmed. Do not create a duplicate draft.');
  }catch(e){if(mounted.current){if(e instanceof Failure&&([400,403,413,415,422].includes(e.status)||e.code==='HF132_REVISION_OR_DUPLICATE')){sessionStorage.removeItem(storage);setPending(null);setMessage(notes[e.code]??'Operation declined. Check the saved revision.');}else setMessage('Original result unavailable. Confirm again to retry the same request.');}}
  finally{lock.current=false;if(mounted.current)setBusy(false);}
 }
 async function discardLegacy(){
  if(!params||!pending||pending.command||lock.current||pending.hostEntity!==params.hostEntity||pending.hostSite!==params.hostSite||pending.hostWarehouse!==params.hostWarehouse)return;
  if(!window.confirm('Discard only the old local tracking record if the server still has no record? Inspect saved drafts before creating a replacement.'))return;
  lock.current=true;setBusy(true);
  try{const v=await post('/api/hft/phase1-direct',{action:'RECONCILE',requestId:pending.requestId,...params});if(!mounted.current)return;if(v.state==='NOT_FOUND'){sessionStorage.removeItem(storage);setPending(null);setEditor(null);setRefresh(n=>n+1);setMessage('Old local tracking removed after server returned not found. Inspect saved drafts.');}else setMessage('Original request may have committed. Confirm it before continuing.');}catch{if(mounted.current)setMessage('Cannot confirm old request.');}finally{lock.current=false;if(mounted.current)setBusy(false);}
 }
 function exportReceipt(x:Saved){
  const d=x.record.document;
  if(!x.record.picks?.length||!x.record.releaseId)return;
  downloadWorkbook('HFT-OS-Dispatch-'+x.code,['Status','Stock posting ID','Posted at','Draft reference','Revision','Document type','Invoice no.','Invoice date','Locked revision','Invoice lock ID','Challan no.','Challan date','From','To','Destination','Transport mode','Vehicle','External e-way bill reference (unverified)','Line','Item name','Item code','Version','Quantity','UOM','Bin','Batch','Serial','Movement ID'],
    x.record.picks.map(l=>['DISPATCHED - INTERNAL STOCK RECORD',x.record.releaseId!,x.record.releasedAt??'',x.code,String(x.record.revision),d.documentType,d.documentNumber,d.documentDate,x.record.invoice?.revision??'',x.record.invoice?.lockId??'',x.record.challan?.number??'',x.record.challan?.date??'',d.consignorName,d.consigneeName,d.consigneeAddress,d.transportMode,d.vehicleNo,d.ewayBillNo,String(l.line),l.name,l.code,l.productVersion,humanQty(l.quantityMicro),l.uom,l.locationId,l.batch,l.serial,l.requestId]));
 }
 function exportDraft(x:Saved){const d=x.record.document,keys=Object.keys(documentFields) as DraftField[];downloadWorkbook('HFT-OS-Dispatch-DRAFT-'+x.code,['Status','Reference','Revision',...keys.map(k=>titles[k]),'Item name','Item code','Version','UOM','Tracking','Quantity','HSN','Taxable value','Tax details','Planned batch','Planned serial'],d.lines.map(l=>['DRAFT - NOT FOR TRANSPORT',x.code,String(x.record.revision),...keys.map(k=>d[k]),l.itemName,l.itemCode,l.productVersion,l.uom,l.tracking,l.quantity,l.hsn,l.taxableValue,l.taxDetails,l.batch,l.serial]));}
 const disabled=busy||!!pending;
 return <WorkspaceShell session={ctx} title="Dispatch documents" section="Operations / Dispatch documents" description="Outward tax invoices and linked delivery challans" active="/stores/dispatch" links={accountNavigation(!!ctx?.registrationWarehouses.length)}>
 <div className={s.stack}><div className={s.notice} role="status">{message}</div><section className="panel"><h2>Invoice to dispatch</h2><ol className={css.steps}><li>Save outward invoice</li><li>Review and lock</li><li>Create delivery challan</li><li>Issue stock and print</li></ol><p>Singapore test only. Record any existing e-way bill on the invoice. Official e-way bill generation is scheduled for Phase 2. <a href="https://ewaybillgst.gov.in/" target="_blank" rel="noreferrer">Official e-way bill portal</a>.</p></section>
 {ctx&&scope&&<><section className="panel"><label>Warehouse<select value={selected} disabled={busy||editing} onChange={e=>{setRows([]);setItems([]);setCanPost(false);setSelected(e.target.value);setEditor(null);setOffset(0);}}>{scopes.map(x=><option key={key(x)} value={key(x)}>{x.legalEntityId} / {x.siteId} / {x.warehouseId}</option>)}</select></label>
 {pending&&<div className={s.notice}>Original request requires confirmation. <button type="button" disabled={busy||pending.hostEntity!==he||pending.hostSite!==hs||pending.hostWarehouse!==hw} onClick={()=>void reconcile()}>Confirm / retry original document save</button>{!pending.command&&<button type="button" disabled={busy||pending.hostEntity!==he||pending.hostSite!==hs||pending.hostWarehouse!==hw} onClick={()=>void discardLegacy()}>Clear legacy tracking after verification</button>}</div>}
 <form className={s.form+' '+s.searchRow} onSubmit={e=>{e.preventDefault();setFilter(query.trim());setOffset(0);setRefresh(x=>x+1);}}><label>Search invoice, challan, consignee or e-way bill<input value={query} maxLength={80} onChange={e=>setQuery(e.target.value)}/></label><button>Search / refresh</button></form>
 <div className={s.actions}>
 {canPost&&<button className={s.primary} type="button" disabled={disabled||editing} onClick={beginInvoice}>New outward invoice</button>}</div>
 <div className={s.tableWrap}><table><thead><tr><th>Invoice / date</th><th>Consignee</th><th>Challan</th><th>Stage</th><th>Actions</th></tr></thead><tbody>
 {!rows.length&&<tr><td colSpan={5}>No saved invoices or dispatches in this view.</td></tr>}
 {rows.map(x=>{
  const r=x.record,d=r.document,invoice=d.documentType==='TAX_INVOICE',m=disabled||editing;
  return <tr key={x.code}><td><strong>{d.documentNumber||x.code}</strong><br/>{d.documentDate}<br/><small>{x.code} · r{r.revision}</small></td>
   <td>{d.consigneeName}<br/><small>{d.placeOfSupply}</small></td>
   <td>{r.challan?.number??(r.state==='CHALLAN_READY'?'Number on issue':'—')}<br/>{r.challan?.date}</td>
   <td><b>{{DRAFT:'Draft',LOCKED:'Invoice locked',CHALLAN_READY:'Challan ready',DISPATCHED:'Dispatched'}[r.state]}</b>{d.ewayBillNo&&<small><br/>EWB {d.ewayBillNo} · unverified</small>}</td>
   <td><div className={s.actions}>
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
 })}</tbody></table></div>{more&&<button onClick={()=>setOffset(x=>x+100)}>Next page</button>}{offset>0&&<button onClick={()=>setOffset(0)}>First page</button>}</section>
 {review&&<dialog className={css.invoiceDialog} aria-label="Outward invoice" ref={el=>{if(el&&!el.open)el.showModal();}} onCancel={()=>setReview(null)}>
  <h2>Outward tax invoice · {review.record.document.documentNumber}</h2>
  <p>{review.record.invoice?'Locked revision '+review.record.invoice.revision+' · '+review.record.invoice.lockedBy+' · '+review.record.invoice.lockedAt:'Draft · r'+review.record.revision}</p>
  <ChallanReview doc={review.record.document} invoiceView/>
  {review.record.challan&&<p>Delivery challan {review.record.challan.number} · {review.record.challan.date}</p>}
  {review.record.state==='DRAFT'&&<p className={css.note}>Check names, addresses, transport and all invoice lines. Locking freezes this revision for one full dispatch. It does not deduct stock.</p>}
  <div className={s.actions}>{canPost&&review.record.state==='DRAFT'&&<button disabled={disabled} className={s.primary} onClick={()=>advance(review,'LOCK_INVOICE')}>Lock invoice</button>}<button onClick={()=>setReview(null)}>Close</button></div>
 </dialog>}
 {editor&&<section ref={formRef} className={'panel '+s.editPanel}><h2>Outward tax invoice draft</h2>
 <p className={css.note}>Enter invoice and transport details once. The challan will use the locked invoice. Enter GSTIN or UIN for registered parties. Use a zero rate for an applicable zero tax amount.</p><form className={s.form} onSubmit={e=>{e.preventDefault();void save();}}><div className={css.fields}>
 {(Object.keys(documentFields) as DraftField[]).filter(k=>k!=='documentType').map(k=>{
   const required=['documentNumber','documentDate','consignorName','consignorAddress','consigneeName','consigneeAddress','movementReason','placeOfSupply','transportMode'].includes(k);
   return <label key={k}>{titles[k]}{required?' *':''}
    {k==='transportMode'?<select required disabled={disabled} value={editor.document[k]==='NOT_DECIDED'?'':editor.document[k]} onChange={e=>field(k,e.target.value)}>
      <option value="">Choose transport mode</option>{['ROAD','RAIL','AIR','SHIP'].map(v=><option key={v}>{v}</option>)}</select>:
     <input disabled={disabled} required={required} type={dates.includes(k)?'date':'text'} maxLength={k==='documentNumber'?16:documentFields[k]} value={editor.document[k]} onChange={e=>field(k,k.endsWith('Gstin')?e.target.value.toUpperCase():e.target.value)}/>}
    </label>;
 })}</div>
 <div className={s.commandBar}><label>Find active item or SFG<input value={itemQuery} maxLength={80} onChange={e=>setItemQuery(e.target.value)}/></label><button type="button" disabled={disabled} onClick={()=>setItemSearch(itemQuery.trim())}>Find item</button></div>
 <h3>Invoice lines</h3>{editor.document.lines.map((l,i)=><div key={i} className={s.workbookPanel+' '+css.line}><label>Item name / identity<select required disabled={disabled} value={l.itemCode?JSON.stringify([l.itemCode,l.productVersion]):''} onChange={e=>{const x=items.find(x=>itemKey(x)===e.target.value);if(x)line(i,{itemCode:x.code,productVersion:x.productVersion,uom:x.uom,batch:'',serial:''});}}><option value="">Select actual active item identity</option>{l.itemCode&&!items.some(x=>itemKey(x)===JSON.stringify([l.itemCode,l.productVersion]))&&<option value={JSON.stringify([l.itemCode,l.productVersion])}>{l.itemCode} / {l.productVersion}</option>}{items.map(x=><option key={itemKey(x)} value={itemKey(x)}>{x.description} — {x.code} / {x.productVersion}</option>)}</select></label><p>UOM: {l.uom||'Select item'}</p>{(Object.keys(lineTitles) as (keyof typeof lineTitles)[]).filter(k=>!['batch','serial','taxDetails'].includes(k)).map(k=><label key={k}>{k==='taxableValue'?'Taxable line value (INR)':lineTitles[k]}{' *'}<input disabled={disabled} required value={l[k]} maxLength={lineFields[k]} onChange={e=>line(i,{[k]:e.target.value})}/></label>)}{<TaxInputs disabled={disabled} line={l} change={taxDetails=>line(i,{taxDetails})}/>}<button type="button" disabled={disabled||editor.document.lines.length===1} onClick={()=>setEditor(e=>e?{...e,document:{...e.document,lines:e.document.lines.filter((_,j)=>i!==j)}}:null)}>Remove line</button></div>)}
 {<DraftTotals doc={editor.document}/>}
 <div role="status">{message}</div>
 <div className={s.actions}><button type="button" disabled={disabled||editor.document.lines.length>=12} onClick={()=>setEditor(e=>e?{...e,document:{...e.document,lines:[...e.document.lines,{...emptyDispatchLine(),taxDetails:'IGST::0'}]}}:null)}>Add document line</button><button className={s.primary} disabled={disabled}>Save invoice draft</button><button type="button" disabled={busy} onClick={()=>setEditor(null)}>Cancel</button></div></form></section>}
 <section className="panel"><h2>Stock and handover</h2><p>One locked invoice covers one full dispatch. At issue, scan or type each serial and choose the actual batch and bin for other tracked items. Print from the posted row.</p><Link href="/stores/issue">Internal material issue</Link> · <Link href="/stores/direct">Inventory & Stores</Link></section></>}
 </div></WorkspaceShell>;
}
