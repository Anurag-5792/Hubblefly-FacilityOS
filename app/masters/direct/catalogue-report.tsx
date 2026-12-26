'use client';
import {useEffect,useRef,useState} from 'react';
import {catalogueWorkbook,checkCatalogue,emptyCatalogueFilter,readCatalogue,selectCatalogue,type CatalogueReader,type CatalogueScope} from '../../../lib/hft/masters/catalogue-completeness';
import {formatQuantity} from '../../../lib/hft/domain/quantity';
import {istNow} from '../../../lib/hft/stores/eway';
import {downloadBookBytes} from './workbook-download';
import css from '../../stores/dispatch/dispatch-report.module.css';
import s from '../../administration.module.css';

type Props={scope:CatalogueScope;disabled:boolean;read:CatalogueReader};
export default function CatalogueReport({scope,disabled,read}:Props){
 const [open,setOpen]=useState(false);
 return <><button type="button" disabled={disabled} onClick={()=>setOpen(true)}>Catalogue completeness</button>
  {open&&<Report scope={scope} read={read} close={()=>setOpen(false)}/>}</>;
}
function Report({scope,read,close}:Omit<Props,'disabled'>&{close:()=>void}){
 const dialog=useRef<HTMLDialogElement>(null);
 const [data,setData]=useState<{rows:ReturnType<typeof checkCatalogue>;at:string}|null>(null),[error,setError]=useState(''),[load,setLoad]=useState(0);
 const [filter,setFilter]=useState(emptyCatalogueFilter),[page,setPage]=useState(0),[detail,setDetail]=useState('');
 useEffect(()=>{const d=dialog.current!;d.showModal();return()=>d.close();},[]);
 useEffect(()=>{const c=new AbortController();setData(null);setError('');setPage(0);setDetail('');
  readCatalogue(read,scope,c.signal).then(items=>{if(!c.signal.aborted)setData({rows:checkCatalogue(items),at:istNow().replace('T',' ')});})
   .catch(e=>{if(!c.signal.aborted)setError(e instanceof Error?e.message:'Catalogue report unavailable.');});return()=>c.abort();
 },[scope,read,load]);
 const all=data?.rows??[],rows=selectCatalogue(all,filter),types=[...new Set(all.map(x=>x.type))].sort();
 function update(change:Partial<typeof filter>){setFilter({...filter,...change});setPage(0);setDetail('');}
 function download(){if(!data||!rows.length)return;try{downloadBookBytes('HFT-Catalogue-completeness',catalogueWorkbook(rows,scope,data.at,filter,all.length));setError('');}catch{setError('No file created. Try a narrower selection.');}}
 return <dialog className={css.panel} ref={dialog} aria-labelledby="catalogue-report-title" onCancel={close}>
  <header><div><h2 id="catalogue-report-title">Catalogue completeness</h2><p>{scope.hostEntity} / {scope.hostSite} / {scope.hostWarehouse} {data&&' · '+data.at+' IST'}</p></div>
   <button type="button" onClick={()=>setLoad(x=>x+1)}>Refresh report</button><button type="button" onClick={close}>Close report</button></header>
  {error&&<p role="alert">{error}</p>}{!data&&!error&&<p role="status">Checking the full authorised item directory twice…</p>}
  {data&&<><p>Recorded values are evidence. Suggested battery, ESC and motor fields are prompts for verification. Blank values are never inferred. Available quantity is informational and is checked again before stock operations.</p>
   <div className={css.filters}>
    <label>Find item<input value={filter.query} maxLength={120} placeholder="Code, name, make or rating" onChange={e=>update({query:e.target.value})}/></label>
    <label>Review status<select value={filter.status} onChange={e=>update({status:e.target.value})}>{['All items','Needs review','Complete','Inactive','Missing item category','No structured specifications','No active stock identity','Unverified suggested fields'].map(x=><option key={x}>{x}</option>)}</select></label>
    <label>Component type<select value={filter.type} onChange={e=>update({type:e.target.value})}><option>All types</option>{types.map(x=><option key={x}>{x}</option>)}</select></label>
    <label>Tracking<select value={filter.tracking} onChange={e=>update({tracking:e.target.value})}>{['All tracking','NONE','BATCH','SERIAL','BATCH_SERIAL'].map(x=><option key={x}>{x}</option>)}</select></label>
    <button type="button" onClick={()=>update(emptyCatalogueFilter)}>Clear filters</button>
   </div>
   <div className={css.totals}><div>Selected<b>{rows.length} of {all.length}</b></div><div>Need review<b>{rows.filter(x=>x.status==='Needs review').length}</b></div><div>Complete<b>{rows.filter(x=>x.status==='Complete').length}</b></div><div>Inactive<b>{rows.filter(x=>x.status==='Inactive').length}</b></div></div>
   <div className={css.results}>{!rows.length&&<p>No matching catalogue items.</p>}{rows.slice(page*20,page*20+20).map(({item,activeVersions,issues,prompts,status,type})=><section key={item.code}>
    <button type="button" className={css.row} aria-expanded={detail===item.code} onClick={()=>setDetail(detail===item.code?'':item.code)}>
     <span><b>{item.code}</b><small>{item.description||'Name not recorded'}</small></span><span>{type}<small>{item.itemGroups.join(' / ')||'Missing category'}</small></span>
     <span>{formatQuantity(BigInt(item.availableMicro))} {item.uom}<small>{activeVersions.length} active identities · {item.tracking}</small></span><span data-stage={issues.length?'Check':'Issued'}>{status}<small>{issues.length} checks</small></span>
    </button>
    {detail===item.code&&<div className={css.detail}><b>{item.specification?.make||'Make missing'} · {item.specification?.model||'Model missing'}</b>
     <p>MPN {item.specification?.partNumber||'missing'} · Master revision {item.version} · {item.active?'Active item':'Inactive item'}</p>
     {issues.length>0&&<p role="alert">{issues.join(' · ')}</p>}{prompts.length>0&&<p>Suggested fields to verify · {prompts.join(' · ')}</p>}
     <p>{item.specification?.ratings.map(x=>x.parameter+' '+x.value+' '+x.unit).join(' · ')||'No recorded ratings'}</p></div>}
   </section>)}</div>
   <footer><button type="button" disabled={!page} onClick={()=>setPage(page-1)}>Previous</button><span>{page+1} / {Math.max(1,Math.ceil(rows.length/20))}</span><button type="button" disabled={(page+1)*20>=rows.length} onClick={()=>setPage(page+1)}>Next</button>
    <button className={s.primary} type="button" disabled={!rows.length} onClick={download}>Export catalogue report</button><small>All {rows.length} filtered items across directory pages</small></footer></>}
 </dialog>;
}
