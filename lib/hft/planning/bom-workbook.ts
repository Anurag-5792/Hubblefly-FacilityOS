import {reviewWorkbookXml} from '../masters/p3-xlsx-transfer.ts';
import {readReviewMatrix} from './bom-review.ts';
import {BOM_LINE_LIMIT} from './bom-limits.ts';

function xml(source:string|undefined,root:string){
 if(!source||/<!DOCTYPE|<!ENTITY/i.test(source))throw Error('Invalid Excel workbook structure.');
 const doc=new DOMParser().parseFromString(source,'application/xml');
 if(doc.documentElement.localName!==root||doc.getElementsByTagName('parsererror').length)throw Error('Unable to read the Excel workbook.');
 return doc;
}
const all=(node:Document|Element,name:string)=>Array.from(node.getElementsByTagNameNS('*',name));
function text(node:Element){
 return all(node,'t').filter(t=>t.parentElement?.localName!=='rPh').map(t=>t.textContent??'').join('');
}

/** Only the review tab is authoritative. Never execute formulas or follow workbook URLs. */
export async function reviewFromXlsx(data:Uint8Array){
 const files=await reviewWorkbookXml(data);
 const book=xml(files.get('xl/workbook.xml'),'workbook');
 const sheets=all(book,'sheet').filter(s=>s.getAttribute('name')==='BOM review');
 if(sheets.length!==1)throw Error('Select the complete Excel workbook with one tab named BOM review.');
 const id=sheets[0].getAttributeNS('http://schemas.openxmlformats.org/officeDocument/2006/relationships','id');
 const links=all(xml(files.get('xl/_rels/workbook.xml.rels'),'Relationships'),'Relationship').filter(r=>r.getAttribute('Id')===id);
 const target=links[0]?.getAttribute('Target')??'';
 if(!id||links.length!==1||links[0].getAttribute('TargetMode')==='External'||!links[0].getAttribute('Type')?.endsWith('/worksheet')||
  !/^(?:\/?xl\/)?worksheets\/sheet\d+\.xml$/.test(target))throw Error('The BOM review tab could not be located.');
 const sheet=xml(files.get('xl/'+target.replace(/^\/?xl\//,'')),'worksheet');
 const strings=files.get('xl/sharedStrings.xml');
 const shared=strings?all(xml(strings,'sst'),'si').map(text):[];
 const matrix:string[][]=[],seen=new Set<string>();
 for(const c of all(sheet,'c')){
  const ref=c.getAttribute('r')??'',parts=/^([A-Z]{1,3})([1-9]\d{0,6})$/.exec(ref);
  if(!parts||seen.has(ref)||c.parentElement?.getAttribute('r')!==parts[2])throw Error('Invalid or repeated cell address in BOM review.');
  seen.add(ref);
  const n=Number(parts[2]),j=Array.from(parts[1]).reduce((a,v)=>a*26+v.charCodeAt(0)-64,0)-1;
  // Skip the guide strip, the two calculated columns and the historical snapshot.
  if(n===1||j===11||j===14||j>31)continue;
  const type=c.getAttribute('t')??'n',values=all(c,'v');
  if(all(c,'f').length||values.length>1||!['s','inlineStr','n','str'].includes(type))throw Error('Use a literal value in '+ref+'. Formulas, errors and booleans cannot supply input data.');
  let value=values[0]?.textContent??'';
  if(type==='s'){
   if(!/^\d+$/.test(value)||shared[Number(value)]===undefined)throw Error('Invalid shared string at '+ref+'.');
   value=shared[Number(value)];
  }else if(type==='inlineStr')value=text(c);
  if(value.length>3000)throw Error('Shorten the text in '+ref+'.');
  if(value==='')continue;
  if(n>BOM_LINE_LIMIT+2)throw Error('Data outside the 200 component rows at '+ref+'. Check the full workbook.');
  const row=matrix[n-1]??=Array<string>(32).fill('');
  row[j]=value;
 }
 return readReviewMatrix(matrix);
}
