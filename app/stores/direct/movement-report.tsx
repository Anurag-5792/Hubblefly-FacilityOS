'use client';
import {useEffect,useRef,useState} from 'react';
import {movementFilter,movementLabel,movementWorkbook,readMovementLedger,selectMovements,type MovementReader,type MovementScope} from '../../../lib/hft/stores/movement-ledger';
import {formatSignedQuantity} from '../../../lib/hft/domain/quantity';
import {istNow} from '../../../lib/hft/stores/eway';
import {downloadBookBytes} from '../../masters/direct/workbook-download';
import css from '../dispatch/dispatch-report.module.css';
import s from '../../administration.module.css';

type Props={scope:MovementScope;disabled:boolean;read:MovementReader};
export default function MovementReport({scope,disabled,read}:Props){
 const [open,setOpen]=useState(false);return <><button type="button" disabled={disabled} onClick={()=>setOpen(true)}>Complete movement ledger</button>{open&&<Report scope={scope} read={read} close={()=>setOpen(false)}/>}</>;
}
function Report({scope,read,close}:Omit<Props,'disabled'>&{close:()=>void}){
 const dialog=useRef<HTMLDialogElement>(null);const [data,setData]=useState<{rows:Awaited<ReturnType<typeof readMovementLedger>>;at:string}|null>(null),[error,setError]=useState(''),[load,setLoad]=useState(0);
 const [filter,setFilter]=useState(movementFilter),[page,setPage]=useState(0),[detail,setDetail]=useState('');
 useEffect(()=>{dialog.current!.showModal();return()=>dialog.current?.close();},[]);
 useEffect(()=>{const c=new AbortController();setData(null);setError('');setPage(0);setDetail('');readMovementLedger(read,scope,c.signal).then(rows=>{if(!c.signal.aborted)setData({rows,at:istNow().replace('T',' ')});}).catch(e=>{if(!c.signal.aborted)setError(e instanceof Error?e.message:'Movement ledger unavailable.');});return()=>c.abort();},[scope,read,load]);
 const all=data?.rows??[],rows=selectMovements(all,filter),stock=rows.filter(x=>x.result.stockChanged===true&&!['BUILD','SHIP'].includes(x.action)),groups=rows.filter(x=>['BUILD','SHIP'].includes(x.action));
 function update(change:Partial<typeof filter>){setFilter({...filter,...change});setPage(0);setDetail('');}
 function download(){if(!data||!rows.length)return;try{downloadBookBytes('HFT-Complete-movement-ledger',movementWorkbook(rows,scope,data.at,filter,all.length));setError('');}catch{setError('No file created. Try a narrower selection.');}}
 return <dialog className={css.panel} ref={dialog} aria-labelledby="movement-ledger-title" onCancel={close}>
  <header><div><h2 id="movement-ledger-title">Complete movement ledger</h2><p>{scope.hostEntity} / {scope.hostSite} / {scope.hostWarehouse} {data&&' · '+data.at+' IST'}</p></div><button type="button" onClick={()=>setLoad(x=>x+1)}>Refresh ledger</button><button type="button" onClick={close}>Close ledger</button></header>
  {error&&<p role="alert">{error}</p>}{!data&&!error&&<p role="status">Checking every operation twice, including assembly and dispatch…</p>}
  {data&&<><p>BUILD and SHIP are workflow groups. Their CONSUME, ASSEMBLE and DISPATCH children contain the actual stock postings. They stay separate so quantities are not counted twice.</p>
   <div className={css.filters}><label>Find movement<input value={filter.query} maxLength={120} placeholder="Item, serial, batch, account or reference" onChange={e=>update({query:e.target.value})}/></label><label>Movement type<select value={filter.kind} onChange={e=>update({kind:e.target.value})}>{['All operations','Stock postings','Workflow groups','Manufacturing','Dispatch','Inward','Outward','Returns','Transfers','Counts','Opening'].map(x=><option key={x}>{x}</option>)}</select></label><button type="button" onClick={()=>update(movementFilter)}>Clear filters</button></div>
   <div className={css.totals}><div>Selected<b>{rows.length} of {all.length}</b></div><div>Stock postings<b>{stock.length}</b></div><div>Workflow groups<b>{groups.length}</b></div><div>Movement entries<b>{stock.reduce((n,x)=>n+(Array.isArray(x.result.movements)?x.result.movements.length:0),0)}</b></div></div>
   <div className={css.results}>{!rows.length&&<p>No matching movement records.</p>}{rows.slice(page*20,page*20+20).map(row=>{const r=row.result,legs=Array.isArray(r.movements)?r.movements:[],parent=['BUILD','SHIP'].includes(row.action);return <section key={row.requestId}>
    <button type="button" className={css.row} aria-expanded={detail===row.requestId} onClick={()=>setDetail(detail===row.requestId?'':row.requestId)}><span><b>{movementLabel(row.action)}</b><small>{String(r.reference??row.requestId)}</small></span><span>{String(r.code??'Workflow')}<small>{String(r.productVersion??'')}</small></span><span>{typeof r.quantityMicro==='string'?formatSignedQuantity(BigInt(r.quantityMicro))+' '+String(r.uom??''):'—'}<small>{String(r.batch??'')}{r.serial?' / '+String(r.serial):''}</small></span><span data-stage={parent?'Check':'Issued'}>{parent?'Workflow group':r.stockChanged===true?'Stock posting':'Evidence'}<small>{new Date(row.recordedAt).toLocaleString()}</small></span></button>
    {detail===row.requestId&&<div className={css.detail}><p>Request {row.requestId}{typeof r.groupRequestId==='string'&&<> · Group {r.groupRequestId}</>}</p><p>Location {String(r.locationId??'—')} · Employee {String(r.employeeId??'—')} · Operator {row.operatorId??'Not recorded'}</p>{legs.map((v,i)=>{const x=v as Record<string,unknown>;return <p key={String(x.entryId??i)}>{String(x.accountId??'EXTERNAL')} · {String(x.bucket??'')} · {String(x.location??'')} · {typeof x.deltaMicro==='string'?formatSignedQuantity(BigInt(x.deltaMicro)):''}</p>})}{parent&&Array.isArray(r.lines)&&<p>{r.lines.length} verified child operations</p>}</div>}
   </section>;})}</div>
   <footer><button type="button" disabled={!page} onClick={()=>setPage(page-1)}>Previous</button><span>{page+1} / {Math.max(1,Math.ceil(rows.length/20))}</span><button type="button" disabled={(page+1)*20>=rows.length} onClick={()=>setPage(page+1)}>Next</button><button className={s.primary} type="button" disabled={!rows.length} onClick={download}>Export complete ledger</button><small>All {rows.length} filtered operations and their movement entries</small></footer></>}
 </dialog>;
}
