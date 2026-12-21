'use client';
import {linkedReference,type LinkedWay} from '../../../lib/hft/stores/eway';
import {useState} from 'react';
import {createPortal} from 'react-dom';
import {freightPaise,money,valueLine,verifiedChallan} from '../../../lib/hft/stores/challan';
import type {DispatchDocument,DispatchLine} from '../../../lib/hft/stores/dispatch-document';
import {humanQty,type PostedLine} from '../../../lib/hft/stores/completion';
import css from './challan.module.css';

export function TaxInputs({line,disabled,change}:{line:DispatchLine;disabled:boolean;change:(s:string)=>void}){
 const [kind,rate,cess]=line.taxDetails.split(':');
 const split=kind!=='IGST';
 return <>
  <label>Tax treatment<select value={kind} disabled={disabled} onChange={e=>change([e.target.value,'',cess].join(':'))}>
   <option value="IGST">IGST</option><option value="SGST">CGST + SGST</option><option value="UTGST">CGST + UTGST</option>
  </select></label>
  <label>{split?'Rate for each half (%)':'IGST rate (%)'}<input inputMode="decimal" disabled={disabled} maxLength={7} required value={rate} onChange={e=>change([kind,e.target.value,cess].join(':'))}/></label>
  <label>Cess (%)<input inputMode="decimal" disabled={disabled} maxLength={7} required value={cess} onChange={e=>change([kind,rate,e.target.value].join(':'))}/></label>
 </>;
}
function Totals({doc}:{doc:DispatchDocument}){
 let base=0n,tax=0n,freight=0n;
 try{
  freight=freightPaise(doc);
  for(const l of doc.lines){const v=valueLine(l,doc.documentType==='TAX_INVOICE');base+=v.base;tax+=v.tax;}
 }catch{return <p>Enter the full taxable value for each line and any applicable tax rates to see totals.</p>;}
 return <div className={css.total}>
  <span>Taxable value <b>₹{money(base)}</b></span><span>Tax <b>₹{money(tax)}</b></span>{freight>0n&&<span>Freight <b>₹{money(freight)}</b></span>}<strong>Total ₹{money(base+tax+freight)}</strong>
 </div>;
}
function Goods({doc,picks}:{doc:DispatchDocument;picks?:PostedLine[]}){
 return <>
 <table className={css.goods}><thead><tr><th>#</th><th>Description and identity</th><th>HSN</th><th>Qty / unit</th><th>Value (₹)</th><th>Tax rate / amount (₹)</th></tr></thead>
 <tbody>{doc.lines.map((line,i)=>{
  const v=valueLine(line,doc.documentType==='TAX_INVOICE');
  const lots=picks?.filter(p=>p.line===i+1);
  return <tr key={i}><td>{i+1}</td>
   <td><b>{('itemName' in line&&String(line.itemName))||lots?.[0]?.name||line.itemCode}</b>
   <div>{line.itemCode} · {line.productVersion}</div>
   {lots?lots.map(p=>(p.batch||p.serial)&&<div key={p.requestId}>{[p.batch&&'Batch '+p.batch,p.serial&&'S/N '+p.serial,humanQty(p.quantityMicro)+' '+p.uom].filter(Boolean).join(' · ')}</div>):[line.batch,line.serial].filter(Boolean).join(' · ')}</td>
   <td>{line.hsn}</td><td>{line.quantity} {line.uom}</td><td>{money(v.base)}</td>
   <td>{v.taxes.length?v.taxes.map(t=><div key={t.name}>{t.name} {t.rate}% · {money(t.amount)}</div>):'N/A'}</td>
  </tr>;
 })}</tbody></table>
 <Totals doc={doc}/>
 </>;
}
function Parties({doc:d,linked=false}:{doc:DispatchDocument;linked?:boolean}){
 return <>
 <div className={css.parties}>
  <div><small>Consignor</small><b>{d.consignorName}</b><div>{d.consignorAddress}</div>GSTIN {d.consignorGstin||'—'}</div>
  <div><small>Consignee</small><b>{d.consigneeName}</b><div>{d.consigneeAddress}</div>GSTIN / UIN {d.consigneeGstin||'—'}</div>
 </div>
 <p><b>Place of supply</b> {d.placeOfSupply} · {d.movementReason} {d.movementReference&&' · '+d.movementReference}</p>
 <p><b>Transport</b> {[d.transportMode,d.transporterName,d.transporterId,d.vehicleNo,d.transportDocumentNo&&'LR / Doc '+d.transportDocumentNo,d.transportDocumentDate].filter(Boolean).join(' · ')}</p>
 {!linked&&d.ewayBillNo&&<p><b>External e-way bill · unverified</b> {d.ewayBillNo} · {d.ewayBillDate} {d.ewayBillValidUntil&&' · Validity entered '+d.ewayBillValidUntil}</p>}
 {d.remarks&&<p><b>Remarks</b> {d.remarks}</p>}
 </>;
}
export function ChallanReview({doc,invoiceView=false}:{doc:DispatchDocument;invoiceView?:boolean}){
 return <div className={css.review}><b>{invoiceView?'Invoice review':'Delivery challan'} · Preview</b><p>Invoice {doc.documentNumber} · {doc.documentDate}</p><Parties doc={doc}/><Goods doc={doc}/></div>;
}
export function DraftTotals({doc}:{doc:DispatchDocument}){
 return <Totals doc={doc}/>;
}
const copies=['ORIGINAL FOR CONSIGNEE','DUPLICATE FOR TRANSPORTER','TRIPLICATE FOR CONSIGNER'];
type Info=Parameters<typeof verifiedChallan>;
export function ChallanPrint({record,code,scope}:{record:Info[0]&{eway?:LinkedWay;source?:{irn:string}};code:string;scope:Info[2]}){
 const [open,setOpen]=useState(false),[choice,setChoice]=useState('all');
 const c=verifiedChallan(record,code,scope),eway=linkedReference(record);
 if(!c)return <small>Unable to match the challan to the posted goods. Refresh before printing.</small>;
 return <>
  <button type="button" onClick={()=>{setChoice('all');setOpen(true);}}>Print challan</button>
  {open&&createPortal(<dialog className={css.viewer} ref={el=>{if(el&&!el.open)el.showModal();}} onCancel={()=>setOpen(false)} aria-label="Issued delivery challan">
   <nav>
    <select aria-label="Print copies" value={choice} onChange={e=>setChoice(e.target.value)}><option value="all">All three copies</option>
     {copies.map(x=><option key={x}>{x}</option>)}
    </select>
    <button type="button" onClick={()=>window.print()}>Print / Save PDF</button>
    <button type="button" onClick={()=>setOpen(false)}>Close</button>
   </nav>
   {copies.filter(x=>choice==='all'||choice===x).map(copy=><article key={copy} className={css.sheet}>
    <div className={css.strip}><b>{c.number.startsWith('TDC/')?'SINGAPORE TEST · NOT FOR TRANSPORT':'ISSUED · INVOICE-LINKED'}</b><strong>{copy}</strong></div>
    <header><div><small>HFT-OS · {c.entity} / {c.site} / {c.warehouse}</small><h1>Delivery challan</h1></div>
     <div><b>{c.number}</b><div>{c.date.split('-').reverse().join(' / ')}</div></div></header>
    <p><b>Outward invoice</b> {c.invoiceNumber} · {c.invoiceDate} · Locked revision {c.invoiceRevision}</p>
    <Parties doc={record.document} linked={!!eway}/>
    {eway&&<p><b>External e-way bill · unverified</b> {eway.number} {eway.event==='CANCEL'&&<strong> · REPORTED CANCELLED</strong>} · Issued {eway.issuedAt.replace('T',' ')} IST · Expiry {eway.validUntil.replace('T',' ')} IST</p>}
    <Goods doc={record.document} picks={record.picks}/>
    <footer>
     <div>Issued by {c.issuer} · {c.employer} · Draft {c.code} r{c.revision}<br/>Stock posting {c.releaseId}</div>
     <div className={css.signatures}><span>Prepared by</span><span>Authorised signatory</span><span>Received by / date</span></div>
    </footer>
   </article>)}
  </dialog>,document.body)}
 </>;
}

