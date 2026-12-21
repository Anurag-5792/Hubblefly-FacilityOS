'use client';
import SummaryCards from '../../summary-cards';
import ItemFinder from './item-finder';
import {useEffect,useRef,useState} from 'react';
import {formatQuantity,parseQuantity} from '../../../lib/hft/domain/quantity';
import s from '../../administration.module.css';
import EmployeeRecipientPicker from './employee-recipient-picker';
import MovementEvidenceFields,{newMovementDetails} from './movement-evidence-fields';
type Scope={legalEntityId:string;siteId:string;warehouseId:string};
type Item={code:string;description:string|null;productVersion:string;uom:string;tracking:string};
type Recipient={code:string;name:string;homeEntity:string};
type Balance={accountId:string;code:string;productVersion:string;uom:string;locationId:string;batch:string;serial:string;bucket:string;condition:string;custodianEmployeeId:string;quantityMicro:string;reservedMicro:string;accountVersion:string;serialState:string|null;serialWarehouseId:string|null;serialBatchNo?:string|null};
const itemKey=(x:Item)=>JSON.stringify([x.code,x.productVersion]);
const employeeKey=(x:Recipient)=>JSON.stringify([x.homeEntity,x.code]);
const available=(a:Balance)=>{try{const n=BigInt(a.quantityMicro)-BigInt(a.reservedMicro);return n>0n?n:0n;}catch{return 0n;}};
const eligible=(a:Balance,i:Item,w:string)=>a.code===i.code&&a.productVersion===i.productVersion&&a.uom===i.uom&&a.bucket==='AVAILABLE'&&a.condition==='GOOD'&&a.custodianEmployeeId===''&&available(a)>0n&&(!a.serial||a.serialState==='AVAILABLE'&&a.serialWarehouseId===w&&(i.tracking!=='BATCH_SERIAL'||a.serialBatchNo===a.batch));
export default function IssueWorkspace({finder,scope,items,recipients,refresh,disabled,onSearchItems,write,initialItem='',initialQr=''}:{finder:boolean;scope:Scope;items:Item[];recipients:Recipient[];refresh:number;disabled:boolean;onSearchItems:(query:string)=>void;write:(action:string,code:string,fields:Record<string,string>)=>Promise<boolean>;initialItem?:string;initialQr?:string}){
 const [query,setQuery]=useState(initialItem.slice(0,80)),[selection,setSelection]=useState(''),[accounts,setAccounts]=useState<Balance[]>([]),[cursor,setCursor]=useState(''),[next,setNext]=useState(''),[loadedKey,setLoadedKey]=useState(''),[status,setStatus]=useState('Select an admitted item or SFG.'),[state,setState]=useState<'idle'|'loading'|'ready'|'error'>('idle'),[accountId,setAccountId]=useState(''),[employee,setEmployee]=useState(''),[purpose,setPurpose]=useState(''),[workOrder,setWorkOrder]=useState(''),[quantity,setQuantity]=useState(''),[sending,setSending]=useState(false);
 const [evidence,setEvidence]=useState(()=>newMovementDetails(initialQr)),[photoBusy,setPhotoBusy]=useState(false);
 const [pendingName,setPendingName]=useState("");
 const lock=useRef(false),mounted=useRef(true),initialApplied=useRef(false);
 const item=items.find(x=>itemKey(x)===selection),recipient=recipients.find(x=>employeeKey(x)===employee);
 const {legalEntityId:hostEntity,siteId:hostSite,warehouseId:hostWarehouse}=scope;
 const code=item?.code??'',version=item?.productVersion??'',uom=item?.uom??'',tracking=item?.tracking??'';
 const key=JSON.stringify([hostEntity,hostSite,hostWarehouse,code,version,uom,tracking,cursor,refresh]);
 const current=loadedKey===key&&state==='ready';
 const source=current?accounts.find(a=>a.accountId===accountId):undefined;
 const blocked=disabled||sending;
 function clearEvidence(keepQr=false){setEvidence(newMovementDetails(keepQr?evidence.qrCode:''));setPhotoBusy(false);}
 useEffect(()=>{mounted.current=true;return()=>{mounted.current=false;};},[]);
 useEffect(()=>{if(initialApplied.current||!initialItem)return;const matches=items.filter(x=>x.code===initialItem);if(matches.length===1){initialApplied.current=true;setSelection(itemKey(matches[0]));}},[initialItem,items]);
 useEffect(()=>{
  const c=new AbortController();setAccounts([]);setAccountId('');setNext('');setLoadedKey('');setQuantity('');
  if(!code){setState('idle');setStatus('Select an admitted item or SFG.');return()=>c.abort();}
  setState('loading');setStatus('Checking available stock in the selected warehouse…');
  fetch('/api/hft/phase1-inventory',{method:'POST',credentials:'same-origin',cache:'no-store',headers:{'Content-Type':'application/json'},body:JSON.stringify({action:'BALANCES',hostEntity,hostSite,hostWarehouse,query:code.slice(0,80),locationId:'',after:cursor}),signal:c.signal}).then(async r=>{
   const v=await r.json();if(c.signal.aborted)return;if(!r.ok||v.state!=='BALANCES_VERIFIED'||!Array.isArray(v.rows)||v.rows.length>101)throw Error('Available stock could not be verified.');
   const raw=v.rows.slice(0,100) as Balance[];
   const matching=raw.filter(a=>eligible(a,{code,productVersion:version,uom,tracking,description:null},hostWarehouse));
   setAccounts(matching);setNext(v.rows.length>100?raw.at(-1)?.accountId??'':'');setLoadedKey(key);setState('ready');setStatus(matching.length?'Select an actual available stock position, batch or serial.':v.rows.length>100?'No issueable stock on this page. Check the next source page.':'No issueable stock in this result. This account can only issue posted, available stock. A reviewed count or held position cannot be issued.');
  }).catch(e=>{if(!c.signal.aborted){setState('error');setStatus(e instanceof Error?e.message:'Stock source unavailable.');}});return()=>c.abort();
 },[hostEntity,hostSite,hostWarehouse,code,version,uom,tracking,cursor,refresh,key]);
 let qty=0n;try{qty=parseQuantity(quantity);}catch{/* incomplete input */}
 const valid=!photoBusy&&!!evidence.date&&!!item&&!!recipient&&!!source&&qty>0n&&qty<=available(source)&&(!source.serial||qty===1000000n)&&purpose.trim().length>0&&purpose.length<=240&&workOrder.length<=128;
 function savePendingSlip(){
  if(blocked||recipient||!pendingName.trim()||!source||!item||!evidence.date||!purpose.trim()||photoBusy||qty<=0n||qty>available(source)||(source.serial&&qty!==1000000n))return;
  const slip={
   state:'PENDING EMPLOYEE MATCH — NO STOCK POSTED OR RESERVED',
   warehouse:hostWarehouse,site:hostSite,entity:hostEntity,
   movementDate:evidence.date,reference:evidence.reference,remarks:evidence.remarks,
   recipientName:pendingName.trim(),purpose:purpose.trim(),workOrder,
   itemCode:item.code,description:item.description,version:item.productVersion,
   location:source.locationId,batch:source.batch,serial:source.serial,quantity,uom:item.uom
  };
  const url=URL.createObjectURL(new Blob([JSON.stringify(slip,null,2)],{type:'application/json'}));
  const link=document.createElement('a');
  link.href=url;link.download='pending-issue-'+evidence.date+'.json';
  link.click();window.setTimeout(()=>URL.revokeObjectURL(url),30000);
 }
 function search(q:string){setPendingName('');setQuery(q);setSelection('');setCursor('');setAccountId('');setQuantity('');clearEvidence();onSearchItems(q.trim().slice(0,80));}
 async function submit(){
  if(blocked||lock.current||!valid||!source||!recipient||!item)return;
  lock.current=true;setSending(true);
  try{
   const ok=await write('ISSUE',item.code,{sourceAccountId:source.accountId,expectedVersion:source.accountVersion,uom:source.uom,quantity,employeeId:recipient.code,recipientHomeEntity:recipient.homeEntity,purpose:purpose.trim(),workOrderId:workOrder.trim(),movementDetails:JSON.stringify({...evidence,reference:evidence.reference||workOrder.trim()})});
   if(ok&&mounted.current){setQuantity('');setAccountId('');setPurpose('');setWorkOrder('');setEmployee('');setEvidence(newMovementDetails());}
  }finally{lock.current=false;if(mounted.current)setSending(false);}
 }
 return <section className="panel">
 {state==='ready'&&<SummaryCards label="Selected item stock page" cards={[
  {label:'Stock accounts on page',value:accounts.length,note:next?'More matching accounts available':'Current selected identity'},
  {label:'Locations on page',value:new Set(accounts.map(a=>a.locationId)).size},
  {label:'Serial identities on page',value:new Set(accounts.filter(a=>a.serial).map(a=>a.serial)).size}
 ]}/>}
 <h2>Issue Material / SFG</h2>
 <p>Item Assignment: issue actual available material to an authorized employee. SFGs use their own admitted item/version, batch and serial identity. An issue transfers stock to employee custody; it is not a production-consumption or external-dispatch posting.</p>
 <form className={s.form+' '+s.searchRow} onSubmit={e=>{e.preventDefault();search(query);}}><label>Find item or SFG<input maxLength={80} value={query} disabled={blocked} onChange={e=>setQuery(e.target.value)} placeholder="Item code or description"/></label><button type="submit" disabled={blocked}>Find item / SFG</button><button type="button" disabled={blocked} onClick={()=>search('SFG-')}>Show SFGs</button></form>
 {finder&&<ItemFinder scope={scope} initial={query} disabled={blocked||photoBusy} choose={i=>{
  initialApplied.current=true;search(i.code);setEmployee('');setPurpose('');setWorkOrder('');setSelection(itemKey(i));
 }}/>}
 <form className={s.form} onSubmit={e=>{e.preventDefault();void submit();}}>
 <label>Item / active version<select required disabled={blocked} value={selection} onChange={e=>{const next=items.find(i=>itemKey(i)===e.target.value);setPendingName("");clearEvidence(!!next&&next.code===item?.code);setSelection(e.target.value);setCursor('');setAccountId('');setQuantity('');setEmployee('');}}><option value="">Select item or SFG</option>{items.map(i=><option key={itemKey(i)} value={itemKey(i)}>{i.description||'Name not recorded'} — {i.code} / {i.productVersion}</option>)}</select></label>
 {item&&<p className={s.itemName}>Selected item: {item.description||'Name not recorded'} · {item.code} / {item.productVersion} · {item.uom}</p>}
 <div role="status" className={s.notice} aria-busy={state==='loading'}>{status}</div>
 <label>Available stock source<select required disabled={blocked||!current||!accounts.length} value={accountId} onChange={e=>{const a=accounts.find(x=>x.accountId===e.target.value);setPendingName("");clearEvidence(true);setAccountId(e.target.value);setQuantity(a?.serial?'1':'');}}><option value="">Select storage position / batch / serial</option>{(current?accounts:[]).map(a=><option key={a.accountId} value={a.accountId}>{a.locationId} · {a.batch||'No batch'} · {a.serial||'No serial'} · Available {formatQuantity(available(a))} {a.uom}</option>)}</select></label>
 {next&&current&&<button type="button" disabled={blocked} onClick={()=>{setCursor(next);setAccountId('');}}>Next stock source page</button>}{cursor&&<button type="button" disabled={blocked} onClick={()=>{setCursor('');setAccountId('');}}>First stock source page</button>}
 {source&&<p>Selected source: {source.locationId} · {source.batch||'No batch'} · {source.serial||'No serial'} · Available {formatQuantity(available(source))} {source.uom}</p>}
 <EmployeeRecipientPicker scope={scope} recipients={recipients} value={employee} onChange={v=>{if(v!==employee){setEvidence(old=>({...old,photoBase64:""}));setPendingName("");}setEmployee(v);}} disabled={blocked}/>
 <label>Quantity {item?'('+item.uom+')':''}<input required inputMode="decimal" value={quantity} readOnly={!!source?.serial} disabled={blocked||!source} onChange={e=>setQuantity(e.target.value)}/></label>
 {source?.serial&&<p>Serialized issue: one registered unit. The existing batch association is retained.</p>}
 <label>Purpose<input required maxLength={240} disabled={blocked} value={purpose} onChange={e=>setPurpose(e.target.value)}/></label>
 <label>Work order (optional)<input maxLength={128} disabled={blocked} value={workOrder} onChange={e=>setWorkOrder(e.target.value)}/></label>
 <MovementEvidenceFields key={selection+':'+accountId+':'+employee} value={evidence} onChange={setEvidence} disabled={blocked} onBusy={setPhotoBusy}/>
 {!recipient&&<details>
  <summary>Employee missing? Save a pending issue slip</summary>
  <p>Enter the movement details above. This file stays on this device and excludes photos and QR scans. Stock stays unchanged. Once the employee is registered, check the issue history, select the recipient and post once.</p>
  <label>Recipient name for pending slip<input maxLength={120} autoComplete="off" value={pendingName} disabled={blocked} onChange={e=>setPendingName(e.target.value)}/></label>
  <button type="button" disabled={blocked||!pendingName.trim()||!source||!item||!evidence.date||!purpose.trim()||photoBusy||qty<=0n||qty>available(source)||(!!source.serial&&qty!==1000000n)} onClick={savePendingSlip}>Download pending slip (JSON)</button>
 </details>}
 <div className={s.actions}><button className={s.primary} type="submit" disabled={blocked||!valid}>{sending?'Saving issue…':'Post material issue'}</button></div>
 </form></section>;
}
