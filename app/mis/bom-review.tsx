'use client';
import {useEffect,useRef,useState} from 'react';
import {MAX_XLSX_INPUT} from '../../lib/hft/masters/p3-xlsx-transfer';
import {reviewFromXlsx} from '../../lib/hft/planning/bom-workbook';
import {catalogueGaps,reviewColumns,reviewExport,validateReview,type ReviewSheet,type Selection,type ReviewDirectory,type DraftLine,type ReviewRevision} from '../../lib/hft/planning/bom-review';
import {compareCatalogue,readCatalogue,matchesCatalogueSearch} from '../../lib/hft/planning/catalogue-match';
import {formatQuantity} from '../../lib/hft/domain/quantity';
import {downloadWorkbook} from '../masters/direct/workbook-download';
import s from '../administration.module.css';
import css from './bom-review.module.css';

type Props={
 scope:{hostEntity:string;hostSite:string;hostWarehouse:string};
 canEdit:boolean;disabled:boolean;
 read:(p:unknown,signal:AbortSignal)=>Promise<unknown>;
 submit:(model:string,lines:DraftLine[],prior:ReviewRevision|null)=>Promise<void>;
};
type Loaded={sheet:ReviewSheet;dir:ReviewDirectory;file:string};
type Prior={id:string;lines:DraftLine[]};
const lineKey=(l:DraftLine)=>JSON.stringify([l.itemCode,l.versionCode,l.uom]);
function changes(before:DraftLine[],after:DraftLine[]){
 const prior=new Map(before.map(l=>[lineKey(l),l])),next=new Map(after.map(l=>[lineKey(l),l]));
 const removed=before.filter(l=>!next.has(lineKey(l)));
 const added=after.filter(l=>!prior.has(lineKey(l)));
 const changed=after.filter(l=>{
  const old=prior.get(lineKey(l));
  return old&&(old.quantity!==l.quantity||old.childRevisionId!==l.childRevisionId);
 });
 return {removed,added,changed};
}
export default function BomReview({scope,canEdit,disabled,read,submit}:Props){
 const [data,setData]=useState<Loaded|null>(null),[problem,setProblem]=useState(''),[loading,setLoading]=useState(false);
 const [index,setIndex]=useState(0),[model,setModel]=useState(''),[choices,setChoices]=useState<Record<number,Selection>>({});
 const [search,setSearch]=useState(''),[onlyChecks,setOnlyChecks]=useState(false),[prior,setPrior]=useState<Prior|null>(null);
 const [page,setPage]=useState(0),[size,setSize]=useState(4),[detail,setDetail]=useState<number|null>(null);
 const list=useRef<HTMLDivElement>(null),dialog=useRef<HTMLDialogElement>(null);
 useEffect(()=>{
  if(!data||!list.current)return;
  const observer=new ResizeObserver(([entry])=>setSize(Math.max(1,Math.floor((entry.contentRect.height-34)/56))));
  observer.observe(list.current);return()=>observer.disconnect();
 },[data]);
 const active=useRef<AbortController|null>(null),input=useRef<HTMLInputElement>(null);
 useEffect(()=>()=>active.current?.abort(),[]);
 const report=data?validateReview(data.sheet,data.dir,index,model,choices):null;
 const frozen=loading||disabled;
 function reset(){
  setPage(0);setDetail(null);
  active.current?.abort();setModel('');setPrior(null);setProblem('');setChoices({});setSearch('');setOnlyChecks(false);
 }
 async function load(file:File){
  reset();setData(null);setIndex(0);setLoading(true);
  const controller=new AbortController();active.current=controller;
  try{
   if(!/\.xlsx$/i.test(file.name)||file.size>MAX_XLSX_INPUT)throw Error('Choose an Excel .xlsx file up to 2 MB.');
   const sheet=await reviewFromXlsx(new Uint8Array(await file.arrayBuffer()));
   if(controller.signal.aborted)return;
   const d=await read({action:'PLAN_DIRECTORY',...scope,query:'',codes:JSON.stringify(sheet.codes)},controller.signal) as ReviewDirectory&{state:string};
   if(d.state!=='PLANNING_DIRECTORY'||![d.items,d.revisions,d.models].every(Array.isArray)||
      d.items.some(i=>!sheet.codes.includes(i.itemCode)||typeof i.tracking!=='string')||
      d.revisions.some(x=>!Array.isArray(x.modelIds)))throw Error('Unable to verify catalogue versions. Refresh and try again.');
   if(canEdit){
    try{
     const items=await readCatalogue(read,scope,controller.signal);
     d.comparisons=compareCatalogue(sheet,items,new Set(d.items.map(x=>x.itemCode)));
    }catch{
     if(controller.signal.aborted)return;
     throw Error('Item specifications could not be checked. Reload the workbook to retry.');
    }
   }
   if(!controller.signal.aborted)setData({sheet,dir:d,file:file.name});
  }catch(e){
   if(!controller.signal.aborted)setProblem(e instanceof Error&&!e.message.startsWith('XLSX_')?e.message:'Cannot read this workbook. Download a fresh copy in Excel format.');
  }finally{if(!controller.signal.aborted)setLoading(false);}
 }
 async function selectTarget(id:string){
  setPrior(null);setModel(id);setProblem('');setChoices({});
  const revision=data?.dir.revisions.find(x=>x.subjectKind==='DRONE'&&x.droneModelId===id&&x.latest);
  if(!id||!revision)return;
  const c=new AbortController();active.current=c;setLoading(true);
  try{
   const detail=await read({action:'PLAN_DETAIL',revisionId:revision.revisionId,...scope},c.signal) as {state:string;revisionId:string;lines:(DraftLine&{quantityMicro:string})[]};
   if(detail.state!=='PLANNING_DETAIL'||detail.revisionId!==revision.revisionId||!Array.isArray(detail.lines)||!detail.lines.length)throw Error('Previous revision unavailable.');
   if(!c.signal.aborted)setPrior({id:revision.revisionId,lines:detail.lines.map(l=>({...l,quantity:formatQuantity(BigInt(l.quantityMicro))}))});
  }catch{if(!c.signal.aborted){setModel('');setProblem('The prior draft could not be compared. Reload the workbook.');}}
  finally{if(!c.signal.aborted)setLoading(false);}
 }
 const delta=prior&&report?.ready?changes(prior.lines,report.lines):null;
 const canSave=canEdit&&report?.ready&&!frozen&&(!report.previous||report.previous.revisionId===prior?.id)&&(!delta||!!(delta.added.length+delta.removed.length+delta.changed.length));
 const needle=search.trim().toLowerCase();
 const visible=report?.rows.filter(r=>(!onlyChecks||r.issues.length)&&matchesCatalogueSearch(needle,[String(r.row),r.cell,r.code,r.name,r.size,r.spec,r.opening,r.notes,r.item?.description,...r.suggestions.flatMap(x=>[x.code,x.description,x.details]),...r.issues].join(' ')))??[];
 const gaps=data?catalogueGaps(data.sheet,data.dir):null;
 const first=Math.min(page,Math.max(0,Math.ceil(visible.length/size)-1))*size;
 const current=report?.rows.find(r=>r.row===detail);
 function choose(row:number,selection:Selection){setChoices(v=>({...v,[row]:selection}));}
 async function confirm(){
  if(!canSave||!report?.selected||!data)return;
  const m=report.selected,info=delta?' New revision with '+delta.removed.length+' removed and '+delta.changed.length+' changed.':'';
  if(window.confirm('Save all '+report.lines.length+' lines from '+data.sheet.models[index]+' as a draft for '+m.name+' / '+m.variant+'?'+info+' Activation is separate.'))await submit(m.modelId,report.lines,report.previous);
 }
 return <section className={'panel '+css.wrap} aria-label="Workbook review">
  <div className={css.bar}><div><h2>{data?data.sheet.models[index]+' · BOM review':'Check a BOM workbook'}</h2>
    {!data?<p>Download the complete Google Sheet as Microsoft Excel. Choose the .xlsx file here.</p>:<div className={css.caption} title={data.file}>{data.file} · {data.sheet.rows.length} components</div>}</div>
   {gaps&&!!gaps.rows.length&&<button type="button" disabled={frozen} title="All models · items without an active stock version" onClick={()=>downloadWorkbook('HFT-Catalogue-gaps',gaps.headers,gaps.rows)}>Catalogue gaps · {gaps.count} codes</button>}
   <input hidden ref={input} type="file" aria-label="BOM workbook" accept=".xlsx" disabled={frozen} onChange={e=>{const f=e.target.files?.[0];e.target.value='';if(f)void load(f);}}/>
   <button type="button" className={s.primary} disabled={frozen} onClick={()=>input.current?.click()}>{data?'Change workbook':'Choose workbook'}</button>
  </div>
  {!data&&<div className={css.stats} aria-label="BOM check summary"><strong>{scope.hostWarehouse}</strong><span>Workbook required</span><span>{canEdit?'Draft editing':'Read only'}</span></div>}
  {!data&&!loading&&<div className={css.guide}>
   <div><b>01  ·  Select a model</b><p>Use the BOM review tab. The six models come from columns E to J.</p></div>
   <div><b>02  ·  Resolve checks</b><p>Confirm codes, units, quantities and Keep decisions. Clear column AF only after verifying the detail.</p></div>
   <div><b>03  ·  Save a draft</b><p>The full workbook stays in this browser. Checking codes never changes stock or activates a BOM.</p></div>
  </div>}
  {loading&&<p role="status">Checking the selected model and item versions…</p>}
  {problem&&<p className={css.warning} role="alert">{problem}</p>}
  {data&&report&&<>

   <div className={css.models} role="group" aria-label="Workbook models">{data.sheet.models.map((m,i)=>{
    const count=data.sheet.rows.filter(r=>r.quantities[i]!==''&&r.decision!=='Exclude').length;
    return <button type="button" key={m} className={css.model} aria-pressed={index===i} disabled={frozen} onClick={()=>{if(index!==i){reset();setIndex(i);}}}>{m}<span>{reviewColumns[i]} · {count} lines</span></button>;
   })}</div>
   <div className={css.bar}>
    <div className={css.stats} aria-live="polite"><strong>{report.rows.length-report.blocked} matched</strong><span>{report.blocked} to check</span><span>{report.excluded} excluded</span></div>
    <button type="button" disabled={!report.rows.length||frozen} onClick={()=>{const x=reviewExport(data.sheet,report,index);downloadWorkbook('HFT-BOM-checks-'+reviewColumns[index],x.headers,x.rows);}}>Export model checks</button>
   </div>
   <div className={css.tools}>
    <input type="search" aria-label="Search workbook" placeholder="Find row, item, make or rating" value={search} onChange={e=>{setPage(0);setSearch(e.target.value);}}/>
    <label><input type="checkbox" checked={onlyChecks} onChange={e=>{setPage(0);setOnlyChecks(e.target.checked);}}/> Needs checking</label>
    {canEdit&&<label>Target drone <select aria-label="Target drone" disabled={frozen||!data.dir.models.length} value={model} onChange={e=>void selectTarget(e.target.value)}><option value="">{data.dir.models.length?'Choose a model':'Add a model in Drone Master'}</option>{data.dir.models.map(m=><option key={m.modelId} value={m.modelId}>{m.name} / {m.variant}</option>)}</select></label>}
   </div>
   <div ref={list} className={css.list} role="region" aria-label="Component checks">
    <div className={css.head}><span>Source</span><span>Component</span><span>Per drone</span><span>Stock identity</span><span>Checks</span></div>
    {!visible.length&&<p>{report.rows.length?'No components match this filter.':'No included components for this model.'}</p>}
    {visible.slice(first,first+size).map(r=><button type="button" key={r.row} className={css.row} aria-label={'Check '+r.cell+' '+r.name} onClick={()=>{setDetail(r.row);dialog.current?.showModal();}}>
     <span><b>{r.cell}</b><small>{r.decision||'Undecided'}</small></span>
     <span><b>{r.name||'Name missing'}</b><small>{r.size}</small></span>
     <span><b>{r.q||'—'}</b> {r.uom}</span>
     <span><b>{r.code||'Missing code'}</b><small>{r.suggestions.length?'Compare '+r.suggestions.length+' possible':r.item?.versionCode??'Check version'}</small></span>
     <span className={r.issues.length?css.issue:css.ok}>{r.issues.length?r.issues.length+' to check':'Matched'} ›<small>{r.issues[0]??r.item?.description}</small></span>
    </button>)}
   </div>
   <div className={css.pager}><span aria-live="polite">{visible.length?first+1:0}–{Math.min(first+size,visible.length)} of {visible.length}</span>
    <button type="button" disabled={!first} onClick={()=>setPage(first/size-1)}>Previous</button>
    <button type="button" disabled={first+size>=visible.length} onClick={()=>setPage(first/size+1)}>Next</button>
   </div>
   <dialog ref={dialog} aria-label="Component details" className={css.detail} onClose={()=>setDetail(null)}>
    {current&&<>
     <h2>{current.cell} · {current.name}</h2>
     <p>{current.size} · {current.q||'No quantity'} {current.uom} · {current.decision||'Undecided'}</p>
     <p>Item {current.code} · {current.item?.description??'Check catalogue version'} {current.item?.versionCode}</p>
     {current.spec&&<p>{current.spec}</p>}
     {!!current.suggestions.length&&<section className={css.candidates}>
      <b>Possible items · review only</b>
      <p>Compare the unit and variant before correcting column B. No code has been substituted.</p>
      {current.suggestions.map(x=><article key={x.code}>
       <a href={'/masters/direct?item='+encodeURIComponent(x.code.slice(0,80))+'&scope='+encodeURIComponent(JSON.stringify([scope.hostEntity,scope.hostSite,scope.hostWarehouse]))} target="_blank" rel="noreferrer">{x.code} ↗</a>
       <strong>{x.description}</strong><small>{current.uom} · {x.versions.join(', ')} {x.details}</small>
       <small>In common · {x.shared}</small><small>{x.verify}</small>
      </article>)}
     </section>}
     {canEdit&&!current.versions.length&&data.sheet.codes.includes(current.code)&&<p>
      <a href={'/masters/direct?candidate='+encodeURIComponent(current.code)+'&scope='+encodeURIComponent(JSON.stringify([scope.hostEntity,scope.hostSite,scope.hostWarehouse]))} target="_blank" rel="noreferrer">Review {current.code} in Item Master ↗</a>
     </p>}
     {current.opening&&<p>Opening rows {current.opening}</p>}
     {current.notes&&<p>Reviewer notes · {current.notes}</p>}
     {current.versions.length>1&&<label>Stock version <select aria-label={'Stock version row '+current.row} value={choices[current.row]?.version??''} disabled={frozen} onChange={e=>choose(current.row,{version:e.target.value})}><option value="">Select version</option>{current.versions.map(v=><option key={v.versionCode} value={v.versionCode}>{v.versionCode}</option>)}</select></label>}
     {!!current.eligible.length&&<label>Assembly <select aria-label={'Assembly revision row '+current.row} value={choices[current.row]?.child??''} disabled={frozen} onChange={e=>choose(current.row,{version:current.item?.versionCode,child:e.target.value})}><option value="">Select assembly</option>{current.eligible.map(a=><option key={a.revisionId} value={a.revisionId}>Revision {a.revision}</option>)}</select></label>}
     {current.issues.length?<ul>{current.issues.map(x=><li className={css.issue} key={x}>{x}</li>)}</ul>:<span className={css.ok}>Matched</span>}
    </>}
    <form method="dialog"><button type="submit" className={s.primary}>Close</button></form>
   </dialog>
   {delta&&<div className={css.warning}>Compared with revision {report.previous?.revision} · {delta.added.length} added · {delta.changed.length} changed · {delta.removed.length} removed
    {!!delta.removed.length&&<p>Removed items {delta.removed.map(l=>l.itemCode+' / '+l.versionCode).join(', ')}</p>}
    {!!delta.changed.length&&<p>Changed quantities or assemblies {delta.changed.map(l=>l.itemCode+' / '+l.versionCode).join(', ')}</p>}</div>}
   <div className={css.bar}><p>{!canEdit?'Read-only planning access.':report.blocked?'Resolve the listed checks and reload the corrected workbook.':!report.rows.length?'Choose a model with included components.':!model?'Select the matching drone before saving.':delta&&!canSave&&!frozen?'This model already has the same lines.':'Save the complete model as a draft. Activation is separate.'}</p>
    {canEdit&&<button type="button" className={s.primary} disabled={!canSave} onClick={()=>void confirm()}>{report.previous?'Save next draft':'Save model draft'}</button>}</div>
  </>}
 </section>;
}
