import {formatSignedQuantity} from '../domain/quantity.ts';

export type Warehouse={legalEntityId:string;siteId:string;warehouseId:string};
const metrics=['activeItems','activeIdentities','suppliers','employees','availableItems','positiveAccounts','serials','movements','recentMovements','models','bomRevisions','bomActivations'] as const;
export type Summary={
 state:string;asOf:string;scope:Warehouse;metrics:Record<typeof metrics[number],number>;
 stockByUom:{uom:string;availableMicro:string;custodyMicro:string;exceptionMicro:string}[];
 movementCounts:{kind:string;total:number;recent:number}[];
 sourceRevision:string|null;sourceCounts:Record<string,number>;sourceBaselineVerified:boolean;unresolvedCandidates:number|null
};
const valid=(x:unknown):x is number=>Number.isSafeInteger(x)&&Number(x)>=0;
const validDate=(x:unknown)=>typeof x==='string'&&Number.isFinite(Date.parse(x));
export function verified(v:Summary,scope:Warehouse){
 return v?.state==='OPERATIONAL_MIS_VERIFIED'&&v.scope?.legalEntityId===scope.legalEntityId&&v.scope?.siteId===scope.siteId&&v.scope?.warehouseId===scope.warehouseId
  &&validDate(v.asOf)&&metrics.every(k=>valid(v.metrics?.[k]))
  &&Array.isArray(v.stockByUom)&&v.stockByUom.every(x=>typeof x?.uom==='string'&&x.uom.trim()&&[x.availableMicro,x.custodyMicro,x.exceptionMicro].every(q=>typeof q==='string'&&/^\d+$/.test(q)))
  &&new Set(v.stockByUom.map(x=>x.uom)).size===v.stockByUom.length
  &&Array.isArray(v.movementCounts)&&v.movementCounts.every(x=>typeof x?.kind==='string'&&x.kind&&valid(x.total)&&valid(x.recent)&&x.recent<=x.total)
  &&new Set(v.movementCounts.map(x=>x.kind)).size===v.movementCounts.length
  &&v.movementCounts.reduce((n,x)=>n+x.total,0)===v.metrics.movements&&v.movementCounts.reduce((n,x)=>n+x.recent,0)===v.metrics.recentMovements
  &&(v.sourceRevision===null||validDate(v.sourceRevision))&&!!v.sourceCounts&&typeof v.sourceCounts==='object'&&!Array.isArray(v.sourceCounts)&&Object.values(v.sourceCounts).every(valid)
  &&typeof v.sourceBaselineVerified==='boolean'&&(v.unresolvedCandidates===null||valid(v.unresolvedCandidates));
}
export const sections=['Overview','Stock','Activity','Register','Planning'] as const;
export type Section=typeof sections[number];
export const panels={
 Overview:['stock','activity','records','plan'],
 Stock:['stock','catalogue'],Activity:['activity','period'],Register:['records','references'],Planning:['plan','catalogue']
} as const;
export type Panel=typeof panels[Section][number];
export function grid(width:number,height:number,count:number){
 const columns=width>=740&&height>=196?2:1;
 const rows=height>=454&&count>columns?2:1;
 const size=columns*rows;
 return {columns,rows,size,pages:Math.ceil(count/size)};
}
export const fmt=(n:number)=>n.toLocaleString('en-IN');
export const quantity=(n:string)=>formatSignedQuantity(BigInt(n));
export const moveLabel=(kind:string)=>({BUILD:'Assembly',SHIP:'Shipment',ASSEMBLE:'Assembly output',CONSUME:'Parts consumed',DISPATCH:'External dispatch',OPENING:'Opening',RECEIVE:'Inward',ISSUE:'Outward',RETURN:'Return',TRANSFER:'Transfer out / local',WAREHOUSE_TRANSFER_IN:'Transfer in',COUNT_ADJUSTMENT:'Adjustment'} as Record<string,string>)[kind]??kind.replaceAll('_',' ');
export const sources=[['Opening','Opening'],['IN','Inward'],['Out','Outward'],['HFT','HFT'],['Current Stock','Current'],['SERIAL_REFERENCE','Serial references'],['BATCH_REFERENCE','Batch references'],['LEGACY_STICKER','Legacy stickers']] as const;
export const accountLabels=['Available','In custody','Damaged / quarantine'];
export const amounts=(x:Summary['stockByUom'][number])=>[x.availableMicro,x.custodyMicro,x.exceptionMicro];
/** Exact micro quantities until the final geometry calculation. */
export function arcs(values:bigint[]){
 const total=values.reduce((s,n)=>s+n,0n);
 let offset=0n;
 const percentage=(n:bigint)=>total===0n?0:Number((n*1000000n)/total)/10000;
 return values.map(n=>{const start=percentage(offset);offset+=n;return {start,span:percentage(offset)-start};});
}
export const timeLabel=(x:string)=>new Date(x).toLocaleString('en-IN',{day:'numeric',month:'short',year:'numeric',hour:'2-digit',minute:'2-digit',hour12:false,timeZone:'Asia/Kolkata'})+' IST';
export type Fact={area:Exclude<Section,'Overview'>;label:string;value:string;unit:string;note:string};
export function facts(d:Summary){
 const output:Fact[]=[];
 function add(area:Fact['area'],label:string,value:string|number|null,unit:string,note:string){
  output.push({area,label,value:value===null?'Unknown':String(value),unit,note});
 }
 const m=d.metrics;
 for(const row of d.stockByUom)amounts(row).forEach((n,i)=>add('Stock',accountLabels[i],quantity(n),row.uom,i===0?'Good and unreserved':'Warehouse'));
 add('Stock','Available items',m.availableItems,'Codes','Warehouse');
 add('Stock','Positive stock accounts',m.positiveAccounts,'Accounts','Warehouse');
 add('Stock','Registered serials',m.serials,'Serials','Warehouse');
 add('Stock','Active items',m.activeItems,'Items','Company');
 add('Stock','Active stock identities',m.activeIdentities,'Identities','Company');
 add('Stock','Active suppliers',m.suppliers,'Suppliers','Company');
 add('Stock','Active employees',m.employees,'Employees','Employing site');
 add('Activity','Total movements',m.movements,'Entries','All time');
 add('Activity','Total movements',m.recentMovements,'Entries','Last 30 days');
 for(const x of d.movementCounts){
  add('Activity',moveLabel(x.kind),x.total,'Entries','All time');
  add('Activity',moveLabel(x.kind),x.recent,'Entries','Last 30 days');
 }
 const note=d.sourceRevision?timeLabel(d.sourceRevision):'No capture';
 for(const [key,label] of sources)add('Register',label,d.sourceCounts[key]??null,'Rows',note);
 add('Register','Missing active masters',d.unresolvedCandidates,'Codes',note);
 add('Planning','Drone models',m.models,'Models','Planning scope');
 add('Planning','BOM revisions',m.bomRevisions,'Revisions','Planning scope');
 add('Planning','BOM activation records',m.bomActivations,'Records','Historical events');
 return output;
}
export function spreadsheet(d:Summary){
 const headers=['Company','Site','Warehouse','As of (ISO)','Section','Measure','Value','Unit','Coverage','Source captured (ISO)','Owner-confirmed baseline'];
 const {legalEntityId,siteId,warehouseId}=d.scope;
 return {headers,rows:facts(d).map(x=>[legalEntityId,siteId,warehouseId,d.asOf,x.area,x.label,x.value,x.unit,x.note,x.area==='Register'?d.sourceRevision??'':'',x.area==='Register'?(d.sourceBaselineVerified?'Yes':'Unconfirmed'):''])};
}
