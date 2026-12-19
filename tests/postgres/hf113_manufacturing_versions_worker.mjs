import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {generateKeyPairSync,randomUUID} from 'node:crypto';
import pg from 'pg';
import {issueEmployeeCookie} from '../../lib/hft/live/employee-login-session.ts';
import {manufacturingVersionRecordId} from '../../lib/hft/masters/manufacturing-version-contract.ts';
import {prepareEmployeeP3Call} from '../../lib/hft/live/employee-p3-proof.ts';
import {assertEmployeeP3Catalog,governedMastersCatalogSql as employeeP3CatalogSql} from '../../lib/hft/live/employee-p3-admission.ts';
import {executeEmployeeP3OnConnection} from '../../lib/hft/live/employee-p3-backend.ts';
const {actors,key,decisionKey,db,oid,socket,phase}=JSON.parse(readFileSync(0,'utf8'));
assert.match(db,/^hft_r1_disposable_hf109_[a-f0-9]{8}$/);assert.match(socket,/\/hf111-app-socket-/);
const kp=generateKeyPairSync('ed25519'),e={NODE_ENV:'production',VERCEL_ENV:'preview',HFT_ENVIRONMENT:'retained-stores-nonproduction',HFT_AUTH_SOURCE:'verified',HFT_OPERATIONS_SOURCE:'database',HFT_LIVE_POSTING_ENABLED:'false',HFT_EMPLOYEE_LOGIN_PROFILE:'HFT_R1_CANONICAL_EMPLOYEE_LOGIN_V1',HFT_EMPLOYEE_LOGIN_SOURCE_COMMIT:'a'.repeat(40),VERCEL_GIT_COMMIT_SHA:'a'.repeat(40),HFT_EMPLOYEE_LOGIN_ADMISSION_SHA256:'b'.repeat(64),HFT_ROLE_ASSIGNMENT_RUNTIME_PROFILE:'HFT_R1_APP_ROLES_RETAINED_NP_077_V1',HFT_ROLE_RESOURCE_PROJECT:'wandering-cake-50222227',HFT_ROLE_RESOURCE_BRANCH:'br-shiny-night-b3qgsj8t',HFT_ROLE_PG_DATABASE:'hft_r1_retained_masters_np077',HFT_ROLE_PG_SERVER_VERSION_NUM:'180007',HFT_SESSION_ISSUER:'hft-r1-employee-v1',HFT_SESSION_AUDIENCE:'hft-r1-canonical-employee-v1',HFT_PUBLIC_ORIGIN:'https://fixture.example.invalid',HFT_EMPLOYEE_P3_PROFILE:'HFT_R1_CANONICAL_EMPLOYEE_P3_V1',HFT_EMPLOYEE_P3_ADMISSION_SHA256:'c'.repeat(64),HFT_LIVE_R1_SESSION_ED25519_PRIVATE_KEY_PEM:kp.privateKey.export({format:'pem',type:'pkcs8'}).toString(),HFT_SESSION_ED25519_PUBLIC_KEY_PEM:kp.publicKey.export({format:'pem',type:'spki'}).toString(),HFT_P3_SIGNING_KEY_BASE64:Buffer.from(key,'hex').toString('base64'),HFT_P3_SIGNING_KEY_VERSION:'1',HFT_P3_DECISION_SIGNING_KEY_BASE64:Buffer.from(decisionKey,'hex').toString('base64'),HFT_P3_DECISION_SIGNING_KEY_VERSION:'1'};
e.HFT_EMPLOYEE_GOVERNED_MASTERS_PROFILE='HFT_R1_CANONICAL_EMPLOYEE_NONEMPLOYEE_P3_V1';e.HFT_EMPLOYEE_GOVERNED_MASTERS_ADMISSION_SHA256='d'.repeat(64);
e.HFT_EMPLOYEE_MANUFACTURING_VERSIONS_PROFILE='HFT_R1_CANONICAL_MANUFACTURING_VERSIONS_V1';e.HFT_EMPLOYEE_MANUFACTURING_VERSIONS_ADMISSION_SHA256='e'.repeat(64);
const requests=Object.fromEntries(Object.entries(actors).map(([name,a])=>[name,new Request(e.HFT_PUBLIC_ORIGIN+'/api/hft/employee-master',{method:'POST',headers:{origin:e.HFT_PUBLIC_ORIGIN,'sec-fetch-site':'same-origin',cookie:issueEmployeeCookie(e,{...a,fullName:'Synthetic actor',email:'actor@example.invalid',assignments:[]}).split(';')[0]}})]));
let nativePin;
// Failure-only diagnostics, synthetic catalog booleans. Never log body/key/data.
async function diagnose(c){
 const result=(await c.query(employeeP3CatalogSql)).rows;
 console.error('HF111_CATALOG_DIAGNOSTIC',JSON.stringify(result.map(x=>({safe:x.safe,context_sha:x.context_sha,db:x.db,db_oid:x.db_oid,body_length:x.body?.length}))));
 const start=employeeP3CatalogSql.indexOf('(p.prosecdef'),end=employeeP3CatalogSql.indexOf(') AS safe FROM',start);
 const expr=employeeP3CatalogSql.slice(start+1,end),tail=employeeP3CatalogSql.slice(end+') AS safe '.length);
 let depth=0,quote='',last=0;const parts=[];
 for(let i=0;i<expr.length;i++){const ch=expr[i];if(quote){if(ch===quote){if(expr[i+1]===quote)i++;else quote='';}continue;}if(ch==="'"||ch==='"'){quote=ch;continue;}if(ch==='(')depth++;else if(ch===')')depth--;else if(depth===0&&expr.slice(i,i+5)===' AND '){parts.push(expr.slice(last,i).trim());last=i+5;i+=4;}}
 parts.push(expr.slice(last).trim());
 const checks=(await c.query('SELECT '+parts.map((x,i)=>'('+x+') AS c'+i).join(',')+' '+tail)).rows[0];
 console.error('HF111_CATALOG_FAILED_PREDICATES',JSON.stringify(parts.flatMap((x,i)=>checks['c'+i]===true?[]:[{i,sql:x.slice(0,1600),value:checks['c'+i]}])));
}

async function invoke(action,payload,who='MAKER',nonEmployee=true){
 const env=prepareEmployeeP3Call(requests[who],e,{action,payload},nonEmployee);
 const c=new pg.Client({host:socket,database:db,user:'hft_r1_p3_employee_np_login',connectionTimeoutMillis:3000,statement_timeout:10000});
 try{await c.connect();return await executeEmployeeP3OnConnection(c,env,async()=>{let digest;try{digest=await assertEmployeeP3Catalog(c,{db,oid},true,true);}catch(err){await diagnose(c);throw err;}nativePin??=digest;assert.equal(digest,nativePin);});}
 finally{await c.end();}
}
const scope={legalEntityId:'FIX111',siteId:'SITE1',warehouseId:'WH1'},itemCode='ITEM112',versionCode='V1',recordId=manufacturingVersionRecordId(scope.legalEntityId,itemCode,versionCode),kind='ITEM_VERSION';
const read=(intent,who='MAKER',record,search='')=>invoke('READ',{intent,kind,...scope,search,...(record?{recordId:record}:{})},who,true);
function proposal(operation,expectedVersion){
 return {contractVersion:'HFT-R1-P3-ITEM-VERSION-V3',requestId:randomUUID(),kind,operation,...scope,recordId,expectedVersion,reason:'Synthetic version lifecycle',values:{itemCode,versionCode}};
}
async function decision(requestId,op){
 const row=(await read('REVIEW_QUEUE','REVIEWER')).records.find(x=>x.request_id===requestId);assert.ok(row&&row.operation===op);
 return {decisionVersion:'HFT-R1-P3-NONEMPLOYEE-DECISION-V1',kind,requestId,requestPayloadSha256:row.payload_sha256,recordId,expectedVersion:String(row.expected_version),policyRevision:row.policy_revision,decision:'APPROVED',evidenceSha256:'e'.repeat(64),reason:'Synthetic independent version reviewer',...scope};
}
async function request(op,revision){
 const p=proposal(op,revision),out=await invoke('SUBMIT',p);assert.equal(out.requestId,p.requestId);
 const row=(await read('REQUESTS')).records.find(x=>x.request_id===p.requestId);
 assert.equal(row.state,'PENDING_APPROVAL');assert.deepEqual(row.proposed_values,p.values);
 assert.ok(!(await read('REVIEW_QUEUE')).records.some(x=>x.request_id===p.requestId));
 return decision(p.requestId,op);
}
async function observed(state,revision,coverage){
 const rows=(await read('GET','MAKER',recordId)).records;assert.equal(rows.length,1);
 assert.equal(rows[0].version,revision);assert.equal(rows[0].values.state,state);assert.equal(rows[0].values.itemCode,itemCode);assert.equal(rows[0].values.versionCode,versionCode);assert.equal(rows[0].values.approvedPrimaryCount,coverage);
}
if(phase==='draft'){
 const list={intent:'LIST',kind,...scope,search:''};
 assert.throws(()=>prepareEmployeeP3Call(requests.MAKER,{...e,HFT_EMPLOYEE_MANUFACTURING_VERSIONS_PROFILE:undefined},{action:'READ',payload:list},true));
 assert.throws(()=>prepareEmployeeP3Call(requests.MAKER,e,{action:'SUBMIT',payload:{...proposal('CREATE','0'),recordId:'F'.repeat(64)}},true),/HF113_TYPED_VERSION_IDENTITY_DENIED/);
 const d=await request('CREATE','0');
 await assert.rejects(()=>invoke('DECIDE',d),/P3_R77_INDEPENDENT_HUMAN_REVIEW_REQUIRED/);
 assert.equal((await invoke('DECIDE',d,'REVIEWER')).version,'1');
 await observed('DRAFT',1,'0');
 assert.equal((await read('LIST','MAKER',undefined,itemCode)).records[0].record_id,recordId);
 const activation=await request('ACTIVATE','1');
 await assert.rejects(()=>invoke('DECIDE',activation,'REVIEWER'),/HF113_APPROVED_PRIMARY_REQUIRED/);
 await observed('DRAFT',1,'0');
 assert.ok((await read('REVIEW_QUEUE','REVIEWER')).records.some(x=>x.request_id===activation.requestId));
 console.log('HF113_DRAFT_AND_MISSING_MEDIA=PASS; actual typed draft and independent decision, activation denied without approved primary');
}else if(phase==='activate'){
 const row=(await read('REVIEW_QUEUE','REVIEWER')).records.find(x=>x.record_id===recordId&&x.operation==='ACTIVATE');assert.ok(row);
 const activation=await decision(row.request_id,'ACTIVATE');
 assert.equal((await invoke('DECIDE',activation,'REVIEWER')).version,'2');
 await assert.rejects(()=>invoke('DECIDE',activation,'REVIEWER'),/P3_R77_SOURCE_ALREADY_DECIDED_OR_UNVERIFIED|HF112_MASTER_ACTION_DENIED/);
 await observed('ACTIVE',2,'1');
 const retired=await request('DEACTIVATE','2');assert.equal((await invoke('DECIDE',retired,'REVIEWER')).version,'3');
 await observed('RETIRED',3,'1');
 await assert.rejects(()=>invoke('SUBMIT',proposal('ACTIVATE','1')),/P3_MASTER_REVISION_OR_STATE_CONFLICT/);
 const c=new pg.Client({host:socket,database:db,user:'hft_r1_p3_employee_np_login'});
 try{
  await c.connect();
  await assert.rejects(()=>assertEmployeeP3Catalog(c,{db,oid},true),/HF111_CATALOG_DENIED/);
  for(const sql of ["SELECT * FROM hft.item_version_catalog","UPDATE hft.item_version_catalog SET state='ACTIVE'","SELECT hft.hf113_version_audit_guard_v1()","SET ROLE hft_r1_p3_master_runtime"])await assert.rejects(()=>c.query(sql),/permission denied/);
 }finally{await c.end();}
 console.log('HF113_MANUFACTURING_LIFECYCLE_PG18=PASS; actual canonical draft/active/retired, approved primary required, typed revision/independence, immutable identity and retained photo coverage; replay/reactivation/direct writes denied');
}else throw Error('HF113_TEST_PHASE_REQUIRED');
