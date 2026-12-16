import {formatQuantity as q,formatSignedQuantity as signed} from '../domain/quantity.ts';
import {reportWorkbook} from '../masters/p3-xlsx-transfer.ts';
import {readWarehouse,type CheckedPosition,type WarehouseScope} from './warehouse-statement.ts';
import {movementLabel,readMovementLedger,type MovementOperation,type MovementReader} from './movement-ledger.ts';

export type ReplayScope=WarehouseScope;
type Leg={entryId:string;accountId:string|null;bucket:string;location:string|null;deltaMicro:string;beforeVersion:string|null;afterVersion:string|null;beforeMicro:string|null;afterMicro:string|null;siteId?:string;warehouseId?:string};
export type ReplayStep={operation:MovementOperation;leg:Leg};
export type ReplayRow=CheckedPosition&{steps:ReplayStep[];status:'Matched'|'Unknown'|'Check'|'Zero';replayIssues:string[];replayWarnings:string[]};
export type ReplayOperationCheck={requestId:string;action:string;recordedAt:string;issue:string};
export type OrphanHistory={accountId:string;steps:ReplayStep[];lastQuantity:string;lastVersion:string};
export type ReplayAudit={rows:ReplayRow[];operationChecks:ReplayOperationCheck[];orphans:OrphanHistory[]};

const object=(v:unknown):v is Record<string,unknown>=>!!v&&typeof v==='object'&&!Array.isArray(v);
const legs=(operation:MovementOperation)=>(Array.isArray(operation.result.movements)?operation.result.movements:[])
 .filter((x):x is Record<string,unknown>=>object(x)).map(x=>x as unknown as Leg);
const key=(x:ReplayStep)=>[x.operation.recordedAt,x.operation.requestId,x.leg.entryId].join('|');
const unique=(values:string[])=>[...new Set(values)];
const micro=(value:string|null)=>value===null?null:BigInt(value);

export function buildStockReplay(positions:CheckedPosition[],operations:MovementOperation[],warehouse:string):ReplayAudit{
 const positionIds=new Set(positions.map(x=>x.p.accountId)),byAccount=new Map<string,ReplayStep[]>(),operationChecks:ReplayOperationCheck[]=[];
 for(const operation of operations){
  const movementLegs=legs(operation),parent=['BUILD','SHIP'].includes(operation.action);
  if(operation.result.stockChanged===true&&!parent){
   if(movementLegs.length!==2)operationChecks.push({requestId:operation.requestId,action:operation.action,recordedAt:operation.recordedAt,issue:'Stock posting does not contain exactly two movement entries'});
   else{
    try{if(movementLegs.reduce((sum,x)=>sum+BigInt(x.deltaMicro),0n)!==0n)operationChecks.push({requestId:operation.requestId,action:operation.action,recordedAt:operation.recordedAt,issue:'Movement entries are not quantity-balanced'});}
    catch{operationChecks.push({requestId:operation.requestId,action:operation.action,recordedAt:operation.recordedAt,issue:'Movement quantity is unreadable'});}
   }
  }
  for(const leg of movementLegs){
   if(!leg.accountId)continue;
   const values=byAccount.get(leg.accountId)??[];values.push({operation,leg});byAccount.set(leg.accountId,values);
  }
 }
 for(const values of byAccount.values())values.sort((a,b)=>key(a).localeCompare(key(b)));
 const rows=positions.map(position=>{
  const {p,count}=position,steps=byAccount.get(p.accountId)??[],issues=[...position.issues],warnings:string[]=[];
  let previous:ReplayStep|null=null;
  for(const step of steps){
   const {operation,leg}=step,r=operation.result;
   if(r.code!==p.code||r.productVersion!==p.productVersion||r.uom!==p.uom)issues.push('Movement item identity differs from current balance');
   if(leg.warehouseId&&leg.warehouseId!==warehouse)issues.push('Movement belongs to another warehouse');
   let before:bigint|null=null,after:bigint|null=null,delta:bigint|null=null;
   try{before=micro(leg.beforeMicro);after=micro(leg.afterMicro);delta=BigInt(leg.deltaMicro);}catch{issues.push('Movement quantity is unreadable');}
   if(after===null||delta===null)issues.push('Movement has no resulting balance quantity');
   else if((before??0n)+delta!==after)issues.push('Movement quantity arithmetic does not replay');
   if(!leg.afterVersion)issues.push('Movement has no resulting balance revision');
   if(previous){
    if(previous.leg.afterMicro!==leg.beforeMicro)issues.push('Quantity chain has a gap or duplicate replay');
    if(previous.leg.afterVersion!==leg.beforeVersion)issues.push('Revision chain has a gap or duplicate replay');
   }else if(leg.beforeMicro!==null&&leg.beforeMicro!=='0')warnings.push('History does not begin at a zero or newly-created account balance');
   previous=step;
  }
  const last=steps.at(-1);
  if(last){
   if(last.leg.afterMicro!==p.quantityMicro)issues.push('Replayed quantity differs from current balance');
   if(last.leg.afterVersion!==p.accountVersion)issues.push('Replayed revision differs from current balance');
   if(last.leg.bucket!==p.bucket||String(last.leg.location??'')!==p.locationId)issues.push('Replayed bucket or location differs from current balance');
  }else warnings.push('No movement history was returned for this balance account');
  const replayIssues=unique(issues),replayWarnings=unique(warnings);
  const status:ReplayRow['status']=replayIssues.length?'Check':replayWarnings.length?'Unknown':count===0n?'Zero':'Matched';
  return {...position,steps,status,replayIssues,replayWarnings};
 });
 const orphans=[...byAccount.entries()].filter(([id])=>!positionIds.has(id)).map(([accountId,steps])=>({
  accountId,steps,lastQuantity:steps.at(-1)?.leg.afterMicro??'',lastVersion:steps.at(-1)?.leg.afterVersion??''
 })).sort((a,b)=>a.accountId.localeCompare(b.accountId));
 return {rows,operationChecks,orphans};
}

export async function readStockReplay(reader:MovementReader,scope:ReplayScope,signal:AbortSignal){
 const [positions,operations]=await Promise.all([readWarehouse(reader,scope,signal),readMovementLedger(reader,scope,signal)]);
 signal.throwIfAborted();return buildStockReplay(positions,operations,scope.hostWarehouse);
}

export type ReplayFilter={by:'All fields'|'Item code'|'Serial'|'Batch'|'Balance ID';query:string;status:string};
export const initialReplay:ReplayFilter={by:'All fields',query:'',status:'All accounts'};
export function selectReplay(rows:ReplayRow[],filter:ReplayFilter){
 const query=filter.query.trim(),terms=query.toLowerCase().split(/\s+/).filter(Boolean);
 return rows.filter(row=>{
  if(filter.status==='Review required'&&!['Unknown','Check'].includes(row.status)||filter.status!=='All accounts'&&filter.status!=='Review required'&&row.status!==filter.status)return false;
  if(!query)return true;const p=row.p;
  if(filter.by==='Item code')return p.code===query;if(filter.by==='Serial')return p.serial===query;
  if(filter.by==='Batch')return p.batch===query;if(filter.by==='Balance ID')return p.accountId===query;
  const hay=[p.code,p.description,p.productVersion,p.uom,p.locationId,p.batch,p.serial,p.bucket,p.condition,p.accountId,
   ...row.steps.flatMap(x=>[x.operation.requestId,x.operation.action,movementLabel(x.operation.action)])].join(' ').toLowerCase();
  return terms.every(term=>hay.includes(term));
 });
}
export function replayWorkbook(audit:ReplayAudit,rows:ReplayRow[],scope:ReplayScope,at:string,filter:ReplayFilter,total:number){
 if(!rows.length&&!audit.operationChecks.length&&!audit.orphans.length)throw Error('No replay evidence to export.');
 const steps=rows.flatMap(row=>row.steps.map(step=>({row,step})));
 const count=(status:ReplayRow['status'])=>audit.rows.filter(x=>x.status===status).length;
 return reportWorkbook([
  {name:'Scope',review:{widths:[30,90],filter:false},rows:[['Stock replay integrity','Read-only balance-to-ledger evidence'],['Company',scope.hostEntity],['Site',scope.hostSite],['Warehouse',scope.hostWarehouse],['Read completed',at+' IST'],['Selection',rows.length+' of '+total+' balance accounts'],['Status filter',filter.status],['Search',filter.by+' · '+(filter.query||'All')],['Matched','Every returned movement for the account forms a continuous quantity and revision chain ending at the current balance.'],['Unknown','History was absent or did not begin at a zero/new account baseline. The current quantity is not inferred.'],['Check','Movement arithmetic, identity, sequence or final balance did not reconcile. Check rows are excluded from any clean claim.'],['Boundary','Balances and movement history were each read twice. This report creates no stock posting or repair.']]},
  {name:'Summary',numeric:[1],rows:[['Evidence','Records'],['Balance accounts',String(audit.rows.length)],['Matched',String(count('Matched'))],['Unknown',String(count('Unknown'))],['Check',String(count('Check'))],['Zero',String(count('Zero'))],['Selected',String(rows.length)],['Replay steps',String(steps.length)],['Operation checks',String(audit.operationChecks.length)],['Orphan account histories',String(audit.orphans.length)]]},
  {name:'Accounts',numeric:[10,11,12,14],rows:[['Item code','Description','Version','UOM','Location','Batch','Serial','Bucket','Condition','Replay status','Current quantity','Reserved','Movement steps','First recorded','Last recorded','Current version','First request','Last request','Balance ID','Issues','Unverified'],...rows.map(x=>[x.p.code,x.p.description??'',x.p.productVersion,x.p.uom,x.p.locationId,x.p.batch,x.p.serial,x.p.bucket,x.p.condition,x.status,q(x.count),q(x.held),String(x.steps.length),x.steps[0]?.operation.recordedAt??'',x.steps.at(-1)?.operation.recordedAt??'',x.p.accountVersion,x.steps[0]?.operation.requestId??'',x.steps.at(-1)?.operation.requestId??'',x.p.accountId,x.replayIssues.join(' · '),x.replayWarnings.join(' · ')])]},
  {name:'Replay_steps',numeric:[11,12,13],rows:[['Balance ID','Item code','Version','UOM','Sequence','Request ID','Operation','Recorded at','Entry ID','Bucket after','Location after','Signed change','Before quantity','After quantity','Before version','After version'],...steps.map(({row,step},i)=>[row.p.accountId,row.p.code,row.p.productVersion,row.p.uom,String(i+1),step.operation.requestId,movementLabel(step.operation.action),step.operation.recordedAt,step.leg.entryId,step.leg.bucket,step.leg.location??'',signed(BigInt(step.leg.deltaMicro)),step.leg.beforeMicro===null?'':q(BigInt(step.leg.beforeMicro)),step.leg.afterMicro===null?'':q(BigInt(step.leg.afterMicro)),step.leg.beforeVersion??'',step.leg.afterVersion??''])]},
  {name:'Operation_checks',rows:[['Type','Request or account','Operation','Recorded at','Finding','Last quantity','Last version'],...audit.operationChecks.map(x=>['Operation',x.requestId,movementLabel(x.action),x.recordedAt,x.issue,'','']),...audit.orphans.map(x=>['Orphan account history',x.accountId,'',x.steps.at(-1)?.operation.recordedAt??'','No current balance account was returned',x.lastQuantity,x.lastVersion])]}
 ]);
}
