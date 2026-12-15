'use client';
import {useState} from 'react';
import type {PortfolioResult} from '../../lib/hft/planning/portfolio-demand';
import type {ShortageRow} from '../../lib/hft/planning/direct-plan';
import {materialCoverage} from '../../lib/hft/planning/material-coverage';
import {downloadWorkbook} from '../masters/direct/workbook-download';
import s from '../administration.module.css';
import styles from './priority-coverage.module.css';

export default function PriorityCoverage({portfolio,stock}:{portfolio:PortfolioResult;stock:ShortageRow[]}){
 const [order,setOrder]=useState(()=>portfolio.models.map(({model})=>model.id));
 const [protect,setProtect]=useState<Record<string,string>>({});
 const [omit,setOmit]=useState(false);
 const [filter,setFilter]=useState('');
 const name=(id:string)=>{const m=portfolio.models.find(x=>x.model.id===id)!.model;return m.name+' / '+m.variant;};
 const targets=order.map(modelId=>({modelId,units:portfolio.models.find(x=>x.model.id===modelId)!.units,protect:Number(protect[modelId]||0)}));
 const invalid=targets.some(row=>!Number.isInteger(row.protect)||row.protect<0||row.protect>row.units);
 let report:ReturnType<typeof materialCoverage>|undefined;
 try{if(!invalid)report=materialCoverage(targets,portfolio.grossLeaf,stock,omit);}
 catch{return <p role="alert">Per-drone component rates could not be verified. Recheck BOM precision before using this estimate.</p>;}
 const move=(i:number,step:number)=>{const a=order.slice();a.splice(i+step,0,...a.splice(i,1));setOrder(a);};
 const scenario=omit?'Unique parts only':'All component requirements';
 function download(){
  if(!report)return;
  const context=[portfolio.scope.legalEntityId,portfolio.scope.siteId,portfolio.scope.warehouseId,portfolio.asOf,scenario];
  const rows=report.rows.map((r,i)=>[...context,String(i+1),name(r.modelId),String(portfolio.models.find(x=>x.model.id===r.modelId)!.model.revision),String(r.units),String(r.protect),r.assessed?String(r.protectedKits):'Unknown',r.assessed?String(r.covered):'Unknown',r.assessed?r.limiter:'No unique parts']);
  downloadWorkbook('HFT-material-coverage',['Company','Site','Warehouse','As of','Scenario','Priority','Model','Revision','Target','Protect first','Protected kits','Kits covered on included parts','Limiting item'],rows);
 }
 const selected=filter?portfolio.grossLeaf.filter(r=>r.contributions.some(c=>c.modelId===filter)):portfolio.grossLeaf;
 const selectedKeys=new Set(selected.map(p=>JSON.stringify([p.itemCode,p.productVersion,p.uom])));
 const filtered=report?.balances.filter(p=>selectedKeys.has(JSON.stringify([p.code,p.version,p.uom])));
 return <section className={styles.box} aria-label="Priority and shared parts">
  <div className={s.actions}><h3>Component coverage by priority</h3><button type="button" disabled={!report} onClick={download}>Export priorities to Excel</button></div>
  <p>Move a model up to give it first use of the stock. Protect a number of kits for another model before the rest is allocated. No stock is reserved or posted.</p>
  <label className={s.check}><input type="checkbox" checked={omit} onChange={e=>setOmit(e.target.checked)}/>Exclude parts shared by the selected models {report?'('+report.shared+')':''}</label>
  {omit&&<p role="status"><strong>Partial comparison.</strong> Shared parts are ignored. A model with no unique parts has no estimate.</p>}
  {invalid&&<p role="alert">Protect a whole number between zero and each model’s target.</p>}
  {targets.map(({modelId,units},i)=>{const r=report?.rows[i],label=name(modelId);
   return <div key={modelId} className={styles.row}>
    <div className={styles.controls}><button type="button" aria-label={'Move up '+label} disabled={i===0} onClick={()=>move(i,-1)}>↑</button><button type="button" aria-label={'Move down '+label} disabled={i===targets.length-1} onClick={()=>move(i,1)}>↓</button></div>
    <strong>{i+1}. {label}</strong>
    <label>Protect first<input type="number" min={0} max={units} step="1" value={protect[modelId]??''} placeholder="0" onChange={e=>setProtect({...protect,[modelId]:e.target.value})}/></label>
    {r?.assessed?<div><progress max={units} value={r.covered} aria-label={label+' material coverage'}/><b>{r.covered} / {units} kits</b>
     <small>{r.limiter?'Limited by '+r.limiter:'Target covered'}{r.protectedKits<r.protect?' · Only '+r.protectedKits+' protected':''}</small></div>:<span>Unavailable</span>}
   </div>;})}
  <p>Based on unreserved GOOD stock and component requirements for new builds. Finished assemblies are separate. Stock age and new versus used condition are unavailable in this source.</p>
  {report&&<details><summary>Allocation by component</summary>
   <label>Show parts for<select value={filter} onChange={e=>setFilter(e.target.value)}><option value="">All selected models</option>{order.map(id=><option key={id} value={id}>{name(id)}</option>)}</select></label>
   <p>Quantities show total use across all selected models.</p>
   <div className={s.tableWrap}><table><thead><tr>{['Item / version','Unit','Scope','Available','Used','Left'].map(h=><th key={h}>{h}</th>)}</tr></thead>
   <tbody>{filtered?.map(r=><tr key={JSON.stringify([r.code,r.version,r.uom])}><td>{r.code} / {r.version}</td><td>{r.uom}</td><td>{r.excluded?'Excluded':r.shared?'Shared':'Unique'}</td><td>{r.initial}</td><td>{r.used}</td><td>{r.remaining}</td></tr>)}</tbody></table></div>
  </details>}
 </section>;
}
