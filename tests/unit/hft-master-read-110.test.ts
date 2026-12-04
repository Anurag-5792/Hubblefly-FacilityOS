import test from 'node:test';
import assert from 'node:assert/strict';
import {validateMasterRead,validateMasterReadResult} from '../../lib/hft/live/master-read-contract.ts';
import {employeeLoginPathAdmitted,MASTER_READ_PROFILE,EMPLOYEE_LOGIN_PROFILE,EMPLOYEE_LOGIN_ISSUER,EMPLOYEE_LOGIN_AUDIENCE} from '../../lib/hft/live/employee-login-profile.ts';
const q={kind:'ITEM',warehouseId:'WH-A',query:'',after:'',recordId:''} as const;
test('strict reader request and literal row readback',()=>{
 assert.deepEqual(validateMasterRead(q),q);
 assert.throws(()=>validateMasterRead({...q,actor:'forged'}));
 assert.throws(()=>validateMasterRead({...q,recordId:'X',after:'Y'}));
 assert.throws(()=>validateMasterRead({...q,kind:'UPDATE'}));
 assert.throws(()=>validateMasterRead({...q,kind:['ITEM']}));
 const result={kind:'ITEM',legalEntityId:'ENTITY-A',siteId:'SITE-A',warehouseId:'WH-A',rows:[{code:'TEST-ITEM',name:null,uom:'Each',tracking:'BATCH',parent:null,active:true,revision:'1'}]};
 assert.equal(validateMasterReadResult(result,q,'ENTITY-A','SITE-A').rows[0].uom,'Each');
 assert.throws(()=>validateMasterReadResult(result,q,'OTHER','SITE-A'));
});
test('new read routes admitted only by the explicit compatible profile, stock and writes remain closed',()=>{
 const env={NODE_ENV:'production',VERCEL_ENV:'preview',HFT_ENVIRONMENT:'retained-stores-nonproduction',HFT_AUTH_SOURCE:'verified',HFT_OPERATIONS_SOURCE:'database',HFT_LIVE_POSTING_ENABLED:'false',HFT_EMPLOYEE_LOGIN_PROFILE:EMPLOYEE_LOGIN_PROFILE,HFT_EMPLOYEE_LOGIN_SOURCE_COMMIT:'a'.repeat(40),VERCEL_GIT_COMMIT_SHA:'a'.repeat(40),HFT_EMPLOYEE_LOGIN_ADMISSION_SHA256:'b'.repeat(64),HFT_ROLE_ASSIGNMENT_RUNTIME_PROFILE:'HFT_R1_APP_ROLES_RETAINED_NP_077_V1',HFT_ROLE_RESOURCE_PROJECT:'wandering-cake-50222227',HFT_ROLE_RESOURCE_BRANCH:'br-shiny-night-b3qgsj8t',HFT_ROLE_PG_DATABASE:'hft_r1_retained_masters_np077',HFT_ROLE_PG_SERVER_VERSION_NUM:'180007',HFT_SESSION_ISSUER:EMPLOYEE_LOGIN_ISSUER,HFT_SESSION_AUDIENCE:EMPLOYEE_LOGIN_AUDIENCE};
 const e={...env,HFT_EMPLOYEE_MASTER_READ_PROFILE:MASTER_READ_PROFILE};
 assert.equal(employeeLoginPathAdmitted('/masters/catalog','GET',env),false);
 assert.equal(employeeLoginPathAdmitted('/masters/catalog','GET',e),true);
 assert.equal(employeeLoginPathAdmitted('/api/hft/masters/catalog','POST',e),true);
 for(const p of ['/api/hft/masters','/api/hft/masters/decision','/api/hft/stores/receive','/api/hft/stores/post'])assert.equal(employeeLoginPathAdmitted(p,'POST',e),false);
 assert.equal(employeeLoginPathAdmitted('/api/hft/masters/catalog','POST',{...e,HFT_LIVE_POSTING_ENABLED:'true'}),false);
 assert.equal(employeeLoginPathAdmitted('/api/hft/masters/catalog','POST',{...e,VERCEL_ENV:'production'}),false);
});

import {MASTER_READ_BODY,MASTER_READ_DESCRIPTION_BODY,assertMasterReadCatalog} from '../../lib/hft/live/master-read-admission.ts';
import type {RoleSqlClient} from '../../lib/hft/roles/role-postgres.ts';
test('reader description version is exact and fail-closed across profiles',async()=>{
 const make=(body:string)=>({query:async()=>({rows:[{body,safe:true,executable:true,grantable:false}]})}) as unknown as RoleSqlClient;
 await assertMasterReadCatalog(make(MASTER_READ_BODY),true);
 await assertMasterReadCatalog(make(MASTER_READ_DESCRIPTION_BODY),true,true);
 await assert.rejects(()=>assertMasterReadCatalog(make(MASTER_READ_DESCRIPTION_BODY),true),/HF110_READ_CATALOG_DENIED/);
 await assert.rejects(()=>assertMasterReadCatalog(make(MASTER_READ_BODY),true,true),/HF110_READ_CATALOG_DENIED/);
});
