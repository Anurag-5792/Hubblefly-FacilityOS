/** Review only. Names and dimensions propose possible matches, never stock identities. */
export const registers=['Opening','IN','Out','HFT'] as const;
export type RegisterName=typeof registers[number];
export type CountSource={sheet:RegisterName;row:number;name:string;quantity:string;dimensions:string;date:string;code:string;location:string;masterUom:string|null;sourceValues:unknown[]};
export type ReviewScope={legalEntityId:string;siteId:string;warehouseId:string};
export type Page={state:string;sourceRevision:string;snapshotSha256:string;summary:{counts:Record<string,number>};rows:CountSource[]};
export type MovementReview=ReturnType<typeof reviewCounts>['rows'][number];
const norm=(value:unknown)=>String(value??'').trim().replace(/\s+/g,' ').toLowerCase();
function key(row:CountSource){
 const dimension=norm(row.dimensions);
 return JSON.stringify([norm(row.name),['na','n/a',''].includes(dimension)?'':dimension]);
}
function location(row:CountSource){
 const from=row.sheet==='Opening'?9:row.sheet==='HFT'?4:8;
 return [0,1,2,3,5,6].map(i=>norm(row.sourceValues[from+i]));
}
function compatible(a:CountSource,b:CountSource){
 const right=location(b);
 return location(a).every((v,i)=>!v||!right[i]||v===right[i]);
}
function isoDate(date:string){
 return /^\d{4}-\d{2}-\d{2}$/.test(date)&&Number.isFinite(Date.parse(date))&&new Date(date).toISOString().slice(0,10)===date?date:'';
}
export function reviewCounts(input:readonly CountSource[]){
 const opening=input.filter(x=>x.sheet==='Opening');
 const byKey=new Map<string,CountSource[]>();
 for(const row of opening){
  if(!norm(row.name))continue;
  const k=key(row);
  const list=byKey.get(k)??[];
  list.push(row);byKey.set(k,list);
 }
 const moves=input.filter(x=>x.sheet!=='Opening');
 const rows=moves.map(m=>{
  const matches=byKey.get(key(m))??[];
  const possible=matches.filter(row=>compatible(m,row));
  const dates=Array.from(new Set(possible.map(row=>isoDate(row.date)))).sort();
  const day=isoDate(m.date);
  const reason=!matches.length?'No opening match':!day?'Movement date missing':!possible.length?'Location conflict':
   dates.includes(day)?'Same day · check sequence':dates.includes('')?'Count date missing':
   day<dates[0]?'Before count':day>dates[dates.length-1]?'After count':'Multiple possible cutoffs';
  const opposite=m.sheet==='HFT'?'Out':m.sheet==='Out'?'HFT':null;
  const related=opposite?moves.filter(x=>x.sheet===opposite&&key(x)===key(m)).map(x=>x.sheet+' '+x.row):[];
  return {move:m,reason,related,dates:dates.map(d=>d||'Unknown'),openingRows:possible.map(x=>x.row)};
 });
 return {rows,openingRows:opening.length,missingDates:opening.filter(x=>!isoDate(x.date))};
}
// Request pages within a single verified capture. On a revision change, discard all partial results.
export async function fetchCountReview(scope:ReviewScope,read:(body:Record<string,string>)=>Promise<Page>,expected:string){
 let revision='';
 const rows:CountSource[]=[];
 const seen=new Set<string>();
 for(const sheet of registers){
  let total=0;
  for(let offset=0;offset<10000;offset+=100){
   const page=await read({action:'SOURCE_RECONCILIATION',hostEntity:scope.legalEntityId,hostSite:scope.siteId,hostWarehouse:scope.warehouseId,sheet,query:'',offset:String(offset)});
   if(page?.state!=='SOURCE_VERIFIED'||!Array.isArray(page.rows)||page.rows.length>101||page.snapshotSha256!==expected||!/^[a-f0-9]{64}$/.test(expected)||!Number.isFinite(Date.parse(page.sourceRevision))||(revision&&revision!==page.sourceRevision))throw Error('The register changed or could not be verified. Refresh the register and try again.');
   revision=page.sourceRevision;
   const count=page.summary?.counts?.[sheet];
   if(!Number.isSafeInteger(count)||count<0||count>10000||(offset>0&&count!==total))throw Error('The capture is incomplete. Check the register counts.');
   total=count;
   if(page.rows.length!==Math.min(101,total-offset))throw Error('A register page is incomplete. Refresh and retry.');
   for(const row of page.rows.slice(0,100)){
    const id=sheet+':'+row.row;
    if(row.sheet!==sheet||!Number.isSafeInteger(row.row)||row.row<2||seen.has(id)||!Array.isArray(row.sourceValues)||typeof row.name!=='string')throw Error('An inventory row is missing a valid source identity.');
    seen.add(id);rows.push(row);
   }
   if(offset+100>=total)break;
  }
 }
 return {...reviewCounts(rows),revision};
}
