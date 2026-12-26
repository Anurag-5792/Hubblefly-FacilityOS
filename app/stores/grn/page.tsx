'use client';
import {scheduleSessionExpiry} from '../../session-expiry';
import SummaryCards from '../../summary-cards';
import Link from 'next/link';
import {WorkspaceShell,accountNavigation} from '../../workspace-shell';
import ui from '../../administration.module.css';
import {useCallback,useEffect,useRef,useState} from 'react';
import {formatQuantity} from '../../../lib/hft/domain/quantity.ts';
import styles from '../identity/identity.module.css';
type Context={state:string;legalEntityId:string;siteId:string;expiresAt:number;scopes:{warehouseId:string;permissions:string[]}[];grnWorkflowAvailable?:boolean;stockReadEnabled?:boolean;qrMediaEnabled?:boolean;masterReadEnabled?:boolean;employeeMasterEnabled?:boolean;governedMastersEnabled?:boolean;registrationWarehouses?:string[]};
type InvoiceLine={invoiceLineId:string;lineNo:number;itemCode:string;uom:string;controlType:string;authorizedMicro:string;receivedMicro:string;active:boolean;versions:string[]};
type Invoice={state:'VERIFIED_INVOICE_READ';invoiceId:string;supplierId:string;invoiceNumber:string;invoiceDate:string;lines:InvoiceLine[]};
type Qc={observationId:string;result:string;observedMicro:string;evidenceReference:string;evidenceSha256:string};
type GrnLine={lineNo:number;itemCode:string;productVersion:string;orderedMicro:string;acceptedMicro:string;invoiceLineId:string;uom:string;qc:Qc|null};
type Grn={state:'GRN_READ';grnId:string;invoiceId:string;supplierId:string;invoiceNumber:string;physicalReceiptId:string;documentStatus:string;lines:GrnLine[];durable:true;stockChanged:false;postingAuthorized:false};
type LineInput={version:string;quantity:string;include:boolean};
const decimal=(v:string)=>formatQuantity(BigInt(v));
class AccessError extends Error{constructor(message:string,readonly status:number){super(message);}}
async function post(path:string,p:unknown,signal?:AbortSignal):Promise<Record<string,unknown>>{
 const r=await fetch(path,{method:'POST',credentials:'same-origin',cache:'no-store',headers:{'Content-Type':'application/json'},body:JSON.stringify(p),signal});
 const data=await r.json();if(!r.ok)throw new AccessError(String(data.code??'HF105_SOURCE_UNAVAILABLE'),r.status);
 if(!data||typeof data!=='object'||Array.isArray(data))throw Error('HF105_RESPONSE_DENIED');return data;
}
function checkInvoice(r:Record<string,unknown>):Invoice{
 if(r.state!=='VERIFIED_INVOICE_READ'||r.stockChanged!==false||r.postingAuthorized!==false||typeof r.invoiceId!=='string'||!Array.isArray(r.lines)||r.lines.length>50)throw Error('HF105_INVOICE_READBACK_DENIED');
 const v=r as unknown as Invoice;for(const l of v.lines){if(typeof l.invoiceLineId!=='string'||!Array.isArray(l.versions)||!l.versions.every(x=>typeof x==='string')||typeof l.authorizedMicro!=='string'||! /^\d+$/.test(l.authorizedMicro)||typeof l.receivedMicro!=='string'||! /^\d+$/.test(l.receivedMicro))throw Error('HF105_INVOICE_READBACK_DENIED');}
 return v;
}
function checkDoc(r:Record<string,unknown>):Grn{
 if(r.state!=='GRN_READ'||r.durable!==true||r.stockChanged!==false||r.postingAuthorized!==false||typeof r.grnId!=='string'||!Array.isArray(r.lines)||r.lines.length>50)throw Error('HF105_GRN_READBACK_DENIED');
 const d=r as unknown as Grn;
 for(const l of d.lines){if(!Number.isSafeInteger(l.lineNo)||typeof l.orderedMicro!=='string'||! /^\d+$/.test(l.orderedMicro)||typeof l.acceptedMicro!=='string'||! /^\d+$/.test(l.acceptedMicro)||l.qc!==null&&(typeof l.qc?.observedMicro!=='string'||! /^\d+$/.test(l.qc.observedMicro)||!['PASS','FAIL'].includes(l.qc.result)))throw Error('HF105_GRN_READBACK_DENIED');}
 return d;
}
export default function GrnWorkflow(){
 const [ctx,setCtx]=useState<Context|null>(null),[warehouse,setWarehouse]=useState(''),[busy,setBusy]=useState(false),[status,setStatus]=useState('Checking employee access…');
 const [supplier,setSupplier]=useState(''),[invoiceNumber,setInvoiceNumber]=useState(''),[invoice,setInvoice]=useState<Invoice|null>(null),[inputs,setInputs]=useState<Record<string,LineInput>>({});
 const [physical,setPhysical]=useState(''),[reason,setReason]=useState(''),[digest,setDigest]=useState('');
 const [grnId,setGrnId]=useState(''),[doc,setDoc]=useState<Grn|null>(null),[lineNo,setLineNo]=useState(''),[observed,setObserved]=useState(''),[qcResult,setQcResult]=useState(''),[qcRef,setQcRef]=useState(''),[qcDigest,setQcDigest]=useState('');
 const [code,setCode]=useState(''),[recoveryId,setRecoveryId]=useState(''),[held,setHeld]=useState(false);
 const generation=useRef(0),lock=useRef(false),controller=useRef<AbortController|null>(null);
 const invalidate=useCallback(()=>{generation.current++;controller.current?.abort();lock.current=false;},[]);
 const clear=useCallback(()=>{setInvoice(null);setInputs({});setDoc(null);setGrnId('');setLineNo('');setObserved('');setQcResult('');setQcRef('');setQcDigest('');setSupplier('');setInvoiceNumber('');setPhysical('');setReason('');setDigest('');setCode('');},[]);
 useEffect(()=>{
  const ctl=new AbortController(),n=++generation.current;
  void post('/api/hft/employee-account',{action:'CONTEXT'},ctl.signal).then(r=>{
   if(ctl.signal.aborted||n!==generation.current)return;
   const c=r as unknown as Context;
   if(c.grnWorkflowAvailable!==true||!Array.isArray(c.scopes)||!c.scopes.every(x=>typeof x.warehouseId==='string'&&Array.isArray(x.permissions))||c.expiresAt<=Date.now()/1000)throw Error('HF105_CONTEXT_DENIED');
   setCtx(c);setWarehouse(c.scopes[0]?.warehouseId??'');setStatus(c.scopes.length?'Current employee scope verified.':'No assigned warehouse.');
  }).catch(()=>{if(!ctl.signal.aborted)setStatus('Sign in and obtain an admitted GRN workflow scope.');});
  return()=>{ctl.abort();invalidate();};
 },[invalidate]);
 useEffect(()=>{if(!ctx)return;return scheduleSessionExpiry(ctx.expiresAt,()=>{invalidate();setBusy(false);setCtx(null);clear();setStatus('Session expired. Sign in again.');});},[ctx,invalidate,clear]);
 const rights=ctx?.scopes.find(s=>s.warehouseId===warehouse)?.permissions??[];
 const prepare=rights.includes('grn.prepare'),inspect=rights.includes('qc.inspect');
 const usable=!!ctx&&ctx.expiresAt>Date.now()/1000&&rights.length>0;
 const selection=invoice?.lines.filter(l=>inputs[l.invoiceLineId]?.include)??[];
 const qcLine=doc?.lines.find(x=>String(x.lineNo)===lineNo);
 async function run(task:(call:(p:Record<string,unknown>)=>Promise<Record<string,unknown>>)=>Promise<void>,requestId?:string){
  if(!usable||lock.current||requestId&&held)return;
  lock.current=true;setBusy(true);const n=++generation.current,ctl=new AbortController();controller.current=ctl;
  if(requestId){setRecoveryId(requestId);setHeld(true);}
  const guard=()=>{if(ctl.signal.aborted||n!==generation.current||!ctx||ctx.expiresAt<=Date.now()/1000)throw Error('HF105_SESSION_CHANGED');};
  const call=async(p:Record<string,unknown>)=>{const result=await post('/api/hft/grn-workflow',{...p,warehouseId:warehouse},ctl.signal);guard();if(result.stockChanged!==false||result.postingAuthorized!==false)throw Error('HF105_RESPONSE_DENIED');return result;};
  try{await task(call);guard();if(requestId)setHeld(false);}
  catch(e){if(n!==generation.current)return;
   if(e instanceof AccessError&&e.status===401){setCtx(null);clear();}
   if(requestId&&e instanceof AccessError&&e.status===422)setHeld(false);
   setStatus(requestId&&(!(e instanceof AccessError)||e.status===409||e.status>=500)?'Outcome unconfirmed. Reconcile the original request; do not submit again. '+(e instanceof Error?e.message:''):e instanceof Error?e.message:'Request unavailable');
  }finally{if(n===generation.current){lock.current=false;setBusy(false);}}
 }
 function loadInvoice(){void run(async call=>{setInvoice(null);setInputs({});const v=checkInvoice(await call({action:'LOOKUP_INVOICE',supplierId:supplier,invoiceNumber}));setInvoice(v);setSupplier(v.supplierId);setInvoiceNumber(v.invoiceNumber);setStatus('Verified invoice loaded. Select actual delivery lines and versions.');});}
 function edit(id:string,change:Partial<LineInput>){setInputs(old=>({...old,[id]:{...(old[id]??{version:'',quantity:'',include:false}),...change}}));}
 function loadDoc(){void run(async call=>{setDoc(null);setLineNo('');const v=checkDoc(await call({action:'READ_GRN',grnId}));setDoc(v);setStatus('Canonical GRN and QC evidence read from database.');});}
 function create(){if(!invoice||!selection.length||!window.confirm('Save this actual delivery as a GRN draft? No stock or invoice receipt counter will change.'))return;
  const requestId=crypto.randomUUID();void run(async call=>{const out=await call({action:'CREATE_GRN',requestId,invoiceId:invoice.invoiceId,physicalReceiptId:physical,reason,evidenceSha256:digest,lines:selection.map(l=>({invoiceLineId:l.invoiceLineId,productVersion:inputs[l.invoiceLineId].version,quantity:inputs[l.invoiceLineId].quantity}))});
   if(out.state!=='REQUEST_RECORDED'||out.requestId!==requestId)throw Error('HF105_COMMIT_UNCONFIRMED');const v=checkDoc(out.document as Record<string,unknown>);setDoc(v);setGrnId(v.grnId);setInvoice(null);setInputs({});setPhysical('');setReason('');setDigest('');setStatus('GRN draft saved and independently read back. Stock unchanged.');},requestId);
 }
 function recordQc(){if(!doc||!qcLine||qcLine.qc||!window.confirm('Record this independent inspection observation? This does not authorize receipt or posting.'))return;
  const requestId=crypto.randomUUID();void run(async call=>{const out=await call({action:'RECORD_QC',requestId,grnId:doc.grnId,lineNo:Number(lineNo),observedQuantity:observed,result:qcResult,evidenceReference:qcRef,evidenceSha256:qcDigest});
   if(out.state!=='REQUEST_RECORDED'||out.requestId!==requestId)throw Error('HF105_COMMIT_UNCONFIRMED');const v=checkDoc(out.document as Record<string,unknown>);setDoc(v);setLineNo('');setObserved('');setQcResult('');setQcRef('');setQcDigest('');setStatus('QC observation recorded and independently read back. No stock release.');},requestId);
 }
 function reconcile(){void run(async call=>{const out=await call({action:'READ_REQUEST',requestId:recoveryId});if(out.state!=='REQUEST_RECORDED'||out.requestId!==recoveryId||typeof out.grnId!=='string')throw Error('HF105_RECONCILIATION_UNCONFIRMED');
  const v=checkDoc(await call({action:'READ_GRN',grnId:out.grnId}));setDoc(v);setGrnId(v.grnId);setHeld(false);setStatus('Original request found and current GRN read back. No retry performed.');});}
 function resolve(){if(!ctx||!code)return;void run(async call=>{
  const r=await post('/api/hft/qr-media',{action:'RESOLVE',warehouseId:warehouse,code},controller.current?.signal);
  if(controller.current?.signal.aborted||ctx.expiresAt<=Date.now()/1000||r.state!=='LABEL_RESOLVED'||r.stockChanged!==false||r.legalEntityId!==ctx.legalEntityId||r.siteId!==ctx.siteId||r.warehouseId!==warehouse||!r.fields||typeof r.fields!=='object')throw Error('HF105_SCAN_DENIED');
  const f=r.fields as Record<string,unknown>;
  if(r.kind==='INVOICE'&&prepare&&typeof f.supplierId==='string'&&typeof f.invoiceNumber==='string'){
   if(invoice&&(invoice.supplierId!==f.supplierId||invoice.invoiceNumber!==f.invoiceNumber))throw Error('HF105_SCAN_CONFLICT_CLEAR_INVOICE');
   const v=checkInvoice(await call({action:'LOOKUP_INVOICE',supplierId:f.supplierId,invoiceNumber:f.invoiceNumber}));setSupplier(v.supplierId);setInvoiceNumber(v.invoiceNumber);setInvoice(v);setCode('');setStatus('Registered invoice resolved and verified.');return;
  }
  if(r.kind==='GRN'&&typeof f.grnId==='string'){
   if(doc&&doc.grnId!==f.grnId)throw Error('HF105_SCAN_CONFLICT_CLEAR_GRN');
   const v=checkDoc(await call({action:'READ_GRN',grnId:f.grnId}));setDoc(v);setGrnId(v.grnId);setCode('');setStatus('Registered GRN resolved and loaded.');return;
  }
  if(['ITEM','BATCH','SERIAL'].includes(String(r.kind))&&invoice&&prepare&&typeof f.itemCode==='string'&&typeof f.productVersion==='string'){
   const matches=invoice.lines.filter(l=>l.itemCode===f.itemCode&&l.active&&l.versions.includes(f.productVersion as string));
   if(matches.length!==1)throw Error('HF105_SCAN_AMBIGUOUS_SELECT_INVOICE_LINE');
   const l=matches[0],existing=inputs[l.invoiceLineId];if(existing?.version&&existing.version!==f.productVersion)throw Error('HF105_SCAN_VERSION_CONFLICT');
   edit(l.invoiceLineId,{include:true,version:f.productVersion});setCode('');setStatus('Exact invoice item/version selected. Enter actual quantity; no stock inferred.');return;
  }
  throw Error('HF105_SCAN_KIND_OR_CONTEXT_UNAVAILABLE');
 });}
 return <WorkspaceShell title="Goods receipt and QC" section="Stores / GRN" description="Canonical invoice-linked drafts and inspection observations. Posting is not enabled here." active="/stores/grn" links={accountNavigation(!!ctx?.scopes.some(s=>s.permissions.includes('roles.read')),ctx?.masterReadEnabled===true&&!!ctx.registrationWarehouses?.length,ctx?.employeeMasterEnabled===true||!!ctx?.registrationWarehouses?.length,ctx?.governedMastersEnabled===true||ctx?.masterReadEnabled===true&&!!ctx.registrationWarehouses?.length,ctx?.qrMediaEnabled===true,ctx?.grnWorkflowAvailable===true,ctx?.stockReadEnabled===true&&ctx.scopes.some(x=>x.permissions.includes('stock.read')))}>
 {usable&&<SummaryCards label="Current receiving document summary" cards={[
  {label:'Loaded invoice lines',value:invoice?.lines.length??'—'},
  {label:'Loaded GRN lines',value:doc?.lines.length??'—'},
  {label:'QC observed lines',value:doc?doc.lines.filter(l=>l.qc!==null).length:'—'},
  {label:'Document status',value:doc?.documentStatus??'Not loaded'}
 ]}/>}
 <div className={ui.stack}>
 {!ctx&&<Link href="/employee/account">Open employee account</Link>}
 <p role="status" aria-live="polite">{status}</p>
 {ctx&&<section className="panel"><label>Assigned warehouse <select disabled={busy||held} value={warehouse} onChange={e=>{if((invoice||doc)&&!window.confirm('Discard unposted screen input and change warehouse?'))return;setWarehouse(e.target.value);clear();}}>{ctx.scopes.map(s=><option key={s.warehouseId}>{s.warehouseId}</option>)}</select></label></section>}
 {usable&&<section className="panel"><h2>Registered identity lookup</h2><label>Invoice, GRN or item label <input value={code} disabled={busy} maxLength={128} onChange={e=>setCode(e.target.value)} onKeyDown={e=>{if(e.key==='Enter'){e.preventDefault();resolve();}}}/></label><button type="button" disabled={busy||!code} onClick={resolve}>Resolve registered label</button><p>Scan preparation selects an existing identity only. No quantity or approval is inferred.</p></section>}
 {usable&&prepare&&<section className="panel"><h2>New GRN draft</h2><div className={styles.fields}><label>Supplier ID <input value={supplier} disabled={busy||!!invoice} onChange={e=>setSupplier(e.target.value)}/></label><label>Invoice number <input value={invoiceNumber} disabled={busy||!!invoice} onChange={e=>setInvoiceNumber(e.target.value)}/></label><button type="button" disabled={busy||!!invoice||!supplier||!invoiceNumber} onClick={loadInvoice}>Load verified invoice</button><button type="button" disabled={busy||!invoice} onClick={()=>{setInvoice(null);setInputs({});}}>Clear invoice selection</button></div>
 {invoice&&<><p>Invoice {invoice.invoiceNumber} · {invoice.invoiceDate}</p>{invoice.lines.map(l=>{
  const input=inputs[l.invoiceLineId]??{include:false,version:'',quantity:''};
  return <article className={styles.line} key={l.invoiceLineId}><label><input type="checkbox" checked={input.include} disabled={busy||!l.active||!l.versions.length} onChange={e=>edit(l.invoiceLineId,{include:e.target.checked})}/> Line {l.lineNo}: {l.itemCode} ({l.uom})</label><p>Invoice ceiling: {decimal(l.authorizedMicro)} · Already posted: {decimal(l.receivedMicro)} · {l.controlType}</p>{!l.active||!l.versions.length?<p>No active admitted item/version.</p>:<div className={styles.fields}><label>Product version, line {l.lineNo}<select disabled={busy||!input.include} value={input.version} onChange={e=>edit(l.invoiceLineId,{version:e.target.value})}><option value="">Select actual version</option>{l.versions.map(v=><option key={v}>{v}</option>)}</select></label><label>Actual delivered quantity, line {l.lineNo}<input disabled={busy||!input.include} inputMode="decimal" value={input.quantity} onChange={e=>edit(l.invoiceLineId,{quantity:e.target.value})}/></label></div>}</article>;
 })}<div className={styles.fields}><label>Physical delivery reference <input value={physical} disabled={busy} onChange={e=>setPhysical(e.target.value)}/></label><label>Delivery evidence SHA-256 <input value={digest} maxLength={64} disabled={busy} onChange={e=>setDigest(e.target.value)}/></label><label>Preparation reason <input value={reason} maxLength={500} disabled={busy} onChange={e=>setReason(e.target.value)}/></label></div>
 <button type="button" disabled={busy||held||!selection.length||selection.some(l=>!inputs[l.invoiceLineId].version||!inputs[l.invoiceLineId].quantity)||physical.length<2||reason.length<8||! /^[a-f0-9]{64}$/.test(digest)} onClick={create}>Save GRN draft</button></>}</section>}
 {usable&&<section className="panel"><h2>Persisted GRN and inspection</h2><div className={styles.fields}><label>Canonical GRN ID <input value={grnId} disabled={busy} onChange={e=>{setGrnId(e.target.value);setDoc(null);setLineNo('');}}/></label><button type="button" disabled={busy||!grnId} onClick={loadDoc}>Read saved GRN</button></div>
 {doc&&<><p>GRN {doc.grnId} · {doc.documentStatus} · Invoice {doc.invoiceNumber} · Delivery {doc.physicalReceiptId}</p>
 <div style={{overflowX:'auto'}}><table><thead><tr><th>Line</th><th>Item / version</th><th>Delivered</th><th>Posted</th><th>QC observation</th></tr></thead><tbody>{doc.lines.map(l=><tr key={l.lineNo}><td>{l.lineNo}</td><td>{l.itemCode} / {l.productVersion}</td><td>{decimal(l.orderedMicro)} {l.uom}</td><td>{decimal(l.acceptedMicro)} {l.uom}</td><td>{l.qc?l.qc.result+' · '+decimal(l.qc.observedMicro)+' · '+l.qc.evidenceReference:'Not recorded'}</td></tr>)}</tbody></table></div>
 {inspect&&doc.documentStatus==='DRAFT'&&<><h3>Record independent QC observation</h3><div className={styles.fields}><label>Uninspected line <select value={lineNo} disabled={busy} onChange={e=>setLineNo(e.target.value)}><option value="">Choose line</option>{doc.lines.filter(l=>!l.qc).map(l=><option key={l.lineNo} value={l.lineNo}>{l.lineNo} — {l.itemCode}/{l.productVersion}</option>)}</select></label><label>Observed quantity <input value={observed} inputMode="decimal" disabled={busy} onChange={e=>setObserved(e.target.value)}/></label><label>Observation result <select disabled={busy} value={qcResult} onChange={e=>setQcResult(e.target.value)}><option value="">Select outcome</option><option>PASS</option><option>FAIL</option></select></label><label>Inspection evidence reference <input value={qcRef} disabled={busy} onChange={e=>setQcRef(e.target.value)}/></label><label>Inspection evidence SHA-256 <input value={qcDigest} maxLength={64} disabled={busy} onChange={e=>setQcDigest(e.target.value)}/></label></div><button type="button" disabled={busy||held||!qcLine||!!qcLine.qc||!observed||!qcResult||qcRef.length<2||! /^[a-f0-9]{64}$/.test(qcDigest)} onClick={recordQc}>Record QC observation</button></>}
 <p>QC observation does not issue an approved receipt. Protected release and inventory posting remain separate.</p></>}</section>}
 {usable&&<section className="panel"><h2>Original request reconciliation</h2>{held&&<p role="alert">A write is held until the original outcome is reconciled. Do not create a replacement request.</p>}<label>Original request ID <input value={recoveryId} disabled={busy||held} onChange={e=>setRecoveryId(e.target.value)}/></label><button type="button" disabled={busy||!recoveryId} onClick={reconcile}>Reconcile original request</button></section>}
 </div></WorkspaceShell>;
}
