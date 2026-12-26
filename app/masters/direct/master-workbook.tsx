'use client';
import {useRef,useState} from 'react';
import {directImportTemplate,readDirectImportMatrix,MAX_XLSX_INPUT} from '../../../lib/hft/masters/p3-xlsx-transfer';
import {workbookColumns as importColumns,inspectDirectWorkbook,workbookDisplayValue,validateOpeningWorkbookRow,type WorkbookDiagnostic,type WorkbookKind,type WorkbookRow,type ImportScope,type StockCatalogItem} from '../../../lib/hft/masters/direct-workbook';
import s from '../../administration.module.css';
import {downloadWorkbook} from './workbook-download';
type Props={kind:'ITEM'|'SUPPLIER'|'LOCATION'|'OPENING';scope:ImportScope;disabled:boolean;save:(command:Record<string,string>)=>Promise<boolean>;onRunning?:(running:boolean)=>void;onCommitted?:()=>void};
export default function MasterWorkbook({kind,scope,disabled,save,onRunning,onCommitted}:Props){
 const [mode,setMode]=useState<WorkbookKind>(kind),[rows,setRows]=useState<WorkbookRow[]>([]),[errors,setErrors]=useState<WorkbookDiagnostic[]>([]),[message,setMessage]=useState(''),[states,setStates]=useState<Record<number,string>>({}),[running,setRunning]=useState(false),[page,setPage]=useState(0);
 const lock=useRef(false),loaded=useRef(0);
 function audit(){
  const flagged=new Map(errors.map(e=>[e.row,e.error]));
  const summary=rows.map(row=>[String(row.row),flagged.get(row.row)??states[row.row]??(errors.length?'Not submitted':'Ready for review'),row.command.requestId,scope.hostEntity,scope.hostSite,scope.hostWarehouse,...importColumns[mode].map(col=>workbookDisplayValue(row,col))]);
  const listed=new Set(rows.map(r=>r.row));
  for(const e of errors)if(!listed.has(e.row))summary.push([String(e.row),e.error,'',scope.hostEntity,scope.hostSite,scope.hostWarehouse,...importColumns[mode].map((_,i)=>e.values[i]??'')]);
  summary.sort((a,b)=>Number(a[0])-Number(b[0]));
  downloadWorkbook('HFT-'+mode+'-review',['Excel row','Result or reason','Request reference','Company','Site','Warehouse',...importColumns[mode]],summary);
 }
 function template(){const bytes=directImportTemplate(importColumns[mode]);const buffer=new Uint8Array(bytes.length);buffer.set(bytes);const url=URL.createObjectURL(new Blob([buffer.buffer],{type:'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'}));const a=document.createElement('a');a.href=url;a.download='hft-os-'+mode.toLowerCase().replaceAll('_','-')+'.xlsx';a.click();URL.revokeObjectURL(url);}
 async function load(file:File){
  if(lock.current||disabled)return;const id=++loaded.current;setRows([]);setErrors([]);setStates({});setPage(0);setMessage('Validating workbook…');setRunning(true);onRunning?.(true);lock.current=true;
  try{
   if(!file.name.toLowerCase().endsWith('.xlsx')||file.size>MAX_XLSX_INPUT)throw Error('Use a bounded .xlsx workbook');
   const matrix=await readDirectImportMatrix(new Uint8Array(await file.arrayBuffer()));
   const inspected=inspectDirectWorkbook(matrix,mode,scope,()=>crypto.randomUUID()),preview=inspected.rows,diagnostics=[...inspected.errors];
   if(mode==='OPENING'){
    const cache=new Map<string,{items:StockCatalogItem[];locations:{locationId:string}[]}>();
    for(const row of preview){
     let catalog=cache.get(row.command.code);
     if(!catalog){
      const r=await fetch('/api/hft/phase1-inventory',{method:'POST',credentials:'same-origin',cache:'no-store',headers:{'Content-Type':'application/json'},body:JSON.stringify({action:'CATALOG',...scope,query:row.command.code})});
      const v=await r.json();if(!r.ok||v.state!=='CATALOG_VERIFIED'||!Array.isArray(v.items)||!Array.isArray(v.locations))throw Error('Current item and location catalog could not be verified');
      catalog={items:v.items,locations:v.locations};cache.set(row.command.code,catalog);
     }
     try{validateOpeningWorkbookRow(row,catalog);}catch(e){diagnostics.push({row:row.row,values:importColumns[mode].map(k=>workbookDisplayValue(row,k)),error:e instanceof Error?e.message:'Opening identity invalid'});}
    }
   }
   if(id===loaded.current){setRows(preview);setErrors(diagnostics.sort((a,b)=>a.row-b.row));setMessage(diagnostics.length?diagnostics.length+' invalid rows. Correct all errors before importing.':preview.length+' rows validated. Review actual source values before importing.');}
  }catch(e){if(id===loaded.current)setMessage(e instanceof Error?e.message:'Workbook invalid');}
  finally{lock.current=false;setRunning(false);onRunning?.(false);}
 }
 async function commit(){
  if(lock.current||disabled||!rows.length||errors.length||Object.keys(states).length)return;
  if(!window.confirm(mode==='OPENING'?'Confirm that every row is an actual unposted, good-condition cut-over quantity for an item without routine stock history in this warehouse, with verified item, UOM, location, batch and serial, and that historical movements are not counted twice. Rows commit separately and stop at the first unconfirmed result.':'Commit these actual workbook rows to the selected workspace? Rows commit separately; the import stops at the first unconfirmed result.'))return;
  lock.current=true;setRunning(true);onRunning?.(true);
  let count=0;
  try{
   for(const row of rows){
    setStates(x=>({...x,[row.row]:'Submitting'}));
    let confirmed=false;
    try{confirmed=await save(row.command);}catch{confirmed=false;}
    setStates(x=>({...x,[row.row]:confirmed?'Committed':'Stopped — check original result'}));
    if(!confirmed){setMessage('Stopped at Excel row '+row.row+'. '+count+' earlier rows committed. Do not repeat an unconfirmed row; use original-result reconciliation. Reload a workbook containing only remaining verified unposted rows.');return;}
    count++;setMessage(count+' / '+rows.length+' rows committed and confirmed.');
   }
   setMessage(count+' rows committed and read back from the database.');
  }finally{lock.current=false;setRunning(false);onRunning?.(false);if(count>0)onCommitted?.();}
 }
 return <section className={s.stack+' '+s.workbookPanel}><h3>{kind==='OPENING'?'Opening stock workbook':'Excel master import'}</h3>
 <p>Use the exact template headers, actual source values and text-formatted identifiers. Maximum 500 data rows per workbook (subject to file size limits). Each row is committed separately through the normal authorized operation; no automatic retries.</p>
 {kind==='ITEM'&&<label>Import type<select disabled={running||disabled} value={mode} onChange={e=>{setMode(e.target.value as WorkbookKind);setPage(0);setRows([]);setErrors([]);setStates({});setMessage('');}}><option value="ITEM">New item masters</option><option value="ITEM_VERSION">Stock identities for existing items</option></select></label>}
 {mode==='ITEM'&&<p>Make, model and manufacturer part number are optional. Enter each dimension or rating with a unit. Use <strong>Length = 35 mm | Width = 20 mm</strong> or <strong>Current = 40 A | Voltage = 24 V | Power = 500 W</strong>. For batteries, enter <strong>Battery</strong> in componentType. Use the chemistry, cell configuration, nominal voltage, capacity, capacity unit (Ah or mAh), continuous C and burst C columns. Add text such as Connector = XT60 under otherProperties. Leave unknown values blank. The original four-column template is also supported.</p>}
 {mode==='ITEM_VERSION'&&<p>Supply the current item master version, exact identity code, STOCK or STOCK_REVISION type, and DRAFT or ACTIVE state. For ordinary items use STOCK for both identity code and type.</p>}
 <div className={s.actions}><button type="button" disabled={running} onClick={template}>Download blank Excel template</button><label>Actual source workbook<input type="file" accept=".xlsx" disabled={running||disabled} onChange={e=>{const f=e.target.files?.[0];e.target.value='';if(f)void load(f);}}/></label></div>
 <div className={s.notice} role="status" aria-busy={running}>{message||'Download the template, then choose a completed source workbook.'}{running&&rows.length>0&&<progress aria-label="Confirmed workbook rows" value={Object.values(states).filter(v=>v==='Committed').length} max={rows.length}/>}</div>
 {(rows.length>0||errors.length>0)&&<button type="button" disabled={running} onClick={audit}>Export row results and reasons</button>}
 {errors.length>0&&<><h4>Workbook errors ({errors.length})</h4><button type="button" onClick={()=>downloadWorkbook('HFT-OS-import-validation-errors',['excel_row','error',...importColumns[mode]],errors.map(e=>[String(e.row),e.error,...importColumns[mode].map((_,i)=>e.values[i]??'')]))}>Download validation errors</button><div className={s.tableWrap}><table><thead><tr><th>Row</th><th>Error</th></tr></thead><tbody>{errors.map(e=><tr key={e.row}><td>{e.row}</td><td>{e.error}</td></tr>)}</tbody></table></div></>}
 {rows.length>0&&<><div className={s.tableWrap}><table><thead><tr><th>Excel row</th>{importColumns[mode].map(c=><th key={c}>{c}</th>)}<th>Result</th><th>Request reference</th></tr></thead><tbody>{rows.slice(page*50,page*50+50).map(r=><tr key={r.row}><td>{r.row}</td>{importColumns[mode].map(c=><td key={c}>{workbookDisplayValue(r,c)}</td>)}<td>{errors.find(e=>e.row===r.row)?.error??states[r.row]??(errors.length?'Not submitted':'Ready')}</td><td><small>{r.command.requestId}</small></td></tr>)}</tbody></table></div><div className={s.actions}><button type="button" disabled={page===0} onClick={()=>setPage(p=>p-1)}>Previous rows</button><span>{page*50+1}–{Math.min(rows.length,(page+1)*50)} of {rows.length}</span><button type="button" disabled={(page+1)*50>=rows.length} onClick={()=>setPage(p=>p+1)}>Next rows</button></div><button type="button" className={s.primary} disabled={running||disabled||errors.length>0||Object.keys(states).length>0} onClick={()=>void commit()}>Import {rows.length} validated rows</button><button type="button" disabled={running||!Object.keys(states).length} onClick={()=>downloadWorkbook('HFT-OS-import-results',['excel_row','result','request_id','company','site','warehouse',...importColumns[mode]],rows.map(r=>[String(r.row),states[r.row]??'Not submitted',r.command.requestId,scope.hostEntity,scope.hostSite,scope.hostWarehouse,...importColumns[mode].map(k=>workbookDisplayValue(r,k))]))}>Download import results</button></>}
 </section>;
}
