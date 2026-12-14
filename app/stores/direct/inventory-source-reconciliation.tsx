'use client';
import {useEffect,useState} from 'react';
import Link from 'next/link';
import s from '../../administration.module.css';
import {EmptyRows,type ListState} from '../../operational-ui';
import {downloadWorkbook} from '../../masters/direct/workbook-download';
const sheets=['Candidates','Opening','IN','Out','Current Stock','HFT'] as const;
type Sheet=typeof sheets[number];
type Scope={legalEntityId:string;siteId:string;warehouseId:string};
type Row={sheet:Sheet;row:number;name:string;code:string;dimensions:string;tracking:string;quantity:string;date:string;location:string;status:string;detail:string;masterPresent:boolean;masterUom:string|null;masterTracking:string|null};
type Summary={counts:Record<string,number>;candidateCodes:number;existingCandidateCodes:number;missingCandidateCodes:number;blankCodeRows:number;negativeRows:number;unmatchedMovements:number};
type Snapshot={sourceTitle:string;sourceRevision:string;snapshotSha256:string;summary:Summary};
export default function InventorySourceReconciliation({scope}:{scope:Scope}){
 const [sheet,setSheet]=useState<Sheet>('Candidates'),[filter,setFilter]=useState(''),[query,setQuery]=useState(''),[offset,setOffset]=useState(0),[refresh,setRefresh]=useState(0),[rows,setRows]=useState<Row[]>([]),[more,setMore]=useState(false),[snapshot,setSnapshot]=useState<Snapshot|null>(null),[state,setState]=useState<ListState>('loading'),[notice,setNotice]=useState('Loading the retained source snapshot…');
 const {legalEntityId:hostEntity,siteId:hostSite,warehouseId:hostWarehouse}=scope;
 useEffect(()=>{const c=new AbortController();setState('loading');setRows([]);setMore(false);setNotice('Loading the retained source snapshot…');
  fetch('/api/hft/phase1-direct',{method:'POST',credentials:'same-origin',cache:'no-store',headers:{'Content-Type':'application/json'},body:JSON.stringify({action:'SOURCE_RECONCILIATION',hostEntity,hostSite,hostWarehouse,sheet,query,offset:String(offset)}),signal:c.signal}).then(async r=>{const v=await r.json();if(!r.ok)throw Error(r.status===403?'No current permission for source reconciliation.':'Source read unavailable.');if(c.signal.aborted)return;
   if(v.state==='SOURCE_EMPTY'){setSnapshot(null);setRows([]);setState('ready');setNotice('No imported source snapshot exists in this scope.');return;}
   if(v.state!=='SOURCE_VERIFIED'||typeof v.sourceTitle!=='string'||typeof v.sourceRevision!=='string'||!/^[a-f0-9]{64}$/.test(v.snapshotSha256)||!v.summary||!Array.isArray(v.rows)||v.rows.length>101)throw Error('Source readback could not be verified.');
   setSnapshot(v as Snapshot);setRows(v.rows.slice(0,100));setMore(v.rows.length>100);setState('ready');setNotice('Source evidence loaded. These rows are not posted inventory.');
  }).catch(e=>{if(!c.signal.aborted){setSnapshot(null);setState('error');setNotice(e instanceof Error?e.message:'Source unavailable.');}});return()=>c.abort();
 },[hostEntity,hostSite,hostWarehouse,sheet,query,offset,refresh]);
 return <section className="panel"><h2>Inventory migration & reconciliation</h2><p>Read the retained inventory workbook by source row. Candidate codes and worksheet quantities are not active stock balances. Resolve item identity, literal UOM, location, batch, serial and cut-off before using the existing master and opening import operations.</p>
 <div className={s.notice} role="status" aria-busy={state==='loading'}>{notice}</div>
 {snapshot&&<><h3>{snapshot.sourceTitle}</h3><p>Source revision: {new Date(snapshot.sourceRevision).toLocaleString()} · Immutable captured snapshot</p>
 <div className={s.tableWrap}><table><thead><tr><th>Opening rows</th><th>IN</th><th>Out</th><th>Current Stock</th><th>HFT issues</th><th>Candidate codes</th><th>Unadmitted at capture</th></tr></thead><tbody><tr><td>{snapshot.summary.counts.Opening}</td><td>{snapshot.summary.counts.IN}</td><td>{snapshot.summary.counts.Out}</td><td>{snapshot.summary.counts['Current Stock']}</td><td>{snapshot.summary.counts.HFT}</td><td>{snapshot.summary.candidateCodes}</td><td>{snapshot.summary.missingCandidateCodes}</td></tr></tbody></table></div>
 <p>At capture: {snapshot.summary.blankCodeRows} opening rows without codes; {snapshot.summary.negativeRows} negative summary rows; {snapshot.summary.unmatchedMovements} unmatched movement rows. Current master availability is checked separately on every read.</p></>}
 <div className={s.tabBar} role="group" aria-label="Inventory source sheets">{sheets.map(x=><button key={x} type="button" aria-pressed={sheet===x} onClick={()=>{setSheet(x);setOffset(0);setQuery('');setFilter('');}}>{x}</button>)}</div>
 <form className={s.form+' '+s.searchRow} onSubmit={e=>{e.preventDefault();setQuery(filter.trim());setOffset(0);setRefresh(n=>n+1);}}><label>Search source records<input value={filter} maxLength={80} onChange={e=>setFilter(e.target.value)} placeholder="Name, candidate code or status"/></label><button>Search / refresh</button></form>
 <div className={s.tableWrap}><table><thead><tr><th>Source row</th><th>Item / candidate code</th><th>Source quantity</th><th>Identity / tracking</th><th>Existing master UOM</th><th>Source detail and exception</th></tr></thead><tbody>{!rows.length&&<EmptyRows columns={6} state={state} title="No source records in this view" description="Select a source sheet or change your search."/>}{rows.map(r=><tr key={r.sheet+':'+r.row+':'+r.code}><td>{r.row}</td><td>{r.name}<br/><span className={s.recordCode}>{r.code||'Unresolved'}</span><br/><small>{r.dimensions}</small></td><td>{r.quantity||'—'}</td><td>{r.masterPresent?'Existing code':'Not admitted'}<br/>{r.tracking}</td><td>{r.masterUom??'Not verified'}</td><td>{r.status}<br/><small>{[r.date,r.location,r.detail].filter(Boolean).join(' · ')}</small></td></tr>)}</tbody></table></div>
 <p>{state==='ready'?'Showing '+rows.length+' source rows on this page.':'Source records not verified.'}</p><div className={s.actions}>{more&&<button type="button" onClick={()=>setOffset(n=>n+100)}>Next source page</button>}{offset>0&&<button type="button" onClick={()=>setOffset(0)}>First source page</button>}{rows.length>0&&<button type="button" onClick={()=>downloadWorkbook('HFT-OS-source-'+sheet+'-page-'+(offset/100+1),['sheet','source_row','candidate_code','name','dimensions','source_tracking','source_quantity','master_uom_if_present','source_status','detail'],rows.map(r=>[r.sheet,String(r.row),r.code,r.name,r.dimensions,r.tracking,r.quantity,r.masterUom??'',r.status,r.detail]))}>Export source page</button>}<Link href="/masters/direct">Manage item masters</Link></div>
 </section>;
}
