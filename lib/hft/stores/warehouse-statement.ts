import {formatQuantity as q} from '../domain/quantity.ts';
import {reportWorkbook} from '../masters/p3-xlsx-transfer.ts';
export type WarehouseScope={hostEntity:string;hostSite:string;hostWarehouse:string};
export type Position={
 accountId:string;accountVersion:string;code:string;description:string|null;productVersion:string;uom:string;tracking:string;
 locationId:string;batch:string;serial:string;bucket:string;condition:string;custodianEmployeeId:string;custodianHomeEntity:string|null;
 quantityMicro:string;reservedMicro:string;serialState:string|null;serialWarehouseId:string|null;serialRegistryVersion:string|null;serialBatchNo:string|null;
};
type Reader=(body:unknown,signal:AbortSignal)=>Promise<unknown>;
const unavailable='Warehouse balances changed or were incomplete. Refresh the statement.';
const valid=(v:string)=>typeof v==='string'&&/^(0|[1-9][0-9]{0,18})$/.test(v)&&BigInt(v)<=9223372036854775807n;
const identity=(p:Position)=>JSON.stringify([p.code,p.serial]);
const item=(p:Position)=>JSON.stringify([p.code,p.productVersion,p.uom]);
const key=(p:Position)=>p.accountId;
export async function readWarehouse(read:Reader,scope:WarehouseScope,signal:AbortSignal){
 async function scan(){
  const rows:Position[]=[];let after='',next='';
  for(let page=0;page<35;page++){
   signal.throwIfAborted();
   const r=await read({action:'BALANCES',...scope,query:'',locationId:'',after},signal) as {state:string;rows:Position[]};
   signal.throwIfAborted();
   if(r?.state!=='BALANCES_VERIFIED'||!Array.isArray(r.rows)||r.rows.length>101||next&&next!==JSON.stringify(r.rows[0]))throw Error(unavailable);
   for(const p of r.rows.slice(0,100)){
    if(!p||typeof p.accountId!=='string'||p.accountId<=after)throw Error(unavailable);
    rows.push(p);after=p.accountId;
   }
   if(r.rows.length<101)return rows;
   next=JSON.stringify(r.rows[100]);
  }
  throw Error('Over 3,500 balance accounts. No partial warehouse statement was produced.');
 }
 const first=await scan();
 if(JSON.stringify(first)!==JSON.stringify(await scan()))throw Error(unavailable);
 return checkPositions(first,scope.hostWarehouse);
}
// Evaluate the entire scope before filtering. A duplicate in a different bin must still block both rows.
export function checkPositions(all:Position[],warehouse:string){
 if(!warehouse||new Set(all.map(key)).size!==all.length)throw Error(unavailable);
 const occupied=new Map<string,number>();
 for(const p of all){
  if(![p.accountId,p.code,p.productVersion,p.uom,p.bucket,p.condition,p.tracking].every(x=>typeof x==='string'&&x.trim())||
     ![p.serial,p.batch,p.locationId,p.custodianEmployeeId].every(x=>typeof x==='string')||
     ![p.description,p.custodianHomeEntity,p.serialWarehouseId,p.serialRegistryVersion,p.serialBatchNo,p.serialState].every(x=>x===null||typeof x==='string')||
     !valid(p.quantityMicro)||!valid(p.reservedMicro)||!valid(p.accountVersion))throw Error(unavailable);
  if(p.serial&&BigInt(p.quantityMicro))occupied.set(identity(p),(occupied.get(identity(p))??0)+1);
 }
 return all.map(p=>{
  const count=BigInt(p.quantityMicro),held=BigInt(p.reservedMicro),issues:string[]=[];
  const shouldBatch=['BATCH','BATCH_SERIAL'].includes(p.tracking),shouldSerial=['SERIAL','BATCH_SERIAL'].includes(p.tracking);
  const stock=p.bucket==='AVAILABLE',custody=p.bucket==='CUSTODY';
  if(held>count||held&&!stock)issues.push('Check reservation');
  if(count){
   if(!p.locationId.trim())issues.push('Missing location');
   if(!['AVAILABLE','CUSTODY','QUARANTINE','DAMAGED','WIP','INSTALLED'].includes(p.bucket))issues.push('Unknown stock bucket');
   if(!['NONE','SERIAL','BATCH','BATCH_SERIAL'].includes(p.tracking)||shouldBatch!==!!p.batch.trim()||shouldSerial!==!!p.serial.trim())issues.push('Tracking fields disagree');
   if(!['GOOD','DAMAGED','QUARANTINE'].includes(p.condition)||
      ((stock||custody)&&p.condition!=='GOOD')||(['DAMAGED','QUARANTINE'].includes(p.bucket)&&p.bucket!==p.condition))issues.push('Check condition');
   if(custody?(!p.custodianEmployeeId.trim()||!p.custodianHomeEntity?.trim()):(!!p.custodianEmployeeId||!!p.custodianHomeEntity))issues.push('Check employee custody');
   if(p.serial){
    if(occupied.get(identity(p))!==1)issues.push('Serial appears in multiple positive balances');
    if(count!==1000000n||(held!==0n&&held!==1000000n))issues.push('Serial quantity must be one whole unit');
    if(p.serialState!==p.bucket||p.serialWarehouseId!==warehouse||!p.serialRegistryVersion||!valid(p.serialRegistryVersion))issues.push('Check serial register and warehouse');
    if((p.serialBatchNo??'')!==p.batch)issues.push('Original batch differs');
   }
  }
  const free=stock&&!issues.length?count-held:0n;
  const state=issues.length?'Check':!count?'Zero':custody?'Custody':!stock?'Other stock':!free?'Reserved':held?'Part reserved':'Unreserved';
  return {p,issues,count,held,free,state};
 });
}
export type CheckedPosition=ReturnType<typeof checkPositions>[number];
export const initialWarehouse={by:'All fields',query:'',status:'All balances',bin:''};
export function selectPositions(rows:CheckedPosition[],filter:typeof initialWarehouse){
 const query=filter.query.trim(),terms=query.toLowerCase().split(/\s+/);
 return rows.filter(({p,state,free,held})=>{
  if(filter.bin&&p.locationId!==filter.bin)return false;
  switch(filter.status){
   case 'All balances':break;
   case 'Has unreserved':if(!free)return false;break;
   case 'Has reservations':if(!held)return false;break;
   case 'Nonzero':if(state==='Zero')return false;break;
   case 'Damage or quarantine':if(!['DAMAGED','QUARANTINE'].includes(p.bucket)||state==='Zero')return false;break;
   default:if(state!==filter.status)return false;
  }
  if(!query)return true;
  if(filter.by==='Serial')return p.serial===query;
  if(filter.by==='Batch')return p.batch===query;
  if(filter.by==='Item code')return p.code===query;
  const text=[p.code,p.description,p.productVersion,p.uom,p.batch,p.serial,p.locationId,p.custodianEmployeeId,p.custodianHomeEntity,p.bucket,p.condition].join(' ').toLowerCase();
  return terms.every(t=>text.includes(t));
 });
}
export function stockTotals(rows:CheckedPosition[]){
 const groups=new Map<string,{p:Position;count:bigint;free:bigint;held:bigint;custody:bigint;damage:bigint;quarantine:bigint;other:bigint;checks:number;positions:number}>();
 for(const {p,count,held,free,issues} of rows){
  const id=item(p),g=groups.get(id)??{p,count:0n,free:0n,held:0n,custody:0n,damage:0n,quarantine:0n,other:0n,checks:0,positions:0};
  groups.set(id,g);g.positions++;
  if(issues.length){g.checks++;continue;}
  g.count+=count;
  if(p.bucket==='AVAILABLE'){g.free+=free;g.held+=held;}
  else if(p.bucket==='CUSTODY')g.custody+=count;
  else if(p.bucket==='DAMAGED')g.damage+=count;
  else if(p.bucket==='QUARANTINE')g.quarantine+=count;
  else g.other+=count;
 }
 return [...groups.values()].sort((a,b)=>item(a.p).localeCompare(item(b.p)));
}
export function warehouseWorkbook(rows:CheckedPosition[],scope:WarehouseScope,at:string,f:typeof initialWarehouse,all:number){
 const groups=stockTotals(rows);
 return reportWorkbook([
  {name:'Scope',review:{widths:[26,86],filter:false},rows:[['Warehouse statement','Read-only balance review'],['Company',scope.hostEntity],['Site',scope.hostSite],['Warehouse',scope.hostWarehouse],['Read completed',at+' IST'],['Selection',rows.length+' of '+all+' balance accounts'],['Location',f.bin||'All locations'],['Status',f.status],['Search',f.by+' · '+(f.query.trim()||'All')],['Unreserved','Good AVAILABLE balances less reservations. Active item, location and current hold checks still apply at issue.'],['Totals','Grouped by code, version and unit. Includes custody and restricted stock in separate columns. Rows marked Check are excluded.'],['Evidence','Two matching reads of posted balances. Workbook opening counts and unposted movements are excluded.']]},
  {name:'Items',numeric:[4,5,6,7,8,9,10,11,12],rows:[['Item code','Name','Version','UOM','Included quantity','Unreserved','Reserved','Custody','Damaged','Quarantine','WIP or installed','Accounts','Excluded checks'],
   ...groups.map(g=>[g.p.code,g.p.description??'',g.p.productVersion,g.p.uom,...[g.count,g.free,g.held,g.custody,g.damage,g.quarantine,g.other].map(q),String(g.positions),String(g.checks)])]},
  {name:'Balances',numeric:[10,11,12],rows:[['Code','Description','Version','Unit','Location','Tracking','Batch','Serial','Bucket','Condition','Recorded','Reserved','Unreserved','Review','Reason excluded','Employee','Employer','Registry state','Registry warehouse','Registry batch','Registry version','Balance ID','Balance version'],
   ...rows.map(({p,count,held,free,state,issues})=>[p.code,p.description??'',p.productVersion,p.uom,p.locationId,p.tracking,p.batch,p.serial,p.bucket,p.condition,q(count),q(held),issues.length?'':q(free),state,issues.join(' · '),p.custodianEmployeeId,p.custodianHomeEntity??'',p.serialState??'',p.serialWarehouseId??'',p.serialBatchNo??'',p.serialRegistryVersion??'',p.accountId,p.accountVersion])]},
 ]);
}
