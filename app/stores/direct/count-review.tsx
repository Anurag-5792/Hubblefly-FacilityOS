'use client';
import {useEffect,useRef,useState} from 'react';
import {fetchCountReview,type ReviewScope} from '../../../lib/hft/stores/count-review';
import {downloadWorkbook} from '../../masters/direct/workbook-download';
import s from '../../administration.module.css';
type Review=Awaited<ReturnType<typeof fetchCountReview>>;
export default function CountReview({scope,digest}:{scope:ReviewScope;digest:string}){
 const [result,setResult]=useState<Review|null>(null),[busy,setBusy]=useState(false),[message,setMessage]=useState('');
 const [filter,setFilter]=useState(''),[query,setQuery]=useState(''),[page,setPage]=useState(0);
 const current=useRef<AbortController|null>(null);
 useEffect(()=>()=>current.current?.abort(),[]);
 async function review(){
  current.current?.abort();
  const ctrl=new AbortController();current.current=ctrl;
  setBusy(true);setMessage('Loading the selected warehouse’s count and movement records…');setResult(null);setFilter('');setPage(0);setQuery('');
  try{
   const v=await fetchCountReview(scope,async body=>{
    const response=await fetch('/api/hft/phase1-direct',{method:'POST',headers:{'Content-Type':'application/json'},cache:'no-store',credentials:'same-origin',signal:ctrl.signal,body:JSON.stringify(body)});
    if(!response.ok)throw Error(response.status===403?'You need inventory register access for this warehouse.':'Could not load a complete inventory register. Try again.');
    return response.json();
   },digest);
   if(!ctrl.signal.aborted){setResult(v);setMessage('Review complete. No balances were changed.');}
  }catch(e){if(!ctrl.signal.aborted)setMessage(e instanceof Error?e.message:'Review unavailable.');}
  finally{if(!ctrl.signal.aborted)setBusy(false);}
 }
 const rows=(result?.rows??[]).filter(x=>(!filter||filter===x.reason)&&[x.move.name,x.move.code,x.move.location,x.move.sheet+' '+x.move.row].join(' ').toLowerCase().includes(query.trim().toLowerCase()));
 const slice=rows.slice(page*25,page*25+25);
 function exportRows(){
  const data=rows.map(({move:m,dates,openingRows,reason,related})=>[scope.legalEntityId,scope.siteId,scope.warehouseId,result?.revision??'',m.sheet,String(m.row),m.name,String(m.dimensions??''),String(m.code??''),String(m.quantity??''),m.masterUom??'',String(m.location??''),String(m.date??''),dates.join(', '),openingRows.join(', '),reason,related.join(', ')]);
  for(let i=0;i<data.length;i+=500)downloadWorkbook('HFT-count-review-'+(1+i/500),['Company','Site','Warehouse','Source revision','Register','Row','Item','Dimensions','Candidate code','Recorded quantity','Candidate unit','Location','Movement date','Count dates','Possible opening rows','Date check','Other issues to check'],data.slice(i,i+500));
 }
 return <section className={s.stack} aria-label="Opening stock reconciliation">
  <div className={s.actions}><button type="button" className={s.primary} onClick={review} disabled={busy}>{busy?'Checking dates…':result?'Recheck saved movements':'Review saved movements'}</button>
  {busy&&<button type="button" onClick={()=>{current.current?.abort();setBusy(false);setMessage('Review cancelled.');}}>Cancel</button>}
  <span role="status">{message}</span></div>
  {result&&<>
   <h3>Opening stock reconciliation</h3>
   <p>Register captured {new Date(result.revision).toLocaleString('en-IN')}. This review uses the saved register, which may differ from the latest workbook.</p>
   <p>{result.openingRows} count rows · {result.missingDates.length} missing count dates · {result.rows.length} movements · {result.rows.filter(x=>x.reason==='After count').length} after all matching counts.</p>
   <p className={s.notice}>Dates are checked against possible item and location matches. Verify units, condition, batch, serial and same-day order before using a quantity. A related issue is a lead to check, not proof of duplication.</p>
   <div className={s.actions}>
    <label>Movement check<select value={filter} onChange={e=>{setFilter(e.target.value);setPage(0);}}><option value="">All movements</option>{Array.from(new Set(result.rows.map(x=>x.reason))).sort().map(reason=><option key={reason} value={reason}>{reason} ({result.rows.filter(x=>x.reason===reason).length})</option>)}</select></label>
    <label>Filter movements<input value={query} onChange={e=>{setQuery(e.target.value);setPage(0);}} placeholder="Item, code, location or row"/></label>
    <button type="button" disabled={!rows.length} onClick={exportRows}>Export filtered movements</button>
   </div>
   <div className={s.tableWrap}><table><thead><tr><th>Register</th><th>Item</th><th>Quantity</th><th>Movement date</th><th>Count dates / rows</th><th>Check</th><th>Other issues to check</th></tr></thead>
    <tbody>{slice.map(({move:m,dates,openingRows,reason,related})=><tr key={m.sheet+m.row}><td>{m.sheet} {m.row}</td><td>{m.name} {m.dimensions}<br/><small>{m.location}</small></td><td>{m.quantity} {m.masterUom??''}</td><td>{m.date||'Unknown'}</td><td>{dates.join(', ')||'—'}<br/><small>{openingRows.join(', ')}</small></td><td>{reason}</td><td>{related.join(', ')||'—'}</td></tr>)}{!slice.length&&<tr><td colSpan={7}>No movements match your filters.</td></tr>}</tbody></table></div>
   <div className={s.actions}><button type="button" disabled={!page} onClick={()=>setPage(page-1)}>Previous movements</button><span>{rows.length} results · Page {page+1}</span><button type="button" disabled={(page+1)*25>=rows.length} onClick={()=>setPage(page+1)}>Next movements</button></div>
   {result.missingDates.length>0&&<details><summary>Count rows without usable dates ({result.missingDates.length})</summary><div className={s.tableWrap}><table><thead><tr><th>Opening row</th><th>Item</th><th>Dimensions</th><th>Location</th></tr></thead><tbody>{result.missingDates.map(x=><tr key={x.row}><td>{x.row}</td><td>{x.name}</td><td>{x.dimensions}</td><td>{x.location}</td></tr>)}</tbody></table></div></details>}
  </>}
 </section>;
}
