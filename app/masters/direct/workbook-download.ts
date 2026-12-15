import {directWorkbookExport,XLSX_MIME} from '../../../lib/hft/masters/p3-xlsx-transfer';
export function downloadWorkbook(name:string,headers:readonly string[],rows:readonly (readonly string[])[]){
 downloadBookBytes(name,directWorkbookExport(headers,rows));
}
export function downloadBookBytes(name:string,bytes:Uint8Array){
 const copy=new Uint8Array(bytes.length);copy.set(bytes);
 const url=URL.createObjectURL(new Blob([copy.buffer],{type:XLSX_MIME}));const a=document.createElement('a');a.href=url;a.download=name+'.xlsx';a.click();URL.revokeObjectURL(url);
}
