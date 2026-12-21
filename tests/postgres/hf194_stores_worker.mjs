import assert from 'node:assert/strict';
import {generateKeyPairSync,randomUUID} from 'node:crypto';
import fs from 'node:fs';
import pg from 'pg';
import {admitInventoryCatalog,executeInventoryOnPool} from '../../lib/hft/stores/phase1-inventory-backend.ts';
import {parseInventoryCommand} from '../../lib/hft/stores/phase1-inventory-contract.ts';
import {admitPhase1Catalog,executePhase1OnPool} from '../../lib/hft/live/phase1-direct-backend.ts';
import {parsePhase1Command} from '../../lib/hft/live/phase1-direct-contract.ts';
import {issueEmployeeCookie,readEmployeeSession} from '../../lib/hft/live/employee-login-session.ts';
const fixture=JSON.parse(fs.readFileSync(0,'utf8')),target={db:fixture.db,oid:fixture.oid,provider:false};
const pool=new pg.Pool({host:fixture.socket,user:'hft_r1_phase1_inventory_np_login',database:fixture.db,max:1});
const adminPool=new pg.Pool({host:fixture.socket,user:'hft_r1_phase1_np_login',database:fixture.db,max:1});
const identity=new pg.Pool({host:fixture.socket,user:'hf101_gateway',database:fixture.db,max:1});
const {privateKey,publicKey}=generateKeyPairSync('ed25519'),commit=process.env.GITHUB_SHA??'a'.repeat(40);
const env={NODE_ENV:'production',VERCEL_ENV:'preview',HFT_ENVIRONMENT:'retained-stores-nonproduction',HFT_AUTH_SOURCE:'verified',HFT_OPERATIONS_SOURCE:'database',HFT_LIVE_POSTING_ENABLED:'false',HFT_EMPLOYEE_LOGIN_PROFILE:'HFT_R1_CANONICAL_EMPLOYEE_LOGIN_V1',HFT_EMPLOYEE_LOGIN_SOURCE_COMMIT:commit,VERCEL_GIT_COMMIT_SHA:commit,HFT_EMPLOYEE_LOGIN_ADMISSION_SHA256:'b'.repeat(64),HFT_ROLE_ASSIGNMENT_RUNTIME_PROFILE:'HFT_R1_APP_ROLES_RETAINED_NP_077_V1',HFT_ROLE_RESOURCE_PROJECT:'wandering-cake-50222227',HFT_ROLE_RESOURCE_BRANCH:'br-shiny-night-b3qgsj8t',HFT_ROLE_PG_DATABASE:'hft_r1_retained_masters_np077',HFT_ROLE_PG_SERVER_VERSION_NUM:'180007',HFT_SESSION_ISSUER:'hft-r1-employee-v1',HFT_SESSION_AUDIENCE:'hft-r1-canonical-employee-v1',HFT_PUBLIC_ORIGIN:'https://fixture.example.invalid',HFT_LIVE_R1_SESSION_ED25519_PRIVATE_KEY_PEM:privateKey.export({format:'pem',type:'pkcs8'}),HFT_SESSION_ED25519_PUBLIC_KEY_PEM:publicKey.export({format:'pem',type:'spki'})};
async function claim(email,subject){const r=await identity.query('SELECT hft_employee_login.employee_google_claim_v1($1,$2) AS c',[email,subject]);const cookie=issueEmployeeCookie(env,r.rows[0].c).split(';')[0];return readEmployeeSession(new Request(env.HFT_PUBLIC_ORIGIN+'/api/hft/phase1-inventory',{method:'POST',headers:{origin:env.HFT_PUBLIC_ORIGIN,cookie}}),env);}
const scope={hostEntity:'HF101-HFT',hostSite:'HF101-SITE',hostWarehouse:'HF101-WH'};
const admin=(actor,p)=>executePhase1OnPool(adminPool,actor,parsePhase1Command(p),c=>admitPhase1Catalog(c,env,target));
const call=(actor,p)=>executeInventoryOnPool(pool,actor,parseInventoryCommand(p),c=>admitInventoryCatalog(c,env,target));
const op=(action,code,extra={})=>({action,kind:'INVENTORY',code,requestId:randomUUID(),...scope,...extra});
const balances=async actor=>(await call(actor,{action:'BALANCES',...scope,query:'',locationId:'',after:''})).rows;
const account=async (actor,code,location,version='V1')=>{const rows=await balances(actor),r=rows.find(x=>x.code===code&&x.locationId===location&&x.productVersion===version&&x.bucket==='AVAILABLE'&&x.condition==='GOOD');assert.ok(r,JSON.stringify(rows));return r;};
const based=(action,a,quantity,extra={})=>op(action,a.code,{sourceAccountId:a.accountId,expectedVersion:a.accountVersion,uom:a.uom,quantity,...extra});
try{
 const owner=await claim('owner@example.invalid','10001');
 async function createShared(code,email,role,sub){
  const r=await admin(owner,{action:'CREATE_SHARED',kind:'EMPLOYEE',code,expectedVersion:'0',requestId:randomUUID(),...scope,fullName:'Synthetic '+code,department:'Operations',designation:'Fixture',email,homeEntity:'HF133-DD',homeLegalName:'Synthetic separate employer',homeSite:'EMPLOYMENT-ADMIN',ordinaryRole:role});
  assert.equal(r.durable,true);return claim(email,sub);
 }
 const manager=await createShared('HF133-MANAGER','hf133-manager@example.invalid','STORES_IN_CHARGE','13301');
 const hf158Contact={contactPerson:'Synthetic Contact',mobile:'+91 9999999999',email:'supplier@example.invalid',address:'Synthetic address\nSecond line',gstNumber:'06ABCDE1234F1Z9'};
 const ctx=await call(manager,{action:'CONTEXT'});
 assert.deepEqual(ctx.scopes[0].roles,['STORES_IN_CHARGE']);
 assert.equal(manager.legalEntityId,'HF133-DD');
 const supplier=await admin(manager,{action:'CREATE',kind:'SUPPLIER',code:'HF134-SUP',expectedVersion:'0',requestId:randomUUID(),...scope,legalName:'Synthetic invoice supplier',supplierContact:JSON.stringify(hf158Contact)});
 assert.deepEqual(supplier.after.contact,hf158Contact);
 const cat=await call(manager,{action:'CATALOG',...scope,query:'HF134-RECV'});
 assert.ok(cat.suppliers.some(s=>s.code==='HF134-SUP'));
 console.log('HF194 supplier and shared role OK');
 const invoice=(code,productVersion,lineNumber,quantity,uom='Nos')=>op('INVOICE_LINE',code,{productVersion,uom,quantity,supplierId:'HF134-SUP',invoiceNumber:'INV-134',invoiceDate:'2026-12-01',lineNumber});
 const invoiceReq=invoice('HF134-RECV','V1','1','7');
 const admitted=await call(manager,invoiceReq);assert.equal(admitted.durable,true);assert.equal(admitted.stockChanged,false);
 assert.deepEqual(await call(manager,invoiceReq),admitted);
 const receipt=(invoiceLineId,code,delivery,quantity,deliveredQuantity,batch='',serial='')=>op('RECEIVE',code,{invoiceLineId,productVersion:'V1',uom:'Nos',quantity,deliveredQuantity,physicalReceiptId:delivery,locationId:'BIN1',batch,serial,qcNote:quantity==='0'?'All delivered units rejected by visual inspection':'Physical QC recorded; accepted quantity observed'});
 const returnReq=(row,quantity,condition='GOOD')=>op('RETURN',row.code,{issueCommandId:row.issueCommandId,expectedVersion:row.accountVersion,expectedCustodyVersion:row.custodyVersion,uom:row.uom,quantity,condition,inspectionNote:'Actual synthetic returned condition'});
 const receive=(id,n,d)=>receipt(admitted.invoiceLineId,'HF134-RECV',id,n,d,'LOT-194');
 const rejected=await call(manager,receive('DEL-R','0','1'));
 assert.equal(rejected.stockChanged,false);
 const req=receive('DEL-A','5','6'),accepted=await call(manager,req);
 assert.equal(accepted.rejectedMicro,'1000000');
 assert.deepEqual(await call(manager,req),accepted);
 await assert.rejects(()=>call(manager,receive('DEL-X','3','3')),/HF134_RECEIPT_CEILING/);
 await call(manager,receive('DEL-B','2','2'));
 const stock=()=>account(manager,'HF134-RECV','BIN1');
 const a=await stock();assert.equal(a.quantityMicro,'7000000');
 console.log('HF194 invoice, rejection, partial QC, replay, final receipt OK');
 const out=based('ISSUE',a,'3',{recipientName:'Synthetic Recipient',purpose:'Fixture',workOrderId:''});
 const issued=await call(manager,out);
 assert.equal((await stock()).quantityMicro,'4000000');
 assert.deepEqual(await call(manager,out),issued);
 const held=async()=>(await call(manager,{action:'CUSTODY',...scope,query:'Synthetic Recipient',after:''})).rows.find(x=>x.issueCommandId===issued.commandId);
 const first=await held();assert.equal(first.outstandingMicro,'3000000');
 await call(manager,returnReq(first,'1'));
 await assert.rejects(()=>call(manager,returnReq(first,'1')),/HF135_CUSTODY_STALE/);
 for(const condition of ['DAMAGED','QUARANTINE']){
  const result=await call(manager,returnReq(await held(),'1',condition));
  assert.equal(result.movements[1].bucket,condition);
 }
 assert.equal(await held(),undefined);
 const before=await stock();assert.equal(before.quantityMicro,'5000000');
 console.log('HF194 named issue, partial good, damaged and quarantine returns OK');
 const move=based('TRANSFER',before,'2',{destinationLocation:'BIN2'});
 await call(manager,move);
 assert.equal((await stock()).quantityMicro,'3000000');
 assert.equal((await account(manager,'HF134-RECV','BIN2')).quantityMicro,'2000000');
 await assert.rejects(()=>call(manager,{...move,requestId:randomUUID()}),/STALE|VERSION/);
 await assert.rejects(()=>call(manager,{...move,hostWarehouse:'WRONG-WH',requestId:randomUUID()}),/HF133_SCOPE_DENIED/);
 console.log('HF194 transfer, stale version, invalid warehouse OK');
}finally{await pool.end();await adminPool.end();await identity.end();}
