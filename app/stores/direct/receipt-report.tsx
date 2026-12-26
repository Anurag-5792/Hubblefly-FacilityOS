'use client';
import {useEffect,useRef,useState} from 'react';
import {clearReceipts,readReceipts,receiptTotals,receiptWorkbook,selectReceipts,type ReceiptRow,type ReceiptScope} from '../../../lib/hft/stores/receipt-register';
import {formatQuantity as amount} from '../../../lib/hft/domain/quantity';
import {istNow} from '../../../lib/hft/stores/eway';
import {downloadBookBytes} from '../../masters/direct/workbook-download';
import css from '../dispatch/dispatch-report.module.css';
import s from '../../administration.module.css';

async function read(payload:unknown,signal:AbortSignal){
 const response=await fetch('/api/hft/phase1-inventory',{method:'POST',credentials:'same-origin',cache:'no-store',signal,headers:{'Content-Type':'application/json'},body:JSON.stringify(payload)});
 if(!response.ok)throw Error('Unable to read receipts. Check your warehouse and session.');
 return response.json();
}
export default function ReceiptReport({scope,close,show}:{scope:ReceiptScope;close:()=>void;show:(invoice:string)=>void}){
 const dialog=useRef<HTMLDialogElement>(null);
 const [data,setData]=useState<{rows:ReceiptRow[];time:string}|null>(null),[error,setError]=useState(''),[load,setLoad]=useState(0);
 const [filter,setFilter]=useState(clearReceipts),[page,setPage]=useState(0),[detail,setDetail]=useState('');
 const {hostEntity,hostSite,hostWarehouse}=scope;
 useEffect(()=>{const d=dialog.current!;d.showModal();return ()=>d.close();},[]);
 useEffect(()=>{
  const controller=new AbortController();
  setData(null);setError('');setPage(0);setDetail('');
  readReceipts(read,{hostEntity,hostSite,hostWarehouse},controller.signal).then(rows=>{
   if(!controller.signal.aborted)setData({rows,time:istNow().replace('T',' ')});
  }).catch(e=>{if(!controller.signal.aborted)setError(e instanceof TypeError?'Receipt register unavailable. Refresh to retry.':e.message);});
  return ()=>controller.abort();
 },[hostEntity,hostSite,hostWarehouse,load]);
 const invalid=!!filter.from&&!!filter.through&&filter.from>filter.through;
 const rows=invalid?[]:selectReceipts(data?.rows??[],filter);
 const checks=rows.filter(r=>r.notes.length).length;
 const update=(next:Partial<typeof filter>)=>{setFilter({...filter,...next});setPage(0);setDetail('');setError('');};
 const download=()=>{if(!data)return;try{downloadBookBytes('HFT-Receiving-QC',receiptWorkbook(rows,scope,data.time,filter));}
  catch{setError('The workbook could not be created. Narrow the invoice dates or select one supplier.');}};
 return <dialog className={css.panel} ref={dialog} aria-label="Receiving reconciliation" onCancel={close}>
  <header><div><small>STORES · WAREHOUSE REPORT</small><h2>Receiving reconciliation</h2>
   <p>{hostEntity} / {hostSite} / {hostWarehouse} {data&&' · '+data.time+' IST'}</p></div>
   <button type="button" onClick={()=>setLoad(v=>v+1)}>Refresh</button><button type="button" onClick={close}>Close report</button></header>
  {error&&<p role="alert">{error}</p>}
  {!data&&!error&&<p role="status">Matching supplier invoice lines to GRNs and QC records…</p>}
  {data&&<>
   <div className={css.filters}>
    <label>Search in<select value={filter.by} onChange={e=>update({by:e.target.value})}>{['All fields','Item','Batch','Serial'].map(v=><option key={v}>{v}</option>)}</select></label>
    <label>{filter.by==='All fields'?'Supplier, invoice, delivery, GRN or item':'Exact '+filter.by.toLowerCase()}<input value={filter.term} maxLength={128} onChange={e=>update({term:e.target.value})}/></label>
    <label>Invoice from<input type="date" value={filter.from} onChange={e=>update({from:e.target.value})}/></label>
    <label>Through<input type="date" value={filter.through} onChange={e=>update({through:e.target.value})}/></label>
    <label>Show<select value={filter.status} onChange={e=>update({status:e.target.value})}><option value="">All lines</option>{['Outstanding','QC rejects','Check','Awaiting delivery','Partial','Rejected only','Complete'].map(v=><option key={v}>{v}</option>)}</select></label>
    <button type="button" onClick={()=>update(clearReceipts)}>Clear</button>
   </div>
   {invalid?<p role="alert">Check invoice date order.</p>:<>
    <div className={css.totals}>
     <div>Invoice lines<b>{rows.length}</b></div><div>With outstanding quantity<b>{rows.filter(r=>r.remaining).length}</b></div>
     <div>With rejects<b>{rows.filter(r=>r.rejected).length}</b></div><div>Check<b>{checks}</b></div>
    </div>
    <p>Each match includes the full invoice line and all its deliveries. Rejected units stay outstanding. Lines marked Check are excluded from totals.</p>
    {receiptTotals(rows).map(([u,t])=><p key={u}><strong>{u}</strong> · Ordered {amount(t.ordered)} · Delivered {amount(t.delivered)} · Accepted {amount(t.accepted)} · Rejected {amount(t.rejected)} · Outstanding {amount(t.remaining)}</p>)}
    <div className={css.results} key={page+JSON.stringify(filter)}>
     {!rows.length&&<p>No matching supplier invoice lines.</p>}
     {rows.slice(page*20,page*20+20).map(({line:l,events,remaining,accepted,ordered,rejected,status,notes})=>{
      const open=detail===l.invoiceLineId;
      return <section key={l.invoiceLineId}>
       <button type="button" className={css.row} aria-expanded={open} onClick={()=>setDetail(open?'':l.invoiceLineId)}>
        <span><b>{l.invoiceNumber} / {l.lineNumber}</b><br/>{l.invoiceDate}</span><span>{l.supplierName}<br/>{l.code} · {l.productVersion}</span>
        <span>{amount(accepted)} of {amount(ordered)} {l.uom}<br/>Open {amount(remaining)}</span><span><b>{status}</b><br/>Rejected {amount(rejected)}</span></button>
       {open&&<div>
        {notes.map(n=><p key={n} role="alert">{n}</p>)}
        <p>{l.supplierId} · {l.tracking} · Invoice line {l.invoiceLineId}</p>
        {events.map(r=>{const v=r.result;return <article key={r.requestId}>
         <strong>{v.physicalReceiptId} · {v.movementDate||r.recordedAt} · {r.locationId}</strong>
         <p>Delivered {amount(BigInt(v.deliveredMicro))} · Accepted {amount(BigInt(v.quantityMicro))} · Rejected {amount(BigInt(v.rejectedMicro))} {l.uom} · {v.stockChanged?'Stock posted':'No stock posted'}</p>
         <p>Batch {r.batch||'—'} · Serial {r.serial||'—'} · QC by {r.operatorId} · {v.qcNote}</p>
         <p>{v.reference} {v.remarks} {v.photoSha256&&' · Photo recorded'}</p>
         <small>GRN {v.grnId} · Request {r.requestId}</small>
        </article>;})}
        <button type="button" onClick={()=>show(l.invoiceNumber)}>Show in invoice list</button>
       </div>}
      </section>;
     })}
    </div>
    <footer><button type="button" disabled={!page} onClick={()=>setPage(page-1)}>Previous</button>
     <span>Page {page+1} of {Math.max(1,Math.ceil(rows.length/20))}</span>
     <button type="button" disabled={(page+1)*20>=rows.length} onClick={()=>setPage(page+1)}>Next</button>
     <button type="button" className={s.primary} disabled={!rows.length} onClick={download}>Export receiving workbook</button>
    </footer>
   </>}
  </>}
 </dialog>;
}
