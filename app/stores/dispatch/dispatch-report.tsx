'use client';
import {useEffect,useRef,useState} from 'react';
import {dispatchReport,dispatchWorkbook,noFilter,readRegister,selectEntries,summary,type Entry,type Filter,type RegisterScope} from '../../../lib/hft/stores/dispatch-register';
import {istNow} from '../../../lib/hft/stores/eway';
import {money} from '../../../lib/hft/stores/challan';
import {formatQuantity} from '../../../lib/hft/domain/quantity';
import {downloadBookBytes} from '../../masters/direct/workbook-download';
import s from '../../administration.module.css';
import css from './dispatch-report.module.css';

type Props={scope:RegisterScope;read:(payload:unknown,signal:AbortSignal)=>Promise<unknown>;openInvoice:(code:string)=>void;close:()=>void};
export default function DispatchReport({scope,read,openInvoice,close}:Props){
 const [data,setData]=useState<{entries:Entry[];now:string}|null>(null),[error,setError]=useState('');
 const [filter,setFilter]=useState<Filter>(noFilter),[refresh,reload]=useState(0),[page,setPage]=useState(0),[expanded,expand]=useState('');
 const dialog=useRef<HTMLDialogElement>(null);
 const {hostEntity,hostSite,hostWarehouse}=scope;
 useEffect(()=>{
  if(dialog.current&&!dialog.current.open)dialog.current.showModal();
  const c=new AbortController(),target={hostEntity,hostSite,hostWarehouse};
  setData(null);setError('');setPage(0);expand('');
  readRegister(read,target,c.signal).then(rows=>{
   const now=istNow();
   if(!c.signal.aborted)setData({entries:dispatchReport(rows,target,now),now});
  }).catch(e=>{if(!c.signal.aborted)setError(e.message?.startsWith('The dispatch register')||e.message?.startsWith('More than')?e.message:'Unable to check all dispatch records. Refresh to retry.');});
  return()=>c.abort();
 },[read,hostEntity,hostSite,hostWarehouse,refresh]);
 const invalid=!!(filter.from&&filter.through&&filter.through<filter.from);
 const list=data&&!invalid?selectEntries(data.entries,filter):[];
 const totals=summary(list),first=page*8;
 function change(patch:Partial<Filter>){setPage(0);expand('');setFilter(f=>({...f,...patch}));if(data)setError('');}
 function download(){
  if(!data||!list.length||invalid)return;
  try{downloadBookBytes('HFT-Dispatch-'+hostWarehouse+'-'+data.now.slice(0,10),dispatchWorkbook(list,scope,data.now,filter));}
  catch(e){setError((e as Error).message.includes('LIMIT')||(e as Error).message.includes('TOO_MANY')?'Narrow the dates to export fewer rows. No partial workbook was created.':'Check the source values. No partial workbook was created.');}
 }
 return <dialog className={css.panel} ref={dialog} aria-label="Dispatch reconciliation" onCancel={close}>
  <header><div><small>ACCOUNTS · SINGAPORE TEST</small><h2>Dispatch reconciliation</h2>
   <p>{hostEntity} / {hostSite} / {hostWarehouse}{data&&' · '+data.now.replace('T',' ')+' IST'}</p></div>
   <button type="button" onClick={close}>Close</button></header>
  {data&&<>
   <div className={css.filters}>
    <label>Find by<select aria-label="Dispatch search type" value={filter.by} onChange={e=>change({by:e.target.value as Filter['by']})}>
     <option value="all">All fields</option><option value="serial">Exact serial</option><option value="batch">Exact batch</option><option value="item">Exact item</option></select></label>
    <label>Search dispatches<input type="search" placeholder="Invoice, serial, batch…" value={filter.term} maxLength={128} onChange={e=>change({term:e.target.value})}/></label>
    <label>Invoice date from<input type="date" value={filter.from} onChange={e=>change({from:e.target.value})}/></label>
    <label>Through<input type="date" value={filter.through} onChange={e=>change({through:e.target.value})}/></label>
    <label>Stage<select value={filter.stage} onChange={e=>change({stage:e.target.value})}><option value="">All invoices</option>
     {['Issued','Awaiting issue','Check'].map(stage=><option key={stage}>{stage}</option>)}</select></label>
    <button type="button" onClick={()=>change(noFilter)}>Clear</button>
   </div>
   {invalid&&<p role="alert">The start date must be on or before the end date.</p>}
   <div className={css.totals} aria-live="polite">
    <div><small>Matched issues</small><b>{totals.issued}</b></div>
    <div><small>Issued value</small><b>₹{money(totals.amount)}</b></div>
    <div><small>Awaiting issue</small><b>{totals.waiting}</b></div>
    <div><small>Check</small><b>{totals.held}</b></div>
   </div>
   <p>Only matched stock issues count toward issued value. A serial or batch search returns the complete invoice. The audit pack includes every recorded e-way reference change and states that HFT-OS did not submit it.</p>
   <div className={css.results}>
    {!list.length&&!invalid&&<p>{data.entries.length?'No matching invoices.':'No outward tax invoices in this warehouse.'}</p>}
    {list.slice(first,first+8).map(e=>{
     const {record:r,code}=e.x,d=r.document,show=expanded===code;
     return <section key={code}>
      <button type="button" className={css.row} aria-expanded={show} onClick={()=>expand(show?'':code)}>
       <span><b>{d.documentNumber||code}</b><small>{d.documentDate}</small></span>
       <span>{d.consigneeName}<small>{r.challan?.number||'Challan pending'}</small></span>
       <span>{e.calculated?'₹'+money(e.total):'Check amount'}<small>{d.lines.length} goods line{d.lines.length===1?'':'s'}</small></span>
       <span data-stage={e.status}>{e.status} {show?'−':'+'}</span>
      </button>
      {show&&<div className={css.detail}>
       <b>{code} · {r.state.replace('_',' ')}</b>
       <p>{e.ewb?'EWB '+e.ewb+' · '+e.expiry:'No e-way bill recorded'}{e.source!==null&&' · Accounts ₹'+money(e.source)}</p>
       {e.notes.map(note=><p key={note}>{note}</p>)}
       {d.lines.map((l,i)=><div className={css.line} key={i}><b>{i+1} · {l.itemCode} / {l.productVersion}</b> · Billed {l.quantity} {l.uom}
        {r.picks?.filter(p=>p.line===i+1).map(p=><p key={p.requestId}>Issued {formatQuantity(BigInt(p.quantityMicro))} {p.uom} from {p.locationId}{p.batch&&' · Batch '+p.batch}{p.serial&&' · Serial '+p.serial}</p>)}
       </div>)}
       <button type="button" onClick={()=>openInvoice(code)}>Show in dispatch register</button>
      </div>}
     </section>;
    })}
   </div>
  </>}
  {!data&&!error&&<p role="status">Reading the warehouse register…</p>}
  {error&&<p role="alert">{error}</p>}
  <footer><button type="button" onClick={()=>reload(x=>x+1)} disabled={!data&&!error}>Refresh</button>
   {data&&<>
    <button type="button" disabled={!first} onClick={()=>setPage(n=>n-1)}>Previous</button>
    <small>{list.length?first+1:0}–{Math.min(first+8,list.length)} of {list.length}</small>
    <button type="button" disabled={first+8>=list.length} onClick={()=>setPage(n=>n+1)}>Next</button>
    <button type="button" disabled={!list.length} className={s.primary} onClick={download}>Export dispatch audit pack</button>
   </>}
  </footer>
 </dialog>;
}
