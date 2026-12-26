import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {generateKeyPairSync,randomUUID} from 'node:crypto';
import pg from 'pg';
import {issueEmployeeCookie} from '../../lib/hft/live/employee-login-session.ts';
import {prepareEmployeeP3Call} from '../../lib/hft/live/employee-p3-proof.ts';
import {assertEmployeeP3Catalog,governedMastersCatalogSql as employeeP3CatalogSql} from '../../lib/hft/live/employee-p3-admission.ts';
import {executeEmployeeP3OnConnection} from '../../lib/hft/live/employee-p3-backend.ts';
const {actors,key,decisionKey,db,oid,socket}=JSON.parse(readFileSync(0,'utf8'));
assert.match(db,/^hft_r1_disposable_hf109_[a-f0-9]{8}$/);assert.match(socket,/\/hf111-app-socket-/);
const kp=generateKeyPairSync('ed25519'),e={NODE_ENV:'production',VERCEL_ENV:'preview',HFT_ENVIRONMENT:'retained-stores-nonproduction',HFT_AUTH_SOURCE:'verified',HFT_OPERATIONS_SOURCE:'database',HFT_LIVE_POSTING_ENABLED:'false',HFT_EMPLOYEE_LOGIN_PROFILE:'HFT_R1_CANONICAL_EMPLOYEE_LOGIN_V1',HFT_EMPLOYEE_LOGIN_SOURCE_COMMIT:'a'.repeat(40),VERCEL_GIT_COMMIT_SHA:'a'.repeat(40),HFT_EMPLOYEE_LOGIN_ADMISSION_SHA256:'b'.repeat(64),HFT_ROLE_ASSIGNMENT_RUNTIME_PROFILE:'HFT_R1_APP_ROLES_RETAINED_NP_077_V1',HFT_ROLE_RESOURCE_PROJECT:'wandering-cake-50222227',HFT_ROLE_RESOURCE_BRANCH:'br-shiny-night-b3qgsj8t',HFT_ROLE_PG_DATABASE:'hft_r1_retained_masters_np077',HFT_ROLE_PG_SERVER_VERSION_NUM:'180007',HFT_SESSION_ISSUER:'hft-r1-employee-v1',HFT_SESSION_AUDIENCE:'hft-r1-canonical-employee-v1',HFT_PUBLIC_ORIGIN:'https://fixture.example.invalid',HFT_EMPLOYEE_P3_PROFILE:'HFT_R1_CANONICAL_EMPLOYEE_P3_V1',HFT_EMPLOYEE_P3_ADMISSION_SHA256:'c'.repeat(64),HFT_LIVE_R1_SESSION_ED25519_PRIVATE_KEY_PEM:kp.privateKey.export({format:'pem',type:'pkcs8'}).toString(),HFT_SESSION_ED25519_PUBLIC_KEY_PEM:kp.publicKey.export({format:'pem',type:'spki'}).toString(),HFT_P3_SIGNING_KEY_BASE64:Buffer.from(key,'hex').toString('base64'),HFT_P3_SIGNING_KEY_VERSION:'1',HFT_P3_DECISION_SIGNING_KEY_BASE64:Buffer.from(decisionKey,'hex').toString('base64'),HFT_P3_DECISION_SIGNING_KEY_VERSION:'1'};
e.HFT_EMPLOYEE_GOVERNED_MASTERS_PROFILE='HFT_R1_CANONICAL_EMPLOYEE_NONEMPLOYEE_P3_V1';e.HFT_EMPLOYEE_GOVERNED_MASTERS_ADMISSION_SHA256='d'.repeat(64);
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
 try{await c.connect();return await executeEmployeeP3OnConnection(c,env,async()=>{let digest;try{digest=await assertEmployeeP3Catalog(c,{db,oid},true);}catch(err){await diagnose(c);throw err;}nativePin??=digest;assert.equal(digest,nativePin);});}
 finally{await c.end();}
}
const scope={legalEntityId:'FIX111',siteId:'SITE1',warehouseId:'WH1'};
const read=(kind,intent,who='MAKER',recordId,search='')=>invoke('READ',{intent,kind,...scope,search,...(recordId?{recordId}:{})},who,kind!=='EMPLOYEE');
assert.equal((await read('EMPLOYEE','GET','MAKER','EMP111')).records[0].version,3);
const sample={intent:'LIST',kind:'SUPPLIER',...scope,search:''};
assert.throws(()=>prepareEmployeeP3Call(requests.MAKER,e,{action:'READ',payload:sample}),/HF111_EMPLOYEE_ACTION_DENIED/);
assert.throws(()=>prepareEmployeeP3Call(requests.MAKER,{...e,HFT_EMPLOYEE_GOVERNED_MASTERS_PROFILE:undefined},{action:'READ',payload:sample},true),/HF111_PROFILE_DENIED/);
await assert.rejects(()=>read('SUPPLIER','LIST','MAKER',undefined,'').then(async()=>invoke('READ',{...sample,warehouseId:'OTHER'})),/HF111_CURRENT_ROLE_SCOPE_DENIED/);
async function change(kind,op,recordId,revision,values){
 const requestId=randomUUID(),expectedVersion=String(revision),p={contractVersion:kind==='ITEM'?'HFT-R1-P3-ITEM-DESCRIPTION-V2':'HFT-R1-P3-MASTER-V1',requestId,kind,operation:op,...scope,recordId,expectedVersion,reason:'Synthetic governed master request',values};
 const submitted=await invoke('SUBMIT',p);
 assert.equal(submitted.state,'PENDING_APPROVAL');assert.equal(submitted.requestId,requestId);
 const mine=(await read(kind,'REQUESTS')).records.find(x=>x.request_id===requestId);
 assert.ok(mine&&mine.state==='PENDING_APPROVAL');
 const myQueue=(await read(kind,'REVIEW_QUEUE')).records;
 assert.ok(!myQueue.some(x=>x.request_id===requestId));
 const row=(await read(kind,'REVIEW_QUEUE','REVIEWER')).records.find(x=>x.request_id===requestId);
 assert.ok(row);assert.deepEqual(row.proposed_values,values);
 const d={decisionVersion:'HFT-R1-P3-NONEMPLOYEE-DECISION-V1',kind,requestId,requestPayloadSha256:row.payload_sha256,recordId,expectedVersion,policyRevision:row.policy_revision,decision:'APPROVED',evidenceSha256:'e'.repeat(64),reason:'Synthetic independent decision',...scope};
 await assert.rejects(()=>invoke('DECIDE',d),/P3_R77_INDEPENDENT_HUMAN_REVIEW_REQUIRED/);
 const applied=await invoke('DECIDE',d,'REVIEWER');
 assert.equal(applied.kind,kind);assert.equal(applied.version,String(revision+1));
 await assert.rejects(()=>invoke('DECIDE',d,'REVIEWER'),/P3_R77_SOURCE_ALREADY_DECIDED_OR_UNVERIFIED|HF112_MASTER_ACTION_DENIED/);
 const reread=(await read(kind,'GET','MAKER',recordId)).records[0];
 assert.equal(Number(reread.version),revision+1);
 assert.equal(reread.active,op==='ACTIVATE');
 for(const [k,v] of Object.entries(values))assert.equal(reread.values[k],v);
 return reread;
}
await change('SUPPLIER','CREATE','SUP112',0,{legalName:'Synthetic supplier'});
await change('SUPPLIER','EDIT','SUP112',1,{legalName:'Synthetic revised supplier'});
await change('SUPPLIER','ACTIVATE','SUP112',2,{});
assert.equal((await read('SUPPLIER','LIST','MAKER',undefined,'revised supplier')).records[0].record_id,'SUP112');
await change('ITEM','CREATE','ITEM112',0,{uom:'mL',controlType:'NONE',description:'Synthetic part'});
await change('ITEM','EDIT','ITEM112',1,{uom:'mL',controlType:'NONE',description:'Synthetic revised part'});
assert.equal((await read('ITEM','LIST','MAKER',undefined,'revised part')).records[0].values.uom,'mL');
const edit={contractVersion:'HFT-R1-P3-ITEM-DESCRIPTION-V2',requestId:randomUUID(),kind:'ITEM',operation:'EDIT',...scope,recordId:'ITEM112',expectedVersion:'2',reason:'Synthetic forbidden UOM change',values:{uom:'ML',controlType:'NONE',description:'Rejected change'}};
await assert.rejects(()=>invoke('SUBMIT',edit),/HF112_ITEM_DESCRIPTION_ONLY/);
assert.equal((await read('ITEM','GET','MAKER','ITEM112')).records[0].version,2);
assert.throws(()=>prepareEmployeeP3Call(requests.MAKER,e,{action:'SUBMIT',payload:{...edit,operation:'ACTIVATE',values:{}}},true));
const c=new pg.Client({host:socket,database:db,user:'hft_r1_p3_employee_np_login'});
try{
 await c.connect();
 await assert.rejects(()=>assertEmployeeP3Catalog(c,{db,oid}),/HF111_CATALOG_DENIED/);
 for(const sql of ["SELECT * FROM hft.item","SELECT * FROM hft.supplier","UPDATE hft.supplier SET legal_name='bad'","SELECT hft.p3_decide_apply_nonemployee_v1('{}'::jsonb,'{}'::jsonb)","SET ROLE hft_r1_p3_master_runtime"])await assert.rejects(()=>c.query(sql),/permission denied/);
}finally{await c.end();}
console.log('HF112_AUTHENTICATED_GOVERNED_MASTERS_PG18=PASS; actual signed employee transport, supplier create/edit/activate, item description create/edit, name search, exact UOM preservation, independent review, role/scope, self-approval/replay/direct writer denial; old profile body rejected');
