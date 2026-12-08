/** Mounted Next/Chromium employee account and real HTTP deny tests. No live credentials or provider session. */
import assert from 'node:assert/strict';
import {spawn,execFileSync} from 'node:child_process';
import {mkdtemp,readFile,rm} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join,resolve} from 'node:path';
import {fileURLToPath} from 'node:url';
import {setTimeout as sleep} from 'node:timers/promises';
const ROOT=resolve(fileURLToPath(new URL('../..',import.meta.url))),PORT=31226,base='http://127.0.0.1:'+PORT;
let server,browser,ws,tmp,sequence=0,tail='';
const pending=new Map();
async function wait(f,label,ms=25000){const end=Date.now()+ms;while(Date.now()<end){try{if(await f())return;}catch{}await sleep(100);}throw Error('HF101_TIMEOUT_'+label+'; '+tail.slice(-1200));}
function chrome(){for(const name of ['google-chrome','google-chrome-stable','chromium','chromium-browser'])try{return execFileSync('which',[name],{encoding:'utf8'}).trim();}catch{}throw Error('CHROME_MISSING');}
function send(method,params={}){const id=++sequence;return new Promise((resolve,reject)=>{pending.set(id,{resolve,reject});ws.send(JSON.stringify({id,method,params}));});}
async function run(expression){const r=await send('Runtime.evaluate',{expression,returnByValue:true,awaitPromise:true,userGesture:true});if(r.exceptionDetails)throw Error('JS '+JSON.stringify(r.exceptionDetails));return r.result?.value;}
const has=t=>run('document.body.innerText.includes('+JSON.stringify(t)+')');
const mock='('+(()=>{
 const original=window.fetch.bind(window);window.__calls=[];window.__deny=false;
 window.fetch=async(input,options={})=>{
 const path=typeof input==='string'?input:new URL(input.url).pathname;
 if(!['/api/hft/employee-account','/api/hft/masters/catalog','/api/hft/employee-master','/api/hft/governed-masters'].includes(path))return original(input,options);
 const p=JSON.parse(options.body);window.__calls.push({path,...p});
 if(window.__deny)return Response.json({state:'UNAVAILABLE',code:'HF101_SESSION_REQUIRED'},{status:401});
 if(path.endsWith('employee-account')&&p.action==='CONTEXT')return Response.json({employeeId:'OWNER-A',fullName:'Synthetic Owner',email:'owner@example.invalid',legalEntityId:'FIX111',siteId:'SITE1',expiresAt:Math.floor(Date.now()/1000)+600,registrationWarehouses:['WH1'],scopes:[{warehouseId:'WH1',permissions:['roles.read','stock.read']}],governedMastersEnabled:false,employeeMasterEnabled:false,masterReadEnabled:true,grnWorkflowAvailable:true,stockReadEnabled:true,employeeCountEnabled:true});
 if(path.endsWith('employee-account')&&p.action==='DIRECTORY'){const rows=[{employeeId:'EMP-A',fullName:'Synthetic Colleague',department:'QA',designation:'Operator',active:true,email:null,registrationStatus:'UNREGISTERED'}];return Response.json({state:'DIRECTORY_VERIFIED',employees:rows.filter(x=>x.employeeId.toLowerCase().includes(p.query.toLowerCase())||x.fullName.toLowerCase().includes(p.query.toLowerCase())),limit:30});}
 if(path.endsWith('/masters/catalog')){const rows=p.kind==='ITEM'?[{code:'ITEM-A',name:null,uom:'Nos',tracking:'BATCH',parent:null,active:true,revision:'1'}]:[];return Response.json({state:'READ_VERIFIED',kind:p.kind,legalEntityId:'FIX111',siteId:'SITE1',warehouseId:p.warehouseId,rows:rows.filter(x=>!p.recordId||x.code===p.recordId),nextAfter:null});}
 return Response.json({state:'UNAVAILABLE',code:'HF101_ROUTE_NOT_ADMITTED'},{status:503});
 };
}).toString()+')()';
try{
 const commit=process.env.GITHUB_SHA;if(!/^[0-9a-f]{40}$/.test(commit||''))throw Error('EXACT_SOURCE_REQUIRED');
 tmp=await mkdtemp(join(tmpdir(),'hf111-ui-'));
 server=spawn(process.execPath,['node_modules/next/dist/bin/next','start','-H','127.0.0.1','-p',String(PORT)],{cwd:ROOT,detached:true,stdio:['ignore','pipe','pipe'],env:{...process.env,NODE_ENV:'production',VERCEL_ENV:'preview',HFT_ENVIRONMENT:'retained-stores-nonproduction',
  HFT_EMPLOYEE_LOGIN_PROFILE:'HFT_R1_CANONICAL_EMPLOYEE_LOGIN_V1',HFT_EMPLOYEE_LOGIN_SOURCE_COMMIT:commit,VERCEL_GIT_COMMIT_SHA:commit,HFT_EMPLOYEE_LOGIN_ADMISSION_SHA256:'b'.repeat(64),
  HFT_AUTH_SOURCE:'verified',HFT_OPERATIONS_SOURCE:'database',HFT_LIVE_POSTING_ENABLED:'false',HFT_ROLE_ASSIGNMENT_RUNTIME_PROFILE:'HFT_R1_APP_ROLES_RETAINED_NP_077_V1',
  HFT_ROLE_RESOURCE_PROJECT:'wandering-cake-50222227',HFT_ROLE_RESOURCE_BRANCH:'br-shiny-night-b3qgsj8t',HFT_ROLE_PG_DATABASE:'hft_r1_retained_masters_np077',HFT_ROLE_PG_SERVER_VERSION_NUM:'180007',
  HFT_SESSION_ISSUER:'hft-r1-employee-v1',HFT_SESSION_AUDIENCE:'hft-r1-canonical-employee-v1',HFT_PUBLIC_ORIGIN:'https://fixture.example.invalid',HFT_EMPLOYEE_MASTER_READ_PROFILE:'HFT_R1_EMPLOYEE_SCOPED_MASTER_READ_V1',HFT_HF105_GRN_PROFILE:'HFT_R1_GRN_QC_RETAINED_V1',HFT_HF105_GRN_PG_LOGIN:'hft_r1_grn_workflow_np_login',HFT_HF105_GRN_ADMISSION_SHA256:'d'.repeat(64),HFT_HF106_RECEIVING_PROFILE:'HFT_R1_RECEIVING_FRAGMENTS_V1',HFT_HF106_RECEIVING_ADMISSION_SHA256:'e'.repeat(64),HFT_HF107_RECEIPT_SOURCE_PROFILE:'HFT_R1_TYPED_RECEIPT_SOURCE_V1',HFT_HF107_RECEIPT_SOURCE_ADMISSION_SHA256:'f'.repeat(64),HFT_HF108_RECEIPT_EVOLUTION_PROFILE:'HFT_R1_RECEIPT_EVOLUTION_V1',HFT_HF108_RECEIPT_EVOLUTION_ADMISSION_SHA256:'d'.repeat(64),HFT_EMPLOYEE_STOCK_READ_PROFILE:'HFT_R1_EMPLOYEE_STOCK_READ_V1',HFT_PROVIDER_POSTING_CATALOG_PROFILE:'HFT_R1_POSTING_CATALOG_V1',HFT_PROVIDER_POSTING_SECRET_CATALOG_SHA256:'a'.repeat(64),HFT_EMPLOYEE_STOCK_READ_PG_LOGIN:'hft_r1_stores_read_np_login',HFT_EMPLOYEE_STOCK_READ_ADMISSION_SHA256:'b'.repeat(64),HFT_EMPLOYEE_STOCK_READ_DEPENDENCY_SHA256:'c'.repeat(64),HFT_EMPLOYEE_COUNT_PROFILE:'HFT_R1_EMPLOYEE_COUNT_V1',HFT_EMPLOYEE_COUNT_PG_LOGIN:'hft_r1_stores_np_login',HFT_EMPLOYEE_COUNT_ADMISSION_SHA256:'b'.repeat(64),HFT_EMPLOYEE_COUNT_DEPENDENCY_SHA256:'c'.repeat(64),NEXT_TELEMETRY_DISABLED:'1',HFT_ENABLE_PREVIEW_NEON_DISCOVERY:'false'}});
 for(const stream of [server.stdout,server.stderr])stream.on('data',v=>tail=(tail+String(v)).slice(-3000));
 await wait(async()=>(await fetch(base+'/masters/governed')).status===200,'NEXT_START',75000);
 for(const path of ['/masters/employees','/masters/governed'])assert.equal((await fetch(base+path)).status,200,path);
 for(const path of ['/api/hft/employee-master','/api/hft/governed-masters','/api/hft/stores/receive'])assert.equal((await fetch(base+path,{method:'POST',headers:{'Content-Type':'application/json'},body:'{}'})).status,503,path);
 for(const path of ['/api/hft/employee-account','/api/hft/masters/catalog'])assert.equal((await fetch(base+path,{method:'POST',headers:{'Content-Type':'application/json'},body:'{}'})).status,401,path);
 browser=spawn(chrome(),['--headless=new','--no-sandbox','--disable-dev-shm-usage','--disable-gpu','--no-first-run','--no-default-browser-check','--remote-allow-origins=*','--remote-debugging-port=0','--user-data-dir='+join(tmp,'chrome'),'about:blank'],{detached:true,stdio:'ignore'});
 const portFile=join(tmp,'chrome','DevToolsActivePort');await wait(async()=>Boolean((await readFile(portFile,'utf8')).trim()),'CHROME_START',30000);
 const port=Number((await readFile(portFile,'utf8')).split('\n')[0]);
 const tab=(await(await fetch('http://127.0.0.1:'+port+'/json/list')).json()).find(x=>x.type==='page');assert.ok(tab);
 ws=new WebSocket(tab.webSocketDebuggerUrl);await new Promise((resolve,reject)=>{ws.addEventListener('open',resolve,{once:true});ws.addEventListener('error',reject,{once:true});});
 ws.addEventListener('message',event=>{const m=JSON.parse(String(event.data)),p=pending.get(m.id);if(p){pending.delete(m.id);if(m.error)p.reject(Error(JSON.stringify(m.error)));else p.resolve(m.result);}});
 await send('Page.enable');await send('Runtime.enable');await send('Page.navigate',{url:base+'/'});
 await wait(()=>has('Continue with Google'),'REAL_SIGNED_OUT_ROOT');
 assert.equal(await has('HFT-OS'),true);assert.equal(await has('FacilityOS'),false);
 assert.equal(await run('document.title==="HFT-OS"'),true);
 assert.equal(await run('Boolean(document.getElementById("facilityos-sidebar"))'),false);
 await send('Page.addScriptToEvaluateOnNewDocument',{source:mock});await send('Page.reload');

 await wait(()=>has('Welcome, Synthetic Owner'),'DASHBOARD');assert.equal(await has('Applications'),true);
 assert.equal(await has('HFT-OS'),true);assert.equal(await has('FacilityOS'),false);
 assert.equal(await has('Procurement & receiving'),true);assert.equal(await has('Inventory & movements'),true);assert.equal(await has('Physical count'),true);
 assert.equal(await run('Boolean(document.querySelector(\'[aria-label="HFT-OS dashboard"]\'))'),true);
 assert.equal(await run('Boolean(document.querySelector(\'[aria-label="Sign out of HFT-OS"]\'))'),true);
 await wait(()=>run('document.querySelector("[aria-controls=facilityos-sidebar]")?.getAttribute("aria-expanded")==="true"'),'SIDEBAR_READY');
 await run('document.querySelector("[aria-controls=facilityos-sidebar]").click()');
 await wait(()=>run('document.getElementById("facilityos-sidebar")?.hidden===true'),'SIDEBAR_HIDE');
 assert.equal(await run('Array.from(document.querySelectorAll(\'[aria-label="HFT-OS dashboard"]\')).some(a=>a.getBoundingClientRect().width>0&&a.querySelector("img")?.getBoundingClientRect().height>0&&a.innerText.includes("HFT-OS"))'),true);
 assert.equal(await has('Hubblefly Technologies'),false);
 assert.equal(await run('localStorage.getItem("facilityos.sidebar.hidden")'),"1");
 await send('Page.reload');await wait(()=>has('Welcome, Synthetic Owner'),'RELOAD');
 await wait(()=>run('document.getElementById("facilityos-sidebar")?.hidden===true'),'PREFERENCE_RESTORED');
 await run('document.querySelector("[aria-controls=facilityos-sidebar]").click()');
 await wait(()=>run('document.getElementById("facilityos-sidebar")?.hidden===false'),'SIDEBAR_SHOW');
 await send('Emulation.setDeviceMetricsOverride',{width:390,height:844,deviceScaleFactor:1,mobile:true});
 await wait(()=>run('window.innerWidth===390'),'MOBILE_VIEWPORT');
 assert.equal(await run('document.documentElement.scrollWidth<=390'),true);
 await send('Emulation.clearDeviceMetricsOverride');
 await send('Page.navigate',{url:base+'/login'});await wait(()=>has('Continue with Google'),'LOGIN');
 assert.equal(await has('HFT-OS'),true);assert.equal(await has('FacilityOS'),false);
 assert.equal(await run("Array.from(document.querySelectorAll('a')).some(a=>a.getAttribute('href')==='/api/hft/live-masters/auth/start?return=employee')"),true);
 assert.equal(await run('Boolean(document.getElementById("facilityos-sidebar"))'),false);
 for(const [path,title] of [['/stores/receiving','Invoice admission and partial inspections'],['/stores/grn','Goods receipt and QC'],['/stores/inventory','Inventory & movements'],['/stores/count','Physical count']]){
  await send('Page.navigate',{url:base+path});await wait(()=>has(title),'CONVERGED_'+path);
  assert.equal(await has('HFT-OS'),true);assert.equal(await has('FacilityOS'),false);
  assert.equal(await run('Boolean(document.querySelector("[aria-controls=facilityos-sidebar]"))'),true);
 }
 await wait(()=>has('Count observation'),'COUNT_FORM');
 assert.equal(await has('This screen cannot create a count session or approve a stock adjustment.'),true);
 console.log('HF129_COUNT_SHELL=PASS; accepted count observation workspace and existing receiving/inventory shell');
 console.log('HF126_PRODUCT_SHELL=PASS; mounted dashboard, persistent sidebar collapse, mobile width, dedicated login, inherited HTTP write/session denial');
}catch(e){console.error('HF126_PRODUCT_SHELL=FAIL',e);if(ws)try{console.error('SYNTHETIC_UI_STATE',await run('document.body.innerText.slice(0,1800)'));}catch{}process.exitCode=1;}
finally{if(ws)ws.close();for(const c of [browser,server])if(c?.pid)try{process.kill(-c.pid,'SIGTERM');}catch{}await sleep(350);if(tmp)await rm(tmp,{recursive:true,force:true,maxRetries:10,retryDelay:200});}
