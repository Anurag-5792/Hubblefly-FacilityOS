import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {generateKeyPairSync} from 'node:crypto';
import {issueEmployeeCookie} from '../../lib/hft/live/employee-login-session.ts';
import {prepareEmployeeP3Call} from '../../lib/hft/live/employee-p3-proof.ts';
const {actor,raw,key,decisionKey}=JSON.parse(readFileSync(0,'utf8'));
const kp=generateKeyPairSync('ed25519');
const e={NODE_ENV:'production',VERCEL_ENV:'preview',HFT_ENVIRONMENT:'retained-stores-nonproduction',HFT_AUTH_SOURCE:'verified',HFT_OPERATIONS_SOURCE:'database',HFT_LIVE_POSTING_ENABLED:'false',
 HFT_EMPLOYEE_LOGIN_PROFILE:'HFT_R1_CANONICAL_EMPLOYEE_LOGIN_V1',HFT_EMPLOYEE_LOGIN_SOURCE_COMMIT:'a'.repeat(40),VERCEL_GIT_COMMIT_SHA:'a'.repeat(40),HFT_EMPLOYEE_LOGIN_ADMISSION_SHA256:'b'.repeat(64),
 HFT_ROLE_ASSIGNMENT_RUNTIME_PROFILE:'HFT_R1_APP_ROLES_RETAINED_NP_077_V1',HFT_ROLE_RESOURCE_PROJECT:'wandering-cake-50222227',HFT_ROLE_RESOURCE_BRANCH:'br-shiny-night-b3qgsj8t',HFT_ROLE_PG_DATABASE:'hft_r1_retained_masters_np077',HFT_ROLE_PG_SERVER_VERSION_NUM:'180007',
 HFT_SESSION_ISSUER:'hft-r1-employee-v1',HFT_SESSION_AUDIENCE:'hft-r1-canonical-employee-v1',HFT_PUBLIC_ORIGIN:'https://fixture.example.invalid',HFT_EMPLOYEE_P3_PROFILE:'HFT_R1_CANONICAL_EMPLOYEE_P3_V1',HFT_EMPLOYEE_P3_ADMISSION_SHA256:'c'.repeat(64),
 HFT_LIVE_R1_SESSION_ED25519_PRIVATE_KEY_PEM:kp.privateKey.export({format:'pem',type:'pkcs8'}).toString(),HFT_SESSION_ED25519_PUBLIC_KEY_PEM:kp.publicKey.export({format:'pem',type:'spki'}).toString(),
 HFT_P3_SIGNING_KEY_BASE64:Buffer.from(key,'hex').toString('base64'),HFT_P3_SIGNING_KEY_VERSION:'1',HFT_P3_DECISION_SIGNING_KEY_BASE64:Buffer.from(decisionKey,'hex').toString('base64'),HFT_P3_DECISION_SIGNING_KEY_VERSION:'1'};
const cookie=issueEmployeeCookie(e,{...actor,fullName:'Synthetic actor',email:'actor@example.invalid',assignments:[]}).split(';')[0];
const request=(headers)=>new Request(e.HFT_PUBLIC_ORIGIN+'/api/hft/employee-master',{method:'POST',headers:{origin:e.HFT_PUBLIC_ORIGIN,'sec-fetch-site':'same-origin',...headers}});
const req=request({cookie});
assert.throws(()=>prepareEmployeeP3Call(request({}),e,raw));
assert.throws(()=>prepareEmployeeP3Call(request({cookie,'x-user-id':'FORGED'}),e,raw));
assert.throws(()=>prepareEmployeeP3Call(req,{...e,HFT_EMPLOYEE_P3_PROFILE:undefined},raw));
assert.throws(()=>prepareEmployeeP3Call(req,e,{...raw,actor:'FORGED'}));
console.log(JSON.stringify(prepareEmployeeP3Call(req,e,raw)));
