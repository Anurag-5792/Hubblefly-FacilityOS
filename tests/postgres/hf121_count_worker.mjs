import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {generateKeyPairSync,randomUUID} from 'node:crypto';
import pg from 'pg';
import {issueEmployeeCookie} from '../../lib/hft/live/employee-login-session.ts';
import {employeeCountProfileAdmitted} from '../../lib/hft/live/employee-login-profile.ts';
import {prepareEmployeeCount} from '../../lib/hft/stores/employee-count-proof.ts';
import {admitEmployeeCountCatalog,executeEmployeeCount} from '../../lib/hft/stores/employee-count-backend.ts';
const {db,oid,socket,key,countSession,stockEpoch}=JSON.parse(readFileSync(0,'utf8'));
assert.match(db,/^hft_r1_disposable_hf109_[a-f0-9]{8}$/);assert.match(socket,/\/hf121-inventory-[^/]+\/socket$/);assert.match(oid,/^[0-9]+$/);
const keys=generateKeyPairSync('ed25519'),e={NODE_ENV:'production',VERCEL_ENV:'preview',HFT_ENVIRONMENT:'retained-stores-nonproduction',HFT_AUTH_SOURCE:'verified',HFT_OPERATIONS_SOURCE:'database',HFT_LIVE_POSTING_ENABLED:'false',HFT_EMPLOYEE_LOGIN_PROFILE:'HFT_R1_CANONICAL_EMPLOYEE_LOGIN_V1',HFT_EMPLOYEE_LOGIN_SOURCE_COMMIT:'a'.repeat(40),VERCEL_GIT_COMMIT_SHA:'a'.repeat(40),HFT_EMPLOYEE_LOGIN_ADMISSION_SHA256:'b'.repeat(64),HFT_ROLE_ASSIGNMENT_RUNTIME_PROFILE:'HFT_R1_APP_ROLES_RETAINED_NP_077_V1',HFT_ROLE_RESOURCE_PROJECT:'wandering-cake-50222227',HFT_ROLE_RESOURCE_BRANCH:'br-shiny-night-b3qgsj8t',HFT_ROLE_PG_DATABASE:'hft_r1_retained_masters_np077',HFT_ROLE_PG_SERVER_VERSION_NUM:'180007',HFT_SESSION_ISSUER:'hft-r1-employee-v1',HFT_SESSION_AUDIENCE:'hft-r1-canonical-employee-v1',HFT_PUBLIC_ORIGIN:'https://fixture.example.invalid',HFT_HF102_QR_MEDIA_PROFILE:'HFT_R1_QR_MEDIA_RETAINED_V1',HFT_HF102_QR_MEDIA_PG_LOGIN:'hft_r1_qr_media_np_login',HFT_HF102_QR_MEDIA_ADMISSION_SHA256:'c'.repeat(64),HFT_HF105_GRN_PROFILE:'HFT_R1_GRN_QC_RETAINED_V1',HFT_HF105_GRN_PG_LOGIN:'hft_r1_grn_workflow_np_login',HFT_HF105_GRN_ADMISSION_SHA256:'d'.repeat(64),HFT_HF106_RECEIVING_PROFILE:'HFT_R1_RECEIVING_FRAGMENTS_V1',HFT_HF106_RECEIVING_ADMISSION_SHA256:'e'.repeat(64),HFT_HF107_RECEIPT_SOURCE_PROFILE:'HFT_R1_TYPED_RECEIPT_SOURCE_V1',HFT_HF107_RECEIPT_SOURCE_ADMISSION_SHA256:'f'.repeat(64),HFT_HF108_RECEIPT_EVOLUTION_PROFILE:'HFT_R1_RECEIPT_EVOLUTION_V1',HFT_HF108_RECEIPT_EVOLUTION_ADMISSION_SHA256:'d'.repeat(64),HFT_LIVE_R1_SESSION_ED25519_PRIVATE_KEY_PEM:keys.privateKey.export({format:'pem',type:'pkcs8'}).toString(),HFT_SESSION_ED25519_PUBLIC_KEY_PEM:keys.publicKey.export({format:'pem',type:'spki'}).toString()};
Object.assign(e,{HFT_EMPLOYEE_COUNT_PROFILE:'HFT_R1_EMPLOYEE_COUNT_V1',HFT_PROVIDER_POSTING_CATALOG_PROFILE:'HFT_R1_POSTING_CATALOG_V1',HFT_PROVIDER_POSTING_SECRET_CATALOG_SHA256:'a'.repeat(64),HFT_EMPLOYEE_COUNT_PG_LOGIN:'hft_r1_stores_np_login',HFT_EMPLOYEE_COUNT_ADMISSION_SHA256:'b'.repeat(64),HFT_EMPLOYEE_COUNT_DEPENDENCY_SHA256:'c'.repeat(64),HFT_P0_STORES_KEY_BASE64:Buffer.from(key,'hex').toString('base64'),HFT_P0_STORES_KEY_VERSION:'1'});
assert.ok(employeeCountProfileAdmitted(e));assert.equal(employeeCountProfileAdmitted({...e,HFT_EMPLOYEE_COUNT_ADMISSION_SHA256:undefined}),false);
const scope={legalEntityId:'HF102-HFT',siteId:'HF102-SITE',warehouseId:'HF102-WH'};
function request(who,version=1){const employeeId='HF102-'+who;const cookie=issueEmployeeCookie(e,{...scope,employeeId,subject:employeeId+'-SUB',personId:employeeId+'-PERSON',employeeVersion:1,loginVersion:version,fullName:'Synthetic actor',email:'actor@example.invalid',assignments:[]}).split(';')[0];return new Request(e.HFT_PUBLIC_ORIGIN+'/api/hft/employee-count',{method:'POST',headers:{origin:e.HFT_PUBLIC_ORIGIN,'sec-fetch-site':'same-origin',cookie}});}
const local={...e,HFT_PROVIDER_POSTING_CATALOG_PROFILE:undefined,HFT_PROVIDER_POSTING_SECRET_CATALOG_SHA256:undefined};
const payload={contractVersion:'HFT-R1-STORES-P0-PREPARE-V1',kind:'COUNT',requestId:randomUUID(),...scope,itemCode:'PART1',productVersion:'V1',controlType:'NONE',quantity:'2',uom:'mL',serialNo:'',batchNo:'',leafLocationId:'BIN1',sessionId:countSession,stockEpoch,lineId:'LINE-APP-COUNT',condition:'GOOD',inventoryState:'LOOSE',evidenceId:'FIXTURE-APP-COUNT'};
const pool=new pg.Pool({host:socket,database:db,user:'hft_r1_stores_np_login',max:1,connectionTimeoutMillis:3000,statement_timeout:15000});
let pin;
async function admit(c){const digest=await admitEmployeeCountCatalog(c,local,{db,oid,provider:false});pin??=digest;assert.equal(digest,pin);}
const envelope=prepareEmployeeCount(request('POSTER'),e,payload);
try{
 await assert.rejects(()=>executeEmployeeCount(()=>pool.connect(),{...envelope,mac:'0'.repeat(64)},admit),/HF121_SESSION_MAC_DENIED/);
 await assert.rejects(()=>executeEmployeeCount(()=>pool.connect(),prepareEmployeeCount(request('POSTER',2),e,payload),admit),/HF101_EMPLOYEE_SESSION_DENIED/);
 await assert.rejects(()=>executeEmployeeCount(()=>pool.connect(),prepareEmployeeCount(request('OWNER'),e,payload),admit),/HF121_CURRENT_COUNT_ROLE_DENIED/);
 await assert.rejects(()=>executeEmployeeCount(()=>pool.connect(),prepareEmployeeCount(request('POSTER'),e,{...payload,uom:'ML'}),admit),/HF109_CANONICAL_UOM_MISMATCH/);
 const result=await executeEmployeeCount(()=>pool.connect(),envelope,admit);
 assert.equal(result.state,'COUNT_OBSERVATION_COMMITTED');assert.equal(result.stockChanged,false);assert.equal(result.referenceQuantity,'2.5');assert.equal(result.variance,'-0.5');
 await assert.rejects(()=>executeEmployeeCount(()=>pool.connect(),envelope,admit),/duplicate key/);
 const c=await pool.connect();try{
 await assert.rejects(()=>c.query('SELECT * FROM hft.stock_entry'),/permission denied/);
 await assert.rejects(()=>c.query("SELECT hft.ops_a2_post_stock_command_v2('{}','{}')"),/permission denied/);
 await assert.rejects(()=>c.query('SET ROLE hft_r1_posting_owner'),/permission denied/);
 }finally{c.release(true);}
 console.log('HF121_AUTHENTICATED_COUNT_TRANSPORT=PASS; signed COUNT and original proof readback, variance evidence only; forged/stale/owner/wrong UOM/replay/direct write denied');
}finally{await pool.end();}
