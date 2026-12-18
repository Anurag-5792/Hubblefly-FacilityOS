import assert from 'node:assert/strict';
import test from 'node:test';
import {readRoutineActivity,routineWindow} from '../../lib/hft/planning/routine-activity.ts';
const scope={legalEntityId:'HFT',siteId:'HFT-BILASPUR',warehouseId:'HFT-STORE'};
const asOf='2026-12-18T08:14:00.000Z';
const id=(n:number)=>'00000000-0000-4000-8000-'+String(n).padStart(12,'0');
function op(n:number,action:string,recordedAt:string,changed=true){return {requestId:id(n),action,recordedAt,operatorId:'OP1',result:{state:'COMMITTED',requestId:id(n),commandId:id(n),stockChanged:changed,code:'TEST',uom:'Nos',quantityMicro:'1000000',movements:[{deltaMicro:'-1000000'},{deltaMicro:'1000000'}]}};}
test('scope-specific cutover excludes known pre-cutover test, opening and future rows; count committed routine only',async()=>{
 const all=[op(1,'ISSUE','2026-12-14T16:55:00.000Z'),op(2,'OPENING','2026-12-18T07:00:00.000Z'),op(3,'RECEIVE','2026-12-18T08:00:00.000Z'),op(4,'ISSUE','2026-12-18T08:01:00.000Z'),op(5,'ISSUE','2026-12-18T08:01:00.000Z',false),op(6,'ISSUE','2026-12-18T09:00:00.000Z')];
 let calls=0;
 const result=await readRoutineActivity(async()=>{calls++;return {state:'HISTORY_VERIFIED',rows:all};},scope,asOf,new AbortController().signal);
 assert.equal(calls,4);assert.equal(result.inward,1);assert.equal(result.outward,1);assert.deepEqual(result.rows.map(x=>x.requestId),[id(4),id(3)]);assert.equal(result.since,'2026-12-17T11:19:44.927Z');
});
test('other warehouse uses its own current IST day, not HFT cutover',()=>assert.deepEqual(routineWindow({...scope,warehouseId:'OTHER'},'2026-12-18T00:00:00.000Z'),{since:'2026-12-17T18:30:00.000Z',window:'Today (IST)'}));
test('verified empty history is zero, denied/malformed/unstable results are not zero',async()=>{
 const signal=new AbortController().signal;
 assert.equal((await readRoutineActivity(async()=>({state:'HISTORY_VERIFIED',rows:[]}),scope,asOf,signal)).outward,0);
 await assert.rejects(readRoutineActivity(async()=>({state:'DENIED',rows:[]}),scope,asOf,signal));
 const malformed=op(1,'RECEIVE','2026-12-18T07:50:00.000Z');malformed.result.movements=[{deltaMicro:'-1000000'},{deltaMicro:'2000000'}];
 await assert.rejects(readRoutineActivity(async()=>({state:'HISTORY_VERIFIED',rows:[malformed]}),scope,asOf,signal));
 let calls=0;
 await assert.rejects(readRoutineActivity(async()=>({state:'HISTORY_VERIFIED',rows:++calls<=2?[]:[op(2,'RECEIVE','2026-12-18T07:51:00.000Z')]}),scope,asOf,signal));
});
test('paged operation read validates lookahead and records whole routine count without counting duplicates',async()=>{
 const rows=Array.from({length:102},(_,i)=>op(i+1,'RECEIVE','2026-12-18T07:51:00.000Z'));
 const result=await readRoutineActivity(async(body)=>{
  const p=body as {query:string;after:string};return {state:'HISTORY_VERIFIED',rows:p.query==='RECEIVE'?rows.filter(x=>x.requestId>p.after).slice(0,101):[]};
 },scope,asOf,new AbortController().signal);
 assert.equal(result.inward,102);assert.equal(result.outward,0);
});
