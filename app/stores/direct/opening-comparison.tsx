'use client';
import {useMemo,useState} from 'react';
import {compareOpening} from '../../../lib/hft/stores/opening-comparison';
import type {VerifiedReview} from '../../../lib/hft/stores/opening-review';
import {compactReview} from '../../../lib/hft/masters/p3-xlsx-transfer';
import {downloadBookBytes} from '../../masters/direct/workbook-download';
import css from './opening-review.module.css';

export default function OpeningComparison({review,scope}:{review:VerifiedReview;scope:string}){
 const all=useMemo(()=>compareOpening(review),[review]);
 const [find,setFind]=useState(''),[exceptions,setExceptions]=useState(true),[page,setPage]=useState(0);
 const [error,setError]=useState(false);
 const term=find.trim().toLowerCase(),limit=12;
 const rows=all.filter(x=>(!exceptions||x.check)&&(!term||[x.name,x.size,x.codes,x.refs,x.reason,String(x.row??'')].join(' ').toLowerCase().includes(term)));
 const first=page*limit,rule=review.comparison?.packRule;
 if(!all.length)return null;
 async function exportReview(){
  setError(false);
  try{
   const file=await compactReview([{name:'Balance_review',review:{widths:[30,18,23,16,15,14,10,10,10,16,14,14,35,45,34,25,37,16]},rows:[
    ['Item','Size','Candidate codes','Current Stock row','Sheet figure','Opening','IN','Out','HFT','Review figure','Unit','Difference','Check','Source references','Warehouse','Modified','Source SHA-256','Posting'],
    ...rows.map(x=>[x.name,x.size,x.codes,String(x.row??''),x.displayed,x.opening,x.received,x.out,x.hft,x.working,x.unit,x.delta,x.reason,x.refs,scope,review.revision,review.workbookHash,'Review only'])
   ]}]);
   downloadBookBytes('HFT-Balance-review',file);
  }catch{setError(true);}
 }
 return <details>
  <summary><b>Reconcile balances including IN</b> · {all.length} groups · {all.filter(x=>x.check).length} to check</summary>
  <p>Opening + IN − Out − HFT. A missing starting count shows movement only. Review figures cannot be used for issue or assembly.</p>
  {rule&&<p className={css.hint}>Owner confirmed {rule.piecesPerPack} pieces per pack for Opening {rule.packRow}. Loose pieces on row {rule.looseRow} retain their own location. The mixed sheet figure has no comparable unit.</p>}
  <div className={css.controls}>
   <label>Find balance<input type="search" value={find} placeholder="Name, code or source row" onChange={e=>{setFind(e.target.value);setPage(0);}}/></label>
   <button type="button" aria-pressed={exceptions} onClick={()=>{setExceptions(!exceptions);setPage(0);}}>{exceptions?'Show all groups':'Show checks only'}</button>
   <button type="button" disabled={!rows.length} onClick={()=>void exportReview()}>Export balances ({rows.length})</button>
  </div>
  {error&&<p role="alert">Export failed. Narrow the search and try again.</p>}
  <div className={css.scroll}>{!rows.length?<p>No matching balances in this selection.</p>:<table>
   <thead><tr><th>Item and source</th><th>Opening</th><th>IN</th><th>Out</th><th>HFT</th><th>Sheet</th><th>Review figure</th><th>Check</th></tr></thead>
   <tbody>{rows.slice(first,first+limit).map(x=><tr key={x.refs||String(x.row)}>
    <td><strong>{x.name} {x.size}</strong><small>{x.codes}</small><small>{x.row?'Current Stock '+x.row+' · ':''}{x.refs}</small></td>
    <td>{x.opening}</td><td>{x.received}</td><td>{x.out}</td><td>{x.hft}</td><td>{x.displayed}</td>
    <td><b>{x.working} {x.unit}</b><small>{x.opening==='—'?'Movement only':'Review only'}</small></td>
    <td>{x.reason}{x.delta!=='—'&&<small>Difference {x.delta}</small>}</td>
   </tr>)}</tbody>
  </table>}</div>
  <div className={css.foot}><button type="button" disabled={!page} onClick={()=>setPage(page-1)}>Previous balances</button>
   <span>{rows.length?first+1:0}–{Math.min(rows.length,first+limit)} of {rows.length}</span>
   <button type="button" disabled={first+limit>=rows.length} onClick={()=>setPage(page+1)}>Next balances</button></div>
 </details>;
}
