'use client';
import {ActionDialog,useListPosition} from '../../action-dialog';
import SummaryCards from '../../summary-cards';
import ItemFinder from './item-finder';
import ReceiptReport from './receipt-report';
import {receiptReview} from '../../../lib/hft/stores/operations-review';
import {existingPurchases,nextMissing,purchaseChecks,purchaseKey,purchaseWorkbook,sourceCount,type SavedPurchase} from '../../../lib/hft/stores/purchase-review';
import {downloadBookBytes,downloadWorkbook} from '../../masters/direct/workbook-download';
import {useEffect,useRef,useState} from 'react';
import {formatQuantity,parseQuantity} from '../../../lib/hft/domain/quantity';
import s from '../../administration.module.css';
import {EmptyRows,type ListState} from '../../operational-ui';
import {InvoiceIntake,SourceFacts} from '../invoice-intake';
import type {Reading} from '../../../lib/hft/stores/accounts-invoice';
import intake from '../invoice-intake.module.css';
import InlineSupplier from './inline-supplier';
import MovementEvidenceFields,{newMovementDetails} from './movement-evidence-fields';
type Scope={legalEntityId:string;siteId:string;warehouseId:string;roles:string[]};
type Item={code:string;description:string|null;productVersion:string;uom:string;tracking:string};
type Location={locationId:string;parentId:string|null};
type Supplier={code:string;name:string};
type InvoiceLine={invoiceLineId:string;invoiceId:string;supplierId:string;supplierName:string;invoiceNumber:string;invoiceDate:string;status:string;lineNumber:number;code:string;productVersion:string;uom:string;tracking:string;orderedMicro:string;receivedMicro:string;remainingMicro:string};
type Props={initialQueue?:boolean;finder:boolean;scope:Scope;items:Item[];locations:Location[];suppliers:Supplier[];refresh:number;disabled:boolean;write:(action:string,code:string,fields:Record<string,string>)=>Promise<boolean>;onSearchItems:(query:string)=>void;onSupplierCreated:(supplier:Supplier)=>void;initialItem?:string;initialQr?:string;startInward?:boolean};
const key=(x:Item)=>JSON.stringify([x.code,x.productVersion]);
const amount=(v:string)=>{try{return formatQuantity(BigInt(v));}catch{return '—';}};
const emptyInvoice={itemKey:'',supplierId:'',invoiceNumber:'',invoiceDate:'',lineNumber:'1',quantity:''};
const emptyDelivery={physicalReceiptId:'',locationId:'',deliveredQuantity:'',quantity:'',batch:'',serial:'',qcNote:''};
export default function ReceivingWorkspace({initialQueue=false,finder,scope,items,locations,suppliers,refresh,disabled,write,onSearchItems,onSupplierCreated,initialItem='',initialQr='',startInward=false}:Props){
 const [report,setReport]=useState(false);
 const [listState,setListState]=useState<ListState>('loading');
 const [rows,setRows]=useState<InvoiceLine[]>([]),[filter,setFilter]=useState(initialItem.slice(0,80)),[query,setQuery]=useState(initialItem.slice(0,80)),[after,setAfter]=useState(''),[more,setMore]=useState(false),[message,setMessage]=useState('Loading invoice lines…');
 const [mode,setMode]=useState<'LIST'|'ADD'|'RECEIVE'>(()=>startInward&&scope.roles.some(r=>['OWNER_ADMIN','STORES_IN_CHARGE','PROCUREMENT'].includes(r))?'ADD':'LIST'),[invoice,setInvoice]=useState(emptyInvoice),[delivery,setDelivery]=useState(emptyDelivery),[line,setLine]=useState<InvoiceLine|null>(null),[itemQuery,setItemQuery]=useState(initialItem.slice(0,80));
 const [evidence,setEvidence]=useState(()=>newMovementDetails()),[photoBusy,setPhotoBusy]=useState(false);const initialQrUsed=useRef(false);
 const rememberPosition=useListPosition(listState);
 function chooseReceipt(next:InvoiceLine){const qr=!initialQrUsed.current&&next.code===initialItem?initialQr:'';initialQrUsed.current=true;setEvidence(newMovementDetails(qr));setPhotoBusy(false);setDelivery(emptyDelivery);setLine(next);setMode('RECEIVE');}
 function closeReceipt(){setMode('LIST');setLine(null);setDelivery(emptyDelivery);setEvidence(newMovementDetails());setPhotoBusy(false);}
 const {legalEntityId,siteId,warehouseId}=scope;
 const canCreateSupplier=scope.roles.some(r=>['OWNER_ADMIN','STORES_IN_CHARGE'].includes(r));
 const canProcure=scope.roles.some(r=>['OWNER_ADMIN','STORES_IN_CHARGE','PROCUREMENT'].includes(r)),canReceive=scope.roles.some(r=>['OWNER_ADMIN','STORES_IN_CHARGE','STORES_OPERATOR'].includes(r));
 const [awaiting,setAwaiting]=useState(initialQueue);
 useEffect(()=>{
  const c=new AbortController();
  setRows([]);setMore(false);setListState('loading');setMessage('Loading invoice lines…');
  async function load(){
   const matches:InvoiceLine[]=[];
   let cursor=after;
   for(let page=0;page<100;page++){
    const response=await fetch('/api/hft/phase1-inventory',{method:'POST',credentials:'same-origin',cache:'no-store',headers:{'Content-Type':'application/json'},body:JSON.stringify({action:'INVOICES',hostEntity:legalEntityId,hostSite:siteId,hostWarehouse:warehouseId,query,after:cursor}),signal:c.signal});
    const v=await response.json();
    if(!response.ok||v.state!=='INVOICES_VERIFIED'||!Array.isArray(v.rows)||v.rows.length>101)throw Error();
    if(!awaiting)return v.rows as InvoiceLine[];
    for(const x of v.rows.slice(0,100) as InvoiceLine[]){
     if(!x.invoiceLineId||x.invoiceLineId<=cursor||!/^\d+$/.test(x.remainingMicro))throw Error();
     cursor=x.invoiceLineId;
     if(x.status==='VERIFIED'&&BigInt(x.remainingMicro)>0n)matches.push(x);
     if(matches.length===101)return matches;
    }
    if(v.rows.length<=100)return matches;
   }
   throw Error();
  }
  load().then(lines=>{
   if(c.signal.aborted)return;
   setRows(lines.slice(0,100));setMore(lines.length>100);setListState('ready');
   setMessage(awaiting?(lines.length?'Verified lines awaiting receipt or QC.':'No matching lines awaiting receipt or QC.'):lines.length?'Invoice lines loaded.':'No matching invoices.');
  }).catch(()=>{if(!c.signal.aborted){setListState('error');setMessage('Invoice lines unavailable. Check access or narrow the search.');}});
  return()=>c.abort();
 },[legalEntityId,siteId,warehouseId,query,after,refresh,awaiting]);
 const [purchase,setPurchase]=useState<Reading|null>(null),[verified,setVerified]=useState(false);
 const [pendingScan,setPendingScan]=useState(false),[retry,recheck]=useState(0),[note,setNote]=useState('');
 const [history,setHistory]=useState<{key:string;lines:SavedPurchase[];error:string}|null>(null);
 const {supplierId,invoiceNumber,invoiceDate}=invoice;
 const lookup=purchase&&mode==='ADD'&&supplierId&&invoiceNumber.trim()?purchaseKey(invoice):'';
 useEffect(()=>{
  setHistory(null);
  if(!lookup)return;
  const c=new AbortController();
  const t=setTimeout(()=>{
   existingPurchases(async(p,signal)=>{
    const response=await fetch('/api/hft/phase1-inventory',{method:'POST',credentials:'same-origin',cache:'no-store',headers:{'Content-Type':'application/json'},body:JSON.stringify(p),signal});
    if(!response.ok)throw Error('Unable to check the invoice register.');
    return response.json();
   },{hostEntity:legalEntityId,hostSite:siteId,hostWarehouse:warehouseId},{supplierId,invoiceNumber,invoiceDate},c.signal)
   .then(lines=>{if(!c.signal.aborted)setHistory({key:lookup,lines,error:''});})
   .catch(()=>{if(!c.signal.aborted)setHistory({key:lookup,lines:[],error:'Could not verify existing invoice lines. Check the register and retry.'});});
  },250);
  return ()=>{clearTimeout(t);c.abort();};
 },[lookup,supplierId,invoiceNumber,invoiceDate,legalEntityId,siteId,warehouseId,refresh,retry]);
 const known=lookup&&history?.key===lookup?history:null,saved=known?.lines??[];
 const count=purchase?sourceCount(purchase):0;
 const prior=saved.find(x=>x.lineNumber===Number(invoice.lineNumber));
 const conflict=saved.some(x=>x.invoiceDate!==invoiceDate||x.status!=='VERIFIED');
 const next=nextMissing(count,saved.map(x=>x.lineNumber),0);
 const unavailable=!!purchase&&(!known||!!known.error||conflict||!!prior);
 const savedLines=new Set(saved.map(l=>l.lineNumber));
 function reviewExport(){
  if(!purchase||!known||known.error)return;
  try{downloadBookBytes('HFT-Purchase-review',purchaseWorkbook(purchase,invoice,{hostEntity:legalEntityId,hostSite:siteId,hostWarehouse:warehouseId},saved));}
  catch{setNote('Too many rows to export a complete review. Check the invoice register.');}
 }
 function fillLine(r:Reading,index:number,keep=false){
  const matches=suppliers.filter(x=>x.name.trim().toLowerCase()===r.doc.consignorName.trim().toLowerCase());
  const supplierId=matches.length===1?matches[0].code:'';
  setPurchase(r);setVerified(false);setNote('');if(!keep)recheck(n=>n+1);
  setInvoice(old=>({...emptyInvoice,invoiceNumber:keep?old.invoiceNumber:r.facts.number,invoiceDate:keep?old.invoiceDate:r.facts.date,supplierId:keep?old.supplierId:supplierId,lineNumber:String(index+1),quantity:r.lines[index]?.qty??''}));
 }
 const selectedItem=items.find(x=>key(x)===invoice.itemKey);
 const checks=purchase?purchaseChecks(purchase,invoice,selectedItem?.uom??''):[];
 const itemUnit=selectedItem?.uom;
 useEffect(()=>{setVerified(false);},[invoice,itemUnit,pendingScan,retry,refresh,mode]);
 async function saveInvoice(){if(!selectedItem||!canProcure||disabled||pendingScan||unavailable||purchase&&!verified)return;const {itemKey,...details}=invoice;void itemKey;
  if(await write('INVOICE_LINE',selectedItem.code,{...details,productVersion:selectedItem.productVersion,uom:selectedItem.uom})){
   if(purchase&&count){
    const following=nextMissing(count,[...saved.map(x=>x.lineNumber),Number(invoice.lineNumber)],Number(invoice.lineNumber));
    if(following){
     fillLine(purchase,following-1,true);setNote('Line '+invoice.lineNumber+' saved. Check line '+following+' next. Stock is unchanged.');return;
    }
   }
   setPurchase(null);setVerified(false);
   setFilter(invoice.invoiceNumber);setQuery(invoice.invoiceNumber.slice(0,80));setInvoice(x=>({...x,itemKey:'',lineNumber:String(Number(x.lineNumber)+1),quantity:''}));setAfter('');setMode('LIST');
   if(canReceive){try{const r=await fetch('/api/hft/phase1-inventory',{method:'POST',credentials:'same-origin',cache:'no-store',headers:{'Content-Type':'application/json'},body:JSON.stringify({action:'INVOICES',hostEntity:legalEntityId,hostSite:siteId,hostWarehouse:warehouseId,query:invoice.invoiceNumber.slice(0,80),after:''})});const v=await r.json();if(!r.ok||v.state!=='INVOICES_VERIFIED'||!Array.isArray(v.rows))throw Error('Readback unavailable');
    const matches=(v.rows as InvoiceLine[]).filter(x=>x.supplierId===invoice.supplierId&&x.invoiceNumber===invoice.invoiceNumber&&x.invoiceDate===invoice.invoiceDate&&x.lineNumber===Number(invoice.lineNumber)&&x.code===selectedItem.code&&x.productVersion===selectedItem.productVersion&&x.status==='VERIFIED');
    if(matches.length===1){chooseReceipt(matches[0]);setMessage('Reference saved. Record the actual received and QC-accepted quantity.');}
   }catch{setMessage('Reference committed. Select its verified line from the invoice list to complete receipt.');}}
  }
 }
 const review=line?receiptReview(delivery.deliveredQuantity,delivery.quantity,line.remainingMicro,line.tracking):null;
 function exportLines(){
  downloadWorkbook('HFT-receiving-'+warehouseId,['Company','Site','Warehouse','Supplier code','Supplier','Invoice','Date','Line','Item','Version','Unit','Ordered','Accepted','Outstanding','Tracking','Status','Line ID'],
   rows.map(x=>[legalEntityId,siteId,warehouseId,x.supplierId,x.supplierName,x.invoiceNumber,x.invoiceDate,String(x.lineNumber),x.code,x.productVersion,x.uom,amount(x.orderedMicro),amount(x.receivedMicro),amount(x.remainingMicro),x.tracking,x.status,x.invoiceLineId]));
 }
 async function saveReceipt(){if(!line||!review?.ok||!canReceive||disabled||photoBusy||!evidence.date)return;if(await write('RECEIVE',line.code,{...delivery,invoiceLineId:line.invoiceLineId,productVersion:line.productVersion,uom:line.uom,movementDetails:JSON.stringify({...evidence,reference:evidence.reference||delivery.physicalReceiptId})})){rememberPosition();closeReceipt();}}
 return <div className={s.stack}> 
 {listState==='ready'&&<SummaryCards label="Procurement and receiving page summary" cards={mode==='RECEIVE'&&line?[
  {label:'Invoice balance',value:amount(line.remainingMicro)+' '+line.uom,note:line.code},
  {label:'QC accepted',value:review?.ok?delivery.quantity+' '+line.uom:'—',note:'Preview before posting'},
  {label:'QC rejected',value:review?.ok?formatQuantity(parseQuantity(delivery.deliveredQuantity)-parseQuantity(delivery.quantity))+' '+line.uom:'—',note:'Excluded from stock'},
  {label:'Remaining after QC',value:review?.ok?formatQuantity(BigInt(line.remainingMicro)-parseQuantity(delivery.quantity))+' '+line.uom:'—',note:'Invoice line preview'}
 ]:[
  {label:'Invoices on page',value:new Set(rows.map(r=>r.invoiceId)).size,note:more?'More matching lines available':'Current filtered page'},
  {label:'Invoice lines on page',value:rows.length},{label:'Lines awaiting receipt on page',value:rows.filter(r=>BigInt(r.remainingMicro)>0n).length},{label:'Fully received lines on page',value:rows.filter(r=>BigInt(r.remainingMicro)===0n).length}
 ]}/>}
 <h3>{awaiting?'Goods receipts · Pending GRN / QC':'Manual inward / supplier receipts'}</h3>
 <div className={s.actions} role="group" aria-label="Invoice line filter">{[true,false].map(flag=><button type="button" key={String(flag)} className={flag===awaiting?s.primary:s.secondary} aria-pressed={flag===awaiting} disabled={disabled} onClick={()=>{setAfter('');setAwaiting(flag);}}>{flag?'Awaiting receipt / QC':'All invoice lines'}</button>)}</div><p>Use an actual supplier invoice or delivery reference, then record delivered and QC-accepted quantities. Returns from employee custody and transfers have their own operations. Complete an item's initial opening admission before its first routine stock movement. Other untouched items can still be migrated.</p><p>Register actual invoice lines, then record the delivered and QC-accepted quantities against each line. Rejected quantities do not enter available stock. No separate approval is required.</p>
 {report&&<ReceiptReport key={JSON.stringify([legalEntityId,siteId,warehouseId,refresh])} scope={{hostEntity:legalEntityId,hostSite:siteId,hostWarehouse:warehouseId}} close={()=>setReport(false)}
  show={v=>{setReport(false);setAwaiting(false);setQuery(v.slice(0,80));setFilter(v.slice(0,80));setAfter('');}}/>}
 <div className={s.actions}>{mode==='LIST'&&<button type="button" disabled={disabled} onClick={()=>setReport(true)}>Reconcile invoices / GRN / QC</button>}{canProcure&&<button type="button" className={s.primary} disabled={disabled} onClick={()=>{const matches=items.filter(x=>x.code===initialItem);if(matches.length===1)setInvoice(v=>({...v,itemKey:key(matches[0])}));setMode('ADD');}}>Register invoice line</button>}</div>
 <form className={s.form+' '+s.searchRow} onSubmit={e=>{e.preventDefault();setQuery(filter.trim());setAfter('');}}><label>Invoice, supplier or item<input value={filter} maxLength={80} onChange={e=>setFilter(e.target.value)}/></label><button>Search</button></form>
 <p role="status">{message}</p>{!!rows.length&&listState==="ready"&&<button type="button" disabled={disabled} onClick={exportLines}>Export invoice lines on this page</button>}<div className={s.tableWrap}><table><thead><tr><th>Invoice / line</th><th>Supplier</th><th>Item / version</th><th>Ordered</th><th>Accepted</th><th>Remaining</th><th>Action</th></tr></thead><tbody>{!rows.length&&<EmptyRows columns={7} state={listState} title={awaiting?'No pending lines in this view':'No supplier invoices in this view'} description={awaiting?'Use All invoice lines to see completed receipts, or register a supplier invoice.':'Register a genuine invoice line when supplier and item masters are available.'}/>}{rows.map(x=><tr key={x.invoiceLineId}><td>{x.invoiceNumber} / {x.lineNumber}<br/>{x.invoiceDate}</td><td>{x.supplierName} ({x.supplierId})</td><td>{x.code} / {x.productVersion}</td><td>{amount(x.orderedMicro)} {x.uom}</td><td>{amount(x.receivedMicro)}</td><td>{amount(x.remainingMicro)}</td><td>{canReceive&&x.status==='VERIFIED'&&<button type="button" disabled={disabled||x.remainingMicro==='0'} onClick={()=>chooseReceipt(x)}>Record GRN / QC</button>}</td></tr>)}</tbody></table></div>{more&&<button type="button" onClick={()=>setAfter(rows[rows.length-1].invoiceLineId)}>Next page</button>}{after&&<button type="button" onClick={()=>setAfter('')}>First page</button>}
 {mode==='ADD'&&canProcure&&<ActionDialog title="Register actual supplier invoice line" close={closeReceipt}>
 <InvoiceIntake inward disabled={disabled} onPending={setPendingScan} onRead={async r=>fillLine(r,0)}/>
 {purchase&&<div className={intake.summary}>
  <SourceFacts reading={purchase}/>
  <p>Confirm the item code, version and quantity for each source line. Saving an invoice line does not receive stock.</p>
  {note&&<p role="status">{note}</p>}
  {!lookup?<p>Select the supplier and enter the invoice reference to check existing lines.</p>:!known?<p role="status">Checking saved invoice lines…</p>:known.error?<p role="alert">{known.error}</p>:<>
   <p><b>{count?saved.filter(x=>x.lineNumber<=count).length+' of '+count:saved.length} lines already registered</b> · {count&&!next?'All listed line numbers are registered. Check the saved details.':'Only missing lines can be added.'}</p>
   {conflict&&<p role="alert">An existing reference has a different date or status. Check the invoice list before continuing.</p>}
   {prior&&<p className={intake.alert}>Line {prior.lineNumber} already saved · {prior.code} / {prior.productVersion} · {amount(prior.orderedMicro)} {prior.uom}. No duplicate will be submitted.</p>}
   {checks.map(text=><p key={text} className={intake.alert}>{text}</p>)}
   <div className={s.actions}>
    {!!next&&next!==Number(invoice.lineNumber)&&<button type="button" disabled={disabled} onClick={()=>fillLine(purchase,next-1,true)}>Go to missing line {next}</button>}
    <button type="button" disabled={disabled} onClick={reviewExport}>Export purchase review</button>
    {!!saved.length&&<button type="button" disabled={disabled} onClick={()=>{setQuery(invoiceNumber.slice(0,80));setFilter(invoiceNumber.slice(0,80));setAfter('');setAwaiting(false);setMode('LIST');}}>Show saved invoice</button>}
   </div>
  </>}
  {!!lookup&&<button type="button" disabled={disabled} onClick={()=>recheck(n=>n+1)}>Recheck saved lines</button>}
  <div className={s.actions}>{purchase.lines.map((l,i)=><button type="button" key={i} disabled={disabled} aria-pressed={Number(invoice.lineNumber)===i+1} onClick={()=>fillLine(purchase,i,true)}>{savedLines.has(i+1)?'Saved · ':''}{i+1} · {l.name} · {l.qty} {l.unit}</button>)}</div>
  <label><input type="checkbox" disabled={disabled||pendingScan||unavailable||!selectedItem||!invoice.quantity||!invoice.invoiceDate} checked={verified} onChange={e=>setVerified(e.target.checked)}/>I confirmed this reference, supplier, line and quantity and resolved any discrepancies.</label>
  <button type="button" disabled={disabled} onClick={()=>{setPurchase(null);setVerified(false);setInvoice(emptyInvoice);}}>Clear invoice</button>
 </div>}
 {canCreateSupplier&&<InlineSupplier scope={scope} disabled={disabled} onCreated={supplier=>{onSupplierCreated(supplier);setInvoice(x=>({...x,supplierId:supplier.code}));}}/>}
 <form className={s.form} onSubmit={e=>{e.preventDefault();onSearchItems(itemQuery.trim());}}><label>Find item version<input value={itemQuery} maxLength={80} onChange={e=>setItemQuery(e.target.value)}/></label><button type="submit">Search items</button></form>
 {finder&&<ItemFinder scope={scope} initial={itemQuery} disabled={disabled||pendingScan} choose={i=>{
  setVerified(false);setItemQuery(i.code);onSearchItems(i.code);setInvoice(old=>({...old,itemKey:key(i),quantity:purchase?old.quantity:''}));
 }}/>}
 <form className={s.form} onSubmit={e=>{e.preventDefault();void saveInvoice();}}>
 <label>Supplier<select required value={invoice.supplierId} onChange={e=>setInvoice({...invoice,supplierId:e.target.value})}><option value="">Select active supplier</option>{suppliers.map(x=><option key={x.code} value={x.code}>{x.code} — {x.name}</option>)}</select></label>
 <label>Invoice / actual supplier document reference<input required maxLength={96} value={invoice.invoiceNumber} onChange={e=>setInvoice({...invoice,invoiceNumber:e.target.value})}/></label>
 <label>Invoice date<input required type="date" value={invoice.invoiceDate} onChange={e=>setInvoice({...invoice,invoiceDate:e.target.value})}/></label>
 <label>Actual line number<input required inputMode="numeric" pattern="[1-9][0-9]{0,3}" value={invoice.lineNumber} onChange={e=>setInvoice({...invoice,lineNumber:e.target.value})}/></label>
 <label>Item / version<select required value={invoice.itemKey} onChange={e=>setInvoice({...invoice,itemKey:e.target.value})}><option value="">Select active version</option>{items.map(x=><option key={key(x)} value={key(x)}>{x.description||'Name not recorded'} — {x.code} / {x.productVersion}</option>)}</select></label>
 <label>Invoice quantity ({selectedItem?.uom??'UOM'})<input required inputMode="decimal" pattern="(0|[1-9][0-9]*)(\.[0-9]{1,6})?" value={invoice.quantity} onChange={e=>setInvoice({...invoice,quantity:e.target.value})}/></label>
 <button type="submit" className={s.primary} disabled={disabled||pendingScan||unavailable||!selectedItem||!!purchase&&!verified}>Save invoice line</button></form><div className={s.actions}><button type="button" disabled={disabled} onClick={closeReceipt}>Back to invoice list</button></div></ActionDialog>}
 {mode==='RECEIVE'&&line&&canReceive&&<ActionDialog title="Physical delivery and QC" close={closeReceipt}><p>{line.supplierName} · Invoice {line.invoiceNumber}, line {line.lineNumber} · {line.code} / {line.productVersion} · Outstanding {amount(line.remainingMicro)} {line.uom}.</p>
 <form className={s.form} onSubmit={e=>{e.preventDefault();void saveReceipt();}}>
 <label>Actual delivery reference<input required maxLength={128} value={delivery.physicalReceiptId} onChange={e=>setDelivery({...delivery,physicalReceiptId:e.target.value})}/></label>
 <label>Storage position<select required value={delivery.locationId} onChange={e=>setDelivery({...delivery,locationId:e.target.value})}><option value="">Select location</option>{locations.map(x=><option key={x.locationId}>{x.locationId}</option>)}</select></label>
 {(line.tracking==='BATCH'||line.tracking==='BATCH_SERIAL')&&<label>Batch number<input required value={delivery.batch} onChange={e=>setDelivery({...delivery,batch:e.target.value})}/></label>}
 {(line.tracking==='SERIAL'||line.tracking==='BATCH_SERIAL')&&<label>Serial number<input required value={delivery.serial} onChange={e=>setDelivery({...delivery,serial:e.target.value})}/></label>}
 <label>Actually delivered ({line.uom})<input required inputMode="decimal" pattern="(0|[1-9][0-9]*)(\.[0-9]{1,6})?" value={delivery.deliveredQuantity} onChange={e=>setDelivery({...delivery,deliveredQuantity:e.target.value})}/></label>
 <label>QC accepted ({line.uom}; enter 0 if rejected)<input required inputMode="decimal" pattern="(0|[1-9][0-9]*)(\.[0-9]{1,6})?" value={delivery.quantity} onChange={e=>setDelivery({...delivery,quantity:e.target.value})}/></label>
 <label>Actual QC observation<textarea required maxLength={500} rows={3} value={delivery.qcNote} onChange={e=>setDelivery({...delivery,qcNote:e.target.value})}/></label>
 <MovementEvidenceFields key={line.invoiceLineId} value={evidence} onChange={setEvidence} disabled={disabled} onBusy={setPhotoBusy}/>
  <p role="status" className={s.notice}>{review?.message}{review?.ok?' · '+line.uom:''}</p>
  <button type="submit" className={s.primary} disabled={disabled||photoBusy||!evidence.date||!review?.ok}>{review?.ok&&Number(delivery.quantity)===0?'Record QC rejection without stock':'Record QC and post accepted stock'}</button>
 </form><div className={s.actions}><button type="button" disabled={disabled} onClick={closeReceipt}>Back to invoice list</button></div></ActionDialog>}
 </div>;
}
