'use client';
import {useState} from 'react';
import {manualFields,prepareLine,type Line,type PreparedLine} from '../../../lib/hft/stores/multiline-draft.ts';
import type {ScanMode} from '../../../lib/hft/stores/registered-scan.ts';
import type {ScanScope} from '../../../lib/hft/stores/scan-draft.ts';
import styles from './identity.module.css';
const names:Readonly<Record<string,string>>={quantity:'Actual quantity',qcState:'Recorded QC state (not approval)',qcEvidenceId:'Existing QC evidence ID',receiptKey:'Receipt key',workOrderId:'Work order (optional)',fragmentId:'Issue fragment ID',purpose:'Issue purpose',returnLineKey:'Return line key',originalIssueId:'Original issue command UUID',inspectionEvidenceId:'Independent inspection evidence ID',inspectedCondition:'Inspected condition',reason:'Transfer reason',lineId:'Count line ID',condition:'Observed condition',inventoryState:'Count category',evidenceId:'Count evidence ID'};
const options:Readonly<Record<string,readonly string[]>>={qcState:['PENDING','ACCEPTED','REJECTED'],inspectedCondition:['GOOD','DAMAGED','QUARANTINE'],condition:['GOOD','DAMAGED','QUARANTINE'],inventoryState:['LOOSE','INSTALLED_WIP','QUARANTINE','OTHER']};
type Props={lines:readonly Line[];scope:ScanScope;mode:ScanMode;disabled:boolean;selected:string;onSelect:(id:string)=>void;onAdd:()=>void;onRemove:(id:string)=>void;onEdit:(id:string,key:string,value:string)=>void};
function LineCard({line,index,props}:{line:Line;index:number;props:Props}){
 const [checked,setChecked]=useState<{line:Line;result?:PreparedLine;error?:string}|null>(null);
 const result=checked?.line===line?checked:null;
 const validate=()=>{try{setChecked({line,result:prepareLine(line,props.scope,props.mode)});}catch(e){setChecked({line,error:e instanceof Error?e.message:'HF103_PREPARATION_INVALID'});}};
 return <article className={styles.line} aria-label={'Transaction line '+(index+1)}>
  <div className={styles.lineHead}><strong>Line {index+1}</strong><button type="button" disabled={props.disabled} aria-pressed={props.selected===line.id} onClick={()=>props.onSelect(line.id)}>Select line {index+1}</button><button type="button" disabled={props.disabled} onClick={()=>{if(window.confirm('Discard only this unposted draft line?'))props.onRemove(line.id);}}>Remove line {index+1}</button></div>
  <dl className={styles.fields}>{Object.entries(line.resolved).map(([key,value])=><div key={key}><dt>{key}</dt><dd>{value}</dd></div>)}</dl>
  {!Object.keys(line.resolved).length&&<p>No registered identity scanned for this line.</p>}
  <div className={styles.fields}>{manualFields[props.mode].map(key=>{
   const value=line.resolved[key]??line.manual[key]??'',locked=props.disabled||Object.hasOwn(line.resolved,key);
   return <label key={key}>{names[key]??key}{options[key]?<select disabled={locked} value={value} onChange={e=>props.onEdit(line.id,key,e.target.value)}><option value="">Select recorded value</option>{options[key].map(x=><option key={x}>{x}</option>)}</select>:<input disabled={locked} value={value} maxLength={240} inputMode={key==='quantity'?'decimal':undefined} onChange={e=>props.onEdit(line.id,key,e.target.value)}/>}</label>;
  })}</div>
  <button type="button" disabled={props.disabled} onClick={validate}>Validate line {index+1}</button>
  {result&&<p role="status">{result.result?'Structurally valid — not posted or authorized.':('Incomplete / invalid: '+result.error)}</p>}
 </article>;
}
export default function MultilinePanel(props:Props){
 return <div aria-label="Multiple transaction lines"><p>{props.lines.length} independent draft line(s). Select a line only when a scan is ambiguous. Quantities are entered manually. Drafts are held in this page only.</p>
  <button type="button" disabled={props.disabled||props.lines.length>=50} onClick={props.onAdd}>Add transaction line</button>
  {props.lines.map((line,index)=><LineCard key={line.id} line={line} index={index} props={props}/>)}
 </div>;
}
