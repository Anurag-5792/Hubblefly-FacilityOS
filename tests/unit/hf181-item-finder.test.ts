import test from 'node:test';
import assert from 'node:assert/strict';
import {needsOutwardDirectory,checkSelection,findItems,outwardExtras,specifications,type ReadItems} from '../../lib/hft/stores/item-finder.ts';
const scope={legalEntityId:'H',siteId:'S',warehouseId:'W'};
const signal=new AbortController().signal;
const esc={code:'PART-01',active:true,uom:'Each',version:'3',description:'ESC',tracking:'BATCH_SERIAL',itemGroups:['Electrical'],
 specification:{componentType:'ESC',make:'T-Motor',model:'X',partNumber:'E1',properties:[],dimensions:[{parameter:'Length',value:'2',unit:'mm'}],ratings:[{parameter:'Current',value:'40',unit:'A'},{parameter:'Voltage',value:'24',unit:'V'}]},
 versions:[{version_code:'OLD',state:'RETIRED'},{version_code:'V1',state:'ACTIVE'},{version_code:'V2',state:'ACTIVE'}],availableMicro:'2000000'};
const stock={code:'PART-01',productVersion:'V2',description:'ESC',tracking:'BATCH_SERIAL',uom:'Each'};
const directory=(rows:unknown[])=>({state:'LIST_VERIFIED',kind:'ITEM',rows});
const catalogue=(items:unknown[])=>({state:'CATALOG_VERIFIED',items});
const read:ReadItems=async api=>api==='phase1-direct'?directory([esc]):catalogue([stock]);
test('HF181 multi-rating query keeps scope, current version options and independent measurements',async()=>{
 const calls:unknown[]=[];
 const search:ReadItems=async(api,body,s)=>{calls.push(body);return read(api,body,s);};
 const {items}=await findItems(search,scope,'  t motor 40A esc  ','',signal);
 assert.deepEqual(calls[0],{action:'LIST',kind:'ITEM',query:'t motor 40A esc',after:'',hostEntity:'H',hostSite:'S',hostWarehouse:'W'});
 assert.deepEqual(items[0].versions,['V1','V2']);
 assert.deepEqual(specifications(items[0]).slice(-3),[['Length','2 mm'],['Current','40 A'],['Voltage','24 V']]);
 assert.deepEqual(await checkSelection(search,scope,items[0],'V2',signal),stock);
 assert.deepEqual(calls[2],{action:'CATALOG',query:'PART-01',hostEntity:'H',hostSite:'S',hostWarehouse:'W'});
});
test('HF181 refuses ambiguous, stale, retired or conflicting stock selections',async()=>{
 const [pick]=(await findItems(read,scope,'esc','',signal)).items;
 for(const patch of [{uom:'kg'},{version:'4'},{specification:null},{active:false},{versions:[]},{tracking:'NONE'}]){
  await assert.rejects(checkSelection(async()=>directory([{...esc,...patch}]),scope,pick,'V2',signal),/changed/);
 }
 await assert.rejects(checkSelection(read,scope,pick,'OLD',signal),/changed/);
 for(const rows of [[],[stock,stock],[{...stock,uom:'Sets'}],[{...stock,code:'PART-011'}],[{...stock,productVersion:'V1'}]]){
  await assert.rejects(checkSelection(async api=>api==='phase1-direct'?directory([esc]):catalogue(rows),scope,pick,'V2',signal),/changed/);
 }
});
test('HF181 full directory pages and cancellation never infer a match',async()=>{
 const list=Array.from({length:101},(_,i)=>({...esc,code:String(1000+i)}));
 const page=await findItems(async()=>directory(list),scope,'40 A','',signal);
 assert.equal(page.items.length,100);assert.equal(page.next,'1099');
 await assert.rejects(findItems(async()=>directory(list),scope,'40 A',page.next,signal));
 await assert.rejects(findItems(async()=>directory([esc,esc]),scope,'ESC','',signal));
 await assert.rejects(findItems(async()=>({state:'DENIED'}),scope,'A','',signal));
 const c=new AbortController();
 await assert.rejects(findItems(async()=>{c.abort();return directory([esc]);},scope,'A','',c.signal));
});
test('HF181 battery search retains chemistry, voltage, capacity and continuous and burst C-ratings',async()=>{
 const ratings=[['Nominal voltage','22.2','V'],['Capacity','16000','mAh'],['Continuous C-rating','8','C'],['Burst C-rating','12','C']].map(([parameter,value,unit])=>({parameter,value,unit}));
 const battery={...esc,specification:{...esc.specification,componentType:'Battery',properties:[{parameter:'Chemistry',value:'LiPo'}],ratings}};
 const r=await findItems(async()=>directory([battery]),scope,'Battery LiPo 16000mAh','',signal);
 const fields=Object.fromEntries(specifications(r.items[0]));
 assert.deepEqual([fields.Chemistry,fields.Capacity,fields['Nominal voltage'],fields['Continuous C-rating'],fields['Burst C-rating']],['LiPo','16000 mAh','22.2 V','8 C','12 C']);
});

test('UAT-020 outward browsing reaches every page and rechecks an item beyond the first 100',async()=>{
 const rows=Array.from({length:205},(_,i)=>({...esc,code:'PART-'+(1000+i)}));
 const calls:string[]=[];
 const browse:ReadItems=async(api,body)=>{
  const p=body as {query:string;after:string};
  assert.equal(api,'phase1-direct');
  assert.deepEqual(body,{action:'LIST',kind:'ITEM',hostEntity:'H',hostSite:'S',hostWarehouse:'W',query:'',after:p.after});
  calls.push(p.after);
  return directory(rows.filter(r=>r.code>p.after).slice(0,101));
 };
 const first=await findItems(browse,scope,'','',signal,true);
 const second=await findItems(browse,scope,'',first.next,signal,true);
 const last=await findItems(browse,scope,'',second.next,signal,true);
 assert.deepEqual(calls,['','PART-1099','PART-1199']);
 assert.equal(last.next,'');
 assert.deepEqual([...first.items,...second.items,...last.items].map(r=>r.code),rows.map(r=>r.code));
 const target={...stock,code:rows[100].code};
 const verify:ReadItems=async(api,body)=>{
  assert.equal((body as {query:string}).query,target.code);
  return api==='phase1-direct'?directory([rows[100]]):catalogue([target]);
 };
 assert.deepEqual(await checkSelection(verify,scope,second.items[0],'V2',signal),target);
 await assert.rejects(findItems(browse,scope,'','',signal),/Enter a code/);
 await assert.rejects(findItems(async()=>({state:'DENIED'}),scope,'','',signal,true));
});

test('UAT-020 retest: main selector adds later materials and SFG versions once, scoped to the submitted filter',async()=>{
 const rows=Array.from({length:205},(_,i)=>({...esc,code:'SFG-'+(1000+i),active:i!==103}));
 const first=rows.slice(0,50).flatMap(r=>['V1','V2'].map(productVersion=>({...stock,code:r.code,productVersion})));
 const calls:string[]=[];
 const readPage:ReadItems=async(api,body)=>{
  const {after}=body as {after:string};
  assert.equal(api,'phase1-direct');
  assert.deepEqual(body,{action:'LIST',kind:'ITEM',hostEntity:'H',hostSite:'S',hostWarehouse:'W',query:'SFG-',after});
  calls.push(after);
  return directory(rows.filter(r=>r.code>after).slice(0,101));
 };
 const extra=await outwardExtras(readPage,scope,'SFG-',first,signal);
 assert.deepEqual(calls,['','SFG-1099','SFG-1199']);
 const choices=[...first,...extra].map(x=>[x.code,x.productVersion]);
 assert.deepEqual(choices,rows.filter(r=>r.active).flatMap(r=>['V1','V2'].map(v=>[r.code,v])));
 const end=extra[extra.length-1];
 const target={...stock,code:'SFG-1204'};
 const verify:ReadItems=async api=>api==='phase1-direct'?directory([rows[204]]):catalogue([target]);
 assert.deepEqual(await checkSelection(verify,scope,end.match,end.productVersion,signal),target);
 await assert.rejects(checkSelection(async api=>api==='phase1-direct'?directory([rows[204]]):catalogue([]),scope,end.match,'V2',signal),/changed/);
});
test('UAT-020 retest: abort, denial or missing page boundary cannot publish a partial list',async()=>{
 const rows=Array.from({length:105},(_,i)=>({...esc,code:'MAT-'+(1000+i)}));
 const first=rows.slice(0,100).map(r=>({...stock,code:r.code}));
 for(const response of [{state:'DENIED'},directory(rows.slice(101)),directory([])]){
  await assert.rejects(outwardExtras(async(_,body)=>(body as {after:string}).after?response:directory(rows.slice(0,101)),scope,'',first,signal));
 }
 const c=new AbortController();
 await assert.rejects(outwardExtras(async()=>{c.abort();return directory(rows.slice(0,101));},scope,'',first,c.signal));
});

test('UAT-020 filtered outward search includes directory-only matches and still verifies the stock version',async()=>{
 for(const n of [0,1,99,100])assert.ok(needsOutwardDirectory(true,n,'T-Motor'));
 assert.equal(needsOutwardDirectory(false,100,'T-Motor'),false);
 assert.equal(needsOutwardDirectory(true,3,' '),false);
 const extra=await outwardExtras(async(_,body)=>{
  assert.equal((body as {query:string}).query,'T-Motor');
  return directory([esc]);
 },scope,'T-Motor',[],signal);
 assert.deepEqual(extra.map(x=>x.productVersion),['V1','V2']);
 assert.deepEqual(await checkSelection(read,scope,extra[1].match,'V2',signal),stock);
 await assert.rejects(checkSelection(async api=>api==='phase1-direct'?directory([esc]):catalogue([]),scope,extra[1].match,'V2',signal));
});
