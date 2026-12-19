'use client';
import {useEffect,useRef,useState} from 'react';
import type {VerifiedReview} from '../../../lib/hft/stores/opening-review';
import {previewAnswers} from '../../../lib/hft/stores/opening-answers';
import {MAX_XLSX_INPUT} from '../../../lib/hft/masters/p3-xlsx-transfer';
import css from './opening-review.module.css';

type Preview=Awaited<ReturnType<typeof previewAnswers>>;
export default function OpeningAnswers({review,scope}:{review:VerifiedReview;scope:string}){
 const input=useRef<HTMLInputElement>(null),sequence=useRef(0);
 const [data,setData]=useState<Preview|null>(null),[error,setError]=useState(''),[busy,setBusy]=useState(false);
 const [find,setFind]=useState(''),[checks,setChecks]=useState(false),[page,setPage]=useState(0);
 useEffect(()=>()=>{sequence.current++;},[]);
 function clear(){
  sequence.current++;setData(null);setError('');setBusy(false);setFind('');setChecks(false);setPage(0);
 }
 async function load(file:File){
  clear();const n=sequence.current;setBusy(true);
  try{
   if(!/\.xlsx$/i.test(file.name)||file.size>MAX_XLSX_INPUT)throw Error('Choose a completed opening evidence .xlsx file up to 2 MB.');
   const result=await previewAnswers(new Uint8Array(await file.arrayBuffer()),review,scope);
   if(n===sequence.current)setData(result);
  }catch(e){
   if(n===sequence.current)setError(e instanceof Error&&e.name==='Error'&&!e.message.startsWith('XLSX_')?e.message:'Unable to read the evidence workbook. Use the exported Excel file without macros or links.');
  }finally{if(n===sequence.current)setBusy(false);}
 }
 const replies=data?.replies??[],term=find.trim().toLowerCase();
 const hits=replies.filter(r=>(!checks||r.checks.length>0)&&(!term||[r.source,r.item,...r.values.map(v=>v.answer)].some(v=>v.toLowerCase().includes(term))));
 return <section className={css.answers} aria-label="Check opening replies">
  <div className={css.tabs}>
   <input hidden type="file" accept=".xlsx" aria-label="Completed opening evidence" ref={input} onChange={e=>{
    const file=e.currentTarget.files?.[0];e.currentTarget.value='';if(file)void load(file);
   }}/>
   <button type="button" disabled={busy} onClick={()=>input.current?.click()}>{busy?'Checking replies…':'Check completed replies'}</button>
   {(busy||error||data)&&<button type="button" onClick={clear}>Clear preview</button>}
   <small>Fill the blue cells in the evidence export. Keep the original columns. The file stays on this device.</small>
  </div>
  {error&&<p role="alert" className={css.hint}>{error}</p>}
  {data&&<>
   <p role="status"><b>{replies.length} rows with replies</b> · {replies.filter(r=>r.checks.length).length} need follow-up · {data.empty} unanswered · {data.selected?'Selected movements':'Full export'}</p>
   <p>Source rows match the saved review. This checks the file and highlights missing fields. Evidence still needs verification. No answers or stock changes are saved.</p>
   {!!replies.length&&<>
    <div className={css.controls}>
     <label>Search replies<input type="search" maxLength={120} value={find} onChange={e=>{setFind(e.target.value);setPage(0);}}/></label>
     <button type="button" aria-pressed={checks} onClick={()=>{setChecks(!checks);setPage(0);}}>{checks?'Show all replies':'Needs follow-up'}</button>
    </div>
    {!hits.length?<p>No replies in this view.</p>:<>
     <div className={css.scroll}><table>
      <thead><tr><th>Source row</th><th>Item</th><th>Answers</th><th>Follow-up</th></tr></thead>
      <tbody>{hits.slice(page*12,page*12+12).map(r=><tr key={r.source}>
       <td><b>{r.source}</b><small>{r.sheet} tab · row {r.row}</small></td><td>{r.item}</td>
       <td>{r.values.map(v=><p key={v.field}><b>{v.field}</b> · {v.answer}</p>)}</td>
       <td>{r.checks.length?r.checks.map(t=><p key={t}>{t}</p>):'Verify against the cited record.'}</td>
      </tr>)}</tbody>
     </table></div>
     <div className={css.foot}><button type="button" disabled={!page} onClick={()=>setPage(page-1)}>Previous replies</button>
      <span>Page {page+1} of {Math.ceil(hits.length/12)}</span>
      <button type="button" disabled={(page+1)*12>=hits.length} onClick={()=>setPage(page+1)}>Next replies</button></div>
    </>}
   </>}
  </>}
 </section>;
}
