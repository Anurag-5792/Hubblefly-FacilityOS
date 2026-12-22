'use client';
import SummaryCards from '../../summary-cards';
import ItemFinder,{read} from './item-finder';
import {outwardExtras,checkSelection,needsOutwardDirectory} from '../../../lib/hft/stores/item-finder';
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
export default function IssueWorkspace({catalogSearch,finder,scope,items,recipients,refresh,disabled,onSearchItems,write,initialItem='',initialQr=''}:{catalogSearch:string;finder:boolean;scope:Scope;items:Item[];recipients:Recipient[];refresh:number;disabled:boolean;onSearchItems:(query:string)=>void;write:(action:string,code:string,fields:Record<string,string>)=>Promise<boolean>;initialItem?:string;initialQr?:string}){
 const [query,setQuery]=useState(initialItem.slice(0,80)),[selection,setSelection]=useState(''),[accounts,setAccounts]=useState<Balance[]>([]),[cursor,setCursor]=useState(''),[next,setNext]=useState(''),[loadedKey,setLoadedKey]=useState(''),[status,setStatus]=useState('Select an admitted item or SFG.'),[state,setState]=useState<'idle'|'loading'|'ready'|'error'>('idle'),[accountId,setAccountId]=useState(''),[employee,setEmployee]=useState(''),[purpose,setPurpose]=useState(''),[workOrder,setWorkOrder]=useState(''),[quantity,setQuantity]=useState(''),[sending,setSending]=useState(false);
 const [evidence,setEvidence]=useState(()=>newMovementDetails(initialQr)),[photoBusy,setPhotoBusy]=useState(false);
 const [byName,setByName]=useState(false),[typedName,setTypedName]=useState('');
 const recipientName=typedName.trim().replace(/\s+/gu,' ');
 const matches=recipients.filter(r=>r.name.trim().replace(/\s+/gu,' ').toLowerCase()===recipientName.toLowerCase());
 const nameReady=recipientName.length>=2&&/[\p{L}]/u.test(recipientName)&&matches.length===0;
 const lock=useRef(false),mounted=useRef(true),initialApplied=useRef(false);
 type Extras=Awaited<ReturnType<typeof outwardExtras>>;
 const [directory,setDirectory]=useState<{base:Item[];query:string;options:Extras;failed:boolean}|null>(null);
 const [verified,setVerified]=useState<{option:Extras[number];item:Item|null}|null>(null);
 const extend=needsOutwardDirectory(finder,items.length,catalogSearch);
 const loaded=extend&&directory?.base===items&&directory.query===catalogSearch?directory:null;
 const options=loaded?[...items,...loaded.options]:items;
 const extra=loaded?.options.find(x=>itemKey(x)===selection);
 useEffect(()=>{
  if(!extend)return;
  const c=new AbortController();
  outwardExtras(read,scope,catalogSearch,items,c.signal).then(options=>{
   if(!c.signal.aborted)setDirectory({base:items,query:catalogSearch,options,failed:false});
  }).catch(()=>{if(!c.signal.aborted)setDirectory({base:items,query:catalogSearch,options:[],failed:true});});
  return()=>c.abort();
 },[extend,scope,catalogSearch,items]);
 useEffect(()=>{
  setVerified(null);
  if(!extra)return;
  const c=new AbortController();
  checkSelection(read,scope,extra.match,extra.productVersion,c.signal).then(item=>{
   if(!c.signal.aborted)setVerified({option:extra,item});
  }).catch(()=>{if(!c.signal.aborted)setVerified({option:extra,item:null});});
  return()=>c.abort();
 },[extra,scope]);
 const item=extra?(verified?.option===extra?verified.item:null):items.find(x=>itemKey(x)===selection),recipient=recipients.find(x=>employeeKey(x)===employee);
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
 const valid=!photoBusy&&!!evidence.date&&!!item&&(byName?nameReady:!!recipient)&&!!source&&qty>0n&&qty<=available(source)&&(!source.serial||qty===1000000n)&&purpose.trim().length>0&&purpose.length<=240&&workOrder.length<=128;
 function search(q:string){setByName(false);setTypedName('');setQuery(q);setSelection('');setCursor('');setAccountId('');setQuantity('');clearEvidence();onSearchItems(q.trim().slice(0,80));}
 async function submit(){
  if(blocked||lock.current||!valid||!source||(!byName&&!recipient)||!item)return;
  lock.current=true;setSending(true);
  try{
   const destination:Record<string,string>={};
   if(byName)destination.recipientName=recipientName;
   else if(recipient){destination.employeeId=recipient.code;destination.recipientHomeEntity=recipient.homeEntity;}
   const ok=await write('ISSUE',item.code,{sourceAccountId:source.accountId,expectedVersion:source.accountVersion,uom:source.uom,quantity,...destination,purpose:purpose.trim(),workOrderId:workOrder.trim(),movementDetails:JSON.stringify({...evidence,reference:evidence.reference||workOrder.trim()})});
   if(ok&&mounted.current){setByName(false);setTypedName('');setQuantity('');setAccountId('');setPurpose('');setWorkOrder('');setEmployee('');setEvidence(newMovementDetails());}
  }finally{lock.current=false;if(mounted.current)setSending(false);}
 }
 return <section className="panel">
 {!current&&<SummaryCards label="Outward preparation" cards={[
  {label:'Warehouse',value:scope.warehouseId,note:scope.siteId},
  {label:'Items in selection',value:options.length,note:'Active versions'},
  {label:'Listed recipients',value:recipients.length,note:'New recipients can be entered by name'},
  {label:'Stock check',value:state==='error'?'Unavailable':state==='loading'?'Checking…':'Select item',critical:state==='error'}
 ]}/>}
 {current&&<SummaryCards label="Selected item stock page" cards={[
  {label:'Issueable on page',value:formatQuantity(accounts.reduce((total,a)=>total+available(a),0n))+' '+(item?.uom??''),note:item?.code},
  {label:'Selected source',value:source?formatQuantity(available(source))+' '+source.uom:'—',note:source?.locationId??'Choose an available position'},
  {label:'Stock accounts on page' ,value:accounts.length,note:next?'More matching accounts available':'Current selected identity'},
  {label:'Locations on page',value:new Set(accounts.map(a=>a.locationId)).size},
  {label:'Serial identities on page',value:new Set(accounts.filter(a=>a.serial).map(a=>a.serial)).size}
 ]}/>}
 <h2>Issue Material / SFG</h2>
 <p>Posting deducts available stock immediately and records who received it.</p>
 <form className={s.form+' '+s.searchRow} onSubmit={e=>{e.preventDefault();search(query);}}><label>Find item or SFG<input maxLength={80} value={query} disabled={blocked} onChange={e=>setQuery(e.target.value)} placeholder={finder?'Code, description, make or rating':'Item code or description'}/></label><button type="submit" disabled={blocked}>Find item / SFG</button><button type="button" disabled={blocked} onClick={()=>search('SFG-')}>Show SFGs</button>{catalogSearch&&<button type="button" disabled={blocked} onClick={()=>search('')}>Clear item filter</button>}</form>
 {extend&&!loaded&&<p role="status">Loading more item versions…</p>}
 {items.length===100&&(!finder||loaded?.failed)&&<p role="alert">Only the first 100 matches could be loaded. Search by code or description.</p>}
 {items.length<100&&loaded?.failed&&<p role="alert">Additional catalogue matches unavailable. Search by exact code or retry.</p>}
 {loaded&&!loaded.failed&&<p role="status">{options.length} active item versions loaded.</p>}
 {extra&&verified?.option!==extra&&<p role="status">Checking selected version…</p>}
 {extra&&verified?.option===extra&&!verified.item&&<p role="alert">Could not verify this version. Search again by exact code.</p>}
 {finder&&<ItemFinder allowBrowse scope={scope} initial={query} disabled={blocked||photoBusy} choose={i=>{
  initialApplied.current=true;search(i.code);setEmployee('');setPurpose('');setWorkOrder('');setSelection(itemKey(i));
 }}/>}
 <form className={s.form} onSubmit={e=>{e.preventDefault();void submit();}}>
 <label>Item / active version<select required disabled={blocked} value={selection} onChange={e=>{const next=options.find(i=>itemKey(i)===e.target.value);clearEvidence(!!next&&next.code===item?.code);setByName(false);setTypedName('');setSelection(e.target.value);setCursor('');setAccountId('');setQuantity('');setEmployee('');}}><option value="">Select item or SFG</option>{options.map(i=><option key={itemKey(i)} value={itemKey(i)}>{i.description||'Name not recorded'} — {i.code} / {i.productVersion}</option>)}</select></label>
 {item&&<p className={s.itemName}>Selected item: {item.description||'Name not recorded'} · {item.code} / {item.productVersion} · {item.uom}</p>}
 <div role="status" className={s.notice} aria-busy={state==='loading'}>{status}</div>
 <label>Available stock source<select required disabled={blocked||!current||!accounts.length} value={accountId} onChange={e=>{const a=accounts.find(x=>x.accountId===e.target.value);clearEvidence(true);setAccountId(e.target.value);setQuantity(a?.serial?'1':'');}}><option value="">Select storage position / batch / serial</option>{(current?accounts:[]).map(a=><option key={a.accountId} value={a.accountId}>{a.locationId} · {a.batch||'No batch'} · {a.serial||'No serial'} · Available {formatQuantity(available(a))} {a.uom}</option>)}</select></label>
 {next&&current&&<button type="button" disabled={blocked} onClick={()=>{setCursor(next);setAccountId('');}}>Next stock source page</button>}{cursor&&<button type="button" disabled={blocked} onClick={()=>{setCursor('');setAccountId('');}}>First stock source page</button>}
 {source&&<p>Selected source: {source.locationId} · {source.batch||'No batch'} · {source.serial||'No serial'} · Available {formatQuantity(available(source))} {source.uom}</p>}
 <div className={s.actions}>
  <button type="button" aria-pressed={!byName} disabled={blocked||photoBusy} onClick={()=>{setByName(false);setTypedName('');}}>Existing recipient</button>
  <button type="button" aria-pressed={byName} disabled={blocked||photoBusy} onClick={()=>{setByName(true);setEmployee('');setEvidence(old=>({...old,photoBase64:''}));}}>Issue by name</button>
 </div>
 {byName?<fieldset>
  <legend>New recipient</legend>
  <label>Full name<input required autoComplete="off" maxLength={100} value={typedName} disabled={blocked} onChange={e=>setTypedName(e.target.value)}/></label>
  {matches.length>0?<div role="status">Already listed. Choose the correct recipient.
   {matches.map(r=><button key={employeeKey(r)} type="button" disabled={blocked||photoBusy} onClick={()=>{setEmployee(employeeKey(r));setTypedName('');setByName(false);}}>{r.name} · {r.homeEntity} · {r.code}</button>)}
  </div>:<p>Employee code optional. A new name creates a custody record without login access.</p>}
 </fieldset>:<EmployeeRecipientPicker scope={scope} recipients={recipients} value={employee} onChange={v=>{if(v!==employee)setEvidence(old=>({...old,photoBase64:''}));setEmployee(v);}} disabled={blocked}/>}
 <label>Quantity {item?'('+item.uom+')':''}<input required inputMode="decimal" value={quantity} readOnly={!!source?.serial} disabled={blocked||!source} onChange={e=>setQuantity(e.target.value)}/></label>
 {source?.serial&&<p>Serialized issue: one registered unit. The existing batch association is retained.</p>}
 <label>Purpose<input required maxLength={240} disabled={blocked} value={purpose} onChange={e=>setPurpose(e.target.value)}/></label>
 <label>Work order (optional)<input maxLength={128} disabled={blocked} value={workOrder} onChange={e=>setWorkOrder(e.target.value)}/></label>
 <MovementEvidenceFields key={selection+':'+accountId+':'+employee} value={evidence} onChange={setEvidence} disabled={blocked} onBusy={setPhotoBusy}/>
 {!byName&&!recipients.length&&<p>Choose Issue by name to enter a recipient.</p>}
 <div className={s.actions}><button className={s.primary} type="submit" disabled={blocked||!valid}>{sending?'Saving issue…':'Post material issue'}</button></div>
 </form></section>;
}
