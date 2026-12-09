import {directWorkbookExport,XLSX_MIME} from '../../../lib/hft/masters/p3-xlsx-transfer';
export function downloadWorkbook(name:string,headers:readonly string[],rows:readonly (readonly string[])[]){
 const bytes=directWorkbookExport(headers,rows),copy=new Uint8Array(bytes.length);copy.set(bytes);
 const url=URL.createObjectURL(new Blob([copy.buffer],{type:XLSX_MIME}));const a=document.createElement('a');a.href=url;a.download=name+'.xlsx';a.click();URL.revokeObjectURL(url);
}
