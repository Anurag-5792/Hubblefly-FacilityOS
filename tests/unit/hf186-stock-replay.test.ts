import test from 'node:test';
import assert from 'node:assert/strict';
import {buildStockReplay,initialReplay,readStockReplay,replayWorkbook,selectReplay} from '../../lib/hft/stores/stock-replay.ts';
import {checkPositions,type Position} from '../../lib/hft/stores/warehouse-statement.ts';
import type {MovementOperation} from '../../lib/hft/stores/movement-ledger.ts';
import {reviewWorkbookXml} from '../../lib/hft/masters/p3-xlsx-transfer.ts';

const scope={hostEntity:'H',hostSite:'S',hostWarehouse:'W'};
const id=(n:number)=>'00000000-0000-4000-8000-'+String(n).padStart(12,'0');
const account=(n:number,patch:Partial<Position>={}):Position=>({accountId:id(100+n),accountVersion:'1',code:'PART-'+n,description:n===1?'=REPLAY()':'Replay fixture',productVersion:'STOCK',uom:'Nos',tracking:'NONE',locationId:'BIN-'+n,batch:'',serial:'',bucket:'AVAILABLE',condition:'GOOD',custodianEmployeeId:'',custodianHomeEntity:null,quantityMicro:n===4?'0':'1000000',reservedMicro:'0',serialState:null,serialWarehouseId:null,serialRegistryVersion:null,serialBatchNo:null,...patch});
const operation=(n:number,p:Position,after:string,version:string,before:string|null=null,beforeVersion:string|null=null,accountId=p.accountId):MovementOperation=>({requestId:id(n),action:'OPENING',actor:'fixture',operatorId:'EMP',recordedAt:'2026-12-'+String(n).padStart(2,'0')+'T00:00:00Z',result:{code:p.code,productVersion:p.productVersion,uom:p.uom,stockChanged:true,movements:[
 {entryId:String(n*2-1),accountId:null,bucket:'EXTERNAL',location:null,deltaMicro:String(-BigInt(after)+BigInt(before??'0')),beforeVersion:null,afterVersion:null,beforeMicro:null,afterMicro:null},
 {entryId:String(n*2),accountId,bucket:p.bucket,location:p.locationId,deltaMicro:String(BigInt(after)-BigInt(before??'0')),beforeVersion,afterVersion:version,beforeMicro:before,afterMicro:after,warehouseId:'W'}]}});
test('HF186 replays exact account chains, separates unknowns and exposes gaps and orphan histories',async()=>{
 const p1=account(1,{accountVersion:'2',quantityMicro:'2000000'}),p2=account(2),p3=account(3,{accountVersion:'2',quantityMicro:'2000000'}),p4=account(4);
 const positions=checkPositions([p1,p2,p3,p4],'W');
 const operations=[operation(1,p1,'1000000','1'),operation(2,p1,'2000000','2','1000000','1'),operation(3,p3,'1000000','1'),operation(4,p3,'2000000','2','500000','0'),operation(5,p4,'0','1'),operation(6,account(6),'1000000','1',null,null,id(999))];
 const audit=buildStockReplay(positions,operations,'W');
 assert.deepEqual(audit.rows.map(x=>x.status),['Matched','Unknown','Check','Zero']);
 assert.match(audit.rows[2].replayIssues.join(' '),/gap|replay/);
 assert.equal(audit.orphans[0].accountId,id(999));
 assert.equal(selectReplay(audit.rows,{...initialReplay,status:'Review required'}).length,2);
 assert.equal(selectReplay(audit.rows,{...initialReplay,by:'Balance ID',query:p1.accountId}).length,1);
 const files=await reviewWorkbookXml(replayWorkbook(audit,audit.rows,scope,'2026-12-16T07:00:00',{...initialReplay},audit.rows.length));
 const xml=[...files.values()].join('');
 for(const value of ['Stock replay integrity','Replay_steps','Orphan account history','=REPLAY()','Revision chain has a gap or duplicate replay'])assert.ok(xml.includes(value),value);
 assert.doesNotMatch(xml,/<f[ >]/);
});
test('HF186 double-reads balances and history and refuses drift or cancellation',async()=>{
 const p=account(1),op=operation(1,p,'1000000','1'),signal=new AbortController().signal;let balances=0,history=0,drift=false;
 const read=async(body:unknown)=>{const action=(body as {action:string}).action;if(action==='BALANCES'){balances++;return {state:'BALANCES_VERIFIED',rows:[p]};}
  history++;return {state:'HISTORY_VERIFIED',rows:[drift&&history===2?{...op,actor:'changed'}:op]};};
 const audit=await readStockReplay(read,scope,signal);assert.equal(audit.rows[0].status,'Matched');assert.deepEqual([balances,history],[2,2]);
 balances=0;history=0;drift=true;await assert.rejects(readStockReplay(read,scope,signal),/changed|incomplete/);
 await assert.rejects(readStockReplay(read,scope,AbortSignal.abort()));
});
