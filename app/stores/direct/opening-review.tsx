'use client';
import {useEffect,useMemo,useRef,useState} from 'react';
import {observationStatus,packEstimate,variantChecks,readOpening,type VerifiedReview} from '../../../lib/hft/stores/opening-review';
import OpeningComparison from './opening-comparison';
import OpeningAnswers from './opening-answers';
import {traceOpening,traceSheets,traceFilter} from '../../../lib/hft/stores/opening-trace';
import {compactReview} from '../../../lib/hft/masters/p3-xlsx-transfer';
import {downloadBookBytes,downloadWorkbook} from '../../masters/direct/workbook-download';
import type {ReviewScope} from '../../../lib/hft/stores/count-review';
import css from './opening-review.module.css';

const match=(term:string,...fields:(string|number)[])=>!term||fields.join(' ').toLowerCase().includes(term);
const pagesize=20;
type View='mixed'|'repeated'|'all'|'unclassified'|'pieces'|'units'|'movements'|'variance';
export default function OpeningReview({scope}:{scope:ReviewScope}){
 const {legalEntityId:hostEntity,siteId:hostSite,warehouseId:hostWarehouse}=scope;
 const [review,setReview]=useState<VerifiedReview|null>(null),[error,setError]=useState(''),[retry,setRetry]=useState(0);
 const [filter,setFilter]=useState<View|null>(null),[query,setQuery]=useState(''),[page,setPage]=useState(0);
 const [link,setLink]=useState(''),[exportError,setExportError]=useState('');
 const links=useMemo(()=>review?traceOpening(review):null,[review]);
 const countIndex=useMemo(()=>new Map(links?.counts.map(t=>[t.x.row,t])),[links]);
 const table=useRef<HTMLDivElement>(null),attached=useRef<VerifiedReview|null>(null);
 useEffect(()=>{attached.current=review;return ()=>{attached.current=null;};},[review]);
 useEffect(()=>{
  const c=new AbortController();
  setError('');setReview(null);setLink('');setExportError('');setFilter(null);setPage(0);setQuery('');
  const params={action:'OPENING_REVIEW',hostEntity,hostSite,hostWarehouse};
  void fetch('/api/hft/phase1-direct',{method:'POST',headers:{'Content-Type':'application/json'},cache:'no-store',credentials:'same-origin',signal:c.signal,body:JSON.stringify(params)}).then(async r=>{
   if(!r.ok)throw Error();
   const value=await readOpening(await r.json(),{legalEntityId:hostEntity,siteId:hostSite,warehouseId:hostWarehouse});
   if(!c.signal.aborted){if(!value)setError('No opening review is saved in this warehouse.');else setReview(value);}
  }).catch(()=>{if(!c.signal.aborted)setError('The opening review could not be verified. Refresh or check warehouse access.');});
  return()=>c.abort();
 },[hostEntity,hostSite,hostWarehouse,retry]);
 useEffect(()=>{if(table.current)table.current.scrollTop=0;},[filter,page,query,link]);
 if(!review||!links)return <p role="status">{error||'Checking opening count…'} {error&&<button type="button" onClick={()=>setRetry(i=>i+1)}>Retry count review</button>}</p>;
 const rows=review.opening.map(o=>({...o,...observationStatus(o)}));
 const pack=packEstimate(review);
 const {mixed,repeated}=variantChecks(review.opening);
 const variantMode=filter==='mixed'||filter==='repeated';
 const gated=rows.filter(r=>r.condition==='Unclassified'),pieces=rows.filter(r=>r.alias),other=rows.filter(r=>r.mismatch);
 const controls=review.variances.length+review.comparableMatches;
 const cards=[['all','Opening rows',rows.length],['unclassified','Unclassified',gated.length],['pieces','Pcs = Nos',pieces.length],['units','Other unit differences',other.length]] as const;
 const term=query.trim().toLowerCase(),exact=/^\d+$/.test(term);
 const checkedRows=variantMode?rows.filter(x=>(filter==='mixed'?mixed:repeated).has(x.code)).sort((a,b)=>a.code.localeCompare(b.code)||a.row-b.row):rows;
 const counts=(variantMode?checkedRows:filter==='pieces'?pieces:filter==='unclassified'?gated:filter==='units'?other:rows)
  .filter(x=>exact?String(x.row)===term:match(term,x.row,x.name,x.size,x.code,x.label,x.condition,x.catalogueName,x.location,x.notes));
 const linked=links.moves.filter(t=>traceFilter(t,exact?'':term,link)&&(!exact||String(t.m.row)===term));
 const moves=linked.map(t=>t.m);
 const diffs=review.variances.filter(v=>exact?String(v.row)===term:match(term,v.row,v.name,v.notes));
 const isMove=filter==='movements',isVariance=filter==='variance';
 const length=isMove?moves.length:isVariance?diffs.length:counts.length;
 const first=page*pagesize,last=first+pagesize;
 function select(view:View|null,search=''){setQuery(search);setPage(0);setFilter(view);setLink('');setExportError('');}
 async function evidence(selected:boolean){
  if(!review)return;
  try{
   const sheets=traceSheets(review,[hostEntity,hostSite,hostWarehouse].join(' / '),selected?linked:undefined);
   const file=await compactReview(sheets);
   if(!attached.current||attached.current!==review)return;
   downloadBookBytes(selected?'HFT-Movement-evidence':'HFT-Opening-evidence',file);
   setExportError('');
  }catch{setExportError('The complete export could not be created. Select fewer movements and retry.');}
 }
 function exportRows(){
  if(!review)return;
  const columns=isMove?['Register','Row','Name','Size','Source quantity','Suggested unit','Date','Bin or box','Possible opening rows','Review']:
   isVariance?['Current Stock row','Item','Displayed','Working figure','Reason']:
   ['Opening row','S. No.','Item','Dimensions','Code','Quantity','Recorded unit','Catalogue unit','Comparison','Condition','Date','Location','Tracking','Batch','Label reference','Catalogue description','Notes'];
  const entries=isMove?moves.map(m=>[m.sheet,String(m.row),m.name,m.size,m.qty,m.unit,m.date,m.bin,m.possible,m.notes]):
   isVariance?diffs.map(v=>[String(v.row),v.name,v.displayed,v.working,v.notes]):
   counts.map(x=>[String(x.row),x.no,x.name,x.size,x.code,x.qty,x.unit,x.catalogueUnit,x.description,x.condition,x.date,x.location,x.tracking,x.batch,x.label,x.catalogueName,x.notes]);
  if(!isMove&&!isVariance){
   const fields=['Make (manufacturer)','Manufacturer part number','Model / revision','Component type','Chemistry','Cell configuration','Capacity','Capacity unit','Continuous C-rating','Burst C-rating','Confirmed dimensions with units','Continuous current (A)','Peak current (A)','Voltage range (V)','Power (W)','Other ratings with units','Other distinguishing specifications','Label or datasheet reference','Confirmed item code'];
   columns.push(...fields);
   for(const line of entries)line.push(...fields.map(()=>''));
  }
  for(let i=0;i<entries.length;i+=500)downloadWorkbook('HFT-count-'+filter+'-'+(i/500+1),[...columns,'Scope','Source modified','Source SHA-256','Availability'],
   entries.slice(i,i+500).map(x=>[...x,[hostEntity,hostSite,hostWarehouse].join(' / '),review.revision,review.workbookHash,'Review only · excluded from manufacturing and issue']));
 }
 return <section className={css.wrap} aria-label="Opening count">
  <div className={css.head}><div><h3>Opening count</h3>
   <small>{hostWarehouse} · Source as of {new Date(review.revision).toLocaleString('en-IN',{timeZone:'Asia/Kolkata'})} IST</small></div>
   <span className={css.tag}>Review only · No stock posted</span></div>
  <div className={css.cards}>{cards.map(([id,label,n])=><button key={id} type="button" aria-pressed={filter===id} onClick={()=>select(id)}><b>{n}</b>{label}</button>)}</div>
  <p>Blank conditions are Unclassified. These counts stay outside manufacturing and issue availability. One Pcs equals one Nos only for identical items and sizes. Test items stay separate.</p>
  {review.comparison&&<OpeningComparison key={review.reviewHash} review={review} scope={[hostEntity,hostSite,hostWarehouse].join(' / ')}/>}
  {pack&&<p className={css.hint}><b>{pack.name} · {pack.packs} packs + {pack.loose} pieces</b> &nbsp; Estimated {pack.estimate} pieces at {pack.piecesPerPack} per pack. Pack size unverified. Opening rows {pack.packRow} and {pack.looseRow} remain separate.</p>}
  <div className={css.tabs}>
   <button type="button" aria-pressed={filter==='mixed'} onClick={()=>select('mixed')}>Variant checks ({mixed.size} codes)</button>
   <button type="button" aria-pressed={filter==='repeated'} onClick={()=>select('repeated')}>Repeated codes ({repeated.size})</button>
   <button type="button" aria-pressed={isMove} onClick={()=>select('movements')}>Movement references ({review.movements.length})</button>
   <button type="button" aria-pressed={isVariance} onClick={()=>select('variance')}>{review.comparison?'Sheet arithmetic exceptions':'Balance exceptions'} ({review.variances.length})</button>
   <button type="button" onClick={()=>evidence(false)}>Export opening evidence</button>
   <small>{review.comparableMatches} of {controls} displayed rows match the sheet arithmetic. {review.comparison?'Expand Reconcile balances to see receipts and unit checks.':''}</small>
   {filter&&<button type="button" onClick={()=>select(null)}>Hide rows</button>}
  </div>
  <OpeningAnswers key={JSON.stringify([hostEntity,hostSite,hostWarehouse,review.reviewHash])} review={review} scope={[hostEntity,hostSite,hostWarehouse].join(' / ')}/>
  {exportError&&<p role="alert">{exportError}</p>}
  {filter&&<>
   <div className={css.controls}><label>Find a source row<input type="search" placeholder={isMove?'HFT 19, Opening 669, box 972 or item':isVariance?'Current Stock row or item':'Opening row, item, label or code'} value={query} onChange={e=>{setQuery(e.target.value);setPage(0);}}/></label>
   <button type="button" onClick={exportRows} disabled={!length}>{variantMode?'Export variant worksheet':'Export review'} ({length})</button></div>
   {variantMode&&<p className={css.hint}>{filter==='mixed'?'These codes cover more than one name or size.':'These codes recur across multiple count rows, even when the name is identical.'} Verify manufacturer, part number, revision and ratings against each label. Different specifications require distinct codes. Export the review to record details for each row. No variants have been combined.</p>}
   {isMove&&<>
    <div className={css.controls}>
     <label>Movement check<select value={link} onChange={e=>{setLink(e.target.value);setPage(0);}}>
      <option value="">All movements</option><option value="cross">Same item in Out and HFT ({links.moves.filter(t=>t.otherRegister.length).length})</option>
      <option value="repeat">Same date and bin ({links.moves.filter(t=>t.related.length).length})</option>
      <option value="unclear">No single candidate</option><option value="bin">Different bin</option><option value="missing">No reliable link</option>
      <option>IN</option><option>Out</option><option>HFT</option>
     </select></label>
     <button type="button" onClick={()=>evidence(true)} disabled={!linked.length}>Export selected evidence</button>
    </div>
    <p>Quantities are as recorded. Units are suggestions. A possible match does not establish a separate handover or a duplicate. Check the original movement, bin, batch and serial. No quantities are deducted here.</p>
   </>}
   {isVariance&&<p>These figures include provisional answers. Neither a discrepancy nor an estimate changes the ledger.</p>}
   {filter==='pieces'&&<p>This resolves the unit comparison only. Check product, dimensions and tracking before treating two names as the same item.</p>}
   <div className={css.scroll} ref={table}>
   {!length?<p className={css.note}>No rows match this filter.</p>:isMove?
   <table><thead><tr><th>Source</th><th>Item</th><th>Quantity</th><th>Possible count rows</th><th>Checks</th></tr></thead><tbody>
    {linked.slice(first,last).map(({m,id,status,focus,possible,matches,issues,related,otherRegister})=><tr key={id}>
     <td>{id}<small>{m.date||'No recorded date'}</small></td><td>{m.name} {m.size}<small>{m.binType||'Bin / box'} {m.bin}</small>{m.position&&<small>{m.position}</small>}</td><td>{m.qty}<small>{m.ownerUnit?'Confirmed':'Suggested'} {m.unit}</small></td>
     <td><b>{status}</b>{focus&&<small>Opening {focus.row} · {focus.code} · {focus.qty} {focus.unit}</small>}
      {!!possible.length&&<details><summary>Compare count rows ({possible.length})</summary>
       {possible.map(x=><div key={x.row} className={css.linked}><b>Opening {x.row} · S. No. {x.no}</b>
        <small>{x.code} · {x.name} {x.size} · {x.qty} {x.unit}</small>
        <small>{x.condition||'Unclassified'} · {x.date||'Date missing'} · {x.location}</small>
        <small>{x.tracking} · Batch {x.batch||'—'} · {x.label||'No label reference'}</small>
        {matches.includes(x)&&<span className={css.tag}>Bin or box number matches</span>}
        <button type="button" onClick={()=>select('all',String(x.row))}>Review row {x.row}</button>
       </div>)}
      </details>}</td><td>
      {!!related.length&&<p className={css.tag}>Also check {related.join(', ')}</p>}
      {!!otherRegister.length&&<details><summary>Other register ({otherRegister.length})</summary>
       {otherRegister.map(key=><button type="button" key={key} onClick={()=>select('movements',key)}>{key}</button>)}</details>}
      {m.notes}{issues.map(s=><small key={s}>{s}</small>)}</td></tr>)}
   </tbody></table>:isVariance?
   <table><thead><tr><th>Current Stock</th><th>Item</th><th>Displayed</th><th>Working figure</th><th>Check</th></tr></thead><tbody>
    {diffs.slice(first,last).map(x=><tr key={x.row}><td>Row {x.row}</td><td>{x.name}</td><td>{x.displayed}</td><td>{x.working}</td><td>{x.notes}</td></tr>)}
   </tbody></table>:
   <table><thead><tr><th>Opening</th><th>Item</th><th>Count</th><th>Condition</th><th>Location and evidence</th></tr></thead><tbody>
    {counts.slice(first,last).map(x=><tr key={x.row}><td>Row {x.row}<small>S. No. {x.no||'—'}<br/>{x.date||'Date missing'}</small></td>
     <td><b>{x.name} {x.size}</b><small>{x.code||'Code missing'}</small>{mixed.has(x.code)&&<span className={css.tag}>Check variant</span>}</td>
     <td>{x.qty} {x.unit}<small>{x.description}{x.mismatch&&' · App '+x.catalogueUnit}</small></td>
     <td><span className={css.tag}>{x.condition}</span></td>
     <td>{x.location}<details><summary>Review details</summary><p>{x.tracking||'Tracking missing'} · Batch {x.batch||'—'} · {x.label||'No label reference'}</p><p>{x.catalogueName||'No active catalogue match'}</p><p>{x.notes}</p>{countIndex.get(x.row)?.notes.map(note=><small key={note}>{note}</small>)}</details>
     {!!countIndex.get(x.row)?.suggestions.length&&<button type="button" onClick={()=>select('movements','Opening '+x.row)}>Possible movements ({countIndex.get(x.row)?.suggestions.length})</button>}</td>
    </tr>)}
   </tbody></table>}</div>
   <div className={css.foot}><button type="button" disabled={!page} onClick={()=>setPage(page-1)}>Previous rows</button>
    <span role="status">{length?first+1:0}–{Math.min(last,length)} of {length} rows</span>
    <button type="button" disabled={last>=length} onClick={()=>setPage(page+1)}>Next rows</button></div>
  </>}
 </section>;
}
