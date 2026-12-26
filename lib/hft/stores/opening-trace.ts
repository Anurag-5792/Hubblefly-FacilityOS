import {observationStatus,variantChecks,type OpeningObservation,type MovementReference,type VerifiedReview} from './opening-review.ts';
import {compareOpening} from './opening-comparison.ts';

const clean=(s:string)=>s.trim().toLowerCase().replace(/\s+/g,' ');
const label=(m:MovementReference)=>m.sheet+' '+m.row;
function present(value:string){
 return !['','—','-','?','na','n/a','none'].includes(clean(value));
}
function bin(x:OpeningObservation){
 // A suffix can only narrow the list if the storage type is explicit.
 const [,number]=/(?:^|\/)\s*(?:box|bin)\s*\/\s*([^/]+)$/i.exec(x.location)??[];
 return number&&present(number)?clean(number):'';
}
function candidates(m:MovementReference,all:Map<number,OpeningObservation>){
 if(!m.possible||m.possible==='No opening')return [];
 if(!/^\d+(?:\s*,\s*\d+)*$/.test(m.possible))return [];
 const ids=m.possible.split(',').map(Number);
 const found=ids.map(id=>all.get(id));
 if(found.some(x=>!x)||new Set(ids).size!==ids.length)return [];
 return found as OpeningObservation[];
}
function movement(m:MovementReference,all:Map<number,OpeningObservation>){
 const possible=candidates(m,all),hasBin=present(m.bin);
 const matches=hasBin?possible.filter(x=>bin(x)===clean(m.bin)&&
   (!m.binType||!present(m.binType)||clean(x.location.split('/').at(-2)??'')===clean(m.binType))):[];
 const focus=matches.length===1?matches[0]:!hasBin&&possible.length===1?possible[0]:undefined;
 const status=!possible.length?'No reliable link':hasBin&&!matches.length?'Bin differs':!focus?'Several possible rows':hasBin?'Bin clue':'Single candidate';
 const issues:string[]=[];
 if(!possible.length)issues.push('Check the source reference and any previous balance.');
 if(hasBin&&!matches.length&&possible.length)issues.push('The recorded bin or box differs from the available count references.');
 if(!hasBin)issues.push('No bin or box on movement.');
 if(focus&&m.position&&m.position.split('/').some((p,i)=>{
   const counted=focus.location.split('/')[i];
   return present(p)&&counted&&present(counted)&&clean(p)!==clean(counted);
 }))issues.push('Movement position differs from the count. Verify location before allocation.');
 if(!focus&&possible.length)issues.push('Confirm the actual count row or split using the issue record.');
 if(possible.some(x=>x.tracking.toUpperCase().includes('SERIAL')))issues.push('Confirm the actual serials and original batch.');
 if(focus&&clean(m.unit)!==clean(focus.unit))issues.push('Check unit on original document.');
 if(focus?.test)issues.push('Exclude test identity.');
 return {m,id:label(m),possible,matches,focus,status,issues,related:[] as string[],otherRegister:[] as string[]};
}
export type MovementTrace=ReturnType<typeof movement>;
export function traceOpening(review:VerifiedReview){
 const all=new Map(review.opening.map(x=>[x.row,x]));
 const {mixed}=variantChecks(review.opening);
 const moves=review.movements.map(m=>movement(m,all));
 const byRow=new Map<number,MovementTrace[]>(),byItem=new Map<string,MovementTrace[]>(),byBin=new Map<string,MovementTrace[]>();
 function add<K>(map:Map<K,MovementTrace[]>,key:K,row:MovementTrace){
  const values=map.get(key)??[];values.push(row);map.set(key,values);
 }
 for(const t of moves){
  for(const x of t.possible)add(byRow,x.row,t);
  if(t.m.sheet==='IN')continue;
  const key=JSON.stringify([clean(t.m.name),clean(t.m.size)]);
  add(byItem,key,t);
  if(present(t.m.bin)&&present(t.m.date))add(byBin,JSON.stringify([key,clean(t.m.bin),clean(t.m.date)]),t);
 }
 for(const group of byItem.values()){
  const out=group.filter(t=>t.m.sheet==='Out').map(t=>t.id),hft=group.filter(t=>t.m.sheet==='HFT').map(t=>t.id);
  for(const t of group)t.otherRegister=t.m.sheet==='Out'?hft:out;
 }
 for(const group of byBin.values())if(group.length>1){
  for(const t of group){
     t.related=group.filter(x=>x!==t&&!(t.m.sheet===x.m.sheet&&t.m.separateFrom===x.m.row&&x.m.separateFrom===t.m.row)).map(x=>x.id);
     if(!t.related.length)continue;
   t.issues.unshift('Same item, size, date and bin on other issue records. Check separate handovers before subtracting.');
  }
 }
 const counts=review.opening.map(x=>{
  const notes:string[]=[],suggestions=byRow.get(x.row)??[],s=observationStatus(x);
  if(x.test)notes.push('Test identity excluded.');
  if(!x.code||!x.catalogueName||!x.catalogueUnit)notes.push('Confirm active item code and version.');
  if(s.mismatch)notes.push('Catalogue unit differs.');
  if(s.alias)notes.push('Use the piece equivalent only after confirming the identical item and size.');
  if(mixed.has(x.code))notes.push('Code covers different descriptions or sizes.');
  if(!present(x.condition))notes.push('Condition missing.');
  if(!present(x.location)||x.location.split('/').some(part=>!present(part)))notes.push('Storage position incomplete.');
  if(!present(x.date))notes.push('Count date missing.');
  if(!present(x.tracking))notes.push('Tracking type missing.');
  if(x.tracking.toUpperCase().includes('SERIAL'))notes.push('Verify the individual serials and original batch. A label or range alone is insufficient.');
  if(x.tracking.toUpperCase().includes('BATCH')&&!present(x.batch))notes.push('Original batch missing.');
  if(suggestions.some(t=>t.related.length))notes.push('Check repeated issue references.');
  if(suggestions.length)notes.push('Movement allocation unconfirmed.');
  return {x,notes,suggestions};
 });
 return {moves,counts};
}
export type OpeningTrace=ReturnType<typeof traceOpening>;
export function traceFilter(t:MovementTrace,term:string,filter:string){
 const s=clean(term);
 const {m}=t;
 if(filter==='cross'&&!t.otherRegister.length||filter==='repeat'&&!t.related.length||filter==='unclear'&&t.focus||
    filter==='bin'&&t.status!=='Bin differs'||filter==='missing'&&t.possible.length||
    ['IN','Out','HFT'].includes(filter)&&m.sheet!==filter)return false;
 if(!s)return true;
 if(/^(?:out|in|hft) \d+$/.test(s))return clean(t.id)===s;
 if(/^opening \d+$/.test(s))return t.possible.some(x=>'opening '+x.row===s);
 if(/^(?:bin|box) [^ ]+$/.test(s))return clean(m.bin)===s.split(' ')[1];
 return [t.id,m.name,m.size,m.notes,m.bin,...t.possible.flatMap(x=>[x.name,x.code,x.label,x.size,x.batch])].some(v=>clean(v).includes(s));
}

export function traceSheets(review:VerifiedReview,scope:string,selected?:MovementTrace[]){
 const trace=traceOpening(review);
 const moves=selected??trace.moves;
 const visible=new Set(moves.map(t=>t.id)),ids=new Set(moves.flatMap(t=>t.possible.map(x=>x.row)));
 const counts=trace.counts.filter(r=>!selected||ids.has(r.x.row));
 const controls=[['Opening review','Evidence only · no stock changes'],['Warehouse',scope],['Workbook modified',review.revision],
  ['Source SHA-256',review.workbookHash],['Review SHA-256',review.reviewHash],
  ['Selection',selected?'Selected movements and possible opening rows':'Full count and movements'],
  ['Movement rows',String(moves.length)],['Opening rows',String(counts.length)],
  ['Repeated item, size, date and box',String(moves.filter(t=>t.related.length).length)+' issue rows. Compare evidence before treating them as separate.'],
  ['Out and HFT',String(moves.filter(t=>t.otherRegister.length).length)+' rows share an item name and size across registers. This is not proof of duplication.'],
  ['Arithmetic',review.comparison?String(review.comparableMatches)+' sheet rows match the original arithmetic. Exceptions covers sheet arithmetic only. See the separate balance export for receipts and units.':String(review.comparableMatches)+' comparable rows match. Exceptions lists the complete workbook variance review.'],
  ['Cutoff','Use each recorded count date. The owner confirmed issues followed the counts. Do not derive stock from Current Stock alone.'],
  ['How to reply','Enter evidence in the blue response cells under green headings. Use the original handover or receipt for each row. Keep packs and pieces separate.'],
  ['Linking','A source row can have many candidates. Never total the Links tab. A matching box or label alone does not confirm a movement.'],
  ['Status','Review only. No automatic import, stock posting, issue or build availability.']];
 if(review.comparison&&!selected){
  const checks=compareOpening(review).filter(x=>x.check);
  controls.push(['Balance checks',checks.length+' review groups including receipts and conversions. A movement alone does not establish a balance.']);
  for(const [i,x] of checks.slice(0,20).entries())controls.push(['Check '+(i+1),[x.name,x.size,x.working+' '+x.unit,x.reason,x.refs].filter(Boolean).join(' · ')]);
 }
 const movementRows=moves.map(({m,id,status,focus,related,otherRegister,issues})=>[id,m.sheet,String(m.row),m.date,m.name,m.size,m.qty,m.unit,m.bin,status,focus?String(focus.row):'',
  related.join(', '),otherRegister.join(', '),[m.notes,m.position&&'Recorded position '+m.position,m.binType].filter(Boolean).join(' '),issues.join(' '),'','','','','','','']);
 const openingRows=counts.map(({x,notes,suggestions})=>[String(x.row),x.no,x.date,x.name,x.size,x.code,x.qty,x.unit,x.condition||'Unclassified',
  x.location,x.tracking,x.batch,x.label,x.catalogueName,x.catalogueUnit,observationStatus(x).description,
  suggestions.filter(t=>visible.has(t.id)).map(t=>t.id).join(', '),x.notes,notes.join(' '),'Review only','','','','','','','']);
 const links=moves.flatMap(t=>t.possible.map(x=>[t.id,String(x.row),x.no,x.code,x.name,x.size,x.unit,x.location,x.tracking,x.batch,x.label,
  t.matches.includes(x)?'Bin or box number matches':'Candidate only']));
 return [
  {name:'Guide',review:{widths:[34,92],filter:false},rows:controls},
  {name:'Exceptions',review:{widths:[22,33,23,34,60,36,36],answersFrom:5},rows:[['Current Stock row','Item','Displayed','Provisional figure','Check','Answer','Evidence reference'],...review.variances.map(v=>[String(v.row),v.name,v.displayed,v.working,v.notes,'',''])]},
  {name:'Movements',review:{widths:[18,14,12,18,35,24,18,19,15,25,19,28,39,54,56,26,18,21,26,35,25,38],answersFrom:15},rows:[['Source','Register','Row','Date','Item','Size','Source quantity','Suggested unit','Bin or box','Link check','Possible single row','Same date and bin','Other register by name and size','Source notes','Open checks','Confirmed count rows','Confirmed UOM','Condition','Location','Serials and batches','Separate or duplicate','Evidence reference'],...movementRows]},
  {name:'Opening',review:{widths:[16,13,18,36,24,22,14,13,19,38,16,13,39,42,18,23,39,52,56,19,27,20,19,32,37,22,32],answersFrom:20},rows:[['Opening row','S. No.','Count date','Item','Size','Source code','Count','Unit','Condition','Location','Tracking','Batch','Label reference','Catalogue description','Catalogue unit','Comparison','Possible movements','Source notes','Open checks','Status','Confirmed code and version','Confirmed UOM','Condition reply','Location reply','Serials','Original batches','Evidence reference'],...openingRows]},
  {name:'Links',review:{widths:[16,16,13,21,33,21,15,36,18,20,36,32]},rows:[['Movement','Opening row','S. No.','Code','Item','Size','Unit','Location','Tracking','Recorded batch','Label reference','Match clue'],...links]}
 ];
}
