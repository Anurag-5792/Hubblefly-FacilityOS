import {formatQuantity as q} from '../domain/quantity.ts';
import {reportWorkbook,type ReportSheet} from '../masters/p3-xlsx-transfer.ts';
type Item={code:string;productVersion:string;uom:string};
type Holder={employeeHomeEntity:string;employeeId:string};
type Tracking={accountId:string;batch:string;serial:string;locationId:string;accountVersion:string};
type Account=Item&Tracking&{bucket:string;quantityMicro:string;custodianHomeEntity:string|null;custodianEmployeeId:string;description:string|null};
type Open=Item&Holder&Tracking&{issueCommandId:string;employeeName:string;department?:string;issuedMicro:string;returnedMicro:string;outstandingMicro:string};
type Leg={bucket:string;accountId:string;deltaMicro:string;location:string};
export type CustodyEvent={requestId:string;action:string;recordedAt:string;operatorId:string;result:Item&Holder&{
 requestId:string;commandId:string;originalIssueId?:string;condition?:string;action:string;state:string;stockChanged:boolean;quantityMicro:string;movements:Leg[];
 movementDate?:string;reference?:string;entryMethod?:string;photoSha256?:string;remarks?:string
}};
export type CustodyScope={hostEntity:string;hostSite:string;hostWarehouse:string};
type Read=(command:unknown,signal:AbortSignal)=>Promise<unknown>;
const incomplete='The warehouse records changed or could not be matched. Refresh to check again.';
function amount(s:string){
 if(typeof s!=='string'||!/^(0|[1-9]\d{0,18})$/.test(s))throw Error(incomplete);
 return BigInt(s);
}
function day(s:string){
 if(!/^\d{4}-\d\d-\d\d$/.test(s)||!Number.isFinite(Date.parse(s))||new Date(s).toISOString().slice(0,10)!==s)throw Error(incomplete);
 return Date.parse(s)/86400000;
}
function recordedDate(s:string){return new Date(Date.parse(s)+19800000).toISOString().slice(0,10);}
export async function readCustody(read:Read,scope:CustodyScope,signal:AbortSignal,today:string){
 async function scan<T>(action:'CUSTODY'|'HISTORY'|'BALANCES',key:keyof T,query=''){
  const rows:T[]=[];let after='';
  for(let page=0;page<20;page++){
   signal.throwIfAborted();
   const data=await read({action,...scope,query,after,...(action==='BALANCES'?{locationId:''}:{})},signal) as {state:string;rows:T[]};
   signal.throwIfAborted();
   if(data.state!==action+'_VERIFIED'||!Array.isArray(data.rows)||data.rows.length>101)throw Error(incomplete);
   for(const row of data.rows.slice(0,100)){
    const id=row[key];
    if(typeof id!=='string'||id<=after)throw Error(incomplete);
    after=id;rows.push(row);
   }
   if(data.rows.length<=100)return rows;
  }
  throw Error('More than 2,000 records in a warehouse register. No partial statement has been produced.');
 }
 async function snapshot(){
  const [open,accounts]=await Promise.all([scan<Open>('CUSTODY','issueCommandId'),scan<Account>('BALANCES','accountId')]);
  const [out,back]=await Promise.all([scan<CustodyEvent>('HISTORY','requestId','ISSUE'),scan<CustodyEvent>('HISTORY','requestId','RETURN')]);
  return {open,accounts,events:[...out.filter(e=>e.action==='ISSUE'),...back.filter(e=>e.action==='RETURN')]};
 }
 const before=await snapshot();
 if(JSON.stringify(before)!==JSON.stringify(await snapshot()))throw Error(incomplete);
 return reconcileCustody(before.events,before.accounts,before.open,today);
}
export function reconcileCustody(events:CustodyEvent[],accounts:Account[],open:Open[],today:string){
 const ledger=new Map(accounts.map(a=>[a.accountId,a]));
 const balances=new Map(open.map(x=>[x.issueCommandId,x]));
 if(ledger.size!==accounts.length||balances.size!==open.length)throw Error(incomplete);
 const trail=new Map<string,CustodyEvent[]>(),seen=new Set<string>(),holds=new Map<string,bigint>();
 for(const e of events){
  const r=e.result;
  if(!e.requestId||seen.has(e.requestId)||e.requestId!==r.commandId||e.requestId!==r.requestId||e.action!==r.action||
    !['ISSUE','RETURN'].includes(e.action)||!r.stockChanged||r.state!=='COMMITTED'||!amount(r.quantityMicro)||!r.employeeId||!r.employeeHomeEntity)
    throw Error(incomplete);
  seen.add(e.requestId);
  if(e.action==='RETURN'){
   if(!r.originalIssueId)throw Error(incomplete);
   const list=trail.get(r.originalIssueId)??[];
   list.push(e);trail.set(r.originalIssueId,list);
  }
 }
 function linked(e:CustodyEvent){
  const v=e.result,isIssue=e.action==='ISSUE',quantity=amount(v.quantityMicro),sign=isIssue?1n:-1n;
  const custody=v.movements.find(m=>m.bucket==='CUSTODY'),other=v.movements.find(m=>m.bucket!=='CUSTODY');
  if(!custody||!other||v.movements.length!==2||custody.deltaMicro!==String(quantity*sign)||other.deltaMicro!==String(-quantity*sign)||
     (!isIssue&&!['GOOD','DAMAGED','QUARANTINE'].includes(v.condition??''))||
     other.bucket!==(isIssue||v.condition==='GOOD'?'AVAILABLE':v.condition))throw Error(incomplete);
  const a=ledger.get(custody.accountId),b=ledger.get(other.accountId);
  if(!a||!b||a.bucket!=='CUSTODY'||b.bucket!==other.bucket||a.custodianEmployeeId!==v.employeeId||a.custodianHomeEntity!==v.employeeHomeEntity||
    a.batch!==b.batch||a.serial!==b.serial||a.locationId!==b.locationId||custody.location!==a.locationId||other.location!==b.locationId||
    [a,b].some(x=>x.code!==v.code||x.uom!==v.uom||x.productVersion!==v.productVersion)||a.serial&&quantity!==1000000n)throw Error(incomplete);
  return a;
 }
 const rows=events.filter(e=>e.action==='ISSUE').map(issue=>{
  const a=linked(issue),id=issue.requestId,v=issue.result,issued=amount(v.quantityMicro),line=balances.get(id);
  const returns=(trail.get(id)??[]).sort((x,y)=>Date.parse(x.recordedAt)-Date.parse(y.recordedAt));
  const notes:string[]=[];
  let good=0n,damaged=0n,quarantine=0n;
  for(const ret of returns){
   if(linked(ret).accountId!==a.accountId)throw Error(incomplete);
   const n=amount(ret.result.quantityMicro);
   if(ret.result.condition==='GOOD')good+=n;
   else if(ret.result.condition==='DAMAGED')damaged+=n;
   else quarantine+=n;
  }
  const returned=good+damaged+quarantine,remaining=issued-returned;
  if(remaining<0n)throw Error(incomplete);
  if(!!line!==(remaining>0n)||line&&(line.accountId!==a.accountId||line.accountVersion!==a.accountVersion||
    line.employeeId!==v.employeeId||line.employeeHomeEntity!==v.employeeHomeEntity||line.code!==v.code||line.productVersion!==v.productVersion||
    line.locationId!==a.locationId||line.batch!==a.batch||line.serial!==a.serial||line.uom!==v.uom||
    amount(line.issuedMicro)!==issued||amount(line.returnedMicro)!==returned||amount(line.outstandingMicro)!==remaining))
    notes.push('Open custody differs from issue and return history');
  holds.set(a.accountId,(holds.get(a.accountId)??0n)+remaining);balances.delete(id);trail.delete(id);
  const start=v.movementDate||recordedDate(issue.recordedAt);
  const days=day(remaining?today:recordedDate(returns.at(-1)!.recordedAt))-day(start);
  if(days<0)notes.push('Check issue date');
  return {issue,a,line,returns,issued,good,damaged,quarantine,returned,remaining,start,days,notes};
 });
 if(trail.size||balances.size)throw Error(incomplete);
 const mismatches=new Set<string>();
 for(const a of accounts.filter(a=>a.bucket==='CUSTODY')){
  if(!holds.has(a.accountId)&&amount(a.quantityMicro))throw Error(incomplete);
  if((holds.get(a.accountId)??0n)!==amount(a.quantityMicro))mismatches.add(a.accountId);
 }
 return rows.map(row=>{
  if(mismatches.has(row.a.accountId))row.notes.push('Employee balance differs from all open issues');
  const status=row.notes.length?'Check':!row.remaining?'Returned':row.returned?'Partial':'Open';
  return {...row,status};
 }).sort((a,b)=>Number(!!b.remaining)-Number(!!a.remaining)||b.days-a.days||a.issue.requestId.localeCompare(b.issue.requestId));
}
export type Held=ReturnType<typeof reconcileCustody>[number];
export const clearCustody={term:'',by:'All fields',status:'Outstanding',age:0};
export function selectCustody(rows:Held[],f:typeof clearCustody){
 const term=f.term.trim();
 return rows.filter(({a,issue,line,returns,remaining,damaged,quarantine,days,status})=>{
  if(f.age&&(!remaining||days<f.age))return false;
  if(f.status==='Outstanding'?!remaining:f.status==='Damage or quarantine'?!damaged&&!quarantine:f.status&&f.status!==status)return false;
  if(!term)return true;
  if(f.by==='Serial')return a.serial===term;
  if(f.by==='Batch')return a.batch===term;
  if(f.by==='Item')return a.code===term;
  if(f.by==='Employee ID')return issue.result.employeeId===term;
  return [a.code,a.description,a.productVersion,a.locationId,a.batch,a.serial,issue.result.employeeHomeEntity,issue.result.employeeId,line?.employeeName,line?.department,
    issue.operatorId,issue.result.reference,issue.requestId,...returns.map(x=>x.requestId)].some(t=>t?.toLowerCase().includes(term.toLowerCase()));
 });
}
export function custodyTotals(rows:Held[]){
 const units=new Map<string,{issued:bigint;good:bigint;damaged:bigint;quarantine:bigint;remaining:bigint}>();
 for(const row of rows){
  if(row.notes.length)continue;
  const s=units.get(row.a.uom)??{issued:0n,good:0n,damaged:0n,quarantine:0n,remaining:0n};
  for(const k of ['issued','good','damaged','quarantine','remaining'] as const)s[k]+=row[k];
  units.set(row.a.uom,s);
 }
 return Array.from(units.entries());
}

export function custodySheets(rows:Held[],scope:CustodyScope,at:string,f:typeof clearCustody):ReportSheet[]{
 if(!rows.length)throw Error('No matching issues.');
 const prefix=['Issue ID','Employer','Employee ID','Item','Version','UOM','Location','Batch','Serial'];
 const keys=({issue,a}:Held)=>[issue.requestId,issue.result.employeeHomeEntity,issue.result.employeeId,a.code,a.productVersion,a.uom,a.locationId,a.batch,a.serial];
 return [
  {name:'Overview',rows:[['Employee custody','Singapore test'],['Warehouse',[scope.hostEntity,scope.hostSite,scope.hostWarehouse].join(' / ')],
   ['As of IST',at],['Search',f.by+' · '+(f.term||'All')],['Status',f.status||'All'],['Minimum days open',String(f.age)],
   ['Matching issues',String(rows.length)],['Excluded from totals',String(rows.filter(x=>x.notes.length).length)],
   ['Basis','Days run from the movement date or the recorded date in IST, to today or the last return. Age is not a due date.'],
   ['Employee details','Names and departments come from active custody. Use employee ID and employer for returned items.']]},
  {name:'Totals',rows:[['UOM','Issued','Returned good','Damaged','Quarantine','Outstanding'],...custodyTotals(rows).map(([u,t])=>[u,q(t.issued),q(t.good),q(t.damaged),q(t.quarantine),q(t.remaining)])],numeric:[1,2,3,4,5]},
  {name:'Issues',rows:[[...prefix,'Employee','Department','Issue date IST','Date source','Days held','Issued','Returned good','Damaged','Quarantine','Outstanding','Status','Reference','Operator','Recorded at','Checks','Account ID','Entry method','Remarks','Photo SHA-256'],
   ...rows.map(r=>[...keys(r),r.line?.employeeName??'',r.line?.department??'',r.start,r.issue.result.movementDate?'Movement':'Posting',String(r.days),
    q(r.issued),q(r.good),q(r.damaged),q(r.quarantine),q(r.remaining),r.status,r.issue.result.reference??'',r.issue.operatorId,r.issue.recordedAt,r.notes.join(' / '),r.a.accountId,
    r.issue.result.entryMethod??'',r.issue.result.remarks??'',r.issue.result.photoSha256??''])],numeric:[13,14,15,16,17,18]},
  {name:'Returns',rows:[[...prefix,'Return ID','Returned on IST','Condition','Quantity','Operator','Recorded at'],
   ...rows.flatMap(r=>r.returns.map(t=>[...keys(r),t.requestId,recordedDate(t.recordedAt),t.result.condition!,q(amount(t.result.quantityMicro)),t.operatorId,t.recordedAt]))],numeric:[12]}
 ];
}
export const custodyWorkbook=(...args:Parameters<typeof custodySheets>)=>reportWorkbook(custodySheets(...args));
