'use client';
import {useEffect,useRef,useState} from 'react';
import Image from 'next/image';
import {employeeKey,employeeLookupQr,exactEmployeeLookup,employeeSearch,type IssueRecipient} from '../../../lib/hft/stores/employee-lookup';
import {mergeRegisteredScan} from '../../../lib/hft/stores/registered-scan';
import s from '../../administration.module.css';
type Scope={legalEntityId:string;siteId:string;warehouseId:string};
type Detector={detect(source:HTMLVideoElement):Promise<{rawValue:string}[]>};
type Factory=new(options:{formats:string[]})=>Detector;
export default function EmployeeRecipientPicker({scope,recipients,value,onChange,disabled}:{scope:Scope;recipients:IssueRecipient[];value:string;onChange:(value:string)=>void;disabled:boolean}){
 const [query,setQuery]=useState(''),[raw,setRaw]=useState(''),[camera,setCamera]=useState(false),[status,setStatus]=useState(''),[busy,setBusy]=useState(false),[badge,setBadge]=useState<{key:string;url:string}|null>(null);const video=useRef<HTMLVideoElement>(null),lock=useRef(false),epoch=useRef(0),abort=useRef<AbortController|null>(null);
 const selected=recipients.find(r=>employeeKey(r)===value);const shown=employeeSearch(recipients,query);const options=selected&&!shown.some(r=>employeeKey(r)===value)?[selected,...shown]:shown;
 const scopeKey=JSON.stringify([scope.legalEntityId,scope.siteId,scope.warehouseId]);const active=useRef({scope,recipients,onChange,disabled,scopeKey});useEffect(()=>{active.current={scope,recipients,onChange,disabled,scopeKey};});
 useEffect(()=>{const generation=++epoch.current;setRaw('');setQuery('');setStatus('');setBadge(null);setCamera(false);setBusy(false);lock.current=false;return()=>{epoch.current=generation+1;abort.current?.abort();};},[scopeKey]);
 useEffect(()=>{setBadge(null);},[value]);
 async function scan(text:string){
  const a=active.current;if(a.disabled||lock.current)return;const code=text.trim();a.onChange('');setBadge(null);if(!code||code.length>512){setStatus('Enter or scan a valid employee QR or code.');return;}
  lock.current=true;setBusy(true);const token=epoch.current,c=new AbortController();abort.current=c;
  try{
   let r=exactEmployeeLookup(code,a.recipients);
   if(!r&&!code.startsWith('HFTEMP1:')&&code.length<=128&&a.recipients.filter(x=>x.code===code).length===0){
    const response=await fetch('/api/hft/qr-media',{method:'POST',credentials:'same-origin',cache:'no-store',headers:{'Content-Type':'application/json'},body:JSON.stringify({action:'RESOLVE',code,hostEntity:a.scope.legalEntityId,hostSite:a.scope.siteId,warehouseId:a.scope.warehouseId}),signal:c.signal});
    if(response.ok){const v=await response.json();if(v.kind==='EMPLOYEE'){const resolved=mergeRegisteredScan({},v,a.scope,'OUT');r=a.recipients.find(x=>x.homeEntity===a.scope.legalEntityId&&x.code===resolved.employeeId)??null;}}
   }
   if(c.signal.aborted||token!==epoch.current)return;
   const fresh=active.current;if(fresh.disabled||fresh.scopeKey!==a.scopeKey)return;
   const eligible=r&&fresh.recipients.find(x=>employeeKey(x)===employeeKey(r!));
   if(!eligible){fresh.onChange('');setStatus('No unique authorized recipient matches this code. Use the dropdown or search.');return;}
   fresh.onChange(employeeKey(eligible));setQuery('');setRaw('');setCamera(false);setStatus('Recipient selected: '+eligible.name+' ('+eligible.code+'). Confirm the person before posting.');
  }catch{if(!c.signal.aborted&&token===epoch.current)setStatus('QR lookup failed. Use the dropdown or type the employee code.');}finally{if(token===epoch.current){lock.current=false;setBusy(false);}}
 }
 const scanRef=useRef(scan);useEffect(()=>{scanRef.current=scan;});
 useEffect(()=>{if(!camera||disabled)return;let stopped=false,stream:MediaStream|undefined,frame=0,last='';const Factory=(window as unknown as {BarcodeDetector?:Factory}).BarcodeDetector;
  void(async()=>{try{if(!Factory||!navigator.mediaDevices?.getUserMedia)throw Error('Camera decoding is unavailable in this browser. Use a handheld scanner, paste a code or search.');const d=new Factory({formats:['qr_code']});stream=await navigator.mediaDevices.getUserMedia({video:{facingMode:{ideal:'environment'}},audio:false});if(stopped){stream.getTracks().forEach(t=>t.stop());return;}const el=video.current;if(!el)throw Error('Camera preview unavailable');el.srcObject=stream;await el.play();
   const tick=async()=>{if(stopped)return;try{if(el.readyState>=2){const result=await d.detect(el);if(stopped)return;if(result.length===1&&result[0].rawValue!==last){last=result[0].rawValue;void scanRef.current(last);}else if(result.length===0)last='';else if(result.length>1)setStatus('Show only one employee QR at a time.');}}catch{if(!stopped){setStatus('Camera unavailable. Use another selection method.');setCamera(false);}return;}if(!stopped)frame=requestAnimationFrame(()=>void tick());};frame=requestAnimationFrame(()=>void tick());
  }catch(e){if(!stopped){setStatus(e instanceof Error?e.message:'Camera unavailable');setCamera(false);}}})();
  return()=>{stopped=true;cancelAnimationFrame(frame);stream?.getTracks().forEach(t=>t.stop());};},[camera,disabled]);
 async function makeBadge(){if(!selected||disabled)return;const token=epoch.current,expected=employeeKey(selected);try{const QRCode=(await import('qrcode')).default;const url=await QRCode.toDataURL(employeeLookupQr(selected),{width:256,margin:3});if(token===epoch.current&&active.current.recipients.some(r=>employeeKey(r)===expected))setBadge({key:expected,url});}catch{setStatus('Employee lookup QR could not be generated.');}}
 return <div className={s.recipientPicker}><h3>Recipient selection</h3><label>Search employee by name, code or company<input value={query} maxLength={128} disabled={disabled||busy} onChange={e=>setQuery(e.target.value)} placeholder="Type to filter employees"/></label>
 <label>Recipient employee<select required value={value} disabled={disabled||busy} onChange={e=>{onChange(e.target.value);setBadge(null);setStatus('');}}><option value="">Select authorized recipient</option>{options.map(r=><option key={employeeKey(r)} value={employeeKey(r)}>{r.name} — {r.code} / {r.homeEntity}</option>)}</select></label>
 <label>Scan or type employee code<input value={raw} maxLength={512} disabled={disabled||busy} onChange={e=>setRaw(e.target.value)} onKeyDown={e=>{if(e.key==='Enter'){e.preventDefault();void scan(raw);}}} placeholder="Scan QR with a handheld reader, or enter code"/></label>
 <div className={s.actions}><button type="button" disabled={disabled||busy||!raw.trim()} onClick={()=>void scan(raw)}>Resolve employee QR / code</button><button type="button" disabled={disabled||busy} onClick={()=>setCamera(v=>!v)}>{camera?'Stop camera':'Scan employee QR with camera'}</button>{selected&&<button type="button" disabled={disabled} onClick={()=>void makeBadge()}>Generate employee lookup QR</button>}</div>
 {camera&&<video className={s.employeeVideo} ref={video} muted playsInline aria-label="Employee QR camera"/>}{status&&<p role="status" aria-live="polite">{status}</p>}
 {selected&&<p><strong>{selected.name}</strong> · {selected.code} · {selected.homeEntity}</p>}
 {badge&&selected&&badge.key===employeeKey(selected)&&<div><Image src={badge.url} width={160} height={160} unoptimized alt={'Employee lookup QR for '+selected.code}/><p><a href={badge.url} download={'employee-'+selected.homeEntity+'-'+selected.code+'.png'}>Save employee lookup QR</a> · Lookup only, not identity verification or sign-in.</p></div>}
 </div>;
}
