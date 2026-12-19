'use client';
import {useState} from 'react';
import {createPortal} from 'react-dom';
import type {DispatchDocument} from '../../../lib/hft/stores/dispatch-document';
import {humanQty,type PostedLine} from '../../../lib/hft/stores/completion';
import {matchesShipment} from '../../../lib/hft/stores/operations-review';
import css from './dispatch-print.module.css';

type Receipt={document:DispatchDocument;state:string;revision:number;stockChanged:boolean;releasedAt?:string;releaseId?:string;picks?:PostedLine[]};
export function DispatchPrint({receipt:r,code,warehouse}:{receipt:Receipt;code:string;warehouse:string}){
 const [open,setOpen]=useState(false),d=r.document;
 if(!r.releaseId||!r.releasedAt||!r.stockChanged||r.state!=='DISPATCHED'||!r.picks||!matchesShipment(d.lines,r.picks)){
  return <small>Refresh to verify posted lines before printing.</small>;
 }
 return <>
  <button type="button" onClick={()=>setOpen(true)}>Print handover</button>
  {open&&createPortal(<dialog ref={el=>{if(el&&!el.open)el.showModal();}} onCancel={()=>setOpen(false)} aria-label="Dispatch handover" className={css.page}>
   <nav><button type="button" onClick={()=>setOpen(false)}>Close</button><button type="button" onClick={()=>window.print()}>Print / Save PDF</button></nav>
   <h1>Dispatch handover</h1>
   <p><b>HFT-OS · {warehouse}</b> · {code} · Revision {r.revision}</p>
   <h2>{d.documentType} · {d.documentNumber} · {d.documentDate}</h2>
   <div className={css.pair}>
    <section><b>From</b><p>{d.consignorName}<br/>{d.consignorAddress}<br/>{d.consignorGstin}</p></section>
    <section><b>Deliver to</b><p>{d.consigneeName}<br/>{d.consigneeAddress}<br/>{d.consigneeGstin}</p></section>
   </div>
   <p><b>Movement</b> { [d.movementReason,d.movementReference,d.placeOfSupply].filter(Boolean).join(' · ') }</p>
   <p><b>Transport</b> { [d.transportMode,d.transporterName,d.transporterId,d.vehicleNo,d.transportDocumentNo,d.transportDocumentDate].filter(Boolean).join(' · ') }</p>
   <p><b>E-way bill reference</b> {d.ewayBillNo?[d.ewayBillNo,d.ewayBillDate,d.ewayBillValidUntil].filter(Boolean).join(' · ')+' (unverified)':'None recorded'}</p>
   <table><thead><tr>{['Line','Item / version','Bin','Batch / serial','Sent','Movement reference'].map(x=><th key={x}>{x}</th>)}</tr></thead>
    <tbody>{r.picks.map(p=><tr key={p.requestId}><td>{p.line}</td><td>{p.name}<br/>{p.code} / {p.productVersion}</td><td>{p.locationId}</td><td>{p.batch||'—'} / {p.serial||'—'}</td><td>{humanQty(p.quantityMicro)} {p.uom}</td><td>{p.requestId}</td></tr>)}</tbody>
   </table>
   {d.remarks&&<p>{d.remarks}</p>}
   <p>Stock release {r.releaseId} · {new Date(r.releasedAt).toLocaleString('en-IN',{timeZone:'Asia/Kolkata'})} IST</p>
   <footer><p>Internal record. Attach the original invoice or challan and any required transport documents.</p><div className={css.pair}><section>Released by · name and signature</section><section>Received by · name, signature and date</section></div></footer>
  </dialog>,document.body)}
 </>;
}
