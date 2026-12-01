/** Actual Next HTTP smoke; no private credentials or synthetic live authority. */
import assert from 'node:assert/strict';
import {spawn} from 'node:child_process';
import {setTimeout as sleep} from 'node:timers/promises';
const port=31205,base='http://127.0.0.1:'+port,commit=process.env.GITHUB_SHA;
if(!/^[0-9a-f]{40}$/.test(commit??''))throw Error('EXACT_SOURCE_REQUIRED');
const server=spawn(process.execPath,['node_modules/next/dist/bin/next','start','-H','127.0.0.1','-p',String(port)],{stdio:['ignore','pipe','pipe'],env:{...process.env,NODE_ENV:'production',VERCEL_ENV:'preview',HFT_ENVIRONMENT:'retained-stores-nonproduction',HFT_EMPLOYEE_LOGIN_PROFILE:'HFT_R1_CANONICAL_EMPLOYEE_LOGIN_V1',HFT_EMPLOYEE_LOGIN_SOURCE_COMMIT:commit,VERCEL_GIT_COMMIT_SHA:commit,HFT_EMPLOYEE_LOGIN_ADMISSION_SHA256:'b'.repeat(64),HFT_AUTH_SOURCE:'verified',HFT_OPERATIONS_SOURCE:'database',HFT_LIVE_POSTING_ENABLED:'false',HFT_ROLE_ASSIGNMENT_RUNTIME_PROFILE:'HFT_R1_APP_ROLES_RETAINED_NP_077_V1',HFT_ROLE_RESOURCE_PROJECT:'wandering-cake-50222227',HFT_ROLE_RESOURCE_BRANCH:'br-shiny-night-b3qgsj8t',HFT_ROLE_PG_DATABASE:'hft_r1_retained_masters_np077',HFT_ROLE_PG_SERVER_VERSION_NUM:'180007',HFT_SESSION_ISSUER:'hft-r1-employee-v1',HFT_SESSION_AUDIENCE:'hft-r1-canonical-employee-v1',HFT_PUBLIC_ORIGIN:'https://fixture.example.invalid',HFT_HF102_QR_MEDIA_PROFILE:'HFT_R1_QR_MEDIA_RETAINED_V1',HFT_HF102_QR_MEDIA_PG_LOGIN:'hft_r1_qr_media_np_login',HFT_HF102_QR_MEDIA_ADMISSION_SHA256:'c'.repeat(64),HFT_HF105_GRN_PROFILE:'HFT_R1_GRN_QC_RETAINED_V1',HFT_HF105_GRN_PG_LOGIN:'hft_r1_grn_workflow_np_login',HFT_HF105_GRN_ADMISSION_SHA256:'d'.repeat(64),HFT_HF106_RECEIVING_PROFILE:'HFT_R1_RECEIVING_FRAGMENTS_V1',HFT_HF106_RECEIVING_ADMISSION_SHA256:'e'.repeat(64),NEXT_TELEMETRY_DISABLED:'1'}});
let log='';for(const s of [server.stdout,server.stderr])s.on('data',b=>{log=(log+String(b)).slice(-2000);});
try{let res;for(let i=0;i<100;i++){try{res=await fetch(base+'/stores/receiving');if(res.status===200)break;}catch{}await sleep(500);}
 assert.equal(res?.status,200,log);assert.match(await res.text(),/Invoice admission and partial inspections/);
 const denied=await fetch(base+'/api/hft/grn-workflow',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({action:'RESOLVE',warehouseId:'FIXTURE-WH',code:'UNREGISTERED'})});assert.equal(denied.status,401);assert.equal((await denied.json()).code,'HF105_SESSION_REQUIRED');
 for(const path of ['/api/hft/stores/receive','/api/hft/stores/read','/api/hft/mis']){const d=await fetch(base+path,{method:'POST'});assert.equal(d.status,503,path);}
 console.log('HF106_HTTP_SIGNED_OUT_AND_STOCK_DENIAL=PASS');
}finally{server.kill('SIGTERM');}
