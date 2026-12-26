'use client';
import {useEffect,useRef,useState} from 'react';
import {initialReplay,readStockReplay,replayWorkbook,selectReplay,type ReplayAudit,type ReplayFilter,type ReplayScope} from '../../../lib/hft/stores/stock-replay';
import {formatQuantity as q,formatSignedQuantity as signed} from '../../../lib/hft/domain/quantity';
import {movementLabel} from '../../../lib/hft/stores/movement-ledger';
import {istNow} from '../../../lib/hft/stores/eway';
import {downloadBookBytes} from '../../masters/direct/workbook-download';
import css from '../dispatch/dispatch-report.module.css';
import s from '../../administration.module.css';

type Props={scope:ReplayScope;disabled:boolean;read:(body:unknown,signal:AbortSignal)=>Promise<unknown>};
const statuses=['All accounts','Review required','Matched','Unknown','Check','Zero'];
export default function StockReplayReport({scope,disabled,read}:Props){
 const [open,setOpen]=useState(false);
 return <><button type="button" disabled={disabled} onClick={()=>setOpen(true)}>Stock replay audit</button>{open&&<ReplayDialog scope={scope} read={read} close={()=>setOpen(false)}/>}</>;
}
function ReplayDialog({scope,read,close}:Omit<Props,'disabled'>&{close:()=>void}){
 const dialog=useRef<HTMLDialogElement>(null);
 const [data,setData]=useState<{audit:ReplayAudit;at:string}|null>(null),[error,setError]=useState(''),[load,reload]=useState(0);
 const [filter,setFilter]=useState<ReplayFilter>(initialReplay),[page,setPage]=useState(0),[detail,setDetail]=useState('');
 const {hostEntity,hostSite,hostWarehouse}=scope;
 useEffect(()=>{const d=dialog.current!;d.showModal();return()=>d.close();},[]);
 useEffect(()=>{const controller=new AbortController(),at=istNow();setData(null);setError('');setPage(0);setDetail('');
  readStockReplay(read,{hostEntity,hostSite,hostWarehouse},controller.signal).then(audit=>{if(!controller.signal.aborted)setData({audit,at});})
   .catch(e=>{if(!controller.signal.aborted)setError(e instanceof Error?e.message:'Stock replay audit unavailable.');});
  return()=>controller.abort();
 },[read,hostEntity,hostSite,hostWarehouse,load]);
 const audit=data?.audit,all=audit?.rows??[],rows=selectReplay(all,filter),first=page*20;
 const change=(patch:Partial<ReplayFilter>)=>{setFilter(f=>({...f,...patch}));setPage(0);setDetail('');setError('');};
 const download=()=>{if(!data)return;try{downloadBookBytes('HFT-Stock-replay-'+hostWarehouse+'-'+data.at.slice(0,10),replayWorkbook(data.audit,rows,scope,data.at,filter,all.length));}
  catch{setError('No replay evidence matched this selection.');}};
 return <dialog className={css.panel} ref={dialog} aria-labelledby="replay-title" onCancel={close} style={{overflowWrap:'anywhere'}}>
  <header><div><small>STORES · WAREHOUSE REPORT</small><h2 id="replay-title">Stock replay integrity</h2><p>{hostEntity} / {hostSite} / {hostWarehouse}{data&&' · '+data.at.replace('T',' ')+' IST'}</p></div>
   <button type="button" onClick={()=>reload(x=>x+1)}>Refresh</button><button type="button" onClick={close}>Close audit</button></header>
  {!data&&!error&&<p role="status">Reading all posted balances and movement history twice…</p>}{error&&<p role="alert">{error}</p>}
  {audit&&<>
   <p>Matched means the complete returned quantity and revision chain ends at the current exact account. Unknown is not treated as matched. Check can indicate a gap, duplicate replay, arithmetic error, identity conflict or final-balance mismatch. This audit does not repair or post stock.</p>
   <div className={css.filters}>
    <label>Match by<select value={filter.by} onChange={e=>change({by:e.target.value as ReplayFilter['by'],query:''})}>{['All fields','Item code','Serial','Batch','Balance ID'].map(x=><option key={x}>{x}</option>)}</select></label>
    <label>{filter.by==='All fields'?'Find evidence':'Exact '+filter.by}<input value={filter.query} maxLength={150} placeholder={filter.by==='All fields'?'Code, request, serial, batch…':'Case sensitive'} onChange={e=>change({query:e.target.value})}/></label>
    <label>Replay status<select value={filter.status} onChange={e=>change({status:e.target.value})}>{statuses.map(x=><option key={x}>{x}</option>)}</select></label>
    <button type="button" onClick={()=>{setFilter(initialReplay);setPage(0);setDetail('');}}>Clear filters</button>
   </div>
   <div className={css.totals}><div>Accounts<b>{rows.length} of {all.length}</b></div><div>Matched<b>{all.filter(x=>x.status==='Matched').length}</b></div><div>Unknown<b>{all.filter(x=>x.status==='Unknown').length}</b></div><div>Check<b>{all.filter(x=>x.status==='Check').length}</b></div></div>
   {(audit.operationChecks.length>0||audit.orphans.length>0)&&<p role="alert">{audit.operationChecks.length} operation checks · {audit.orphans.length} orphan account histories. Export the audit for exact IDs.</p>}
   <div className={css.results}>{!rows.length&&<p>No matching balance accounts.</p>}
    {rows.slice(first,first+20).map(row=>{const {p,status,steps,replayIssues,replayWarnings}=row,open=detail===p.accountId,last=steps.at(-1);return <section key={p.accountId}>
     <button type="button" className={css.row} aria-expanded={open} onClick={()=>setDetail(open?'':p.accountId)}>
      <span><b>{p.code}</b><small>{p.description} · {p.productVersion}</small></span><span>{p.locationId||'Missing bin'}<small>{p.batch&&'Batch '+p.batch+' '}{p.serial&&'Serial '+p.serial}</small></span>
      <span>{q(row.count)} {p.uom}<small>{steps.length} replay steps · revision {p.accountVersion}</small></span><span data-stage={status==='Check'?'Check':status==='Unknown'?'Awaiting issue':'Issued'}>{status}<small>{last?movementLabel(last.operation.action):'No movement evidence'}</small></span>
     </button>
     {open&&<div className={css.detail}><b>{p.bucket} · {p.condition} · balance {p.accountId}</b>
      {steps.length?<>{steps.slice(-10).map(step=><p key={step.operation.requestId+':'+step.leg.entryId}>{movementLabel(step.operation.action)} · {signed(BigInt(step.leg.deltaMicro))} {p.uom} · {step.leg.beforeVersion??'new'} → {step.leg.afterVersion??'missing'}<br/><small>{step.operation.recordedAt} · {step.operation.requestId}</small></p>)}{steps.length>10&&<small>Showing the latest 10 of {steps.length} steps. Export for the full chain.</small>}</>:<p>No movement history was returned for this account.</p>}
      {replayIssues.length>0&&<p role="alert">{replayIssues.join(' · ')}</p>}{replayWarnings.length>0&&<p>{replayWarnings.join(' · ')}</p>}
     </div>}
    </section>;})}
   </div>
   <footer><button type="button" disabled={!first} onClick={()=>setPage(x=>x-1)}>Previous</button><span>{rows.length?first+1:0}–{Math.min(first+20,rows.length)} of {rows.length}</span><button type="button" disabled={first+20>=rows.length} onClick={()=>setPage(x=>x+1)}>Next</button>
    <button type="button" className={s.primary} disabled={!rows.length&&!audit.operationChecks.length&&!audit.orphans.length} onClick={download}>Export replay audit</button></footer>
  </>}
 </dialog>;
}
