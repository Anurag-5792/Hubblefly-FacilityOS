'use client';
import {scheduleSessionExpiry} from '../../session-expiry';
import SummaryCards from '../../summary-cards';
/* eslint-disable @next/next/no-img-element -- verified local image/QR bytes, not remote assets. */
import {WorkspaceShell,accountNavigation} from '../../workspace-shell';
import Link from 'next/link';
import ui from '../../administration.module.css';
import {useCallback,useEffect,useRef,useState} from 'react';
import {mergeRegisteredScan,QR_KINDS,SCAN_MODES,type QrKind,type ScanMode,type RegisteredDraft} from '../../../lib/hft/stores/registered-scan.ts';
import LabelPrinter from './label-printer';
import styles from './identity.module.css';
import {loadProductContext,inventoryActionScope,type ProductContext} from '../../product-session';
import InventoryActions from '../inventory-actions';
type Context=ProductContext;
type QrScope={legalEntityId:string;siteId:string;warehouseId:string;owner:boolean;canLabel:boolean};
const scopeKey=(x:QrScope)=>JSON.stringify([x.legalEntityId,x.siteId,x.warehouseId]);
function qrScopes(c:Context):QrScope[]{
 const own=c.scopes.filter(s=>s.permissions.length>0).map(s=>({legalEntityId:c.legalEntityId,siteId:c.siteId,warehouseId:s.warehouseId,owner:c.registrationWarehouses.includes(s.warehouseId),canLabel:c.registrationWarehouses.includes(s.warehouseId)||s.permissions.includes('stores.transfer')}));
 const shared=(c.sharedScopes??[]).filter(x=>(x.roles??[x.role]).some(r=>['STORES_IN_CHARGE','STORES_OPERATOR','QC_INSPECTOR','PROCUREMENT','INVENTORY_AUDITOR','VIEWER'].includes(r))).map(x=>({legalEntityId:x.legalEntityId,siteId:x.siteId,warehouseId:x.warehouseId,owner:false,canLabel:(x.roles??[x.role]).includes('STORES_IN_CHARGE')}));
 return [...own,...shared];
}
type Capture={captureId:string;photoRole:string;sha256:string;previousCaptureId:string|null;published:boolean};
type Version={productVersion:string;versionState:string;approvedPrimaryCount:number;approvedPrimaryMediaId:string|null;pendingCaptures:Capture[]};
type Detector={detect(source:HTMLVideoElement):Promise<{rawValue:string}[]>};
type DetectorFactory=new(options:{formats:string[]})=>Detector;
class RequestError extends Error{constructor(message:string,readonly status:number){super(message);}}
async function post(path:string,p:unknown,signal?:AbortSignal):Promise<Record<string,unknown>>{
 const response=await fetch(path,{method:'POST',credentials:'same-origin',cache:'no-store',headers:{'Content-Type':'application/json'},body:JSON.stringify(p),signal});
 const result=await response.json();if(!response.ok)throw new RequestError(String(result.code??'SOURCE_UNAVAILABLE'),response.status);
 if(!result||typeof result!=='object'||Array.isArray(result))throw Error('HF102_RESPONSE_DENIED');return result;
}
async function cameraFile(file:File):Promise<string>{
 if(!['image/jpeg','image/png','image/webp'].includes(file.type)||file.size<1||file.size>15000000)throw Error('Choose a JPEG, PNG or WebP photograph under 15 MB.');
 const image=await createImageBitmap(file);
 try{
  if(image.width<128||image.height<128||image.width>10000||image.height>10000)throw Error('Photograph dimensions are not supported.');
  const scale=Math.min(1,1600/Math.max(image.width,image.height)),canvas=document.createElement('canvas');
  canvas.width=Math.round(image.width*scale);canvas.height=Math.round(image.height*scale);
  const c=canvas.getContext('2d');if(!c)throw Error('Image processing unavailable.');
  c.fillStyle='#fff';c.fillRect(0,0,canvas.width,canvas.height);c.drawImage(image,0,0,canvas.width,canvas.height);
  const data=canvas.toDataURL('image/jpeg',0.8).split(',')[1];
  if(!data||data.length>1398104)throw Error('Processed photo exceeds the 1 MB capture limit.');
  return data;
 }finally{image.close();}
}
async function verifiedImage(result:Record<string,unknown>):Promise<string>{
 if(typeof result.imageBase64!=='string'||result.imageBase64.length>1398104||!['image/jpeg','image/png','image/webp'].includes(String(result.mimeType))||typeof result.sha256!=='string')throw Error('HF102_PHOTO_READBACK_DENIED');
 const bytes=Uint8Array.from(atob(result.imageBase64),c=>c.charCodeAt(0)),sha=Array.from(new Uint8Array(await crypto.subtle.digest('SHA-256',bytes)),x=>x.toString(16).padStart(2,'0')).join('');
 if(sha!==result.sha256)throw Error('HF102_PHOTO_BYTES_DENIED');
 return 'data:'+result.mimeType+';base64,'+result.imageBase64;
}
export default function StoresIdentity(){
 const [ctx,setCtx]=useState<Context|null>(null),[warehouse,setWarehouse]=useState(''),[busy,setBusy]=useState(false),[held,setHeld]=useState(false),[status,setStatus]=useState('Checking registered employee session…');
 const [mode,setMode]=useState<ScanMode>('IN'),[slot,setSlot]=useState<''|'sourceLeafId'|'destinationLeafId'>(''),[draft,setDraft]=useState<RegisteredDraft>({}),[movementQr,setMovementQr]=useState(''),[raw,setRaw]=useState(''),[camera,setCamera]=useState(false);
 const [kind,setKind]=useState<QrKind>('ITEM'),[objectId,setObjectId]=useState(''),[item,setItem]=useState(''),[version,setVersion]=useState('STOCK'),[trace,setTrace]=useState(''),[alias,setAlias]=useState(''),[reason,setReason]=useState(''),[identityConfirmed,setIdentityConfirmed]=useState(false);
 const [resolvedCode,setResolvedCode]=useState(''),[scanPending,setScanPending]=useState(false);
 const [label,setLabel]=useState<{code:string;image:string;kind:string;caption:string}|null>(null),[revokeConfirmed,setRevokeConfirmed]=useState(false);
 const [photoItem,setPhotoItem]=useState(''),[photoVersion,setPhotoVersion]=useState(''),[angle,setAngle]=useState('PRIMARY'),[versions,setVersions]=useState<Version[]>([]),[file,setFile]=useState<File|null>(null),[rights,setRights]=useState(''),[approval,setApproval]=useState(''),[approvalReason,setApprovalReason]=useState(''),[confirmed,setConfirmed]=useState(false),[preview,setPreview]=useState<{id:string;src:string;approved:boolean}|null>(null);
 const pendingKey='hf114.qr-media.unconfirmed';
 const busyRef=useRef(false),epoch=useRef(0),abort=useRef<AbortController|null>(null),video=useRef<HTMLVideoElement>(null);
 const invalidate=useCallback(()=>{epoch.current++;abort.current?.abort();busyRef.current=false;},[]);
 const scopes=ctx?qrScopes(ctx):[],scope=scopes.find(x=>scopeKey(x)===warehouse);
 const owner=!!scope?.owner,canLabel=!!scope?.canLabel;
 const allowed=!!ctx&&ctx.expiresAt>Date.now()/1000&&!!scope;
 const reset=useCallback(()=>{setDraft({});setMovementQr('');setRaw('');setLabel(null);setResolvedCode('');setScanPending(false);setReason('');setItem('');setObjectId('');setTrace('');setAlias('');setPhotoItem('');setRights('');setApproval('');setApprovalReason('');setVersions([]);setPhotoVersion('');setFile(null);setPreview(null);setConfirmed(false);setRevokeConfirmed(false);setIdentityConfirmed(false);setSlot('');setCamera(false);},[]);
 useEffect(()=>{
  try{setHeld(Boolean(sessionStorage.getItem(pendingKey)));}catch{setHeld(true);}
  const ctl=new AbortController(),n=++epoch.current;
  void loadProductContext(ctl.signal).then(c=>{
   if(ctl.signal.aborted||n!==epoch.current)return;
   if(!c||c.qrMediaEnabled!==true)throw Error('Invalid session context');
   const first=qrScopes(c)[0];
   setCtx(c);setWarehouse(first?scopeKey(first):'');setStatus(first?'Verified employee scope loaded.':'No assigned QR operational scope.');
  }).catch(()=>{if(!ctl.signal.aborted)setStatus('Sign in with your registered employee email.');});
  return()=>{ctl.abort();invalidate();};
 },[invalidate]);
 useEffect(()=>{if(!ctx)return;return scheduleSessionExpiry(ctx.expiresAt,()=>{epoch.current++;abort.current?.abort();busyRef.current=false;setBusy(false);setCtx(null);reset();setStatus('Session expired. Sign in again.');});},[ctx,reset]);
 async function run(task:(call:(p:Record<string,unknown>)=>Promise<Record<string,unknown>>)=>Promise<void>,write=false){
  if(!allowed||!scope||busyRef.current||write&&held)return;
  busyRef.current=true;setBusy(true);const n=epoch.current,ctl=new AbortController();abort.current=ctl;
  const call=async(p:Record<string,unknown>)=>{const r=await post('/api/hft/qr-media',{...p,hostEntity:scope.legalEntityId,hostSite:scope.siteId,warehouseId:scope.warehouseId},ctl.signal);if(ctl.signal.aborted||n!==epoch.current||!ctx||ctx.expiresAt<=Date.now()/1000)throw Error('HF102_SESSION_CHANGED');if(r.stockChanged!==false)throw Error('HF102_RESPONSE_DENIED');return r;};
  try{
   if(write){try{sessionStorage.setItem(pendingKey,'Reconcile original QR/media operation');}catch{setHeld(true);setStatus('Cannot track this write safely. No request sent.');return;}}
   await task(call);
   if(write)sessionStorage.removeItem(pendingKey);
  }
  catch(e){if(n!==epoch.current)return;if(e instanceof RequestError&&[401,403].includes(e.status)){setCtx(null);reset();}
   if(write&&(!(e instanceof RequestError)||e.status===409||e.status>=500)){setHeld(true);setStatus('Write outcome requires reconciliation. Do not repeat the operation. '+(e instanceof Error?e.message:''));}
   else {if(write)try{sessionStorage.removeItem(pendingKey);}catch{setHeld(true);}setStatus(e instanceof Error?e.message:'Request unavailable');}
  }finally{if(n===epoch.current){busyRef.current=false;setBusy(false);}}
 }
 const labelTarget=raw.trim()||resolvedCode||label?.code||'';
 function clearTarget(){setLabel(null);setResolvedCode('');setRevokeConfirmed(false);setIdentityConfirmed(false);}
 function clearLine(){clearTarget();setDraft({});setMovementQr('');setRaw('');setScanPending(false);setReason('');setStatus('Ready for the next scan.');}
 async function scan(code:string){
  if(!ctx||!scope||!code||busyRef.current)return;
  clearTarget();setScanPending(true);setRaw('');
  await run(async call=>{const result=await call({action:'RESOLVE',code});
   const next=mergeRegisteredScan(draft,result,{legalEntityId:scope.legalEntityId,siteId:scope.siteId,warehouseId:scope.warehouseId},mode,slot||undefined);
   setDraft(next);setScanPending(false);setResolvedCode(String(result.code));if(['ITEM','BATCH','SERIAL'].includes(String(result.kind))&&typeof result.code==='string')setMovementQr(result.code);setRaw('');setStatus('Resolved '+String(result.kind)+'. Fields populated; no transaction posted.');
  });
 }
 const scanRef=useRef(scan);
 useEffect(()=>{scanRef.current=scan;});
 useEffect(()=>{
  if(!allowed)return;let framed=false,buffer='',last=0;
  const key=(e:KeyboardEvent)=>{if(e.key==='F9'){e.preventDefault();e.stopPropagation();framed=true;buffer='';last=performance.now();return;}if(!framed)return;
   if(performance.now()-last>1500){framed=false;return;}e.preventDefault();e.stopPropagation();last=performance.now();
   if(e.key==='Enter'){framed=false;void scanRef.current(buffer);buffer='';return;}if(e.key==='Escape'||e.key.length!==1||e.ctrlKey||e.metaKey||e.altKey||buffer.length>=128){framed=false;return;}buffer+=e.key;
  };window.addEventListener('keydown',key,true);return()=>window.removeEventListener('keydown',key,true);
 },[allowed]);
 useEffect(()=>{
  if(!camera||!allowed)return;let stopped=false,stream:MediaStream|undefined,frame=0,last='';
  const Factory=(window as unknown as {BarcodeDetector?:DetectorFactory}).BarcodeDetector;
  async function start(){try{
   if(!Factory||!navigator.mediaDevices?.getUserMedia)throw Error('Camera QR decoding unavailable. Use handheld or manual entry.');
   const detector=new Factory({formats:['qr_code']});stream=await navigator.mediaDevices.getUserMedia({video:{facingMode:{ideal:'environment'}},audio:false});
   if(stopped){stream.getTracks().forEach(t=>t.stop());return;}const el=video.current;if(!el)throw Error('Camera preview unavailable');el.srcObject=stream;await el.play();
   const tick=async()=>{if(stopped)return;try{if(el.readyState>=2){const values=await detector.detect(el);if(!stopped){if(values.length===0)last='';if(values.length===1&&!busyRef.current&&values[0].rawValue!==last){last=values[0].rawValue;void scanRef.current(last);}if(values.length>1)setStatus('Show one QR label at a time.');}}}catch{if(!stopped){setStatus('Camera unavailable.');setCamera(false);}return;}if(!stopped)frame=requestAnimationFrame(()=>void tick());};frame=requestAnimationFrame(()=>void tick());
  }catch(e){if(!stopped){setStatus(e instanceof Error?e.message:'Camera unavailable');setCamera(false);}}}
  void start();return()=>{stopped=true;cancelAnimationFrame(frame);stream?.getTracks().forEach(t=>t.stop());};
 },[camera,allowed]);
 const showLabel=(r:Record<string,unknown>)=>{if(typeof r.code!=='string'||typeof r.qrDataUrl!=='string'||!r.qrDataUrl.startsWith('data:image/png;base64,')||typeof r.kind!=='string')throw Error('HF102_LABEL_READBACK_DENIED');const fields=r.fields as Record<string,unknown>|undefined;
  const caption=fields?['itemCode','productVersion','batchNo','serialNo','locationId','employeeId'].map(k=>typeof fields[k]==='string'?String(fields[k]):'').filter(Boolean).join(' · '):'';
  setLabel({code:r.code,image:r.qrDataUrl,kind:r.kind,caption});setResolvedCode(r.code);setRaw('');setRevokeConfirmed(false);setIdentityConfirmed(false);setStatus('Registered label committed and independently resolved.');};
 function issueLabel(){if(!identityConfirmed||!canLabel)return;void run(async call=>{
  const identity=['ITEM','BATCH','SERIAL'].includes(kind)?{itemCode:item,productVersion:version,...(kind==='BATCH'?{batchNo:trace}:kind==='SERIAL'?{serialNo:trace}:{})}:{id:objectId};
  showLabel(await call({action:'ISSUE_LABEL',kind,identity,alias,reason,confirmIdentity:true}));
 },true);}
 function reprint(){if(!labelTarget||reason.trim().length<8)return;void run(async call=>{showLabel(await call({action:'REPRINT',code:labelTarget,reason}));},true);}
 function revoke(){if(!revokeConfirmed||!labelTarget||reason.trim().length<8)return;void run(async call=>{const r=await call({action:'REVOKE',code:labelTarget,reason});if(r.state!=='LABEL_REVOKED')throw Error('HF102_REVOCATION_UNCONFIRMED');clearLine();setStatus('Label revocation committed.');},true);}
 async function census(call:(p:Record<string,unknown>)=>Promise<Record<string,unknown>>){
  const result=await call({action:'PHOTO_CENSUS',itemCode:photoItem});
  if(result.state!=='PHOTO_CENSUS'||result.itemCode!==photoItem||!Array.isArray(result.versions)||result.versions.length>500)throw Error('HF102_CENSUS_DENIED');
  const vs=result.versions as Version[];setVersions(vs);setPhotoVersion(current=>vs.some(v=>v.productVersion===current)?current:vs[0]?.productVersion??'');setPreview(null);setConfirmed(false);
 }
 const current=versions.find(v=>v.productVersion===photoVersion),captures=current?.pendingCaptures.filter(c=>c.photoRole===angle)??[],head=captures.find(c=>!captures.some(x=>x.previousCaptureId===c.captureId));
 function upload(){if(!current||!file)return;void run(async call=>{const imageBase64=await cameraFile(file);const r=await call({action:'CAPTURE',itemCode:photoItem,productVersion:photoVersion,photoRole:angle,expectedPreviousId:head?.captureId??'',imageBase64,rightsEvidenceSha256:rights});if(r.state!=='PENDING_CAPTURE_SAVED')throw Error('HF102_CAPTURE_UNCONFIRMED');setFile(null);await census(call);setStatus('Photo saved and independently read back. Approval remains separate.');},true);}
 function view(id:string,approved:boolean){void run(async call=>{setPreview(null);const r=await call({action:approved?'PHOTO_APPROVED':'PHOTO_READ',itemCode:photoItem,productVersion:photoVersion,[approved?'mediaId':'captureId']:id});if(r[approved?'mediaId':'captureId']!==id||r.itemCode!==photoItem||r.productVersion!==photoVersion)throw Error('HF102_PHOTO_IDENTITY_DENIED');setPreview({id,src:await verifiedImage(r),approved});setConfirmed(false);setStatus(approved?'Approved primary bytes verified.':'Stored capture bytes verified.');});}
 function publish(){if(!head||!current||!confirmed||preview?.id!==head.captureId||preview.approved)return;void run(async call=>{const r=await call({action:'PUBLISH_PRIMARY',itemCode:photoItem,productVersion:photoVersion,captureId:head.captureId,expectedPrimaryId:current.approvedPrimaryMediaId??'',approvalEvidenceSha256:approval,reason:approvalReason,confirm:true});if(r.state!=='PRIMARY_PUBLISHED')throw Error('HF102_PUBLICATION_UNCONFIRMED');await census(call);setStatus('Approved primary published; previous associations and bytes preserved.');},true);}
 return <WorkspaceShell session={ctx} title="Stores identity and photographs" section="Stores / QR & media" description="QR identification, manual inward/outward entry points and item photographs." active="/stores/identity" links={accountNavigation(!!ctx?.scopes.some(s=>s.permissions.includes('roles.read')),ctx?.masterReadEnabled===true,ctx?.employeeMasterEnabled===true,ctx?.governedMastersEnabled===true,true)}>
 {allowed&&<SummaryCards label="QR and photograph workspace summary" cards={[
  {label:'Warehouse',value:warehouse},{label:'Scan mode',value:mode},
  {label:'Resolved code',value:resolvedCode||'Not scanned'},
  {label:'Loaded item versions',value:photoItem&&versions.length?versions.length:'—'}
 ]}/>}
 <div className={ui.stack}>
 {!ctx&&<a href="/api/hft/live-masters/auth/start?return=employee">Sign in with registered email</a>}
 {ctx&&<section className="panel"><label>Assigned warehouse <select value={warehouse} disabled={busy} onChange={e=>{setWarehouse(e.target.value);reset();}}>{scopes.map(s=><option key={scopeKey(s)} value={scopeKey(s)}>{s.legalEntityId} / {s.siteId} / {s.warehouseId}</option>)}</select></label></section>}
 <div className={ui.notice} role="status" aria-live="polite" aria-busy={busy}>{status}</div>{held&&<section className="panel"><p role="alert">A write was unconfirmed. Reconcile the original operation before further writes.</p><button type="button" disabled={busy||!ctx} onClick={()=>{if(window.confirm('Confirm the original QR or media outcome has been independently reconciled.')){try{sessionStorage.removeItem(pendingKey);setHeld(false);setStatus('Reconciliation acknowledged. Reload the authoritative source.');}catch{setStatus('Tracking storage unavailable.');}}}}>Acknowledge reconciled outcome</button></section>}
 {allowed&&scope&&ctx&&<section className="panel"><InventoryActions inward={inventoryActionScope(ctx,'inward',scope)} outward={inventoryActionScope(ctx,'outward',scope)} mis={inventoryActionScope(ctx,'mis',scope)} disabled={busy||held}/>{ctx.phase1InventoryEnabled&&<Link href={'/stores/direct?view=custody&scope='+encodeURIComponent(scopeKey(scope))}>Assigned inventory / returns</Link>}</section>}
 {allowed&&<section className="panel"><h2>Universal scan preparation</h2><div className={styles.fields}>
 <label>Operation <select value={mode} disabled={busy} onChange={e=>{setMode(e.target.value as ScanMode);clearLine();setSlot('');}}>{SCAN_MODES.map(x=><option key={x}>{x}</option>)}</select></label>
 {mode==='TRANSFER'&&<label>For a new bin scan, select its purpose <select value={slot} disabled={busy} onChange={e=>setSlot(e.target.value as typeof slot)}><option value="">Choose if ambiguous</option><option value="sourceLeafId">Source</option><option value="destinationLeafId">Destination</option></select></label>}
 <label>Registered code or alias <input value={raw} maxLength={128} disabled={busy} onChange={e=>{clearTarget();setScanPending(true);setRaw(e.target.value);}} onKeyDown={e=>{if(e.key==='Enter'){e.preventDefault();void scan(raw);}}}/></label></div>
 <p>Handheld F9 prefix and Enter suffix, or use the camera. Scan in any order.</p>
 <button type="button" disabled={busy||!raw} onClick={()=>void scan(raw)}>Resolve scan</button> <button type="button" disabled={busy} onClick={()=>setCamera(v=>!v)}>{camera?'Stop camera':'Scan with camera'}</button> <button type="button" disabled={busy} onClick={clearLine}>Clear / new line</button>
 {camera&&<video className={styles.video} ref={video} muted playsInline aria-label="QR camera preview"/>}
 <dl className={styles.fields}>{Object.entries(draft).map(([key,value])=><div key={key}><dt>{key}</dt><dd>{value}</dd></div>)}</dl>
 <p>Scanning identifies the item. Complete the actual quantity and confirmation in Stores; scanning alone does not post stock.</p>{!scanPending&&scope&&ctx?.phase1InventoryEnabled&&draft.itemCode&&(mode==='IN'||mode==='GRN'||mode==='QC'||mode==='OUT')&&<Link href={'/stores/direct?view='+(mode==='OUT'?'issue':'invoices')+'&scope='+encodeURIComponent(scopeKey(scope))+'&item='+encodeURIComponent(draft.itemCode)+(movementQr?'&qr='+encodeURIComponent(movementQr):'')}>Continue identified item to {mode==='OUT'?'outward / assignment':'inward'}</Link>}</section>}
 {allowed&&canLabel&&<section className="panel"><h2>Registered labels</h2>
 {labelTarget&&<p>Selected label · <strong>{labelTarget}</strong></p>}<div className={styles.fields}>
 <label>Label type <select value={kind} disabled={busy} onChange={e=>{setKind(e.target.value as QrKind);clearTarget();setRaw('');}}>{QR_KINDS.map(x=><option key={x}>{x}</option>)}</select></label>
 {['ITEM','BATCH','SERIAL'].includes(kind)?<><label>Item code <input value={item} disabled={busy} onChange={e=>{setItem(e.target.value);clearTarget();setRaw('');}}/></label><label>Product version <input value={version} disabled={busy} onChange={e=>{setVersion(e.target.value);clearTarget();setRaw('');}}/></label>{kind!=='ITEM'&&<label>Batch or serial <input value={trace} disabled={busy} onChange={e=>{setTrace(e.target.value);clearTarget();setRaw('');}}/></label>}</>:<label>Canonical object ID <input value={objectId} disabled={busy} onChange={e=>{setObjectId(e.target.value);clearTarget();setRaw('');}}/></label>}
 <label>Existing verified alias (optional) <input value={alias} maxLength={128} disabled={busy} onChange={e=>{setAlias(e.target.value);clearTarget();setRaw('');}}/></label><label>Reason <input value={reason} maxLength={500} disabled={busy} onChange={e=>{setReason(e.target.value);setIdentityConfirmed(false);setRevokeConfirmed(false);}}/></label></div>
 <label><input type="checkbox" checked={identityConfirmed} disabled={busy} onChange={e=>setIdentityConfirmed(e.target.checked)}/> I confirm the selected identity and reference match the actual item or location.</label>
 <button type="button" disabled={busy||held||!identityConfirmed||reason.trim().length<8} onClick={issueLabel}>Issue registered label</button> <button type="button" disabled={busy||held||(!labelTarget||reason.trim().length<8)} onClick={reprint}>Reprint registered label</button>
 {owner&&<><label><input type="checkbox" checked={revokeConfirmed} disabled={busy} onChange={e=>setRevokeConfirmed(e.target.checked)}/> Confirm revocation of selected label</label><button type="button" disabled={busy||held||!revokeConfirmed||(!labelTarget||reason.trim().length<8)} onClick={revoke}>Revoke label</button></>}
 <LabelPrinter label={label} disabled={busy||held}/></section>}
 {allowed&&owner&&<section className="panel"><h2>Item-version photographs</h2><div className={styles.fields}><label>Item code <input disabled={busy} value={photoItem} onChange={e=>{setPhotoItem(e.target.value);setVersions([]);setPhotoVersion('');setPreview(null);setConfirmed(false);setFile(null);}}/></label><button type="button" disabled={busy||!photoItem} onClick={()=>void run(census)}>Load version and photo census</button></div>
 {versions.length>0&&<><ul>{versions.map(v=><li key={v.productVersion}>{v.productVersion} · {v.versionState} · {v.approvedPrimaryCount===1?'Approved primary':'Missing approved primary'}</li>)}</ul>
 <div className={styles.fields}><label>Exact product version <select disabled={busy} value={photoVersion} onChange={e=>{setPhotoVersion(e.target.value);setPreview(null);setConfirmed(false);setFile(null);}}>{versions.map(v=><option key={v.productVersion}>{v.productVersion}</option>)}</select></label><label>Photo role <select disabled={busy} value={angle} onChange={e=>{setAngle(e.target.value);setPreview(null);setConfirmed(false);setFile(null);}}>{['PRIMARY','FRONT','SIDE','BACK','LABEL','DETAIL'].map(x=><option key={x}>{x}</option>)}</select></label><label>Capture or select photograph <input type="file" accept="image/jpeg,image/png,image/webp" capture="environment" disabled={busy} onChange={e=>setFile(e.target.files?.[0]??null)}/></label><label>Rights evidence SHA-256 <input value={rights} maxLength={64} disabled={busy} onChange={e=>setRights(e.target.value)}/></label></div>
 <button type="button" disabled={busy||held||!file||!current} onClick={upload}>{head?'Save replacement capture':'Save new capture'}</button>
 {current?.pendingCaptures.map(c=><p key={c.captureId}>{c.photoRole} · {c.published?'Published history':'Pending capture'} · {c.captureId}<button type="button" disabled={busy} onClick={()=>view(c.captureId,false)}>Read capture</button></p>)}
 {current?.approvedPrimaryMediaId&&<button type="button" disabled={busy} onClick={()=>view(current.approvedPrimaryMediaId!,true)}>Read current approved primary</button>}
 {preview&&<figure><img className={styles.photo} src={preview.src} alt={preview.approved?'Verified current approved image':'Verified stored capture'}/><figcaption>{preview.approved?'Approved primary':'Capture evidence; not approval'}</figcaption></figure>}
 {angle==='PRIMARY'&&head&&!head.published&&preview?.id===head.captureId&&!preview.approved&&<><p>Verify the actual physical version and HFT use rights. Publication replaces the effective primary only; previous images and evidence remain.</p><div className={styles.fields}><label>Approval evidence SHA-256 <input value={approval} maxLength={64} disabled={busy} onChange={e=>setApproval(e.target.value)}/></label><label>Approval reason <input value={approvalReason} maxLength={500} disabled={busy} onChange={e=>setApprovalReason(e.target.value)}/></label></div><label><input type="checkbox" checked={confirmed} disabled={busy} onChange={e=>setConfirmed(e.target.checked)}/> I authorize this exact verified primary photo.</label><button type="button" disabled={busy||held||!confirmed} onClick={publish}>Publish approved primary</button></>}</>}</section>}
 </div></WorkspaceShell>;
}
