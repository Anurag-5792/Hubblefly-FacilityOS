'use client';
import {challanCheck,purposes,type IssuedChallan} from '../../../lib/hft/stores/challan';
import {ChallanPrint,TaxInputs,DraftTotals} from './challan';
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
type Saved={code:string;record:{revision:number;state:'DRAFT'|'DISPATCHED';stockChanged:boolean;challan?:IssuedChallan;releaseId?:string;releasedAt?:string;picks?:PostedLine[];externalEwayBillStatus:string;document:Omit<DispatchDocument,'lines'>&{lines:(DispatchLine&{itemName:string;tracking:string})[]}}};
type Pending={requestId:string;hostEntity:string;hostSite:string;hostWarehouse:string;actorEntity?:string;actorEmployee?:string;command?:{code:string;expectedVersion:string;payload:string}};
const key=(x:Scope)=>JSON.stringify([x.legalEntityId,x.siteId,x.warehouseId]),itemKey=(x:Item)=>JSON.stringify([x.code,x.productVersion]),storage='hf156.dispatch.pending';
const titles:Record<DraftField,string>={documentType:'Document type',documentNumber:'Actual challan / invoice number (if assigned)',documentDate:'Document date',consignorName:'Consignor legal name',consignorAddress:'Consignor address',consignorGstin:'Consignor GSTIN (if applicable)',consigneeName:'Consignee legal name',consigneeAddress:'Delivery address',consigneeGstin:'Consignee GSTIN / UIN',placeOfSupply:'Place of supply',movementReason:'Reason for movement',transportMode:'Transport mode',transporterName:'Transporter name',transporterId:'Transporter ID',vehicleNo:'Vehicle registration',transportDocumentNo:'LR / transport document number',transportDocumentDate:'Transport document date',ewayBillNo:'Existing e-way bill number',ewayBillDate:'E-way bill date',ewayBillValidUntil:'Recorded validity date',movementReference:'Planned movement / external reference',remarks:'Remarks'};
const dates=['documentDate','transportDocumentDate','ewayBillDate','ewayBillValidUntil'];
const lineTitles={quantity:'Planned quantity',hsn:'HSN code',taxableValue:'Taxable value (INR)',taxDetails:'Tax rates and amounts / details',batch:'Planned batch',serial:'Planned serial'} as const;
class Failure extends Error{constructor(readonly status:number,readonly code:string){super(code);}}
async function post(path:string,p:unknown,signal?:AbortSignal){const r=await fetch(path,{method:'POST',credentials:'same-origin',cache:'no-store',headers:{'Content-Type':'application/json'},body:JSON.stringify(p),signal});const v=await r.json();if(!r.ok)throw new Failure(r.status,String(v.code??'SOURCE_UNAVAILABLE'));return v;}
export default function DispatchWorkspace(){
 const [canPost,setCanPost]=useState(false);
 const [ctx,setCtx]=useState<ProductContext|null>(null),[scopes,setScopes]=useState<Scope[]>([]),[selected,setSelected]=useState(''),[rows,setRows]=useState<Saved[]>([]),[items,setItems]=useState<Item[]>([]),[query,setQuery]=useState(''),[filter,setFilter]=useState(''),[offset,setOffset]=useState(0),[more,setMore]=useState(false),[refresh,setRefresh]=useState(0),[itemQuery,setItemQuery]=useState(''),[itemSearch,setItemSearch]=useState(''),[editor,setEditor]=useState<{code:string;revision:number;document:DispatchDocument}|null>(null),[pending,setPending]=useState<Pending|null>(null),[busy,setBusy]=useState(false),[message,setMessage]=useState('Checking dispatch preparation access…');
 const lock=useRef(false),mounted=useRef(true);const scope=scopes.find(x=>key(x)===selected),he=scope?.legalEntityId,hs=scope?.siteId,hw=scope?.warehouseId;
 const params=scope?{hostEntity:scope.legalEntityId,hostSite:scope.siteId,hostWarehouse:scope.warehouseId}:null;
 useEffect(()=>{mounted.current=true;const c=new AbortController();try{const raw=sessionStorage.getItem(storage);if(raw)setPending(JSON.parse(raw));}catch{setMessage('Original operation tracking unavailable.');}
  loadProductContext(c.signal).then(a=>{if(!a?.phase1DirectEnabled)throw Error('Sign in to a permitted dispatch workspace.');const list:Scope[]=[];const add=(x:Scope)=>{if(!list.some(y=>key(y)===key(x)))list.push(x);};
   for(const w of a.registrationWarehouses)add({legalEntityId:a.legalEntityId,siteId:a.siteId,warehouseId:w});for(const x of a.scopes)if(x.permissions.includes('stores.transfer'))add({legalEntityId:a.legalEntityId,siteId:a.siteId,warehouseId:x.warehouseId});for(const x of a.sharedScopes??[])if((x.roles??[x.role]).includes('STORES_IN_CHARGE'))add(x);
   if(!list.length)throw Error('No authorized dispatch scope.');if(!c.signal.aborted){setCtx(a);setScopes(list);setSelected(key(list[0]));}
  }).catch(e=>{if(!c.signal.aborted)setMessage(e.message);});return()=>{mounted.current=false;c.abort();};},[]);
 useEffect(()=>{if(!ctx)return;const t=setTimeout(()=>{setCtx(null);setScopes([]);setRows([]);setEditor(null);setItems([]);setMessage('Session expired. Sign in again.');},Math.max(0,ctx.expiresAt*1000-Date.now()));return()=>clearTimeout(t);},[ctx]);
 useEffect(()=>{if(!he||!hs||!hw)return;const c=new AbortController();setRows([]);setMore(false);setMessage('Loading document preparations…');post('/api/hft/phase1-direct',{action:'DISPATCH_DRAFT_LIST',hostEntity:he,hostSite:hs,hostWarehouse:hw,query:filter,offset:String(offset)},c.signal).then(v=>{if(c.signal.aborted)return;if(v.state!=='DISPATCH_DRAFTS_VERIFIED'||!Array.isArray(v.rows)||v.rows.length>101)throw Error('Document list unavailable.');setCanPost(v.canPost===true);setRows(v.rows.slice(0,100));setMore(v.rows.length>100);setMessage('Check dispatch status before handing over goods. Only posted dispatches reduce stock.');}).catch(()=>{if(!c.signal.aborted)setMessage('Dispatch documents unavailable or access denied.');});return()=>c.abort();},[he,hs,hw,filter,offset,refresh]);
 useEffect(()=>{if(!he||!hs||!hw)return;const c=new AbortController();setItems([]);post('/api/hft/phase1-inventory',{action:'CATALOG',hostEntity:he,hostSite:hs,hostWarehouse:hw,query:itemSearch},c.signal).then(v=>{if(!c.signal.aborted&&v.state==='CATALOG_VERIFIED'&&Array.isArray(v.items))setItems(v.items.slice(0,100));}).catch(()=>{if(!c.signal.aborted)setMessage('Item lookup unavailable.');});return()=>c.abort();},[he,hs,hw,itemSearch]);
 const creating=editor?.document.documentType==='ISSUE_CHALLAN';
 const supply=editor?.document.movementReason==='Notified supply';
 const formRef=useRef<HTMLElement>(null),editing=!!editor;
 useEffect(()=>{if(editing)formRef.current?.scrollIntoView({block:'start'});},[editing]);
 function beginChallan(){
  const d=emptyDispatchDocument();
  setEditor({code:'DC-'+crypto.randomUUID().slice(0,12).toUpperCase(),revision:0,document:{...d,documentType:'ISSUE_CHALLAN',lines:[{...emptyDispatchLine(),taxDetails:'NONE'}]}});
 }
 function reason(v:string){
  setEditor(e=>e?{...e,document:{...e.document,movementReason:v,lines:e.document.lines.map(l=>({...l,taxDetails:v==='Notified supply'?'IGST::0':'NONE'}))}}:null);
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
  lock.current=true;setBusy(true);const p:Pending={requestId:crypto.randomUUID(),...params,actorEntity:ctx.legalEntityId,actorEmployee:ctx.employeeId,command:{code:editor.code,expectedVersion:String(editor.revision),payload:JSON.stringify(doc)}};
  try{if(sessionStorage.getItem(storage)){setMessage('Resolve the previous operation first.');return;}sessionStorage.setItem(storage,JSON.stringify(p));setPending(p);
   const v=await post('/api/hft/phase1-direct',{action:'DISPATCH_DRAFT_SAVE',kind:'DISPATCH_DOCUMENT',...p.command,requestId:p.requestId,...params});
   if(!mounted.current)return;if(v.state!=='COMMITTED'||v.durable!==true||v.requestId!==p.requestId||v.kind!=='DISPATCH_DOCUMENT'||v.code!==editor.code||v.after?.revision!==editor.revision+1||v.after?.state!=='DRAFT'||v.after?.stockChanged!==false)throw Error('Original save unconfirmed.');
   sessionStorage.removeItem(storage);setPending(null);setEditor(null);setRefresh(n=>n+1);setMessage('Dispatch preparation committed. No inventory posting or government issuance.');
  }catch(e){if(!mounted.current)return;if(e instanceof Failure&&([400,401,403,413,415,422].includes(e.status)||e.code==='HF132_REVISION_OR_DUPLICATE')){sessionStorage.removeItem(storage);setPending(null);setMessage('Save denied or revision changed. Refresh and review.');}else setMessage('Original save may have committed. Confirm its result before resubmitting.');}finally{lock.current=false;if(mounted.current)setBusy(false);}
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
   if(v.state==='COMMITTED'&&v.requestId===pending.requestId&&v.kind==='DISPATCH_DOCUMENT'&&(!pending.command||(v.code===pending.command.code&&v.after?.revision===Number(pending.command.expectedVersion)+1&&v.after?.state==='DRAFT'&&v.after?.stockChanged===false))){
    sessionStorage.removeItem(storage);setPending(null);setEditor(null);setRefresh(n=>n+1);setMessage('Original document save confirmed.');
   }else setMessage('Original result not confirmed. Do not create a duplicate draft.');
  }catch(e){if(mounted.current){if(e instanceof Failure&&e.code==='HF132_REVISION_CONFLICT'){setMessage('The original revision is no longer current. Confirm the original result and inspect the latest saved draft.');}else setMessage('Original result unavailable. Confirm again to retry the same request.');}}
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
  downloadWorkbook('HFT-OS-Dispatch-'+x.code,['Status','Stock posting ID','Posted at','Draft reference','Revision','Document type','Document no.','Date','From','To','Destination','Transport mode','Vehicle','External e-way bill reference (unverified)','Line','Item name','Item code','Version','Quantity','UOM','Bin','Batch','Serial','Movement ID'],
    x.record.picks.map(l=>['DISPATCHED - INTERNAL STOCK RECORD',x.record.releaseId!,x.record.releasedAt??'',x.code,String(x.record.revision),d.documentType,x.record.challan?.number??d.documentNumber,x.record.challan?.date??d.documentDate,d.consignorName,d.consigneeName,d.consigneeAddress,d.transportMode,d.vehicleNo,d.ewayBillNo,String(l.line),l.name,l.code,l.productVersion,humanQty(l.quantityMicro),l.uom,l.locationId,l.batch,l.serial,l.requestId]));
 }
 function exportDraft(x:Saved){const d=x.record.document,keys=Object.keys(documentFields) as DraftField[];downloadWorkbook('HFT-OS-Dispatch-DRAFT-'+x.code,['Status','Reference','Revision',...keys.map(k=>titles[k]),'Item name','Item code','Version','UOM','Tracking','Quantity','HSN','Taxable value','Tax details','Planned batch','Planned serial'],d.lines.map(l=>['DRAFT - NOT FOR TRANSPORT',x.code,String(x.record.revision),...keys.map(k=>d[k]),l.itemName,l.itemCode,l.productVersion,l.uom,l.tracking,l.quantity,l.hsn,l.taxableValue,l.taxDetails,l.batch,l.serial]));}
 const disabled=busy||!!pending;
 return <WorkspaceShell session={ctx} title="Dispatch documents" section="Operations / Dispatch documents" description="Create a delivery challan or record an existing transport document." active="/stores/dispatch" links={accountNavigation(!!ctx?.registrationWarehouses.length)}>
 <div className={s.stack}><div className={s.notice} role="status">{message}</div><section className="panel"><h2>Delivery challans and dispatch</h2><p>Save a draft, review the stock and confirm dispatch to issue a numbered test challan. Reprint any posted challan from the register.</p><p>For an existing challan or invoice, use New dispatch preparation. E-way bill references are recorded manually. Government API generation is not connected. <a href="https://ewaybillgst.gov.in/" target="_blank" rel="noreferrer">Official e-way bill portal</a>.</p></section>
 {ctx&&scope&&<><section className="panel"><label>Warehouse<select value={selected} disabled={busy||editing} onChange={e=>{setRows([]);setItems([]);setCanPost(false);setSelected(e.target.value);setEditor(null);setOffset(0);}}>{scopes.map(x=><option key={key(x)} value={key(x)}>{x.legalEntityId} / {x.siteId} / {x.warehouseId}</option>)}</select></label>
 {pending&&<div className={s.notice}>Original request requires confirmation. <button type="button" disabled={busy||pending.hostEntity!==he||pending.hostSite!==hs||pending.hostWarehouse!==hw} onClick={()=>void reconcile()}>Confirm / retry original document save</button>{!pending.command&&<button type="button" disabled={busy||pending.hostEntity!==he||pending.hostSite!==hs||pending.hostWarehouse!==hw} onClick={()=>void discardLegacy()}>Clear legacy tracking after verification</button>}</div>}
 <form className={s.form+' '+s.searchRow} onSubmit={e=>{e.preventDefault();setFilter(query.trim());setOffset(0);setRefresh(x=>x+1);}}><label>Search reference, document number, consignee or e-way bill<input value={query} maxLength={80} onChange={e=>setQuery(e.target.value)}/></label><button>Search / refresh</button></form>
 <div className={s.actions}>
 {canPost&&<button className={s.primary} type="button" disabled={disabled||editing} onClick={beginChallan}>Create delivery challan</button>}
 <button type="button" disabled={disabled||editing} onClick={()=>setEditor({code:'',revision:0,document:emptyDispatchDocument()})}>New dispatch preparation</button></div>
 <div className={s.tableWrap}><table><thead><tr><th>Internal reference</th><th>Document</th><th>Consignee</th><th>Movement reason</th><th>E-way bill reference</th><th>Status</th><th>Actions</th></tr></thead><tbody>{!rows.length&&<tr><td colSpan={7}>No saved dispatch preparations in this view.</td></tr>}{rows.map(x=><tr key={x.code}><td>{x.code} · r{x.record.revision}</td><td>{x.record.document.documentType==='ISSUE_CHALLAN'?<><b>{x.record.challan?.number||'Delivery challan'}</b><br/>{x.record.challan?.date||'Number at dispatch'}</>:x.record.document.documentType+' / '+(x.record.document.documentNumber||'Not assigned')}</td><td>{x.record.document.consigneeName}</td><td>{x.record.document.movementReason}</td><td>{x.record.document.ewayBillNo||'Not recorded'}</td><td>{x.record.state==='DISPATCHED'?'Dispatched':'Draft'} · {x.record.externalEwayBillStatus.replaceAll('_',' ')}</td><td>{x.record.state==='DISPATCHED'?<><button type="button" onClick={()=>exportReceipt(x)}>Export stock receipt</button>{x.record.document.documentType==='ISSUE_CHALLAN'?<ChallanPrint record={x.record} code={x.code} scope={scope}/>:<DispatchPrint receipt={x.record} code={x.code} warehouse={[scope.legalEntityId,scope.siteId,scope.warehouseId].join(" / ")}/>}</>:<>
 <button type="button" disabled={disabled||editing} onClick={()=>edit(x)}>Edit draft</button><button type="button" onClick={()=>exportDraft(x)}>Export draft</button>
 {canPost&&<StockCompletion key={selected+x.code+x.record.revision} mode="SHIP" challan={x.record.document.documentType==='ISSUE_CHALLAN'?x.record.document:undefined} scope={scope} actor={ctx.legalEntityId+'/'+ctx.employeeId} code={x.code} revision={String(x.record.revision)} disabled={disabled||!!editor} onPosted={()=>{setRows([]);setRefresh(n=>n+1);}}/>}
 </>}</td></tr>)}</tbody></table></div>{more&&<button onClick={()=>setOffset(x=>x+100)}>Next page</button>}{offset>0&&<button onClick={()=>setOffset(0)}>First page</button>}</section>
 {editor&&<section ref={formRef} className={'panel '+s.editPanel}><h2>{creating?'Delivery challan draft':editor.revision?'Edit dispatch preparation':'New dispatch preparation'}</h2>
 {creating&&<p className={css.note}>Singapore test only. The server assigns the number and India date when you issue the challan and post dispatch. Enter GSTIN or UIN for registered parties. Confirm the movement type and any tax treatment with Accounts.</p>}<form className={s.form} onSubmit={e=>{e.preventDefault();void save();}}><div className={css.fields}><label>Internal draft reference<input required maxLength={128} disabled={disabled||editor.revision>0} value={editor.code} onChange={e=>setEditor(x=>x?{...x,code:e.target.value}:null)}/></label>
 {(Object.keys(documentFields) as DraftField[]).filter(k=>!creating||!['documentType','documentNumber','documentDate'].includes(k)).map(k=>{
   const required=['consignorName','consignorAddress','consigneeName','consigneeAddress','movementReason'].includes(k)||creating&&(k==='placeOfSupply'||k==='movementReference'&&supply||k==='remarks'&&editor.document.movementReason==='Other than supply');
   const caption=creating&&supply&&k==='movementReference'?'Notification reference':titles[k];
   const options=k==='documentType'?['DELIVERY_CHALLAN','TAX_INVOICE','OTHER']:k==='transportMode'?['ROAD','RAIL','AIR','SHIP',...(creating?[]:['NOT_DECIDED'])]:null;
   return <label key={k}>{caption}{required?' *':''}
    {creating&&k==='movementReason'?<select required value={editor.document[k]} disabled={disabled} onChange={e=>reason(e.target.value)}><option value="">Select movement type</option>{purposes.map(v=><option key={v}>{v}</option>)}</select>:
     options?<select required disabled={disabled} value={creating&&editor.document[k]==='NOT_DECIDED'?'':editor.document[k]} onChange={e=>field(k,e.target.value)}>
      {creating&&<option value="">Choose transport mode</option>}{options.map(v=><option key={v}>{v}</option>)}</select>:
     <input disabled={disabled} required={required} type={dates.includes(k)?'date':'text'} maxLength={k==='documentNumber'&&editor.document.documentType==='DELIVERY_CHALLAN'?16:documentFields[k]} value={editor.document[k]} onChange={e=>field(k,k.endsWith('Gstin')?e.target.value.toUpperCase():e.target.value)}/>}
    </label>;
 })}</div>
 <div className={s.commandBar}><label>Find active item or SFG<input value={itemQuery} maxLength={80} onChange={e=>setItemQuery(e.target.value)}/></label><button type="button" disabled={disabled} onClick={()=>setItemSearch(itemQuery.trim())}>Find item</button></div>
 <h3>Planned document lines</h3>{editor.document.lines.map((l,i)=><div key={i} className={s.workbookPanel+' '+css.line}><label>Item name / identity<select required disabled={disabled} value={l.itemCode?JSON.stringify([l.itemCode,l.productVersion]):''} onChange={e=>{const x=items.find(x=>itemKey(x)===e.target.value);if(x)line(i,{itemCode:x.code,productVersion:x.productVersion,uom:x.uom,batch:'',serial:''});}}><option value="">Select actual active item identity</option>{l.itemCode&&!items.some(x=>itemKey(x)===JSON.stringify([l.itemCode,l.productVersion]))&&<option value={JSON.stringify([l.itemCode,l.productVersion])}>{l.itemCode} / {l.productVersion}</option>}{items.map(x=><option key={itemKey(x)} value={itemKey(x)}>{x.description} — {x.code} / {x.productVersion}</option>)}</select></label><p>UOM: {l.uom||'Select item'}</p>{(Object.keys(lineTitles) as (keyof typeof lineTitles)[]).filter(k=>!creating||k!=='taxDetails').map(k=><label key={k}>{creating&&k==='taxableValue'?'Taxable line value (INR)':lineTitles[k]}{creating&&['hsn','quantity','taxableValue'].includes(k)?' *':''}<input disabled={disabled} required={k==='quantity'||creating&&(k==='hsn'||k==='taxableValue')} value={l[k]} maxLength={lineFields[k]} onChange={e=>line(i,{[k]:e.target.value})}/></label>)}{creating&&supply&&<TaxInputs disabled={disabled} line={l} change={taxDetails=>line(i,{taxDetails})}/>}<button type="button" disabled={disabled||editor.document.lines.length===1} onClick={()=>setEditor(e=>e?{...e,document:{...e.document,lines:e.document.lines.filter((_,j)=>i!==j)}}:null)}>Remove line</button></div>)}
 {creating&&<DraftTotals doc={editor.document}/>}
 <div role="status">{message}</div>
 <div className={s.actions}><button type="button" disabled={disabled||editor.document.lines.length>=12} onClick={()=>setEditor(e=>e?{...e,document:{...e.document,lines:[...e.document.lines,{...emptyDispatchLine(),taxDetails:creating?(supply?'IGST::0':'NONE'):''}]}}:null)}>Add document line</button><button className={s.primary} disabled={disabled}>Save dispatch draft</button><button type="button" disabled={busy} onClick={()=>setEditor(null)}>Cancel</button></div></form></section>}
 <section className="panel"><h2>Stock and handover</h2><p>Saving a draft leaves stock unchanged. Review dispatch matches each line to a bin, batch or serial. Post dispatch deducts stock and locks the record. Use the official portal for e-way bills. The stock receipt is for internal use.</p><Link href="/stores/issue">Internal material issue</Link> · <Link href="/stores/direct">Inventory & Stores</Link></section></>}
 </div></WorkspaceShell>;
}
