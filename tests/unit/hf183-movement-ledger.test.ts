import test from 'node:test';
import assert from 'node:assert/strict';
import {movementFilter,movementWorkbook,readMovementLedger,selectMovements,type MovementOperation} from '../../lib/hft/stores/movement-ledger.ts';
import {reviewWorkbookXml} from '../../lib/hft/masters/p3-xlsx-transfer.ts';

const scope={hostEntity:'H',hostSite:'S',hostWarehouse:'W'};
const id=(n:number)=>'00000000-0000-4000-8000-'+String(n).padStart(12,'0');
const leg=(n:number,delta:string)=>({entryId:String(n),accountId:n%2?id(900+n):null,bucket:n%2?'AVAILABLE':'EXTERNAL',location:n%2?'BIN-1':null,deltaMicro:delta,beforeVersion:n%2?'1':null,afterVersion:n%2?'2':null,beforeMicro:n%2?'0':null,afterMicro:n%2?delta:null});
const posting=(n:number,patch:Partial<MovementOperation>={}):MovementOperation=>({requestId:id(n),action:'OPENING',actor:'fixture-subject',operatorId:'EMP-1',recordedAt:'2026-12-16T00:00:00Z',result:{code:'PART-'+n,productVersion:'STOCK',uom:'Nos',quantityMicro:'1000000',locationId:'BIN-1',batch:'LOT-183',serial:'SER-'+n,reference:'REF-'+n,stockChanged:true,movements:[leg(n*2-1,'-1000000'),leg(n*2,'1000000')]},...patch});

function fixture(){
 const rows=Array.from({length:105},(_,i)=>posting(i+1));
 const consume=posting(20,{action:'CONSUME',result:{...posting(20).result,groupRequestId:id(80)}}),assemble=posting(21,{action:'ASSEMBLE',result:{...posting(21).result,groupRequestId:id(80)}});
 const build=posting(80,{action:'BUILD',result:{code:'DRONE-A',reference:'JOB-183',stockChanged:true,lines:[{requestId:consume.requestId},{requestId:assemble.requestId}]}});
 const dispatch=posting(40,{action:'DISPATCH',result:{...posting(40).result,groupRequestId:id(90),serial:'SER-DISPATCH'}});
 const ship=posting(90,{action:'SHIP',result:{code:'SHIP-183',reference:'TDC/183',stockChanged:true,lines:[{requestId:dispatch.requestId}]}});
 for(const row of [consume,assemble,build,dispatch,ship])rows[Number(row.requestId.slice(-12))-1]=row;
 return rows;
}

test('HF183 double scan crosses the 101st-row boundary and verifies workflow groups',async()=>{
 const source=fixture(),signal=new AbortController().signal;let calls=0;
 const rows=await readMovementLedger(async body=>{calls++;const p=body as {after:string};return {state:'HISTORY_VERIFIED',rows:source.filter(x=>x.requestId>p.after).slice(0,101)};},scope,signal);
 assert.equal(calls,4);assert.equal(rows.length,105);assert.equal(rows.at(-1)?.requestId,id(105));
 assert.equal(selectMovements(rows,{...movementFilter,kind:'Manufacturing'}).length,3);
 assert.equal(selectMovements(rows,{...movementFilter,kind:'Dispatch'}).length,2);
 assert.equal(selectMovements(rows,{...movementFilter,kind:'Stock postings'}).length,103);
 assert.equal(selectMovements(rows,{...movementFilter,query:'SER-DISPATCH LOT-183'}).length,1);
});

test('HF183 rejects drift, broken group linkage, duplicates and malformed movement legs',async()=>{
 const source=fixture(),signal=new AbortController().signal;let call=0;
 await assert.rejects(readMovementLedger(async body=>{call++;const p=body as {after:string};const rows=source.filter(x=>x.requestId>p.after).slice(0,101);if(call===3)rows[0]={...rows[0],actor:'changed'};return {state:'HISTORY_VERIFIED',rows};},scope,signal),/changed|incomplete/);
 const run=(rows:MovementOperation[])=>readMovementLedger(async body=>{const p=body as {after:string};return {state:'HISTORY_VERIFIED',rows:rows.filter(x=>x.requestId>p.after).slice(0,101)};},scope,signal);
 const missing=fixture().filter(x=>x.requestId!==id(21));await assert.rejects(run(missing),/changed|incomplete/);
 const orphan=fixture();orphan[19]={...orphan[19],result:{...orphan[19].result,groupRequestId:id(81)}};await assert.rejects(run(orphan),/changed|incomplete/);
 await assert.rejects(run([posting(1),posting(1)]));
 const malformed=posting(1);malformed.result.movements=[{...leg(1,'1'),accountId:'bad'},leg(2,'-1')];await assert.rejects(run([malformed]));
});

test('HF183 complete export preserves exact large quantities and neutralises formula-like text',async()=>{
 const rows=fixture(),selected=selectMovements(rows,{...movementFilter,query:'PART-1'});
 selected[0].result.reference='=WEBSERVICE("bad")';selected[0].result.quantityMicro='9223372036854775807';
 const files=await reviewWorkbookXml(movementWorkbook(selected,scope,'2026-12-16 06:00',{...movementFilter,query:'PART-1'},rows.length));
 const xml=[...files.values()].join('');
 for(const value of ['of 105 operations','9223372036854.775807','=WEBSERVICE','BUILD and SHIP are workflow groups'])assert.ok(xml.includes(value),value);
 assert.doesNotMatch(xml,/<f[ >]/);
});
