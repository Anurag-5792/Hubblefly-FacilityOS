'use client';
import {useState,useRef,useEffect} from 'react';
import s from '../../administration.module.css';
import SupplierContactFields from '../../masters/direct/supplier-contact-fields';
import {emptySupplierContact,parseSupplierContact,sameSupplierContact} from '../../../lib/hft/masters/supplier-contact';
type Scope={legalEntityId:string;siteId:string;warehouseId:string};
type Pending={hostEntity:string;hostSite:string;hostWarehouse:string;requestId:string;code:string};
type Supplier={code:string;name:string};
const storage='hf147.supplier.pending';
export default function InlineSupplier({scope,disabled,onCreated}:{scope:Scope;disabled:boolean;onCreated:(supplier:Supplier)=>void}){
 const [open,setOpen]=useState(false),[code,setCode]=useState(''),[name,setName]=useState(''),[pending,setPending]=useState<Pending|null>(null),[busy,setBusy]=useState(false),[message,setMessage]=useState(''),[storageError,setStorageError]=useState(false);
 const [contact,setContact]=useState({...emptySupplierContact});
 const lock=useRef(false);
 const {legalEntityId,siteId,warehouseId}=scope;
 useEffect(()=>{try{const raw=sessionStorage.getItem(storage);if(raw){const p=JSON.parse(raw) as Pending;if(typeof p.requestId!=='string'||typeof p.code!=='string'||typeof p.hostEntity!=='string'||typeof p.hostSite!=='string'||typeof p.hostWarehouse!=='string')throw Error('Invalid original reference');setPending(p);setOpen(true);}}catch{setStorageError(true);setMessage('Original supplier submission storage is unavailable. Resolve before creating another supplier.');}},[]);
 const matches=!!pending&&pending.hostEntity===legalEntityId&&pending.hostSite===siteId&&pending.hostWarehouse===warehouseId;
 async function send(reconcile:boolean){
  if(lock.current||disabled||storageError||reconcile&&!matches||!reconcile&&pending)return;
  lock.current=true;setBusy(true);setMessage('');
  const p:Pending=reconcile?pending!:{hostEntity:legalEntityId,hostSite:siteId,hostWarehouse:warehouseId,requestId:crypto.randomUUID(),code:code.trim()};
  if(!reconcile){try{parseSupplierContact(contact);}catch{setMessage('Check the mobile, email, address and GST number.');lock.current=false;setBusy(false);return;}}
  try{
   if(!reconcile){if(!/^[A-Za-z0-9][A-Za-z0-9._:-]{1,127}$/.test(p.code)||!name.trim()){setMessage('Enter a valid supplier code and actual legal name.');return;}if(sessionStorage.getItem(storage)){setMessage('An earlier supplier operation needs confirmation. Reload the page.');return;}sessionStorage.setItem(storage,JSON.stringify(p));setPending(p);}
   const {code:recordCode,...original}=p;
   const command=reconcile?{...original,action:'RECONCILE'}:{...original,kind:'SUPPLIER',action:'CREATE',code:recordCode,expectedVersion:'0',legalName:name.trim(),supplierContact:JSON.stringify(parseSupplierContact(contact))};
   const response=await fetch('/api/hft/phase1-direct',{method:'POST',credentials:'same-origin',cache:'no-store',headers:{'Content-Type':'application/json'},body:JSON.stringify(command)});
   const v=await response.json();
   if(!response.ok){if(!reconcile&&([400,401,403,415,422].includes(response.status)||v.code==='HF132_REVISION_OR_DUPLICATE')){sessionStorage.removeItem(storage);setPending(null);setMessage(['HF132_REVISION_OR_DUPLICATE','HF158_SUPPLIER_DUPLICATE'].includes(v.code)?'Supplier already exists or changed. Select the existing supplier; do not duplicate it.':v.code==='HF158_CONTACT_DENIED'?'Supplier contact values are invalid. Check phone, email and GST number.':'Supplier not saved. Check permissions and source values.');return;}throw Error('Supplier save not confirmed. Confirm the original result; do not submit again.');}
   if(v.state!=='COMMITTED'||v.kind!=='SUPPLIER'||v.action!=='CREATE'||v.requestId!==p.requestId||v.code!==recordCode||v.after?.supplier_id!==recordCode||v.after?.legal_entity_id!==legalEntityId||v.after?.active!==true||typeof v.after?.legal_name!=='string'||(!reconcile&&v.durable!==true))throw Error('Original supplier result not confirmed. Do not repeat this submission.');
   if(!reconcile&&(!sameSupplierContact(v.after?.contact,contact)||v.after.legal_name!==name.trim()))throw Error('Supplier contact readback does not match. Confirm the original result before retrying.');
   sessionStorage.removeItem(storage);setPending(null);onCreated({code:recordCode,name:v.after.legal_name});setCode('');setName('');setContact({...emptySupplierContact});setOpen(false);setMessage('Supplier saved and selected.');
  }catch(e){setMessage(e instanceof Error?e.message:'Supplier save not confirmed.');}finally{lock.current=false;setBusy(false);}
 }
 return <section className={s.workbookPanel}>
  {!open&&!pending&&<button type="button" disabled={disabled||storageError} onClick={()=>setOpen(true)}>+ Add new supplier</button>}
  {open&&!pending&&<form className={s.form} onSubmit={e=>{e.preventDefault();void send(false);}}><h3>New supplier</h3><label>Supplier code<input required maxLength={128} value={code} onChange={e=>setCode(e.target.value)} disabled={busy||disabled}/></label><label>Supplier name<input required maxLength={500} value={name} onChange={e=>setName(e.target.value)} disabled={busy||disabled}/></label><SupplierContactFields value={contact} onChange={setContact} disabled={busy||disabled}/><div className={s.actions}><button className={s.primary} disabled={busy||disabled||storageError}>Save supplier and select</button><button type="button" disabled={busy} onClick={()=>setOpen(false)}>Cancel</button></div></form>}
  {pending&&<div className={s.notice}><p>Original supplier save: {pending.code}. {matches?'Confirm the original result before submitting another supplier.':'Return to the original company/site/warehouse to confirm.'}</p><button type="button" disabled={busy||disabled||!matches} onClick={()=>void send(true)}>Confirm original supplier save</button></div>}
  {message&&<p role="status" aria-live="polite">{message}</p>}
 </section>;
}
