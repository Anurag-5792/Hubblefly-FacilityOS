'use client';
import {useRef,useState} from 'react';
import {directImportTemplate,readDirectImportMatrix,MAX_XLSX_INPUT} from '../../../lib/hft/masters/p3-xlsx-transfer';
import {importColumns,previewDirectWorkbook,validateOpeningWorkbookRow,type WorkbookKind,type WorkbookRow,type ImportScope,type StockCatalogItem} from '../../../lib/hft/masters/direct-workbook';
import s from '../../administration.module.css';
type Props={kind:'ITEM'|'SUPPLIER'|'LOCATION'|'OPENING';scope:ImportScope;disabled:boolean;save:(command:Record<string,string>)=>Promise<boolean>;onRunning?:(running:boolean)=>void};
export default function MasterWorkbook({kind,scope,disabled,save,onRunning}:Props){
 const [mode,setMode]=useState<WorkbookKind>(kind),[rows,setRows]=useState<WorkbookRow[]>([]),[message,setMessage]=useState(''),[states,setStates]=useState<Record<number,string>>({}),[running,setRunning]=useState(false);
 const lock=useRef(false),loaded=useRef(0);
 function template(){const bytes=directImportTemplate(importColumns[mode]);const buffer=new Uint8Array(bytes.length);buffer.set(bytes);const url=URL.createObjectURL(new Blob([buffer.buffer],{type:'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'}));const a=document.createElement('a');a.href=url;a.download='hft-os-'+mode.toLowerCase().replaceAll('_','-')+'.xlsx';a.click();URL.revokeObjectURL(url);}
 async function load(file:File){
  if(lock.current||disabled)return;const id=++loaded.current;setRows([]);setStates({});setMessage('Validating workbook…');setRunning(true);onRunning?.(true);lock.current=true;
  try{
   if(!file.name.toLowerCase().endsWith('.xlsx')||file.size>MAX_XLSX_INPUT)throw Error('Use a bounded .xlsx workbook');
   const matrix=await readDirectImportMatrix(new Uint8Array(await file.arrayBuffer()));
   const preview=previewDirectWorkbook(matrix,mode,scope,()=>crypto.randomUUID());
   if(mode==='OPENING'){
    const cache=new Map<string,{items:StockCatalogItem[];locations:{locationId:string}[]}>();
    for(const row of preview){
     let catalog=cache.get(row.command.code);
     if(!catalog){
      const r=await fetch('/api/hft/phase1-inventory',{method:'POST',credentials:'same-origin',cache:'no-store',headers:{'Content-Type':'application/json'},body:JSON.stringify({action:'CATALOG',...scope,query:row.command.code})});
      const v=await r.json();if(!r.ok||v.state!=='CATALOG_VERIFIED'||!Array.isArray(v.items)||!Array.isArray(v.locations))throw Error('Current item and location catalog could not be verified');
      catalog={items:v.items,locations:v.locations};cache.set(row.command.code,catalog);
     }
     validateOpeningWorkbookRow(row,catalog);
    }
   }
   if(id===loaded.current){setRows(preview);setMessage(preview.length+' rows validated. Review actual source values before importing.');}
  }catch(e){if(id===loaded.current)setMessage(e instanceof Error?e.message:'Workbook invalid');}
  finally{lock.current=false;setRunning(false);onRunning?.(false);}
 }
 async function commit(){
  if(lock.current||disabled||!rows.length||Object.keys(states).length)return;
  if(!window.confirm('Commit these actual workbook rows to the selected workspace? Rows commit separately; the import stops at the first unconfirmed result.'))return;
  lock.current=true;setRunning(true);onRunning?.(true);
  let count=0;
  try{
   for(const row of rows){
    setStates(x=>({...x,[row.row]:'Submitting'}));
    let confirmed=false;
    try{confirmed=await save(row.command);}catch{confirmed=false;}
    setStates(x=>({...x,[row.row]:confirmed?'Committed':'Stopped — check original result'}));
    if(!confirmed){setMessage('Stopped at Excel row '+row.row+'. '+count+' earlier rows committed. Do not repeat an unconfirmed row; use original-result reconciliation. Reload a workbook containing only remaining verified unposted rows.');return;}
    count++;
   }
   setMessage(count+' rows committed and read back from the database.');
  }finally{lock.current=false;setRunning(false);onRunning?.(false);}
 }
 return <section className={s.stack}><h3>{kind==='OPENING'?'Opening stock workbook':'Excel master import'}</h3>
 <p>Use the exact template headers, actual source values and text-formatted identifiers. Maximum 50 rows per workbook. Each row is committed separately through the normal authorized operation; no automatic retries.</p>
 {kind==='ITEM'&&<label>Import type<select disabled={running||disabled} value={mode} onChange={e=>{setMode(e.target.value as WorkbookKind);setRows([]);setStates({});setMessage('');}}><option value="ITEM">New item masters</option><option value="ITEM_VERSION">Stock identities for existing items</option></select></label>}
 {mode==='ITEM_VERSION'&&<p>Supply the current item master version, exact identity code, STOCK or STOCK_REVISION type, and DRAFT or ACTIVE state. For ordinary items use STOCK for both identity code and type.</p>}
 <div className={s.actions}><button type="button" disabled={running} onClick={template}>Download blank Excel template</button><label>Actual source workbook<input type="file" accept=".xlsx" disabled={running||disabled} onChange={e=>{const f=e.target.files?.[0];e.target.value='';if(f)void load(f);}}/></label></div>
 <p role="status">{message}</p>{rows.length>0&&<><div className={s.tableWrap}><table><thead><tr><th>Excel row</th>{importColumns[mode].map(c=><th key={c}>{c}</th>)}<th>Result</th></tr></thead><tbody>{rows.map(r=><tr key={r.row}><td>{r.row}</td>{importColumns[mode].map(c=><td key={c}>{r.command[c]}</td>)}<td>{states[r.row]??'Ready'}</td></tr>)}</tbody></table></div><button type="button" className={s.primary} disabled={running||disabled||Object.keys(states).length>0} onClick={()=>void commit()}>Import {rows.length} validated rows</button></>}
 </section>;
}
