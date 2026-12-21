'use client';
import type {InvoiceLink} from '../../lib/hft/stores/challan';
import {ChallanReview} from './dispatch/challan';
import type {DispatchDocument} from '../../lib/hft/stores/dispatch-document';
import {assemblyCoverage} from '../../lib/hft/stores/operations-review';
import {useEffect,useRef,useState} from 'react';
import {createPortal} from 'react-dom';
import {captureSerial,dispatchInputs,humanQty,reviewPicks,selectionKey,suggestedPicks,type CompletionPlan,type PostedLine} from '../../lib/hft/stores/completion';
import styles from './stock-completion.module.css';

type Scope={legalEntityId:string;siteId:string;warehouseId:string};
type Props={scope:Scope;challan?:DispatchDocument;invoice?:InvoiceLink;challanId?:string;actor:string;code:string;revision:string;mode:'BUILD'|'SHIP';disabled?:boolean;onPosted:()=>void};
type Command=Record<string,string>;
type Result={state:string;requestId:string;reference:string;code:string;durable?:boolean;action:string;lines:PostedLine[]};
const messages:Record<string,string>={
 HF168_LOCK_REQUIRED:'Open the linked challan from a locked invoice.',
 HF168_INVOICE_ITEM:'The item tracking method changed. Review the invoice and stock before dispatch.',
 HF198_RESERVED:'Use a real invoice. Test numbers and challan series cannot be dispatched.',
 HF198_NOT_READY:'Operational dispatch is unavailable. Stock was not posted.',
 HF167_SERIES_FULL:'The delivery challan series is full. Contact the administrator.',
 HF165_BOM:'Select the latest released bill of materials.',
 HF165_ALREADY_POSTED:'This completion reference or dispatch has already been posted. Check movement history.',
 HF165_STALE:'The selected stock changed. Refresh and check the available lots.',
 HF165_COMPONENT:'A component, version, unit or serial quantity is invalid. Review the source lines.',
 HF165_PICKS:'Choose exactly the required quantity for every line.',
 HF165_MIXED_LOT:'Use a new batch. The previous output has a different or unknown revision.',
 HF165_SERIAL:'This serial is already registered or unavailable.',
 HF165_DOCUMENT:'Save the document number, date and transport mode first. Check any e-way bill dates.',
 HF165_DRAFT:'This draft changed. Reopen it from the dispatch register.',
 HF165_OUTPUT:'Check the completion reference, output serial and batch.',
 HF165_UNITS:'Enter a whole number of units. Complete serialised units one at a time.',
 HF133_INSUFFICIENT_AVAILABLE:'Available stock is too low. Review the selected lots.',
 HF133_REVISION_OR_DUPLICATE:'An entry changed or already exists. Check the register before continuing.',
 HF133_QUANTITY_OR_HOLD_DENIED:'This stock is on hold or has an invalid quantity.',
 HF133_ACCESS_DENIED:'Your current warehouse role does not permit this action.',
 HF133_SESSION_REQUIRED:'Sign in again and reopen this record.'
};
class Rejection extends Error{}
async function call(body:Command,signal?:AbortSignal){
 const response=await fetch('/api/hft/phase1-inventory',{method:'POST',cache:'no-store',credentials:'same-origin',headers:{'Content-Type':'application/json'},body:JSON.stringify(body),signal});
 const value=await response.json();
 if(!response.ok){
  const msg=messages[value.code]??'Check the warehouse, source lines and tracking details.';
  if([400,401,403,413,415,422].includes(response.status)||value.code==='HF133_REVISION_OR_DUPLICATE')throw new Rejection(msg);
  throw Error('The server could not confirm the request.');
 }
 return value;
}
function KitSummary({lines,units}:{lines:CompletionPlan['lines'];units:string}){
 const result=assemblyCoverage(lines,units);
 if(!result)return null;
 return <div className={result.short?styles.warn:styles.title} role="status">
  <strong>Complete kits covered · {result.kits}</strong> · Limiting part {result.limiter}
  <small> Based on these eligible bins. Serialized output requires one completion per unit.</small>
 </div>;
}
export function StockCompletion(props:Props){
 const [opened,setOpened]=useState(false);
 return <><button type="button" disabled={props.disabled} onClick={()=>setOpened(true)}>{props.mode==='BUILD'?'Complete assembly':props.challan?'Issue stock for dispatch':'Review dispatch'}</button>
 {opened&&createPortal(<Panel {...props} dismiss={()=>setOpened(false)}/>,document.body)}</>;
}
function Panel({scope,challan,invoice,challanId,actor,mode,revision,code,dismiss,onPosted}:Props&{dismiss:()=>void}){
 const building=mode==='BUILD',dialog=useRef<HTMLDialogElement>(null),sending=useRef(false);
 const {legalEntityId:hostEntity,siteId:hostSite,warehouseId:hostWarehouse}=scope;
 const warehouse={hostEntity,hostSite,hostWarehouse};
 const storage=JSON.stringify(['hf165',actor,hostEntity,hostSite,hostWarehouse,mode,code]);
 const [units,setUnits]=useState('1'),[ref,setRef]=useState(''),[batch,setBatch]=useState(''),[serial,setSerial]=useState(''),[location,setLocation]=useState('');
 const [plan,setPlan]=useState<CompletionPlan|null>(null),[inputs,setInputs]=useState<Record<string,string>>({});
 const [message,setMessage]=useState(''),[refresh,setRefresh]=useState(0),[busy,setBusy]=useState(false),[confirmed,setConfirmed]=useState(false);
 const [scans,setScans]=useState<Record<number,string>>({}),[scanErrors,setScanErrors]=useState<Record<number,string>>({});
 const [pending,setPending]=useState<Command|null>(null),[posted,setPosted]=useState<Result|null>(null);
 useEffect(()=>{const d=dialog.current;d?.showModal();return()=>d?.close();},[]);
 useEffect(()=>{
  let saved:string|null;
  try{saved=sessionStorage.getItem(storage);if(saved){
   const cmd=JSON.parse(saved);
   if(cmd.code!==code||cmd.hostEntity!==hostEntity||cmd.hostSite!==hostSite||cmd.hostWarehouse!==hostWarehouse||cmd.action!==mode||!cmd.requestId)throw Error();
   setPending(cmd);setMessage('There is a previous submission. Confirm its status before doing anything else.');return;
  }}catch{setMessage('Browser storage is unavailable. Reopen this page with session storage enabled.');return;}
  const c=new AbortController();setPlan(null);setConfirmed(false);
  if(building&&!/^[1-9][0-9]{0,6}$/.test(units)){setMessage('Enter a whole number from 1 to 9,999,999.');return;}
  setMessage('Checking stock and source details…');
  const t=setTimeout(()=>call({hostEntity,hostSite,hostWarehouse,code,revision,action:mode+'_PLAN',...(building?{units}:{})},c.signal).then(v=>{
   if(c.signal.aborted)return;
   if(v.state!=='PLAN_VERIFIED'||v.code!==code||v.revision!==revision||JSON.stringify(v.scope)!==JSON.stringify([hostEntity,hostSite,hostWarehouse])||!v.lines?.length||building!==!!v.output)throw Error('Unexpected warehouse response.');
   if(!building&&(!invoice||!challanId||v.challanId!==challanId||v.invoice?.lockId!==invoice.lockId||
    v.invoice?.number!==invoice.number||v.invoice?.revision!==invoice.revision))throw Error('This invoice link changed. Refresh the register.');
   if(!building&&v.reference!=='HFTD number on posting')throw Error('Operational dispatch is unavailable. Refresh before issuing stock.');
   setInputs(building?suggestedPicks(v.lines):dispatchInputs(v.lines));setScans({});setScanErrors({});setPlan(v);setMessage('');
  }).catch(e=>{if(!c.signal.aborted)setMessage(e.message);}),200);
  return()=>{clearTimeout(t);c.abort();};
 },[hostEntity,hostSite,hostWarehouse,code,revision,units,building,mode,refresh,storage,invoice,challanId]);
 const review=reviewPicks(plan?.lines??[],inputs),tracking=plan?.output?.tracking;
 const close=()=>{if(sending.current)return;dismiss();if(posted)onPosted();};
 const controlsLocked=!!pending||busy;
 const unfinishedScan=Object.values(scans).some(value=>value.trim());
 const selectSerial=(line:CompletionPlan['lines'][number])=>{
  if(controlsLocked)return;
  setConfirmed(false);
  const result=captureSerial(line,inputs,scans[line.line]??'');
  setScanErrors(prev=>({...prev,[line.line]:result.error}));
  if(result.key){setInputs(prev=>({...prev,[result.key]:'1'}));setScans(prev=>({...prev,[line.line]:''}));}
 };
 const send=async(cmd:Command,recover:boolean)=>{
  if(sending.current)return;
  sending.current=true;setBusy(true);setMessage('');
  try{
   if(!recover){
    try{if(sessionStorage.getItem(storage))throw Error();sessionStorage.setItem(storage,JSON.stringify(cmd));}
    catch{setMessage('Could not save the request reference. Nothing was submitted. Close and reopen the record.');return;}
   }
   setPending(cmd);
   const r:Result=await call(recover?{action:'RECONCILE',...warehouse,requestId:cmd.requestId}:cmd);
   if(recover&&r.state==='NOT_FOUND'){
    sessionStorage.removeItem(storage);setPending(null);setMessage('No committed record found. Refresh the stock before continuing.');setPlan(null);setConfirmed(false);return;
   }
   if(r.state!=='COMMITTED'||!recover&&r.durable!==true||r.requestId!==cmd.requestId||r.action!==mode||r.code!==code||!r.lines?.length)throw Error();
   sessionStorage.removeItem(storage);setPosted(r);setPending(null);setMessage('');
  }catch(e){
   if(!recover&&e instanceof Rejection){sessionStorage.removeItem(storage);setPending(null);setMessage(e.message);setConfirmed(false);}
   else setMessage('Confirmation pending. Use Check original request. Do not submit another movement.');
  }finally{sending.current=false;setBusy(false);}
 };
 const submit=()=>{
  if(!plan||!confirmed||unfinishedScan||controlsLocked||!review.ready)return;
  void send({...warehouse,action:mode,kind:'INVENTORY',revision,code,requestId:crypto.randomUUID(),picks:JSON.stringify(review.picks),
   ...(building?{units,locationId:location,batch,serial,reference:ref.trim()}:{})},false);
 };
 return <dialog ref={dialog} className={styles.dialog} aria-label={building?'Complete assembly':'Review dispatch'} onCancel={e=>{e.preventDefault();close();}}>
  <header><div><small>{hostEntity} / {hostSite} / {hostWarehouse}</small><h2>{building?'Complete assembly':'Dispatch stock'} · {code}</h2></div>
   <button type="button" disabled={busy} onClick={close}>Close</button></header>
  {message&&<p role="status" className={styles.note}>{message}</p>}
  {pending?<div className={styles.body}><p>Request {pending.requestId}</p><button type="button" disabled={busy} onClick={()=>void send(pending,true)}>Check original request</button></div>:
   posted?<div className={styles.body}><h3 role="status">{building?'Assembly recorded':challan?'Challan issued':'Dispatch recorded'} · {posted.reference}</h3>
    <p>Stock updated. Request {posted.requestId}</p>{challan&&<p>Select Done, then Print challan in the register.</p>}
    {posted.lines.map(l=><p key={l.requestId}><strong>{l.stockKind} · {l.name||l.code}</strong> · {humanQty(l.quantityMicro)} {l.uom} · {l.locationId} {l.batch} {l.serial}</p>)}
    <button className={styles.primary} type="button" onClick={close}>Done</button></div>:
   <form onSubmit={e=>{e.preventDefault();submit();}} onChange={()=>{if(confirmed)setConfirmed(false);}}>
   <div className={styles.body}>
    <div className={styles.row}>{building&&<label>Units completed<input required inputMode="numeric" maxLength={7} value={units} onChange={e=>{setUnits(e.target.value);setPlan(null);}}/></label>}
     <button type="button" disabled={busy} onClick={()=>{setPlan(null);setRefresh(n=>n+1);}}>Refresh stock</button></div>
    {plan&&<>
     {building&&plan.output?<div className={styles.output}>
      <strong>{plan.output.name} · {plan.output.productVersion} · BOM r{plan.output.revisionNo}</strong>
      <div className={styles.row}>
       <label>Completion slip or job reference<input required minLength={2} maxLength={64} pattern="[A-Za-z0-9][A-Za-z0-9._:/\-]{1,63}" value={ref} onChange={e=>setRef(e.target.value)} placeholder="Unique completion reference"/></label>
       <label>Store finished units in<select required value={location} onChange={e=>setLocation(e.target.value)}><option value="">Select a bin</option>{plan.locations.map(l=><option key={l}>{l}</option>)}</select></label>
       {tracking?.includes('BATCH')&&<label>Output batch<input required maxLength={128} value={batch} onChange={e=>setBatch(e.target.value.trim())}/></label>}
       {tracking?.includes('SERIAL')&&<label>Output serial<input required maxLength={128} value={serial} onChange={e=>setSerial(e.target.value.trim())}/></label>}
      </div></div>:<><h3>{plan.reference} · {plan.consignee}</h3>{challan&&<ChallanReview doc={challan}/>}</>}
     <div><h3>{building?'Components to consume':'Items to send'}</h3><p>Check the bin, batch and serial against the items in hand. Only usable, unreserved stock appears.</p></div>
     {building&&<KitSummary lines={plan.lines} units={units}/>}
     {plan.lines.map(line=><section className={styles.line} key={line.line}>
      <div className={styles.title}><strong>{line.line}. {line.name||line.code}</strong><b>{humanQty(line.quantityMicro)} {line.uom}</b></div>
      <small>{[line.code,line.productVersion,line.batch,line.serial].filter(Boolean).join(' · ')}</small>
      {!building&&(line.tracking?.includes('SERIAL')||line.options.some(o=>o.serial))&&<>
       <div className={styles.row}>
        <label>Scan or enter serial number · line {line.line}
         <input autoComplete="off" maxLength={128} disabled={controlsLocked||line.held} value={scans[line.line]??''}
          onChange={e=>{setScans({...scans,[line.line]:e.target.value});setScanErrors({...scanErrors,[line.line]:''});}}
          onKeyDown={e=>{if(e.key==='Enter'){e.preventDefault();selectSerial(line);}}}/>
        </label>
        <button type="button" disabled={controlsLocked||line.held||!scans[line.line]?.trim()} onClick={()=>selectSerial(line)}>Add serial</button>
       </div>
       {scanErrors[line.line]&&<p role="alert" className={styles.warn}>{scanErrors[line.line]}</p>}
       <small>Enter the exact stock serial. Its original batch and bin will appear below.</small>
      </>}
      {line.options.map(o=>{const k=selectionKey(line.line,o.accountId);
       if(!building&&o.serial)return inputs[k]==='1'?<div key={k} className={styles.pick}>
        <b>Serial {o.serial}</b><span>{o.batch&&'Batch '+o.batch+' · '}{o.locationId}</span>
        <button disabled={controlsLocked} type="button" onClick={()=>{setInputs({...inputs,[k]:''});setConfirmed(false);}}>Remove serial</button></div>:null;
       return <label className={styles.pick} key={k}><span>{o.locationId}{o.batch&&' · Batch '+o.batch}{o.serial&&' · Serial '+o.serial}</span>
        <small>{humanQty(o.freeMicro)} free</small>
        {o.serial?<input type="checkbox" checked={inputs[k]==='1'} onChange={e=>setInputs({...inputs,[k]:e.target.checked?'1':''})}/>:
         <input inputMode="decimal" maxLength={22} placeholder="0" value={inputs[k]??''} onChange={e=>setInputs({...inputs,[k]:e.target.value})}/>}</label>;})}
      {review.errors[line.line]&&<p className={styles.warn}>{review.errors[line.line]}</p>}
     </section>)}
     {review.picks.length>512&&<p className={styles.warn}>This transaction exceeds the limit of 512 stock selections.</p>}
    </>}
   </div>
   {unfinishedScan&&<p className={styles.warn}>Add or clear the serial before confirming.</p>}
   {plan&&<footer><label className={styles.confirm}><input type="checkbox" disabled={unfinishedScan||!review.ready||controlsLocked} checked={confirmed} onChange={e=>{e.stopPropagation();setConfirmed(e.target.checked);}}/>
    {building?'I checked the parts used and the completed output.':challan?'I checked the parties, values and goods. Issue this delivery challan and deduct the selected stock.':'I checked these goods and the handover document.'}</label>
    <button className={styles.primary} type="submit" disabled={unfinishedScan||!confirmed||!review.ready||controlsLocked}>{busy?'Confirming…':building?'Consume parts and add output':challan?'Issue challan and post dispatch':'Post dispatch'}</button></footer>}
   </form>}
 </dialog>;
}

