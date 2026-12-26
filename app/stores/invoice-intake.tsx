'use client';
import {useEffect,useRef,useState} from 'react';
import {combine,type Reading,type Original} from '../../lib/hft/stores/accounts-invoice';
import {codeScan,findCode,original,readFile,type Scan} from '../../lib/hft/stores/invoice-reader';
import ui from './invoice-intake.module.css';

export function SourceFacts({reading:r}:{reading:Reading}){
 return <div className={ui.summary}>
  <b>{r.doc.consignorName||r.facts.seller||'Accounts'} · {r.facts.number||'Check reference'} · {r.facts.date||'Check date'}</b>
  <p>{r.facts.total?'₹'+r.facts.total:'Check total'} · {r.lines.length?r.lines.length+' lines read':r.facts.count?r.facts.count+' lines listed in summary':'Enter items from paper'}{r.facts.irn&&<> · IRN ending {r.facts.irn.slice(-10)}</>}</p>
  {r.warnings.map(w=><p key={w} className={ui.alert}>{w}</p>)}
 </div>;
}
type Props={inward?:boolean;onPending?:(pending:boolean)=>void;disabled:boolean;onRead:(r:Reading,file?:Original)=>Promise<void>;lookup?:(r:Reading)=>Promise<boolean>};
export function InvoiceIntake({inward=false,disabled,onRead,lookup,onPending}:Props){
 const file=useRef<HTMLInputElement>(null),video=useRef<HTMLVideoElement>(null),alive=useRef(true),guard=useRef(false);
 const [scan,setScan]=useState<Scan|null>(null),[summary,setSummary]=useState<Scan|null>(null);
 const [camera,setCamera]=useState(false),[busy,setBusy]=useState(false),[message,setMessage]=useState(''),[text,setText]=useState('');
 const blocked=busy||disabled;
 useEffect(()=>{onPending?.(!!(busy||summary||scan||camera));},[busy,summary,scan,camera,onPending]);
 useEffect(()=>{alive.current=true;return()=>{alive.current=false;};},[]);
 async function perform(fn:()=>Promise<void>){
  if(guard.current||disabled)return;
  guard.current=true;setBusy(true);setMessage('');setCamera(false);
  try{await fn();}catch(e){
   if(alive.current)setMessage(e instanceof Error&&e.name==='Error'?e.message:'Cannot read this invoice. Use an unlocked PDF, an invoice JSON or a clear QR.');
  }finally{guard.current=false;if(alive.current)setBusy(false);}
 }
 async function choose(next:Scan,page:Reading,manual=false){
  if(!alive.current)return;
  if(!inward&&page.direction==='inward')throw Error('This is a purchase invoice. Use Manual Inward to register supplier lines.');
  if(inward&&page.direction==='outward')throw Error('This is a sale. Open Dispatch documents to register the outward invoice.');
  if(!inward&&next.pages.length!==1)throw Error('Choose a file containing just this outward invoice on one page. Multi-invoice PDFs cannot be attached to a sale.');
  const r=summary&&!manual?combine(summary.pages[0],page):page;
  if(!inward&&(r.lines.length>12||+r.facts.count>12))throw Error('This dispatch supports up to 12 lines. Do not split the same invoice.');
  if(!manual&&r.facts.number&&lookup&&await lookup(r)){setSummary(null);setScan(null);setMessage('Existing invoice found. Use the saved row below.');return;}
  if(!alive.current)return;
  if(!manual&&r.structured&&!r.lines.length){setSummary(next);setScan(null);return;}
  const source=inward?undefined:await original(next,r);
  if(!alive.current)return;
  await onRead(r,source);setScan(null);setSummary(null);
 }
 function read(input:File|string){
  void perform(async()=>{
   setScan(null);setText('');
   const next=typeof input==='string'?codeScan(input):await readFile(input);
   if(!alive.current)return;
   if(next.pages.length===1)await choose(next,next.pages[0]);
   else if(inward)setScan(next);
   else throw Error('This file contains multiple pages. Use Manual Inward for purchase pages, or upload one outward invoice separately.');
  });
 }
 const onCode=useRef(read);
 useEffect(()=>{onCode.current=read;});
 useEffect(()=>{
  if(!camera||disabled)return;
  let ended=false,stream:MediaStream|undefined,timer:ReturnType<typeof setTimeout>;
  const stop=()=>{ended=true;clearTimeout(timer);stream?.getTracks().forEach(t=>t.stop());};
  const fail=()=>{if(!ended){stop();setCamera(false);setMessage('Camera unavailable. Choose an invoice photo or paste the invoice QR text.');}};
  async function start(){
   stream=await navigator.mediaDevices.getUserMedia({video:{facingMode:{ideal:'environment'},width:{ideal:1920}},audio:false});
   if(ended||!video.current){stop();return;}
   const v=video.current;v.srcObject=stream;await v.play();
   const c=document.createElement('canvas');
   async function tick(){
    if(ended)return;
    if(v.videoWidth&&v.videoHeight){
     c.width=v.videoWidth;c.height=v.videoHeight;c.getContext('2d',{willReadFrequently:true})!.drawImage(v,0,0);
     const data=await findCode(c);
     if(!ended&&data){stop();setCamera(false);onCode.current(data);return;}
    }
    if(!ended)timer=setTimeout(()=>void tick().catch(fail),350);
   }
   await tick();
  }
  void start().catch(fail);return stop;
 },[camera,disabled]);
 return <div className={ui.intake}>
  <div className={ui.bar}>
   <div><h3>{inward?'Supplier invoice':'Accounts invoice'}</h3><small>PDF, JPG, PNG or GST JSON · up to 3 MB</small></div>
   <input hidden ref={file} type="file" aria-label="Invoice file" accept=".pdf,.json,.jpg,.jpeg,.png" disabled={blocked} onChange={e=>{const f=e.target.files?.[0];e.target.value='';if(f)read(f);}}/>
   <button type="button" className={ui.primary} disabled={blocked} onClick={()=>{setCamera(false);file.current?.click();}}><svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" aria-hidden="true"><path d="M12 16V3M6 9l6-6 6 6M3 15v5h18v-5"/></svg>Upload invoice</button>
   <button type="button" disabled={blocked} onClick={()=>setCamera(x=>!x)}><svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" aria-hidden="true"><path d="M3 9V3h6M15 3h6v6M3 15v6h6M15 21h6v-6M2 12h20"/></svg>{camera?'Stop camera':'Scan invoice QR'}</button>
  </div>
  <p>{inward?'Pick one page and register each line separately. The file stays on this device.':'Use the sale invoice from Accounts. The original is attached when you save the draft.'}</p>
  <small>{inward?<a href="/stores/dispatch">Sale invoice? Open Dispatch documents</a>:<a href="/stores/direct?view=invoices&amp;start=inward">Purchase invoice? Open Manual Inward</a>}</small>
  {camera&&<><video ref={video} playsInline muted/><p>Hold the invoice QR steady and fill the frame. Avoid the payment code.</p></>}
  <details><summary>Use a handheld scanner or paste QR text</summary>
   <textarea aria-label="Invoice QR text" disabled={blocked} maxLength={32768} value={text} onChange={e=>setText(e.target.value)} onKeyDown={e=>{if(e.key==='Enter'&&text.trim()){e.preventDefault();read(text);}}}/>
   <button type="button" disabled={blocked||!text.trim()} onClick={()=>read(text)}>Read QR text</button>
  </details>
  {busy&&<p role="status">Reading invoice…</p>}
  {message&&<p role="alert" className={ui.alert}>{message}</p>}
  {summary&&<><SourceFacts reading={summary.pages[0]}/><div className={ui.bar}>
   <button type="button" disabled={blocked} onClick={()=>file.current?.click()}>{inward?'Add matching purchase PDF or JSON':'Add matching PDF or JSON'}</button>
   <button type="button" disabled={blocked} onClick={()=>void perform(()=>choose(summary,summary.pages[0],true))}>Complete from paper</button>
   <button type="button" disabled={blocked} onClick={()=>{setSummary(null);setMessage('');}}>Clear scan</button></div></>}
  {scan&&<button type="button" disabled={blocked} onClick={()=>{setScan(null);setMessage('');}}>Clear pages</button>}
  {scan&&scan.pages.map(r=><div key={r.page} className={ui.preview}>
   <div><b>Page {r.page}</b><SourceFacts reading={r}/></div>
   <button type="button" disabled={blocked} onClick={()=>void perform(()=>choose(scan,r))}>Use page {r.page}</button>
  </div>)}
 </div>;
}
