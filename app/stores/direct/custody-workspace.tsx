'use client';
import {ActionDialog,useListPosition} from '../../action-dialog';
import SummaryCards from '../../summary-cards';
import CustodyReport from './custody-report';
import {useEffect,useState} from 'react';
import {formatQuantity,parseQuantity} from '../../../lib/hft/domain/quantity';
import s from '../../administration.module.css';
import {EmptyRows,type ListState} from '../../operational-ui';
type Scope={legalEntityId:string;siteId:string;warehouseId:string;roles:string[]};
type Custody={issueCommandId:string;employeeId:string;employeeHomeEntity:string;employeeName:string;department?:string;designation?:string;code:string;productVersion:string;uom:string;locationId:string;batch:string;serial:string;issuedMicro:string;returnedMicro:string;outstandingMicro:string;custodyVersion:string;accountVersion:string;accountId:string};
type Props={scope:Scope;refresh:number;disabled:boolean;write:(action:string,code:string,fields:Record<string,string>)=>Promise<boolean>};
const amount=(v:string)=>{try{return formatQuantity(BigInt(v));}catch{return '—';}};
const blank={quantity:'',condition:'GOOD',inspectionNote:''};
export default function CustodyWorkspace({scope,refresh,disabled,write}:Props){
 const {legalEntityId,siteId,warehouseId}=scope;
 const canReturn=scope.roles.some(r=>['OWNER_ADMIN','STORES_IN_CHARGE','STORES_OPERATOR'].includes(r));
 const [report,setReport]=useState(false);
 const [listState,setListState]=useState<ListState>('loading');
 const [rows,setRows]=useState<Custody[]>([]),[filter,setFilter]=useState(''),[query,setQuery]=useState(''),[after,setAfter]=useState(''),[more,setMore]=useState(false),[message,setMessage]=useState('Loading employee custody…');
 const [line,setLine]=useState<Custody|null>(null),[details,setDetails]=useState(blank);
 useEffect(()=>{const c=new AbortController();setRows([]);setMore(false);setListState('loading');setMessage('Loading employee custody…');
  fetch('/api/hft/phase1-inventory',{method:'POST',credentials:'same-origin',cache:'no-store',headers:{'Content-Type':'application/json'},body:JSON.stringify({action:'CUSTODY',hostEntity:legalEntityId,hostSite:siteId,hostWarehouse:warehouseId,query,after}),signal:c.signal}).then(async r=>{const v=await r.json();if(!r.ok||v.state!=='CUSTODY_VERIFIED'||!Array.isArray(v.rows)||v.rows.length>101)throw Error('Custody records unavailable.');if(!c.signal.aborted){setRows(v.rows.slice(0,100));setMore(v.rows.length>100);setListState('ready');setMessage(v.rows.length?'Outstanding custody loaded.':'No outstanding custody records.');}}).catch(e=>{if(!c.signal.aborted){setListState('error');setMessage(e.message);}});return()=>c.abort();
 },[legalEntityId,siteId,warehouseId,query,after,refresh]);
 const rememberPosition=useListPosition(listState);
 let qty=0n;
 try{qty=parseQuantity(details.quantity);}catch{/* incomplete entry */}
 const valid=!!line&&qty>0n&&qty<=BigInt(line.outstandingMicro)&&(!line.serial||qty===1000000n);
 async function save(){if(!valid||!details.inspectionNote.trim()||!line||disabled||!canReturn)return;if(await write('RETURN',line.code,{...details,uom:line.uom,issueCommandId:line.issueCommandId,expectedVersion:line.accountVersion,expectedCustodyVersion:line.custodyVersion})){rememberPosition();setLine(null);setDetails(blank);}}
 return <div className={s.stack}>
 {listState==='ready'&&<SummaryCards label="Custody page summary" cards={line?[
  {label:'Custodian',value:line.employeeName,note:line.code},
  {label:'Issued',value:amount(line.issuedMicro)+' '+line.uom,note:line.locationId},
  {label:'Outstanding',value:amount(line.outstandingMicro)+' '+line.uom},
  {label:'After return',value:valid?formatQuantity(BigInt(line.outstandingMicro)-qty)+' '+line.uom:'—',note:'Preview before posting'}
 ]:[
  {label:'Custody records on page',value:rows.length,note:more?'More matching records available':'Current filtered page'},
  {label:'Employees on page',value:new Set(rows.map(r=>r.employeeHomeEntity+':'+r.employeeId)).size},
  {label:'Outstanding records on page',value:rows.filter(r=>BigInt(r.outstandingMicro)>0n).length}
 ]}/>}<h3>Outstanding employee custody</h3><p>Returns are linked to the exact original issue. Good stock returns to its original available position; damaged or quarantined stock is kept separately.</p>
 <div className={s.actions}><button type="button" disabled={disabled||!!line} onClick={()=>setReport(true)}>Employee custody statement</button></div>
 {report&&<CustodyReport key={JSON.stringify([legalEntityId,siteId,warehouseId,refresh])} scope={{hostEntity:legalEntityId,hostSite:siteId,hostWarehouse:warehouseId}}
  close={()=>setReport(false)} show={id=>{setReport(false);setQuery(id);setFilter(id);setAfter('');setLine(null);}}/>}
 <form className={s.form+' '+s.searchRow} onSubmit={e=>{e.preventDefault();setQuery(filter.trim());setAfter('');setLine(null);}}><label>Employee, department, location or item<input maxLength={80} value={filter} onChange={e=>setFilter(e.target.value)}/></label><button>Search</button></form>
 <p role="status">{message}</p><div className={s.tableWrap}><table><thead><tr><th>Employee</th><th>Item / version</th><th>Origin / tracking</th><th>Issued</th><th>Returned</th><th>Outstanding</th><th>Action</th></tr></thead><tbody>{!rows.length&&<EmptyRows columns={7} state={listState} title="No outstanding custody in this view" description="Original issues and outstanding returns appear here."/>}{rows.map(x=><tr key={x.issueCommandId}><td>{x.employeeId} — {x.employeeName}<br/><small>{[x.employeeHomeEntity,x.department,x.designation].filter(Boolean).join(' · ')}</small></td><td>{x.code} / {x.productVersion}</td><td>{x.locationId}<br/>{[x.batch,x.serial].filter(Boolean).join(' / ')||'—'}<br/><small>{x.issueCommandId}</small></td><td>{amount(x.issuedMicro)} {x.uom}</td><td>{amount(x.returnedMicro)}</td><td>{amount(x.outstandingMicro)}</td><td>{canReturn&&<button type="button" disabled={disabled} onClick={()=>{setLine(x);setDetails({...blank,quantity:x.serial?'1':''});}}>Return</button>}</td></tr>)}</tbody></table></div>{more&&<button type="button" onClick={()=>{setAfter(rows[rows.length-1].issueCommandId);setLine(null);}}>Next page</button>}{after&&<button type="button" onClick={()=>{setAfter('');setLine(null);}}>First page</button>}
 {line&&canReturn&&<ActionDialog title="Record physical return" close={()=>{setLine(null);setDetails(blank);}}><p>{line.employeeName} · {line.code} / {line.productVersion} · Outstanding {amount(line.outstandingMicro)} {line.uom} · Original location {line.locationId}.</p>
 <form className={s.form} onSubmit={e=>{e.preventDefault();void save();}}><label>Returned quantity ({line.uom})<input required inputMode="decimal" pattern="(0|[1-9][0-9]*)(\.[0-9]{1,6})?" value={details.quantity} onChange={e=>setDetails({...details,quantity:e.target.value})}/></label>
 <p role="status">{valid?'Outstanding after return: '+amount((BigInt(line.outstandingMicro)-qty).toString())+' '+line.uom:line.serial?'Return one unit for this serial.':'Enter a positive quantity up to '+amount(line.outstandingMicro)+' '+line.uom+'.'} {details.condition==='GOOD'?'Accepted units return to '+line.locationId+'.':'These units stay outside free stock.'}</p>
 <label>Inspected condition<select value={details.condition} onChange={e=>setDetails({...details,condition:e.target.value})}><option value="GOOD">Good / available</option><option value="DAMAGED">Damaged</option><option value="QUARANTINE">Quarantine</option></select></label>
 <label>Actual inspection observation<textarea required maxLength={500} rows={3} value={details.inspectionNote} onChange={e=>setDetails({...details,inspectionNote:e.target.value})}/></label>
 <div className={s.actions}><button type="submit" className={s.primary} disabled={disabled||!valid||!details.inspectionNote.trim()}>Post return</button><button type="button" onClick={()=>setLine(null)} disabled={disabled}>Cancel</button></div></form></ActionDialog>}
 </div>;
}
