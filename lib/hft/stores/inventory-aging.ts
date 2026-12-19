import {formatQuantity as q} from '../domain/quantity.ts';
import {reportWorkbook} from '../masters/p3-xlsx-transfer.ts';
import {readWarehouse,type CheckedPosition,type WarehouseScope} from './warehouse-statement.ts';
import {movementLabel,readMovementLedger,type MovementOperation,type MovementReader} from './movement-ledger.ts';

export type AgingScope=WarehouseScope;
type Leg={accountId:string|null;bucket:string;location:string|null;beforeVersion:string|null;afterVersion:string|null;beforeMicro:string|null;afterMicro:string|null;warehouseId?:string};
type Latest={operation:MovementOperation;leg:Leg;day:string};
export type AgingRow=CheckedPosition&{latest:Latest|null;days:number|null;age:string;ageIssues:string[]};

const object=(v:unknown):v is Record<string,unknown>=>!!v&&typeof v==='object'&&!Array.isArray(v);
const istDay=(value:string)=>{
 const ms=Date.parse(value);if(!Number.isFinite(ms))throw Error('Inventory age evidence is incomplete. Refresh the report.');
 return new Date(ms+19800000).toISOString().slice(0,10);
};
const dayNumber=(value:string)=>{
 if(!/^20\d{2}-\d\d-\d\d$/.test(value))throw Error('Inventory age evidence is incomplete. Refresh the report.');
 const ms=Date.parse(value+'T00:00:00Z');
 if(!Number.isFinite(ms)||new Date(ms).toISOString().slice(0,10)!==value)throw Error('Inventory age evidence is incomplete. Refresh the report.');
 return ms/86400000;
};
export function ageBand(days:number){
 if(days<=30)return '0–30 days';if(days<=60)return '31–60 days';if(days<=90)return '61–90 days';
 if(days<=180)return '91–180 days';if(days<=365)return '181–365 days';return 'Over 365 days';
}
export function buildInventoryAging(positions:CheckedPosition[],operations:MovementOperation[],asOf:string,warehouse:string){
 const asOfDay=asOf.slice(0,10),today=dayNumber(asOfDay),latest=new Map<string,Latest>();
 for(const operation of operations){
  const movements=operation.result.movements;
  if(!Array.isArray(movements))continue;
  for(const value of movements){
   if(!object(value)||typeof value.accountId!=='string')continue;
   const leg=value as unknown as Leg,day=istDay(operation.recordedAt),prior=latest.get(value.accountId);
   if(!prior||operation.recordedAt>prior.operation.recordedAt||operation.recordedAt===prior.operation.recordedAt&&operation.requestId>prior.operation.requestId)
    latest.set(value.accountId,{operation,leg,day});
  }
 }
 return positions.map(position=>{
  const {p,count}=position,last=latest.get(p.accountId)??null,ageIssues=[...position.issues];let days:number|null=null;
  if(last){
   const r=last.operation.result,l=last.leg;
   if(r.code!==p.code||r.productVersion!==p.productVersion||r.uom!==p.uom)ageIssues.push('Latest movement item identity differs');
   if(l.afterVersion!==p.accountVersion||l.afterMicro!==p.quantityMicro)ageIssues.push('Latest movement does not reach the current balance revision');
   if(l.bucket!==p.bucket||String(l.location??'')!==p.locationId)ageIssues.push('Latest movement bucket or location differs');
   if(l.warehouseId&&l.warehouseId!==warehouse)ageIssues.push('Latest movement belongs to another warehouse');
   const value=today-dayNumber(last.day);
   if(!Number.isInteger(value)||value<0)ageIssues.push('Latest movement date is after the report date');else days=value;
  }
  const age=ageIssues.length?'Check':count===0n?'Zero':!last?'Unknown':ageBand(days!);
  return {...position,latest:last,days,age,ageIssues:[...new Set(ageIssues)]};
 });
}
export async function readInventoryAging(reader:MovementReader,scope:AgingScope,signal:AbortSignal,asOf:string){
 const [positions,operations]=await Promise.all([readWarehouse(reader,scope,signal),readMovementLedger(reader,scope,signal)]);
 signal.throwIfAborted();return buildInventoryAging(positions,operations,asOf,scope.hostWarehouse);
}
export type AgingFilter={by:'All fields'|'Item code'|'Serial'|'Batch'|'Balance ID';query:string;age:string};
export const initialAging:AgingFilter={by:'All fields',query:'',age:'Positive stock'};
export function selectAging(rows:AgingRow[],filter:AgingFilter){
 const query=filter.query.trim(),terms=query.toLowerCase().split(/\s+/).filter(Boolean);
 return rows.filter(row=>{
  const {p,count,age}=row;
  if(filter.age==='Positive stock'&&!count||filter.age!=='All accounts'&&filter.age!=='Positive stock'&&age!==filter.age)return false;
  if(!query)return true;
  if(filter.by==='Item code')return p.code===query;if(filter.by==='Serial')return p.serial===query;
  if(filter.by==='Batch')return p.batch===query;if(filter.by==='Balance ID')return p.accountId===query;
  const hay=[p.code,p.description,p.productVersion,p.locationId,p.batch,p.serial,p.bucket,p.condition,p.custodianEmployeeId,p.accountId,row.latest?.operation.requestId,row.latest&&movementLabel(row.latest.operation.action)].join(' ').toLowerCase();
  return terms.every(term=>hay.includes(term));
 });
}
const bands=['0–30 days','31–60 days','61–90 days','91–180 days','181–365 days','Over 365 days','Unknown'] as const;
export function agingTotals(rows:AgingRow[]){
 const totals=new Map<string,{age:string;uom:string;accounts:number;quantity:bigint;reserved:bigint}>();
 for(const row of rows){
  if(row.age==='Check'||row.age==='Zero')continue;
  const key=JSON.stringify([row.age,row.p.uom]),value=totals.get(key)??{age:row.age,uom:row.p.uom,accounts:0,quantity:0n,reserved:0n};
  value.accounts++;value.quantity+=row.count;value.reserved+=row.held;totals.set(key,value);
 }
 return [...totals.values()].sort((a,b)=>bands.indexOf(a.age as typeof bands[number])-bands.indexOf(b.age as typeof bands[number])||a.uom.localeCompare(b.uom));
}
export function agingWorkbook(rows:AgingRow[],scope:AgingScope,at:string,filter:AgingFilter,total:number){
 if(!rows.length)throw Error('No matching balance accounts.');
 const totals=agingTotals(rows);
 return reportWorkbook([
  {name:'Scope',review:{widths:[30,88],filter:false},rows:[['Stock age and inactivity','Read-only posted-balance evidence'],['Company',scope.hostEntity],['Site',scope.hostSite],['Warehouse',scope.hostWarehouse],['As of · IST',at.replace('T',' ')],['Selection',rows.length+' of '+total+' balance accounts'],['Age filter',filter.age],['Search',filter.by+' · '+(filter.query||'All')],['Age basis','Whole IST calendar days since the latest recorded stock operation touching the exact balance account.'],['Unknown','No matching movement entry was returned. Quantity is retained in the Unknown bucket and is not inferred.'],['Check','Current balance identity, quantity, version, bucket or location did not match the latest movement, or the warehouse balance already had an exception. Check rows are excluded from totals.'],['Snapshot','Balances and movement history were each read twice. This is not a transaction snapshot and creates no stock posting.']]},
  {name:'Summary',numeric:[2,3,4],rows:[['Age','UOM','Accounts','Recorded quantity','Reserved'],...totals.map(x=>[x.age,x.uom,String(x.accounts),q(x.quantity),q(x.reserved)])]},
  {name:'Accounts',numeric:[10,11,12,15],rows:[['Item code','Description','Version','UOM','Location','Batch','Serial','Bucket','Condition','State','Recorded quantity','Reserved','Unreserved','Age bucket','Last activity · IST','Days inactive','Latest operation','Movement request','Balance ID','Balance version','Review'],
   ...rows.map(x=>[x.p.code,x.p.description??'',x.p.productVersion,x.p.uom,x.p.locationId,x.p.batch,x.p.serial,x.p.bucket,x.p.condition,x.state,q(x.count),q(x.held),x.ageIssues.length?'':q(x.free),x.age,x.latest?.day??'',x.days===null?'':String(x.days),x.latest?movementLabel(x.latest.operation.action):'',x.latest?.operation.requestId??'',x.p.accountId,x.p.accountVersion,x.ageIssues.join(' · ')])]},
  {name:'Latest_movement',numeric:[10,11],rows:[['Balance ID','Item code','Version','UOM','Location','Batch','Serial','Movement','Movement request','Recorded at','Before quantity','After quantity','Before version','After version','Bucket after','Location after','Review'],
   ...rows.map(x=>{const l=x.latest;return [x.p.accountId,x.p.code,x.p.productVersion,x.p.uom,x.p.locationId,x.p.batch,x.p.serial,l?movementLabel(l.operation.action):'',l?.operation.requestId??'',l?.operation.recordedAt??'',l?.leg.beforeMicro??'',l?.leg.afterMicro??'',l?.leg.beforeVersion??'',l?.leg.afterVersion??'',l?.leg.bucket??'',l?.leg.location??'',x.ageIssues.join(' · ')];})]}
 ]);
}
