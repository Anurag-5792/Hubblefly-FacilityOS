'use client';
import {validWayNumber} from '../../../lib/hft/stores/eway-number';
import {useRef,useState} from 'react';
import {clearRequest,cancelPayload,compareStatus,reasons,synthetic,type Reason,type TrialRecord} from '../../../lib/hft/stores/eway-clear';
import {linkedReference,type Route} from '../../../lib/hft/stores/eway';
import css from './eway.module.css';

type Props={row:{code:string;record:TrialRecord&{trialOwner?:boolean}};scope:{hostEntity:string;hostSite:string;hostWarehouse:string};route:Route;confirmed:boolean;busy:boolean;reload:()=>void};
export default function EwayTest({row,scope,route,confirmed,busy,reload}:Props){
 const r=row.record,trial=r.trial,ref=linkedReference(r),invoice=r.invoice;
 const [ready,setReady]=useState(false),[pending,setPending]=useState(false),[message,show]=useState(''),[local,showLocal]=useState('');
 const [recovery,enter]=useState(''),[reason,choose]=useState<Reason|''>(''),[note,write]=useState(''),[accept,approve]=useState(false);
 const [finished,finish]=useState(false),lock=useRef(false);
 const number=trial?.number||ref?.number||r.document.ewayBillNo,eligible=synthetic(r)&&r.trialOwner&&r.state!=='DISPATCHED';
 const generating=!trial&&!number;
 if(!invoice)return null;
 const status=(x:ReturnType<typeof compareStatus>)=>[
  x.number,x.cancelled?'Cancelled':x.expired?'Expired':'Generated','Valid until '+x.validUntil.replace('T',' ')+' IST',
  x.expiryChanged?'Expiry differs from the register':'',x.cancellationChanged?'Cancellation status differs from the register':''
 ].filter(Boolean).join(' · ');
 async function compare(file:File){
  if(lock.current)return;lock.current=true;setPending(true);showLocal('');
  try{
   if(file.size>262144)throw Error('Use a status response under 256 KB.');
   const result=compareStatus(r,JSON.parse(await file.text()),number);
   showLocal('Invoice fields match · '+status(result)+' · File only, authenticity unverified.');
  }catch(e){showLocal(e instanceof SyntaxError?'Choose a decoded JSON status response.':(e as Error).message);}
  finally{lock.current=false;setPending(false);}
 }
 async function run(operation:'READY'|'GENERATE'|'CHECK'|'CANCEL'){
  if(lock.current||!invoice||busy||finished)return;
  lock.current=true;setPending(true);show('');
  try{
   const n=number||recovery;
   try{
    if(operation==='GENERATE')clearRequest(r,route,confirmed);
    if(operation==='CANCEL')cancelPayload(n,reason as Reason,note);
   }catch(e){show((e as Error).message);return;}
   const reply=await fetch('/api/hft/eway-trial',{method:'POST',cache:'no-store',credentials:'same-origin',headers:{'Content-Type':'application/json'},
    body:JSON.stringify({...scope,operation,code:row.code,lockId:invoice.lockId,revision:r.revision,
     confirmed:operation==='GENERATE'?confirmed:operation==='CANCEL'?accept:operation==='CHECK',
     ...operation==='GENERATE'?{route}:{number:n},...operation==='CANCEL'&&{reason,remark:note}})});
   const x=await reply.json();
   if(x.state==='DISABLED'){setReady(false);show('Sandbox access is off for this invoice. No provider call was made.');return;}
   if(!reply.ok)throw Error();
   if(operation==='READY'&&x.state==='READY'){setReady(true);return;}
   if(x.state!=='SANDBOX'||!x.status)throw Error();
   show('Clear sandbox only · '+status(x.status));finish(true);
  }catch{
   show('Result unconfirmed. Refresh the register and check the existing bill before taking any further action.');finish(true);
  }finally{lock.current=false;setPending(false);}
 }
 return <section className={css.meta} aria-label="E-way checks">
  <b>Government connection off</b>
  <p>No official bill is issued, verified or cancelled here.</p>
  {number&&<label>Compare Clear status JSON locally
   <input type="file" accept=".json,application/json" disabled={pending||busy} onChange={e=>{const f=e.target.files?.[0];e.target.value='';if(f)void compare(f);}}/>
  </label>}
  {local&&<p className={css.info} role="status">{local}</p>}
  {trial&&<p>Sandbox history · {trial.phase} · {trial.number||'Number pending'} · {trial.recordedAt}</p>}
  {eligible&&!finished&&<fieldset className={css.grid} disabled={pending||busy}>
   <legend>Clear sandbox · synthetic data only</legend>
   {ready&&generating&&<p>Check the route above and confirm the details. Only synthetic data may be sent to Clear.</p>}
   {!ready?<button type="button" onClick={()=>void run('READY')}>Check test setup</button>:<>
    {generating&&<button type="button" disabled={!confirmed} onClick={()=>void run('GENERATE')}>Generate sandbox bill</button>}
    {trial?.phase==='GENERATING'&&<label>Recover using the bill number from Clear<input inputMode="numeric" placeholder="12 or 14 digits" value={recovery} onChange={e=>enter(e.target.value)}/></label>}
    {!generating&&<button type="button" disabled={!validWayNumber(number||recovery)} onClick={()=>void run('CHECK')}>Check sandbox status</button>}
    {trial?.phase==='GENERATED'&&<>
     <label>Cancellation reason<select value={reason} onChange={e=>{choose(e.target.value as Reason);approve(false);}}>
      <option value="">Select reason</option>{Object.entries(reasons).map(([key,value])=><option key={key} value={key}>{value}</option>)}</select></label>
     <label>Test remarks<input maxLength={100} value={note} onChange={e=>{write(e.target.value);approve(false);}}/></label>
     <label className={css.tick}><input type="checkbox" checked={accept} onChange={e=>approve(e.target.checked)}/>Cancel sandbox bill {number} for {invoice.number}</label>
     <button type="button" disabled={!accept||!reason||note.trim().length<5} onClick={()=>void run('CANCEL')}>Cancel sandbox bill</button>
    </>}
   </>}
  </fieldset>}
  {message&&<p className={css.info} role="status">{message}</p>}
  {finished&&<button type="button" onClick={reload}>Refresh dispatch register</button>}
 </section>;
}
