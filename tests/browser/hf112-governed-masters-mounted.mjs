/** Mounted Next/Chromium employee account and real HTTP deny tests. No live credentials or provider session. */
import assert from 'node:assert/strict';
import {spawn,execFileSync} from 'node:child_process';
import {mkdtemp,readFile,rm} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join,resolve} from 'node:path';
import {fileURLToPath} from 'node:url';
import {setTimeout as sleep} from 'node:timers/promises';
const ROOT=resolve(fileURLToPath(new URL('../..',import.meta.url))),PORT=31212,base='http://127.0.0.1:'+PORT;
let server,browser,ws,tmp,sequence=0,tail='';
const pending=new Map();
async function wait(f,label,ms=25000){const end=Date.now()+ms;while(Date.now()<end){try{if(await f())return;}catch{}await sleep(100);}throw Error('HF101_TIMEOUT_'+label+'; '+tail.slice(-1200));}
function chrome(){for(const name of ['google-chrome','google-chrome-stable','chromium','chromium-browser'])try{return execFileSync('which',[name],{encoding:'utf8'}).trim();}catch{}throw Error('CHROME_MISSING');}
function send(method,params={}){const id=++sequence;return new Promise((resolve,reject)=>{pending.set(id,{resolve,reject});ws.send(JSON.stringify({id,method,params}));});}
async function run(expression){const r=await send('Runtime.evaluate',{expression,returnByValue:true,awaitPromise:true,userGesture:true});if(r.exceptionDetails)throw Error('JS '+JSON.stringify(r.exceptionDetails));return r.result?.value;}
const has=t=>run('document.body.innerText.includes('+JSON.stringify(t)+')');
async function click(t){await wait(()=>run('[...document.querySelectorAll("button")].some(b=>b.textContent.trim()==='+JSON.stringify(t)+'&&!b.disabled)'),'BUTTON_'+t);await run('[...document.querySelectorAll("button")].find(b=>b.textContent.trim()==='+JSON.stringify(t)+'&&!b.disabled).click()');}
async function field(label,value){await run('(()=>{const l=[...document.querySelectorAll("label")].find(l=>l.textContent.trim()===('+JSON.stringify(label)+'));const e=l?.querySelector("input,textarea");if(!e||e.disabled)throw Error("FIELD");Object.getOwnPropertyDescriptor(Object.getPrototypeOf(e),"value").set.call(e,'+JSON.stringify(value)+');e.dispatchEvent(new Event("input",{bubbles:true}));e.dispatchEvent(new Event("change",{bubbles:true}));})()');}
const mock='('+(()=>{
 const original=window.fetch.bind(window);window.__calls=[];window.__deny=false;window.__reviewer=false;window.__uncertain=false;
 const rows={},requests={};window.confirm=()=>true;
 window.fetch=async(input,options={})=>{
  const path=typeof input==='string'?input:new URL(input.url).pathname;
  if(!['/api/hft/employee-account','/api/hft/governed-masters'].includes(path))return original(input,options);
  const p=JSON.parse(options.body);window.__calls.push({path,...p});
  if(window.__deny)return Response.json({state:'UNAVAILABLE',code:'HF101_SESSION_REQUIRED'},{status:401});
  if(path.endsWith('employee-account')&&p.action==='CONTEXT')return Response.json({employeeId:'MAKER',legalEntityId:'FIX111',siteId:'SITE1',expiresAt:Math.floor(Date.now()/1000)+600,registrationWarehouses:['WH1'],scopes:[{warehouseId:'WH1',permissions:['roles.read']}],governedMastersEnabled:true,employeeMasterEnabled:true,masterReadEnabled:true});
  const v=p.payload,k=v.kind,key=k+':'+v.recordId;
  if(p.action==='READ'){
   if(v.intent==='LIST'||v.intent==='GET')return Response.json({state:'AVAILABLE',records:Object.values(rows).filter(x=>x.kind===k&&(v.intent==='LIST'||x.record_id===v.recordId))});
   return Response.json({state:'AVAILABLE',records:Object.values(requests).filter(x=>x.kind===k&&(v.intent==='REQUESTS'||window.__reviewer&&x.state==='PENDING_APPROVAL'))});
  }
  if(p.action==='SUBMIT'){
   if(window.__uncertain)return Response.json({state:'UNCONFIRMED',code:'HF111_COMMIT_UNCONFIRMED'},{status:409});
   requests[v.requestId]={request_id:v.requestId,record_id:v.recordId,kind:k,operation:v.operation,expected_version:v.expectedVersion,state:'PENDING_APPROVAL',reason:v.reason,requester_subject:'MAKER',payload_sha256:'a'.repeat(64),policy_revision:'1',proposed_values:v.values};
   return Response.json({state:'PENDING_APPROVAL',requestId:v.requestId});
  }
  if(p.action==='DECIDE'&&window.__reviewer){
   const q=requests[v.requestId];if(q?.state!=='PENDING_APPROVAL')return Response.json({code:'HF111_REVISION_OR_STATE_CONFLICT'},{status:409});
   const version=Number(q.expected_version)+1,active=q.operation==='ACTIVATE'||!!rows[key]?.active;
   rows[key]={record_id:q.record_id,kind:k,version,active,values:q.operation==='ACTIVATE'?rows[key].values:q.proposed_values};
   q.state='APPLIED';return Response.json({state:'APPLIED',kind:k,requestId:v.requestId,recordId:v.recordId,version:String(version),active});
  }
  return Response.json({state:'UNAVAILABLE',code:'HF111_ACCESS_DENIED'},{status:403});
 };
}).toString()+')()';
try{
 const commit=process.env.GITHUB_SHA;if(!/^[0-9a-f]{40}$/.test(commit||''))throw Error('EXACT_SOURCE_REQUIRED');
 tmp=await mkdtemp(join(tmpdir(),'hf111-ui-'));
 server=spawn(process.execPath,['node_modules/next/dist/bin/next','start','-H','127.0.0.1','-p',String(PORT)],{cwd:ROOT,detached:true,stdio:['ignore','pipe','pipe'],env:{...process.env,NODE_ENV:'production',VERCEL_ENV:'preview',HFT_ENVIRONMENT:'retained-stores-nonproduction',
  HFT_EMPLOYEE_LOGIN_PROFILE:'HFT_R1_CANONICAL_EMPLOYEE_LOGIN_V1',HFT_EMPLOYEE_LOGIN_SOURCE_COMMIT:commit,VERCEL_GIT_COMMIT_SHA:commit,HFT_EMPLOYEE_LOGIN_ADMISSION_SHA256:'b'.repeat(64),
  HFT_AUTH_SOURCE:'verified',HFT_OPERATIONS_SOURCE:'database',HFT_LIVE_POSTING_ENABLED:'false',HFT_ROLE_ASSIGNMENT_RUNTIME_PROFILE:'HFT_R1_APP_ROLES_RETAINED_NP_077_V1',
  HFT_ROLE_RESOURCE_PROJECT:'wandering-cake-50222227',HFT_ROLE_RESOURCE_BRANCH:'br-shiny-night-b3qgsj8t',HFT_ROLE_PG_DATABASE:'hft_r1_retained_masters_np077',HFT_ROLE_PG_SERVER_VERSION_NUM:'180007',
  HFT_SESSION_ISSUER:'hft-r1-employee-v1',HFT_SESSION_AUDIENCE:'hft-r1-canonical-employee-v1',HFT_PUBLIC_ORIGIN:'https://fixture.example.invalid',HFT_EMPLOYEE_P3_PROFILE:'HFT_R1_CANONICAL_EMPLOYEE_P3_V1',HFT_EMPLOYEE_P3_ADMISSION_SHA256:'c'.repeat(64),HFT_EMPLOYEE_GOVERNED_MASTERS_PROFILE:'HFT_R1_CANONICAL_EMPLOYEE_NONEMPLOYEE_P3_V1',HFT_EMPLOYEE_GOVERNED_MASTERS_ADMISSION_SHA256:'d'.repeat(64),NEXT_TELEMETRY_DISABLED:'1',HFT_ENABLE_PREVIEW_NEON_DISCOVERY:'false'}});
 for(const stream of [server.stdout,server.stderr])stream.on('data',v=>tail=(tail+String(v)).slice(-3000));
 await wait(async()=>(await fetch(base+'/masters/governed')).status===200,'NEXT_START',75000);
 const html=await (await fetch(base+'/masters/governed')).text();assert.match(html,/Governed masters/);assert.ok(!html.includes('Synthetic Employee A'));
 for(const path of ['/api/hft/employee-account','/api/hft/settings/roles','/api/hft/employee-master','/api/hft/governed-masters']){
  const res=await fetch(base+path,{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({action:'CONTEXT'})});assert.equal(res.status,401,path);assert.match(res.headers.get('cache-control')||'',/no-store/);
 }
 for(const path of ['/api/hft/stores/receive','/api/hft/mis','/api/hft/intake','/api/hft/live-masters']){
  const res=await fetch(base+path,{method:'POST'});assert.equal(res.status,503,path);assert.equal((await res.json()).code,'HF101_ROUTE_NOT_ADMITTED');
 }
 assert.equal((await fetch(base+'/api/hft/live-masters/auth/start?return=employee',{redirect:'manual'})).status,503);
 browser=spawn(chrome(),['--headless=new','--no-sandbox','--disable-dev-shm-usage','--disable-gpu','--no-first-run','--no-default-browser-check','--remote-allow-origins=*','--remote-debugging-port=0','--user-data-dir='+join(tmp,'chrome'),'about:blank'],{detached:true,stdio:'ignore'});
 const portFile=join(tmp,'chrome','DevToolsActivePort');await wait(async()=>Boolean((await readFile(portFile,'utf8')).trim()),'CHROME_START',30000);
 const port=Number((await readFile(portFile,'utf8')).split('\n')[0]);
 const tab=(await(await fetch('http://127.0.0.1:'+port+'/json/list')).json()).find(x=>x.type==='page');assert.ok(tab);
 ws=new WebSocket(tab.webSocketDebuggerUrl);await new Promise((resolve,reject)=>{ws.addEventListener('open',resolve,{once:true});ws.addEventListener('error',reject,{once:true});});
 ws.addEventListener('message',event=>{const m=JSON.parse(String(event.data)),p=pending.get(m.id);if(p){pending.delete(m.id);if(m.error)p.reject(Error(JSON.stringify(m.error)));else p.resolve(m.result);}});
 await send('Page.enable');await send('Runtime.enable');await send('Page.addScriptToEvaluateOnNewDocument',{source:mock});await send('Page.navigate',{url:base+'/masters/governed'});
 await wait(()=>has('Canonical records verified.'),'ACCESS');
 async function review(){await run('window.__reviewer=true');await click('Independent review queue');await click('Review request');await field('Independent evidence SHA-256','b'.repeat(64));await field('Decision reason','Independent synthetic review');await click('Approve and apply');await wait(()=>has('canonical master readback verified.'),'APPLIED');await run('window.__reviewer=false');}
 await click('Add Supplier');await field('Record code','SUP112');await field('Supplier legal name','Synthetic supplier');await field('Change reason','Synthetic create request');await click('Submit for approval');await wait(()=>has('Awaiting independent approval.'),'CREATE');await review();
 await click('Refresh directory');await click('Open SUP112');await click('Edit Supplier');await field('Supplier legal name','Synthetic revised supplier');await field('Change reason','Synthetic edit request');await click('Submit for approval');await wait(()=>has('Awaiting independent approval.'),'EDIT');await review();
 await click('Refresh directory');await click('Open SUP112');await click('Request activation');await field('Change reason','Synthetic activation request');await click('Submit for approval');await wait(()=>has('Awaiting independent approval.'),'ACTIVATE');await review();
 await click('Refresh directory');await click('Open SUP112');await wait(()=>has('Active · Revision 3'),'ACTIVE');
 await click('Item Master');await wait(()=>has('Canonical records verified.'),'ITEM_TAB');await click('Add Item');await field('Record code','ITEM112');await field('Item description','Synthetic part');await field('Literal UOM','mL');await field('Change reason','Synthetic item create');await click('Submit for approval');await wait(()=>has('Awaiting independent approval.'),'ITEM_CREATE');await review();
 await click('Refresh directory');await click('Open ITEM112');await click('Edit Item');assert.equal(await run('[...document.querySelectorAll("label")].find(l=>l.textContent==="Literal UOM").querySelector("input").readOnly'),true);
 await field('Item description','Synthetic revised part');await field('Change reason','Synthetic description edit');await click('Submit for approval');await wait(()=>has('Awaiting independent approval.'),'ITEM_EDIT');assert.equal(await run('window.__calls.filter(x=>x.action==="SUBMIT").at(-1).payload.values.uom'),'mL');await review();
 await click('Refresh directory');await wait(()=>has('Synthetic revised part'),'DESCRIPTION');
 await send('Emulation.setDeviceMetricsOverride',{width:390,height:844,deviceScaleFactor:1,mobile:true});assert.equal(await run('document.documentElement.scrollWidth<=window.innerWidth'),true);await send('Emulation.clearDeviceMetricsOverride');
 await run('window.__uncertain=true');await click('Open ITEM112');await click('Edit Item');await field('Change reason','Synthetic unknown outcome');await click('Submit for approval');await wait(()=>has('Unconfirmed operation'),'UNCONFIRMED');assert.equal(await run('Boolean(sessionStorage.getItem("hf112.governed-master.unconfirmed"))'),true);
 await run('window.__deny=true');await click('Refresh directory');await wait(()=>has('Session expired or revoked.'),'LOSS');assert.equal(await has('Synthetic revised part'),false);
 console.log('HF112_GOVERNED_MASTERS_MOUNTED=PASS; actual HTTP signed-out denial, synthetic mounted supplier and item lifecycle, independent queue, literal UOM edit lock, uncertain outcome and mobile/access loss');
}catch(e){console.error('HF112_GOVERNED_MASTERS_MOUNTED=FAIL',e);if(ws)try{console.error('SYNTHETIC_UI_STATE',await run('document.body.innerText.slice(0,1800)'),await run('JSON.stringify((window.__calls||[]).map(x=>({path:x.path,action:x.action,intent:x.payload?.intent})))'));}catch{}process.exitCode=1;}
finally{if(ws)ws.close();for(const c of [browser,server])if(c?.pid)try{process.kill(-c.pid,'SIGTERM');}catch{}await sleep(350);if(tmp)await rm(tmp,{recursive:true,force:true,maxRetries:10,retryDelay:200});}
