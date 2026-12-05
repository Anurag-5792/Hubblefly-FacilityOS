/** Actual application payload sanitizer, signed HF101 cookie, native catalog,
 * transaction fence, QR PNG and photo readback on a private PostgreSQL socket.
 * No hosted provider, corporate data or production connection. */
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {generateKeyPairSync,createHash} from 'node:crypto';
import pg from 'pg';
import sharp from 'sharp';
import {issueEmployeeCookie,readEmployeeSession} from '../../lib/hft/live/employee-login-session.ts';
import {admitQrMediaCatalog,executeQrMediaOnConnection} from '../../lib/hft/stores/qr-media-gateway.ts';
import {prepareQrMediaPayload,completeQrMediaOperation} from '../../lib/hft/stores/qr-media-service.ts';
import {mergeRegisteredScan} from '../../lib/hft/stores/registered-scan.ts';
const {db,oid,socket}=JSON.parse(readFileSync(0,'utf8'));
assert.equal(db,'hft_r1_disposable_hf102');assert.match(oid,/^[1-9][0-9]+$/);assert.match(socket,/\/hf114-qr-private-[^/]+\/hf114-qr-socket$/);
const keys=generateKeyPairSync('ed25519'),e={NODE_ENV:'production',VERCEL_ENV:'preview',HFT_ENVIRONMENT:'retained-stores-nonproduction',HFT_AUTH_SOURCE:'verified',HFT_OPERATIONS_SOURCE:'database',HFT_LIVE_POSTING_ENABLED:'false',HFT_EMPLOYEE_LOGIN_PROFILE:'HFT_R1_CANONICAL_EMPLOYEE_LOGIN_V1',HFT_EMPLOYEE_LOGIN_SOURCE_COMMIT:'a'.repeat(40),VERCEL_GIT_COMMIT_SHA:'a'.repeat(40),HFT_EMPLOYEE_LOGIN_ADMISSION_SHA256:'b'.repeat(64),HFT_ROLE_ASSIGNMENT_RUNTIME_PROFILE:'HFT_R1_APP_ROLES_RETAINED_NP_077_V1',HFT_ROLE_RESOURCE_PROJECT:'wandering-cake-50222227',HFT_ROLE_RESOURCE_BRANCH:'br-shiny-night-b3qgsj8t',HFT_ROLE_PG_DATABASE:'hft_r1_retained_masters_np077',HFT_ROLE_PG_SERVER_VERSION_NUM:'180007',HFT_SESSION_ISSUER:'hft-r1-employee-v1',HFT_SESSION_AUDIENCE:'hft-r1-canonical-employee-v1',HFT_PUBLIC_ORIGIN:'https://fixture.example.invalid',HFT_HF102_QR_MEDIA_PROFILE:'HFT_R1_QR_MEDIA_RETAINED_V1',HFT_HF102_QR_MEDIA_PG_LOGIN:'hft_r1_qr_media_np_login',HFT_HF102_QR_MEDIA_ADMISSION_SHA256:'c'.repeat(64),HFT_LIVE_R1_SESSION_ED25519_PRIVATE_KEY_PEM:keys.privateKey.export({format:'pem',type:'pkcs8'}).toString(),HFT_SESSION_ED25519_PUBLIC_KEY_PEM:keys.publicKey.export({format:'pem',type:'spki'}).toString()};
const scope={legalEntityId:'HF102-HFT',siteId:'HF102-SITE',warehouseId:'HF102-WH'};
const connection=()=>new pg.Client({host:socket,database:db,user:'hft_r1_qr_media_np_login',statement_timeout:15000,connectionTimeoutMillis:3000});
function request(actor='OWNER',loginVersion=1){
 const employeeId='HF102-'+actor;
 const cookie=issueEmployeeCookie(e,{...scope,employeeId,subject:employeeId+'-SUB',personId:employeeId+'-PERSON',employeeVersion:1,loginVersion,fullName:'Synthetic actor',email:'actor@example.invalid',assignments:[]}).split(';')[0];
 return new Request(e.HFT_PUBLIC_ORIGIN+'/api/hft/qr-media',{method:'POST',headers:{origin:e.HFT_PUBLIC_ORIGIN,'sec-fetch-site':'same-origin',cookie}});
}
async function operation(p,actor='OWNER',warehouse=scope.warehouseId,loginVersion=1){
 const a=readEmployeeSession(request(actor,loginVersion),e);
 const {warehouseId,payload}=await prepareQrMediaPayload({...p,warehouseId:warehouse});
 return completeQrMediaOperation(payload,async raw=>{
  const c=connection();try{await c.connect();return await executeQrMediaOnConnection(c,a,warehouseId,raw,()=>admitQrMediaCatalog(c,e,{db,oid}));}finally{await c.end();}
 });
}
const issue={action:'ISSUE_LABEL',kind:'ITEM',identity:{itemCode:'PART1',productVersion:'V1'},alias:'FIXTURE-OLD',reason:'Synthetic qualification label',evidenceSha256:'b'.repeat(64)};
await assert.rejects(()=>operation(issue,'VIEWER'),/HF102_WRITE_DENIED/);
const label=await operation(issue);assert.equal(label.state,'LABEL_ISSUED');assert.match(label.code,/^HFTQ2-[0-9a-f-]{36}$/);
const png=Buffer.from(label.qrDataUrl.split(',')[1],'base64');
assert.equal(png.subarray(0,8).toString('hex'),'89504e470d0a1a0a');
const meta=await sharp(png).metadata();assert.equal(meta.width,320);assert.equal(meta.height,320);
const scanned=await operation({action:'RESOLVE',code:'FIXTURE-OLD'},'VIEWER');assert.equal(scanned.code,label.code);
const loc=await operation({...issue,kind:'LOCATION',identity:{id:'BIN1'},alias:''});
const location=await operation({action:'RESOLVE',code:loc.code},'VIEWER');
const a=mergeRegisteredScan(mergeRegisteredScan({},scanned,scope,'IN'),location,scope,'IN');
const b=mergeRegisteredScan(mergeRegisteredScan({},location,scope,'IN'),scanned,scope,'IN');
assert.deepEqual(a,b);assert.equal(a.itemCode,'PART1');assert.equal(a.leafLocationId,'BIN1');assert.equal(a.uom,'EA');assert.equal(Object.hasOwn(a,'quantity'),false);
assert.equal((await operation({action:'REPRINT',code:label.code,reason:'Synthetic label reprint'})).code,label.code);
await assert.rejects(()=>operation({action:'RESOLVE',code:label.code},'VIEWER','HF102-WH2'),/HF102_ACCESS_DENIED/);
await assert.rejects(()=>operation({action:'RESOLVE',code:label.code},'OWNER',scope.warehouseId,2),/HF101_EMPLOYEE_SESSION_DENIED/);
await assert.rejects(()=>operation({...issue,identity:{itemCode:'PART1',productVersion:'V0'},alias:''}),/HF102_CANONICAL_IDENTITY_UNAVAILABLE/);
await assert.rejects(()=>operation({...issue,actorSubject:'forged'}));
await assert.rejects(()=>operation(issue),/duplicate key/);
assert.equal((await operation({action:'REVOKE',code:label.code,reason:'Synthetic label revoke'})).state,'LABEL_REVOKED');
await assert.rejects(()=>operation({action:'RESOLVE',code:label.code}),/HF102_LABEL_UNKNOWN_OR_REVOKED/);
const image=async color=>(await sharp({create:{width:128,height:128,channels:3,background:color}}).png().toBuffer()).toString('base64');
const raw={action:'CAPTURE',itemCode:'PART1',productVersion:'V1',photoRole:'PRIMARY',expectedPreviousId:'',imageBase64:await image({r:20,g:30,b:40}),rightsEvidenceSha256:'c'.repeat(64)};
await assert.rejects(()=>operation(raw,'VIEWER'),/HF102_WRITE_DENIED/);
const first=await operation(raw);assert.equal(first.state,'PENDING_CAPTURE_SAVED');
const photoRead={action:'PHOTO_READ',itemCode:'PART1',productVersion:'V1',captureId:first.captureId};
const saved=await operation(photoRead);assert.equal(saved.mimeType,'image/jpeg');assert.equal(createHash('sha256').update(Buffer.from(saved.imageBase64,'base64')).digest('hex'),first.sha256);
const publish={action:'PUBLISH_PRIMARY',itemCode:'PART1',productVersion:'V1',captureId:first.captureId,expectedPrimaryId:'',approvalEvidenceSha256:'d'.repeat(64),reason:'Synthetic authorized publication',confirm:true};
await assert.rejects(()=>operation(publish,'VIEWER'),/HF102_WRITE_DENIED/);
const p1=await operation(publish);assert.equal(p1.state,'PRIMARY_PUBLISHED');
const p2=await operation({...raw,expectedPreviousId:first.captureId,imageBase64:await image({r:60,g:70,b:80})});
await assert.rejects(()=>operation({...publish,captureId:p2.captureId}),/HF102_PRIMARY_REVISION_CONFLICT/);
const final=await operation({...publish,captureId:p2.captureId,expectedPrimaryId:p1.mediaId});
assert.equal(final.previousPrimaryId,p1.mediaId);
const approved={action:'PHOTO_APPROVED',itemCode:'PART1',productVersion:'V1',mediaId:final.mediaId};
assert.equal((await operation(approved,'VIEWER')).sha256,p2.sha256);
await assert.rejects(()=>operation({...approved,mediaId:p1.mediaId},'VIEWER'),/HF102_APPROVED_PHOTO_UNAVAILABLE/);
const census=await operation({action:'PHOTO_CENSUS',itemCode:'PART1'});assert.equal(census.versions.length,2);assert.equal(census.versions.find(v=>v.productVersion==='V1').approvedPrimaryCount,1);
const c=connection();try{await c.connect();await assert.rejects(()=>c.query('SELECT * FROM hft_qr_media.label'),/permission denied/);await assert.rejects(()=>c.query('UPDATE hft.item SET active=false'),/permission denied/);await assert.rejects(()=>c.query('SET ROLE hft_r1_qr_media_owner'),/permission denied/);}finally{await c.end();}
console.log('HF114_AUTHENTICATED_QR_MEDIA_PG18=PASS; signed employee cookie, actual pinned transaction, committed QR PNG and scoped scan readback, reprint/revoke, sanitized photo bytes and approved replacement/history; stale scope/login, viewer writes and direct access denied');
