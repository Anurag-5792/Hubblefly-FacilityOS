'use client';
import {useEffect,useRef,useState} from 'react';
import {agingTotals,agingWorkbook,initialAging,readInventoryAging,selectAging,type AgingFilter,type AgingRow,type AgingScope} from '../../../lib/hft/stores/inventory-aging';
import {formatQuantity as q} from '../../../lib/hft/domain/quantity';
import {movementLabel} from '../../../lib/hft/stores/movement-ledger';
import {istNow} from '../../../lib/hft/stores/eway';
import {downloadBookBytes} from '../../masters/direct/workbook-download';
import css from '../dispatch/dispatch-report.module.css';
import s from '../../administration.module.css';

type Props={scope:AgingScope;disabled:boolean;read:(body:unknown,signal:AbortSignal)=>Promise<unknown>};
const ages=['Positive stock','0–30 days','31–60 days','61–90 days','91–180 days','181–365 days','Over 365 days','Unknown','Check','Zero','All accounts'];
export default function InventoryAgingReport({scope,disabled,read}:Props){
 const [open,setOpen]=useState(false);
 return <><button type="button" disabled={disabled} onClick={()=>setOpen(true)}>Stock age &amp; inactivity</button>
  {open&&<AgingDialog scope={scope} read={read} close={()=>setOpen(false)}/>}</>;
}
function AgingDialog({scope,read,close}:Omit<Props,'disabled'>&{close:()=>void}){
 const dialog=useRef<HTMLDialogElement>(null);
 const [data,setData]=useState<{rows:AgingRow[];at:string}|null>(null),[error,setError]=useState(''),[load,reload]=useState(0);
 const [filter,setFilter]=useState<AgingFilter>(initialAging),[page,setPage]=useState(0),[detail,setDetail]=useState('');
 const {hostEntity,hostSite,hostWarehouse}=scope;
 useEffect(()=>{const d=dialog.current!;d.showModal();return()=>d.close();},[]);
 useEffect(()=>{
  const controller=new AbortController(),at=istNow();
  setData(null);setError('');setPage(0);setDetail('');
  readInventoryAging(read,{hostEntity,hostSite,hostWarehouse},controller.signal,at).then(rows=>{if(!controller.signal.aborted)setData({rows,at});})
   .catch(e=>{if(!controller.signal.aborted)setError(e instanceof Error?e.message:'Stock age report unavailable.');});
  return()=>controller.abort();
 },[read,hostEntity,hostSite,hostWarehouse,load]);
 const all=data?.rows??[],rows=selectAging(all,filter),totals=agingTotals(rows),first=page*20;
 const change=(patch:Partial<AgingFilter>)=>{setFilter(f=>({...f,...patch}));setPage(0);setDetail('');setError('');};
 const download=()=>{
  if(!data||!rows.length)return;
  try{downloadBookBytes('HFT-Stock-age-'+hostWarehouse+'-'+data.at.slice(0,10),agingWorkbook(rows,scope,data.at,filter,all.length));}
  catch(e){setError((e as Error).message.includes('No matching')?'No matching accounts to export.':'No file created. Narrow the selection and retry.');}
 };
 return <dialog className={css.panel} ref={dialog} aria-labelledby="aging-title" onCancel={close} style={{overflowWrap:'anywhere'}}>
  <header><div><small>STORES · WAREHOUSE REPORT</small><h2 id="aging-title">Stock age &amp; inactivity</h2>
   <p>{hostEntity} / {hostSite} / {hostWarehouse}{data&&' · '+data.at.replace('T',' ')+' IST'}</p></div>
   <button type="button" onClick={()=>reload(x=>x+1)}>Refresh</button><button type="button" onClick={close}>Close report</button></header>
  {!data&&!error&&<p role="status">Reading all posted balances and movement history twice…</p>}
  {error&&<p role="alert">{error}</p>}
  {data&&<>
   <p>Age is the number of whole IST calendar days since the last stock operation touching the exact balance account. Unknown means no matching movement was returned. Check means the current balance does not match its latest movement evidence. This report does not value, reserve or move stock.</p>
   <div className={css.filters}>
    <label>Match by<select value={filter.by} onChange={e=>change({by:e.target.value as AgingFilter['by'],query:''})}>{['All fields','Item code','Serial','Batch','Balance ID'].map(x=><option key={x}>{x}</option>)}</select></label>
    <label>{filter.by==='All fields'?'Find stock':'Exact '+filter.by}<input value={filter.query} maxLength={150} placeholder={filter.by==='All fields'?'Code, name, bin, employee…':'Case sensitive'} onChange={e=>change({query:e.target.value})}/></label>
    <label>Age bucket<select value={filter.age} onChange={e=>change({age:e.target.value})}>{ages.map(x=><option key={x}>{x}</option>)}</select></label>
    <button type="button" onClick={()=>{setFilter(initialAging);setPage(0);setDetail('');}}>Clear filters</button>
   </div>
   <div className={css.totals}>
    <div>Accounts<b>{rows.length} of {all.length}</b></div><div>Over 180 days<b>{rows.filter(x=>['181–365 days','Over 365 days'].includes(x.age)).length}</b></div>
    <div>Unknown age<b>{rows.filter(x=>x.age==='Unknown').length}</b></div><div>Check<b>{rows.filter(x=>x.age==='Check').length}</b></div>
   </div>
   {totals.map(x=><p key={x.age+x.uom}><strong>{x.age} · {x.uom}</strong> · {x.accounts} accounts · {q(x.quantity)} recorded · {q(x.reserved)} reserved</p>)}
   <div className={css.results}>
    {!rows.length&&<p>{all.length?'No matching balance accounts.':'No posted balances in this warehouse.'}</p>}
    {rows.slice(first,first+20).map(row=>{const {p,count,held,age,days,latest,ageIssues}=row,open=detail===p.accountId;return <section key={p.accountId}>
     <button type="button" className={css.row} aria-expanded={open} onClick={()=>setDetail(open?'':p.accountId)}>
      <span><b>{p.code}</b><small>{p.description} · {p.productVersion}</small></span><span>{p.locationId||'Missing bin'}<small>{p.batch&&'Batch '+p.batch+' '}{p.serial&&'Serial '+p.serial}</small></span>
      <span>{q(count)} {p.uom}<small>{q(held)} reserved</small></span><span data-stage={age==='Check'?'Check':age==='Unknown'?'Awaiting issue':'Issued'}>{age}<small>{days===null?'No verified age':days+' days'}</small></span>
     </button>
     {open&&<div className={css.detail}><b>{p.bucket} · {p.condition} · balance revision {p.accountVersion}</b>
      {latest?<><p>{movementLabel(latest.operation.action)} · {latest.day} IST · {latest.operation.operatorId??'Operator not recorded'}</p><small>Movement {latest.operation.requestId}</small></>:<p>No matching movement entry was returned for this account.</p>}
      {ageIssues.length>0&&<p role="alert">{ageIssues.join(' · ')}</p>}<small>Balance {p.accountId}</small>
     </div>}
    </section>;})}
   </div>
   <footer><button type="button" disabled={!first} onClick={()=>setPage(x=>x-1)}>Previous</button><span>{rows.length?first+1:0}–{Math.min(first+20,rows.length)} of {rows.length}</span>
    <button type="button" disabled={first+20>=rows.length} onClick={()=>setPage(x=>x+1)}>Next</button>
    <button type="button" className={s.primary} disabled={!rows.length} onClick={download}>Export aging statement</button></footer>
  </>}
 </dialog>;
}
