/** Mounted Chromium multi-line scanner and print command with explicit fixture API; no live credentials. */
import assert from 'node:assert/strict';
import QRCode from 'qrcode';
import {spawn,execFileSync} from 'node:child_process';
import {mkdtemp,readFile,rm} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join,resolve} from 'node:path';
import {fileURLToPath} from 'node:url';
import {setTimeout as sleep} from 'node:timers/promises';
const ROOT=resolve(fileURLToPath(new URL('../..',import.meta.url))),PORT=31203,base='http://127.0.0.1:'+PORT;
let server,browser,ws,tmp,sequence=0,tail='';
const pending=new Map();
async function wait(f,label,ms=25000){const end=Date.now()+ms;while(Date.now()<end){try{if(await f())return;}catch{}await sleep(100);}throw Error('HF103_TIMEOUT_'+label+'; '+tail.slice(-1200));}
function chrome(){for(const name of ['google-chrome','google-chrome-stable','chromium','chromium-browser'])try{return execFileSync('which',[name],{encoding:'utf8'}).trim();}catch{}throw Error('CHROME_MISSING');}
function send(method,params={}){const id=++sequence;return new Promise((resolve,reject)=>{pending.set(id,{resolve,reject});ws.send(JSON.stringify({id,method,params}));});}
async function run(expression){const r=await send('Runtime.evaluate',{expression,returnByValue:true,awaitPromise:true,userGesture:true});if(r.exceptionDetails)throw Error('JS '+JSON.stringify(r.exceptionDetails));return r.result?.value;}
const has=t=>run('document.body.innerText.includes('+JSON.stringify(t)+')');
async function click(t){await wait(()=>run('[...document.querySelectorAll("button")].some(b=>b.textContent.trim()==='+JSON.stringify(t)+'&&!b.disabled)'),'BUTTON_'+t);await run('[...document.querySelectorAll("button")].find(b=>b.textContent.trim()==='+JSON.stringify(t)+'&&!b.disabled).click()');}
async function field(label,value){await run('(()=>{const l=[...document.querySelectorAll("label")].find(l=>l.textContent.trim().startsWith('+JSON.stringify(label)+'));const e=l?.querySelector("input");if(!e||e.disabled)throw Error("FIELD");Object.getOwnPropertyDescriptor(HTMLInputElement.prototype,"value").set.call(e,'+JSON.stringify(value)+');e.dispatchEvent(new Event("input",{bubbles:true}));e.dispatchEvent(new Event("change",{bubbles:true}));})()');}
const qr=await QRCode.toDataURL('HFTQ2-12345678-1234-4234-8234-123456789abc',{width:320,margin:4});
const mock=`(()=>{
 const original=window.fetch.bind(window);window.__calls=[];window.__cameraCode='';window.__printed=0;
 window.print=()=>{window.__printed++;};
 // Use a real browser MediaStream/video pipeline with fake capture device in CI.
 // The decoder's input event is controlled here; real physical decoding is NOT claimed.
 window.BarcodeDetector=class{async detect(){return window.__cameraCode?[{rawValue:window.__cameraCode}]:[];}};
 const scope={legalEntityId:'FIXTURE-HFT',siteId:'FIXTURE-SITE',warehouseId:'FIXTURE-WH'};
 const ids={PART1:{kind:'ITEM',fields:{itemCode:'PART1',productVersion:'V1',uom:'EA',controlType:'NONE'}},PART2:{kind:'ITEM',fields:{itemCode:'PART2',productVersion:'V2',uom:'EA',controlType:'NONE'}},BIN1:{kind:'LOCATION',fields:{locationId:'BIN1',leaf:true}},BIN2:{kind:'LOCATION',fields:{locationId:'BIN2',leaf:true}},GRN1:{kind:'GRN',fields:{grnId:'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',supplierId:'SUP1',invoiceNumber:'INV1'}}};
 window.fetch=async(input,options={})=>{
  const path=typeof input==='string'?input:new URL(input.url).pathname;
  if(!['/api/hft/employee-account','/api/hft/qr-media'].includes(path))return original(input,options);
  const p=JSON.parse(options.body);window.__calls.push(p);
  if(path==='/api/hft/employee-account')return Response.json({state:'ROLE_ASSIGNED',employeeId:'FIXTURE-OWNER',fullName:'Synthetic owner',email:'owner@example.invalid',...scope,expiresAt:Math.floor(Date.now()/1000)+600,registrationWarehouses:['FIXTURE-WH'],scopes:[{warehouseId:'FIXTURE-WH',permissions:['roles.read','roles.manage','stock.read']}]});
  if(window.__denied)return Response.json({code:'HF102_SESSION_REQUIRED'},{status:401});
  if(p.action==='RESOLVE'){
   const codes={PART1:'HFTQ2-12345678-1234-4234-8234-123456789ab1',PART2:'HFTQ2-12345678-1234-4234-8234-123456789ab2',BIN1:'HFTQ2-12345678-1234-4234-8234-123456789ab3',BIN2:'HFTQ2-12345678-1234-4234-8234-123456789ab4',GRN1:'HFTQ2-12345678-1234-4234-8234-123456789ab5'};const key=ids[p.code]?p.code:Object.keys(codes).find(k=>codes[k]===p.code);const id=ids[key];
   return id?Response.json({state:'LABEL_RESOLVED',stockChanged:false,...scope,...id,code:codes[key]}):Response.json({code:'HF102_IDENTITY_UNAVAILABLE'},{status:404});
  }
  if(p.action==='ISSUE_LABEL'&&p.kind==='ITEM')return Response.json({state:'LABEL_ISSUED',stockChanged:false,code:'HFTQ2-12345678-1234-4234-8234-123456789abc',kind:'ITEM',qrDataUrl:${JSON.stringify(qr)}});
  return Response.json({code:'HF102_INPUT_DENIED'},{status:422});
 };
})();`;
try{
 const commit=process.env.GITHUB_SHA;if(!/^[0-9a-f]{40}$/.test(commit||''))throw Error('EXACT_SOURCE_REQUIRED');
 tmp=await mkdtemp(join(tmpdir(),'hf103-mounted-'));
 server=spawn(process.execPath,['node_modules/next/dist/bin/next','start','-H','127.0.0.1','-p',String(PORT)],{cwd:ROOT,detached:true,stdio:['ignore','pipe','pipe'],env:{...process.env,NODE_ENV:'production',VERCEL_ENV:'preview',HFT_ENVIRONMENT:'retained-stores-nonproduction',
  HFT_EMPLOYEE_LOGIN_PROFILE:'HFT_R1_CANONICAL_EMPLOYEE_LOGIN_V1',HFT_EMPLOYEE_LOGIN_SOURCE_COMMIT:commit,VERCEL_GIT_COMMIT_SHA:commit,HFT_EMPLOYEE_LOGIN_ADMISSION_SHA256:'b'.repeat(64),
  HFT_AUTH_SOURCE:'verified',HFT_OPERATIONS_SOURCE:'database',HFT_LIVE_POSTING_ENABLED:'false',HFT_ROLE_ASSIGNMENT_RUNTIME_PROFILE:'HFT_R1_APP_ROLES_RETAINED_NP_077_V1',
  HFT_ROLE_RESOURCE_PROJECT:'wandering-cake-50222227',HFT_ROLE_RESOURCE_BRANCH:'br-shiny-night-b3qgsj8t',HFT_ROLE_PG_DATABASE:'hft_r1_retained_masters_np077',HFT_ROLE_PG_SERVER_VERSION_NUM:'180007',
  HFT_SESSION_ISSUER:'hft-r1-employee-v1',HFT_SESSION_AUDIENCE:'hft-r1-canonical-employee-v1',HFT_PUBLIC_ORIGIN:'https://fixture.example.invalid',NEXT_TELEMETRY_DISABLED:'1',HFT_ENABLE_PREVIEW_NEON_DISCOVERY:'false',HFT_HF102_QR_MEDIA_PROFILE:'HFT_R1_QR_MEDIA_RETAINED_V1',HFT_HF102_QR_MEDIA_PG_LOGIN:'hft_r1_qr_media_np_login',HFT_HF102_QR_MEDIA_ADMISSION_SHA256:'c'.repeat(64)}});
 for(const stream of [server.stdout,server.stderr])stream.on('data',v=>tail=(tail+String(v)).slice(-3000));
 await wait(async()=>(await fetch(base+'/stores/identity')).status===200,'NEXT_START',75000);
 const html=await (await fetch(base+'/stores/identity')).text();assert.match(html,/Stores identity and photographs/);assert.ok(!html.includes('Synthetic Employee A'));
 for(const path of ['/api/hft/employee-account','/api/hft/qr-media']){
  const res=await fetch(base+path,{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({action:'CONTEXT'})});assert.equal(res.status,401,path);assert.match(res.headers.get('cache-control')||'',/no-store/);
 }
 for(const path of ['/api/hft/stores/receive','/api/hft/mis','/api/hft/intake','/api/hft/live-masters']){
  const res=await fetch(base+path,{method:'POST'});assert.equal(res.status,503,path);assert.equal((await res.json()).code,'HF101_ROUTE_NOT_ADMITTED');
 }
 assert.equal((await fetch(base+'/api/hft/live-masters/auth/start?return=employee',{redirect:'manual'})).status,503);
 browser=spawn(chrome(),['--headless=new','--no-sandbox','--disable-dev-shm-usage','--disable-gpu','--use-fake-device-for-media-stream','--use-fake-ui-for-media-stream','--no-first-run','--no-default-browser-check','--remote-allow-origins=*','--remote-debugging-port=0','--user-data-dir='+join(tmp,'chrome'),'about:blank'],{detached:true,stdio:'ignore'});
 const portFile=join(tmp,'chrome','DevToolsActivePort');await wait(async()=>Boolean((await readFile(portFile,'utf8')).trim()),'CHROME_START',30000);
 const port=Number((await readFile(portFile,'utf8')).split('\n')[0]);
 const tab=(await(await fetch('http://127.0.0.1:'+port+'/json/list')).json()).find(x=>x.type==='page');assert.ok(tab);
 ws=new WebSocket(tab.webSocketDebuggerUrl);await new Promise((resolve,reject)=>{ws.addEventListener('open',resolve,{once:true});ws.addEventListener('error',reject,{once:true});});
 ws.addEventListener('message',event=>{const m=JSON.parse(String(event.data)),p=pending.get(m.id);if(p){pending.delete(m.id);if(m.error)p.reject(Error(JSON.stringify(m.error)));else p.resolve(m.result);}});
 await send('Page.enable');await send('Runtime.enable');await send('Page.addScriptToEvaluateOnNewDocument',{source:mock});await send('Page.navigate',{url:base+'/stores/identity'});

 await wait(()=>has('Universal scan preparation'),'MOUNTED');
 await field('Registered code or alias','PART1');await click('Resolve scan');await wait(()=>has('Fields populated'),'FIRST');
 await click('Add transaction line');
 const lineText=i=>run('document.querySelectorAll("[aria-label^=\\\"Transaction line \\\"]")['+i+'].innerText');
 await field('Registered code or alias','PART2');await click('Resolve scan');await wait(async()=>String(await lineText(1)).includes('PART2'),'SECOND');
 assert.ok(String(await lineText(0)).includes('PART1'));assert.ok(!String(await lineText(0)).includes('PART2'));
 // Wedge while the unrelated line quantity input is focused.
 await run('document.querySelector("[aria-label=\\\"Transaction line 1\\\"] input").focus()');
 async function wedge(code){await run('(()=>{const el=document.activeElement;for(const key of '+JSON.stringify(['F9',...code,'Enter'])+')el.dispatchEvent(new KeyboardEvent("keydown",{key,bubbles:true,cancelable:true}));})()');}
 await wedge('BIN1');await wait(()=>has('Choose the line for this scan:'),'AMBIGUOUS');
 await click('Apply to line 1');await wait(async()=>String(await lineText(0)).includes('BIN1'),'CHOSEN');
 assert.ok(!String(await lineText(1)).includes('BIN1'));assert.equal(await run('document.querySelector("[aria-label=\\\"Transaction line 1\\\"] input").value'),'');
 await field('Actual quantity','2');await click('Validate line 1');await wait(()=>has('Incomplete / invalid:'),'VALIDATOR');
 // Camera device/video and detector event path; label payload is synthetic.
 await run('window.__cameraCode="BIN2"');await click('Scan with camera');
 await wait(()=>run('!!document.querySelector("video")?.srcObject?.getVideoTracks()?.length'),'CAMERA_STREAM');
 await wait(async()=>String(await lineText(1)).includes('BIN2'),'CAMERA_ROUTED');
 await click('Stop camera');await wait(()=>run('!document.querySelector("video")'),'CAMERA_STOP');
 await field('Item code','PART1');await field('Product version','V1');await field('Issuance evidence SHA-256','a'.repeat(64));await field('Reason','Fixture label issuance');
 await click('Issue registered label');await wait(()=>has('Download printable QR PNG'),'LABEL');
 assert.ok(await run('document.querySelector("img[alt=\\\"Registered QR label\\\"]").src.startsWith("data:image/png;base64,")'));
 await click('Print label');assert.equal(await run('window.__printed'),1);
 assert.ok((await send('Page.printToPDF',{printBackground:true})).data.length>1000);
 assert.equal(await run('window.__calls.some(x=>x.action==="POST"||Object.hasOwn(x,"quantity"))'),false);
 await run('window.__denied=true');await field('Registered code or alias','PART1');await click('Resolve scan');await wait(()=>has('Sign in with registered email'),'SESSION_DENIED');
 assert.equal(await run('document.querySelectorAll("[aria-label^=\\\"Transaction line \\\"]").length'),0);
 console.log('HF103_MOUNTED=PASS; actual Chromium multi-line routing, focus-independent wedge, fake-device MediaStream camera pipeline, QR PNG/print/PDF, session loss; fixture API, no physical scanner/decoder or live authority');
}catch(e){console.error('HF103_MOUNTED=FAIL',e);process.exitCode=1;}
finally{if(ws)ws.close();for(const c of [browser,server])if(c?.pid)try{process.kill(-c.pid,'SIGTERM');}catch{}await sleep(350);if(tmp)await rm(tmp,{recursive:true,force:true,maxRetries:10,retryDelay:200});}
