'use client';
import {useCallback,useEffect,useRef,useState} from 'react';
import {collectScan,emptyScanDraft,scanReady,scanQuery,verifiedScanIdentity,type ScanIdentity,type ScanScope} from '../../../lib/hft/stores/scan-draft.ts';
import styles from './operations.module.css';
type Detector={detect(source:HTMLVideoElement):Promise<{rawValue:string}[]>};
type DetectorFactory=new(options:{formats:string[]})=>Detector;
type Props={scope:ScanScope;contextId:string;expiresAt:number;disabled:boolean;apply:(identity:ScanIdentity)=>void};
export default function ScanFirst({scope,contextId,expiresAt,disabled,apply}:Props){
 const [draft,setDraft]=useState(emptyScanDraft),[raw,setRaw]=useState(''),[status,setStatus]=useState('Scan typed locator codes in any order. Nothing is verified yet.'),[busy,setBusy]=useState(false),[camera,setCamera]=useState(false);
 const draftRef=useRef(emptyScanDraft),active=useRef(true),abort=useRef<AbortController|null>(null);
 const video=useRef<HTMLVideoElement>(null);
 const currentApply=useRef(apply);
 useEffect(()=>{currentApply.current=apply;},[apply]);
 useEffect(()=>{if(disabled)abort.current?.abort();},[disabled]);
 const usable=!disabled&&expiresAt>Date.now()/1000;
 const accept=useCallback((value:string)=>{
  if(!usable||busy)return;
  try{const next=collectScan(draftRef.current,value,scope);draftRef.current=next;setDraft(next);setStatus('Locator collected. Verify against protected records before using.');setRaw('');}
  catch(e){setStatus(e instanceof Error?e.message:'SCAN_DENIED');}
 },[scope,usable,busy]);
 useEffect(()=>{active.current=true;return()=>{active.current=false;abort.current?.abort();};},[]);
 // Explicit keyboard-wedge framing avoids stealing ordinary typing. Configure
 // scanner prefix F9 and suffix Enter. It works regardless of focused field.
 useEffect(()=>{
  if(!usable||busy)return;
  let framed=false,buffer='',last=0;
  const key=(e:KeyboardEvent)=>{
   if(e.key==='F9'){e.preventDefault();e.stopPropagation();framed=true;buffer='';last=performance.now();return;}
   if(!framed)return;
   if(performance.now()-last>1500){framed=false;buffer='';return;}
   e.preventDefault();e.stopPropagation();last=performance.now();
   if(e.key==='Enter'){framed=false;accept(buffer);buffer='';return;}
   if(e.key==='Escape'||e.key.length!==1||e.ctrlKey||e.metaKey||e.altKey||buffer.length>=512){framed=false;buffer='';return;}
   buffer+=e.key;
  };
  window.addEventListener('keydown',key,true);return()=>window.removeEventListener('keydown',key,true);
 },[usable,busy,accept]);
 useEffect(()=>{
  if(!camera||!usable||busy)return;
  const Factory=(window as unknown as {BarcodeDetector?:DetectorFactory}).BarcodeDetector;
  let stopped=false,stream:MediaStream|undefined,frame=0,lastScan='',lastTime=0;
  async function start(){
   try{
    if(!Factory||!navigator.mediaDevices?.getUserMedia)throw Error('Camera QR decoding is unavailable in this browser. Use handheld or manual input.');
    const detector=new Factory({formats:['qr_code']});
    stream=await navigator.mediaDevices.getUserMedia({video:{facingMode:{ideal:'environment'}},audio:false});
    if(stopped){stream.getTracks().forEach(t=>t.stop());return;}
    const el=video.current;if(!el)throw Error('Camera preview unavailable');
    el.srcObject=stream;await el.play();
    const scan=async()=>{
     if(stopped)return;
     try{if(el.readyState>=2){const found=await detector.detect(el);
      if(!stopped&&found.length===1&&(found[0].rawValue!==lastScan||performance.now()-lastTime>2000)){
       lastScan=found[0].rawValue;lastTime=performance.now();accept(lastScan);
      }else if(!stopped&&found.length>1)setStatus('Multiple QR codes visible. Show one label at a time.');
     }}catch{if(!stopped){setStatus('Camera decoding failed. Use handheld or manual input.');setCamera(false);}return;}
     if(!stopped)frame=requestAnimationFrame(()=>void scan());
    };
    frame=requestAnimationFrame(()=>void scan());
   }catch(e){if(!stopped){setStatus(e instanceof Error?e.message:'Camera unavailable');setCamera(false);}}
  }
  void start();return()=>{stopped=true;cancelAnimationFrame(frame);stream?.getTracks().forEach(t=>t.stop());};
 },[camera,usable,busy,accept]);
 function clear(){abort.current?.abort();draftRef.current=emptyScanDraft;setDraft(emptyScanDraft);setRaw('');setStatus('Scan draft cleared. No stock changed.');}
 async function verify(){
  if(!usable||busy||!scanReady(draftRef.current))return;
  setBusy(true);setCamera(false);setStatus('Checking exact identity using the protected stock reader.');
  const current=draftRef.current,ctl=new AbortController();abort.current=ctl;
  try{
   const res=await fetch('/api/hft/stores/read',{method:'POST',credentials:'same-origin',cache:'no-store',signal:ctl.signal,headers:{'Content-Type':'application/json','X-HFT-Operator-Context':contextId},body:JSON.stringify(scanQuery(current,scope))});
   if(!res.ok)throw Error(res.status===401||res.status===403?'SCAN_ACCESS_ENDED':'SCAN_PROTECTED_SOURCE_UNAVAILABLE');
   const identity=verifiedScanIdentity(current,scope,await res.json());
   if(!active.current||ctl.signal.aborted||expiresAt<=Date.now()/1000||draftRef.current!==current)return;
   currentApply.current(identity);setStatus('Exact existing stock identity verified and populated. Enter actual quantity, UOM and required transaction evidence separately.');
  }catch(e){if(active.current&&!ctl.signal.aborted)setStatus(e instanceof Error?e.message:'SCAN_READBACK_UNAVAILABLE');}
  finally{if(active.current)setBusy(false);}
 }
 return <section className="panel" aria-label="Scan-first identity lookup">
  <h2>Scan-first identity lookup</h2>
  <p className={styles.caption}>Existing-stock lookup only. Typed locator format is a candidate input convention, not an issued QR registry. Unknown or unverified codes cannot populate the receipt. Handheld: F9 prefix, Enter suffix.</p>
  <div className={styles.fields}><label>QR or handheld input<input disabled={!usable||busy} value={raw} onChange={e=>setRaw(e.target.value)} onKeyDown={e=>{if(e.key==='Enter'){e.preventDefault();accept(raw);}}}/></label></div>
  <div className={styles.tabs}>
   <button type="button" disabled={!usable||busy||!raw} onClick={()=>accept(raw)}>Collect code</button>
   <button type="button" disabled={!usable||busy} onClick={()=>setCamera(v=>!v)}>{camera?'Stop camera':'Scan with camera'}</button>
   <button type="button" disabled={!usable||busy||!scanReady(draft)} onClick={()=>void verify()}>{busy?'Verifying…':'Verify and populate identity'}</button>
   <button type="button" disabled={busy} onClick={clear}>Clear scans</button>
  </div>
  {camera?<video ref={video} muted playsInline aria-label="Local QR camera preview" style={{width:'100%',maxWidth:420}}/>:null}
  <p>Item: {draft.itemCode||'Missing'} · Version: {draft.productVersion||'Missing'} · Bin: {draft.leafLocationId||'Missing'}</p>
  <p>Serial: {draft.serialNo||'—'} · Batch: {draft.batchNo||'—'}</p>
  <p role="status" aria-live="polite">{status}</p>
 </section>;
}
