'use client';
import {useEffect,useRef,useState} from 'react';
import {formatQuantity} from '../../../lib/hft/domain/quantity';
import {findItems,checkSelection,specifications,type ItemScope,type Match,type ReadItems,type StockItem} from '../../../lib/hft/stores/item-finder';
import s from '../../administration.module.css';
import css from '../dispatch/dispatch-report.module.css';
import f from './item-finder.module.css';

export const read:ReadItems=async(api,body,signal)=>{
 const r=await fetch('/api/hft/'+api,{method:'POST',credentials:'same-origin',cache:'no-store',headers:{'Content-Type':'application/json'},body:JSON.stringify(body),signal});
 if(!r.ok)throw Error('Item lookup unavailable. Check your session and warehouse access.');
 return r.json();
};
type Props={scope:ItemScope;initial:string;disabled:boolean;choose:(item:StockItem)=>void;balances?:boolean;allowBrowse?:boolean};
export default function ItemFinder(props:Props){
 const [open,setOpen]=useState(false);
 return <><button type="button" disabled={props.disabled} onClick={()=>setOpen(true)}>{props.allowBrowse?'Browse catalogue / search by make or rating':'Find by make or rating'}</button>
  {open&&!props.disabled&&<Finder {...props} close={()=>setOpen(false)}/>}</>;
}
function Finder({scope,initial,choose,close,balances,allowBrowse}:Props&{close:()=>void}){
 const dialog=useRef<HTMLDialogElement>(null),work=useRef<AbortController|null>(null);
 const [query,setQuery]=useState(initial),[busy,setBusy]=useState(false),[error,setError]=useState('');
 const [results,setResults]=useState<Awaited<ReturnType<typeof findItems>>|null>(null),[previous,setPrevious]=useState<string[]>([]);
 const [page,setPage]=useState(0),[compare,setCompare]=useState<Match[]>([]);
 useEffect(()=>{const d=dialog.current!;d.showModal();return ()=>{work.current?.abort();d.close();};},[]);
 async function run(job:(sig:AbortSignal)=>Promise<void>){
  work.current?.abort();
  const c=new AbortController();work.current=c;setBusy(true);setError('');
  try{await job(c.signal);}
  catch(e){if(!c.signal.aborted)setError(e instanceof Error&&e.message.startsWith('The item')?e.message:'Could not confirm the catalogue. Refresh the search or check your warehouse access.');}
  finally{if(!c.signal.aborted)setBusy(false);}
 }
 function search(history:string[]=[]){
  setPage(0);setResults(null);
  void run(async sig=>{
   const result=await findItems(read,scope,query,history.at(-1)??'',sig,allowBrowse);
   if(!sig.aborted){setResults(result);setPrevious(history);}
  });
 }
 function pick(r:Match,version:string){
  void run(async sig=>{
   const selected=await checkSelection(read,scope,r,version,sig);
   if(!sig.aborted){choose(selected);close();}
  });
 }
 function card(r:Match,pinned:boolean){
  const specs=specifications(r),selected=compare.some(x=>x.code===r.code);
  const canPick=r.active&&r.versions.length>0&&r.code.length<=80;
  return <section key={r.code} className={f.card}>
   <div className={f.top}><b>{r.code}</b><button type="button" disabled={busy||!selected&&compare.length>=3} aria-pressed={selected} onClick={()=>setCompare(selected?compare.filter(x=>x.code!==r.code):[...compare,r])}>{selected?'Remove':'Compare'}</button></div>
   <strong>{r.description||'Name not recorded'}</strong>
   <small>{r.itemGroups.join(' / ')||'No category'} · {r.tracking} · {r.uom}</small>
   {specs.length?<dl>{specs.map(([k,v],i)=><div key={i}><dt>{k}</dt><dd>{v}</dd></div>)}</dl>:<p>No structured specifications recorded.</p>}
   <div className={f.actions}><small>{pinned?'At selection':'Directory'} · {formatQuantity(BigInt(r.availableMicro))} {r.uom} across active versions</small>
    {!canPick?<p>{!r.active?'Inactive item':!r.versions.length?'No active version':'Code exceeds Stores search length'}</p>:
     balances?<button type="button" disabled={busy} className={s.primary} onClick={()=>pick(r,r.versions[0])}>Search balances for {r.code}</button>:
     r.versions.map(v=><button type="button" disabled={busy} className={s.primary} key={v} onClick={()=>pick(r,v)}>Use {r.code} / {v}</button>)}
   </div>
  </section>;
 }
 return <dialog ref={dialog} className={css.panel} aria-labelledby="variant-title" onCancel={close}>
  <header><div><h2 id="variant-title">Find a component</h2><p>{scope.legalEntityId} / {scope.siteId} / {scope.warehouseId}</p></div>
   <button type="button" onClick={close}>Close finder</button></header>
  <form className={css.filters} onSubmit={e=>{e.preventDefault();if(!busy&&(allowBrowse||query.trim()))search();}}>
   <label>{allowBrowse?'Item code, name, make or rating (leave blank for all)':'Make, model, part number or ratings'}<input autoComplete="off" maxLength={80} placeholder="T Motor 40A ESC" value={query} disabled={busy} onChange={e=>{setQuery(e.target.value);setResults(null);setError('');}}/></label>
   <button type="submit" className={s.primary} disabled={busy||(!allowBrowse&&!query.trim())}>{allowBrowse?(query.trim()?'Search catalogue':'Show all items'):'Find variants'}</button>
  </form>
  <p>Compare up to three codes. Check the exact version and unit. Directory quantities combine versions. Stores checks stock again before issue.</p>
  {error&&<p role="alert">{error}</p>}
  {busy&&<p role="status">Checking the current catalogue…</p>}
  {compare.length>0&&<><div className={f.top}><strong>Compare selected codes</strong>
   <button type="button" disabled={busy} onClick={()=>setCompare([])}>Clear comparison</button></div>
   <div className={f.grid}>{compare.map(r=>card(r,true))}</div></>}
  {results&&<>
   {!results.items.length?<p role="status">No matching components in this catalogue.</p>:<div className={f.grid}>{results.items.slice(page*6,page*6+6).map(r=>card(r,false))}</div>}
   {allowBrowse&&(previous.length>0||results.next)&&<footer>
    <button type="button" disabled={busy||!previous.length} onClick={()=>search(previous.slice(0,-1))}>Previous 100</button>
    <span>Items {previous.length*100+1}–{previous.length*100+results.items.length}</span>
    <button type="button" disabled={busy||!results.next} onClick={()=>search([...previous,results.next])}>Next 100</button>
   </footer>}
   <footer><button type="button" disabled={busy||!page&&!previous.length} onClick={()=>page?setPage(page-1):search(previous.slice(0,-1))}>Previous matches</button>
    <span>{results.items.length?previous.length*100+page*6+1:0}–{previous.length*100+Math.min(page*6+6,results.items.length)} {results.next?'· More matches':''}</span>
    <button type="button" disabled={busy||(page+1)*6>=results.items.length&&!results.next} onClick={()=>((page+1)*6<results.items.length)?setPage(page+1):search([...previous,results.next])}>Next matches</button>
   </footer>
  </>}
 </dialog>;
}
