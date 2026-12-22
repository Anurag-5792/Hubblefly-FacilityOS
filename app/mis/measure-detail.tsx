'use client';
import {Confirmation} from '../action-dialog';
import {useEffect,useRef,useState} from 'react';
import {facts,accountLabels,moveLabel,quantity,timeLabel,type Summary} from '../../lib/hft/planning/operations-dashboard';
import type {RoutineActivity} from '../../lib/hft/planning/routine-activity';
import {reportWorkbook} from '../../lib/hft/masters/p3-xlsx-transfer';
import {downloadBookBytes} from '../masters/direct/workbook-download';
import s from './operational-summary.module.css';

export type Selection={title:string;source:'stock'|'audit'|'routine'|'figures';unit?:string;group?:string;period?:'recent'|'earlier';serialOnly?:boolean;search?:string;link?:string};
type Line={id:string;code:string;name:string;group:string;unit:string;micro:string;location:string;batch:string;serial:string;operator:string;date:string};
const empty:Line={id:'',code:'',name:'',group:'',unit:'',micro:'',location:'',batch:'',serial:'',operator:'',date:''};
const str=(x:unknown)=>typeof x==='string'?x:'';
const day=(date:string)=>date?new Date(Date.parse(date)+19800000).toISOString().slice(0,10):'';
const opts=(values:string[])=>Array.from(new Set(values.filter(Boolean))).sort().map(x=><option key={x}>{x}</option>);
function stockLine(x:Record<string,unknown>,availableOnly:boolean){
 const q=str(x.quantityMicro),reserved=str(x.reservedMicro);
 if(!/^\d+$/.test(q)||!/^\d+$/.test(reserved)||!x.code||!x.uom)throw Error();
 if(!BigInt(q))return null;
 const good=x.bucket==='AVAILABLE'&&x.condition==='GOOD';
 const group=good?accountLabels[0]:x.bucket==='CUSTODY'?accountLabels[1]:['DAMAGED','QUARANTINE'].includes(str(x.bucket))?accountLabels[2]:str(x.bucket);
 const micro=availableOnly&&good?String(BigInt(q)-BigInt(reserved)):q;
 if(BigInt(micro)<=0n)return null;
 return {...empty,id:str(x.accountId),code:str(x.code),name:[x.description,x.productVersion,x.bucket,x.condition,BigInt(reserved)?quantity(reserved)+' reserved':''].filter(Boolean).join(' · '),group,unit:str(x.uom),micro,location:str(x.locationId),batch:str(x.batch),serial:str(x.serial),operator:str(x.custodianEmployeeId)};
}
function auditLine(x:Record<string,unknown>,d:Summary,pick:Selection){
 const r=x.result as Record<string,unknown>,date=str(x.recordedAt);
 if(!r||!Number.isFinite(Date.parse(date)))throw Error();
 const age=Date.parse(d.asOf)-Date.parse(date);
 if(r.state!=='COMMITTED'||r.stockChanged!==true||age<0||(pick.period==='recent'&&age>2592000000)||(pick.period==='earlier'&&age<=2592000000))return null;
 const kind=str(r.stockKind)||str(x.action);
 const micro=str(r.quantityMicro);
 return {...empty,id:str(x.requestId),date,code:str(r.code),name:[x.action,r.productVersion,r.reference].filter(Boolean).join(' · '),group:moveLabel(kind),unit:str(r.uom),micro:/^-?\d+$/.test(micro)?micro:'',location:str(r.locationId),serial:str(r.serial),batch:str(r.batch),operator:str(x.operatorId)};
}
export default function MeasureDetail({pick,d,routine,close}:{pick:Selection;d:Summary;routine?:RoutineActivity|null;close:()=>void}){
 const [exportCount,setExportCount]=useState(0);
 const [exportError,setExportError]=useState('');
 const ref=useRef<HTMLDialogElement>(null);
 const [data,setData]=useState<Line[]>([]),[status,setStatus]=useState('Loading…'),[retry,setRetry]=useState(0);
 const [query,setQuery]=useState(pick.search??''),[unit,setUnit]=useState(pick.unit??''),[location,setLocation]=useState(''),[start,setStart]=useState(''),[end,setEnd]=useState(''),[page,setPage]=useState(0);
 const stock=pick.source==='stock',figures=pick.source==='figures',dated=!stock&&!figures;
 const [sort,setSort]=useState(dated?'Latest':'Item');
 useEffect(()=>{const node=ref.current!;node.showModal();return()=>node.close();},[]);
 useEffect(()=>{
  const c=new AbortController(),{legalEntityId:hostEntity,siteId:hostSite,warehouseId:hostWarehouse}=d.scope;
  async function read(){
   setData([]);setStatus('Loading…');
   if(figures){
    return facts(d).filter(f=>f.area===pick.group).map((f,i)=>({...empty,id:String(i),code:f.label,name:f.note,group:f.value,unit:f.unit}));
   }
   if(pick.source==='routine'){
    if(!routine)throw Error();
    return routine.rows.map(x=>({...empty,id:x.requestId,date:x.recordedAt,code:x.code,unit:x.uom,micro:x.quantityMicro,operator:x.operator,group:moveLabel(x.action)}));
   }
   const action=stock?'BALANCES':'HISTORY',seen=new Set<string>(),out:Line[]=[];
   let after='',expected='';
   for(let i=0;i<100;i++){
    const res=await fetch('/api/hft/phase1-inventory',{method:'POST',cache:'no-store',credentials:'same-origin',signal:c.signal,headers:{'Content-Type':'application/json'},body:JSON.stringify({action,hostEntity,hostSite,hostWarehouse,after,query:'',...(stock?{locationId:''}:{})})});
    if(!res.ok)throw Error();
    const payload=await res.json();
    if(payload.state!==action+'_VERIFIED'||!Array.isArray(payload.rows)||payload.rows.length>101)throw Error();
    const rows:Record<string,unknown>[]=payload.rows;
    if(expected&&JSON.stringify(rows[0])!==expected)throw Error();
    for(const x of rows.slice(0,100)){
     after=str(stock?x.accountId:x.requestId);
     if(!after||seen.has(after))throw Error();
     seen.add(after);
     const row=stock?stockLine(x,pick.group===accountLabels[0]):auditLine(x,d,pick);
     if(row&&(!pick.serialOnly||row.serial))out.push(row);
    }
    if(rows.length<101){
     if(!stock){
      const metric=d.movementCounts.find(x=>moveLabel(x.kind)===pick.group);
      const count=pick.group?(metric?.total??0):d.metrics.movements,last=pick.group?(metric?.recent??0):d.metrics.recentMovements;
      const expectedCount=pick.period==='recent'?last:pick.period==='earlier'?count-last:count;
      if(out.filter(r=>!pick.group||r.group===pick.group).length!==expectedCount)throw Error();
     }
     return out;
    }
    expected=JSON.stringify(rows[100]);
    if(!c.signal.aborted)setStatus('Reading warehouse records · '+seen.size+' checked…');
   }
   throw Error();
  }
  read().then(rows=>{if(!c.signal.aborted){setData(rows.filter(x=>figures||!pick.group||x.group===pick.group));setStatus('');}}).catch(()=>{if(!c.signal.aborted)setStatus('Incomplete read. Refresh or open the original report.');});
  return()=>c.abort();
 },[d,pick,routine,stock,figures,retry]);
 const term=query.trim().toLowerCase();
 const rows=data.filter(x=>(!unit||unit===x.unit)&&(!location||location===x.location)&&(!start||day(x.date)>=start)&&(!end||day(x.date)<=end)&&(!term||Object.values(x).join(' ').toLowerCase().includes(term)));
 rows.sort((a,b)=>sort==='Latest'?Date.parse(b.date)-Date.parse(a.date):sort==='Quantity'?a.unit.localeCompare(b.unit)||Number(BigInt(b.micro||0)-BigInt(a.micro||0)):a.code.localeCompare(b.code,undefined,{numeric:true}));
 const totals=new Map<string,bigint>();
 if(stock||pick.source==='routine'&&pick.group)for(const x of rows)totals.set(x.unit,(totals.get(x.unit)??0n)+BigInt(x.micro));
 const headers=figures?['Measure','Value','Unit','Coverage']:stock?['Item','Quantity','Unit','Location','Batch','Serial','Details','Custodian','Account']:['Recorded (IST)','Movement','Item','Quantity','Unit','Operator','Details','Request'];
 const cells=(x:Line)=>figures?[x.code,x.group,x.unit,x.name]:stock?[x.code,quantity(x.micro),x.unit,x.location,x.batch,x.serial,x.name,x.operator,x.id]:[timeLabel(x.date),x.group,x.code,x.micro?quantity(x.micro):'',x.unit,x.operator,x.name,x.id];
 const index=Math.min(page,Math.max(0,Math.ceil(rows.length/10)-1));
 function reset(){setQuery('');setUnit('');setLocation('');setStart('');setEnd('');setPage(0);setSort(dated?'Latest':'Item');}
 function save(){
  try{
   const records=rows.map(x=>[d.scope.warehouseId,pick.title,...cells(x)]);
   downloadBookBytes('HFT-'+pick.source+'-'+d.scope.warehouseId,reportWorkbook([{name:'Detail',rows:[['Warehouse','Measure selected',...headers],...records]}]));
   setExportError('');setExportCount(n=>n+1);
  }catch{setExportCount(0);setExportError('Excel export failed. Narrow the filters and retry.');}
 }
 return <dialog ref={ref} className={s.detail} aria-label="Measure detail" onCancel={e=>{e.preventDefault();close();}}>
 <header><div><h2>{pick.title}</h2><small>{d.scope.warehouseId} · {stock?(pick.group==='Available'?'Good stock less reservations':'Gross quantities')+' · Current read may differ from the snapshot.':figures?'Summary figures · '+timeLabel(d.asOf):'Through '+timeLabel(d.asOf)}</small></div><button type="button" onClick={close}>Close</button></header>
 <div className={s.filters} onChange={()=>setPage(0)}>
 <input type="search" aria-label="Search detail" placeholder={figures?'Find a measure':'Item, serial, person or ID'} value={query} onChange={e=>setQuery(e.target.value)}/>
 <select aria-label="Filter unit" value={unit} onChange={e=>setUnit(e.target.value)}><option value="">All units</option>{opts([...data.map(x=>x.unit),unit])}</select>
 {stock&&<select aria-label="Filter location" value={location} onChange={e=>setLocation(e.target.value)}><option value="">All locations</option>{opts(data.map(x=>x.location))}</select>}
 {dated&&<><label>From <input type="date" value={start} onChange={e=>setStart(e.target.value)}/></label><label>To <input type="date" value={end} onChange={e=>setEnd(e.target.value)}/></label></>}
 {!figures&&<select aria-label="Sort detail" value={sort} onChange={e=>setSort(e.target.value)}>{dated&&<option>Latest</option>}<option>Item</option><option value="Quantity">Highest per unit</option></select>}
 <button type="button" onClick={reset}>Reset filters</button></div>
 <div role="status">{exportError&&<span role="alert">{exportError} </span>}{status||[rows.length+(rows.length===1?' match':' matches'),...Array.from(totals,([u,q])=>quantity(String(q))+' '+u)].join(' · ')} {status.startsWith('Incomplete')&&<button type="button" onClick={()=>setRetry(retry+1)}>Retry</button>}</div>
 <div className={s.scroll}><table><thead><tr>{headers.map(x=><th key={x}>{x}</th>)}</tr></thead><tbody>{rows.slice(index*10,index*10+10).map(x=><tr key={x.id}>{cells(x).map((v,i)=><td key={i}>{v||'—'}</td>)}</tr>)}</tbody></table></div>
 <footer>{pick.link&&<a href={pick.link}>Open full report ↗</a>}<button type="button" disabled={!rows.length} onClick={save}>Excel · {rows.length} {rows.length===1?'row':'rows'}</button>
 <button type="button" disabled={!index} onClick={()=>setPage(index-1)}>Back</button>{index+1} / {Math.max(1,Math.ceil(rows.length/10))}<button type="button" disabled={(index+1)*10>=rows.length} onClick={()=>setPage(index+1)}>Next</button></footer>
 {exportCount>0&&<Confirmation key={exportCount}>Detail Excel export prepared.</Confirmation>}
 </dialog>;
}

