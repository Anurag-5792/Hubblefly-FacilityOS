import assert from 'node:assert/strict';
import {spawn} from 'node:child_process';
import {setTimeout as sleep} from 'node:timers/promises';
const port=31400,base='http://127.0.0.1:'+port,commit=process.env.GITHUB_SHA;
assert.match(commit??'',/^[0-9a-f]{40}$/);
const server=spawn(process.execPath,['node_modules/next/dist/bin/next','start','-H','127.0.0.1','-p',String(port)],{detached:true,stdio:['ignore','pipe','pipe'],env:{...process.env,NODE_ENV:'production',VERCEL_ENV:'preview',HFT_ENVIRONMENT:'retained-stores-nonproduction',HFT_EMPLOYEE_LOGIN_PROFILE:'HFT_R1_CANONICAL_EMPLOYEE_LOGIN_V1',HFT_EMPLOYEE_LOGIN_SOURCE_COMMIT:commit,VERCEL_GIT_COMMIT_SHA:commit,HFT_EMPLOYEE_LOGIN_ADMISSION_SHA256:'b'.repeat(64),HFT_AUTH_SOURCE:'verified',HFT_OPERATIONS_SOURCE:'database',HFT_LIVE_POSTING_ENABLED:'false',HFT_ROLE_ASSIGNMENT_RUNTIME_PROFILE:'HFT_R1_APP_ROLES_RETAINED_NP_077_V1',HFT_ROLE_RESOURCE_PROJECT:'wandering-cake-50222227',HFT_ROLE_RESOURCE_BRANCH:'br-shiny-night-b3qgsj8t',HFT_ROLE_PG_DATABASE:'hft_r1_retained_masters_np077',HFT_ROLE_PG_SERVER_VERSION_NUM:'180007',HFT_SESSION_ISSUER:'hft-r1-employee-v1',HFT_SESSION_AUDIENCE:'hft-r1-canonical-employee-v1',HFT_PUBLIC_ORIGIN:'https://fixture.example.invalid',NEXT_TELEMETRY_DISABLED:'1'}});
let tail='';for(const x of [server.stdout,server.stderr])x.on('data',v=>tail=(tail+String(v)).slice(-2000));
try{
 let ready=false;for(let i=0;i<200;i++){try{if((await fetch(base+'/about')).status===200){ready=true;break;}}catch{}await sleep(100);}
 assert.ok(ready,tail);
 for(const [path,title] of [['/about','About HFT-OS'],['/privacy','HFT-OS Privacy Policy'],['/terms','HFT-OS Terms of Use']]){
  const r=await fetch(base+path,{redirect:'manual'});assert.equal(r.status,200,path);assert.equal(r.headers.has('set-cookie'),false,path);const html=await r.text();assert.ok(html.includes(title),path);assert.ok(html.includes('href="/privacy"')&&html.includes('href="/terms"'),path);
  assert.equal((await fetch(base+path,{method:'HEAD',redirect:'manual'})).status,200,path);
 }
 const home=await (await fetch(base+'/login')).text();assert.ok(home.includes('href="/privacy"')&&home.includes('href="/terms"')&&home.includes('href="/about"'));
 assert.notEqual((await fetch(base+'/privacy',{method:'POST',redirect:'manual'})).status,200);
 for(const path of ['/api/hft/phase1-direct','/api/hft/phase1-inventory','/api/hft/employee-account'])assert.ok([401,503].includes((await fetch(base+path,{method:'POST',headers:{'Content-Type':'application/json'},body:'{}'})).status),path);
 console.log('HF140_PUBLIC_HTTP=PASS; unauthenticated about/privacy/terms GET and HEAD, no redirect or cookies, login links, no broadened protected POST access');
}finally{if(server.pid)try{process.kill(-server.pid,'SIGTERM');}catch{/* already closed */}}
