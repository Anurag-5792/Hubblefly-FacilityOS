'use client';
import {Confirmation} from '../action-dialog';
import MeasureDetail,{type Selection} from "./measure-detail";
import {createContext,useContext,useEffect,useRef,useState,type CSSProperties,type ReactNode} from 'react';
import {accountLabels,amounts,arcs,facts,fmt,grid,moveLabel,panels,quantity,sections,sources,spreadsheet,timeLabel,type Section,type Panel,type Summary} from '../../lib/hft/planning/operations-dashboard';
import {downloadWorkbook} from '../masters/direct/workbook-download';
import s from './operational-summary.module.css';
import SummaryCards from '../summary-cards';
import type {RoutineActivity} from '../../lib/hft/planning/routine-activity';

const paths={
 Overview:'M3 3h7v7H3zM14 3h7v7h-7zM3 14h7v7H3zM14 14h7v7h-7z',
 Stock:'m3 7 9-5 9 5v10l-9 5-9-5zM3 7l9 5 9-5M12 12v10M7.5 4.5l9 5',
 Activity:'M2 12h5l3-8 4 16 3-8h5',
 Register:'M5 3h14a2 2 0 0 1 2 2v16H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2ZM3 8h18M9 8v13M3 14h18',
 Planning:'M7 10H3V4h6v6H7m2-3h6m0-3h6v6h-6zM6 10v7h9m0-3h6v6h-6z',
 Charts:'M4 20V9m8 11V4m8 16v-7',
 Numbers:'M8 5h13M8 12h13M8 19h13M3 5h.1M3 12h.1M3 19h.1',
 Refresh:'M20 8a9 9 0 1 0 .5 7M20 3v5h-5',
 Export:'M12 3v12m-5-5 5 5 5-5M4 15v5h16v-5',
 Next:'m9 5 7 7-7 7',Previous:'m15 5-7 7 7 7',Open:'M5 19 19 5M6 5h13v13',
 Models:'M3 12h18m-9-9v18M7 7l10 10M17 7 7 17M2 5a3 3 0 1 0 6 0 3 3 0 1 0-6 0M16 5a3 3 0 1 0 6 0 3 3 0 1 0-6 0M2 19a3 3 0 1 0 6 0 3 3 0 1 0-6 0M16 19a3 3 0 1 0 6 0 3 3 0 1 0-6 0',
 Approval:'M3 12a9 9 0 1 1 18 0 9 9 0 1 1-18 0m5 0 3 3 5-6'
};
const Icon=({name}:{name:keyof typeof paths})=><svg aria-hidden="true" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.9" strokeLinejoin="round" strokeLinecap="round"><path d={paths[name]}/></svg>;
const palette=['#35d7b5','#74acff','#ffad61'];
const blue='#3974ce',teal='#008879',orange='#de6a26';
const color=(n:number)=>[blue,teal,orange,'#8865cc','#429fbd'][n%5];
const stamp='hft.mis.presentation.v1';
const barStyle=(width:number,background:string):CSSProperties=>({width:width+'%',background});
type Inspect=(label:string,area:string,unit?:string,note?:string)=>void;
const InspectContext=createContext<Inspect|null>(null);
function Hit({label,area,unit,note}:{label:string;area:string;unit?:string;note?:string}){
 const inspect=useContext(InspectContext);
 return inspect?<button type="button" className={s.hit} aria-label={'Inspect '+label+(unit?' '+unit:'')} title={'Inspect '+label} onClick={()=>inspect(label,area,unit,note)}/>:null;
}
function Ring({values,colors,title,caption}:{values:bigint[];colors:string[];title:string;caption:string}){
 return <div className={s.ring} role="group" aria-label={title+' '+caption}>
  <Hit label={caption==="Transactions"?"Total movements":"Available"} area={caption==="Transactions"?"Activity":"Stock"} unit={caption==="Transactions"?undefined:caption.slice(0,-10)}/>
  <svg viewBox="0 0 120 120" aria-hidden="true"><circle cx="60" cy="60" r="49" stroke="currentColor" opacity=".14"/>
   {arcs(values).map(({start,span},i)=>span>0?<circle key={i} cx="60" cy="60" r="49" stroke={colors[i]} pathLength="100" strokeDasharray={span+' '+(100-span)} strokeDashoffset={-start} transform="rotate(-90 60 60)"/>:null)}
  </svg>
  <div><strong style={title.length>8?{fontSize:'12cqi'}:undefined}>{title}</strong><small>{caption}</small></div>
 </div>;
}
function Pager({index,count,select,what}:{index:number;count:number;select:(n:number)=>void;what:string}){
 if(count<2)return null;
 return <div className={s.pager}><button className={s.icon} aria-label={'Previous '+what} type="button" disabled={!index} onClick={()=>select(index-1)}><Icon name="Previous"/></button>
 <span aria-live="polite">{index+1} / {count}</span>
 <button className={s.icon} aria-label={'Next '+what} type="button" disabled={index+1>=count} onClick={()=>select(index+1)}><Icon name="Next"/></button></div>;
}
type Point={label:string;value:number|null};
function Bars({rows,skip=0,area="Activity"}:{rows:Point[];skip?:number;area?:string}){
 const [part,setPart]=useState(0),top=Math.max(...rows.map(x=>x.value??0),1);
 const pages=Math.ceil(rows.length/4),page=Math.min(part,Math.max(pages-1,0));
 if(!rows.length)return <div className={s.empty}>No transactions for this warehouse.</div>;
 return <div className={s.bars}>
  {rows.slice(page*4,page*4+4).map(({label,value},i)=><div key={label} title={label} className={s.barRow}><Hit area={area} label={label}/><span>{label}</span>
  <div className={s.track}><div style={barStyle(100*(value??0)/top,color(i+skip))}/></div><strong>{value===null?'—':fmt(value)}</strong></div>)}
  <Pager what="chart group" index={page} count={pages} select={setPart}/>
 </div>;
}
function PanelFrame({title,action,note,children,dark=false}:{title:string;action?:ReactNode;note:ReactNode;children:ReactNode;dark?:boolean}){
 return <article className={s.tile} data-dark={dark}><header className={s.tileHead}><h2>{title}</h2>{action}</header>
  <div className={s.plot}>{children}</div><div className={s.note}>{note}</div></article>;
}
function Stock({data:d,unit,setUnit}:{data:Summary;unit:string;setUnit:(s:string)=>void}){
 const x=d.stockByUom.find(r=>r.uom===unit)??d.stockByUom.find(r=>r.uom.toLowerCase()==='nos')??d.stockByUom.find(r=>BigInt(r.availableMicro)>0n)??d.stockByUom[0];
 const raw=x?amounts(x):[];
 return <PanelFrame dark title="Posted stock" action={x&&<select className={s.unit} value={x.uom} aria-label="Stock unit" onChange={e=>setUnit(e.target.value)}>{d.stockByUom.map(r=><option key={r.uom} value={r.uom}>{r.uom}</option>)}</select>}
 note="Available stock excludes holds and reservations.">
 {x?<div className={s.split}><Ring values={raw.map(q=>BigInt(q))} colors={palette} title={quantity(x.availableMicro)} caption={x.uom+' available'}/>
 <div className={s.legend}>{raw.map((n,i)=><div key={i}><Hit area="Stock" label={accountLabels[i]} unit={x.uom}/><i style={{background:palette[i]}}/><span>{accountLabels[i]}</span><strong>{quantity(n)}</strong></div>)}</div></div>:<div className={s.empty}>No posted stock accounts.</div>}
 </PanelFrame>;
}
function Register({data:d} : {data:Summary}){
 const entries=sources.slice(0,5).map(([key,label])=>({label,n:d.sourceCounts[key]??null}));
 const max=Math.max(1,...entries.map(x=>x.n??0));
 return <PanelFrame title="Historical source register" action={<span className={s.pill}>Rows</span>} note={d.sourceRevision?(d.sourceBaselineVerified?'Owner-confirmed historical capture':'Historical capture')+' · '+timeLabel(d.sourceRevision):'No register captured in this warehouse.'}>
  <div className={s.columns}>{entries.map(({label,n},i)=><div key={label}><Hit area="Register" label={label}/><div className={s.columnArea}><strong>{n===null?'—':fmt(n)}</strong><div style={{height:(n??0)/max*75+'%',minHeight:n?2:0,background:color(i)}}/></div><span>{label}</span></div>)}</div>
 </PanelFrame>;
}
function Plan({data:{metrics:m},open}:{data:Summary;open?:()=>void}){
 const steps=[['Models',m.models,'Drone models'],['Planning',m.bomRevisions,'BOM revisions'],['Approval',m.bomActivations,'Activations']] as const;
 return <PanelFrame title="Build planning" action={open&&<button type="button" className={s.jump} onClick={open}>Planner <Icon name="Open"/></button>} note={!m.bomRevisions?'Buildability not assessed: no BOM revisions are recorded.':!m.bomActivations?'Buildability not assessed: no BOM activations recorded.':'Activations are historical events. Check effective revisions in planning.'}>
  <div className={s.steps}>{steps.map(([icon,n,label])=><div key={label} data-ready={n>0}><Hit area="Planning" label={label}/><span><Icon name={icon}/></span><strong>{fmt(n)}</strong><small>{label}</small></div>)}</div>
 </PanelFrame>;
}
type Props={data:Summary;refreshed?:boolean;offline?:boolean;warehouse?:ReactNode;refresh?:()=>void;planner?:()=>void;materialDemand?:()=>void;inventory?:string;history?:string;routine?:RoutineActivity|null;routineError?:string};
export default function OperationsDashboard({data:d,refreshed=false,offline=false,warehouse,refresh,planner,materialDemand,inventory,history,routine,routineError}:Props){
 const [exportCount,setExportCount]=useState(0);
 const [pick,setPick]=useState<Selection|null>(null);
 const supportsRoutine=!offline&&routine!==undefined;
 const [section,setSection]=useState<Section>('Overview'),[numbers,setNumbers]=useState(false),[recent,setRecent]=useState(false),[activityPeriod,setActivityPeriod]=useState<'routine'|'all'|'recent'>(supportsRoutine?'routine':'all');
 const [unit,setUnit]=useState(''),[page,setPage]=useState(0),[size,setSize]=useState({w:0,h:0});
 const viewport=useRef<HTMLDivElement>(null);
 useEffect(()=>{try{setNumbers(localStorage.getItem(stamp)==='numbers');}catch{/* Preference is optional. */}},[]);
 useEffect(()=>{
  const node=viewport.current;if(!node)return;
  const read=()=>setSize({w:node.clientWidth,h:node.clientHeight});
  read();const observer=new ResizeObserver(read);observer.observe(node);
  return()=>observer.disconnect();
 },[]);
 function choose(section:Section){setSection(section);setPage(0);}
 function display(value:boolean){setNumbers(value);setPage(0);try{localStorage.setItem(stamp,value?'numbers':'charts');}catch{/* Storage may be disabled. */}}
 function download(){
  const {headers,rows}=spreadsheet(d);
  if(routine)for(const [label,count] of [['Routine inward',routine.inward],['Routine outward',routine.outward]] as const)
   rows.push([d.scope.legalEntityId,d.scope.siteId,d.scope.warehouseId,routine.asOf,'Activity',label,String(count),'Commands',routine.window+' · '+timeLabel(routine.since),'','']);
  for(let i=0;i<rows.length;i+=500)downloadWorkbook('HFT-MIS-'+d.scope.warehouseId+'-'+d.asOf.slice(0,10)+'-'+(i/500+1),headers,rows.slice(i,i+500));
  if(rows.length)setExportCount(n=>n+1);
 }
 const {metrics:m}=d,panes=panels[section],g=grid(size.w,size.h,panes.length);
 const movement=(kind:string)=>d.movementCounts.find(x=>x.kind===kind)?.total??0;
 const selectedStock=d.stockByUom.find(r=>r.uom===unit)??d.stockByUom.find(r=>r.uom.toLowerCase()==='nos')??d.stockByUom.find(r=>BigInt(r.availableMicro)>0n)??d.stockByUom[0];
 const allFacts=facts(d);
 if(routine)allFacts.unshift({area:'Activity',label:'Routine inward',value:String(routine.inward),unit:'Commands',note:routine.window+' · '+timeLabel(routine.since)},{area:'Activity',label:'Routine outward',value:String(routine.outward),unit:'Commands',note:routine.window+' · '+timeLabel(routine.since)});
 const rows=allFacts.filter(x=>section==='Overview'||x.area===section);
 const rowSize=size.w<600?62:42;
 const perPage=Math.max(1,Math.floor((size.h-42)/rowSize));
 const pages=numbers?Math.ceil(rows.length/perPage):g.pages;
 const index=Math.min(page,Math.max(pages-1,0));
 function panel(id:Panel){
  switch(id){
   case 'stock':return <Stock data={d} unit={unit} setUnit={setUnit}/>;
   case 'records':return <Register data={d}/>;
   case 'plan':return <Plan data={d} open={planner}/>;
   case 'activity':return <PanelFrame title={activityPeriod==='routine'?'Routine inward / outward':'Stock movements'} action={<select className={s.unit} value={activityPeriod} aria-label="Movement period" onChange={e=>{const v=e.target.value as 'routine'|'all'|'recent';setActivityPeriod(v);setRecent(v==='recent');}}>{supportsRoutine&&<option value="routine">Operational period</option>}<option value="all">All time (audit)</option><option value="recent">Last 30 days (audit)</option></select>} note={activityPeriod==='routine'?routine?routine.window+' · '+timeLabel(routine.since)+' · Committed receipts and issues only':routineError||'Checking routine history; no unverified total shown.':fmt(recent?m.recentMovements:m.movements)+' ledger commands · Includes opening and historic activity'}>
    {activityPeriod==='routine'?routine?<Bars rows={[{label:'Manual inward',value:routine.inward},{label:'Manual outward',value:routine.outward}]}/>:<div className={s.empty}>{routineError?'Routine history unavailable':'Checking routine activity…'}</div>:<Bars rows={d.movementCounts.map(x=>({label:moveLabel(x.kind),value:recent?x.recent:x.total}))}/>}</PanelFrame>;
   case 'period':if(activityPeriod==='routine')return <PanelFrame title="Latest routine transactions" action={history&&<a className={s.jump} href={history}>History <Icon name="Open"/></a>} note={routine?'Most recent four committed receipts/issues in the operational period.':'No unverified transactions displayed.'}>
    {routine?routine.rows.length?<div className={s.bars}>{routine.rows.slice(0,4).map(row=><div key={row.requestId} className={s.barRow} title={row.requestId}><Hit area="Transaction" label={row.requestId}/><span>{row.action==='RECEIVE'?'Inward':'Outward'}</span><span>{row.code} · {timeLabel(row.recordedAt)}</span><strong>{quantity(row.quantityMicro)} {row.uom}</strong></div>)}</div>:<div className={s.empty}>No committed inward or outward in this period.</div>:<div className={s.empty}>{routineError||'Checking routine activity…'}</div>}</PanelFrame>;
   return <PanelFrame dark title="Activity by period" note="Counts include transfers into this warehouse."><div className={s.split}>
    <Ring values={[BigInt(m.recentMovements),BigInt(m.movements-m.recentMovements)]} colors={palette} title={fmt(m.movements)} caption="Transactions"/>
    <div className={s.legend}><div><Hit area="Activity" label="Last 30 days"/><i style={{background:palette[0]}}/>Last 30 days<strong>{fmt(m.recentMovements)}</strong></div><div><Hit area="Activity" label="Earlier"/><i style={{background:palette[1]}}/>Earlier<strong>{fmt(m.movements-m.recentMovements)}</strong></div></div>
   </div></PanelFrame>;
   case 'references':return <PanelFrame title="Traceability records" note={d.unresolvedCandidates===null?'Candidate matching unavailable.':fmt(d.unresolvedCandidates)+' candidate codes lack an active master.'}>
    <Bars area="Register" rows={sources.slice(5).map(([key,label])=>({label,value:d.sourceCounts[key]??null}))} skip={1}/></PanelFrame>;
   case 'catalogue':return <PanelFrame title={section==='Planning'?'Company masters':'Warehouse coverage'} note={section==='Planning'?fmt(m.employees)+' active employees at this site.':'Available items count distinct item codes.'}>
    <Bars area="Stock" rows={section==='Planning'?[{label:'Active items',value:m.activeItems},{label:'Active identities',value:m.activeIdentities},{label:'Suppliers',value:m.suppliers}]:[{label:'Available items',value:m.availableItems},{label:'Positive accounts',value:m.positiveAccounts},{label:'Registered serials',value:m.serials}]}/></PanelFrame>;
  }
 }
 const scope=encodeURIComponent(JSON.stringify([d.scope.legalEntityId,d.scope.siteId,d.scope.warehouseId]));
 const inspect:Inspect=(label,area,u,note)=>{
  if(area==='Transaction'){setPick({title:'Routine transaction',source:'routine',search:label,link:history});return;}
  if(area==='Activity'){
   if(/^(Routine|Manual) /.test(label)){setPick({title:label,source:'routine',group:label.endsWith('inward')?'Inward':'Outward',link:history});return;}
   const period=label==='Earlier'?'earlier':label==='Last 30 days'||note==='Last 30 days'||(!note&&recent&&label!=='Total movements')?'recent':undefined;
   const group=d.movementCounts.some(x=>moveLabel(x.kind)===label)||label==='Opening'?label:undefined;
   setPick({title:label+(period==='recent'&&label!=='Last 30 days'?' · Last 30 days':''),source:'audit',period,group,link:history});return;
  }
  if(area==='Register'){
   const type=['OPENING','RECEIPT','ISSUE','INTERNAL_ISSUE','BALANCE','SERIAL_REFERENCE','BATCH_REFERENCE','LEGACY_STICKER'][sources.findIndex(([,name])=>name===label)]??'ITEM';
   setPick({title:'Historical register · '+label,source:'figures',group:area,search:label,link:'/stores/direct?view=source&recordType='+type+'&scope='+scope});return;}
  if(area==='Planning'){
   if(planner)window.location.assign('/mis?view='+(label==='Drone models'?'models':'bom')+'&scope='+scope);
else setPick({title:label,source:'figures',group:area});
   return;
  }
  if(/^(Active|Suppliers)/.test(label)){
   setPick({title:'Company and site · '+label,source:'figures',group:'Stock',search:label.replace('Active identities','Active stock identities').replace(/^Suppliers$/,'Active suppliers'),link:'/masters/direct?scope='+scope+'&directory='+(label.includes('suppliers')||label==='Suppliers'?'SUPPLIER':label.includes('employees')?'EMPLOYEE':'ITEM')});return;
  }
  const group=label==='Available items'?'Available':accountLabels.includes(label)?label:undefined;
  setPick({title:label==='Registered serials'?'Serials in positive stock · excludes depleted accounts':group||'Positive stock accounts',source:'stock',group,unit:accountLabels.includes(label)?u:undefined,serialOnly:label==='Registered serials',link:inventory});
 };
 const contextual=section==='Stock'?[
  ...accountLabels.map((label,i)=>({label:label+(selectedStock?' · '+selectedStock.uom:''),value:selectedStock?quantity(amounts(selectedStock)[i]):'—',note:i===0?'Good and unreserved':'Selected unit',onClick:()=>inspect(label,'Stock',selectedStock?.uom)})),
  {label:'Positive accounts',value:fmt(m.positiveAccounts),note:'All units · gross stock',onClick:()=>inspect('Positive accounts','Stock')},
  {label:'Registered serials',value:fmt(m.serials),note:'Inspect serials still in stock',onClick:()=>inspect('Registered serials','Stock')}
 ]:section==='Activity'?[
  ...['Routine inward','Routine outward'].map((label,i)=>({label,value:routine?fmt(i?routine.outward:routine.inward):'—',note:routine?.window??'Routine totals unavailable',onClick:routine?()=>inspect(label,'Activity'):undefined})),
  ...['Total movements','Last 30 days','Opening'].map((label,i)=>({label,value:fmt([m.movements,m.recentMovements,movement('OPENING')][i]),note:'Audit · '+(i===1?'rolling period':'all time'),onClick:()=>inspect(label,'Activity',undefined,'All time')}))
 ]:section==='Register'?sources.slice(0,5).map(([key,label])=>({label:label+' rows',value:d.sourceCounts[key]===undefined?'—':fmt(d.sourceCounts[key]),note:'Historical capture',onClick:()=>inspect(label,'Register')})):section==='Planning'?[
  ...['Drone models','BOM revisions','Activations'].map((label,i)=>({label,value:fmt([m.models,m.bomRevisions,m.bomActivations][i]),note:i===2?'Historical events':'Planning scope',onClick:()=>inspect(label,'Planning')})),
  {label:'Available item codes',value:fmt(m.availableItems),note:'All warehouse units',onClick:()=>inspect('Available items','Stock')},
  {label:'Drone capacity',value:m.bomActivations?'Assess':'No active BOM',note:'Material demand',onClick:materialDemand}
 ]:null;
 return <InspectContext.Provider value={offline?null:inspect}><section className={s.board} data-mis-board="" aria-label="Management MIS">
  <header className={s.header}>
   <div className={s.title}><h1>Management MIS</h1><p><span data-offline={offline}/>{offline?'Snapshot':'Updated'} · {timeLabel(d.asOf)}</p></div>
   <div className={s.tools}>{warehouse??<span className={s.site}>{d.scope.legalEntityId} / {d.scope.siteId} / {d.scope.warehouseId}</span>}
    {refresh&&<button className={s.icon} aria-label="Refresh MIS" title="Refresh MIS" onClick={refresh} type="button"><Icon name="Refresh"/></button>}
    <button className={s.download} type="button" aria-label="Export MIS to Excel" title="Export MIS to Excel" onClick={download}><Icon name="Export"/><span>Excel</span></button>
   </div>
  </header>
  <div className={s.kpi}><SummaryCards label="Live warehouse KPIs" cards={offline?allFacts.filter(x=>section==="Overview"||x.area===section).slice(0,5).map(x=>({label:x.label+" · "+x.unit+" · "+x.note,value:x.value,note:"Snapshot"})):contextual??[
   {label:'Available item codes',value:fmt(m.availableItems),note:'Distinct posted codes',onClick:()=>choose('Stock')},
   {label:selectedStock?'Available '+selectedStock.uom:'Available stock',value:selectedStock?quantity(selectedStock.availableMicro):'—',note:'Good and unreserved',onClick:()=>inspect('Available','Stock',selectedStock?.uom)},
   {label:!supportsRoutine?'All-time inward / outward':'Operational inward / outward',value:!supportsRoutine?fmt(movement('RECEIVE'))+' / '+fmt(movement('ISSUE')):routine?fmt(routine.inward)+' / '+fmt(routine.outward):routineError?'Unavailable':'Checking…',note:!supportsRoutine?'Historical ledger; may include tests':routine?routine.window+' · Committed receipts / issues':routineError?'Open operation history for detail':'Verifying scoped routine history',onClick:()=>{setActivityPeriod(supportsRoutine?'routine':'all');setRecent(false);choose('Activity');}},
   {label:'Opening postings',value:fmt(movement('OPENING')),note:'All-time ledger commands',onClick:()=>inspect('Opening','Activity',undefined,'All time')},
   {label:'Drone capacity',value:m.bomActivations?'Assess':'No active BOM',note:m.bomActivations?'Calculate from effective BOM and stock':'No activated BOM records',onClick:materialDemand??(()=>choose('Planning')),critical:!m.bomActivations}
  ]}/></div>
  <div className={s.controls}>
   <nav className={s.tabs} aria-label="MIS sections">{sections.map(tab=><button type="button" className={s.tab} key={tab} aria-pressed={section===tab} onClick={()=>choose(tab)}><Icon name={tab}/>{tab}</button>)}</nav>
   <select className={s.mobile} value={section} aria-label="MIS section" onChange={e=>choose(e.target.value as Section)}>{sections.map(t=><option key={t}>{t}</option>)}</select>
   <div className={s.switcher} role="group" aria-label="Display mode">{(['Charts','Numbers'] as const).map((x,i)=><button type="button" key={x} className={s.mode} aria-pressed={numbers===!!i} onClick={()=>display(!!i)}><Icon name={x}/>{x}</button>)}</div>
  </div>
  <div ref={viewport} className={s.viewport}>
  {numbers?<div className={s.facts} role="table" aria-label={section+' figures'}>
   <div className={s.fact} role="row">{['Section','Measure','Value','Unit','Coverage'].map(x=><span key={x} role="columnheader">{x}</span>)}</div>
   {rows.slice(index*perPage,(index+1)*perPage).map((row,n)=><div className={s.fact} role="row" key={n}>
    {[row.area,row.label,row.value,row.unit,row.note].map((v,k)=><span role="cell" key={k} title={v}>{v}{k===1&&<Hit label={row.label} area={row.area} unit={row.unit} note={row.note}/>}</span>)}
   </div>)}
  </div>:<div className={s.charts} style={{gridTemplateColumns:'repeat('+g.columns+',minmax(0,1fr))',gridTemplateRows:'repeat('+g.rows+',minmax(0,1fr))'}}>
   {panes.slice(index*g.size,(index+1)*g.size).map(item=><div className={s.slot} key={item}>{panel(item)}</div>)}
  </div>}
  </div>
  <footer className={s.bottom}>
   <span title="Reference records are separate from warehouse balances.">Historical register rows are not live stock or cutover progress.</span>
   <Pager index={index} count={pages} what={numbers?'rows':'charts'} select={setPage}/>
   <div className={s.links}>
    {inventory&&<a href={inventory} className={s.jump}>Inventory <Icon name="Open"/></a>}
    {planner&&<button type="button" className={s.jump} onClick={planner}>BOM planning <Icon name="Open"/></button>}{materialDemand&&<button type="button" className={s.jump} onClick={materialDemand}>Drone capacity <Icon name="Open"/></button>}
    {offline&&<span className={s.readonly}>Read only</span>}
   </div>
  </footer>
 </section>
 {(exportCount>0||refreshed)&&<Confirmation key={exportCount}>{exportCount?'MIS Excel export prepared.':'MIS snapshot refreshed.'}</Confirmation>}
 {pick&&!offline&&<MeasureDetail d={d} pick={pick} routine={routine} close={()=>setPick(null)}/>}</InspectContext.Provider>;
}
