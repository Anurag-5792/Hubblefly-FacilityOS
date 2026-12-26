import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {generateKeyPairSync,randomUUID} from 'node:crypto';
import pg from 'pg';
import {issueEmployeeCookie} from '../../lib/hft/live/employee-login-session.ts';
import {prepareEmployeeP3Call} from '../../lib/hft/live/employee-p3-proof.ts';
import {assertEmployeeP3Catalog,employeeP3CatalogSql} from '../../lib/hft/live/employee-p3-admission.ts';
import {executeEmployeeP3OnConnection} from '../../lib/hft/live/employee-p3-backend.ts';
const {actors,key,decisionKey,db,oid,socket}=JSON.parse(readFileSync(0,'utf8'));
assert.match(db,/^hft_r1_disposable_hf109_[a-f0-9]{8}$/);assert.match(socket,/\/hf111-app-socket-/);
const kp=generateKeyPairSync('ed25519'),e={NODE_ENV:'production',VERCEL_ENV:'preview',HFT_ENVIRONMENT:'retained-stores-nonproduction',HFT_AUTH_SOURCE:'verified',HFT_OPERATIONS_SOURCE:'database',HFT_LIVE_POSTING_ENABLED:'false',HFT_EMPLOYEE_LOGIN_PROFILE:'HFT_R1_CANONICAL_EMPLOYEE_LOGIN_V1',HFT_EMPLOYEE_LOGIN_SOURCE_COMMIT:'a'.repeat(40),VERCEL_GIT_COMMIT_SHA:'a'.repeat(40),HFT_EMPLOYEE_LOGIN_ADMISSION_SHA256:'b'.repeat(64),HFT_ROLE_ASSIGNMENT_RUNTIME_PROFILE:'HFT_R1_APP_ROLES_RETAINED_NP_077_V1',HFT_ROLE_RESOURCE_PROJECT:'wandering-cake-50222227',HFT_ROLE_RESOURCE_BRANCH:'br-shiny-night-b3qgsj8t',HFT_ROLE_PG_DATABASE:'hft_r1_retained_masters_np077',HFT_ROLE_PG_SERVER_VERSION_NUM:'180007',HFT_SESSION_ISSUER:'hft-r1-employee-v1',HFT_SESSION_AUDIENCE:'hft-r1-canonical-employee-v1',HFT_PUBLIC_ORIGIN:'https://fixture.example.invalid',HFT_EMPLOYEE_P3_PROFILE:'HFT_R1_CANONICAL_EMPLOYEE_P3_V1',HFT_EMPLOYEE_P3_ADMISSION_SHA256:'c'.repeat(64),HFT_LIVE_R1_SESSION_ED25519_PRIVATE_KEY_PEM:kp.privateKey.export({format:'pem',type:'pkcs8'}).toString(),HFT_SESSION_ED25519_PUBLIC_KEY_PEM:kp.publicKey.export({format:'pem',type:'spki'}).toString(),HFT_P3_SIGNING_KEY_BASE64:Buffer.from(key,'hex').toString('base64'),HFT_P3_SIGNING_KEY_VERSION:'1',HFT_P3_DECISION_SIGNING_KEY_BASE64:Buffer.from(decisionKey,'hex').toString('base64'),HFT_P3_DECISION_SIGNING_KEY_VERSION:'1'};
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

async function invoke(action,payload,who='MAKER'){
 const env=prepareEmployeeP3Call(requests[who],e,{action,payload});
 const c=new pg.Client({host:socket,database:db,user:'hft_r1_p3_employee_np_login',connectionTimeoutMillis:3000,statement_timeout:10000});
 try{await c.connect();return await executeEmployeeP3OnConnection(c,env,async()=>{let digest;try{digest=await assertEmployeeP3Catalog(c,{db,oid});}catch(err){await diagnose(c);throw err;}nativePin??=digest;assert.equal(digest,nativePin);});}
 finally{await c.end();}
}
const scope={legalEntityId:'FIX111',siteId:'SITE1',warehouseId:'WH1'};
const read=(intent,who='MAKER',recordId)=>invoke('READ',{intent,kind:'EMPLOYEE',...scope,search:'',...(recordId?{recordId}:{})},who);
const current=await read('GET','MAKER','EMP111');assert.equal(current.records[0].version,3);
for(const [op,revision,values] of [['CREATE',0,{fullName:'Synthetic transport employee',department:'QA',designation:'Operator',siteId:'SITE1'}],['EDIT',1,{fullName:'Synthetic transport employee',department:'QA',designation:'Technician',siteId:'SITE1'}],['ACTIVATE',2,{}]]){
 const requestId=randomUUID(),recordId='UI111',expectedVersion=String(revision);
 const p={contractVersion:'HFT-R1-P3-MASTER-V1',requestId,kind:'EMPLOYEE',operation:op,...scope,recordId,expectedVersion,reason:'Synthetic mounted transport qualification',values};
 const out=await invoke('SUBMIT',p);assert.equal(out.requestId,requestId);
 assert.ok((await read('REQUESTS')).records.some(x=>x.request_id===requestId&&x.state==='PENDING_APPROVAL'));
 const row=(await read('REVIEW_QUEUE','REVIEWER')).records.find(x=>x.request_id===requestId);assert.ok(row);
 const d={decisionVersion:'HFT-R1-P3-EMPLOYEE-DECISION-V1',requestId,requestPayloadSha256:row.payload_sha256,recordId,expectedVersion,policyRevision:row.policy_revision,decision:'APPROVED',evidenceSha256:'e'.repeat(64),reason:'Synthetic independent reviewer',...scope};
 await assert.rejects(()=>invoke('DECIDE',d),/P3_ELIGIBLE_INDEPENDENT_PERSON_REQUIRED/);
 const applied=await invoke('DECIDE',d,'REVIEWER');assert.equal(applied.version,String(revision+1));
 const reread=(await read('GET','MAKER',recordId)).records[0];assert.equal(Number(reread.version),revision+1);assert.equal(reread.active,op==='ACTIVATE');
}
await assert.rejects(()=>invoke('BIND',{requestId:randomUUID(),kind:'EMPLOYEE',...scope,recordId:'UI111',expectedVersion:'3',reason:'No admitted target evidence'}),/HF111_TARGET_PERSON_EVIDENCE_REQUIRED/);
console.log('HF111_APPLICATION_TRANSPORT_PG18=PASS; actual application connection catalog, signed HF101 cookies, OPEN_READ fence, create/edit/activate, independent decision, committed reads, missing evidence denied');
