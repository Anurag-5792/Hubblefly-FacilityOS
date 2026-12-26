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

export async function exerciseStores({manager,call,admin}){
try{
 const commit=process.env.GITHUB_SHA;if(!/^[0-9a-f]{40}$/.test(commit||''))throw Error('EXACT_SOURCE_REQUIRED');
 tmp=await mkdtemp(join(tmpdir(),'hf111-ui-'));
 server=spawn(process.execPath,['node_modules/next/dist/bin/next','start','-H','127.0.0.1','-p',String(PORT)],{cwd:ROOT,detached:true,stdio:['ignore','pipe','pipe'],env:{...process.env,NODE_ENV:'production',VERCEL_ENV:'preview',HFT_ENVIRONMENT:'retained-stores-nonproduction',
  HFT_EMPLOYEE_LOGIN_PROFILE:'HFT_R1_CANONICAL_EMPLOYEE_LOGIN_V1',HFT_EMPLOYEE_LOGIN_SOURCE_COMMIT:commit,VERCEL_GIT_COMMIT_SHA:commit,HFT_EMPLOYEE_LOGIN_ADMISSION_SHA256:'b'.repeat(64),
  HFT_AUTH_SOURCE:'verified',HFT_OPERATIONS_SOURCE:'database',HFT_LIVE_POSTING_ENABLED:'false',HFT_ROLE_ASSIGNMENT_RUNTIME_PROFILE:'HFT_R1_APP_ROLES_RETAINED_NP_077_V1',
  HFT_ROLE_RESOURCE_PROJECT:'wandering-cake-50222227',HFT_ROLE_RESOURCE_BRANCH:'br-shiny-night-b3qgsj8t',HFT_ROLE_PG_DATABASE:'hft_r1_retained_masters_np077',HFT_ROLE_PG_SERVER_VERSION_NUM:'180007',
  HFT_SESSION_ISSUER:'hft-r1-employee-v1',HFT_SESSION_AUDIENCE:'hft-r1-canonical-employee-v1',HFT_PUBLIC_ORIGIN:'https://fixture.example.invalid',HFT_EMPLOYEE_MASTER_READ_PROFILE:'HFT_R1_EMPLOYEE_SCOPED_MASTER_READ_V1',HFT_HF105_GRN_PROFILE:'HFT_R1_GRN_QC_RETAINED_V1',HFT_HF105_GRN_PG_LOGIN:'hft_r1_grn_workflow_np_login',HFT_HF105_GRN_ADMISSION_SHA256:'d'.repeat(64),HFT_HF106_RECEIVING_PROFILE:'HFT_R1_RECEIVING_FRAGMENTS_V1',HFT_HF106_RECEIVING_ADMISSION_SHA256:'e'.repeat(64),HFT_HF107_RECEIPT_SOURCE_PROFILE:'HFT_R1_TYPED_RECEIPT_SOURCE_V1',HFT_HF107_RECEIPT_SOURCE_ADMISSION_SHA256:'f'.repeat(64),HFT_HF108_RECEIPT_EVOLUTION_PROFILE:'HFT_R1_RECEIPT_EVOLUTION_V1',HFT_HF108_RECEIPT_EVOLUTION_ADMISSION_SHA256:'d'.repeat(64),HFT_EMPLOYEE_STOCK_READ_PROFILE:'HFT_R1_EMPLOYEE_STOCK_READ_V1',HFT_PROVIDER_POSTING_CATALOG_PROFILE:'HFT_R1_POSTING_CATALOG_V1',HFT_PROVIDER_POSTING_SECRET_CATALOG_SHA256:'a'.repeat(64),HFT_EMPLOYEE_STOCK_READ_PG_LOGIN:'hft_r1_stores_read_np_login',HFT_EMPLOYEE_STOCK_READ_ADMISSION_SHA256:'b'.repeat(64),HFT_EMPLOYEE_STOCK_READ_DEPENDENCY_SHA256:'c'.repeat(64),HFT_EMPLOYEE_COUNT_PROFILE:'HFT_R1_EMPLOYEE_COUNT_V1',HFT_EMPLOYEE_COUNT_PG_LOGIN:'hft_r1_stores_np_login',HFT_EMPLOYEE_COUNT_ADMISSION_SHA256:'b'.repeat(64),HFT_EMPLOYEE_COUNT_DEPENDENCY_SHA256:'c'.repeat(64),HFT_HF102_QR_MEDIA_PROFILE:'HFT_R1_QR_MEDIA_RETAINED_V1',HFT_HF102_QR_MEDIA_PG_LOGIN:'hft_r1_qr_media_np_login',HFT_HF102_QR_MEDIA_ADMISSION_SHA256:'c'.repeat(64),HFT_PHASE1_DIRECT_PROFILE:'HFT_R1_PHASE1_DIRECT_V1',HFT_PHASE1_DIRECT_PG_LOGIN:'hft_r1_phase1_np_login',HFT_PHASE1_DIRECT_ADMISSION_SHA256:'a'.repeat(64),HFT_PHASE1_INVENTORY_PROFILE:'HFT_R1_PHASE1_INVENTORY_V1',HFT_PHASE1_INVENTORY_PG_LOGIN:'hft_r1_phase1_inventory_np_login',HFT_PHASE1_INVENTORY_ADMISSION_SHA256:'a'.repeat(64),NEXT_TELEMETRY_DISABLED:'1',HFT_ENABLE_PREVIEW_NEON_DISCOVERY:'false'}});
 for(const stream of [server.stdout,server.stderr])stream.on('data',v=>tail=(tail+String(v)).slice(-3000));
 await wait(async()=>(await fetch(base+'/masters/governed')).status===200,'NEXT_START',75000);
 browser=spawn(chrome(),['--headless=new','--no-sandbox','--disable-dev-shm-usage','--disable-gpu','--no-first-run','--no-default-browser-check','--remote-allow-origins=*','--remote-debugging-port=0','--user-data-dir='+join(tmp,'chrome'),'about:blank'],{detached:true,stdio:'ignore'});
 const portFile=join(tmp,'chrome','DevToolsActivePort');await wait(async()=>Boolean((await readFile(portFile,'utf8')).trim()),'CHROME_START',30000);
 const port=Number((await readFile(portFile,'utf8')).split('\n')[0]);
 const tab=(await(await fetch('http://127.0.0.1:'+port+'/json/list')).json()).find(x=>x.type==='page');assert.ok(tab);
 ws=new WebSocket(tab.webSocketDebuggerUrl);await new Promise((resolve,reject)=>{ws.addEventListener('open',resolve,{once:true});ws.addEventListener('error',reject,{once:true});});
 ws.addEventListener('message',event=>{const m=JSON.parse(String(event.data)),p=pending.get(m.id);if(p){pending.delete(m.id);if(m.error)p.reject(Error(JSON.stringify(m.error)));else p.resolve(m.result);}});
 const responses=[],errors=[],readbacks=[];
 let transferRequest='';
 const account={state:'PENDING_ROLE',employeeId:'HF133-MANAGER',fullName:'Synthetic Manager',email:'hf133-manager@example.invalid',legalEntityId:'HF133-DD',siteId:'EMPLOYMENT-ADMIN',expiresAt:Math.floor(Date.now()/1000)+600,registrationWarehouses:[],scopes:[],phase1DirectEnabled:true,phase1InventoryEnabled:true,qrMediaEnabled:false};
 // Only the synthetic browser account bootstrap is stubbed. All Stores reads and writes
 // run through the real command parsers and scoped PG workers on the fixture socket.
 ws.addEventListener('message',async event=>{
  const {method,params}=JSON.parse(String(event.data));if(method!=='Fetch.requestPaused')return;
  const {request,requestId}=params;
  let result,status=200;
  try{
   assert.equal(new URL(request.url).origin,base);
   const p=JSON.parse(request.postData);
   if(request.url.endsWith('/employee-account'))result=account;
   else if(request.url.endsWith('/phase1-inventory'))result=await call(manager,p);
   else if(request.url.endsWith('/phase1-direct'))result=await admin(manager,p);
   else throw Error('Unexpected request');
   readbacks.push(p.action);
   if(result.state==='COMMITTED'&&p.action==='TRANSFER')transferRequest=p.requestId;
   if(result.state==='COMMITTED'){responses.push(p.action);console.log('Manager UI committed',p.action);}
  }catch(e){errors.push(String(e));console.error(String(e));status=422;result={code:'FIXTURE_ERROR'};}
  await send('Fetch.fulfillRequest',{requestId,responseCode:status,responseHeaders:[{name:'Content-Type',value:'application/json'}],body:Buffer.from(JSON.stringify(result)).toString('base64')}).catch(()=>{});
 });
 await send('Fetch.enable',{patterns:['employee-account','phase1-inventory','phase1-direct'].map(x=>({urlPattern:base+'/api/hft/'+x}))});
 await send('Page.enable');await send('Runtime.enable');await send('Page.navigate',{url:base+'/stores/direct'});
 const click=async name=>wait(()=>run(`(()=>{const b=Array.from(document.querySelectorAll('button')).find(b=>b.innerText.trim().split('\\n')[0]===${JSON.stringify(name)}&&!b.disabled);if(!b)return false;b.click();return true})()`),name,9000);
 const input=async(label,value)=>wait(()=>run(`(()=>{const e=[...document.querySelectorAll('label')].find(l=>l.textContent.trim().startsWith(${JSON.stringify(label)}))?.querySelector('input,select,textarea');if(!e||e.disabled)return false;let v=${JSON.stringify(value)};if(e.tagName==='SELECT'){const opt=[...e.options].find(x=>x.textContent.includes(v)&&x.value);if(!opt)return false;v=opt.value;}Object.getOwnPropertyDescriptor(Object.getPrototypeOf(e),'value').set.call(e,v);e.dispatchEvent(new Event(e.tagName==='SELECT'?'change':'input',{bubbles:true}));return true})()`),label,9000);
 const saved=async(action)=>wait(()=>responses.at(-1)===action && run("!sessionStorage.getItem('hf133.pending') && !sessionStorage.getItem('hf147.supplier.pending')"),action,9000);
 await click('Manual Inward');await click('+ Add new supplier');
 await input('Supplier code','HF194-UI');await input('Supplier name','Fixture Parts Limited');await click('Save supplier and select');await saved('CREATE');
 await input('Invoice / actual','UI-194');await input('Invoice date','2026-12-01');await input('Item / version','HF133-BATCH / V1');await input('Invoice quantity','5');await click('Save invoice line');await saved('INVOICE_LINE');
 await input('Actual delivery reference','UI-DEL');await input('Storage position','BIN1');await input('Batch number','UILOT');await input('Actually delivered','5');await input('QC accepted','4');await input('Actual QC observation','One damaged unit excluded');await click('Record QC and post accepted stock');await saved('RECEIVE');
 await click('Manual Outward');
 await click('Browse catalogue / search by make or rating');await click('Show all items');
 await wait(()=>run("document.querySelector('dialog[aria-labelledby=variant-title]')?.innerText.includes('Next matches')"),'Outward catalogue');
 await input('Item code, name, make or rating','HF133-BATCH');await click('Search catalogue');
 await click('Use HF133-BATCH / V1');await input('Available stock source','UILOT');
 await click('Issue by name');await input('Full name','Fixture Name');await input('Quantity','2');await input('Purpose','Fixture purpose');await click('Post material issue');await saved('ISSUE');
 await click('Employee custody / returns');await click('Return');await input('Returned quantity','3');await input('Actual inspection observation','Undamaged');assert.equal(await run("[...document.querySelectorAll('button')].find(b=>b.innerText==='Post return').disabled"),true);
 await input('Returned quantity','1');await click('Post return');await saved('RETURN');
 await click('Location balances');
 await input('Location','BIN1');
 await wait(()=>run("Array.from(document.querySelectorAll('label')).some(l=>l.textContent.trim().startsWith('Location')&&l.querySelector('select')?.value==='BIN1')"),'Source filter',9000);
 await wait(()=>run("document.querySelector('[aria-label=\"Transfer access\"]')?.innerText.includes('From HF101-WH')&&!document.querySelector('dialog[open]')"),'Transfer access before opening a form',9000);
 await wait(()=>run("(()=>{const b=[...document.querySelectorAll('tr')].find(r=>r.innerText.includes('UILOT')&&r.innerText.includes('AVAILABLE'))?.querySelector('button');if(b?.innerText!=='Transfer'||b.disabled)return false;b.click();return true})()"),'Transfer row',9000);
 await input('Destination','BIN2');await input('Quantity','4');assert.equal(await run("[...document.querySelectorAll('button')].find(b=>b.innerText==='Post transfer').disabled"),true);
 await input('Quantity','2');await click('Post transfer');await saved('TRANSFER');
 await wait(()=>run("Array.from(document.querySelectorAll('tr')).some(r=>r.innerText.includes('UILOT')&&r.innerText.includes('BIN2')&&r.innerText.includes('AVAILABLE')&&r.querySelector('mark')?.textContent==='Transfer destination')&&Array.from(document.querySelectorAll('label')).some(l=>l.textContent.trim().startsWith('Location')&&l.querySelector('select')?.value==='BIN2')"),'Destination balance after transfer',9000);
 await click('View item across all positions');
 await wait(()=>run("['BIN1','BIN2'].every(bin=>Array.from(document.querySelectorAll('tr')).some(r=>r.innerText.includes('UILOT')&&r.innerText.includes(bin)&&r.innerText.includes('AVAILABLE')))"),'Both shelves',9000);
 console.log('HF203 destination balance and both shelf readback PASS');
 await send('Page.navigate',{url:base+'/stores/direct'});
 await input('Location','BIN1');
 await wait(()=>run("Array.from(document.querySelectorAll('tr')).some(r=>r.innerText.includes('UILOT')&&r.innerText.includes('BIN1'))&&!Array.from(document.querySelectorAll('tr')).some(r=>r.innerText.includes('UILOT')&&r.innerText.includes('BIN2'))"),'Source only',9000);
 await click('Operation history');
 assert.ok(transferRequest);
 const transferRow=`Array.from(document.querySelectorAll('tr')).find(r=>r.innerText.includes(${JSON.stringify(transferRequest)}))`;
 await wait(()=>run(`(()=>{const b=(${transferRow})?.querySelector('button');if(b?.innerText!=='Check destination stock'||b.disabled)return false;b.click();return true})()`),'Select exact transfer',9000);
 await wait(()=>run(`(${transferRow})?.innerText.includes('Current stock at BIN2:')`),'Historical transfer destination',9000).catch(async e=>{console.error(await run(`(${transferRow})?.innerText`));throw e;});
 const detail=await run(`(${transferRow}).innerText`);
 assert.ok(detail.includes('BIN1 → BIN2')&&detail.includes('UILOT'),detail);
 console.log('HF205 historical destination readback PASS');
 await click('Open destination balance');
 const destinationRow="Array.from(document.querySelectorAll('tr')).find(r=>r.querySelector('mark')?.textContent==='Transfer destination')";
 await wait(()=>run(`(${destinationRow})?.innerText.includes('UILOT')&&(${destinationRow})?.innerText.includes('BIN2')`),'Exact transfer account',9000);
 await run(`Array.from((${destinationRow}).querySelectorAll('button')).find(b=>b.innerText==='Count').click()`);
 await wait(()=>run("Array.from(document.querySelectorAll('dialog,[role=dialog]')).some(d=>d.innerText.includes('BIN2')&&d.innerText.includes('Batch UILOT')&&d.innerText.includes('Saving a count'))"),'Destination count identity',9000);
 await click('Cancel');
 await click('Operation history');
 await click('Location balances');
 await wait(()=>run("['BIN1','BIN2'].every(bin=>Array.from(document.querySelectorAll('tr')).some(r=>r.innerText.includes('UILOT')&&r.innerText.includes(bin)))"),'History clears stale shelf',9000);
 console.log('HF206 exact destination, count identity and shelf filter reset PASS');
 assert.deepEqual(errors,[]);assert.deepEqual(responses,['CREATE','INVOICE_LINE','RECEIVE','ISSUE','RETURN','TRANSFER']);
 console.log('HF194 mounted manager flow PASS');
 const links=await run("Array.from(document.querySelectorAll('a[data-nav-path]'),a=>a.getAttribute('data-nav-path'))");
 const targets={'/stores/dispatch':'DISPATCH_DRAFT_LIST','/stores/inventory':'HISTORY','/stores/count':'BALANCES','/stores/grn':'INVOICES','/stores/receiving':'INVOICES','/stores/issue':'CATALOG','/sfg':'SFG_DIRECTORY','/mis':'OPERATIONAL_MIS','/masters/direct':'LIST','/employee/account':'CONTEXT'};
 for(const [path,action] of Object.entries(targets)){
  assert.ok(links.includes(path),path+' missing in '+JSON.stringify(links));
  readbacks.length=0;
  const route=await fetch(base+path,{redirect:'manual'});
  let destination=path;
  if(route.status===307){
   const target=new URL(route.headers.get('location'),base);
   assert.ok(['127.0.0.1','localhost'].includes(target.hostname)&&target.port===String(PORT));
   assert.equal(target.pathname,'/stores/direct');
   // Keep the same fixture origin for the browser's intercepted account requests.
   destination=target.pathname+target.search;
  }else assert.equal(route.status,200);
  await send('Page.navigate',{url:base+destination});
  await wait(()=>readbacks.includes(action)&&run("document.querySelector('main')!==null && document.body.innerText.includes('Synthetic Manager')"),path+' '+action,9000);
  if(path==='/employee/account'){
   await click('Check Stores access');
   await wait(()=>run("document.body.innerText.includes('Inventory access and dispatch permission verified for HF101-WH')"),'HF200_MANAGER_ACCESS');
   assert.ok(readbacks.includes('DISPATCH_DRAFT_LIST'));
   console.log('HF200 scoped manager access check PASS');
  }
  if(path==='/stores/dispatch'){
   await click('Enter from paper');
   await wait(()=>run("document.querySelector('dialog[open]')?.innerText.includes('Outward tax invoice draft')"),'Manager invoice dialog');
   await click('Cancel');
  }
  assert.deepEqual(errors,[],path+' '+errors.join(' '));
  console.log('HF199 manager route',path,action);
 }
 assert.deepEqual(responses,['CREATE','INVOICE_LINE','RECEIVE','ISSUE','RETURN','TRANSFER']);
}catch(e){if(ws)console.error((await run('document.body.innerText')).slice(-1300));throw e;}
finally{if(ws)ws.close();for(const c of [browser,server])if(c?.pid)try{process.kill(-c.pid,'SIGTERM');}catch{}await sleep(350);if(tmp)await rm(tmp,{recursive:true,force:true,maxRetries:10,retryDelay:200});}
}
