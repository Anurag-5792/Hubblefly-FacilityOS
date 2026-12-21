'use client';
import {useEffect,useRef,useState} from 'react';
import {clearCustody,custodyTotals,custodyWorkbook,readCustody,selectCustody,type Held,type CustodyScope} from '../../../lib/hft/stores/custody-register';
import {formatQuantity as amount} from '../../../lib/hft/domain/quantity';
import {istNow} from '../../../lib/hft/stores/eway';
import {downloadBookBytes} from '../../masters/direct/workbook-download';
import css from '../dispatch/dispatch-report.module.css';
import s from '../../administration.module.css';

async function read(payload:unknown,signal:AbortSignal){
 const response=await fetch('/api/hft/phase1-inventory',{method:'POST',credentials:'same-origin',cache:'no-store',headers:{'Content-Type':'application/json'},body:JSON.stringify(payload),signal});
 if(!response.ok)throw Error('Unable to read custody. Check your warehouse and session.');
 return response.json();
}
export default function CustodyReport({scope,close,show}:{scope:CustodyScope;close:()=>void;show:(id:string)=>void}){
 const dialog=useRef<HTMLDialogElement>(null);
 const [data,setData]=useState<{rows:Held[];at:string}|null>(null),[error,setError]=useState(''),[load,setLoad]=useState(0);
 const [filter,setFilter]=useState(clearCustody),[page,setPage]=useState(0),[detail,setDetail]=useState('');
 const {hostEntity,hostSite,hostWarehouse}=scope;
 useEffect(()=>{const d=dialog.current!;d.showModal();return ()=>d.close();},[]);
 useEffect(()=>{
  const c=new AbortController(),at=istNow().replace('T',' ');
  setError('');setData(null);setPage(0);setDetail('');
  readCustody(read,{hostEntity,hostSite,hostWarehouse},c.signal,at.slice(0,10)).then(rows=>{
   if(!c.signal.aborted)setData({rows,at});
  }).catch(e=>{if(!c.signal.aborted)setError(e instanceof TypeError?'Unable to match custody records. Refresh to retry.':e.message);});
  return ()=>c.abort();
 },[hostEntity,hostSite,hostWarehouse,load]);
 const rows=selectCustody(data?.rows??[],filter);
 const update=(f:Partial<typeof filter>)=>{setFilter({...filter,...f});setPage(0);setDetail('');setError('');};
 function download(){
  if(!data)return;
  try{downloadBookBytes('HFT-Employee-custody',custodyWorkbook(rows,scope,data.at,filter));}
  catch{setError('Unable to export the complete selection. Filter by employee or item and retry.');}
 }
 const waiting=rows.filter(x=>x.remaining>0n);
 const people=new Set(waiting.map(x=>JSON.stringify([x.issue.result.employeeHomeEntity,x.issue.result.employeeId])));
 const problems=(data?.rows??[]).filter(x=>x.notes.length).length;
 return <dialog className={css.panel} ref={dialog} aria-label="Employee custody statement" onCancel={close}>
  <header><div><small>STORES · WAREHOUSE REPORT</small><h2>Employee custody statement</h2>
   <p>{hostEntity} / {hostSite} / {hostWarehouse} {data&&' · '+data.at+' IST'}</p></div>
   <button type="button" onClick={()=>setLoad(v=>v+1)}>Refresh</button><button type="button" onClick={close}>Close statement</button></header>
  {error&&<p role="alert">{error}</p>}
  {!data&&!error&&<p role="status">Matching issues, returns and stock accounts…</p>}
  {data&&<>
   <div className={css.filters}>
    <label>Match by<select value={filter.by} onChange={e=>update({by:e.target.value})}>
     {['All fields','Employee ID','Item','Serial','Batch'].map(t=><option key={t}>{t}</option>)}</select></label>
    <label>{filter.by==='All fields'?'Employee, item or reference':'Exact '+filter.by}<input value={filter.term} maxLength={128} onChange={e=>update({term:e.target.value})}/></label>
    <label>Issue status<select value={filter.status} onChange={e=>update({status:e.target.value,age:0})}>
     <option value="">All issues</option>{['Outstanding','Open','Partial','Returned','Damage or quarantine','Check'].map(v=><option key={v}>{v}</option>)}</select></label>
    <label>Time with employee<select value={filter.age} disabled={filter.status==='Returned'} onChange={e=>update({age:Number(e.target.value)})}>
     <option value="0">Any age</option>{[7,15,30,60,90].map(n=><option key={n} value={n}>Open {n}+ days</option>)}</select></label>
    <button type="button" onClick={()=>update(clearCustody)}>Reset</button>
   </div>
   <div className={css.totals}>
    <div>Holders<b>{people.size}</b></div><div>Outstanding issues<b>{waiting.length}</b></div>
    <div>Open 30+ days<b>{waiting.filter(r=>r.days>=30).length}</b></div>
    <div>Damage or quarantine<b>{rows.filter(r=>r.damaged||r.quarantine).length}</b></div>
   </div>
   {problems>0&&<p role="alert">{problems} issues in this warehouse need checking. They are excluded from quantity totals. <button type="button" onClick={()=>update({...clearCustody,status:'Check'})}>Show checks</button></p>}
   <p>Days held start on the issue date, or the posting date when no movement date was entered. Use All issues to include completed returns.</p>
   {custodyTotals(rows).map(([u,t])=><p key={u}><b>{u}</b> · Issued {amount(t.issued)} · Good returns {amount(t.good)} · Damaged {amount(t.damaged)} · Quarantine {amount(t.quarantine)} · Outstanding {amount(t.remaining)}</p>)}
   <div className={css.results} key={page+JSON.stringify(filter)}>
    {!rows.length&&<p>No matching employee issues.</p>}
    {rows.slice(page*20,page*20+20).map(r=>{
     const {issue:i,a,line}=r,v=i.result,open=i.requestId===detail;
     return <section key={i.requestId}>
      <button type="button" className={css.row} aria-expanded={open} onClick={()=>setDetail(open?'':i.requestId)}>
       <span><b>{line?.employeeName||v.employeeId}</b><small>{v.employeeHomeEntity} / {v.employeeId}</small></span>
       <span>{a.code} / {a.productVersion}<small>{a.description}</small></span>
       <span>{amount(r.remaining)} of {amount(r.issued)} {v.uom} held<small>{r.start} · {r.days} days</small></span>
       <b data-stage={r.status}>{r.status} {open?'−':'+'}</b>
      </button>
      {open&&<div className={css.detail}>
       {r.notes.map(note=><p key={note} role="alert">{note}</p>)}
       <b>Bin {a.locationId} · Batch {a.batch||'—'} · Serial {a.serial||'—'}</b>
       <p>{v.reference} · {v.movementDate?'Movement date':'Posting date'} {r.start} · Issued by {i.operatorId} · {i.requestId}</p>
       <p>{v.remarks} {v.photoSha256&&' · Photo recorded'}</p>
       {!r.returns.length&&<p>No returns recorded.</p>}
       {r.returns.map(e=><div key={e.requestId} className={css.line}><b>{e.result.condition} · {amount(BigInt(e.result.quantityMicro))} {e.result.uom}</b><p>{istNow(Date.parse(e.recordedAt)).replace('T',' ')} IST · {e.operatorId} · {e.requestId}</p></div>)}
       {line&&<button type="button" onClick={()=>show(line.employeeId)}>Show employee in returns</button>}
      </div>}
     </section>;
    })}
   </div>
   <footer><button type="button" disabled={!page} onClick={()=>setPage(page-1)}>Previous</button>
    Page {page+1} of {Math.max(1,Math.ceil(rows.length/20))}
    <button type="button" disabled={(page+1)*20>=rows.length} onClick={()=>setPage(page+1)}>Next</button>
    <button type="button" className={s.primary} disabled={!rows.length} onClick={download}>Export custody workbook</button></footer>
  </>}
 </dialog>;
}
