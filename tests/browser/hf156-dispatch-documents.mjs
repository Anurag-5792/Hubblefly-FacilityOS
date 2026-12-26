/** Mounted Next/Chromium employee account and real HTTP deny tests. No live credentials or provider session. */
import QRCode from 'qrcode';
import sharp from 'sharp';
import jsQR from 'jsqr';
import assert from 'node:assert/strict';
import {spawn,execFileSync} from 'node:child_process';
import {mkdtemp,readFile,rm} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join,resolve} from 'node:path';
import {fileURLToPath} from 'node:url';
import {setTimeout as sleep} from 'node:timers/promises';
const ROOT=resolve(fileURLToPath(new URL('../..',import.meta.url))),PORT=31226,base='http://127.0.0.1:'+PORT;
let server,browser,ws,tmp,sequence=0,tail='';
const pending=new Map();
async function wait(f,label,ms=25000){const end=Date.now()+ms;while(Date.now()<end){try{if(await f())return;}catch{}await sleep(100);}throw Error('HF101_TIMEOUT_'+label+'; '+tail.slice(-1200));}
function chrome(){for(const name of ['google-chrome','google-chrome-stable','chromium','chromium-browser'])try{return execFileSync('which',[name],{encoding:'utf8'}).trim();}catch{}throw Error('CHROME_MISSING');}
function send(method,params={}){const id=++sequence;return new Promise((resolve,reject)=>{pending.set(id,{resolve,reject});ws.send(JSON.stringify({id,method,params}));});}
async function run(expression){const r=await send('Runtime.evaluate',{expression,returnByValue:true,awaitPromise:true,userGesture:true});if(r.exceptionDetails)throw Error('JS '+JSON.stringify(r.exceptionDetails));return r.result?.value;}
const has=t=>run('document.body.innerText.includes('+JSON.stringify(t)+')');
const mock='('+(()=>{
 const original=window.fetch.bind(window);window.__calls=[];window.__deny=false;let sharedRoleList=['STORES_IN_CHARGE'],sharedRevision=2;
 window.fetch=async(input,options={})=>{
 const path=typeof input==='string'?input:new URL(input.url).pathname;
 if(!['/api/hft/employee-account','/api/hft/masters/catalog','/api/hft/employee-master','/api/hft/governed-masters','/api/hft/phase1-direct','/api/hft/phase1-inventory','/api/hft/qr-media','/api/hft/settings/roles'].includes(path))return original(input,options);
 const p=JSON.parse(options.body);window.__calls.push({path,...p});
 if(location.search.includes('qa186')&&path.endsWith('/phase1-inventory')){
  const id=n=>'00000000-0000-4000-8000-'+String(n).padStart(12,'0');
  const balances=Array.from({length:105},(_,i)=>{const n=i+1;return {accountId:id(2000+n),code:'REPLAY-'+n,description:'Replay stock fixture',productVersion:'STOCK',uom:'Nos',tracking:'BATCH_SERIAL',locationId:'BIN-R',batch:'LOT-R',serial:'SN-R'+n,bucket:'AVAILABLE',condition:'GOOD',custodianEmployeeId:'',custodianHomeEntity:null,quantityMicro:'1000000',reservedMicro:'0',accountVersion:'1',serialState:'AVAILABLE',serialWarehouseId:'WH1',serialRegistryVersion:'1',serialBatchNo:'LOT-R'};});
  if(p.action==='BALANCES')return Response.json({state:'BALANCES_VERIFIED',rows:balances.filter(x=>x.accountId>p.after).slice(0,101)});
  if(p.action==='HISTORY'){const rows=balances.slice(0,104).map((a,i)=>{const n=i+1;return {requestId:id(n),action:'OPENING',actor:'qa186-subject',operatorId:'OWNER-A',recordedAt:'2026-12-16T00:00:00Z',result:{code:a.code,productVersion:a.productVersion,uom:a.uom,quantityMicro:'1000000',stockChanged:true,movements:[
   {entryId:String(n*2-1),accountId:null,bucket:'EXTERNAL',location:null,deltaMicro:'-1000000',beforeVersion:null,afterVersion:null,beforeMicro:null,afterMicro:null},
   {entryId:String(n*2),accountId:a.accountId,bucket:a.bucket,location:a.locationId,deltaMicro:'1000000',beforeVersion:null,afterVersion:n===101?'2':'1',beforeMicro:null,afterMicro:'1000000',warehouseId:'WH1'}]}};});
   return Response.json({state:'HISTORY_VERIFIED',rows:rows.filter(x=>x.requestId>p.after).slice(0,101)});
  }
 }
 if(location.search.includes('qa183')&&path.endsWith('/phase1-inventory')&&p.action==='HISTORY'){
  const id=n=>'00000000-0000-4000-8000-'+String(n).padStart(12,'0');
  const leg=(n,delta)=>({entryId:String(n),accountId:n%2?id(700+n):null,bucket:n%2?'AVAILABLE':'EXTERNAL',location:n%2?'BIN-1':null,deltaMicro:delta,beforeVersion:n%2?'1':null,afterVersion:n%2?'2':null,beforeMicro:n%2?'0':null,afterMicro:n%2?delta:null});
  const rows=Array.from({length:105},(_,i)=>{const n=i+1;return {requestId:id(n),action:'OPENING',actor:'qa183-subject',operatorId:'OWNER-A',recordedAt:'2026-12-16T00:00:00Z',result:{code:'PART-'+n,productVersion:'STOCK',uom:'Nos',quantityMicro:'1000000',locationId:'BIN-1',batch:'LOT-183',serial:'SER-'+n,reference:'REF-'+n,stockChanged:true,movements:[leg(n*2-1,'-1000000'),leg(n*2,'1000000')]}};});
  const child=(n,action,parent,serial='SER-'+n)=>({...rows[n-1],action,result:{...rows[n-1].result,groupRequestId:id(parent),serial}});
  rows[19]=child(20,'CONSUME',80);rows[20]=child(21,'ASSEMBLE',80);rows[39]=child(40,'DISPATCH',90,'SER-DISPATCH');
  rows[79]={...rows[79],action:'BUILD',result:{code:'DRONE-A',reference:'JOB-183',stockChanged:true,lines:[{requestId:id(20)},{requestId:id(21)}]}};
  rows[89]={...rows[89],action:'SHIP',result:{code:'SHIP-183',reference:'TDC/183',stockChanged:true,lines:[{requestId:id(40)}]}};
  return Response.json({state:'HISTORY_VERIFIED',rows:rows.filter(x=>x.requestId>p.after).slice(0,101)});
 }
 if(location.search.includes('qa182')&&path.endsWith('/phase1-direct')&&p.action==='LIST'&&p.kind==='ITEM'){
  const rows=Array.from({length:105},(_,i)=>{
   const code='CAT-'+String(i+1).padStart(4,'0'),complete=i===0,battery=i===1;
   const specification=complete?{componentType:'ESC',properties:[],make:'T-Motor',model:'F40',partNumber:'E-40',dimensions:[],ratings:[{parameter:'Current',value:'40',unit:'A'},{parameter:'Voltage',value:'24',unit:'V'}]}:
    battery?{componentType:'Battery',properties:[{parameter:'Chemistry',value:'LiPo'}],make:'Hubblefly',model:'',partNumber:'',dimensions:[],ratings:[{parameter:'Capacity',value:'4500',unit:'mAh'}]}:null;
   return {code,description:battery?'Hubblefly LiPo battery 4500 mAh':'Synthetic catalogue item '+(i+1),uom:'Nos',tracking:battery?'BATCH_SERIAL':'BATCH',active:i!==104,version:'1',availableMicro:i===0?'2000000':'0',itemGroups:complete?['Power']:[],versions:i===103?[]:[{version_code:'STOCK',identity_kind:'STOCK',state:'ACTIVE'}],specification};
  });
  return Response.json({state:'LIST_VERIFIED',kind:'ITEM',rows:rows.filter(x=>x.code>p.after).slice(0,101),groupOptions:['Power']});
 }
 if(location.search.includes('qa203')&&path.endsWith('/phase1-inventory')&&p.action==='CONTEXT'){
  const scope={legalEntityId:'FIX111',siteId:'SITE1',warehouseId:'WH1',roles:['STORES_IN_CHARGE']};
  return Response.json({state:'CONTEXT_VERIFIED',scopes:[scope,{...scope,warehouseId:'WH2'},{...scope,warehouseId:'WH3',roles:['STORES_OPERATOR']},{...scope,legalEntityId:'OTHER',warehouseId:'WH4'}]});
 }
 if(location.search.includes('qa202')){
  const stock=Array.from({length:205},(_,i)=>({code:i===204?'SFG-FIXTURE':'MAT-'+(1000+i),description:'Fixture item',productVersion:'STOCK',uom:'Nos',tracking:'BATCH_SERIAL'})).filter(x=>!p.query||x.code.includes(p.query));
  if(path.endsWith('/phase1-inventory')&&p.action==='CATALOG')return Response.json({state:'CATALOG_VERIFIED',items:stock.slice(0,101),locations:[],suppliers:[],recipients:[]});
  if(path.endsWith('/phase1-direct')&&p.action==='LIST'&&p.kind==='ITEM')return Response.json({state:'LIST_VERIFIED',kind:'ITEM',rows:stock.filter(x=>x.code>p.after).slice(0,101).map(x=>({...x,active:true,version:'1',versions:[{version_code:'STOCK',state:'ACTIVE'},{version_code:'OLD',state:'RETIRED'}],itemGroups:[],availableMicro:'1000000'}))});
 }
 if(location.search.includes('qa181')&&path.endsWith('/phase1-direct')&&p.action==='LIST'&&p.kind==='ITEM'){
  const specification={componentType:'ESC',properties:[],make:'T-Motor',model:'Fixture 1',partNumber:'E-40',dimensions:[{parameter:'Length',value:'35',unit:'mm'}],ratings:[{parameter:'Current',value:'40',unit:'A'},{parameter:'Voltage',value:'24',unit:'V'}]};
  const primary={code:'ITEM-A',description:'Synthetic tracked item',specification,active:true,version:'1',versions:[{version_code:'STOCK',state:'ACTIVE'},{version_code:'V0',state:'RETIRED'}],tracking:'BATCH_SERIAL',uom:'Nos',itemGroups:['Power'],availableMicro:'0'};
  const other={...primary,code:'ITEM-B',active:false,specification:{...specification,model:'Fixture 2'}};
  return Response.json({state:'LIST_VERIFIED',kind:'ITEM',rows:p.query==='T Motor 40A ESC'?[primary,other]:p.query==='ITEM-A'?[{...primary,version:window.__stale181?'2':'1'}]:[]});
 }
 if(location.search.includes('qa180')&&path.endsWith('/phase1-inventory')&&p.action==='BALANCES'){
  const rows=Array.from({length:105},(_,i)=>({accountId:String(1001+i),code:'FIXTURE-'+(i+1),description:'Synthetic stock fixture',productVersion:'STOCK',uom:'Nos',tracking:'BATCH_SERIAL',locationId:'BIN1',batch:'LOT-A',serial:'SN-'+(i+1),bucket:'AVAILABLE',condition:'GOOD',custodianEmployeeId:'',custodianHomeEntity:null,quantityMicro:'1000000',reservedMicro:i===0?'1000000':'0',accountVersion:'1',serialState:'AVAILABLE',serialWarehouseId:'WH1',serialRegistryVersion:'1',serialBatchNo:i===100?'WRONG':'LOT-A'}));
  return Response.json({state:'BALANCES_VERIFIED',rows:rows.filter(x=>x.accountId>p.after).slice(0,101)});
 }
 if(location.search.includes('qa178')&&path.endsWith('/phase1-inventory')){
  const position={code:'PART-A',productVersion:'V1',uom:'Nos',batch:'LOT-178',serial:'SN-178',locationId:'BIN2',accountVersion:'2',accountId:'B'};
  const employee={employeeId:'E178',employeeHomeEntity:'OTHER'};
  if(p.action==='BALANCES')return Response.json({state:'BALANCES_VERIFIED',rows:[
   {...position,accountId:'A',bucket:'AVAILABLE',quantityMicro:'0'},
   {...position,bucket:'CUSTODY',custodianEmployeeId:'E178',custodianHomeEntity:'OTHER',description:'Test part',quantityMicro:'1000000'}]});
  if(p.action==='CUSTODY')return Response.json({state:'CUSTODY_VERIFIED',rows:[{...position,...employee,issueCommandId:'ISS-178',employeeName:'Fixture holder',issuedMicro:'1000000',returnedMicro:'0',outstandingMicro:'1000000'}]});
  if(p.action==='HISTORY')return Response.json({state:'HISTORY_VERIFIED',rows:p.query==='ISSUE'?[{
   requestId:'ISS-178',action:'ISSUE',recordedAt:'2026-10-01T08:30:00Z',operatorId:'OP178',result:{...position,...employee,requestId:'ISS-178',action:'ISSUE',commandId:'ISS-178',state:'COMMITTED',quantityMicro:'1000000',stockChanged:true,
    movements:[{accountId:'A',bucket:'AVAILABLE',deltaMicro:'-1000000',location:'BIN2'},{accountId:'B',bucket:'CUSTODY',deltaMicro:'1000000',location:'BIN2'}]}}]:[]});
 }
 if(path.endsWith('/qr-media')&&['RESOLVE','REPRINT'].includes(p.action)){
  const code='HFTQ2-12345678-1234-4234-8234-123456789ab'+(p.code==='new-alias'||p.code.endsWith('d')?'d':'c');
  return Response.json({state:p.action==='REPRINT'?'LABEL_REPRINTED':'LABEL_RESOLVED',kind:'SERIAL',code,legalEntityId:p.hostEntity,siteId:p.hostSite,warehouseId:p.warehouseId,fields:{itemCode:'ITEM-A',productVersion:'STOCK',uom:'Nos',controlType:'BATCH_SERIAL',batchNo:'QR-LOT',serialNo:'QR-SERIAL'},stockChanged:false,qrDataUrl:window.__fixtureQR[code.slice(-1)]});
 }
 if(path.endsWith('/qr-media')&&p.action==='ISSUE_LABEL'){return Response.json({state:'LABEL_ISSUED',kind:'ITEM',code:'HFTQ2-12345678-1234-4234-8234-123456789abc',legalEntityId:p.hostEntity,siteId:p.hostSite,warehouseId:p.warehouseId,fields:{itemCode:p.identity.itemCode,productVersion:p.identity.productVersion,uom:'Nos',controlType:'BATCH_SERIAL'},stockChanged:false,qrDataUrl:'data:image/png;base64,iVBORw0KGgo='});}
 if(location.search==='?auth200'&&path.endsWith('employee-account')&&!window.__restored)return Response.json({state:'UNAVAILABLE'},{status:window.__forbid?403:401});
 if(window.__deny)return Response.json({state:'UNAVAILABLE',code:'HF101_SESSION_REQUIRED'},{status:401});
 if(path.endsWith('/settings/roles')&&p.action==='BOOTSTRAP')return Response.json({state:'CONNECTED',actorEmployeeId:'OWNER-A',scopes:[{legalEntityId:'FIX111',siteId:'SITE1',warehouseId:'WH1'}]});
 if(location.search.includes('qa189')&&path.endsWith('/phase1-direct')){
  const models=['A','B'].map((name,i)=>({modelId:'a17e1bda-1027-4227-a244-51b031eb12a'+i,name,variant:'Trial',revision:1}));
  const child='d28c0000-0000-4000-8000-000000000189';
  if(p.action==='PLAN_DIRECTORY'){
   const saved=JSON.parse(sessionStorage.getItem('hf189.sfg')||'null');
   const revisions=saved?[{revisionId:child,bomId:'assembly',subjectKind:'SFG',itemCode:saved.itemCode,versionCode:saved.versionCode,
    latest:true,active:false,revision:1,...(p.codes==='[]'?{modelIds:saved.modelIds}:{})}]:[];
   const items=[{itemCode:'SFG-ARM',description:'Arm assembly'},{itemCode:'PART-A',description:'Motor clamp'}]
    .filter(x=>!p.codes&&x.itemCode.includes(p.query)).map(x=>({...x,versionCode:'V1',uom:'Nos'}));
   return Response.json({state:'PLANNING_DIRECTORY',models,revisions,items});
  }
  if(p.action==='BOM_CREATE'){
   const draft=JSON.parse(p.payload);
   if(draft.subjectKind==='SFG')sessionStorage.setItem('hf189.sfg',p.payload);
   else window.__parent189=draft;
   return Response.json({state:'COMMITTED',durable:true,requestId:p.requestId});
  }
  if(p.action==='BOM_ACTIVATE')throw Error('Unexpected activation');
 }
 if(location.search==='?view=bom-review'&&path.endsWith('/phase1-direct')){
  if(p.action==='PLAN_DIRECTORY'){
   const items=JSON.parse(p.codes||'[]').filter(x=>x!=='MISSING').map(itemCode=>({itemCode,versionCode:'V1',uom:'Nos',tracking:'BATCH',description:'Test part'}));
   return Response.json({state:'PLANNING_DIRECTORY',models:[{modelId:'a17e1bda-1027-4227-a244-51b031eb12a0',name:'Synthetic model',variant:'Trial',revision:1}],revisions:[],items});
  }
  if(p.action==='BOM_CREATE'){
   window.__draft173=options.headers['x-hft-planning']==='bom'&&JSON.parse(p.payload);
   return Response.json({state:'COMMITTED',durable:true,requestId:p.requestId});
  }
  if(p.action==='PLAN_SOURCE')return Response.json({state:'PLANNING_SOURCE',sources:[],stock:[],catalog:{state:'CATALOG',scope:{legalEntityId:p.hostEntity,siteId:p.hostSite,warehouseId:p.hostWarehouse},scopeName:{companyName:'Sample',siteName:'Test',warehouseName:'Store'},asOf:new Date().toISOString(),models:[],rootRevisionId:null,nodes:null,stockAdmitted:false,sourceEpoch:'d'.repeat(64)}});
 }
 if(path.endsWith('/phase1-direct')&&p.action==='SHARE_ROLE'){sharedRoleList=JSON.parse(p.ordinaryRoles);sharedRevision++;return Response.json({state:'COMMITTED',durable:true,requestId:p.requestId,kind:'EMPLOYEE',action:p.action,code:p.code,after:{employee_id:p.code,home_entity:p.homeEntity,host_entity:p.hostEntity,host_site:p.hostSite,host_warehouse:p.hostWarehouse,active:true,ordinary_roles:sharedRoleList,revision:sharedRevision}});}
 if(path.endsWith('employee-account')&&p.action==='CONTEXT'&&sessionStorage.getItem('fixture.shared')==='1')return Response.json({state:'PENDING_ROLE',employeeId:'SHARED-A',fullName:'Synthetic Shared',email:'shared@example.invalid',legalEntityId:'FIX-HOME',siteId:'HOME',expiresAt:Math.floor(Date.now()/1000)+600,registrationWarehouses:[],scopes:[],phase1DirectEnabled:true,phase1InventoryEnabled:true,qrMediaEnabled:true});
 if(path.endsWith('employee-account')&&p.action==='CONTEXT')return Response.json({state:'ROLE_ASSIGNED',employeeId:'OWNER-A',fullName:'Synthetic Owner',email:'owner@example.invalid',legalEntityId:'FIX111',siteId:'SITE1',expiresAt:Math.floor(Date.now()/1000)+600,registrationWarehouses:['WH1'],scopes:[{warehouseId:'WH1',permissions:['roles.read','stock.read']}],governedMastersEnabled:false,employeeMasterEnabled:false,masterReadEnabled:true,grnWorkflowAvailable:false,stockReadEnabled:false,employeeCountEnabled:false,phase1DirectEnabled:true,phase1InventoryEnabled:true,qrMediaEnabled:false});
 if(path.endsWith('employee-account')&&p.action==='DIRECTORY'){const rows=[{employeeId:'CUST-00000000000000000000000000000001',fullName:'Fixture Recipient',department:'Stores custody',designation:'Recipient only',active:true,email:null,registrationStatus:'BINDING_REQUIRED'},{employeeId:'EMP-A',fullName:'Synthetic Colleague',department:'QA',designation:'Operator',active:true,email:null,registrationStatus:'UNREGISTERED'}];return Response.json({state:'DIRECTORY_VERIFIED',employees:rows.filter(x=>x.employeeId.toLowerCase().includes(p.query.toLowerCase())||x.fullName.toLowerCase().includes(p.query.toLowerCase())),limit:30});}
 if(path.endsWith('/phase1-direct')&&p.kind==='SUPPLIER'&&['CREATE','EDIT'].includes(p.action)){const rows=JSON.parse(sessionStorage.getItem('hf162.fixture.suppliers')??'[]'),previous=rows.find(x=>x.code===p.code),contact=p.supplierContact?JSON.parse(p.supplierContact):previous?.contact??{contactPerson:'',mobile:'',email:'',address:'',gstNumber:''},version=String(Number(previous?.version??0)+1);const row={code:p.code,legalName:p.legalName,active:true,version,contact};sessionStorage.setItem('hf162.fixture.suppliers',JSON.stringify([...rows.filter(x=>x.code!==p.code),row]));return Response.json({state:'COMMITTED',requestId:p.requestId,kind:p.kind,code:p.code,action:p.action,durable:true,after:{legal_entity_id:p.hostEntity,supplier_id:p.code,legal_name:p.legalName,active:true,version:Number(version),contact}});}
 if(p.action==='OPERATIONAL_MIS'&&window.__denyMis204)return new Response(null,{status:403});
 if(path.endsWith('/phase1-direct')&&p.action==='OPERATIONAL_MIS')return Response.json({state:'OPERATIONAL_MIS_VERIFIED',asOf:new Date().toISOString(),scope:{legalEntityId:p.hostEntity,siteId:p.hostSite,warehouseId:p.hostWarehouse},metrics:{activeItems:180,activeIdentities:179,suppliers:1,employees:2,availableItems:1,positiveAccounts:1,serials:0,movements:3,recentMovements:3,models:1,bomRevisions:0,bomActivations:0},stockByUom:[{uom:'Meter',availableMicro:'2000000',custodyMicro:'0',exceptionMicro:'0'},{uom:'Nos',availableMicro:'1000000',custodyMicro:'0',exceptionMicro:'0'}],movementCounts:[{kind:'OPENING',total:1,recent:1},{kind:'ISSUE',total:1,recent:1},{kind:'RETURN',total:1,recent:1}],sourceRevision:'2026-12-14T15:34:09.610Z',sourceBaselineVerified:true,sourceCounts:{Opening:777,IN:1,Out:164,'Current Stock':616,HFT:139,SERIAL_REFERENCE:9537,BATCH_REFERENCE:462,LEGACY_STICKER:9997},unresolvedCandidates:541});
 if(location.search==='?qa168'){
  const number='HFTD/2627/000001',releaseId='release-167';
  if(p.action==='DISPATCH_DRAFT_SAVE'){
   const value=JSON.parse(p.payload),r=window.__outward;
   if(!value.transition){
    window.__number=p.code;
    const {body,...source}=JSON.parse(p.source);window.__attached=options.headers['x-hft-invoice']==='attach'&&!!body;
    window.__outward={source:{...source,requestId:p.requestId},state:'DRAFT',stockChanged:false,revision:1,externalEwayBillStatus:'NOT_RECORDED',document:value};
   }else if(value.transition==='LOCK_INVOICE'&&r.state==='DRAFT'){
    r.state='LOCKED';r.revision=2;
    r.invoice={code:p.code,revision:'2',lockId:p.requestId,lockedBy:'OWNER-A',employer:'FIX111',lockedAt:'2026-12-15',number:r.document.documentNumber,date:r.document.documentDate,entity:p.hostEntity,site:p.hostSite,warehouse:p.hostWarehouse};
   }else if(value.transition==='CREATE_CHALLAN'&&r.state==='LOCKED'){
    r.state='CHALLAN_READY';r.revision=3;r.challanId=p.requestId;
   }else throw Error('WRONG_TRANSITION');
   return Response.json({state:'COMMITTED',requestId:p.requestId,durable:true,kind:p.kind,code:p.code,after:window.__outward});
  }
  const code=window.__number,record=window.__outward;
  if(p.action==='DISPATCH_EWAY_EVENT'){
   const prev=record.eway;
   if(p.previousId!==prev.requestId||p.lockId!==prev.lockId||p.event!=='CANCEL'||prev.event||p.expectedVersion!=='3')throw Error('BAD_EVENT');
   const after={...prev,requestId:p.requestId,previousId:p.previousId,sequence:1,event:p.event,reason:p.reason,reference:p.reference,rootId:prev.requestId,method:'ENTRY'};
   record.ewayHistory=[prev,after];record.eway=after;
   window.__linked={state:'COMMITTED',action:p.action,kind:p.kind,requestId:p.requestId,code,after};
   return Response.json({state:'UNAVAILABLE'},{status:503});
  }
  if(p.action==='DISPATCH_EWAY_LINK'){
   if(!record.invoice||record.invoice.lockId!==p.lockId||p.irn!==record.source.irn||record.eway||record.state!=='LOCKED'||p.expectedVersion!=='2')throw Error('BAD_LINK');
   const after={number:p.number,issuedAt:p.issuedAt,validUntil:p.validUntil,method:p.method,invoiceNumber:p.invoiceNumber,invoiceDate:p.invoiceDate,irn:p.irn,lockId:p.lockId,requestId:p.requestId,status:'EXTERNAL_UNVERIFIED',recordedAt:'2026-12-15',recordedBy:'OWNER-A',employer:'FIX111'};
   record.eway=after;
   window.__linked={state:'COMMITTED',action:p.action,kind:p.kind,requestId:p.requestId,code,after};
   return Response.json({state:'UNAVAILABLE'},{status:503});
  }
  if(p.action==='RECONCILE'&&p.requestId===window.__linked?.requestId)return Response.json(window.__linked);
  if(p.action==='DISPATCH_DRAFT_LIST'){
   if(window.__calls.some(c=>c.action==='SHIP')){
    const inv=record.invoice;
    const challan={entity:p.hostEntity,site:p.hostSite,warehouse:p.hostWarehouse,code,number,date:'2026-12-15',revision:'3',issuer:'OWNER-A',employer:'FIX111',releaseId,invoiceNumber:inv.number,invoiceDate:inv.date,invoiceLockId:inv.lockId,invoiceRevision:'2',challanId:record.challanId};
    Object.assign(record,{state:'DISPATCHED',stockChanged:true,releaseId,challan,picks:[{line:1,reference:number,revision:'3',groupRequestId:releaseId,challan,name:'Fixture part',code:'PART-A',requestId:'test-line-167',productVersion:'V1',stockKind:'DISPATCH',locationId:'BIN2',batch:'LOT-165',serial:'SN-168',quantityMicro:'1000000',uom:'Nos'}]});
   }
   return Response.json({state:'DISPATCH_DRAFTS_VERIFIED',canPost:true,rows:code?[{code,record}]:[]});
  }
  if(p.action==='CATALOG')return Response.json({state:'CATALOG_VERIFIED',items:[{code:'PART-A',productVersion:'V1',uom:'Nos',description:'Fixture part',tracking:'BATCH_SERIAL'}]});
  if(p.action==='SHIP_PLAN')return Response.json({state:'PLAN_VERIFIED',revision:p.revision,code,scope:[p.hostEntity,p.hostSite,p.hostWarehouse],locations:['BIN2'],consignee:'Fixture buyer',reference:'HFTD number on posting',invoice:record.invoice,challanId:record.challanId,
    lines:[{line:1,code:'PART-A',name:'Fixture part',productVersion:'V1',uom:'Nos',tracking:'BATCH_SERIAL',quantityMicro:'1000000',options:[{accountId:'12345678-1234-4234-8234-123456789abc',version:'1',locationId:'BIN2',batch:'LOT-165',serial:'SN-168',freeMicro:'1000000'}]}]});
  if(p.action==='SHIP')return Response.json({state:'COMMITTED',durable:true,code,requestId:p.requestId,action:p.action,reference:number,lines:[{name:'Fixture part',code:'PART-A',requestId:p.requestId,stockKind:'DISPATCH',locationId:'BIN2',batch:'LOT-165',serial:'SN-168',quantityMicro:'1000000',uom:'Nos'}]});
 }
 if(path.endsWith('/phase1-direct')&&p.action==='DISPATCH_DRAFT_LIST'&&location.search==='?legacy')return Response.json({state:'DISPATCH_DRAFTS_VERIFIED',canPost:true,rows:[{code:'DRAFT-165',record:{state:'DISPATCHED',stockChanged:true,revision:1,releaseId:'release-166',releasedAt:'2026-12-14T10:30:00Z',externalEwayBillStatus:'NOT_RECORDED',document:{consigneeName:'Fixture buyer',documentType:'DELIVERY_CHALLAN',documentNumber:'DC-165',movementReason:'Dispatch',lines:[{itemCode:'PART-A',productVersion:'V1',uom:'Nos',quantity:'1.25',batch:'LOT-165',serial:''}]},picks:[{line:1,name:'Fixture part',code:'PART-A',requestId:'test-release-line',productVersion:'V1',stockKind:'DISPATCH',locationId:'BIN2',batch:'LOT-165',serial:'',quantityMicro:'1250000',uom:'Nos'}]}}]});
 if(path.endsWith('/phase1-direct')&&p.action==='DISPATCH_DRAFT_LIST')return Response.json({state:'DISPATCH_DRAFTS_VERIFIED',canPost:true,rows:[{code:'DRAFT-165',record:{state:'DRAFT',revision:1,externalEwayBillStatus:'NOT_RECORDED',document:{consigneeName:'Fixture buyer',documentType:'DELIVERY_CHALLAN',documentNumber:'DC-165',movementReason:'Dispatch',lines:[]}}}]});
 if(path.endsWith('/phase1-direct')&&p.action==='SFG_DIRECTORY')return Response.json({state:'SFG_DIRECTORY_VERIFIED',canEditDefinitions:true,canPost:true,sourceRevision:'2026-12-14T00:00:00Z',sourceSha256:'a'.repeat(64),items:[{code:'SFG-FIXTURE',description:'Synthetic assembly',productVersion:'STOCK',uom:'Nos',tracking:'BATCH_SERIAL',goodMicro:'0',availableMicro:'0',custodyMicro:'0',revisions:[]},{code:'SFG-BUILD',description:'Test assembly',productVersion:'STOCK',uom:'Nos',tracking:'BATCH_SERIAL',goodMicro:'0',availableMicro:'0',custodyMicro:'0',revisions:[{revision:1,revisionId:'12345678-1234-4234-8234-123456789abc',activated:true,latest:true}]}],source:{sourceTitle:'Synthetic design source',designs:[{row:6,status:'DESIGN MASTER',code:'SFG-FIXTURE',name:'Synthetic assembly',family:'Fixture',stage:'DESIGN DEFINED',note:''}],components:[{row:6,status:'DESIGN MASTER',parentCode:'SFG-FIXTURE',parentName:'Synthetic assembly',name:'Synthetic component',quantity:'',uom:'Nos',childCode:'',definitionStatus:'QTY TO VERIFY',itemReference:'',note:'Fixture only'}]}});
 if(path.endsWith('/phase1-direct')&&p.action==='OPENING_REVIEW'){
  const one={row:612,no:'10',name:'Sample rating check',size:'40 A',code:'CHECK-A',qty:'1',unit:'Pcs',condition:'',location:'',date:'',tracking:'',batch:'',label:'',catalogueUnit:'Nos',catalogueName:'Sample',test:false,notes:''};
  const clue={sheet:'Out',row:11,name:one.name,size:one.size,qty:'1',unit:'Pcs',date:'2026-11-02',bin:'22',possible:'612',notes:'Check receipt reference'};
  const document=JSON.stringify({schema:'OPENING_V1',opening:[{...one,location:'Store / Box / 22'},{...one,row:613,size:'20 A'}],movements:[clue,{...clue,sheet:'HFT',row:18},{...clue,sheet:'IN',row:2,name:'Receipt only',qty:'16',possible:'No opening'}],
    variances:[],comparableMatches:2,pack:null,comparison:{zeroBeforeReceipt:[2],current:[{row:8,name:one.name,size:one.size,displayed:'-1'},{row:9,name:one.name,size:'20 A',displayed:'1'}]}});
  const reviewHash=Array.from(new Uint8Array(await crypto.subtle.digest('SHA-256',new TextEncoder().encode(document))),n=>n.toString(16).padStart(2,'0')).join('');
  return Response.json({state:'OPENING_REVIEW_VERIFIED',revision:'2026-12-15T00:00:00Z',scope:[p.hostEntity,p.hostSite,p.hostWarehouse],workbookHash:'a'.repeat(64),reviewHash,document});
 }
 if(location.search==='?view=bom-review'&&p.action==='LIST'&&p.kind==='ITEM')return Response.json({state:'LIST_VERIFIED',kind:'ITEM',rows:[{code:'ALT-87',description:'Sample 87',active:true,uom:'Nos',versions:[{state:'ACTIVE',version_code:'STOCK'}]}]});
 if(path.endsWith('/phase1-direct')&&p.action==='LIST'&&p.kind==='ITEM'&&p.query==='T Motor 40A ESC'){
  const specification={componentType:'ESC',properties:[],make:'T-Motor',model:'Example',partNumber:'PN-123',dimensions:[{parameter:'Length',value:'35',unit:'mm'}],ratings:[{parameter:'Current',value:'40',unit:'A'},{parameter:'Voltage',value:'24',unit:'V'},{parameter:'Power',value:'500',unit:'W'}]};
  return Response.json({state:'LIST_VERIFIED',kind:'ITEM',rows:[{code:'HF170-FIXTURE',description:'Fixture ESC',specification,active:true,version:'1',tracking:'NONE',uom:'Nos'}]});
 }
 if(path.endsWith('/phase1-direct')&&p.action==='INVENTORY_REGISTER')return Response.json({state:'REGISTER_VERIFIED',capturedAt:'2026-12-14T00:00:00Z',revision:'a'.repeat(64),counts:{Opening:1,IN:0,Out:0,'Current Stock':0,HFT:0,Candidates:1},matchedRows:1,rows:[{recordKey:'1',recordType:p.recordType==='ALL'?'OPENING':p.recordType,code:'DRAFT-A',name:'Synthetic pending source item',dimensions:'',tracking:'Batch',quantity:'2',date:'',location:'',status:'DRAFT — UOM required',detail:'Fixture only',masterPresent:false,masterUom:null,masterTracking:null,activeStockIdentity:false,attributes:[{position:1,label:'Item Name',value:'Synthetic pending source item'},{position:2,label:'Position',value:'A'},{position:3,label:'Position',value:'B'},{position:4,label:'Item Status',value:'Damaged'},{position:5,label:'Qty',value:2},{position:6,label:null,value:'Trailing value'}]}]});
 if(path.endsWith('/phase1-direct')&&p.action==='SOURCE_RECONCILIATION')return Response.json({state:'SOURCE_VERIFIED',sourceTitle:'Synthetic inventory source',sourceColumns:['Item Name','Position','Position','Item Status','Qty'],sourceRevision:'2026-12-14T00:00:00Z',snapshotSha256:'a'.repeat(64),summary:{counts:{Opening:1,IN:0,Out:0,'Current Stock':0,HFT:0},candidateCodes:1,existingCandidateCodes:0,missingCandidateCodes:1,blankCodeRows:0,negativeRows:0,unmatchedMovements:0},rows:[{sheet:p.sheet,row:2,code:'DRAFT-A',name:'Synthetic pending source item',dimensions:'',tracking:'Batch',quantity:'',date:'',location:'',status:'DRAFT — UOM required',detail:'Fixture only',masterPresent:false,masterUom:null,masterTracking:null,sourceValues:['Synthetic pending source item','A','B','Damaged',2]}]});
 if(path.endsWith('/phase1-direct')&&p.action==='CONTEXT')return Response.json({state:'CONTEXT_VERIFIED',sharedScopes:sessionStorage.getItem('fixture.shared')==='1'?[{legalEntityId:'FIX111',siteId:'SITE1',warehouseId:'WH1',role:'PLANNING_VIEWER',roles:['PLANNING_VIEWER','PROCUREMENT','STORES_IN_CHARGE']}]:[]});
 if(path.endsWith('/phase1-direct')&&p.action==='LIST'){
  const rows=p.kind==='EMPLOYEE'?[{code:'EMP-A',fullName:'Synthetic Colleague',department:'QA',designation:'Operator',active:true,homeEntity:'FIX111',version:'1'},{code:'SHARED-B',fullName:'Synthetic shared colleague',department:'Stores',designation:'Operator',active:true,homeEntity:'FIX-HOME',version:'1',sharedRole:sharedRoleList[0],sharedRoles:sharedRoleList,sharedRevision:String(sharedRevision),sharedActive:true}]:p.kind==='ITEM'?[{code:'ITEM-A',description:'Synthetic tracked item',uom:'Nos',tracking:'BATCH_SERIAL',active:true,version:'1',versions:[],itemGroups:['Fasteners'],availableMicro:'2000000'}]:p.kind==='SUPPLIER'?JSON.parse(sessionStorage.getItem('hf162.fixture.suppliers')??'[]'):[];
  return Response.json({state:'LIST_VERIFIED',kind:p.kind,groupOptions:['Fasteners'],rows:rows.filter(x=>!p.query||x.code.includes(p.query))});
 }
 if(path.endsWith('/phase1-inventory')&&['SHIP_PLAN','BUILD_PLAN'].includes(p.action))return Response.json({state:'PLAN_VERIFIED',revision:p.revision,code:p.code,scope:[p.hostEntity,p.hostSite,p.hostWarehouse],locations:['BIN1'],consignee:'Fixture buyer',reference:'DC-165',
 output:p.action==='BUILD_PLAN'?{name:'Test assembly',tracking:'BATCH_SERIAL',revisionNo:1,productVersion:'STOCK',quantityMicro:'1000000',uom:'Nos'}:null,
 lines:[{line:1,code:'PART-A',name:'Fixture part',productVersion:'V1',uom:'Nos',quantityMicro:'1250000',options:[{accountId:'12345678-1234-4234-8234-123456789abc',version:'1',locationId:'BIN2',batch:'LOT-165',serial:'',freeMicro:'2000000'}]}]});
 if(path.endsWith('/phase1-inventory')&&['SHIP','BUILD'].includes(p.action))return Response.json({state:'COMMITTED',durable:true,code:p.code,requestId:p.requestId,action:p.action,reference:p.reference||'DC-165',lines:[{name:'Fixture part',code:'PART-A',requestId:p.requestId,stockKind:p.action==='BUILD'?'CONSUME':'DISPATCH',locationId:'BIN2',batch:'LOT-165',quantityMicro:'1250000',uom:'Nos'}]});
 if(path.endsWith('/phase1-inventory')&&p.action==='CONTEXT')return Response.json({state:'CONTEXT_VERIFIED',scopes:[{legalEntityId:'FIX111',siteId:'SITE1',warehouseId:'WH1',roles:sessionStorage.getItem('fixture.shared')==='1'?['STORES_IN_CHARGE']:['OWNER_ADMIN']}]});
 if(path.endsWith('/phase1-inventory')&&p.action==='CATALOG')return Response.json({state:'CATALOG_VERIFIED',items:[{code:'ITEM-A',description:'Synthetic tracked item',productVersion:'STOCK',uom:'Nos',tracking:'BATCH_SERIAL'},{code:'SFG-FIXTURE',description:'Synthetic assembly',productVersion:'STOCK',uom:'Nos',tracking:'BATCH_SERIAL'}].filter(i=>!p.query||i.code.includes(p.query)),locations:[{locationId:'BIN1',parentId:null},{locationId:'BIN2',parentId:null}],suppliers:location.search.includes('qa177')?[{code:'HF147-SUP',name:'Synthetic origin'}]:[],recipients:[{code:'EMP-A',name:'Synthetic Recipient',homeEntity:'FIX111'}]});
 if(path.endsWith('/phase1-inventory')&&p.action==='BALANCES'&&p.query==='ITEM-A')return Response.json({state:'BALANCES_VERIFIED',rows:[]});
 if(path.endsWith('/phase1-inventory')&&p.action==='BALANCES'&&p.query==='SFG-FIXTURE')return Response.json({state:'BALANCES_VERIFIED',rows:[{accountId:'12345678-1234-4234-8234-123456789abc',code:'SFG-FIXTURE',productVersion:'STOCK',uom:'Nos',locationId:'BIN1',batch:'LOT-SFG',serial:'SER-SFG',bucket:'AVAILABLE',condition:'GOOD',custodianEmployeeId:'',quantityMicro:'1000000',reservedMicro:'0',accountVersion:'2',serialState:'AVAILABLE',serialWarehouseId:'WH1',serialBatchNo:'LOT-SFG'}]});
 if(path.endsWith('/phase1-inventory')&&p.action==='ISSUE')return Response.json({state:'COMMITTED',durable:true,requestId:p.requestId,stockChanged:true});
 if(path.endsWith('/phase1-inventory')&&p.action==='BALANCES')return Response.json({state:'BALANCES_VERIFIED',rows:Array.from({length:location.pathname==='/mis'?536:36},(_,i)=>({accountId:String(i+1),code:'FIXTURE-'+(i+1),description:'Synthetic stock fixture',productVersion:'STOCK',uom:'Nos',tracking:'BATCH_SERIAL',locationId:'BIN1',batch:'FIX-BATCH',serial:'FIX-'+(i+1),bucket:'AVAILABLE',condition:'GOOD',custodianEmployeeId:'',custodianHomeEntity:null,quantityMicro:'1000000',reservedMicro:'0',accountVersion:'1',serialState:'AVAILABLE',serialWarehouseId:'WH1',serialRegistryVersion:'1'})).slice(Number(p.after||0),Number(p.after||0)+101)});
 if(path.endsWith('/phase1-inventory')&&p.action==='HISTORY')return Response.json({state:'HISTORY_VERIFIED',rows:[]});
 if(path.endsWith('/phase1-inventory')&&p.action==='RECEIPTS'&&location.search.includes('qa166'))
  return Response.json({state:'RECEIPTS_VERIFIED',rows:[{operatorId:'QA166',recordedAt:'2026-10-24',batch:'LOT-176',serial:'',locationId:'BIN1',requestId:'RECEIPT-A',result:{
   action:'RECEIVE',state:'COMMITTED',requestId:'RECEIPT-A',stockChanged:false,invoiceLineId:'12345678-1234-4234-8234-123456789abc',code:'ITEM-A',productVersion:'STOCK',uom:'Nos',
   quantityMicro:'0',deliveredMicro:'1000000',rejectedMicro:'1000000',receiptId:null,grnId:'QA-GRN-176',physicalReceiptId:'DEL-176',qcNote:'Damaged packaging'}}]});
 if(path.endsWith('/phase1-inventory')&&p.action==='INVOICES'&&location.search.includes('qa197')){
  const rows=Array.from({length:103},(_,i)=>({invoiceLineId:String(i+1).padStart(4,'0'),invoiceId:'QA197',supplierId:'VENDOR',supplierName:'Test supplier',invoiceNumber:'QA197-'+(i+1),invoiceDate:'2026-12-01',status:i===101?'DRAFT':'VERIFIED',lineNumber:i+1,code:'ITEM-A',productVersion:'STOCK',uom:'Nos',tracking:'BATCH',orderedMicro:'2000000',receivedMicro:i<100?'2000000':'1000000',remainingMicro:i<100?'0':'1000000'}));
  return Response.json({state:'INVOICES_VERIFIED',rows:rows.filter(x=>x.invoiceLineId>p.after).slice(0,101)});
 }
 if(path.endsWith('/phase1-inventory')&&p.action==='INVOICES'&&location.search.includes('qa177'))return Response.json({state:'INVOICES_VERIFIED',rows:[{invoiceLineId:'12345678-1234-4234-8234-123456789abc',invoiceId:'QA177',supplierId:'HF147-SUP',supplierName:'Synthetic origin',invoiceNumber:'INV/168/001',invoiceDate:'2026-12-14',status:'VERIFIED',lineNumber:1,code:'ITEM-A',productVersion:'STOCK',uom:'Nos',tracking:'BATCH_SERIAL',orderedMicro:'1000000',receivedMicro:'0',remainingMicro:'1000000'}]});
 if(path.endsWith('/phase1-inventory')&&p.action==='INVOICES'&&location.search.includes('qa166'))return Response.json({state:'INVOICES_VERIFIED',rows:[{invoiceLineId:'12345678-1234-4234-8234-123456789abc',invoiceId:'QA166',supplierId:'HF147-SUP',supplierName:'Test Supplier',invoiceNumber:'IN-166',invoiceDate:'2026-10-23',status:'VERIFIED',lineNumber:1,code:'ITEM-A',productVersion:'STOCK',uom:'Nos',tracking:'BATCH',orderedMicro:'7000000',receivedMicro:'0',remainingMicro:'7000000'}]});
 if(path.endsWith('/phase1-inventory')&&p.action==='INVOICES')return Response.json({state:'INVOICES_VERIFIED',rows:[]});
 if(path.endsWith('/phase1-inventory')&&p.action==='CUSTODY')return Response.json({state:'CUSTODY_VERIFIED',rows:[]});
 if(path.endsWith('/masters/catalog')){const rows=p.kind==='ITEM'?[{code:'ITEM-A',name:null,uom:'Nos',tracking:'BATCH',parent:null,active:true,revision:'1'}]:[];return Response.json({state:'READ_VERIFIED',kind:p.kind,legalEntityId:'FIX111',siteId:'SITE1',warehouseId:p.warehouseId,rows:rows.filter(x=>!p.recordId||x.code===p.recordId),nextAfter:null});}
 return Response.json({state:'UNAVAILABLE',code:'HF101_ROUTE_NOT_ADMITTED'},{status:503});
 };
}).toString()+')()';
try{
 const commit=process.env.GITHUB_SHA;if(!/^[0-9a-f]{40}$/.test(commit||''))throw Error('EXACT_SOURCE_REQUIRED');
 tmp=await mkdtemp(join(tmpdir(),'hf111-ui-'));
 server=spawn(process.execPath,['node_modules/next/dist/bin/next','start','-H','127.0.0.1','-p',String(PORT)],{cwd:ROOT,detached:true,stdio:['ignore','pipe','pipe'],env:{...process.env,NODE_ENV:'production',VERCEL_ENV:'preview',HFT_ENVIRONMENT:'retained-stores-nonproduction',
  HFT_EMPLOYEE_LOGIN_PROFILE:'HFT_R1_CANONICAL_EMPLOYEE_LOGIN_V1',HFT_EMPLOYEE_LOGIN_SOURCE_COMMIT:commit,VERCEL_GIT_COMMIT_SHA:commit,HFT_EMPLOYEE_LOGIN_ADMISSION_SHA256:'b'.repeat(64),
  HFT_AUTH_SOURCE:'verified',HFT_OPERATIONS_SOURCE:'database',HFT_LIVE_POSTING_ENABLED:'false',HFT_ROLE_ASSIGNMENT_RUNTIME_PROFILE:'HFT_R1_APP_ROLES_RETAINED_NP_077_V1',
  HFT_ROLE_RESOURCE_PROJECT:'wandering-cake-50222227',HFT_ROLE_RESOURCE_BRANCH:'br-shiny-night-b3qgsj8t',HFT_ROLE_PG_DATABASE:'hft_r1_retained_masters_np077',HFT_ROLE_PG_SERVER_VERSION_NUM:'180007',
  HFT_SESSION_ISSUER:'hft-r1-employee-v1',HFT_SESSION_AUDIENCE:'hft-r1-canonical-employee-v1',HFT_PUBLIC_ORIGIN:'https://fixture.example.invalid',HFT_EMPLOYEE_MASTER_READ_PROFILE:'HFT_R1_EMPLOYEE_SCOPED_MASTER_READ_V1',HFT_HF105_GRN_PROFILE:'HFT_R1_GRN_QC_RETAINED_V1',HFT_HF105_GRN_PG_LOGIN:'hft_r1_grn_workflow_np_login',HFT_HF105_GRN_ADMISSION_SHA256:'d'.repeat(64),HFT_HF106_RECEIVING_PROFILE:'HFT_R1_RECEIVING_FRAGMENTS_V1',HFT_HF106_RECEIVING_ADMISSION_SHA256:'e'.repeat(64),HFT_HF107_RECEIPT_SOURCE_PROFILE:'HFT_R1_TYPED_RECEIPT_SOURCE_V1',HFT_HF107_RECEIPT_SOURCE_ADMISSION_SHA256:'f'.repeat(64),HFT_HF108_RECEIPT_EVOLUTION_PROFILE:'HFT_R1_RECEIPT_EVOLUTION_V1',HFT_HF108_RECEIPT_EVOLUTION_ADMISSION_SHA256:'d'.repeat(64),HFT_EMPLOYEE_STOCK_READ_PROFILE:'HFT_R1_EMPLOYEE_STOCK_READ_V1',HFT_PROVIDER_POSTING_CATALOG_PROFILE:'HFT_R1_POSTING_CATALOG_V1',HFT_PROVIDER_POSTING_SECRET_CATALOG_SHA256:'a'.repeat(64),HFT_EMPLOYEE_STOCK_READ_PG_LOGIN:'hft_r1_stores_read_np_login',HFT_EMPLOYEE_STOCK_READ_ADMISSION_SHA256:'b'.repeat(64),HFT_EMPLOYEE_STOCK_READ_DEPENDENCY_SHA256:'c'.repeat(64),HFT_EMPLOYEE_COUNT_PROFILE:'HFT_R1_EMPLOYEE_COUNT_V1',HFT_EMPLOYEE_COUNT_PG_LOGIN:'hft_r1_stores_np_login',HFT_EMPLOYEE_COUNT_ADMISSION_SHA256:'b'.repeat(64),HFT_EMPLOYEE_COUNT_DEPENDENCY_SHA256:'c'.repeat(64),HFT_HF102_QR_MEDIA_PROFILE:'HFT_R1_QR_MEDIA_RETAINED_V1',HFT_HF102_QR_MEDIA_PG_LOGIN:'hft_r1_qr_media_np_login',HFT_HF102_QR_MEDIA_ADMISSION_SHA256:'c'.repeat(64),HFT_PHASE1_DIRECT_PROFILE:'HFT_R1_PHASE1_DIRECT_V1',HFT_PHASE1_DIRECT_PG_LOGIN:'hft_r1_phase1_np_login',HFT_PHASE1_DIRECT_ADMISSION_SHA256:'a'.repeat(64),HFT_PHASE1_INVENTORY_PROFILE:'HFT_R1_PHASE1_INVENTORY_V1',HFT_PHASE1_INVENTORY_PG_LOGIN:'hft_r1_phase1_inventory_np_login',HFT_PHASE1_INVENTORY_ADMISSION_SHA256:'a'.repeat(64),NEXT_TELEMETRY_DISABLED:'1',HFT_ENABLE_PREVIEW_NEON_DISCOVERY:'false'}});
 for(const stream of [server.stdout,server.stderr])stream.on('data',v=>tail=(tail+String(v)).slice(-3000));
 await wait(async()=>(await fetch(base+'/masters/governed')).status===200,'NEXT_START',75000);
 for(const path of ['/masters/employees','/masters/governed'])assert.equal((await fetch(base+path)).status,200,path);
 for(const [path,view] of [['/stores','balances'],['/stores/inventory','history'],['/stores/receiving','invoices'],['/stores/grn','invoices'],['/stores/count','count']]){
  const r=await fetch(base+path,{redirect:'manual'});assert.equal(r.status,307,path);const url=new URL(r.headers.get('location'),base);assert.equal(url.pathname,'/stores/direct');assert.equal(url.searchParams.get('view'),view);assert.equal(url.searchParams.get('queue'),path==='/stores/grn'?'qc':null);
 }
 for(const path of ['/stores','/stores/inventory','/stores/receiving','/stores/grn','/stores/count'])assert.equal((await fetch(base+path,{method:'POST',redirect:'manual',body:'{}'})).status,503,path);
 for(const path of ['/api/hft/employee-master','/api/hft/governed-masters','/api/hft/stores/receive'])assert.equal((await fetch(base+path,{method:'POST',headers:{'Content-Type':'application/json'},body:'{}'})).status,503,path);
 for(const path of ['/api/hft/employee-account','/api/hft/masters/catalog'])assert.equal((await fetch(base+path,{method:'POST',headers:{'Content-Type':'application/json'},body:'{}'})).status,401,path);
 const trialUrl=base+'/api/hft/eway-trial';
 assert.equal((await fetch(trialUrl,{method:'POST',headers:{Origin:'https://fixture.example.invalid','Content-Type':'application/json'},body:'{}'})).status,401);
 assert.equal((await fetch(trialUrl,{method:'POST',headers:{Origin:'https://other.invalid','Content-Type':'application/json'},body:'{}'})).status,403);
 assert.equal((await fetch(trialUrl)).status,503);
 console.log('HF187_MIDDLEWARE=PASS only POST, same origin, employee session required');
 browser=spawn(chrome(),['--headless=new','--no-sandbox','--disable-dev-shm-usage','--disable-gpu','--no-first-run','--no-default-browser-check','--remote-allow-origins=*','--remote-debugging-port=0','--user-data-dir='+join(tmp,'chrome'),'about:blank'],{detached:true,stdio:'ignore'});
 const portFile=join(tmp,'chrome','DevToolsActivePort');await wait(async()=>Boolean((await readFile(portFile,'utf8')).trim()),'CHROME_START',30000);
 const port=Number((await readFile(portFile,'utf8')).split('\n')[0]);
 const tab=(await(await fetch('http://127.0.0.1:'+port+'/json/list')).json()).find(x=>x.type==='page');assert.ok(tab);
 ws=new WebSocket(tab.webSocketDebuggerUrl);await new Promise((resolve,reject)=>{ws.addEventListener('open',resolve,{once:true});ws.addEventListener('error',reject,{once:true});});
 ws.addEventListener('message',event=>{const m=JSON.parse(String(event.data)),p=pending.get(m.id);if(p){pending.delete(m.id);if(m.error)p.reject(Error(JSON.stringify(m.error)));else p.resolve(m.result);}});
 await send('Page.enable');await send('Runtime.enable');await send('Page.navigate',{url:base+'/'});
 await wait(()=>run("Boolean(document.querySelector('header a[aria-label=\"Sign in with Google\"]'))"),'HEADER_SIGN_IN');
 assert.equal(await run("document.querySelector('header a[aria-label=\"Sign in with Google\"]').getAttribute('href')==='/api/hft/live-masters/auth/start?return=employee'"),true);
 assert.equal(await has('Welcome to HFT-OS'),true);assert.equal(await has('Synthetic Owner'),false);
 assert.equal(await run("Boolean(document.querySelector('#facilityos-sidebar'))"),true);
 assert.equal(await run("document.querySelectorAll('#facilityos-sidebar nav a').length"),1);
 const navPaths="Array.from(document.querySelectorAll('#facilityos-sidebar nav [data-nav-path]')).map(x=>x.dataset.navPath)";
 const menu=await run(navPaths);assert.equal(menu.length,17);assert.equal(new Set(menu).size,menu.length);
 const legacy=await fetch(base+'/login?auth=unavailable',{redirect:'manual'});
 assert.equal(legacy.status,307);assert.equal(new URL(legacy.headers.get('location'),base).pathname,'/');
 assert.equal(new URL(legacy.headers.get('location'),base).searchParams.get('auth'),'unavailable');
 const mockScript=await send('Page.addScriptToEvaluateOnNewDocument',{source:mock});
 for(const path of ['/stores/direct','/stores/dispatch']){
  await send('Page.navigate',{url:base+path+'?auth200'});
  await wait(()=>has('Your session is missing or expired.'),'HF200_EXPIRED');
  const retry200="Array.from(document.querySelectorAll('button')).find(x=>x.innerText==='Retry access check').click()";
  await run("window.__forbid=true;"+retry200);
  await wait(()=>has('Access denied. Check your warehouse assignment'),'HF200_DENIED');
  assert.equal(await run("window.__calls.some(c=>c.action!=='CONTEXT')"),false);
  await run("window.__restored=true;"+retry200);
  await wait(()=>has('Synthetic Owner'),'HF200_RESTORED');
 }
 console.log('HF200 expired, denied and restored sessions PASS');
 await send('Page.navigate',{url:base+'/'});

 await wait(()=>has('Welcome, Synthetic Owner'),'DASHBOARD');assert.equal(await has('Applications'),true);
 assert.equal(await has('HFT-OS'),true);assert.equal(await has('FacilityOS'),false);
 assert.equal(await has('Procurement & receiving'),true);assert.equal(await has('Inventory & movements'),true);assert.equal(await has('Physical count'),true);
 assert.equal(await run('Boolean(document.querySelector(\'[aria-label="HFT-OS dashboard"]\'))'),true);
 assert.equal(await run('Boolean(document.querySelector(\'[aria-label="Sign out of HFT-OS"]\'))'),true);
 await wait(()=>run('document.querySelector("[aria-controls=facilityos-sidebar]")?.getAttribute("aria-expanded")==="true"'),'SIDEBAR_READY');
 await run('document.querySelector("[aria-controls=facilityos-sidebar]").click()');
 await wait(()=>run('document.getElementById("facilityos-sidebar")?.hidden===true'),'SIDEBAR_HIDE');
 assert.equal(await run('Array.from(document.querySelectorAll(\'[aria-label="HFT-OS dashboard"]\')).some(a=>a.getBoundingClientRect().width>0&&a.querySelector("img")?.getBoundingClientRect().height>0&&a.innerText.includes("HFT-OS"))'),true);
 assert.equal(await has('Hubblefly Technologies'),false);
 assert.equal(await run('localStorage.getItem("facilityos.sidebar.hidden")'),"1");
 await send('Page.reload');await wait(()=>has('Welcome, Synthetic Owner'),'RELOAD');
 await wait(()=>run('document.getElementById("facilityos-sidebar")?.hidden===true'),'PREFERENCE_RESTORED');
 await run('document.querySelector("[aria-controls=facilityos-sidebar]").click()');
 await wait(()=>run('document.getElementById("facilityos-sidebar")?.hidden===false'),'SIDEBAR_SHOW');
 await send('Emulation.setDeviceMetricsOverride',{width:390,height:844,deviceScaleFactor:1,mobile:true});
 await wait(()=>run('window.innerWidth===390'),'MOBILE_VIEWPORT');
 assert.equal(await run('document.documentElement.scrollWidth<=390'),true);
 await send('Emulation.clearDeviceMetricsOverride');
 assert.equal(await run("document.querySelectorAll('section[aria-label=\"Your verified account context\"]>div').length"),3);
 assert.equal(await run("Array.from(document.querySelectorAll('#facilityos-sidebar nav a')).map(a=>a.getAttribute('href')).length===new Set(Array.from(document.querySelectorAll('#facilityos-sidebar nav a')).map(a=>a.getAttribute('href'))).size"),true);
 assert.equal(await run("document.querySelector('#facilityos-sidebar nav').innerText.toLowerCase().includes('reference views')"),true);
 assert.deepEqual(await run(navPaths),menu);
 assert.equal(await run("document.querySelector('[data-nav-path=\"/stores/identity\"]').tagName==='SPAN'"),true);
 await send('Page.navigate',{url:base+'/masters/direct'});
 await wait(()=>has('Master records'),'MASTER_WORKSPACE');
 await wait(()=>has('Synthetic Colleague'),'MASTER_ROWS');
 assert.deepEqual(await run(navPaths),menu);
 await run("Array.from(document.querySelectorAll('button')).find(b=>b.innerText==='Items').click()");
 await wait(()=>has('Synthetic tracked item'),'MASTER_ITEMS');
 await run("Array.from(document.querySelectorAll('button')).find(b=>b.innerText==='Add item').click()");
 await wait(()=>run("document.activeElement?.id==='master-record-editor'&&!!document.activeElement.closest('dialog:modal')"),'MASTER_EDITOR_FOCUS');
 assert.deepEqual(await run(navPaths),menu);
 await run("Array.from(document.querySelectorAll('button')).find(b=>b.innerText==='Cancel').click()");
 await send('Page.navigate',{url:base+'/stores/direct?view=balances'});
 await wait(()=>has('FIXTURE-36'),'INVENTORY_ROWS');
 assert.deepEqual(await run(navPaths),menu);
 const railTop=await run("document.querySelector('#facilityos-sidebar').getBoundingClientRect().top");
 const headerTop=await run("document.querySelector('#workspace-main header').getBoundingClientRect().top");
 await run("document.querySelector('#workspace-main').scrollTop=500");
 await wait(()=>run("document.querySelector('#workspace-main').scrollTop>100"),'INDEPENDENT_WORKSPACE_SCROLL');
 assert.equal(await run("document.querySelector('#facilityos-sidebar').getBoundingClientRect().top"),railTop);
 assert.equal(await run("document.querySelector('#workspace-main header').getBoundingClientRect().top"),headerTop);
 assert.equal(await run('window.scrollY'),0);
 for(const action of ['Issue','Transfer','Count']){
  const trigger="Array.from(document.querySelectorAll('tbody button')).filter(b=>b.innerText==="+JSON.stringify(action)+"&&!b.disabled).at(-1)";
  const before=await run("document.querySelector('#workspace-main').scrollTop");
  await run("(()=>{const b="+trigger+";b.focus({preventScroll:true});b.click()})()");
  await wait(()=>run("!!document.querySelector('dialog:modal #inventory-operation-editor')"),'MODAL_'+action);
  assert.equal(await run("document.querySelector('#workspace-main').scrollTop"),before);
  if(action==='Issue'){
   await send('Input.dispatchKeyEvent',{type:'keyDown',key:'Escape',code:'Escape',windowsVirtualKeyCode:27});
   await send('Input.dispatchKeyEvent',{type:'keyUp',key:'Escape',code:'Escape',windowsVirtualKeyCode:27});
  }else await run("document.querySelector('dialog:modal button[aria-label=\"Close dialog\"]').click()");
  await wait(()=>run("!document.querySelector('dialog:modal')"),'CLOSE_'+action);
  assert.equal(await run("document.querySelector('#workspace-main').scrollTop"),before);
  assert.equal(await run("document.activeElement==="+trigger),true);
 }
 console.log('HF196_ROW_ACTIONS=PASS; modal focus, escape, close and list position');
 await run("document.querySelector('#workspace-main').scrollTop=0;Array.from(document.querySelectorAll('button')).find(b=>b.innerText==='Operation history').click()");
 await wait(()=>has('No recorded operations in this view'),'HISTORY_EMPTY');
 assert.deepEqual(await run(navPaths),menu);
 await send('Emulation.setDeviceMetricsOverride',{width:390,height:844,deviceScaleFactor:1,mobile:true});
 await wait(()=>run('window.innerWidth===390'),'MOBILE_INVENTORY');
 assert.equal(await run('document.documentElement.scrollWidth<=390'),true);
 assert.equal(await run("getComputedStyle(document.querySelector('#facilityos-sidebar')).position==='fixed'"),true);
 await run("document.querySelector('button[aria-label=\"Close navigation\"]').click()");
 await wait(()=>run("document.querySelector('#facilityos-sidebar').hidden"),'MOBILE_CLOSE');
 await send('Emulation.clearDeviceMetricsOverride');
 await run("document.querySelector('[data-inventory-action=inward]').click()");
 await wait(()=>has('Register actual supplier invoice line'),'MANUAL_INWARD_FORM');
 await run("Array.from(document.querySelectorAll('button')).find(b=>b.innerText==='Location balances').click()");await wait(async()=>!(await has('Register actual supplier invoice line')),'MANUAL_INWARD_CLOSED');
 await run("document.querySelector('[data-inventory-action=inward]').click()");await wait(()=>has('Register actual supplier invoice line'),'MANUAL_INWARD_REOPEN');
 await run("document.querySelector('[data-inventory-action=outward]').click()");await wait(()=>run("Array.from(document.querySelectorAll('h2')).some(h=>h.textContent==='Issue Material / SFG')"),'MANUAL_OUTWARD_FORM');
 await run("Array.from(document.querySelectorAll('button')).find(b=>b.innerText==='Location balances').click()");await wait(()=>run("!Array.from(document.querySelectorAll('h2')).some(h=>h.textContent==='Issue Material / SFG')"),'MANUAL_OUTWARD_CLOSED');
 await run("document.querySelector('[data-inventory-action=outward]').click()");await wait(()=>run("Array.from(document.querySelectorAll('h2')).some(h=>h.textContent==='Issue Material / SFG')"),'MANUAL_OUTWARD_REOPEN');
 await run("document.querySelector('[data-inventory-action=inward]').click()");await wait(()=>has('Register actual supplier invoice line'),'MANUAL_INWARD_AFTER_OUTWARD');
 await wait(()=>has('+ Add new supplier'),'INLINE_SUPPLIER');
 await run("Array.from(document.querySelectorAll('button')).find(b=>b.innerText==='+ Add new supplier').click()");
 await run("(()=>{const native=Object.getOwnPropertyDescriptor(HTMLInputElement.prototype,'value').set;for(const [label,value] of [['Supplier code','HF147-SUP'],['Supplier name','Synthetic inline supplier'],['Contact person','Fixture Contact'],['Mobile number','9999999999'],['Email address','fixture@example.invalid'],['GST number','06ABCDE1234F1Z9']]){const i=Array.from(document.querySelectorAll('label')).find(l=>l.textContent===label).querySelector('input');native.call(i,value);i.dispatchEvent(new Event('input',{bubbles:true}));}})()");
 await run("(()=>{const t=Array.from(document.querySelectorAll('label')).find(l=>l.textContent==='Address').querySelector('textarea');Object.getOwnPropertyDescriptor(HTMLTextAreaElement.prototype,'value').set.call(t,'Fixture address');t.dispatchEvent(new Event('input',{bubbles:true}));})()");
 await run("Array.from(document.querySelectorAll('button')).find(b=>b.innerText==='Save supplier and select').click()");
 await wait(()=>has('Supplier saved and selected.'),'SUPPLIER_SELECTED');
 assert.equal(await run("Array.from(document.querySelectorAll('select')).some(s=>s.value==='HF147-SUP')"),true);
 assert.equal(await run("window.__calls.some(c=>c.kind==='SUPPLIER'&&c.action==='CREATE'&&JSON.parse(c.supplierContact).contactPerson==='Fixture Contact'&&JSON.parse(c.supplierContact).address==='Fixture address')"),true);
 console.log('HF147_INLINE_SUPPLIER=PASS; confirmed supplier write populates selected invoice field without navigating away');
 await send('Page.navigate',{url:base+'/masters/direct'});await wait(()=>has('Master records'),'SUPPLIER_MASTER_RETURN');await run("Array.from(document.querySelectorAll('button')).find(b=>b.innerText==='Suppliers').click()");await wait(()=>has('Fixture Contact'),'SUPPLIER_CONTACT_LIST');await run("Array.from(document.querySelectorAll('tr')).find(r=>r.innerText.includes('HF147-SUP')).querySelector('button').click()");await wait(()=>has('Edit supplier'),'SUPPLIER_EDIT');assert.equal(await run("Array.from(document.querySelectorAll('label')).find(l=>l.textContent==='Email address').querySelector('input').value"),'fixture@example.invalid');await run("(()=>{const i=Array.from(document.querySelectorAll('label')).find(l=>l.textContent==='Mobile number').querySelector('input');Object.getOwnPropertyDescriptor(HTMLInputElement.prototype,'value').set.call(i,'8888888888');i.dispatchEvent(new Event('input',{bubbles:true}));})()");await run("Array.from(document.querySelectorAll('button')).find(b=>b.innerText==='Save').click()");await wait(()=>has('8888888888'),'SUPPLIER_EDIT_SAVED');console.log('HF162_SUPPLIER_CONTACT_UI=PASS; inline create, directory and edit readback');
 // Re-open actual generated files. Spreadsheet rows must carry the current edit and the employer scope.
 const {readDirectImportMatrix}=await import('../../lib/hft/masters/p3-xlsx-transfer.ts');
 const verifyExport=async expr=>{
  const result=await run("(async()=>{const make=URL.createObjectURL,press=HTMLAnchorElement.prototype.click;let blob,filename;try{URL.createObjectURL=b=>{blob=b;return make.call(URL,b)};HTMLAnchorElement.prototype.click=function(){filename=this.download};("+expr+").click();for(let i=0;!blob&&i<150;i++)await new Promise(r=>setTimeout(r,20));window.__testBook=blob;return [filename,...new Uint8Array(await blob.slice(0,2).arrayBuffer())]}finally{URL.createObjectURL=make;HTMLAnchorElement.prototype.click=press}})()");
  assert.match(result[0],/\.xlsx$/);assert.deepEqual(result.slice(1),[80,75]);
 };
 const exportedPage=async caption=>{
  await wait(()=>has(caption),'EXCEL_BUTTON_'+caption);
  const bytes=await run("(async()=>{const make=URL.createObjectURL,press=HTMLAnchorElement.prototype.click;let blob;try{URL.createObjectURL=b=>{blob=b;return make.call(URL,b)};HTMLAnchorElement.prototype.click=function(){};Array.from(document.querySelectorAll('button')).find(b=>b.textContent.trim()==="+JSON.stringify(caption)+").click();return Array.from(new Uint8Array(await blob.arrayBuffer()))}finally{URL.createObjectURL=make;HTMLAnchorElement.prototype.click=press}})()");
  const [cols,...data]=await readDirectImportMatrix(Uint8Array.from(bytes));
  return data.map(row=>Object.fromEntries(cols.map((key,i)=>[key,row[i]])));
 };
 const supplierFile=await exportedPage('Export current page to Excel');
 const savedContact=supplierFile.find(row=>row.code==='HF147-SUP');
 assert.deepEqual(['name_or_description','contact_person','mobile','email','address','gst_number'].map(k=>savedContact[k]),
  ['Synthetic inline supplier','Fixture Contact','8888888888','fixture@example.invalid','Fixture address','06ABCDE1234F1Z9']);
 await run("Array.from(document.querySelectorAll('button')).find(b=>b.innerText==='Employees').click()");
 await wait(()=>has('Synthetic shared colleague'),'EMPLOYEE_FILE_LIST');
 const staffFile=await exportedPage('Export employee access on this page');
 const sharedStaff=staffFile.find(row=>row.Employee==='SHARED-B');
 assert.deepEqual([sharedStaff.Company,sharedStaff.Employer,sharedStaff['Shared roles'],sharedStaff['Assignment revision']],['FIX111','FIX-HOME','STORES_IN_CHARGE','2']);
 console.log('HF166_MASTER_EXPORT_READBACK=PASS');
 await send('Emulation.setDeviceMetricsOverride',{width:1440,height:900,deviceScaleFactor:1,mobile:false});
 await send('Page.navigate',{url:base+'/mis'});await wait(()=>has('Posted stock'),'MIS_WORKSPACE');
 await wait(()=>has('Owner-confirmed historical capture'),'MIS_SOURCE');
 assert.equal(await has('no BOM revisions are recorded'),true);
 assert.equal(await run("window.__calls.some(c=>c.action==='OPERATIONAL_MIS')"),true);
 assert.equal(await run("window.__calls.some(c=>c.action==='PLAN_SOURCE'||c.action==='PLAN_DIRECTORY')"),false);
 const dismiss204='document.querySelector(\'[aria-label="Dismiss confirmation"]\')';
 const confirm204=async(message,detail=false)=>{
  await wait(()=>run("Array.from(document.querySelectorAll('"+(detail?'dialog ':'')+"[role=status]')).some(n=>n.innerText.includes("+JSON.stringify(message)+")&&n.getBoundingClientRect().height>0)"),'HF204_'+message);
  await run(dismiss204+'.click()');
  await wait(()=>run('!'+dismiss204),'HF204_DISMISSED');
 };
 assert.equal(await run('!!'+dismiss204),false);
 const dashboardFits="Array.from(document.querySelectorAll('#workspace-main,[data-mis-board],[data-mis-board] article')).every(x=>x.scrollHeight<=x.clientHeight+2&&x.scrollWidth<=x.clientWidth+2)";
 assert.equal(await run(dashboardFits),true);
 assert.equal(await run("document.querySelector('[aria-label=\"Stock unit\"]').value"),'Nos');
 await run("Array.from(document.querySelectorAll('[aria-label=\"Live warehouse KPIs\"] button')).find(b=>b.textContent.includes('Available item codes')).click()");
 await wait(()=>has('Warehouse coverage'),'V13_MIS_STOCK_DRILLDOWN');
 assert.equal(await run("document.querySelector('[aria-label=\"Stock unit\"]').value"),'Nos');
 const misTab=label=>run("Array.from(document.querySelectorAll('[data-mis-board] button')).find(b=>b.textContent.trim()==="+JSON.stringify(label)+").click()");
 await run("document.querySelector('[aria-label=\"Inspect Available Nos\"]').click()");
 await wait(()=>has('536 matches'),'MIS_STOCK_READ');
 const exportDetail199=async expected=>{
  await verifyExport("Array.from(document.querySelectorAll('dialog footer button')).find(b=>b.textContent.startsWith('Excel'))");
  const n=await run("(async()=>{const xml=await window.__testBook.text();return [xml.split('<row ').length-1,xml.includes('FIXTURE-532')]})()");
  assert.deepEqual(n,[expected+1,true]);
  await confirm204('Detail Excel export prepared.',true);
 };
 await exportDetail199(536);
 await run("(()=>{const input=document.querySelector('dialog input[type=search]');Object.getOwnPropertyDescriptor(HTMLInputElement.prototype,'value').set.call(input,'FIXTURE-532');input.dispatchEvent(new Event('input',{bubbles:true}))})()");
 await wait(async()=>await has('1 match')&&run("document.querySelector('dialog tbody').textContent.includes('FIXTURE-532')"),'MIS_FILTER_DETAIL');
 await exportDetail199(1);
 console.log('HF199 MIS detail export PASS 536 rows and 1 filtered row');
 await run("Array.from(document.querySelectorAll('dialog button')).find(b=>b.textContent==='Reset filters').click()");await wait(()=>has('536 matches'),'MIS_RESET');
 await run("Array.from(document.querySelectorAll('dialog button')).find(b=>b.textContent==='Close').click()");
 await misTab('Register');await wait(()=>has('Traceability records'),'MIS_REGISTER');
 await misTab('Numbers');await wait(()=>has('Coverage'),'MIS_NUMBERS');assert.equal(await run(dashboardFits),true);
 await run("document.querySelector('[aria-label=\"Inspect Opening Rows\"]').click()");
 await wait(()=>run("!!document.querySelector('dialog a[href*=OPENING]')"),'MIS_REGISTER_FILTER');
 await run("document.querySelector('dialog header button').click()");
 await misTab('Charts');await misTab('Overview');await wait(()=>has('Posted stock'),'MIS_RESTORED');
 for(const tab of ['Overview','Stock','Activity','Register','Planning']){
  await misTab(tab);
  for(const mode of ['Numbers','Charts']){
   await misTab(mode);
   await wait(()=>run("!!document.querySelector('[data-mis-board] button[aria-pressed=true]')&&Array.from(document.querySelectorAll('[data-mis-board] button[aria-pressed=true]')).some(el=>el.textContent.trim()==="+JSON.stringify(tab)+")&&Array.from(document.querySelectorAll('[data-mis-board] button[aria-pressed=true]')).some(el=>el.textContent.trim()==="+JSON.stringify(mode)+")&&("+dashboardFits+")"),'HF166_MIS_FIT_'+tab+'_'+mode,6000);
  }
 }
 await misTab('Overview');
 await verifyExport('document.querySelector(\'[aria-label="Export MIS to Excel"]\')');
 await confirm204('MIS Excel export prepared.');
 await run("window.__denyMis204=true;document.querySelector('[aria-label=\"Refresh MIS\"]').click()");
 await wait(()=>has('Your current assignment does not include this management report.'),'HF204_DENIED');
 assert.equal(await run('!!'+dismiss204),false);
 await run("window.__denyMis204=false;Array.from(document.querySelectorAll('button')).find(b=>b.innerText==='Refresh MIS').click()");
 await confirm204('MIS snapshot refreshed.');
 await wait(()=>has('Posted stock'),'HF204_RELOADED');
 console.log('HF204 MIS confirmations PASS: no initial or denied toast, verified retry, dashboard and repeated detail Excel, dismissal');
 console.log('HF166_MIS_EXCEL_AND_LAYOUT=PASS');
 await send('Emulation.setDeviceMetricsOverride',{width:390,height:844,deviceScaleFactor:1,mobile:true});
 await wait(()=>run("!!document.querySelector('[aria-label=\"Next charts\"]')"),'MIS_PHONE_PAGER');
 assert.equal(await run("Array.from(document.querySelectorAll('#workspace-main,[data-mis-board],[data-mis-board] article')).every(x=>x.scrollWidth<=x.clientWidth+2)"),true);
 await send('Emulation.clearDeviceMetricsOverride');
 console.log('HF164_OPERATIONAL_MIS_UI=PASS; scoped charts, figures, register and mobile navigation');
 const setField=(label,value)=>run("(()=>{const el=Array.from(document.querySelectorAll('label')).find(l=>l.textContent.trim().startsWith("+JSON.stringify(label)+")).querySelector('input');Object.getOwnPropertyDescriptor(HTMLInputElement.prototype,'value').set.call(el,"+JSON.stringify(value)+");el.dispatchEvent(new Event('input',{bubbles:true}));})()");
 const byCaption=label=>"Array.from(document.querySelectorAll('button')).find(b=>b.textContent.trim()==="+JSON.stringify(label)+")";
 await send('Emulation.setDeviceMetricsOverride',{width:1366,height:768,deviceScaleFactor:1,mobile:false});
 const select189=(label,index)=>run("(()=>{const el=Array.from(document.querySelectorAll('label')).find(l=>l.textContent.trim().startsWith("+JSON.stringify(label)+")).querySelector('select');el.selectedIndex="+index+";el.dispatchEvent(new Event('change',{bubbles:true}));})()");
 const click189=async label=>{await wait(()=>run("!!("+byCaption(label)+") && !"+byCaption(label)+".disabled"),label);await run(byCaption(label)+'.click()');};
 await send('Page.navigate',{url:base+'/mis?view=models&qa189=1'});
 await wait(()=>has('Add drone model'),'HF189_MODELS');
 await send('Page.navigate',{url:base+'/sfg/definitions?item=SFG-ARM&qa189=1'});
 await click189('Create SFG definition');
 await wait(()=>has('New BOM draft'),'HF189_EDITOR');
 await select189('Applicable model',1);
 await setField('Search by component','PART-A');
 await click189('Find items');
 await wait(()=>run("Array.from(document.querySelectorAll('option')).some(o=>o.textContent.includes('Motor clamp'))"),'HF189_FIND');
 await select189('Component 1',1);
 await setField('Quantity per assembly','2');
 await click189('Save draft revision');
 await wait(()=>run("!!sessionStorage.getItem('hf189.sfg') && !sessionStorage.getItem('hf139.pending')"),'HF189_SAVED');
 assert.equal(await run("JSON.parse(sessionStorage.getItem('hf189.sfg')).lines[0].itemCode"),'PART-A');
 assert.equal(await run("window.__calls.some(c=>c.action==='BOM_ACTIVATE')"),false);
 await send('Page.navigate',{url:base+'/mis?view=bom&qa189=1'});
 await click189('Create BOM / SFG');
 await wait(()=>has('New BOM draft'),'HF189_PARENT');
 await select189('Drone model',2);
 await select189('Component 1',1);
 await wait(()=>has('No compatible SFG revision'),'HF189_MODEL_DENIED');
 await setField('Quantity per assembly','4');
 await click189('Save draft revision');
 assert.equal(await run("window.__calls.some(c=>c.action==='BOM_CREATE')"),false);
 await select189('Drone model',1);
 await select189('Child SFG revision',1);
 await wait(()=>has('Linked draft.'),'HF189_LINK');
 await click189('Save draft revision');
 await wait(()=>run('!!window.__parent189 && !sessionStorage.getItem("hf139.pending")'),'HF189_SAVED_PARENT');
 assert.deepEqual(await run("window.__parent189.lines"),[{itemCode:'SFG-ARM',versionCode:'V1',uom:'Nos',quantity:'4',childRevisionId:'d28c0000-0000-4000-8000-000000000189'}]);
 assert.equal(await run("window.__calls.filter(c=>c.action?.startsWith('BOM_')).length"),1);
 await run("sessionStorage.removeItem('hf189.sfg')");
 console.log('HF189_DRAFT_UI=PASS direct entries, assembly search, draft model match, saved parent link, no activation');
 await send('Page.navigate',{url:base+'/mis?view=bom-review'});await wait(()=>has('Choose workbook'),'HF173_START');
 const uploadReview=async mode=>{
  const bytes=execFileSync('python3',['tests/browser/hf173-workbook.py',mode],{cwd:ROOT}).toString('base64');
  await run("(()=>{const input=document.querySelector('[aria-label=\"BOM workbook\"]'),d=new DataTransfer();d.items.add(new File([Uint8Array.from(atob("+JSON.stringify(bytes)+"),c=>c.charCodeAt(0))],'Test.xlsx'));input.files=d.files;input.dispatchEvent(new Event('change',{bubbles:true}));})()");
 };
 await uploadReview('formula');await wait(()=>has('literal value in E87'),'HF173_NO_FORMULAS');
 await uploadReview('bad');await wait(()=>has('84 matched'),'HF173_LAST_LINE');
 await verifyExport(byCaption('Export model checks'));
 await verifyExport(byCaption('Catalogue gaps · 1 codes'));
 const target173=()=>run("(()=>{const t=document.querySelector('[aria-label=\"Target drone\"]');t.selectedIndex=1;t.dispatchEvent(new Event('change',{bubbles:true}));})()");
 await target173();
 await run(byCaption('Next')+'.click()');await wait(()=>run('!'+byCaption('Previous')+'.disabled'),'HF173_NEXT');
 await run("document.querySelector('input[type=checkbox]').click()");
 await wait(()=>has('Sample 87'),'HF173_FILTER');
 await run("document.querySelector('[aria-label^=\"Check E87 \"]').click()");
 await wait(()=>has('E87 needs a positive quantity'),'HF173_DETAILS');
 await wait(()=>has('Possible items · review only'),'HF174_SUGGEST');
 assert.match(await run("document.querySelector('dialog[open] a')?.getAttribute('href')"),/^\/masters\/direct\?item=ALT-87&scope=/);
 await run("document.querySelector('dialog[open]').close()");
 assert.equal(await run(byCaption('Save model draft')+'.disabled'),true);
 assert.equal(await run("window.__calls.some(x=>x.action?.startsWith('BOM_'))"),false);
 await uploadReview('ok');await wait(()=>has('85 matched'),'HF173_CLEAN');
 await target173();await wait(()=>run('!'+byCaption('Save model draft')+'.disabled'),'HF173_READY');
 for(const [width,height] of [[390,844],[1280,720]]){
  await send('Emulation.setDeviceMetricsOverride',{width,height,deviceScaleFactor:1,mobile:width===390});
  await sleep(300);
  assert.equal(await run("Array.from(document.querySelectorAll('main,[aria-label=\"Component checks\"]')).every(x=>x.scrollHeight<=x.clientHeight+2&&x.scrollWidth<=x.clientWidth+2)"),true);
 }
 await run("window.confirm=()=>false;"+byCaption('Save model draft')+'.click()');
 assert.equal(await run('!!window.__draft173'),false);
 await run("window.confirm=()=>true;"+byCaption('Save model draft')+'.click()');
 await wait(()=>run('window.__draft173?.lines.length===85'),'HF173_SUBMIT');
 assert.equal(await run("window.__calls.filter(x=>x.action?.startsWith('BOM_')).length"),1);
 assert.equal(await run("window.__draft173.lines.at(-1).itemCode"),'PART-87');
 await wait(()=>has('BOM and SFG revisions'),'HF173_RETURN');
 await send('Emulation.clearDeviceMetricsOverride');
 console.log('HF173_REVIEW_UI=PASS workbook, formula refusal, export, filters, 85 lines, phone, desktop, cancellation and explicit draft only');
 await send('Page.navigate',{url:base+'/stores/direct?view=invoices&qa166=1'});
 await wait(()=>has('Record GRN / QC'),'HF166_GRN');
 await verifyExport(byCaption('Export invoice lines on this page'));
 await run(byCaption('Reconcile invoices / GRN / QC')+'.click()');
 await wait(()=>has('Rejected only'),'HF176_LOAD');
 await run("document.querySelector('dialog[open] button[aria-expanded]').click()");
 await wait(()=>has('Damaged packaging'),'HF176_READ');
 assert.equal(await has('No stock posted'),true);assert.equal(await has('Outstanding 7'),true);
 await verifyExport(byCaption('Export receiving workbook'));
 await send('Emulation.setDeviceMetricsOverride',{width:390,height:844,deviceScaleFactor:1,mobile:true});
 await sleep(200);
 assert.equal(await run("(()=>{const d=document.querySelector('dialog[open]');return d.scrollWidth<=d.clientWidth+1&&d.clientWidth<=innerWidth})()"),true);
 await send('Emulation.clearDeviceMetricsOverride');
 await run(byCaption('Close report')+'.click()');
 console.log('HF176_RECEIPTS_UI=PASS rejected delivery, receipt details, workbook, mobile width');
 await run(byCaption('Record GRN / QC')+'.click()');await wait(()=>has('Physical delivery and QC'),'HF166_QC');
 await setField('Actually delivered','3');await setField('QC accepted','4');
 await wait(()=>has('Accepted quantity exceeds delivery'),'QC_OVER');
 await setField('QC accepted','2');await wait(()=>has('Rejected 1 · Outstanding after QC 5'),'QC_PARTIAL');
 await setField('QC accepted','0');await wait(()=>has('Record QC rejection without stock'),'QC_REJECTION');
 assert.equal(await run("window.__calls.some(c=>c.action==='RECEIVE')"),false);
 console.log('HF166_QC_PREVIEW=PASS');
 await send('Page.navigate',{url:base+'/stores/inventory'});
 await wait(()=>has('No recorded operations in this view'),'LEGACY_INVENTORY_REDIRECT');
 assert.equal(await run("location.pathname==='/stores/direct'&&new URLSearchParams(location.search).get('view')==='history'"),true);
 assert.deepEqual(await run(navPaths),menu);
 await send('Page.navigate',{url:base+'/stores/receiving'});
 await wait(()=>has('Register invoice line'),'LEGACY_PROCUREMENT_REDIRECT');
 assert.equal(await run("document.querySelector('[data-nav-path=\"/stores/receiving\"]').tagName==='A'"),true);
 await send('Page.navigate',{url:base+'/stores/grn'});
 await wait(()=>has('No matching lines awaiting receipt or QC.'),'GRN_QUEUE');
 await send('Page.navigate',{url:base+'/stores/direct?view=invoices&queue=qc&qa197=1'});
 await wait(()=>has('QA197-103'),'GRN_PAST_FIRST_100');
 assert.equal(await has('QA197-102'),false);
 assert.equal(await has('QA197-99'),false);
 assert.equal(await run("Array.from(document.querySelectorAll('button')).filter(b=>b.innerText==='Record GRN / QC').length"),2);
 await run(byCaption('All invoice lines')+'.click()');
 await wait(()=>has('QA197-99'),'GRN_ALL_LINES');
 assert.equal(await run("window.__calls.some(c=>c.action==='RECEIVE'||c.action==='INVOICE_LINE')"),false);
 console.log('HF197_GRN_QUEUE=PASS; verified, pending only, across pages and full register');
 await send('Page.navigate',{url:base+'/masters/employees'});
 await wait(()=>has('Custody only · No login required'),'RECIPIENT_LOOKUP');
 assert.equal(await has('BINDING REQUIRED'),false);
 assert.equal(await run("!!document.querySelector('a[href*=EMPLOYEE]')"),true);
 await send('Page.navigate',{url:base+'/masters/direct?directory=LOCATION'});
 await wait(()=>run(byCaption('Locations')+"?.getAttribute('aria-pressed')==='true'"),'LOCATION_SHORTCUT');
 console.log('HF197_DIRECTORY=PASS; recipient distinction and directory links');
 await send('Page.navigate',{url:base+'/stores/count'});
 await wait(()=>has('Physical count: select an existing balance'),'LEGACY_COUNT_REDIRECT');
 await wait(()=>run("Array.from(document.querySelectorAll('button')).some(b=>b.innerText==='Inventory register'&&!b.disabled)"),'REGISTER_BUTTON_READY');
 await run("Array.from(document.querySelectorAll('button')).find(b=>b.innerText==='Inventory register').click()");
 await wait(()=>has('Synthetic pending source item'),'INVENTORY_REGISTER');
 await wait(()=>run("window.__calls.some(c=>c.action==='INVENTORY_REGISTER'&&c.recordType==='ALL')"),'COMMON_REGISTER_READ');
 await run("Array.from(document.querySelectorAll('button')).find(b=>b.innerText==='View attributes').click()");
 await wait(()=>has('Damaged'),'REGISTER_ITEM_STATUS');
 assert.equal(await has('Position (B)'),true);assert.equal(await has('Position (C)'),true);assert.equal(await has('Trailing value'),true);assert.equal(await has('Resolve item master'),true);
 assert.equal(await run("Boolean(document.querySelector('[aria-label=\"Inventory source sheets\"]'))"),false);
 console.log('HF157_COMMON_INVENTORY_REGISTER_UI=PASS; attributes under records, no worksheet viewer');
 await wait(()=>has('Variant checks (1 codes)'),'OPENING_REVIEW');
 const toggle190="Array.from(document.querySelectorAll('summary')).find(b=>b.textContent.includes('Reconcile balances including IN')).click()";
 await run(toggle190);await wait(()=>has('16 Pcs'),'HF190_IN');
 assert.equal(await has('Absent from Current Stock'),true);
 await verifyExport(byCaption('Export balances (2)'));
 await run(byCaption('Show all groups')+'.click()');
 await wait(()=>has('Arithmetic matches'),'HF190_ALL_GROUPS');
 await run(toggle190);
 console.log('HF190_COMPARISON=PASS receipt outside displayed balances, signed arithmetic, filter and XLSX');

 await run("Array.from(document.querySelectorAll('button')).find(b=>b.innerText.includes('Variant checks')).click()");
 await wait(()=>has('Sample rating check'),'REPEATED_VARIANT');
 assert.equal(await has('Unclassified'),true);
 assert.equal(await has('Export variant worksheet (2)'),true);
 await verifyExport(byCaption('Export opening evidence'));
 const book179=Buffer.from(await run("(async()=>btoa(String.fromCharCode(...new Uint8Array(await window.__testBook.arrayBuffer()))))()"),'base64');
 const answer179=async mode=>{
  const answered=execFileSync('python3',['-c',`
import io,sys,zipfile
src=io.BytesIO(sys.stdin.buffer.read())
dst=io.BytesIO()
with zipfile.ZipFile(src) as source,zipfile.ZipFile(dst,'w',compression=zipfile.ZIP_DEFLATED) as target:
 for path in source.namelist():
  data=source.read(path)
  if path=='xl/worksheets/sheet4.xml':
   k=b'<c r="W2" t="inlineStr" s="5"><is><t xml:space="preserve"></t></is></c>'
   assert k in data
   data=data.replace(k,b'<c r="W2"><f>1+1</f><v>2</v></c>' if sys.argv[1]=='formula' else k.replace(b'></t>',b'>Good condition</t>'))
   if sys.argv[1]=='edit':data=data.replace(b'Sample rating check',b'Changed item')
  target.writestr(path,data)
sys.stdout.buffer.write(dst.getvalue())`,mode],{input:book179});
  await run("(()=>{const el=document.querySelector('[aria-label=\"Completed opening evidence\"]'),dt=new DataTransfer();dt.items.add(new File([Uint8Array.from(atob("+JSON.stringify(answered.toString('base64'))+"),c=>c.charCodeAt(0))],'returned.xlsx'));el.files=dt.files;el.dispatchEvent(new Event('change',{bubbles:true}));})()");
 };
 await answer179('formula');await wait(()=>has('Formulas cannot be checked'),'HF179_NO_FORMULA');
 await answer179('edit');await wait(()=>has('changed or repeated source value'),'HF179_NO_EDIT');
 await answer179('reply');await wait(()=>has('Good condition'),'HF179_PREVIEW');
 assert.equal(await has('Add the supporting reference.'),true);
 await run(byCaption('Clear preview')+'.click()');await wait(async()=>!(await has('Good condition')),'HF179_CLEAR');
 console.log('HF179_ANSWERS_UI=PASS real exported workbook, formula and changed source refusal, evidence preview, clear');
 await run(byCaption('Possible movements (2)')+'.click()');
 await wait(()=>has('Also check HFT 18'),'HF179_TRACE');
 await verifyExport(byCaption('Export selected evidence'));
 await run("[...document.querySelectorAll('summary')].find(x=>x.textContent.includes('Compare count rows')).click()");
 await wait(()=>has('Bin or box number matches'),'HF179_BOX');
 await run(byCaption('Review row 612')+'.click()');
 await wait(()=>has('Export review (1)'),'HF179_BACK');
 assert.equal(await run("window.__calls.some(c=>['OPENING','RECEIVE','ISSUE','RETURN','COUNT','RECONCILE_COUNT'].includes(c.action))"),false);
 console.log('HF179_TRACE_UI=PASS opening and movement navigation, shared box warning, full and selected evidence exports, no posts');
 await send('Page.navigate',{url:base+'/masters/direct?item=T%20Motor%2040A%20ESC'});
 await wait(()=>has('HF170-FIXTURE'),'LOOKUP_BY_RATINGS');
 for(const field of ['T-Motor','PN-123','40 A','24 V','500 W','35 mm'])assert.equal(await has(field),true,field);
 await run("Array.from(document.querySelectorAll('button')).find(b=>b.innerText==='Edit').click()");
 await wait(()=>has('Component specifications'),'READ_SPECS');
 const ratingsCount=()=>run("document.querySelectorAll('input[list=ratings-parameters]').length");
 assert.equal(await ratingsCount(),3);
 await run("Array.from(document.querySelectorAll('button')).find(b=>b.innerText==='+ Add rating').click()");
 await wait(async()=>await ratingsCount()===4,'ADD_FOURTH_RATING');
 await run("document.querySelector('[aria-label=\"Remove rating 4\"]').click()");
 await wait(async()=>await ratingsCount()===3,'PRESERVE_RATINGS');
 await run("Array.from(document.querySelectorAll('button')).find(b=>b.innerText==='Battery preset').click()");
 await wait(()=>has('Battery specifications'),'BATTERY_FIELDS');
 for(const label of ['Chemistry','Cell configuration','Nominal voltage (V)','Capacity','Continuous C-rating (C)','Burst C-rating (C)'])assert.equal(await has(label),true,label);
 assert.equal(await run("document.querySelector('[aria-label=\"Capacity unit\"]').value"),'');
 assert.equal(await ratingsCount(),3);
 await send('Emulation.setDeviceMetricsOverride',{width:390,height:844,deviceScaleFactor:1,mobile:true});
 await wait(()=>run('window.innerWidth===390'),'MOBILE_SPECIFICATIONS');
 assert.equal(await run('document.documentElement.scrollWidth<=390'),true);
 await send('Emulation.clearDeviceMetricsOverride');
 console.log('HF170_UI=PASS; source review, master deep link, four ratings, battery preset, dimensions and mobile width');
 const issueRedirect=await fetch(base+'/stores/issue',{redirect:'manual'});assert.equal(issueRedirect.status,307);assert.equal(new URL(issueRedirect.headers.get('location'),base).searchParams.get('view'),'issue');
 await send('Page.navigate',{url:base+'/stores/issue'});
 await wait(()=>has('Post material issue'),'ISSUE_WORKSPACE');
 assert.equal(await has('Actual movement date'),true);assert.equal(await has('Transaction photograph (optional)'),true);
 await wait(()=>run("Array.from(document.querySelectorAll('select option')).some(o=>o.textContent.includes('ITEM-A / STOCK'))"),'ISSUE_CATALOG');
 await run("(()=>{const a=Array.from(document.querySelectorAll('label')).find(l=>l.textContent.startsWith('Item / active version')).querySelector('select');a.value=JSON.stringify(['ITEM-A','STOCK']);a.dispatchEvent(new Event('change',{bubbles:true}));})()");
 await wait(()=>has('No issueable stock in this result'),'EMPTY_ISSUE_STOCK');
 assert.equal(await run("Array.from(document.querySelectorAll('button')).find(b=>b.innerText==='Post material issue').disabled"),true);
 await run("Array.from(document.querySelectorAll('button')).find(b=>b.innerText==='Show SFGs').click()");
 await wait(()=>run("Array.from(document.querySelectorAll('select option')).some(o=>o.textContent.includes('SFG-FIXTURE / STOCK'))"),'SFG_CATALOG');
 await run("(()=>{const a=Array.from(document.querySelectorAll('label')).find(l=>l.textContent.startsWith('Item / active version')).querySelector('select');a.value=JSON.stringify(['SFG-FIXTURE','STOCK']);a.dispatchEvent(new Event('change',{bubbles:true}));})()");
 await wait(()=>has('Select an actual available stock position'),'SFG_STOCK');
 await run("(()=>{const a=Array.from(document.querySelectorAll('label')).find(l=>l.textContent.startsWith('Available stock source')).querySelector('select');a.value='12345678-1234-4234-8234-123456789abc';a.dispatchEvent(new Event('change',{bubbles:true}));const e=Array.from(document.querySelectorAll('label')).find(l=>l.textContent.startsWith('Recipient employee')).querySelector('select');e.value=JSON.stringify(['FIX111','EMP-A']);e.dispatchEvent(new Event('change',{bubbles:true}));const p=Array.from(document.querySelectorAll('label')).find(l=>l.textContent==='Purpose').querySelector('input');Object.getOwnPropertyDescriptor(HTMLInputElement.prototype,'value').set.call(p,'Synthetic assembly issue');p.dispatchEvent(new Event('input',{bubbles:true}));})()");
 await run("(()=>{const q=Array.from(document.querySelectorAll('label')).find(l=>l.textContent.startsWith('Search employee by name')).querySelector('input');Object.getOwnPropertyDescriptor(HTMLInputElement.prototype,'value').set.call(q,'Synthetic Recipient');q.dispatchEvent(new Event('input',{bubbles:true}));})()");
 await wait(()=>run("Array.from(document.querySelectorAll('select option')).some(o=>o.textContent.includes('Synthetic Recipient'))"),'EMPLOYEE_SEARCH');
 await run("(()=>{const q=Array.from(document.querySelectorAll('label')).find(l=>l.textContent.startsWith('Scan or type employee code')).querySelector('input');Object.getOwnPropertyDescriptor(HTMLInputElement.prototype,'value').set.call(q,'HFTEMP1:FIX111:EMP-A');q.dispatchEvent(new Event('input',{bubbles:true}));})()");
 await run("Array.from(document.querySelectorAll('button')).find(b=>b.innerText==='Resolve employee QR / code').click()");
 await wait(()=>has('Recipient selected: Synthetic Recipient'),'EMPLOYEE_QR_RESOLVED');
 assert.equal(await has('Scan employee QR with camera'),true);
 console.log('HF155_EMPLOYEE_RECIPIENT_UI=PASS; typed search, dropdown, scanned exact lookup and camera entry');
 await wait(()=>run("!Array.from(document.querySelectorAll('button')).find(b=>b.innerText==='Post material issue').disabled"),'SFG_ISSUE_READY');
 await run("Array.from(document.querySelectorAll('button')).find(b=>b.innerText==='Post material issue').click()");
 await wait(()=>run("window.__calls.some(c=>c.action==='ISSUE'&&c.code==='SFG-FIXTURE'&&c.sourceAccountId==='12345678-1234-4234-8234-123456789abc'&&c.expectedVersion==='2'&&c.quantity==='1'&&c.recipientHomeEntity==='FIX111'&&c.employeeId==='EMP-A')"),'SFG_ISSUE_POST');
 assert.deepEqual(await run(navPaths),menu);
 console.log('HF153_MATERIAL_ISSUE_UI=PASS; dedicated navigation, zero-stock denial, SFG lookup and exact existing issue command');
 await send('Page.navigate',{url:base+'/sfg'});
 await wait(()=>has('SFG register and stock'),'SFG_DIRECTORY');
 await wait(()=>has('Not defined'),'SFG_DEFINITION_STATUS');
 assert.equal(await has('Manage SFG definitions'),true);
 assert.equal(await run("Array.from(document.querySelectorAll('a')).some(a=>a.getAttribute('href')?.startsWith('/stores/direct?view=issue&item=SFG-FIXTURE&scope='))"),true);
 await run("Array.from(document.querySelectorAll('button')).find(b=>b.innerText==='Review source components').click()");
 await wait(()=>has('Synthetic component'),'SFG_SOURCE_DETAIL');
 assert.equal(await has('QTY TO VERIFY'),true);
 assert.equal(await has('Release a bill of materials to enable Complete assembly'),true);
 assert.deepEqual(await run(navPaths),menu);
 console.log('HF154_SFG_MANAGEMENT_UI=PASS; dedicated SFG register, stock and definition status, source review and issue links');
 const activate=label=>run("Array.from(document.querySelectorAll('button')).find(b=>b.innerText==="+JSON.stringify(label)+").click()");
 await activate('Complete assembly');
 await wait(()=>has('Complete kits covered · 1'),'KIT_SUMMARY');
 await wait(()=>has('Batch LOT-165'),'BUILD_PREVIEW');
 assert.equal(await run("document.querySelector('dialog button[type=submit]').disabled"),true);
 await run("(()=>{const set=Object.getOwnPropertyDescriptor(HTMLInputElement.prototype,'value').set;for(const [name,val] of [['Completion slip','JOB/165'],['Output batch','BATCH-165'],['Output serial','S165']]){const el=[...document.querySelectorAll('dialog label')].find(l=>l.textContent.startsWith(name)).querySelector('input');set.call(el,val);el.dispatchEvent(new Event('input',{bubbles:true}));}const sel=document.querySelector('dialog select');sel.value='BIN1';sel.dispatchEvent(new Event('change',{bubbles:true}));})()");
 await run("document.querySelector('dialog footer input').click()");
 await activate('Consume parts and add output');
 await wait(()=>has('Assembly recorded'),'BUILD_RESULT');
 assert.equal(await run("window.__calls.filter(c=>c.action==='BUILD'&&c.serial==='S165'&&c.batch==='BATCH-165'&&c.locationId==='BIN1'&&JSON.parse(c.picks)[0].quantity==='1.25').length"),1);
 await activate('Done');
 await send('Page.navigate',{url:base+'/stores/dispatch?legacy'});
 await wait(()=>has('Print handover'),'HANDOVER_AVAILABLE');
 await activate('Print handover');await wait(()=>has('Stock release release-166'),'HANDOVER_POSTED');
 assert.equal(await run("document.querySelector('dialog[open]').innerText.includes('LOT-165')"),true);
 await run("document.querySelector('dialog[open] nav button').click()");
 await wait(()=>run("!document.querySelector('dialog[open]')"),'HANDOVER_CLOSED');
 console.log('HF166_HANDOVER_VISIBLE=PASS');
 await send('Page.navigate',{url:base+'/stores/dispatch?qa168'});
 const dispatchButton=name=>run("[...document.querySelectorAll('button')].some(b=>b.innerText==="+JSON.stringify(name)+"&&!b.disabled)");
 await wait(()=>dispatchButton('Enter from paper'),'INVOICE_REGISTER');
 assert.equal(await dispatchButton('Create delivery challan'),false);
 await activate('Enter from paper');await wait(()=>has('Outward tax invoice draft'),'PAPER_FORM');
 await setField('Find active item or SFG','PART-A');
 const search199=()=>run("document.querySelector('dialog[open] input[maxlength=\"80\"]')!==null");
 assert.equal(await search199(),true);
 await run("[...document.querySelectorAll('dialog label')].find(l=>l.innerText.includes('Find active item')).querySelector('input').focus()");
 for(let i=1;i<=2;i++){
  await send('Input.dispatchKeyEvent',{type:'keyDown',key:'Enter',code:'Enter',windowsVirtualKeyCode:13});
  await send('Input.dispatchKeyEvent',{type:'keyUp',key:'Enter',code:'Enter',windowsVirtualKeyCode:13});
  await wait(()=>run("window.__calls.filter(c=>c.action==='CATALOG'&&c.query==='PART-A').length>="+i),'FIND_ITEM_RETRY');
 }
 assert.equal(await run("window.__calls.some(c=>c.action==='DISPATCH_DRAFT_SAVE')"),false);
 await activate('Cancel');
 await wait(()=>dispatchButton('Upload invoice'),'UPLOAD_READY');
 const attach=async (bytes,name)=>run("(()=>{const el=document.querySelector('input[type=file]'),dt=new DataTransfer();dt.items.add(new File([Uint8Array.from(atob("+JSON.stringify(bytes.toString('base64'))+"),c=>c.charCodeAt(0))],"+JSON.stringify(name)+"));el.files=dt.files;el.dispatchEvent(new Event('change',{bubbles:true}));})()");
 // Minimal generated text PDF exercises the real Next.js worker without customer data.
 const stream='BT /F1 12 Tf 50 710 Td (Invoice No. : SYN-169 Date 14/12/2026) Tj ET';
 let pdf='%PDF-1.4\n';
 const sections=['<< /Type /Catalog /Pages 2 0 R >>','<< /Type /Pages /Kids [3 0 R] /Count 1 >>','<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Resources << /Font << /F1 4 0 R >> >> /Contents 5 0 R >>','<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>','<< /Length '+stream.length+' >>\nstream\n'+stream+'\nendstream'];
 const offsets=sections.map((section,i)=>{const n=pdf.length;pdf+=(i+1)+' 0 obj\n'+section+'\nendobj\n';return String(n).padStart(10,'0')+' 00000 n \n';});
 pdf+='xref\n0 6\n0000000000 65535 f \n'+offsets.join('')+'trailer\n<< /Size 6 /Root 1 0 R >>\nstartxref\n'+pdf.length+'\n%%EOF\n';
 await attach(Buffer.from(pdf),'sample.pdf');await wait(()=>has('SYN-169'),'READ_PDF');await activate('Cancel');await wait(()=>dispatchButton('Upload invoice'),'PDF_CLOSED');
 const fields={SellerGstin:'06AAAAA1111A1Z0',BuyerGstin:'27AAAAA2222A1Z0',DocNo:'INV/168/001',DocDt:'14/12/2026',DocTyp:'INV',TotInvVal:118,ItemCnt:1,Irn:'c'.repeat(64)};
 const qrText='e30.'+Buffer.from(JSON.stringify({data:JSON.stringify(fields)})).toString('base64url')+'.Zml4dHVyZQ';
 const qrImage=await QRCode.toBuffer(qrText,{width:850});
 await attach(qrImage,'test.png');await wait(()=>dispatchButton('Add matching PDF or JSON'),'QR_DECODED');
 assert.equal(await has('Summary only'),true);assert.equal(await has('Outward tax invoice draft'),false);
 const gst={DocDtls:{Typ:'INV',No:fields.DocNo,Dt:fields.DocDt},SellerDtls:{Gstin:fields.SellerGstin,LglNm:'Synthetic origin',Addr1:'Fixture workshop'},BuyerDtls:{Gstin:fields.BuyerGstin,LglNm:'Fixture buyer',Addr1:'Fixture premises',Pos:'27'},ItemList:[{PrdDesc:'Fixture part',Qty:1,Unit:'Nos',HsnCd:'8534',GstRt:18,CgstAmt:9,SgstAmt:9,AssAmt:100}],ValDtls:{TotInvVal:118}};
 await attach(Buffer.from(JSON.stringify({...gst,ValDtls:{TotInvVal:119}})),'wrong.json');
 await wait(()=>has('do not match'),'QR_MISMATCH');assert.equal(await run("window.__calls.some(c=>c.action==='DISPATCH_DRAFT_SAVE')"),false);
 await attach(Buffer.from(JSON.stringify(gst)),'test.json');
 await wait(()=>has('Outward tax invoice draft'),'INVOICE_DRAFT');
 assert.equal(await has('Outward invoice number'),true);
 assert.equal(await has('Existing e-way bill number'),true);
 assert.equal(await has('Consignor GSTIN'),true);
 assert.equal(await has('Print challan'),false);
 assert.deepEqual(await run(navPaths),menu);
 console.log('HF156_DISPATCH_DOCUMENT_UI=PASS; mounted document register, linked invoice, transport and external EWB draft fields');
 const pickField=(label,value)=>run("(()=>{const el=[...document.querySelectorAll('label')].find(l=>l.textContent.trim().startsWith("+JSON.stringify(label)+")).querySelector('select');el.value="+JSON.stringify(value)+";el.dispatchEvent(new Event('change',{bubbles:true}));})()");
 assert.equal(await run("document.querySelector('input[type=date]').value"),'2026-12-14');
 assert.equal(await run("window.__calls.some(c=>c.action==='DISPATCH_DRAFT_SAVE')"),false);
 assert.equal(await dispatchButton('Save invoice draft'),false);
 await pickField('Transport mode','ROAD');
 await setField('Outward invoice number','INV/168/001');await setField('Invoice date','2026-12-14');
 await pickField('Tax treatment','SGST');
 await wait(()=>has('Rate for each half'),'TAX_SPLIT');
 await wait(()=>run("[...document.querySelectorAll('option')].some(o=>o.textContent.includes('Fixture part'))"),'CATALOG_READY');
 await pickField('Item name / identity',JSON.stringify(['PART-A','V1']));
 for(const [label,value] of [['Consignor legal name','Synthetic origin'],['Consignor address','Fixture workshop'],['Consignee legal name','Fixture buyer'],['Delivery address','Fixture premises'],['Place of supply','Fixture destination'],['HSN code','8534'],['Invoice quantity','1'],['Taxable line value','100'],['Rate for each half','9']])await setField(label,value);
 await wait(()=>has('118.00'),'DRAFT_TOTAL');
 await run("[...document.querySelectorAll('label')].find(l=>l.textContent.includes('I checked the parties')).querySelector('input').click()");
 await wait(()=>dispatchButton('Save invoice draft'),'CHECKED_FILE');
 await activate('Save invoice draft');await wait(()=>dispatchButton('Review and lock'),'SAVED_INVOICE');
 assert.equal(await dispatchButton('Create delivery challan'),false);assert.equal(await dispatchButton('Issue stock for dispatch'),false);
 assert.equal(await run("window.__attached&&window.__outward.source.irn==="+JSON.stringify(fields.Irn)+"&&!('body' in window.__outward.source)"),true);
 assert.equal(await dispatchButton('Download original'),true);
 await attach(qrImage,'rescan.png');await wait(()=>has('Existing invoice found'),'RESCAN_MATCH');
 assert.equal(await run("window.__calls.filter(c=>c.action==='DISPATCH_DRAFT_SAVE').length"),1);
 console.log('HF169_QR_INVOICE_UI=PASS; PDF worker, invoice PNG, mismatch rejection, full JSON, confirmation and duplicate lookup');
 await activate('Review and lock');await wait(()=>dispatchButton('Lock invoice'),'LOCK_REVIEW');
 assert.equal(await run("document.querySelector('dialog[open]').innerText.includes('INV/168/001')"),true);
 await activate('Lock invoice');await wait(()=>dispatchButton('Create delivery challan'),'LOCKED');
 assert.equal(await dispatchButton('Edit invoice'),false);assert.equal(await dispatchButton('Issue stock for dispatch'),false);
 await activate('E-way bill');await wait(()=>has('Prepare request'),'EWAY_PREPARE');
 await wait(()=>has('Government connection off'),'HF187_BOUNDARY');
 assert.equal(await dispatchButton('Generate sandbox bill'),false);
 await setField('Distance (km)','45');await setField('Vehicle number','HR26AB1234');await pickField('Vehicle type','R');
 await run("document.querySelector('dialog[open] input[type=checkbox]').click()");
 const exported=await run("(async()=>{const make=URL.createObjectURL,press=HTMLAnchorElement.prototype.click;let blob,filename;try{URL.createObjectURL=b=>{blob=b;return make.call(URL,b)};HTMLAnchorElement.prototype.click=function(){filename=this.download};("+byCaption('Download test JSON')+").click();return [filename,JSON.parse(await blob.text())]}finally{URL.createObjectURL=make;HTMLAnchorElement.prototype.click=press}})()");
 assert.match(exported[0],/^HFT-TEST-EWB-/);
 assert.deepEqual(exported[1],{Irn:fields.Irn,Distance:45,TransMode:'1',VehNo:'HR26AB1234',VehType:'R'});
 await activate('Record existing bill');await wait(()=>has('Issued at (IST)'),'EWAY_INPUT');
 const readResponse=async irn=>run("(()=>{const el=document.querySelector('dialog[open] input[type=file]'),dt=new DataTransfer();dt.items.add(new File([JSON.stringify({Irn:"+JSON.stringify(irn)+",EwbNo:12345678901234,EwbDt:'2026-12-14 10:30:00',EwbValidTill:'2026-12-15 23:59:00'})],'response.json'));el.files=dt.files;el.dispatchEvent(new Event('change',{bubbles:true}));})()");
 assert.equal(await has('IRN captured · unverified'),true);
 await setField('E-way bill number','123456789012345');
 assert.equal(await run("document.querySelector('dialog[open] input[placeholder=\"12 or 14 digits\"]').value"),'123456789012345');
 await readResponse('e'.repeat(64));await wait(()=>has('different invoice'),'EWAY_MISMATCH');
 assert.equal(await run("window.__calls.filter(c=>c.action==='DISPATCH_EWAY_LINK').length"),0);
 await readResponse(fields.Irn);await wait(()=>has('Invoice identity matched'),'EWAY_RESPONSE');
 await run("document.querySelector('dialog[open] input[type=checkbox]').click()");
 await activate('Link to invoice');await wait(()=>has('EWB 12345678901234'),'EWAY_SAVED');
 assert.equal(await run("window.__calls.filter(c=>c.action==='DISPATCH_EWAY_LINK').length"),1);
 assert.equal(await run("window.__calls.filter(c=>c.action==='RECONCILE'&&c.requestId===window.__linked.requestId).length"),1);
 assert.equal(await run("window.__calls.some(c=>c.action==='SHIP')"),false);
 assert.equal(await run("window.__calls.find(c=>c.action==='DISPATCH_EWAY_LINK').number"),'12345678901234');
 await verifyExport(byCaption('Export e-way register'));
 await activate('E-way bill');await wait(()=>has('EXTERNAL REFERENCE'),'EWAY_VIEW');
 await wait(()=>has('Compare Clear status JSON locally'),'HF187_LOCAL');
 await run("(()=>{const el=document.querySelector('dialog[open] input[type=file]'),dt=new DataTransfer();dt.items.add(new File(['{}'],'status.json'));el.files=dt.files;el.dispatchEvent(new Event('change',{bubbles:true}));})()");
 await wait(()=>has('do not match the locked invoice'),'HF187_WRONG_FILE');
 assert.equal(await run("window.__calls.filter(c=>c.action==='DISPATCH_EWAY_LINK').length"),1);
 console.log('HF187_STATUS_UI=PASS unverified reference, mismatched local response and no automatic action');
 await run("document.querySelector('dialog[open] header button').click()");
 await wait(()=>run("!document.querySelector('dialog[open]')"),'DIALOG_CLOSED',3000);
 console.log('HF174_EWAY_UI=PASS request, wrong IRN, response, lost acknowledgment, single link and export');
 await activate('Create delivery challan');await wait(()=>dispatchButton('Issue stock for dispatch'),'CREATED');
 assert.equal(await run("window.__calls.some(c=>c.action==='SHIP')"),false);
 assert.deepEqual(await run("window.__calls.filter(c=>c.action==='DISPATCH_DRAFT_SAVE').slice(1).map(c=>JSON.parse(c.payload))"),[{transition:'LOCK_INVOICE'},{transition:'CREATE_CHALLAN'}]);
 await activate('Issue stock for dispatch');await wait(()=>has('Issue challan and post dispatch'),'ISSUE_READY');
 assert.equal(await run("document.querySelector('dialog footer input').disabled"),true);
 assert.equal(await run("document.querySelector('dialog[open]').innerText.includes('INV/168/001')"),true);
 await setField('Scan or enter serial','BAD');await activate('Add serial');await wait(()=>has('Serial unavailable'),'BAD_SERIAL');
 assert.equal(await run("document.querySelector('dialog footer input').disabled"),true);
 await setField('Scan or enter serial','SN-168');await activate('Add serial');await wait(()=>has('Serial SN-168'),'SERIAL_CAPTURED');
 assert.equal(await run("document.querySelector('dialog footer input').disabled"),false);
 await run("document.querySelector('dialog footer input').click()");
 await activate('Issue challan and post dispatch');await wait(()=>has('Challan issued'),'ISSUED');
 await activate('Done');await wait(()=>has('Print challan'),'PRINT_AVAILABLE');
 await activate('Find serial / Accounts report');
 await wait(()=>has('Export dispatch audit pack'),'HF175_LOAD');
 await pickField('Find by','serial');
 await setField('Search dispatches','SN-16');await wait(()=>has('No matching invoices'),'HF175_NO_PARTIAL_SERIAL');
 await setField('Search dispatches','SN-168');
 await wait(()=>run("document.querySelector('dialog[open]').innerText.includes('₹118.00')"),'HF175_FULL_INVOICE');
 await run("document.querySelector('dialog[open] button[aria-expanded]').click()");
 await wait(()=>has('Batch LOT-165 · Serial SN-168'),'HF175_TRACE');
 await verifyExport(byCaption('Export dispatch audit pack'));
 await send('Emulation.setDeviceMetricsOverride',{width:390,height:844,deviceScaleFactor:1,mobile:true});
 await sleep(200);
 assert.equal(await run("(()=>{const d=document.querySelector('dialog[open]');return d.scrollWidth<=d.clientWidth+1&&d.clientWidth<=innerWidth})()"),true);
 await send('Emulation.clearDeviceMetricsOverride');
 await run("document.querySelector('dialog[open] header button').click()");
 await wait(()=>run("!document.querySelector('dialog[open]')"),'DIALOG_CLOSED',3000);
 assert.equal(await run("window.__calls.filter(c=>c.action==='SHIP').length"),1);
 console.log('HF175_UI=PASS exact serial, linked batch, issue total, export and mobile layout');
 await activate('Print challan');await wait(()=>has('ORIGINAL FOR CONSIGNEE'),'PRINT_OPEN');
 const checkCopies=async count=>{
  assert.equal(await run("document.querySelectorAll('dialog[open] article').length"),count);
  assert.equal(await run("[...document.querySelectorAll('dialog[open] article')].every(el=>!el.innerText.includes('NOT FOR TRANSPORT')&&['ISSUED · INVOICE-LINKED','HFTD/2627/000001','INV/168/001','SN-168','LOT-165','12345678901234','118.00','CGST 9%','SGST 9%'].every(t=>el.innerText.includes(t)))"),true);
  const pdf=await send('Page.printToPDF',{printBackground:true,paperWidth:8.27,paperHeight:11.69});
  const bytes=Buffer.from(pdf.data,'base64').toString('latin1');
  assert.equal(bytes.startsWith('%PDF-'),true);
  assert.equal((bytes.match(/\/Type\s*\/Page\b/g)||[]).length,count);
 };
 await checkCopies(3);
 await run("(()=>{const s=document.querySelector('dialog nav select');s.selectedIndex=2;s.dispatchEvent(new Event('change',{bubbles:true}));})()");
 await wait(()=>run("document.querySelectorAll('dialog article').length===1"),'SINGLE_COPY');
 await checkCopies(1);
 await run("document.querySelector('dialog nav button:last-child').click()");
 await activate('Print challan');await wait(()=>has('TRIPLICATE FOR CONSIGNER'),'CHALLAN_REPRINT');
 assert.equal(await run("window.__calls.filter(c=>c.action==='SHIP').length"),1);
 assert.equal(await run("window.__calls.filter(c=>c.action==='DISPATCH_DRAFT_SAVE').length"),3);
 assert.equal(await run("window.__calls.filter(c=>c.action==='SHIP'&&c.revision==='3'&&JSON.parse(c.picks)[0].quantity==='1').length"),1);
 await run("document.querySelector('dialog nav button:last-child').click()");
 await activate('E-way bill');await wait(()=>has('Record cancellation'),'HF176_SAVED');
 await activate('Record cancellation');await wait(()=>has('Close this reference permanently'),'HF176_CONFIRM');
 await setField('Accounts reference','QA 176');await setField('Reason for update','Test cancellation');
 assert.equal(await run(byCaption('Save history entry')+'.disabled'),true);
 await run("document.querySelector('dialog[open] input[type=checkbox]').click()");
 await activate('Save history entry');await wait(()=>has('Reported cancelled'),'HF176_CANCEL');
 await activate('E-way bill');await wait(()=>has('Reference history · 2'),'HF176_EVENTS');
 await verifyExport(byCaption('Export history'));
 assert.equal(await has('Test cancellation'),true);
 assert.equal(await has('Correct entry'),false);
 await run("document.querySelector('dialog[open] header button').click()");
 await wait(()=>run("!document.querySelector('dialog[open]')"),'DIALOG_CLOSED',3000);
 await activate('Print challan');await wait(()=>has('REPORTED CANCELLED'),'HF176_PRINT');
 await checkCopies(3);
 assert.equal(await run("window.__calls.filter(c=>c.action==='SHIP').length"),1);
 assert.equal(await run("window.__calls.filter(c=>c.action==='DISPATCH_EWAY_EVENT').length"),1);
 console.log('HF176_HISTORY_UI=PASS explicit cancellation, lost acknowledgement, locked history, export and three printed copies');
 console.log('HF165_ASSEMBLY_DISPATCH_UI=PASS; assembly, stock issue and receipt');
 console.log('HF168_INVOICE_TO_DISPATCH_UI=PASS; frozen invoice, exact serial entry and invoice on all copies');
 console.log('HF167_PRINT_UI=PASS; draft, review, issue, A4 PDF three copies, individual copy, reprint without posting');
 await send('Page.navigate',{url:base+'/stores/direct?view=invoices&start=inward&qa177=1'});
 await wait(()=>dispatchButton('Upload invoice'),'HF177_READY');
 await wait(()=>run("[...document.querySelectorAll('option')].some(o=>o.value==='HF147-SUP')"),'HF177_SUPPLIER');
 const buy={...gst,BuyerDtls:{...gst.BuyerDtls,LglNm:'Hubblefly Technologies'},ItemList:[...gst.ItemList,{...gst.ItemList[0],PrdDesc:'Second component',Qty:2,Unit:'PACK'}],ValDtls:{TotInvVal:236}};
 const buyingCode='e30.'+Buffer.from(JSON.stringify({data:JSON.stringify({...fields,ItemCnt:2,TotInvVal:236})})).toString('base64url')+'.Zml4dHVyZQ';
 await attach(await QRCode.toBuffer(buyingCode,{width:850}),'buy.png');
 await wait(()=>dispatchButton('Add matching purchase PDF or JSON'),'HF177_QR');
 await attach(Buffer.from(JSON.stringify(gst)),'wrong-buy.json');
 await wait(()=>has('do not match'),'HF177_MISMATCH');
 await attach(Buffer.from(JSON.stringify(buy)),'buy.json');
 await wait(()=>has('Line 1 already saved'),'HF177_DUPLICATE');
 assert.equal(await dispatchButton('Save invoice line'),false);
 await verifyExport(byCaption('Export purchase review'));
 await activate('Go to missing line 2');
 await wait(()=>has('1 of 2 lines already registered'),'HF177_MISSING');
 await pickField('Item / version',JSON.stringify(['ITEM-A','STOCK']));
 await wait(()=>has('Source unit PACK differs from Nos'),'HF177_UOM');
 await run("[...document.querySelectorAll('label')].find(l=>l.innerText.includes('I confirmed this reference')).querySelector('input').click()");
 await wait(()=>dispatchButton('Save invoice line'),'HF177_CHECK');
 await setField('Invoice quantity','4');
 await wait(()=>has('Source quantity is 2'),'HF177_CHANGED');
 assert.equal(await dispatchButton('Save invoice line'),false);
 assert.equal(await run("window.__calls.some(c=>['INVOICE_LINE','RECEIVE'].includes(c.action))"),false);
 console.log('HF177_PURCHASE_UI=PASS purchase QR, mismatched file, duplicate line, missing line, unit and quantity changes, confirmation, Excel and zero writes');
 await send('Page.navigate',{url:base+'/stores/direct?view=custody&qa178=1'});
 await wait(()=>dispatchButton('Employee custody statement'),'HF178_READY');await activate('Employee custody statement');
 await wait(()=>dispatchButton('Export custody workbook'),'HF178_OPEN');
 await pickField('Match by','Serial');await setField('Exact Serial','SN-17');
 await wait(()=>has('No matching employee issues'),'HF178_EXACT');
 await setField('Exact Serial','SN-178');
 await wait(()=>dispatchButton('Export custody workbook'),'HF178_FOUND');
 await run("document.querySelector('dialog[open] button[aria-expanded]').click()");
 await wait(()=>has('Batch LOT-178 · Serial SN-178'),'HF178_TRACE');
 await verifyExport(byCaption('Export custody workbook'));
 await send('Emulation.setDeviceMetricsOverride',{width:390,height:844,deviceScaleFactor:1,mobile:true});await sleep(180);
 assert.equal(await run("(()=>{const d=document.querySelector('dialog[open]');return d.scrollWidth<=d.clientWidth+1&&d.clientWidth<=innerWidth})()"),true);
 await send('Emulation.clearDeviceMetricsOverride');
 await activate('Show employee in returns');
 await wait(()=>run("!document.querySelector('dialog[open]')&&window.__calls.some(c=>c.action==='CUSTODY'&&c.query==='E178')"),'HF178_JUMP');
 assert.equal(await run("window.__calls.some(c=>['ISSUE','RETURN'].includes(c.action))"),false);
 console.log('HF178_STATEMENT_UI=PASS exact serial, trace, export, mobile width, return lookup and no writes');
 await send('Page.navigate',{url:base+'/stores/direct?view=balances&qa180=1'});
 await wait(()=>dispatchButton('Warehouse statement'),'HF180_READY');await activate('Warehouse statement');
 await wait(()=>has('105 of 105'),'HF180_ALL');
 assert.equal(await run("window.__calls.filter(x=>x.action==='BALANCES'&&x.after==='1100').length"),2);
 await verifyExport(byCaption('Export warehouse statement'));
 await activate('Show checks');await wait(()=>has('1 of 105'),'HF180_CHECKS');
 await run("document.querySelector('dialog[open] button[aria-expanded]').click()");
 await wait(()=>has('Original batch differs'),'HF180_IDENTITY');
 await activate('Clear filters');await pickField('Match by','Serial');await setField('Exact Serial','SN-10');
 await wait(()=>has('1 of 105'),'HF180_EXACT');
 await setField('Exact Serial','SN-105');await wait(()=>has('FIXTURE-105'),'HF180_LAST');
 await verifyExport(byCaption('Export warehouse statement'));
 await send('Emulation.setDeviceMetricsOverride',{width:390,height:844,deviceScaleFactor:1,mobile:true});await sleep(180);
 assert.equal(await run("(()=>{const d=document.querySelector('dialog[open]');return d.scrollWidth<=d.clientWidth+1&&d.clientWidth<=innerWidth})()"),true);
 await send('Emulation.clearDeviceMetricsOverride');
 await activate('Close statement');await wait(()=>run("!document.querySelector('dialog[open]')"),'HF180_CLOSE');
 await activate('Stock age & inactivity');await wait(()=>has('105 of 105'),'HF185_ALL');
 await pickField('Age bucket','Unknown');await wait(()=>has('104 of 105'),'HF185_UNKNOWN');
 await pickField('Match by','Serial');await setField('Exact Serial','SN-105');await wait(()=>has('FIXTURE-105'),'HF185_EXACT');
 await verifyExport(byCaption('Export aging statement'));
 await send('Emulation.setDeviceMetricsOverride',{width:390,height:844,deviceScaleFactor:1,mobile:true});await sleep(180);
 assert.equal(await run("(()=>{const d=document.querySelector('dialog[open]');return d.scrollWidth<=d.clientWidth+1&&d.clientWidth<=innerWidth})()"),true);
 await send('Emulation.clearDeviceMetricsOverride');await activate('Close report');await wait(()=>run("!document.querySelector('dialog[open]')"),'HF185_CLOSE');
 assert.equal(await run("window.__calls.some(x=>['ISSUE','RECEIVE','OPENING','RETURN','COUNT','TRANSFER','RECONCILE_COUNT'].includes(x.action))"),false);
 console.log('HF180_STOCK_UI=PASS 105 accounts, double read, exact serial, excluded batch conflict, Excel, mobile and no writes');
 console.log('HF185_AGING_UI=PASS all accounts, unknown bucket, exact serial, all-page Excel, mobile and no writes');
 await send('Page.navigate',{url:base+'/stores/direct?view=balances&qa186=1'});
 await wait(()=>dispatchButton('Stock replay audit'),'HF186_READY');await activate('Stock replay audit');await wait(()=>has('105 of 105'),'HF186_ALL');
 assert.equal(await run("window.__calls.filter(x=>x.action==='HISTORY'&&x.after==='00000000-0000-4000-8000-000000000100').length"),2);
 await pickField('Replay status','Unknown');await wait(()=>has('1 of 105'),'HF186_UNKNOWN');
 await pickField('Match by','Serial');await setField('Exact Serial','SN-R105');await wait(()=>has('REPLAY-105'),'HF186_EXACT');
 await verifyExport(byCaption('Export replay audit'));
 await pickField('Replay status','Check');await pickField('Match by','All fields');await setField('Find evidence','');await wait(()=>has('1 of 105'),'HF186_CHECK');
 await run("document.querySelector('dialog[open] button[aria-expanded]').click()");await wait(()=>has('Replayed revision differs from current balance'),'HF186_GAP');
 await send('Emulation.setDeviceMetricsOverride',{width:390,height:844,deviceScaleFactor:1,mobile:true});await sleep(180);
 assert.equal(await run("(()=>{const d=document.querySelector('dialog[open]');return d.scrollWidth<=d.clientWidth+1&&d.clientWidth<=innerWidth})()"),true);
 await send('Emulation.clearDeviceMetricsOverride');await activate('Close audit');await wait(()=>run("!document.querySelector('dialog[open]')"),'HF186_CLOSE');
 assert.equal(await run("window.__calls.some(x=>['ISSUE','RECEIVE','OPENING','RETURN','COUNT','TRANSFER','RECONCILE_COUNT'].includes(x.action))"),false);
 console.log('HF186_REPLAY_UI=PASS 105 accounts, two-page double read, matched/unknown/check, exact serial, Excel, mobile and no writes');
 await send('Page.navigate',{url:base+'/stores/direct?view=balances&qa203=1'});
 await wait(()=>dispatchButton('Search saved count'),'HF203_COUNT_SEARCH');
 await setField('Item search','Sample rating 40');
 await activate('Search saved count');
 await wait(async()=>await has('1 matching count row')&&await dispatchButton('Check all positions'),'HF203_COUNT_MATCH');
 assert.equal(await has('Store / Box / 22'),true);
 await activate('Check all positions');
 await wait(()=>run("window.__calls.some(x=>x.action==='BALANCES'&&x.query==='CHECK-A'&&x.locationId===''&&x.after==='')"),'HF203_BALANCE_LOOKUP');
 await wait(()=>dispatchButton('Transfer'),'HF203_TRANSFER');
 await activate('Transfer');
 await wait(()=>has('Transfer type'),'HF203_MODE');
 await run("(()=>{const a=document.querySelector('dialog[open] select');a.value='WAREHOUSE_TRANSFER';a.dispatchEvent(new Event('change',{bubbles:true}));})()");
 await wait(()=>has('Destination warehouse'),'HF203_TARGETS');
 assert.deepEqual(await run("Array.from(document.querySelectorAll('dialog[open] select')[1].options).slice(1).map(o=>o.textContent)"),['SITE1 / WH2']);
 assert.equal(await run("window.__calls.some(c=>['TRANSFER','COUNT','RECONCILE_COUNT','WAREHOUSE_TRANSFER','OPENING'].includes(c.action))"),false);
 console.log('HF203 saved count lookup and permitted destinations PASS');
 await send('Page.navigate',{url:base+'/stores/direct?view=issue&qa202=1'});
 const outwardSelector="Array.from(document.querySelectorAll('label')).find(l=>l.textContent.startsWith('Item / active version'))?.querySelector('select')";
 await wait(()=>run(outwardSelector+"?.options.length===206"),'HF202_ALL_205');
 await run("(()=>{const a="+outwardSelector+";a.value=JSON.stringify(['SFG-FIXTURE','STOCK']);a.dispatchEvent(new Event('change',{bubbles:true}));})()");
 await wait(()=>run("Array.from(document.querySelectorAll('option')).some(o=>o.textContent.includes('LOT-SFG')&&o.textContent.includes('SER-SFG')&&o.textContent.includes('Available 1 Nos'))"),'HF202_CHECK_STOCK');
 assert.equal(await run("window.__calls.some(x=>x.action==='CATALOG'&&x.query==='SFG-FIXTURE')&&!window.__calls.some(x=>x.action==='ISSUE')"),true);
 console.log('HF202_OUTWARD_UI=PASS 205 selectable versions, last SFG checked against stock and no issue posted');
 for(const view of ['issue','invoices&start=inward','balances']){
  await send('Page.navigate',{url:base+'/stores/direct?view='+view+'&qa181=1'});
  const openFinder=view==='issue'?'Browse catalogue / search by make or rating':'Find by make or rating';
  await wait(()=>dispatchButton(openFinder),'HF181_READY_'+view);
  await activate(openFinder);await wait(()=>has('Find a component'),'HF181_OPEN');
  await setField(view==='issue'?'Item code, name, make or rating':'Make, model, part number or ratings','T Motor 40A ESC');
  await activate(view==='issue'?'Search catalogue':'Find variants');await wait(()=>has('Fixture 2'),'HF181_VARIANTS');
  assert.equal(await has('40 A')&&await has('24 V')&&await has('Inactive item'),true);
  assert.equal(await has('Use ITEM-A / V0'),false);
  const choice=view==='balances'?'Search balances for ITEM-A':'Use ITEM-A / STOCK';
  if(view==='issue'){
   await activate('Compare');await wait(()=>has('Compare selected codes'),'HF181_COMPARE');
   await send('Emulation.setDeviceMetricsOverride',{width:390,height:844,deviceScaleFactor:1,mobile:true});await sleep(180);
   assert.equal(await run("(()=>{const ds=[...document.querySelectorAll('dialog:modal')];return ds.length===2&&ds.every(d=>d.scrollWidth<=d.clientWidth+1&&d.clientWidth<=innerWidth)})()"),true);
   await send('Emulation.clearDeviceMetricsOverride');
   await run("window.__stale181=true");await activate(choice);
   await wait(()=>has('The item or version changed'),'HF181_STALE');
   await run("window.__stale181=false");
  }
  await activate(choice);
  await wait(()=>run("!document.querySelector('dialog[open][aria-labelledby=variant-title]')&&document.querySelectorAll('dialog:modal').length==="+(view==='balances'?0:1)+"&&window.__calls.some(x=>x.action==='CATALOG'&&x.query==='ITEM-A')"),'HF181_PICK_'+view);
  if(view==='balances')await wait(()=>run("window.__calls.some(x=>x.action==='BALANCES'&&x.query==='ITEM-A')"),'HF181_FILTER');
  else await wait(()=>run("Array.from(document.querySelectorAll('dialog:modal select')).some(x=>x.value===JSON.stringify(['ITEM-A','STOCK']))"),'HF181_SELECTED_'+view);
  assert.equal(await run("window.__calls.some(x=>['ISSUE','RECEIVE','INVOICE_LINE','OPENING'].includes(x.action))"),false);
 }
 console.log('HF181_FINDER_UI=PASS compare, exact version, inactive and stale refusal, mobile, inward, outward, balances and no posts');
 const writes182=await run("window.__calls.filter(x=>['CREATE','EDIT','CREATE_VERSION','ACTIVATE_VERSION','RETIRE_VERSION'].includes(x.action)).length");
 await send('Page.navigate',{url:base+'/masters/direct?qa182=1'});
 await wait(()=>has('Master records'),'HF182_MASTER');await activate('Items');await wait(()=>has('CAT-0001'),'HF182_ITEMS');
 await activate('Catalogue completeness');await wait(()=>has('103 of 105'),'HF182_DEFAULT');
 assert.equal(await run("window.__calls.filter(x=>x.action==='LIST'&&x.kind==='ITEM'&&x.after==='CAT-0100').length"),2);
 assert.equal(await has('Suggested battery, ESC and motor fields are prompts for verification.'),true);
 await pickField('Review status','All items');await wait(()=>has('105 of 105'),'HF182_ALL');
 await verifyExport(byCaption('Export catalogue report'));
 await pickField('Review status','Missing item category');await wait(()=>has('104 of 105'),'HF182_CATEGORY');
 await pickField('Review status','All items');await setField('Find item','CAT-0105');await wait(()=>has('1 of 105'),'HF182_LAST');
 assert.equal(await has('Inactive'),true);await run("document.querySelector('dialog[open] button[aria-expanded]').click()");await wait(()=>has('No recorded ratings'),'HF182_DETAIL');
 await send('Emulation.setDeviceMetricsOverride',{width:390,height:844,deviceScaleFactor:1,mobile:true});await sleep(180);
 assert.equal(await run("(()=>{const d=document.querySelector('dialog[open]');return d.scrollWidth<=d.clientWidth+1&&d.clientWidth<=innerWidth})()"),true);
 await send('Emulation.clearDeviceMetricsOverride');await activate('Close report');await wait(()=>run("!document.querySelector('dialog[open]')"),'HF182_CLOSE');
 assert.equal(await run("window.__calls.filter(x=>['CREATE','EDIT','CREATE_VERSION','ACTIVATE_VERSION','RETIRE_VERSION'].includes(x.action)).length"),writes182);
 console.log('HF182_CATALOGUE_UI=PASS 105 items, double read, missing fields, all-page Excel, last item, mobile and no writes');
 const writes183=await run("window.__calls.filter(x=>['OPENING','RECEIVE','ISSUE','RETURN','TRANSFER','WAREHOUSE_TRANSFER','COUNT','RECONCILE_COUNT','BUILD','SHIP'].includes(x.action)).length");
 await send('Page.navigate',{url:base+'/stores/direct?view=history&qa183=1'});
 await wait(()=>has('Operation history'),'HF183_HISTORY');await activate('Complete movement ledger');await wait(()=>has('105 of 105'),'HF183_ALL');
 assert.equal(await run("window.__calls.filter(x=>x.action==='HISTORY'&&x.after==='00000000-0000-4000-8000-000000000100').length"),2);
 assert.equal(await has('They stay separate so quantities are not counted twice.'),true);
 await verifyExport(byCaption('Export complete ledger'));
 await pickField('Movement type','Manufacturing');await wait(()=>has('3 of 105'),'HF183_MANUFACTURING');
 await pickField('Movement type','All operations');await setField('Find movement','SER-DISPATCH LOT-183');await wait(()=>has('1 of 105'),'HF183_SERIAL');
 assert.equal(await has('Dispatched stock'),true);
 await setField('Find movement','SER-105');await wait(()=>has('1 of 105'),'HF183_LAST');
 await run("document.querySelector('dialog[open] button[aria-expanded]').click()");await wait(()=>has('Request 00000000-0000-4000-8000-000000000105'),'HF183_DETAIL');
 await send('Emulation.setDeviceMetricsOverride',{width:390,height:844,deviceScaleFactor:1,mobile:true});await sleep(180);
 assert.equal(await run("(()=>{const d=document.querySelector('dialog[open]');return d.scrollWidth<=d.clientWidth+1&&d.clientWidth<=innerWidth})()"),true);
 await send('Emulation.clearDeviceMetricsOverride');await activate('Close ledger');await wait(()=>run("!document.querySelector('dialog[open]')"),'HF183_CLOSE');
 assert.equal(await run("window.__calls.filter(x=>['OPENING','RECEIVE','ISSUE','RETURN','TRANSFER','WAREHOUSE_TRANSFER','COUNT','RECONCILE_COUNT','BUILD','SHIP'].includes(x.action)).length"),writes183);
 console.log('HF183_LEDGER_UI=PASS 105 operations, double read, workflow separation, search, all-page Excel, mobile and no writes');
 await send('Page.navigate',{url:base+'/settings/users-roles'});
 await wait(()=>has('Role source connected'),'ROLE_CONSOLE');
 await run("Array.from(document.querySelectorAll('button')).find(b=>b.innerText==='Shared-company roles').click()");
 await wait(()=>has('Synthetic shared colleague'),'SHARED_EMPLOYEE_LIST');
 await run("Array.from(document.querySelectorAll('button')).find(b=>b.innerText==='Manage roles').click()");
 await wait(()=>has('Change shared roles'),'SHARED_ROLE_EDITOR');
 await run("Array.from(document.querySelectorAll('fieldset label')).find(l=>l.textContent.trim()==='PROCUREMENT').querySelector('input').click()");
 await run("Array.from(document.querySelectorAll('button')).find(b=>b.innerText==='Save shared roles').click()");
 await wait(()=>run("window.__calls.some(c=>c.action==='SHARE_ROLE'&&c.code==='SHARED-B'&&c.expectedVersion==='2'&&c.ordinaryRoles===JSON.stringify(['PROCUREMENT','STORES_IN_CHARGE']))"),'SHARED_ROLE_SAVE');
 await wait(()=>has('PROCUREMENT, STORES IN CHARGE'),'SHARED_ROLE_READBACK');
 console.log('HF151_SHARED_ROLE_CONSOLE=PASS; same Users & Roles workspace, selected shared employee, compatible multiple roles and exact request revision');
 await send('Page.removeScriptToEvaluateOnNewDocument',{identifier:mockScript.identifier});
 const sharedMock=mock.replaceAll("sessionStorage.getItem('fixture.shared')==='1'","true");
 assert.notEqual(sharedMock,mock);
 const printId='HFTQ2-12345678-1234-4234-8234-123456789ab';
 const images={c:await QRCode.toDataURL(printId+'c',{width:320,margin:4}),d:await QRCode.toDataURL(printId+'d',{width:320,margin:4})};
 await send('Page.addScriptToEvaluateOnNewDocument',{source:'window.__fixtureQR='+JSON.stringify(images)+';'+sharedMock});
 await send('Page.navigate',{url:base+'/?fixture=shared'});

 await wait(()=>has('Welcome, Synthetic Shared'),'SHARED_DASHBOARD');
 await wait(()=>has('PLANNING VIEWER, PROCUREMENT, STORES IN CHARGE'),'SHARED_ROLE_SET_DISPLAY');
 assert.equal(await has('Your administrator must assign access to additional modules.'),false);
 await send('Page.navigate',{url:base+'/employee/account'});
 await wait(()=>has('Operational assignment active'),'SHARED_ACCOUNT');
 assert.equal(await has('Operational warehouse: WH1'),true);assert.equal(await has('PLANNING VIEWER, PROCUREMENT, STORES IN CHARGE'),true);
 assert.equal(await has('No roles assigned. You can view your account only.'),false);
 assert.deepEqual(await run(navPaths),menu);
 await send('Page.navigate',{url:base+'/stores'});
 await wait(()=>has('Warehouse operations'),'HF190_SHARED_DIRECT');
 assert.equal(await has('STORES IN CHARGE'),true);
 assert.equal(await run("location.pathname==='/stores/direct'"),true);
 await run(byCaption('Issue Material / SFG')+'.click()');
 await wait(()=>has('Post material issue'),'HF190_SHARED_ISSUE');
 assert.equal(await run(byCaption('Post material issue')+'.disabled'),true);
 assert.equal(await run("window.__calls.some(c=>c.action==='ISSUE'||c.action==='OPENING')"),false);
 console.log('HF190_STORES=PASS shared in-charge, Stores redirect, issue controls, no write');
 await send('Page.navigate',{url:base+'/stores/identity'});
 await wait(()=>has('Registered labels'),'SHARED_QR_LABELS');
 assert.equal(await has('Revoke label'),false);assert.equal(await has('Item-version photographs'),false);
 assert.equal(await run("document.querySelector('[data-nav-path=\"/stores/identity\"]').tagName==='A'"),true);
 assert.equal(await run("Array.from(document.querySelectorAll('option')).some(o=>o.textContent==='FIX111 / SITE1 / WH1')"),true);
 await wait(()=>has('Print size test'),'CALIBRATION_PREVIEW');
 await setField('Label width','13');
 await wait(()=>has('Allow at least 16 mm'),'PAPER_TOO_SMALL');
 assert.equal(await run("!!document.querySelector('[data-hft-print]')"),false);
 await setField('Label width','60');await setField('Printer profile name','Fixture printer');
 await activate('Save printer profile');await wait(()=>has('Saved on this device'),'PAPER_PROFILE');
 await setField('Registered code or alias','old-alias');await activate('Resolve scan');await wait(()=>has('QR-SERIAL'),'QR_RESOLVED');
 await setField('Reason','Reprint fixture');await activate('Reprint registered label');await wait(()=>has('Download printable QR PNG'),'QR_PRINTABLE');
 const checkLabel=async(width,height,last)=>{
  await wait(()=>run("document.querySelector('[data-hft-print] img')?.naturalWidth==="+width*12+"&&document.querySelector('[data-hft-print] img')?.naturalHeight==="+height*12),'LABEL_IMAGE');
  const uri=await run("document.querySelector('[data-hft-print] img').src");
  const raw=await sharp(Buffer.from(uri.split(',')[1],'base64')).ensureAlpha().raw().toBuffer();
  assert.equal(jsQR(new Uint8ClampedArray(raw),width*12,height*12)?.data,printId+last);
  const pdf=await send('Page.printToPDF',{printBackground:true,preferCSSPageSize:true});
  const bytes=Buffer.from(pdf.data,'base64').toString('latin1');
  assert.equal((bytes.match(/\/Type\s*\/Page\b/g)||[]).length,1);
  const media=/\/MediaBox\s*\[0 0 ([\d.]+) ([\d.]+)\]/.exec(bytes);
  assert.ok(media&&Math.abs(Number(media[1])*25.4/72-width)<1&&Math.abs(Number(media[2])*25.4/72-height)<1,'paper dimensions');
 };
 await checkLabel(60,30,'c');
 await setField('Label width','25');await setField('Label height','25');
 await checkLabel(25,25,'c');
 await wait(()=>has('Only the QR fits'),'COMPACT_LABEL');
 await setField('Registered code or alias','new-alias');
 await wait(async()=>!(await has('Download printable QR PNG')),'QR_OLD_PRINT_CLEARED');
 await activate('Resolve scan');await wait(()=>has('HFTQ2-12345678-1234-4234-8234-123456789abd'),'QR_NEW_TARGET');
 await activate('Reprint registered label');
 await wait(()=>run("window.__calls.some(c=>c.action==='REPRINT'&&c.code.endsWith('abd'))"),'QR_SECOND_REPRINT');
 await wait(()=>has('Download printable QR PNG'),'QR_SECOND_READY');
 await checkLabel(25,25,'d');
 assert.equal(await run("window.__calls.filter(x=>x.action==='REPRINT').length"),2);
 console.log('HF187_PRINTER=PASS two registered QR identities decoded, 60x30 and 25x25 mm PDFs, one page each, no extra issue');
 await activate('Clear / new line');await wait(()=>run(byCaption('Reprint registered label')+'.disabled'),'QR_PREVIOUS_TARGET_CLEARED');
 console.log('HF166_QR_REPRINT=PASS');
 console.log('HF150_SHARED_QR_UI=PASS; shared warehouse selection, label controls, no administrative media controls');
 console.log('HF149_ROLE_SET_DISPLAY=PASS; all effective shared roles displayed in dashboard and My access');
 console.log('HF148_OPERATIONAL_NAVIGATION=PASS; exact legacy GET redirects, blocked POSTs, canonical tabs, verified shared-account status and invariant sidebar');
 console.log('HF146_STATIONARY_NAVIGATION=PASS; invariant ordered menu before login and across master/inventory navigation, disabled unavailable routes, independent content scroll, fixed header and mobile drawer');
 console.log('HF146_MOUNTED_OPERATIONS=PASS; real rendered directory and inventory components exercised with isolated synthetic responses, editor focus and truthful empty history');
 console.log('HF146_PROFESSIONAL_SHELL=PASS; grouped navigation, verified account overview, responsive layout and inherited authentication checks');
 console.log('HF143_HEADER_SIGNIN=PASS; signed-out dashboard header, direct Google entry, legacy login redirect, signed-in dashboard, sidebar persistence, mobile width and inherited signed-out API denial');
}catch(e){console.error('HF143_HEADER_SIGNIN=FAIL',e);if(ws)try{console.error('SYNTHETIC_UI_STATE',await run('document.body.innerText.slice(0,1800)'));}catch{}process.exitCode=1;}
finally{if(ws)ws.close();for(const c of [browser,server])if(c?.pid)try{process.kill(-c.pid,'SIGTERM');}catch{}await sleep(350);if(tmp)await rm(tmp,{recursive:true,force:true,maxRetries:10,retryDelay:200});}



