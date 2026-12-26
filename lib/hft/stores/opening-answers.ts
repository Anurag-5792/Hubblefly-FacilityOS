import {reviewWorkbookXml} from '../masters/p3-xlsx-transfer.ts';
import {traceOpening,traceSheets} from './opening-trace.ts';
import type {VerifiedReview} from './opening-review.ts';

export type AnswerTab={name:string;rows:readonly (readonly string[])[]};
type Reply={sheet:string;source:string;row:number;item:string;values:{field:string;answer:string}[];checks:string[]};
const tabs=['Guide','Exceptions','Movements','Opening','Links'];
const fields=['','Current Stock','','Opening',''];
const canonical=(s:string)=>s.replace(/\r\n?/g,'\n');
function key(sheet:string,row:readonly string[]){
 return sheet==='Links'?JSON.stringify([row[0],row[1]]):row[0];
}
function exact(a:readonly string[],b:readonly string[],until:number){
 for(let i=0;i<until;i++)if(canonical(a[i]??'')!==canonical(b[i]??''))return false;
 return !a.slice(b.length).some(v=>v);
}
export function checkResponses(data:AnswerTab[],review:VerifiedReview,scope:string){
 if(data.length!==tabs.length||data.some((t,n)=>t.name!==tabs[n]))throw Error('Use the original five tabs in the exported order.');
 const selected=data[0].rows.some(r=>r[0]==='Selection'&&r[1]==='Selected movements and possible opening rows');
 const requested=new Set(data[2].rows.slice(1).map(r=>r[0]));
 const linked=selected?traceOpening(review).moves.filter(t=>requested.has(t.id)):undefined;
 if(selected&&!linked?.length)throw Error('The selected movements do not belong to this count.');
 const basis=traceSheets(review,scope,linked);
 const replies:Reply[]=[];
 let empty=0;
 for(const [tabIndex,{rows,name}] of data.entries()){
  const expected=basis[tabIndex],header=expected.rows[0],limit=expected.review.answersFrom??header.length;
  if(!rows.length||!exact(rows[0],header,header.length))throw Error(name+' column headings changed. Use the exported headings.');
  if(name==='Guide'&&!expected.rows.every((r,i)=>rows[i]&&exact(rows[i],r,r.length)))throw Error('The guide, source version or warehouse differs. Use a fresh export for this warehouse.');
  if(rows.length!==expected.rows.length)throw Error(name+' row count changed. Keep all source rows, including unanswered ones.');
  const remaining=new Map(expected.rows.slice(1).map(r=>[key(name,r),r]));
  if(remaining.size!==expected.rows.length-1)throw Error('Repeated identity in '+name+'. Check the source register.');
  for(let n=1;n<rows.length;n++){
   const r=rows[n],id=key(name,r),ref=remaining.get(id);
   if(!ref||!exact(r,ref,limit))throw Error(name+' row '+(n+1)+' has a changed or repeated source value. Edit only the blue answer cells.');
   remaining.delete(id);
   if(limit===header.length)continue;
   const values=header.slice(limit).map((field,i)=>({field,answer:(r[i+limit]??'').trim()})).filter(x=>x.answer);
   if(!values.length){empty++;continue;}
   const source=fields[tabIndex]?fields[tabIndex]+' '+id:id;
   const checks:string[]=[];
   if(!values.some(x=>x.field==='Evidence reference'))checks.push('Add the supporting reference.');
   if(!values.some(x=>x.field!=='Evidence reference'))checks.push('Add the answer.');
   if(name==='Movements'){
    if(ref[11]&&!r[20]?.trim())checks.push('Explain whether the handovers were separate.');
    if(!r[15]?.trim())checks.push('Check the count row or explain why there is no opening.');
   }
   if(name==='Opening'){
    if(ref[8]==='Unclassified'&&!r[22]?.trim())checks.push('Condition still missing.');
    if(ref[10].toLowerCase().includes('serial')&&!r[24]?.trim())checks.push('Include individual serials or cite the original record.');
    if(ref[18].includes('Test identity excluded'))checks.push('Test identity stays excluded.');
   }
   replies.push({sheet:name,source,row:n+1,item:r[name==='Exceptions'?1:name==='Opening'?3:4],values,checks});
  }
 }
 return {selected,replies,empty};
}
function xml(raw:string|undefined,root:string){
 if(!raw||/<!DOCTYPE|<!ENTITY/i.test(raw))throw Error('Invalid Excel document.');
 const d=new DOMParser().parseFromString(raw,'application/xml');
 if(d.documentElement.localName!==root||d.getElementsByTagName('parsererror').length)throw Error('Invalid Excel document.');
 return d;
}
const nodes=(d:Document|Element,tag:string)=>Array.from(d.getElementsByTagNameNS('*',tag));
const content=(d:Element)=>nodes(d,'t').filter(t=>t.parentElement?.localName!=='rPh').map(t=>t.textContent??'').join('');
export async function previewAnswers(bytes:Uint8Array,review:VerifiedReview,scope:string){
 const files=await reviewWorkbookXml(bytes);
 const book=xml(files.get('xl/workbook.xml'),'workbook'),sheets=nodes(book,'sheet');
 const rels=nodes(xml(files.get('xl/_rels/workbook.xml.rels'),'Relationships'),'Relationship');
 const shared=files.has('xl/sharedStrings.xml')?nodes(xml(files.get('xl/sharedStrings.xml'),'sst'),'si').map(content):[];
 const targets=new Set<string>();
 if(sheets.length!==tabs.length)throw Error('Select the complete opening evidence workbook.');
 const data=sheets.map((s,i)=>{
  const name=s.getAttribute('name'),id=s.getAttributeNS('http://schemas.openxmlformats.org/officeDocument/2006/relationships','id');
  const links=rels.filter(r=>r.getAttribute('Id')===id),target=links[0]?.getAttribute('Target')??'';
  const file='xl/'+target.replace(/^\/?xl\//,'');
  if(!name||name!==tabs[i]||!id||links.length!==1||links[0].getAttribute('TargetMode')==='External'||
   !links[0].getAttribute('Type')?.endsWith('/worksheet')||!/^(?:\/?xl\/)?worksheets\/sheet\d+\.xml$/.test(target)||targets.has(file))
   throw Error('Use the original five sheets from Export opening evidence.');
  targets.add(file);
  const doc=xml(files.get(file),'worksheet');
  if(nodes(doc,'f').length||nodes(doc,'formula').length)throw Error('Use plain text in '+name+'. Formulas cannot be checked.');
  const seen=new Set<string>(),rows:string[][]=[];
  for(const c of nodes(doc,'c')){
   const ref=c.getAttribute('r')??'',address=/^([A-Z]{1,2})([1-9]\d{0,4})$/.exec(ref);
   if(!address||seen.has(ref)||c.parentElement?.getAttribute('r')!==address[2])throw Error('Invalid cell reference in '+name+'.');
   seen.add(ref);
   const row=Number(address[2]),col=Array.from(address[1]).reduce((a,v)=>a*26+v.charCodeAt(0)-64,0);
   const type=c.getAttribute('t')??'n',v=nodes(c,'v');
   if(v.length>1||!['s','inlineStr','n','str'].includes(type))throw Error('Use plain text at '+name+' '+ref+'.');
   let value=v[0]?.textContent??'';
   if(type==='s'){
    if(!/^\d+$/.test(value)||shared[Number(value)]===undefined)throw Error('Invalid text at '+name+' '+ref+'.');
    value=shared[Number(value)];
   }else if(type==='inlineStr')value=content(c);
   if(!value)continue;
   if(row>10001||col>40||value.length>4000)throw Error('Unexpected size at '+name+' '+ref+'.');
   const cells=rows[row-1]??=[];
   while(cells.length<col)cells.push('');
   cells[col-1]=value;
  }
  if(Array.from(rows).some(r=>!r))throw Error('Missing row in '+name+'.');
  return {name,rows};
 });
 return checkResponses(data,review,scope);
}
