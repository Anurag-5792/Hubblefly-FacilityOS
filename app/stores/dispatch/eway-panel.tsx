'use client';
import {useEffect,useRef,useState} from 'react';
import {checkReference,istNow,linkedReference,lockedSource,newRoute,prepareWayRequest,readWayResponse,wayStatus,type Route,type WayEvent,type LinkedWay,type WayRecord,type WayReference} from '../../../lib/hft/stores/eway';
import {downloadWorkbook} from '../../masters/direct/workbook-download';
import EwayTest from './eway-test';
import type {TrialRecord} from '../../../lib/hft/stores/eway-clear';
import css from './eway.module.css';
import s from '../../administration.module.css';

type Row={code:string;record:TrialRecord&{trialOwner?:boolean;challan?:{number:string}}};
type Scope={hostEntity:string;hostSite:string;hostWarehouse:string};
const stamp=(value:string)=>value.replace('T',' ');
const display=(value:string)=>value.length===16?value+':00':value;
function downloadJson(value:object,code:string){
 const url=URL.createObjectURL(new Blob([JSON.stringify(value,null,2)],{type:'application/json'}));
 const a=document.createElement('a');a.href=url;a.download='HFT-TEST-EWB-'+code+'.json';a.click();
 setTimeout(()=>URL.revokeObjectURL(url),10000);
}

export function WaySummary({rows,now,focus,onFocus}:{rows:Row[];now:string;focus:boolean;onFocus:(x:boolean)=>void}){
 const list=rows.filter(x=>!!x.record.invoice);
 if(!list.length)return null;
 const attention=list.filter(x=>due(x.record,now));
 const missing=list.filter(x=>wayStatus(x.record,now)==='No reference');
 function exportPage(){
  const headers=['Invoice','Invoice date','Challan','Consignee','Mode','Invoice lock ID','IRN','External e-way bill · unverified','Issued · IST','Expiry · IST','Status at '+stamp(now)+' IST','Entered via','Recorded by','Employer','Recorded at','Request ID'];
  downloadWorkbook('HFT-Eway-register',headers,(focus?attention:list).map(({record:r})=>{
   const d=r.document,x=linkedReference(r);
   return [d.documentNumber,d.documentDate,r.challan?.number??'',d.consigneeName,d.transportMode,r.invoice!.lockId,r.source?.irn??'',x?.number||d.ewayBillNo,
    stamp(x?.issuedAt||d.ewayBillDate),stamp(x?.validUntil||d.ewayBillValidUntil),wayStatus(r,now),x?.method??'',x?.recordedBy??'',x?.employer??'',x?.recordedAt??'',x?.requestId??''];
  }));
 }
 return <div className={css.summary}>
  <span><strong>E-way bills</strong><small>On this page · IST</small></span>
  <span><b>{list.length}</b> locked invoices</span>
  <span><b>{missing.length}</b> without a reference</span>
  {list.some(x=>x.record.eway?.event==='CANCEL')&&<span className={css.warn}>{list.filter(x=>x.record.eway?.event==='CANCEL').length} reported cancelled</span>}
  <button type="button" aria-pressed={focus} disabled={!attention.length&&!focus} onClick={()=>onFocus(!focus)}>{focus?'Show all documents':'Due today or past expiry · '+attention.length}</button>
  <button type="button" onClick={exportPage} disabled={focus&&!attention.length}>Export e-way register</button>
 </div>;
}
export function due(r:WayRecord,now:string){return ['Expires today','Past recorded expiry'].includes(wayStatus(r,now));}
export function WayBadge({record:r,now}:{record:WayRecord;now:string}){
 const x=linkedReference(r),number=x?.number||r.document.ewayBillNo;
 return number||r.eway?<small className={due(r,now)||x?.event==='CANCEL'||r.eway&&!x?css.warn:css.sub}>EWB {number} · unverified<br/>{wayStatus(r,now)} {x&&' · '+stamp(x.validUntil)+' IST'}</small>:null;
}
type Props={reload:()=>void;row:Row;scope:Scope;busy:boolean;canPost:boolean;close:()=>void;save:(data:WayReference|WayEvent,id:string)=>Promise<void>};
export default function WayPanel({row,scope,busy,canPost,close,save,reload}:Props){
 const r=row.record,d=r.document,x=linkedReference(r),irn=r.source?.irn??'',road=d.transportMode==='ROAD';
 const [route,set]=useState<Route>(()=>newRoute(d)),[error,setError]=useState(''),[confirm,setConfirm]=useState(false);
 const [ref,setRef]=useState<WayReference>({number:d.ewayBillNo,issuedAt:'',validUntil:'',method:'ENTRY'});
 const prepare=!x&&!d.ewayBillNo&&r.state!=='DISPATCHED';
 const [mode,setMode]=useState<'prepare'|'link'>(prepare?'prepare':'link'),[reading,setReading]=useState(false);
 const alive=useRef(false),request=useRef(''),dlg=useRef<HTMLDialogElement>(null);
 useEffect(()=>{alive.current=true;const el=dlg.current;if(el&&!el.open)el.showModal();return()=>{alive.current=false;};},[]);
 let issue='';
 try{lockedSource(r,row.code,scope);}catch{issue='Cannot verify this invoice lock. Refresh the register.';}
 if(r.eway&&!x)issue='The stored reference could not be matched to this invoice. Refresh the register.';
 function switchMode(next:'prepare'|'link'){setMode(next);setError('');setConfirm(false);}
 function change(field:keyof Route,value:string){set(q=>({...q,[field]:value}));setError('');setConfirm(false);}
 function edit(field:keyof WayReference,value:string){
  setRef(v=>({...v,[field]:value,method:'ENTRY'}));setError('');setConfirm(false);request.current='';
 }
 function field(key:keyof Route,label:string,limit:number,locked=false,type='text'){
  return <label>{label}<input type={type} inputMode={['distance','fromPin','toPin','toState'].includes(key)?'numeric':undefined} maxLength={limit} value={route[key]} readOnly={locked} onChange={e=>change(key,e.target.value)}/></label>;
 }
 async function load(file:File){
  setError('');setReading(true);setConfirm(false);request.current='';
  setRef({number:d.ewayBillNo,issuedAt:'',validUntil:'',method:'ENTRY'});
  try{
   if(file.size>65536)throw Error('Choose a JSON response of 64 KB or less.');
   const value=readWayResponse(await file.text(),r);
   if(alive.current)setRef(value);
  }catch(e){if(alive.current)setError((e as Error).message);}
  finally{if(alive.current)setReading(false);}
 }
 async function submit(){
  if(!confirm||busy||reading||issue)return;
  setError('');
  try{
   if(mode==='prepare'){
    downloadJson(prepareWayRequest(r,route,confirm),row.code);setConfirm(false);
   }else{
    const msg=checkReference(r,ref);if(msg)throw Error(msg);
    request.current||=crypto.randomUUID();await save(ref,request.current);
   }
  }catch(e){setError((e as Error).message);}
 }
 return <dialog className={css.panel} ref={dlg} aria-label="E-way bill" onCancel={e=>{e.preventDefault();if(!busy)close();}}>
  <header><div><small>DISPATCH · EXTERNAL BILL / TEST JSON</small><h2>E-way bill</h2></div>
   <button type="button" onClick={close} disabled={busy}>Close</button></header>
  <section className={css.meta}><b>{d.documentNumber} · {d.documentDate}</b>
   {r.trialOwner&&d.documentNumber.startsWith('TEST-')&&<small>Test invoice lock · {r.invoice?.lockId}</small>}
   <p>{d.consignorName} → {d.consigneeName} · {d.transportMode}</p>
   <p>{d.consignorAddress} → {d.consigneeAddress}</p>
   {irn?<small>IRN captured · unverified · {irn}</small>:<small>No IRN captured. Check the original invoice.</small>}{row.record.challan&&<small>Challan · {row.record.challan.number}</small>}</section>
  {issue?<p className={css.warn}>{issue}</p>:r.trial?null:x?<section className={css.saved}>
   <small>EXTERNAL REFERENCE · UNVERIFIED</small><h2>{x.number}</h2>
   <b>{wayStatus(r)}</b><p>Issued {stamp(x.issuedAt)} IST</p><p>Expiry {stamp(x.validUntil)} IST</p>
   <p>Recorded by {x.recordedBy} · {x.employer} · {x.method}</p>
   <small>{x.recordedAt} · {x.requestId}</small>
   <WayHistory {...{current:x,row,save,busy,canPost}}/>
  </section>:<>
   {prepare&&<nav aria-label="E-way bill action">
    <button type="button" disabled={busy||reading} aria-pressed={mode==='prepare'} onClick={()=>switchMode('prepare')}>Prepare request</button>
    {canPost&&<button type="button" disabled={busy||reading} aria-pressed={mode==='link'} onClick={()=>switchMode('link')}>Record existing bill</button>}
   </nav>}
   {mode==='prepare'?<>
    <p>{irn?'The request uses the IRN saved with the Accounts invoice.':'No IRN was saved. Use this only for a regular domestic supply confirmed by Accounts as eligible without an IRN.'}</p>
    <div className={css.grid}>
     {field('distance','Distance (km)',4)}
     {road&&<label>Vehicle type<select value={route.vehicleType} onChange={e=>change('vehicleType',e.target.value)}><option value="">Select type</option><option value="R">Regular</option><option value="O">Over-dimensional</option></select></label>}
     {road&&field('vehicle','Vehicle number',20,!!d.vehicleNo)}
     {field('transporterName','Transporter',100,!!d.transporterName)}
     {field('transporterId','Transporter ID',15,!!d.transporterId)}
     {field('documentNo','Transport document',15,!!d.transportDocumentNo)}
     {field('documentDate','Document date',10,!!d.transportDocumentDate,'date')}
     {!irn&&<>{field('fromPlace','Dispatch city',50)}{field('fromPin','Dispatch PIN',6)}{field('toPlace','Delivery city',50)}{field('toPin','Delivery PIN',6)}{field('toState','Delivery state code',2,!!d.consigneeGstin)}</>}
    </div>
    <small>Use 0 km to request automatic distance only when the PINs differ. Keep the actual distance for matching PINs.</small>
    <p className={css.info}>This downloads test JSON for API review. Nothing is filed or sent. The file cannot accompany goods.</p>
   </>:canPost?<>
    <h3>Record an external bill</h3>
    <p>Load a decoded JSON response or enter the 12- or 14-digit number and both timestamps from the bill. All times are IST.</p>
    <label>Response JSON<input type="file" accept=".json,application/json" disabled={busy||reading} onChange={e=>{const f=e.target.files?.[0];e.target.value='';if(f)void load(f);}}/></label>
    {ref.method==='JSON'&&<small>Invoice identity matched. Check the original bill before recording.</small>}
    <fieldset disabled={busy||reading} className={css.grid}>
     <label>E-way bill number<input value={ref.number} placeholder="12 or 14 digits" inputMode="numeric" readOnly={!!d.ewayBillNo} onChange={e=>edit('number',e.target.value)}/></label>
     <label>Issued at (IST)<input type="datetime-local" step="1" value={ref.issuedAt} onChange={e=>edit('issuedAt',display(e.target.value))}/></label>
     <label>Valid until (IST)<input type="datetime-local" step="1" value={ref.validUntil} onChange={e=>edit('validUntil',display(e.target.value))}/></label>
    </fieldset>
    {ref.validUntil&&ref.validUntil<=istNow()&&<p className={css.warn}>The entered expiry has passed.</p>}
    <p className={css.info}>The reference will stay linked to this invoice as unverified. This action cannot replace an existing link, change the invoice or issue stock.</p>
   </>:<p>Only authorised Stores users can link a reference.</p>}
   {(mode==='prepare'||canPost)&&<>
    <label className={css.tick}><input type="checkbox" disabled={reading||busy} checked={confirm} onChange={e=>setConfirm(e.target.checked)}/>
     {mode==='prepare'?irn?'Addresses match the IRN and I checked the transport details.':'Accounts confirmed a regular domestic supply without IRN. The invoice and shipping addresses match. A blank buyer GSTIN means unregistered.':'I checked the number, dates and invoice against the original bill.'}</label>
    {error&&<p className={css.warn} role="alert">{error}</p>}
    <button className={s.primary} type="button" disabled={busy||reading||!confirm} onClick={()=>void submit()}>{mode==='prepare'?'Download test JSON':busy?'Recording…':'Link to invoice'}</button>
   </>}
  </>}
  {!issue&&<EwayTest {...{row,scope,route,busy,reload}} confirmed={mode==='prepare'&&confirm}/>}
 </dialog>;
}

const labels={CORRECT:'Entry corrected',EXTEND:'Expiry extended',CANCEL:'Reported cancelled'};
function WayHistory({current:x,row,save,busy,canPost}:Pick<Props,'row'|'save'|'busy'|'canPost'>&{current:LinkedWay}){
 const [update,set]=useState<WayEvent|null>(null),[confirmed,confirm]=useState(false),[error,fail]=useState('');
 const id=useRef('');
 const history=row.record.ewayHistory??[x],d=row.record.document;
 function change(value:WayEvent|null){
  set(value);confirm(false);fail('');id.current='';
 }
 function start(event:WayEvent['event']){
  change({event,reason:'',reference:'',method:'ENTRY',number:x.number,issuedAt:x.issuedAt,validUntil:x.validUntil});
 }
 async function record(){
  if(!update||busy||!confirmed)return;
  try{id.current||=crypto.randomUUID();await save(update,id.current);}
  catch(e){fail((e as Error).message);}
 }
 function exportHistory(){
  downloadWorkbook('HFT-Eway-history-'+row.code,['Invoice','Invoice lock','Seq','Event · unverified','Number','Issued IST','Expiry IST','Accounts ref','Reason','Operator','Employer','Recorded at','Request','Previous request'],
   history.map(h=>[h.invoiceNumber,h.lockId,String(h.sequence??0),h.event?labels[h.event]:'Linked',h.number,h.issuedAt,h.validUntil,h.reference??'',h.reason??'',h.recordedBy,h.employer,h.recordedAt,h.requestId,h.previousId??'']));
 }
 return <div className={css.timeline}>
  <details open={history.length>1}>
   <summary>Reference history · {history.length}</summary>
   {history.map(h=><article key={h.requestId}>
    <b>{h.event?labels[h.event]:'Linked'} · {h.number}</b>
    <p>{stamp(h.issuedAt)} to {stamp(h.validUntil)} IST</p>
    {h.event&&<p>{h.reference} · {h.reason}</p>}
    <small>{h.recordedBy} · {h.employer} · {h.recordedAt}</small>
   </article>)}
   <button type="button" onClick={exportHistory}>Export history</button>
  </details>
  {x.event==='CANCEL'?<p className={css.warn}>Cancellation reported. Check with Accounts before moving goods. The original dispatch record is preserved.</p>:canPost&&<>
   <p className={css.info}>Record a change already confirmed by Accounts. This saves an internal note only. No government request is sent and no stock moves.</p>
   <nav aria-label="Record external change">
    <button type="button" disabled={busy} onClick={()=>start('CORRECT')}>Correct entry</button>
    <button type="button" disabled={busy} onClick={()=>start('EXTEND')}>Record extension</button>
    <button type="button" disabled={busy} onClick={()=>start('CANCEL')}>Record cancellation</button>
   </nav>
   {update&&<>
    <h3>{update.event==='CORRECT'?'Correct recorded details':update.event==='EXTEND'?'Record later expiry':'Close this reference permanently'}</h3>
    <fieldset disabled={busy} className={css.grid}>
     {update.event==='CORRECT'&&<>
      <label>Corrected number<input inputMode="numeric" placeholder="12 or 14 digits" readOnly={!!d.ewayBillNo} value={update.number} onChange={e=>change({...update,number:e.target.value})}/></label>
      <label>Issue time (IST)<input type="datetime-local" step="1" value={update.issuedAt} onChange={e=>change({...update,issuedAt:display(e.target.value)})}/></label>
     </>}
     {update.event!=='CANCEL'&&<label>New expiry (IST)<input type="datetime-local" step="1" value={update.validUntil} onChange={e=>change({...update,validUntil:display(e.target.value)})}/></label>}
     <label>Accounts reference<input maxLength={120} value={update.reference} onChange={e=>change({...update,reference:e.target.value})}/></label>
     <label>Reason for update<input maxLength={300} value={update.reason} onChange={e=>change({...update,reason:e.target.value})}/></label>
    </fieldset>
    <label className={css.tick}><input type="checkbox" checked={confirmed} disabled={busy} onChange={e=>confirm(e.target.checked)}/>I checked this change against the external record for {d.documentNumber}.</label>
    {error&&<p role="alert" className={css.warn}>{error}</p>}
    <nav><button type="button" disabled={busy} onClick={()=>change(null)}>Discard</button>
     <button type="button" className={s.primary} disabled={busy||!confirmed||update.reason.trim().length<5||update.reference.trim().length<2} onClick={()=>void record()}>Save history entry</button></nav>
   </>}
  </>}
 </div>;
}

