'use client';
import {useEffect,useState,type FormEvent} from 'react';
import {price,type Access,type Board,type Demand,type Line} from '../../lib/hft/procurement/plan.ts';
import s from './desk.module.css';
const money=(p:number)=>new Intl.NumberFormat('en-IN',{style:'currency',currency:'INR'}).format(p/100);
const label=(a:Access)=>(a.department==='RD'?'R&D':'Production')+' / '+a.warehouse;
const notices:Record<string,string>={
 SESSION:'Sign in with your approved Google account.',DENIED:'This action is outside your current assignment.',
 COVERED:'Allocated stock and incoming orders already cover this quantity.',
 STALE:'This record changed or already exists. Refresh before continuing.',
 DUPLICATE:'A request already covers this item. Review the existing request first.',
 SUPPLY:'Stores has not confirmed supply for this item.',AMOUNT:'Check quantities, price and percentages.',
 INPUT:'Complete all fields and check the values.',DATE:'Enter valid dates.'
};
async function post<T>(body:object):Promise<T>{
 const response=await fetch('/api/hft/procurement',{method:'POST',cache:'no-store',headers:{'Content-Type':'application/json'},body:JSON.stringify(body)});
 const value=await response.json();
 if(!response.ok)throw Error(typeof value==='string'?value:'UNCONFIRMED');
 return value;
}
function message(e:unknown){
 return (e instanceof Error&&notices[e.message])||'Unable to confirm the result. Refresh and check the list before retrying.';
}
export function DepartmentDesk(){
 const [context,bind]=useState('');
 const [pilot,setPilot]=useState(false);
 const [access,setAccess]=useState<Access[]>([]),[active,select]=useState(0),[status,show]=useState('Checking access…');
 useEffect(()=>{
  let current=true;
  let timer:ReturnType<typeof setTimeout>|undefined;
  post<{context?:string;pilot:boolean;expiresAt:number;access?:Access[]}>({action:'ACCESS'}).then(list=>{
   if(current){
    setPilot(list.pilot);show('');
    if(!list.pilot&&list.context){bind(list.context);setAccess(list.access??[]);if(!list.access?.length)show('No department is assigned to this account.');}
    timer=setTimeout(()=>window.location.replace('/'),Math.max(0,list.expiresAt*1000-Date.now()));
    return;
   }

  }).catch(e=>{if(current)show(message(e));});
  return ()=>{current=false;clearTimeout(timer);};
 },[]);
 async function signout(){
  setPilot(false);setAccess([]);show('Signing out…');
  try{const res=await fetch('/api/hft/live-masters/signout',{method:'POST'});
   if(!res.ok)throw Error();window.location.replace('/');
  }catch{show('Sign-out unconfirmed. Try again.');}
 }
 return <div className={s.desk}>
  <div className={s.bar}>{access.map((a,i)=><button key={label(a)} type="button" aria-pressed={i===active} onClick={()=>select(i)}>{label(a)}</button>)}
   <button type="button" onClick={()=>void signout()}>Sign out</button></div>
  {status&&<p role="status">{status} <a href="/login">Sign in</a></p>}
  {pilot&&<section><h3>Signed in to HFT-OS</h3><p>Navigation pilot. Business data and transactions are disabled.</p>
   <div className={s.bar}>{['Stores','Production','R&D','Payment approvals','MIS'].map(name=><button key={name} disabled>{name}</button>)}</div></section>}
  {access[active]&&<Panel key={label(access[active])} context={context} access={access[active]}/>}
 </div>;
}
const fields=(e:FormEvent<HTMLFormElement>)=>Object.fromEntries(new FormData(e.currentTarget));
function Panel({access,context}:{access:Access;context:string}){
 const [data,set]=useState<Board>(),[alert,notify]=useState(''),[reload,refresh]=useState(0),[busy,lock]=useState(false);
 const [filter,search]=useState(''),[need,pick]=useState<Demand>(),[selection,choose]=useState('');
 const [estimate,estimateLine]=useState('');
 const {department,warehouse}=access;
 const item=data?.inventory.find(x=>x.item===selection);
 useEffect(()=>{
  let current=true;
  set(undefined);
  post<Board>({action:'READ',context,department,warehouse}).then(result=>{if(current)set(result);})
   .catch(e=>{if(current)notify(message(e));});
  return ()=>{current=false;};
 },[context,department,warehouse,reload]);
 function reset(){pick(undefined);choose('');estimateLine('');refresh(v=>v+1);}
 async function save(action:string,params:object){
  lock(true);notify('');
  try{
   await post({action,context,department,warehouse,...params});
   notify(action==='DEMAND'?'Requirement saved.':action==='SUBMIT'?'Sent for management review.':'Decision recorded. No funds transferred.');
   reset();
  }catch(e){
   if(e instanceof Error&&e.message==='SESSION'){window.location.replace('/login');return;}
   notify(message(e));
  }finally{lock(false);}
 }
 function preview(e:FormEvent<HTMLFormElement>){
  if(!item)return;
  try{const p=price({...fields(e),item:item.item} as Line,item);
   estimateLine('Buy '+p.buy+' '+item.unit+' · Order '+money(p.totalPaise)+' · Due '+money(p.duePaise));
  }catch(e){estimateLine(e instanceof Error&&e.message==='COVERED'?notices.COVERED:'');}
 }
 return <>
  <div className={s.bar}><h2>{label(access)}</h2><button disabled={busy} type="button" onClick={()=>{notify('');reset();}}>Refresh</button></div>
  <p role="status">{alert||(!data?'Loading department…':'')}</p>
  {data&&<>
  <section><h3>Inventory</h3>
   {!data.inventory.length?<p>Awaiting confirmed Stores allocations. You can still record requirements.</p>:<>
    <input aria-label="Filter inventory" placeholder="Search item or code" value={filter} onChange={e=>search(e.target.value)}/>
    <div className={s.scroll}><table><thead><tr>{['Item','Location','Available','Incoming','Expected','As of'].map(h=><th key={h}>{h}</th>)}</tr></thead>
    <tbody>{data.inventory.filter(x=>(x.item+' '+x.name).toLowerCase().includes(filter.toLowerCase())).map(x=><tr key={x.item}>
     <td>{x.item} · {x.name}</td><td>{x.location}</td><td>{x.available} {x.unit}</td><td>{x.incoming??'Unconfirmed'}</td><td>{x.eta??'—'}</td><td>{x.asOf}</td>
    </tr>)}</tbody></table></div></>}
  </section>
  <section><h3>{department==='RD'?'Research requirements':'Production requirements'}</h3>
   {access.request&&<form onSubmit={e=>{e.preventDefault();void save('DEMAND',{id:crypto.randomUUID(),need:fields(e)});}}>
    <label>{department==='RD'?'Prototype or trial':'Build or model'}<input required name="project"/></label>
    <label>Item code<input required name="item"/></label><label>Unit<input required name="unit"/></label>
    <label>Quantity<input required type="number" min="0.001" step="0.001" name="quantity"/></label>
    <label>Need by<input required type="date" name="needBy"/></label><button disabled={busy}>Save requirement</button>
   </form>}
   {data.needs.map((n,i)=><div key={i} className={s.bar}><span>{n.project} · {n.item} · {n.quantity} {n.unit} by {n.needBy}</span>
    {access.request&&<button type="button" disabled={!data.inventory.some(x=>x.item===n.item&&x.unit===n.unit&&x.incoming!==null)}
     onClick={()=>{choose(n.item);pick(n);estimateLine('');}}>Plan purchase</button>}</div>)}
   {!data.needs.length&&<p>No requirements recorded.</p>}
  </section>
  {access.request&&<section><h3>Purchase plan</h3><p>Use one consolidated requirement per item. Only confirmed incoming orders due on time reduce the purchase quantity.</p>
   <label>Confirmed item<select value={selection} onChange={e=>{choose(e.target.value);pick(undefined);estimateLine('');}}>
    <option value="">Select an item</option>{data.inventory.filter(x=>x.incoming!==null).map(x=><option key={x.item} value={x.item}>{x.item} · {x.name} ({x.unit})</option>)}</select></label>
   {item&&<form key={JSON.stringify([selection,need])} onChange={preview} onSubmit={e=>{e.preventDefault();void save('SUBMIT',{id:crypto.randomUUID(),line:{...fields(e),item:item.item},revision:item.revision});}}>
    <label>Project or build<input required name="project" defaultValue={need?.project}/></label>
    <label>Demand ({item.unit})<input required type="number" min="0.001" step="0.001" name="demand" defaultValue={need?.quantity}/></label>
    <label>Need by<input required type="date" name="needBy" defaultValue={need?.needBy}/></label>
    <label>Supplier<input required name="supplier"/></label><label>Quote reference<input required name="quote"/></label>
    {Object.entries({rate:'Unit INR before GST',gst:'GST %',freight:'Freight INR incl. tax',duePercent:'Share payable now %'}).map(([name,title])=>
     <label key={name}>{title}<input required type="number" min={name==='rate'||name==='duePercent'?0.01:0} max={name==='gst'||name==='duePercent'?100:undefined} step="0.01" name={name}/></label>)}
    <label>Payment due<input required name="dueDate" type="date"/></label>
    <output>{estimate}</output><button disabled={busy||!estimate.startsWith('Buy ')}>Request approval</button>
   </form>}
  </section>}
  <section><h3>Management payment approvals</h3>
   <p>Pending for {label(access)} · {money(data.requests.filter(x=>x.status==='PENDING').reduce((n,x)=>n+x.plan.duePaise,0))}</p>
   {data.requests.map(x=>{const p=x.plan;return <article key={x.id}>
    <h4>{x.status} · {p.project} · {p.item} · {p.supply.name}</h4>
    <p>{x.requester} requested {p.demand} {p.supply.unit} by {p.needBy}. Buy {p.buy} from {p.supplier} against {p.quote}.</p>
    <p>Allocated {p.supply.available} {p.supply.unit} · Incoming {p.supply.incoming} {p.supply.unit} {p.supply.eta?'by '+p.supply.eta:''} · Stock as of {p.supply.asOf}</p>
    <p>Unit ₹{p.rate} · GST {p.gst}% · Freight ₹{p.freight} · Total {money(p.totalPaise)}</p>
    <strong>{money(p.duePaise)} due {p.dueDate} ({p.duePercent}%)</strong>
    <p>{x.id} · {new Date(x.submitted).toLocaleString()}</p>
    {x.reviewer&&<p>{x.reviewer} · {x.reason} · {x.reviewed}</p>}
    {x.status==='PENDING'&&x.canDecide&&<form onSubmit={e=>{
     e.preventDefault();const action=((e.nativeEvent as SubmitEvent).submitter as HTMLButtonElement|null)?.value;
     if(action&&window.confirm(action+' — '+label(access)+' / '+p.quote+' / '+money(p.duePaise)+'?'))
      void save(action,{id:x.id,revision:p.supply.revision,reason:fields(e).reason});
    }}>
     <label>Decision reason<input required maxLength={300} name="reason"/></label>
     <button disabled={busy} value="APPROVED">Approve amount</button><button disabled={busy} value="REJECTED">Reject</button>
    </form>}
   </article>;})}
  </section></>}
 </>;
}
