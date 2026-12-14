'use client';
import {useEffect,useRef,useState,type Dispatch,type SetStateAction} from 'react';
import s from '../../administration.module.css';
export type MovementDetails={date:string;reference:string;remarks:string;qrCode:string;photoBase64:string};
export const newMovementDetails=(qrCode=''):MovementDetails=>({date:new Date(Date.now()+330*60000).toISOString().slice(0,10),reference:'',remarks:'',qrCode,photoBase64:''});
async function jpeg(file:File){
 if(!['image/jpeg','image/png','image/webp'].includes(file.type)||file.size<1||file.size>15000000)throw Error('Choose a JPEG, PNG or WebP photograph under 15 MB.');
 const img=await createImageBitmap(file);
 try{if(img.width<32||img.height<32||img.width>12000||img.height>12000)throw Error('Unsupported photograph dimensions.');const scale=Math.min(1,800/Math.max(img.width,img.height)),canvas=document.createElement('canvas');canvas.width=Math.max(1,Math.round(img.width*scale));canvas.height=Math.max(1,Math.round(img.height*scale));const c=canvas.getContext('2d');if(!c)throw Error('Photo conversion unavailable.');c.fillStyle='#fff';c.fillRect(0,0,canvas.width,canvas.height);c.drawImage(img,0,0,canvas.width,canvas.height);
  for(const quality of [0.8,0.6,0.4,0.25]){const encoded=canvas.toDataURL('image/jpeg',quality).split(',')[1];if(encoded&&encoded.length<=180000)return encoded;}throw Error('Photograph remains too large. Choose a smaller image.');
 }finally{img.close();}
}
export default function MovementEvidenceFields({value,onChange,disabled,onBusy}:{value:MovementDetails;onChange:Dispatch<SetStateAction<MovementDetails>>;disabled:boolean;onBusy:(busy:boolean)=>void}){
 const [processing,setProcessing]=useState(false),[error,setError]=useState('');const epoch=useRef(0);
 useEffect(()=>()=>{epoch.current++;},[]);
 async function upload(file:File|null){const n=++epoch.current;setError('');onChange(v=>({...v,photoBase64:''}));if(!file){setProcessing(false);onBusy(false);return;}setProcessing(true);onBusy(true);try{const photoBase64=await jpeg(file);if(n===epoch.current)onChange(v=>({...v,photoBase64}));}catch(e){if(n===epoch.current)setError(e instanceof Error?e.message:'Photo could not be processed.');}finally{if(n===epoch.current){setProcessing(false);onBusy(false);}}}
 return <fieldset className={s.workbookPanel}><legend>Transaction details and evidence</legend>
 <label>Actual movement date<input type="date" required value={value.date} disabled={disabled} onChange={e=>onChange(v=>({...v,date:e.target.value}))}/></label>
 <label>Reference / document number (optional)<input maxLength={128} value={value.reference} disabled={disabled} onChange={e=>onChange(v=>({...v,reference:e.target.value}))}/></label>
 <label>Remarks<textarea maxLength={500} rows={2} value={value.remarks} disabled={disabled} onChange={e=>onChange(v=>({...v,remarks:e.target.value.replace(/[\r\n]+/g,' ')}))}/></label>
 <label>Registered item QR code (optional)<input maxLength={42} value={value.qrCode} disabled={disabled} placeholder="Leave blank for manual entry" onChange={e=>onChange(v=>({...v,qrCode:e.target.value.trim()}))}/></label>
 <p>{value.qrCode?'The registered QR and exact stock identity will be checked when posting.':'Manual entry — no QR needed.'}</p>
 <label>Transaction photograph (optional)<input type="file" accept="image/jpeg,image/png,image/webp" disabled={disabled||processing} onChange={e=>void upload(e.target.files?.[0]??null)}/></label>
 {processing&&<p role="status">Preparing the photograph…</p>}{error&&<p role="alert">{error}</p>}{value.photoBase64&&<div><p>Photograph ready to attach to the transaction.</p><button type="button" disabled={disabled||processing} onClick={()=>{epoch.current++;onChange(v=>({...v,photoBase64:''}));}}>Remove photo</button></div>}
 </fieldset>;
}
