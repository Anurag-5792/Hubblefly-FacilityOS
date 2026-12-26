'use client';
import {useEffect,useState} from 'react';
import {readOpening,type VerifiedReview} from '../../../lib/hft/stores/opening-review';
import {countMatches} from '../../../lib/hft/stores/balance-navigation';
import s from '../../administration.module.css';

type Scope={legalEntityId:string;siteId:string;warehouseId:string};
export default function SavedCountSearch({scope,query,disabled,choose}:{scope:Scope;query:string;disabled:boolean;choose:(code:string)=>void}){
 const [open,setOpen]=useState(false);
 return <>
  <button type="button" disabled={disabled} aria-expanded={open} onClick={()=>setOpen(!open)}>{open?'Hide saved count':'Search saved count'}</button>
  {open&&<Matches scope={scope} query={query} disabled={disabled} choose={code=>{setOpen(false);choose(code);}}/>}
 </>;
}

function Matches({scope,query,disabled,choose}:{scope:Scope;query:string;disabled:boolean;choose:(code:string)=>void}){
 const [review,setReview]=useState<VerifiedReview|null>(null),[status,setStatus]=useState('Checking saved count…');
 const [limit,setLimit]=useState(20);
 useEffect(()=>{
  const c=new AbortController();
  fetch('/api/hft/phase1-direct',{method:'POST',credentials:'same-origin',cache:'no-store',headers:{'Content-Type':'application/json'},signal:c.signal,
   body:JSON.stringify({action:'OPENING_REVIEW',hostEntity:scope.legalEntityId,hostSite:scope.siteId,hostWarehouse:scope.warehouseId})})
  .then(async r=>{if(!r.ok)throw Error();return readOpening(await r.json(),scope);})
  .then(value=>{if(!c.signal.aborted){setReview(value);setStatus(value?'':'No saved count for this warehouse.');}})
  .catch(()=>{if(!c.signal.aborted)setStatus('Saved count unavailable. Check warehouse access or retry.');});
  return()=>c.abort();
 },[scope]);
 const rows=review?.opening.filter(x=>countMatches(x,query))??[];
 return <section className="panel" aria-label="Saved count references">
  <h3>Saved count · reference only</h3>
  <p>Use Item search above for a sheet number, name, code, size, label, batch or shelf. These observations do not establish available stock.</p>
  <p role="status">{status||(rows.length===1?'1 matching count row':rows.length+' matching count rows')}</p>
  {rows.length>0&&<div className={s.tableWrap}><table><thead><tr><th>Count row / sheet no.</th><th>Item / size</th><th>Code</th><th>Recorded shelf</th><th>Posted stock</th></tr></thead>
   <tbody>{rows.slice(0,limit).map(r=><tr key={r.row}><td>{r.row}{r.no&&r.no!==String(r.row)?' / '+r.no:''}</td><td>{r.name} {r.size}</td><td>{r.code||'No code'}</td><td>{r.location||'—'}</td>
    <td>{r.code&&!r.test&&r.code.length<=80?<button type="button" disabled={disabled} onClick={()=>choose(r.code)}>Check all positions</button>:'Reference only'}</td></tr>)}</tbody></table></div>}
  {rows.length>limit&&<button type="button" onClick={()=>setLimit(n=>n+20)}>Show more count rows</button>}
 </section>;
}
