import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {generateKeyPairSync,randomUUID} from 'node:crypto';
import pg from 'pg';
import {issueEmployeeCookie,readEmployeeSession} from '../../lib/hft/live/employee-login-session.ts';
import {grnWorkflowProfileAdmitted} from '../../lib/hft/live/employee-login-profile.ts';
import {admitGrnWorkflowCatalog,executeGrnWorkflowOnConnection} from '../../lib/hft/stores/grn-workflow-gateway.ts';
import {prepareGrnRequest} from '../../lib/hft/stores/grn-request-service.ts';
import {assertReceivingReadback,receivingWrites} from '../../lib/hft/stores/receiving-contract.ts';
import {assertCommittedGrnReadback} from '../../lib/hft/stores/grn-workflow-contract.ts';
import {assertReceiptSourceBatch} from '../../lib/hft/stores/receipt-source-contract.ts';
const {db,oid,socket}=JSON.parse(readFileSync(0,'utf8'));assert.match(db,/^hft_r1_disposable_hf109_[a-f0-9]{8}$/);assert.match(socket,/\/hf118-receiving-[^/]+\/socket$/);assert.match(oid,/^[0-9]+$/);
const keys=generateKeyPairSync('ed25519'),e={NODE_ENV:'production',VERCEL_ENV:'preview',HFT_ENVIRONMENT:'retained-stores-nonproduction',HFT_AUTH_SOURCE:'verified',HFT_OPERATIONS_SOURCE:'database',HFT_LIVE_POSTING_ENABLED:'false',HFT_EMPLOYEE_LOGIN_PROFILE:'HFT_R1_CANONICAL_EMPLOYEE_LOGIN_V1',HFT_EMPLOYEE_LOGIN_SOURCE_COMMIT:'a'.repeat(40),VERCEL_GIT_COMMIT_SHA:'a'.repeat(40),HFT_EMPLOYEE_LOGIN_ADMISSION_SHA256:'b'.repeat(64),HFT_ROLE_ASSIGNMENT_RUNTIME_PROFILE:'HFT_R1_APP_ROLES_RETAINED_NP_077_V1',HFT_ROLE_RESOURCE_PROJECT:'wandering-cake-50222227',HFT_ROLE_RESOURCE_BRANCH:'br-shiny-night-b3qgsj8t',HFT_ROLE_PG_DATABASE:'hft_r1_retained_masters_np077',HFT_ROLE_PG_SERVER_VERSION_NUM:'180007',HFT_SESSION_ISSUER:'hft-r1-employee-v1',HFT_SESSION_AUDIENCE:'hft-r1-canonical-employee-v1',HFT_PUBLIC_ORIGIN:'https://fixture.example.invalid',HFT_HF102_QR_MEDIA_PROFILE:'HFT_R1_QR_MEDIA_RETAINED_V1',HFT_HF102_QR_MEDIA_PG_LOGIN:'hft_r1_qr_media_np_login',HFT_HF102_QR_MEDIA_ADMISSION_SHA256:'c'.repeat(64),HFT_HF105_GRN_PROFILE:'HFT_R1_GRN_QC_RETAINED_V1',HFT_HF105_GRN_PG_LOGIN:'hft_r1_grn_workflow_np_login',HFT_HF105_GRN_ADMISSION_SHA256:'d'.repeat(64),HFT_HF106_RECEIVING_PROFILE:'HFT_R1_RECEIVING_FRAGMENTS_V1',HFT_HF106_RECEIVING_ADMISSION_SHA256:'e'.repeat(64),HFT_HF107_RECEIPT_SOURCE_PROFILE:'HFT_R1_TYPED_RECEIPT_SOURCE_V1',HFT_HF107_RECEIPT_SOURCE_ADMISSION_SHA256:'f'.repeat(64),HFT_HF108_RECEIPT_EVOLUTION_PROFILE:'HFT_R1_RECEIPT_EVOLUTION_V1',HFT_HF108_RECEIPT_EVOLUTION_ADMISSION_SHA256:'d'.repeat(64),HFT_LIVE_R1_SESSION_ED25519_PRIVATE_KEY_PEM:keys.privateKey.export({format:'pem',type:'pkcs8'}).toString(),HFT_SESSION_ED25519_PUBLIC_KEY_PEM:keys.publicKey.export({format:'pem',type:'spki'}).toString()};

delete e.HFT_HF102_QR_MEDIA_PROFILE;delete e.HFT_HF102_QR_MEDIA_ADMISSION_SHA256;delete e.HFT_HF102_QR_MEDIA_PG_LOGIN;
assert.ok(grnWorkflowProfileAdmitted(e));assert.equal(grnWorkflowProfileAdmitted({...e,HFT_HF108_RECEIPT_EVOLUTION_ADMISSION_SHA256:undefined}),false);
const scope={legalEntityId:'HF102-HFT',siteId:'HF102-SITE',warehouseId:'HF102-WH'};
function request(who,version=1){const employeeId='HF102-'+who;const cookie=issueEmployeeCookie(e,{...scope,employeeId,subject:employeeId+'-SUB',personId:employeeId+'-PERSON',employeeVersion:1,loginVersion:version,fullName:'Synthetic actor',email:'actor@example.invalid',assignments:[]}).split(';')[0];return new Request(e.HFT_PUBLIC_ORIGIN+'/api/hft/grn-workflow',{method:'POST',headers:{origin:e.HFT_PUBLIC_ORIGIN,'sec-fetch-site':'same-origin',cookie}});}
async function operation(p,who='OWNER',warehouse=scope.warehouseId,version=1){
 const actor=readEmployeeSession(request(who,version),e);
 const {warehouseId,payload}=prepareGrnRequest({...p,warehouseId:warehouse});
 const c=new pg.Client({host:socket,database:db,user:'hft_r1_grn_workflow_np_login',connectionTimeoutMillis:3000,statement_timeout:15000});
 try{await c.connect();return await executeGrnWorkflowOnConnection(c,actor,warehouseId,payload,()=>admitGrnWorkflowCatalog(c,e,{db,oid}));}finally{await c.end();}
}
const cmd=(action,fields)=>({action,requestId:randomUUID(),reason:'Synthetic application transport',evidenceSha256:'b'.repeat(64),...fields});
async function change(p,who){
 const result=await operation(p,who);
 const observed=await operation({action:'READ_RECEIVING_REQUEST',requestId:p.requestId},who);
 const current=result.invoiceId?await operation({action:'READ_INVOICE_ADMISSION',invoiceId:result.invoiceId},who):await operation({action:'READ_FRAGMENTS',grnId:result.grnId},who);
 assert.ok(receivingWrites.includes(p.action));assertReceivingReadback(p,result,observed,current);return result;
}
const input=cmd('SUBMIT_INVOICE',{supplierId:'SUP1',invoiceNumber:'INV-FIX118',invoiceDate:'2026-11-01',lines:[{itemCode:'PART1',productVersion:'V1',uom:'mL',quantity:'3'}]});
await assert.rejects(()=>operation(input,'QC'),/HF106_|HF105_/);
await assert.rejects(()=>operation({...input,lines:[{...input.lines[0],uom:'ML'}]},'BUYER'),/HF106_|HF105_/);
await assert.rejects(()=>operation({...input,actorSubject:'forged'},'BUYER'));
const inv=await change(input,'BUYER');assert.equal(inv.invoiceStatus,'HOLD');
await assert.rejects(()=>operation(cmd('VERIFY_INVOICE',{invoiceId:inv.invoiceId,confirm:true}),'BUYER'),/HF106_|HF105_/);
await change(cmd('VERIFY_INVOICE',{invoiceId:inv.invoiceId,confirm:true}),'OWNER');
const invoice=await operation({action:'READ_INVOICE_ADMISSION',invoiceId:inv.invoiceId},'BUYER');assert.equal(invoice.lines[0].uom,'mL');assert.equal(invoice.verified,true);
const draft=cmd('CREATE_GRN',{invoiceId:inv.invoiceId,physicalReceiptId:'FIX118-DELIVERY',lines:[{invoiceLineId:invoice.lines[0].invoiceLineId,productVersion:'V1',quantity:'3'}]});
const grn=await operation(draft,'BUYER'),again=await operation({action:'READ_REQUEST',requestId:draft.requestId},'BUYER'),doc=await operation({action:'READ_GRN',grnId:grn.grnId},'BUYER');assertCommittedGrnReadback(draft,grn,again,doc);
const ins=await change(cmd('INSPECT_FRAGMENT',{grnId:grn.grnId,lineNo:1,fragmentKey:'F1',quantity:'3',batchNo:'',serialNo:'',result:'PASS',evidenceReference:'QC-FIX118'}),'QC');
const step={fragmentId:ins.fragmentId,expectedInspectionId:ins.inspectionId,confirm:true};
await assert.rejects(()=>operation(cmd('CHECK_FRAGMENT',step),'QC'),/HF106_|HF105_/);
await change(cmd('CHECK_FRAGMENT',step),'CHECKER');await change(cmd('RELEASE_FRAGMENT',step),'OWNER');
const source=cmd('ISSUE_RECEIPT_SOURCE',{grnId:grn.grnId,confirm:true,fragments:[{fragmentId:ins.fragmentId,expectedInspectionId:ins.inspectionId,leafLocationId:'BIN1'}]});
const saved=await operation(source),fresh=await operation({action:'READ_RECEIPT_SOURCE',requestId:source.requestId});
assertReceiptSourceBatch(saved,scope,source.requestId);assert.deepEqual(fresh,saved);assert.equal(saved.receipts[0].request.uom,'mL');assert.equal(saved.postingAuthorized,false);assert.equal(saved.stockChanged,false);
await assert.rejects(()=>operation({action:'READ_RECEIPT_SOURCE',requestId:source.requestId},'OWNER','OTHER-WH'),/HF10[1578]_/);
await assert.rejects(()=>operation({action:'READ_RECEIPT_SOURCE',requestId:source.requestId},'OWNER',scope.warehouseId,2),/HF101_EMPLOYEE_SESSION_DENIED/);
const c=new pg.Client({host:socket,database:db,user:'hft_r1_grn_workflow_np_login'});try{await c.connect();await assert.rejects(()=>c.query('SELECT * FROM hft.grn'),/permission denied/);await assert.rejects(()=>c.query('SET ROLE hft_r1_grn_workflow_owner'),/permission denied/);await assert.rejects(()=>c.query("SELECT hft.ops_a2_post_stock_command_v2('{}','{}')"),/permission denied/);}finally{await c.end();}
console.log('HF118_AUTHENTICATED_RECEIVING_TRANSPORT=PASS; actual signed HF101 cookie, native catalog and transaction, invoice/GRN/QC/release/receipt readback, literal mL, stale scope/identity and direct access denied');
