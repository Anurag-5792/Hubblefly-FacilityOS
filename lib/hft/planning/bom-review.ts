import {parseQuantity,formatQuantity} from '../domain/quantity.ts';
import {validLiteralUom} from '../domain/uom.ts';
import type {Comparisons,Candidate} from './catalogue-match.ts';
import {BOM_LINE_LIMIT} from './bom-limits.ts';

export type ReviewItem={itemCode:string;description:string|null;uom:string;versionCode:string;tracking:string};
export type ReviewRevision={revisionId:string;bomId:string;revision:number;subjectKind:'DRONE'|'SFG';droneModelId:string|null;itemCode:string|null;versionCode:string|null;active:boolean;latest:boolean;modelIds:string[]};
export type ReviewDirectory={comparisons?:Comparisons;models:{modelId:string;name:string;variant:string}[];items:ReviewItem[];revisions:ReviewRevision[]};
export type DraftLine={itemCode:string;versionCode:string;quantity:string;uom:string;childRevisionId:string|null};
export type Selection={version?:string;child?:string};
export const reviewColumns=['E','F','G','H','I','J'] as const;
export const reviewHeader=['Component name','Item code','Size or variant','Unit',...reviewColumns,'Decision'];
const codePattern=/^[A-Za-z0-9][A-Za-z0-9._:-]{1,127}$/;
export function readReviewMatrix(matrix:string[][]){
 const head=matrix[1]??[];
 const models=reviewColumns.map((_,i)=>head[i+4]?.trim());
 if(reviewHeader.some((title,i)=>(i<4||i===10)&&head[i]?.trim()!==title)||
  models.some(x=>!x||x.length>100)||new Set(models.map(x=>x.toLowerCase())).size!==6||
  head[31]?.trim()!=='Verify before use')throw Error('Use the complete BOM review sheet. Keep row 2 and the six model columns in E to J.');
 const rows=[];
 for(let i=2;i<matrix.length;i++){
  const r=matrix[i]??[],cell=(j:number)=>r[j]??'';
  if(!r.slice(0,11).some(v=>v!==''))continue;
  if(i>=BOM_LINE_LIMIT+2)throw Error('The review has more than 200 rows. No lines were imported.');
  const spec=r.slice(15,30).map((v,j)=>v?head[j+15]+' '+v:'').filter(Boolean).join(' · ');
  rows.push({row:i+1,name:cell(0),code:cell(1),size:cell(2),uom:cell(3),decision:cell(10),spec,attributes:Array.from({length:15},(_,k)=>cell(15+k)),
   quantities:reviewColumns.map((_,j)=>cell(j+4)),notes:cell(12),opening:cell(13),check:cell(31)});
 }
 if(!rows.length)throw Error('No component rows found on BOM review.');
 const active=rows.filter(r=>r.decision!=='Exclude');
 const codes=[...new Set(active.map(r=>r.code).filter(c=>codePattern.test(c)))];
 return {rows,models,codes};
}
export type ReviewSheet=ReturnType<typeof readReviewMatrix>;
export function validateReview(sheet:ReviewSheet,dir:ReviewDirectory,index:number,modelId:string,choices:Record<number,Selection>={}){
 if(!Number.isInteger(index)||index<0||index>=6)throw Error('Choose a model from the workbook.');
 const selected=dir.models.find(m=>m.modelId===modelId);
 const previous=dir.revisions.filter(r=>r.subjectKind==='DRONE'&&r.droneModelId===modelId&&r.latest);
 const included=sheet.rows.filter(x=>x.decision!=='Exclude');
 const seen=new Map<string,number[]>();
 for(const r of included)if(r.code)seen.set(r.code,[...seen.get(r.code)??[],r.row]);
 const lines:DraftLine[]=[];
 const rows=included.filter(r=>r.quantities[index]!==''||!r.quantities.some(Boolean)).map(r=>{
  const q=r.quantities[index],issues:string[]=[],entry=choices[r.row],cell=reviewColumns[index]+r.row;
  if(!r.name.trim())issues.push('A'+r.row+' needs a component name.');
  if(!r.quantities.some(Boolean))issues.push('Assign a model in E–J or exclude this row.');
  if(r.decision!=='Keep')issues.push('K'+r.row+' needs a Keep or Exclude decision.');
  if(r.check.trim())issues.push('AF'+r.row+' · '+r.check);
  const check=dir.comparisons?.get(r.row);
  if(check)issues.push(...check.conflicts);
  const others=seen.get(r.code)?.filter(n=>n!==r.row);
  if(others?.length)issues.push('Code also used on row '+others.join(', ')+'. Confirm a separate code or consolidate the rows.');
  const versions=dir.items.filter(v=>v.itemCode===r.code);
  const item=versions.length===1?versions[0]:versions.find(v=>v.versionCode===entry?.version);
  if(!codePattern.test(r.code))issues.push('B'+r.row+' needs a valid item code.');
  else if(!versions.length)issues.push('No active catalogue match for '+r.code+'.');
  else if(!item)issues.push('Choose the exact stock version.');
  if(!validLiteralUom(r.uom))issues.push('Check unit in D'+r.row+'.');
  else if(item&&item.uom!==r.uom)issues.push('D'+r.row+' is '+r.uom+'. The catalogue uses '+item.uom+'. Verify the quantity and unit.');
  let qty=0n;
  if(q){
   try{if(q.length<=32)qty=parseQuantity(q);}catch{/* Report the source cell below. */}
   if(qty<=0n)issues.push(cell+' needs a positive quantity with up to six decimal places.');
   else if(item?.tracking.includes('SERIAL')&&qty%1000000n)issues.push(cell+' must be a whole number for a serial-tracked item.');
  }
  const assemblies=item?dir.revisions.filter(a=>a.subjectKind==='SFG'&&a.itemCode===item.itemCode&&a.versionCode===item.versionCode):[];
  const eligible=assemblies.filter(a=>a.active&&a.modelIds.includes(modelId));
  const child=eligible.find(a=>a.revisionId===entry?.child);
  if(assemblies.length&&!child)issues.push(!selected?'Choose the target drone to verify assembly revisions.':eligible.length?'Select an active assembly revision.':'No active assembly revision applies to this model.');
  if(!issues.length&&item&&qty>0n)lines.push({itemCode:item.itemCode,versionCode:item.versionCode,uom:item.uom,quantity:formatQuantity(qty),childRevisionId:child?.revisionId??null});
  return {...r,cell,q,issues,suggestions:check?.suggestions??[],item,versions,eligible,child};
 });
 const blocked=rows.filter(r=>r.issues.length>0).length;
 const ready=!!selected&&previous.length<=1&&rows.length>0&&lines.length===rows.length&&!blocked;
 return {rows,blocked,ready,previous:previous[0]??null,lines:ready?lines:[],selected,excluded:sheet.rows.filter(r=>r.decision==='Exclude'&&r.quantities[index]!=='').length};
}
const comparisonHeaders=['Possible active codes · review only','Catalogue details and versions','Shared terms','Still to verify'];
function comparisonCells(items:Candidate[]=[]){
 return [items.map(x=>x.code).join(', '),...([
  (x:Candidate)=>x.description+' / '+x.versions.join(', ')+' '+x.details,
  (x:Candidate)=>x.shared,(x:Candidate)=>x.verify
 ]).map(describe=>items.map(x=>x.code+' · '+describe(x)).join(' | '))];
}
export function reviewExport(sheet:ReviewSheet,report:ReturnType<typeof validateReview>,index:number){
 return {headers:['Model','Sheet row','Quantity cell','Component','Variant','Item code','Unit','Quantity','Decision','Opening rows','Catalogue name','Version','Assembly revision','Result','Action','Notes','Specifications',...comparisonHeaders],
  rows:report.rows.map(r=>[sheet.models[index],String(r.row),r.cell,r.name,r.size,r.code,r.uom,r.q,r.decision,r.opening,r.item?.description??'',r.item?.versionCode??'',r.child?String(r.child.revision):'',r.issues.length?'Check':'Matched',r.issues.join(' '),r.notes,r.spec,...comparisonCells(r.suggestions)])};
}


// A row per source entry keeps similar descriptions and reused codes separate.
export function catalogueGaps(sheet:ReviewSheet,dir:ReviewDirectory){
 const active=new Set(dir.items.map(x=>x.itemCode));
 const absent=sheet.rows.filter(r=>r.decision!=='Exclude'&&!active.has(r.code));
 const headers=['BOM row','Proposed code','Component','Size or variant','BOM unit','Workbook models','Decision','Opening rows','Other rows with this code','What to confirm','Specifications from review','Verification note','Reviewer notes',...comparisonHeaders];
 const rows=absent.map(r=>{
  const duplicates=sheet.rows.filter(other=>r.code&&other.row!==r.row&&other.code===r.code&&other.decision!=='Exclude').map(x=>x.row);
  const question=!codePattern.test(r.code)?'Confirm the item code.':duplicates.length?'Resolve shared codes and variants before setting up a stock version.':'Check for an existing item and verify its tracking, unit and stock version.';
  return [String(r.row),r.code,r.name,r.size,r.uom,sheet.models.filter((_,i)=>r.quantities[i]!=='').join(', '),r.decision,r.opening,duplicates.join(', '),question,r.spec,r.check,r.notes,...comparisonCells(dir.comparisons?.get(r.row)?.suggestions)];
 });
 return {headers,rows,count:sheet.codes.filter(code=>!active.has(code)).length};
}
