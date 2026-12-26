'use client';
import {useEffect,useRef,useState} from 'react';
import {initialWarehouse,readWarehouse,selectPositions,stockTotals,warehouseWorkbook,type CheckedPosition,type WarehouseScope} from '../../../lib/hft/stores/warehouse-statement';
import {formatQuantity as q} from '../../../lib/hft/domain/quantity';
import {istNow} from '../../../lib/hft/stores/eway';
import {downloadBookBytes} from '../../masters/direct/workbook-download';
import css from '../dispatch/dispatch-report.module.css';
import s from '../../administration.module.css';

type Props={scope:WarehouseScope;disabled:boolean;read:(body:unknown,signal:AbortSignal)=>Promise<unknown>};
export default function WarehouseReport({scope,disabled,read}:Props){
 const [open,setOpen]=useState(false);
 return <><button type="button" disabled={disabled} onClick={()=>setOpen(true)}>Warehouse statement</button>
  {open&&<Statement read={read} scope={scope} close={()=>setOpen(false)}/>}</>;
}
function Statement({scope,read,close}:Omit<Props,'disabled'>&{close:()=>void}){
 const d=useRef<HTMLDialogElement>(null);
 const [data,setData]=useState<{rows:CheckedPosition[];at:string}|null>(null),[error,setError]=useState(''),[load,setLoad]=useState(0);
 const [f,setFilter]=useState(initialWarehouse),[page,setPage]=useState(0),[detail,setDetail]=useState('');
 const {hostEntity,hostSite,hostWarehouse}=scope;
 useEffect(()=>{const el=d.current!;el.showModal();return ()=>el.close();},[]);
 useEffect(()=>{
  const c=new AbortController();
  setData(null);setError('');setPage(0);setDetail('');
  readWarehouse(read,{hostEntity,hostSite,hostWarehouse},c.signal).then(rows=>{
   if(!c.signal.aborted)setData({rows,at:istNow().replace('T',' ')});
  }).catch(e=>{if(!c.signal.aborted)setError(e instanceof Error?e.message:'Warehouse statement unavailable.');});
  return ()=>c.abort();
 },[read,hostEntity,hostSite,hostWarehouse,load]);
 const all=data?.rows??[],rows=selectPositions(all,f),groups=stockTotals(rows),alerts=all.filter(r=>r.issues.length).length;
 const bins=[...new Set(all.map(r=>r.p.locationId).filter(Boolean))].sort();
 function update(change:Partial<typeof f>){setFilter({...f,...change});setPage(0);setDetail('');}
 function download(){
  if(!data||!rows.length)return;
  try{downloadBookBytes('HFT-Warehouse-statement',warehouseWorkbook(rows,scope,data.at,f,all.length));setError('');}
  catch{setError('No file created. Try a narrower selection.');}
 }
 return <dialog className={css.panel} ref={d} aria-labelledby="warehouse-title" onCancel={close} style={{overflowWrap:'anywhere'}}>
  <header><div><h2 id="warehouse-title">Warehouse statement</h2><p>{hostEntity} / {hostSite} / {hostWarehouse} {data&&' · '+data.at+' IST'}</p></div>
   <button type="button" onClick={()=>{setData(null);setLoad(x=>x+1);}}>Refresh statement</button>
   <button type="button" onClick={close}>Close statement</button></header>
  {error&&<p role="alert">{error}</p>}
  {!data&&!error&&<p role="status">Checking all posted balance accounts twice…</p>}
  {data&&<>
   <p>All posted accounts in this warehouse, independent of the page search. Unreserved shows good stock in the Available bucket after reservations. Item status, location and holds are checked again at issue. Unposted counts are excluded.</p>
   <div className={css.filters}>
    <label>Match by<select value={f.by} onChange={e=>update({by:e.target.value,query:''})}>{['All fields','Item code','Serial','Batch'].map(x=><option key={x}>{x}</option>)}</select></label>
    <label>{f.by==='All fields'?'Find stock':'Exact '+f.by}<input value={f.query} maxLength={150} placeholder={f.by==='All fields'?'Code, name, bin, employee…':'Case sensitive'} onChange={e=>update({query:e.target.value})}/></label>
    <label>Stock status<select value={f.status} onChange={e=>update({status:e.target.value})}>
     {['All balances','Nonzero','Has unreserved','Has reservations','Custody','Damage or quarantine','Other stock','Check','Zero'].map(x=><option key={x}>{x}</option>)}</select></label>
    <label>Bin<select value={f.bin} onChange={e=>update({bin:e.target.value})}><option value="">All bins</option>
     {f.bin&&!bins.includes(f.bin)&&<option value={f.bin}>{f.bin} (absent)</option>}{bins.map(x=><option key={x}>{x}</option>)}</select></label>
    <button type="button" onClick={()=>update(initialWarehouse)}>Clear filters</button>
   </div>
   <div className={css.totals}>
    <div>Accounts<b>{rows.length} of {all.length}</b></div><div>With unreserved stock<b>{rows.filter(r=>r.free).length}</b></div>
    <div>With reservations<b>{rows.filter(r=>r.held).length}</b></div><div>Need checking<b>{rows.filter(r=>r.issues.length).length}</b></div>
   </div>
   {alerts>0&&<p role="alert">{alerts} warehouse accounts need checking and are excluded from item totals. <button type="button" onClick={()=>update({...initialWarehouse,status:'Check'})}>Show checks</button></p>}
   {groups.length===1&&<p><b>{groups[0].p.code} · {groups[0].p.productVersion}</b> · In selection · {q(groups[0].free)} {groups[0].p.uom} unreserved · {q(groups[0].held)} reserved · {q(groups[0].custody)} custody · {q(groups[0].damage+groups[0].quarantine)} damaged or quarantined</p>}
   <div className={css.results}>
    {!rows.length&&<p>{all.length?'No matching balance accounts.':'No posted balances in this warehouse.'}</p>}
    {rows.slice(page*20,page*20+20).map(({p,count,held,free,issues,state})=><section key={p.accountId}>
     <button type="button" className={css.row} aria-expanded={detail===p.accountId} onClick={()=>setDetail(detail===p.accountId?'':p.accountId)}>
      <span><b>{p.code}</b><small>{p.description} · {p.productVersion}</small></span>
      <span>{p.locationId||'Missing bin'}<small>{p.batch&&'Batch '+p.batch+' '}{p.serial&&'Serial '+p.serial}</small></span>
      <span>{q(count)} {p.uom}<small>{q(held)} reserved</small></span>
      <span data-stage={issues.length?'Check':free?'Issued':''}>{state}<small>{issues.length?'Excluded':q(free)+' unreserved'}</small></span>
     </button>
     {detail===p.accountId&&<div className={css.detail}>
      <b>{p.bucket} · {p.condition} · {p.tracking}</b>
      {p.custodianEmployeeId&&<p>Employee {p.custodianHomeEntity} / {p.custodianEmployeeId}</p>}
      {p.serial&&<p>Registry {p.serialState||'missing'} · Warehouse {p.serialWarehouseId||'unknown'} · Original batch {p.serialBatchNo||'—'} · Revision {p.serialRegistryVersion||'—'}</p>}
      {issues.length>0&&<p role="alert">{issues.join(' · ')}</p>}
      <small>Balance {p.accountId} · Revision {p.accountVersion}</small>
     </div>}
    </section>)}
   </div>
   <footer>
    <button type="button" disabled={!page} onClick={()=>setPage(page-1)}>Previous</button>
    <span>{page+1} / {Math.max(1,Math.ceil(rows.length/20))}</span>
    <button type="button" disabled={(page+1)*20>=rows.length} onClick={()=>setPage(page+1)}>Next</button>
    <button type="button" className={s.primary} disabled={!rows.length} onClick={download}>Export warehouse statement</button>
    <small>All {rows.length} matching accounts · {groups.length} item, version and unit groups</small>
   </footer>
  </>}
 </dialog>;
}
