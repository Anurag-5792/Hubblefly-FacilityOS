'use client';
import {useState} from 'react';
import type {PortfolioResult} from '../../lib/hft/planning/portfolio-demand';
import type {ShortageRow} from '../../lib/hft/planning/direct-plan';
import {materialCoverage,materialKey} from '../../lib/hft/planning/material-coverage';
import {downloadWorkbook} from '../masters/direct/workbook-download';
import s from '../administration.module.css';
import styles from './priority-coverage.module.css';

type Mix=Pick<PortfolioResult,'scope'|'asOf'|'grossLeaf'>&{
 models:{model:Pick<PortfolioResult['models'][number]['model'],'id'|'name'|'variant'|'revision'>;units:number}[];
};
export default function PriorityCoverage({portfolio,stock,example=false}:{portfolio:Mix;stock:ShortageRow[];example?:boolean}){
 const [order,setOrder]=useState(()=>portfolio.models.map(({model})=>model.id));
 const [protect,setProtect]=useState<Record<string,string>>({});
 const [omit,setOmit]=useState(false);
 const [without,setWithout]=useState(false);
 const [shortOnly,setShortOnly]=useState(true);
 const [consumables,setConsumables]=useState(()=>new Set<string>());
 const [filter,setFilter]=useState('');
 const name=(id:string)=>{const m=portfolio.models.find(x=>x.model.id===id)!.model;return m.name+' / '+m.variant;};
 const targets=order.map(modelId=>({modelId,units:portfolio.models.find(x=>x.model.id===modelId)!.units,protect:Number(protect[modelId]||0)}));
 const invalid=targets.some(row=>!Number.isInteger(row.protect)||row.protect<0||row.protect>row.units);
 let report:ReturnType<typeof materialCoverage>|undefined;
 try{if(!invalid)report=materialCoverage(targets,portfolio.grossLeaf,stock,omit,without?consumables:undefined);}
 catch{return <p role="alert">Per-drone component rates could not be verified. Recheck BOM precision before using this estimate.</p>;}
 const move=(i:number,step:number)=>{const a=order.slice();a.splice(i+step,0,...a.splice(i,1));setOrder(a);};
 const scenario=(example?'SIMULATION · ':'')+(omit?'Unique parts only':'All component requirements')+(without?' · excluding marked consumables':' · including consumables');
 function download(){
  if(!report)return;
  const context=[portfolio.scope.legalEntityId,portfolio.scope.siteId,portfolio.scope.warehouseId,portfolio.asOf,scenario];
  const rows=report.rows.map((r,i)=>[...context,String(i+1),name(r.modelId),String(portfolio.models.find(x=>x.model.id===r.modelId)!.model.revision),String(r.units),String(r.protect),r.assessed?String(r.protectedKits):'Unknown',r.assessed?String(r.covered):'Unknown',r.assessed?r.limiter:'No unique parts']);
  downloadWorkbook('HFT-material-coverage',['Company','Site','Warehouse','As of','Scenario','Priority','Model','Revision','Target','Protect first','Protected kits','Kits covered on included parts','Limiting item'],rows);
 }
 const selected=filter?portfolio.grossLeaf.filter(r=>r.contributions.some(c=>c.modelId===filter)):portfolio.grossLeaf;
 const selectedKeys=new Set(selected.map(p=>JSON.stringify([p.itemCode,p.productVersion,p.uom])));
 const filtered=report?.balances.filter(p=>selectedKeys.has(JSON.stringify([p.code,p.version,p.uom])));
 const demand=new Map(stock.map(p=>[materialKey(p),p]));
 const lines=report?.balances.map(p=>{
  const key=JSON.stringify([p.code,p.version,p.uom]);
  return {...p,key,...demand.get(key)!};
 })??[];
 const gaps=lines.filter(p=>!p.excluded&&p.shortage!=='0');
 const total=report?.rows.every(r=>r.assessed)?report.rows.reduce((n,r)=>n+r.covered,0):null;
 const target=targets.reduce((n,r)=>n+r.units,0);
 const mixed=report?.mixed;
 const context=portfolio.models.map(x=>name(x.model.id)+' × '+x.units).join(', ');
 function exportNeeds(){
  downloadWorkbook('HFT-mix-requirements',['Warehouse','Snapshot','Mix','Scenario','Item','Version','Unit','Shared','Consumable','Included','Required (full plan)','Available','Gap (full plan)','Scenario gap'],
   lines.map(p=>[portfolio.scope.warehouseId,portfolio.asOf,context,scenario,p.code,p.version,p.uom,p.shared?'Yes':'No',consumables.has(p.key)?'Yes':'No',p.excluded?'No':'Yes',p.required,p.available,p.shortage,p.excluded?'Excluded':p.shortage]));
 }
 return <section className={styles.box} aria-label="Priority and shared parts">
  <div className={s.actions}><h3>{example?'Simulation · ':''}Component coverage by priority</h3><button type="button" disabled={!report} onClick={download}>Export priorities to Excel</button></div>
  <div className={styles.metrics} aria-live="polite">
   <div>Max at requested ratio<strong>{mixed?mixed.total.toLocaleString('en-IN'):'—'}</strong>{mixed?order.map((id,i)=>name(id)+' × '+String(mixed.counts[i])).join(' · '):'Requires components for each model'}</div>
   <div>Covered by priority<strong>{total??'—'} / {target}</strong><progress aria-label="Combined plan covered" max={target} value={total??0}/></div>
   <div>Short component lines<strong>{report?gaps.length:'—'}</strong>{mixed?'Ratio limited by '+mixed.limiting.slice(0,2).join(', '):'Review included components'}</div>
  </div>
  {mixed&&<div className={styles.mix} aria-label="Composition of fixed ratio capacity">{mixed.counts.map((n,i)=><span key={order[i]} style={{flex:mixed.ratio[i]}} title={name(order[i])+' × '+n}>{name(order[i])} × {String(n)}</span>)}</div>}
  <label className={s.check}><input type="checkbox" disabled={!consumables.size} checked={without} onChange={e=>setWithout(e.target.checked)}/>Exclude marked consumables ({consumables.size})</label>
  {without&&<p role="status">Partial estimate. Check the marked items under Mark consumables before relying on this scenario.</p>}
  <label className={s.check}><input type="checkbox" checked={omit} onChange={e=>setOmit(e.target.checked)}/>Exclude parts shared by the selected models {report?'('+report.shared+')':''}</label>
  {omit&&<p role="status"><strong>Partial comparison.</strong> Shared parts are ignored. A model with no unique parts has no estimate.</p>}
  {invalid&&<p role="alert">Protect a whole number between zero and each model’s target.</p>}
  <details><summary>Mark consumables for this calculation</summary>
   <label>Paste consumable item codes for this scenario
    <textarea aria-label="Consumable item codes" placeholder="Separate codes with spaces or commas" onChange={e=>{
     const codes=new Set(e.target.value.trim().split(/[\s,]+/));
     const next=new Set(lines.filter(p=>codes.has(p.code)).map(p=>p.key));
     setConsumables(next);if(!next.size)setWithout(false);
    }}/></label>
   <div className={styles.list}>{lines.map(p=><label key={p.key}><input type="checkbox" checked={consumables.has(p.key)} onChange={e=>{const next=new Set(consumables);if(e.target.checked)next.add(p.key);else next.delete(p.key);setConsumables(next);if(!next.size)setWithout(false);}}/> {p.code} / {p.version} · {p.uom}</label>)}</div>
  </details>
  <p>Use arrows to set priority. Protected kits go first. The ratio estimate is independent of priority.</p>
  {targets.map(({modelId,units},i)=>{const r=report?.rows[i],label=name(modelId);
   return <div key={modelId} className={styles.row}>
    <div className={styles.controls}><button type="button" aria-label={'Move up '+label} disabled={i===0} onClick={()=>move(i,-1)}>↑</button><button type="button" aria-label={'Move down '+label} disabled={i===targets.length-1} onClick={()=>move(i,1)}>↓</button></div>
    <strong>{i+1}. {label}</strong>
    <label>Protect first<input type="number" min={0} max={units} step="1" value={protect[modelId]??''} placeholder="0" onChange={e=>setProtect({...protect,[modelId]:e.target.value})}/></label>
    {r?.assessed?<div><progress max={units} value={r.covered} aria-label={label+' material coverage'}/><b>{r.covered} / {units} kits</b>
     <small>{r.limiter?'Limited by '+r.limiter:'Target covered'}{r.protectedKits<r.protect?' · Only '+r.protectedKits+' protected':''}</small></div>:<span>Unavailable</span>}
   </div>;})}
  {report&&<details open><summary>What is needed for this mix · {gaps.length} short</summary>
   <div className={s.actions}><label><input type="checkbox" checked={shortOnly} onChange={e=>setShortOnly(e.target.checked)}/>Show shortages only</label><button type="button" onClick={exportNeeds}>Export mix and component gaps</button></div>
   <div className={styles.list}><table><thead><tr>{['Part / version','Unit','Needed','Available','Short','Use'].map(h=><th key={h}>{h}</th>)}</tr></thead>
    <tbody>{(shortOnly?gaps:lines.filter(p=>!p.excluded)).map(p=><tr key={p.key}><td>{p.code} / {p.version}</td><td>{p.uom}</td><td>{p.required}</td><td>{p.available}</td><td><strong>{p.shortage}</strong></td><td>{p.shared?'Common':'Unique'}{consumables.has(p.key)?' · Consumable':''}</td></tr>)}</tbody></table></div>
   {shortOnly&&!gaps.length&&<p>{total===null?'Insufficient included parts for an estimate.':'No shortage among included components.'}</p>}
  </details>}
  {example?<p>Illustrative quantities only. No connection to warehouse balances.</p>:<p>Based on unreserved GOOD stock and component requirements for new builds. Finished assemblies are separate. Stock age and new versus used condition are unavailable in this source.</p>}
  {report&&<details><summary>Allocation by component</summary>
   <label>Show parts for<select value={filter} onChange={e=>setFilter(e.target.value)}><option value="">All selected models</option>{order.map(id=><option key={id} value={id}>{name(id)}</option>)}</select></label>
   <p>Quantities show total use across all selected models.</p>
   <div className={s.tableWrap}><table><thead><tr>{['Item / version','Unit','Scope','Available','Used','Left'].map(h=><th key={h}>{h}</th>)}</tr></thead>
   <tbody>{filtered?.map(r=><tr key={JSON.stringify([r.code,r.version,r.uom])}><td>{r.code} / {r.version}</td><td>{r.uom}</td><td>{r.excluded?'Excluded':r.shared?'Shared':'Unique'}</td><td>{r.initial}</td><td>{r.used}</td><td>{r.remaining}</td></tr>)}</tbody></table></div>
  </details>}
 </section>;
}
