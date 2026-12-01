'use client';
import Link from 'next/link';
import {useCallback,useEffect,useRef,useState} from 'react';
import {formatQuantity} from '../../../lib/hft/domain/quantity.ts';
import {prepareIssuedReceive,assertReceiptSourceBatch} from '../../../lib/hft/stores/receipt-source-contract.ts';
import {receivingWrites} from '../../../lib/hft/stores/receiving-contract.ts';
import styles from '../identity/identity.module.css';
type Context={legalEntityId:string;siteId:string;expiresAt:number;scopes:{warehouseId:string;permissions:string[]}[];grnWorkflowAvailable?:boolean};
type InvoiceLine={itemCode:string;productVersion:string;uom:string;quantity:string};
type AdmittedInvoice={invoiceId:string;supplierId:string;invoiceNumber:string;invoiceDate:string;invoiceStatus:string;verified:boolean;evidenceSha256:string;lines:{invoiceLineId:string;lineNo:number;itemCode:string;productVersion:string;uom:string;quantityMicro:string}[]};
type Fragment={fragmentId:string;lineNo:number;fragmentKey:string;quantityMicro:string;batchNo:string;serialNo:string;inspectionId:string;revision:number;result:'PASS'|'FAIL';evidenceReference:string;reinspectionAuthorized:boolean;checked:boolean;released:boolean};
type Grn={grnId:string;documentStatus:string;lines:{lineNo:number;itemCode:string;productVersion:string;orderedMicro:string;uom:string;qc:unknown}[]};
const blank=()=>({itemCode:'',productVersion:'',uom:'',quantity:''});
const amount=(s:string)=>formatQuantity(BigInt(s));
class ApiError extends Error{constructor(message:string,readonly status:number){super(message);}}
async function post(path:string,p:unknown,signal?:AbortSignal):Promise<Record<string,unknown>>{
 const r=await fetch(path,{method:'POST',credentials:'same-origin',cache:'no-store',headers:{'Content-Type':'application/json'},body:JSON.stringify(p),signal});
 const x=await r.json();if(!r.ok)throw new ApiError(String(x.code??'HF106_SOURCE_UNAVAILABLE'),r.status);
 if(!x||typeof x!=='object'||Array.isArray(x))throw Error('HF106_RESPONSE_DENIED');return x;
}
function invoiceRead(x:Record<string,unknown>):AdmittedInvoice{
 if(x.state!=='INVOICE_ADMISSION_READ'||x.durable!==true||x.stockChanged!==false||x.postingAuthorized!==false||typeof x.invoiceId!=='string'||!Array.isArray(x.lines)||x.lines.length>50||!x.lines.every(l=>l&&typeof l.quantityMicro==='string'&&/^\d+$/.test(l.quantityMicro)))throw Error('HF106_INVOICE_READBACK_DENIED');return x as unknown as AdmittedInvoice;
}
function fragmentRead(x:Record<string,unknown>,grnId:string):Fragment[]{
 if(x.state!=='FRAGMENTS_READ'||x.grnId!==grnId||x.durable!==true||x.stockChanged!==false||x.postingAuthorized!==false||!Array.isArray(x.fragments)||x.fragments.length>500||!x.fragments.every(f=>f&&typeof f.quantityMicro==='string'&&/^\d+$/.test(f.quantityMicro)&&typeof f.fragmentId==='string'&&typeof f.inspectionId==='string'&&['PASS','FAIL'].includes(f.result)))throw Error('HF106_FRAGMENT_READBACK_DENIED');return x.fragments as Fragment[];
}
export default function Receiving(){
 const [ctx,setCtx]=useState<Context|null>(null),[warehouse,setWarehouse]=useState(''),[busy,setBusy]=useState(false),[status,setStatus]=useState('Checking current employee access…'),[held,setHeld]=useState(false),[original,setOriginal]=useState('');
 const [supplier,setSupplier]=useState(''),[supplierName,setSupplierName]=useState(''),[number,setNumber]=useState(''),[date,setDate]=useState(''),[lines,setLines]=useState<InvoiceLine[]>([blank()]),[invoiceId,setInvoiceId]=useState(''),[invoice,setInvoice]=useState<AdmittedInvoice|null>(null);
 const [grnId,setGrnId]=useState(''),[grn,setGrn]=useState<Grn|null>(null),[fragments,setFragments]=useState<Fragment[]>([]),[lineNo,setLineNo]=useState(''),[fragmentKey,setFragmentKey]=useState(''),[quantity,setQuantity]=useState(''),[batch,setBatch]=useState(''),[serial,setSerial]=useState(''),[qcResult,setQcResult]=useState(''),[reference,setReference]=useState('');
 const [receiptBatch,setReceiptBatch]=useState<Record<string,unknown>|null>(null),[destinations,setDestinations]=useState<Record<string,string>>({}),[receiptRequest,setReceiptRequest]=useState(''),[prepared,setPrepared]=useState('');
 const [selected,setSelected]=useState(''),[reason,setReason]=useState(''),[digest,setDigest]=useState(''),[label,setLabel]=useState('');
 const active=useRef(0),lock=useRef(false),abort=useRef<AbortController|null>(null);
 const invalidate=useCallback(()=>{active.current++;abort.current?.abort();lock.current=false;},[]);
 const reset=useCallback(()=>{setSupplier('');setSupplierName('');setNumber('');setDate('');setLines([blank()]);setInvoiceId('');setInvoice(null);setGrnId('');setGrn(null);setFragments([]);setLineNo('');setFragmentKey('');setQuantity('');setBatch('');setSerial('');setQcResult('');setReference('');setSelected('');setReason('');setDigest('');setLabel('');setReceiptBatch(null);setDestinations({});setPrepared('');},[]);
 useEffect(()=>{const ctl=new AbortController(),n=++active.current;void post('/api/hft/employee-account',{action:'CONTEXT'},ctl.signal).then(x=>{
  if(ctl.signal.aborted||n!==active.current)return;
  const c=x as unknown as Context;if(c.grnWorkflowAvailable!==true||!Array.isArray(c.scopes)||!c.scopes.every(s=>typeof s.warehouseId==='string'&&Array.isArray(s.permissions))||c.expiresAt<=Date.now()/1000)throw Error('HF106_CONTEXT_DENIED');
  setCtx(c);setWarehouse(c.scopes[0]?.warehouseId??'');setStatus('Verified employee scope loaded.');
 }).catch(()=>{if(!ctl.signal.aborted)setStatus('Sign in with an admitted employee account.');});return()=>{ctl.abort();invalidate();};},[invalidate]);
 useEffect(()=>{if(!ctx)return;const timer=setTimeout(()=>{invalidate();setCtx(null);setBusy(false);reset();setStatus('Session expired. Sign in again.');},Math.max(0,ctx.expiresAt*1000-Date.now()));return()=>clearTimeout(timer);},[ctx,invalidate,reset]);
 const rights=ctx?.scopes.find(x=>x.warehouseId===warehouse)?.permissions??[],buyer=rights.includes('procurement.manage'),owner=rights.includes('roles.manage-admin'),inspector=rights.includes('qc.inspect'),checker=rights.includes('stores.check');
 const usable=!!ctx&&rights.length>0&&ctx.expiresAt>Date.now()/1000, evidenceReady=reason.trim().length>=8&&/^[a-f0-9]{64}$/.test(digest)&&digest!=='0'.repeat(64);
 const current=fragments.find(f=>f.fragmentId===selected);
 const canWrite=usable&&!busy&&!held&&evidenceReady;
 async function run(task:(call:(p:Record<string,unknown>)=>Promise<Record<string,unknown>>,signal:AbortSignal)=>Promise<void>,requestId?:string){
  if(!usable||lock.current||requestId&&held)return;
  const n=++active.current,ctl=new AbortController();abort.current=ctl;lock.current=true;setBusy(true);
  if(requestId){setOriginal(requestId);setHeld(true);}
  const guard=()=>{if(ctl.signal.aborted||n!==active.current||!ctx||ctx.expiresAt<=Date.now()/1000)throw Error('HF106_SESSION_CHANGED');};
  const call=async(p:Record<string,unknown>)=>{const x=await post('/api/hft/grn-workflow',{...p,warehouseId:warehouse},ctl.signal);guard();if(x.stockChanged!==false||x.postingAuthorized!==false)throw Error('HF106_RESPONSE_DENIED');return x;};
  try{await task(call,ctl.signal);guard();if(requestId)setHeld(false);}
  catch(e){if(n!==active.current)return;if(e instanceof ApiError&&e.status===401){setCtx(null);reset();}
   if(requestId&&e instanceof ApiError&&[401,403,422].includes(e.status))setHeld(false);
   setStatus(requestId&&(!(e instanceof ApiError)||e.status===409||e.status>=500)?'Outcome unconfirmed. Reconcile original request; do not repeat. '+(e instanceof Error?e.message:''):e instanceof Error?e.message:'Request unavailable');
  }finally{if(n===active.current){lock.current=false;setBusy(false);}}
 }
 async function readGrn(call:(p:Record<string,unknown>)=>Promise<Record<string,unknown>>,id:string){
  const x=await call({action:'READ_GRN',grnId:id});
  if(x.state!=='GRN_READ'||x.grnId!==id||x.durable!==true||!Array.isArray(x.lines)||!x.lines.every(l=>l&&typeof l.orderedMicro==='string'&&/^\d+$/.test(l.orderedMicro)))throw Error('HF106_GRN_READBACK_DENIED');
  const f=fragmentRead(await call({action:'READ_FRAGMENTS',grnId:id}),id);setReceiptBatch(null);setDestinations({});setPrepared('');setGrn(x as unknown as Grn);setGrnId(id);setFragments(f);setSelected('');
 }
 function updateLine(index:number,key:keyof InvoiceLine,value:string){setLines(old=>old.map((x,i)=>i===index?{...x,[key]:value}:x));}
 function supplierLookup(){void run(async call=>{setSupplierName('');const x=await call({action:'LOOKUP_SUPPLIER',supplierId:supplier});if(x.state!=='ACTIVE_SUPPLIER_READ'||x.supplierId!==supplier||typeof x.legalName!=='string')throw Error('HF106_SUPPLIER_READBACK_DENIED');setSupplierName(x.legalName);setStatus('Active canonical supplier verified.');});}
 function loadInvoice(){void run(async call=>{const x=invoiceRead(await call({action:'READ_INVOICE_ADMISSION',invoiceId}));setInvoice(x);setInvoiceId(x.invoiceId);setStatus('Invoice admission evidence loaded.');});}
 function loadGrn(){void run(async call=>{await readGrn(call,grnId);setStatus('Canonical GRN and current inspection fragments loaded.');});}
 function write(action:typeof receivingWrites[number],fields:Record<string,unknown>){
  if(!canWrite||!window.confirm('Record this exact '+action.toLowerCase().replaceAll('_',' ')+' decision or evidence? This does not post stock.'))return;
  const requestId=crypto.randomUUID();
  void run(async call=>{const x=await call({action,requestId,reason:reason.trim(),evidenceSha256:digest,...fields});
   if(x.state!=='RECEIVING_REQUEST_RECORDED'||x.requestId!==requestId||x.action!==action||!x.current||typeof x.current!=='object')throw Error('HF106_COMMIT_UNCONFIRMED');
   const current=x.current as Record<string,unknown>;
   if(action==='SUBMIT_INVOICE'||action==='VERIFY_INVOICE'){const v=invoiceRead(current);setInvoice(v);setInvoiceId(v.invoiceId);if(action==='SUBMIT_INVOICE'){setLines([blank()]);setSupplierName('');}}
   else{if(typeof x.grnId!=='string')throw Error('HF106_COMMIT_UNCONFIRMED');setFragments(fragmentRead(current,x.grnId));setSelected(String(x.fragmentId??''));}
   setReason('');setDigest('');setStatus(action==='RELEASE_FRAGMENT'?'Independent release evidence saved. Canonical receipt and protected posting still required.':'Persisted and independently read back. No stock changed.');
  },requestId);
 }
 function issueReceiptSources(){
  if(!ctx||!grn||!owner||!canWrite||!fragments.some(f=>f.released)||fragments.filter(f=>f.released).some(f=>!destinations[f.fragmentId]))return;
  if(!window.confirm('Authorize the selected exact released fragments and certified destination references as canonical receipt sources? This seals one source batch for this GRN. No stock is posted.'))return;
  const requestId=crypto.randomUUID();setReceiptRequest(requestId);
  void run(async call=>{const x=await call({action:'ISSUE_RECEIPT_SOURCE',requestId,grnId:grn.grnId,reason:reason.trim(),evidenceSha256:digest,confirm:true,fragments:fragments.filter(f=>f.released).map(f=>({fragmentId:f.fragmentId,expectedInspectionId:f.inspectionId,leafLocationId:destinations[f.fragmentId]}))});
   const scope={legalEntityId:ctx.legalEntityId,siteId:ctx.siteId,warehouseId:warehouse};assertReceiptSourceBatch(x,scope,requestId);await readGrn(call,grn.grnId);setReceiptBatch(x);setReason('');setDigest('');setStatus('Canonical receipt sources authorized and independently read back. Protected posting still required.');},requestId);
 }
 function recoverReceiptSources(){
  if(!ctx||!receiptRequest)return;
  void run(async call=>{const x=await call({action:'READ_RECEIPT_SOURCE',requestId:receiptRequest});assertReceiptSourceBatch(x,{legalEntityId:ctx.legalEntityId,siteId:ctx.siteId,warehouseId:warehouse},receiptRequest);await readGrn(call,String(x.grnId));setReceiptBatch(x);if(original===receiptRequest)setHeld(false);setStatus('Canonical receipt source batch reconciled. No posting performed.');});
 }
 function prepareReceipt(id:string){
  if(!ctx||!receiptBatch||!receiptRequest)return;
  try{const op=prepareIssuedReceive(receiptBatch,{legalEntityId:ctx.legalEntityId,siteId:ctx.siteId,warehouseId:warehouse},receiptRequest,id,crypto.randomUUID());setPrepared(JSON.stringify(op,null,2));setStatus('Exact protected RECEIVE request prepared. Separate operator authentication and protected approval are mandatory.');}
  catch(e){setStatus(e instanceof Error?e.message:'HF107_PREPARATION_DENIED');}
 }
 function recover(){void run(async call=>{const x=await call({action:'READ_RECEIVING_REQUEST',requestId:original});
  if(x.state!=='RECEIVING_REQUEST_RECORDED'||x.requestId!==original||x.durable!==true)throw Error('HF106_RECOVERY_DENIED');
  if(typeof x.invoiceId==='string'){const v=invoiceRead(await call({action:'READ_INVOICE_ADMISSION',invoiceId:x.invoiceId}));setInvoice(v);setInvoiceId(v.invoiceId);}
  else if(typeof x.grnId==='string')await readGrn(call,x.grnId);else throw Error('HF106_RECOVERY_DENIED');
  setHeld(false);setStatus('Original request found; current state read back without retry.');});}
 function resolve(){if(!ctx||!label)return;void run(async(call,signal)=>{
  const x=await post('/api/hft/qr-media',{action:'RESOLVE',warehouseId:warehouse,code:label},signal);
  if(signal.aborted||ctx.expiresAt<=Date.now()/1000||x.state!=='LABEL_RESOLVED'||x.stockChanged!==false||x.legalEntityId!==ctx.legalEntityId||x.siteId!==ctx.siteId||x.warehouseId!==warehouse||!x.fields||typeof x.fields!=='object')throw Error('HF106_SCAN_DENIED');
  const f=x.fields as Record<string,unknown>;
  if(x.kind==='GRN'&&typeof f.grnId==='string'){if(grn&&grn.grnId!==f.grnId)throw Error('HF106_CLEAR_GRN_FIRST');await readGrn(call,f.grnId);}
  else if(x.kind==='SUPPLIER'&&buyer&&typeof f.supplierId==='string'){if(supplier&&supplier!==f.supplierId)throw Error('HF106_CLEAR_SUPPLIER_FIRST');const v=await call({action:'LOOKUP_SUPPLIER',supplierId:f.supplierId});if(v.state!=='ACTIVE_SUPPLIER_READ'||v.supplierId!==f.supplierId||typeof v.legalName!=='string')throw Error('HF106_SUPPLIER_READBACK_DENIED');setSupplier(f.supplierId);setSupplierName(v.legalName);}
  else throw Error('HF106_SCAN_CONTEXT_UNAVAILABLE');
  setLabel('');setStatus('Registered identity resolved. No quantity or approval inferred.');
 });}
 return <main className="masters-shell">
 <header className="masters-head"><div><Link href="/stores/grn">GRN drafts</Link> · <Link href="/stores/identity">QR, camera and labels</Link><h1>Invoice admission and partial inspections</h1><p>Canonical invoice verification and immutable inspection fragments. Release evidence does not authorize stock posting.</p></div></header>
 {!ctx&&<Link href="/employee/account">Employee account</Link>}<p role="status" aria-live="polite">{status}</p>
 {ctx&&<section className="panel"><label>Assigned warehouse <select value={warehouse} disabled={busy||held} onChange={e=>{if((invoice||grn||supplier)&&!window.confirm('Clear current screen inputs and change warehouse?'))return;setWarehouse(e.target.value);reset();}}>{ctx.scopes.map(x=><option key={x.warehouseId}>{x.warehouseId}</option>)}</select></label></section>}
 {usable&&<section className="panel"><h2>Registered lookup</h2><label>Supplier or GRN label <input value={label} maxLength={128} disabled={busy} onChange={e=>setLabel(e.target.value)} onKeyDown={e=>{if(e.key==='Enter'){e.preventDefault();resolve();}}}/></label><button type="button" disabled={busy||!label} onClick={resolve}>Resolve registered label</button></section>}
 {usable&&<section className="panel"><h2>Evidence for next decision</h2><div className={styles.fields}><label>Reason <input value={reason} maxLength={500} disabled={busy} onChange={e=>setReason(e.target.value)}/></label><label>Original evidence SHA-256 <input value={digest} maxLength={64} disabled={busy} onChange={e=>setDigest(e.target.value)}/></label></div></section>}
 {usable&&buyer&&<section className="panel"><h2>Submit invoice evidence</h2><div className={styles.fields}><label>Canonical supplier ID <input value={supplier} disabled={busy} onChange={e=>{setSupplier(e.target.value);setSupplierName('');}}/></label><button type="button" disabled={busy||!supplier} onClick={supplierLookup}>Verify supplier identity</button><label>Invoice number <input value={number} disabled={busy} onChange={e=>setNumber(e.target.value)}/></label><label>Invoice date <input type="date" value={date} disabled={busy} onChange={e=>setDate(e.target.value)}/></label></div><p>{supplierName||'Supplier must already be active in the governed P3 master.'}</p>
 {lines.map((line,i)=><article className={styles.line} key={i}><strong>Invoice line {i+1}</strong><div className={styles.fields}>{([['itemCode','Item code'],['productVersion','Exact product version'],['uom','Original UOM'],['quantity','Authorized invoice quantity']] as const).map(([key,name])=><label key={key}>{name}, line {i+1}<input value={line[key]} disabled={busy} onChange={e=>updateLine(i,key,e.target.value)}/></label>)}</div><button type="button" disabled={busy||lines.length<=1} onClick={()=>setLines(old=>old.filter((_,j)=>j!==i))}>Remove invoice line {i+1}</button></article>)}
 <button type="button" disabled={busy||lines.length>=50} onClick={()=>setLines(old=>[...old,blank()])}>Add invoice line</button> <button type="button" disabled={!canWrite||!supplierName||!number||!date||lines.some(l=>Object.values(l).some(v=>!v))} onClick={()=>write('SUBMIT_INVOICE',{supplierId:supplier,invoiceNumber:number,invoiceDate:date,lines})}>Submit invoice evidence</button></section>}
 {usable&&(buyer||owner)&&<section className="panel"><h2>Invoice verification</h2><label>Invoice admission ID <input value={invoiceId} disabled={busy} onChange={e=>{setInvoiceId(e.target.value);setInvoice(null);}}/></label><button type="button" disabled={busy||!invoiceId} onClick={loadInvoice}>Load invoice admission</button>
 {invoice&&<><p>{invoice.invoiceNumber} · {invoice.supplierId} · {invoice.invoiceDate} · {invoice.invoiceStatus}</p><p>Source evidence: {invoice.evidenceSha256}</p><table><thead><tr><th>Item/version</th><th>Invoice quantity</th></tr></thead><tbody>{invoice.lines.map(x=><tr key={x.invoiceLineId}><td>{x.itemCode} / {x.productVersion}</td><td>{amount(x.quantityMicro)} {x.uom}</td></tr>)}</tbody></table>
 {owner&&invoice.invoiceStatus==='HOLD'&&<button type="button" disabled={!canWrite} onClick={()=>write('VERIFY_INVOICE',{invoiceId:invoice.invoiceId,confirm:true})}>Verify and admit invoice</button>}
 {invoice.verified&&<p>Canonical verified invoice admitted. Open the GRN workspace to create actual delivery drafts.</p>}</>}</section>}
 {usable&&<section className="panel"><h2>Physical inspection fragments</h2><label>Canonical GRN ID <input value={grnId} disabled={busy} onChange={e=>{setGrnId(e.target.value);setGrn(null);setFragments([]);setSelected('');}}/></label><button type="button" disabled={busy||!grnId} onClick={loadGrn}>Read GRN and fragments</button>
 {grn&&<><p>{grn.documentStatus} · {grn.grnId}</p>{grn.lines.map(x=><p key={x.lineNo}>Line {x.lineNo}: {x.itemCode}/{x.productVersion} · {amount(x.orderedMicro)} {x.uom}{x.qc?' · existing full-line QC':''}</p>)}
 {inspector&&grn.documentStatus==='DRAFT'&&<><div className={styles.fields}><label>GRN line <select value={lineNo} disabled={busy} onChange={e=>setLineNo(e.target.value)}><option value="">Choose line</option>{grn.lines.filter(x=>!x.qc).map(x=><option key={x.lineNo} value={x.lineNo}>{x.lineNo}: {x.itemCode}/{x.productVersion}</option>)}</select></label><label>Physical fragment key <input value={fragmentKey} disabled={busy} onChange={e=>setFragmentKey(e.target.value)}/></label><label>Inspected fragment quantity <input value={quantity} disabled={busy} onChange={e=>setQuantity(e.target.value)}/></label><label>Observed batch (if applicable) <input value={batch} disabled={busy} onChange={e=>setBatch(e.target.value)}/></label><label>Observed serial (if applicable) <input value={serial} disabled={busy} onChange={e=>setSerial(e.target.value)}/></label></div></>}
 {inspector&&<div className={styles.fields}><label>Inspection result <select value={qcResult} disabled={busy} onChange={e=>setQcResult(e.target.value)}><option value="">Choose result</option><option>PASS</option><option>FAIL</option></select></label><label>Inspection evidence reference <input value={reference} disabled={busy} onChange={e=>setReference(e.target.value)}/></label></div>}
 {inspector&&grn.documentStatus==='DRAFT'&&<button type="button" disabled={!canWrite||!lineNo||!fragmentKey||!quantity||!qcResult||!reference} onClick={()=>write('INSPECT_FRAGMENT',{grnId:grn.grnId,lineNo:Number(lineNo),fragmentKey,quantity,batchNo:batch,serialNo:serial,result:qcResult,evidenceReference:reference})}>Record partial inspection</button>}
 <div style={{overflowX:'auto'}}><table><thead><tr><th>Fragment</th><th>Quantity</th><th>Inspection</th><th>Disposition</th></tr></thead><tbody>{fragments.map(f=><tr key={f.fragmentId}><td><button type="button" disabled={busy} aria-pressed={selected===f.fragmentId} onClick={()=>setSelected(f.fragmentId)}>{f.fragmentKey}</button> · line {f.lineNo}</td><td>{amount(f.quantityMicro)}</td><td>{f.result} / revision {f.revision}</td><td>{f.released?'Release evidence saved':f.checked?'Checked':f.reinspectionAuthorized?'Reinspection authorized':'Awaiting decision'}</td></tr>)}</tbody></table></div>
 {current&&!current.released&&grn.documentStatus==='DRAFT'&&<article className={styles.line}><strong>Selected fragment: {current.fragmentKey}</strong><p>Current inspection: {current.inspectionId}</p>
 {owner&&current.result==='FAIL'&&!current.reinspectionAuthorized&&<button type="button" disabled={!canWrite} onClick={()=>write('AUTHORIZE_REINSPECTION',{fragmentId:current.fragmentId,expectedInspectionId:current.inspectionId,confirm:true})}>Authorize reinspection</button>}
 {inspector&&current.result==='FAIL'&&current.reinspectionAuthorized&&<button type="button" disabled={!canWrite||!qcResult||!reference} onClick={()=>write('REINSPECT_FRAGMENT',{fragmentId:current.fragmentId,expectedInspectionId:current.inspectionId,result:qcResult,evidenceReference:reference})}>Record reinspection</button>}
 {checker&&current.result==='PASS'&&!current.checked&&<button type="button" disabled={!canWrite} onClick={()=>write('CHECK_FRAGMENT',{fragmentId:current.fragmentId,expectedInspectionId:current.inspectionId,confirm:true})}>Independently check fragment</button>}
 {owner&&current.checked&&current.result==='PASS'&&<button type="button" disabled={!canWrite} onClick={()=>write('RELEASE_FRAGMENT',{fragmentId:current.fragmentId,expectedInspectionId:current.inspectionId,confirm:true})}>Record independent release evidence</button>}</article>}</>}</section>}
 {usable&&owner&&<section className="panel"><h2>Canonical partial receipt sources</h2><p>One source authorization batch per GRN. Each already released fragment needs a certified destination. No stock approval or posting is created.</p>
 {grn?.documentStatus==='DRAFT'&&fragments.filter(f=>f.released).map(f=><label key={f.fragmentId}>Certified destination for {f.fragmentKey}<input value={destinations[f.fragmentId]??''} disabled={busy} onChange={e=>setDestinations(v=>({...v,[f.fragmentId]:e.target.value}))}/></label>)}
 {grn?.documentStatus==='DRAFT'&&<button type="button" disabled={!canWrite||!fragments.some(f=>f.released)||fragments.filter(f=>f.released).some(f=>!destinations[f.fragmentId])} onClick={issueReceiptSources}>Authorize canonical receipt sources</button>}
 <label>Receipt issuance request ID <input value={receiptRequest} disabled={busy||held} onChange={e=>{setReceiptRequest(e.target.value);setReceiptBatch(null);setPrepared('');}}/></label><button type="button" disabled={busy||!receiptRequest} onClick={recoverReceiptSources}>Read or reconcile receipt sources</button>
 {receiptBatch&&<><p>Source revision: {String(receiptBatch.sourceRevision)} · GRN {String(receiptBatch.grnId)}</p>{(receiptBatch.receipts as Record<string,unknown>[]).map(r=><p key={String(r.receiptId)}>Receipt {String(r.receiptId)} · {String(r.sourceActionKey)} · {r.posted?'Posted':'Source authorized, unposted'} <button type="button" disabled={busy||r.posted!==false} onClick={()=>prepareReceipt(String(r.receiptId))}>Prepare protected RECEIVE payload</button></p>)}</>}
 {prepared&&<><label>Validated existing P0 RECEIVE request<textarea rows={14} value={prepared} readOnly/></label><button type="button" onClick={()=>{void navigator.clipboard.writeText(prepared).then(()=>setStatus('Protected request copied. No posting performed.')).catch(()=>setStatus('Clipboard unavailable; select the request text.'));}}>Copy request</button></>}</section>}
 {usable&&<section className="panel"><h2>Request reconciliation</h2>{held&&<p role="alert">Write held. Reconcile the original request before another write.</p>}<label>Original request ID <input value={original} disabled={busy||held} onChange={e=>setOriginal(e.target.value)}/></label><button type="button" disabled={busy||!original} onClick={recover}>Reconcile original request</button></section>}
 </main>;
}
