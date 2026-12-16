import test from 'node:test';
import assert from 'node:assert/strict';
import {agingTotals,agingWorkbook,buildInventoryAging,initialAging,readInventoryAging,selectAging,type AgingRow} from '../../lib/hft/stores/inventory-aging.ts';
import {checkPositions,type Position} from '../../lib/hft/stores/warehouse-statement.ts';
import type {MovementOperation} from '../../lib/hft/stores/movement-ledger.ts';
import {reviewWorkbookXml} from '../../lib/hft/masters/p3-xlsx-transfer.ts';

const scope={hostEntity:'H',hostSite:'S',hostWarehouse:'W'};
const id=(n:number)=>'00000000-0000-4000-8000-'+String(n).padStart(12,'0');
const account=(n:number,patch:Partial<Position>={}):Position=>({accountId:id(100+n),accountVersion:'2',code:'PART-'+n,description:n===1?'=AGING()':'Synthetic part',productVersion:'STOCK',uom:'Nos',tracking:'NONE',locationId:'BIN-'+n,batch:'',serial:'',bucket:'AVAILABLE',condition:'GOOD',custodianEmployeeId:'',custodianHomeEntity:null,quantityMicro:n===5?'0':'1000000',reservedMicro:'0',serialState:null,serialWarehouseId:null,serialRegistryVersion:null,serialBatchNo:null,...patch});
const posting=(n:number,p:Position,when:string,patch:Record<string,unknown>={}):MovementOperation=>({requestId:id(n),action:'OPENING',actor:'fixture',operatorId:'EMP',recordedAt:when,result:{code:p.code,productVersion:p.productVersion,uom:p.uom,stockChanged:true,movements:[
 {entryId:String(n*2-1),accountId:null,bucket:'EXTERNAL',location:null,deltaMicro:'-1000000',beforeVersion:null,afterVersion:null,beforeMicro:null,afterMicro:null},
 {entryId:String(n*2),accountId:p.accountId,bucket:p.bucket,location:p.locationId,deltaMicro:'1000000',beforeVersion:'1',afterVersion:p.accountVersion,beforeMicro:'0',afterMicro:p.quantityMicro,warehouseId:'W'}],...patch}});
test('HF185 exact accounts age from their latest matched movement and preserve unknowns and checks',async()=>{
 const positions=[account(1),account(2,{tracking:'BATCH',batch:'LOT-2'}),account(3),account(4),account(5)];
 const checked=checkPositions(positions,'W');
 const operations=[posting(1,positions[0],'2026-12-15T18:30:00Z'),posting(2,positions[1],'2026-10-01T00:00:00Z'),posting(4,positions[3],'2026-12-01T00:00:00Z',{movements:[
  {entryId:'7',accountId:null,bucket:'EXTERNAL',location:null,deltaMicro:'-1000000',beforeVersion:null,afterVersion:null,beforeMicro:null,afterMicro:null},
  {entryId:'8',accountId:positions[3].accountId,bucket:'AVAILABLE',location:positions[3].locationId,deltaMicro:'1000000',beforeVersion:'2',afterVersion:'3',beforeMicro:'0',afterMicro:'1000000',warehouseId:'W'}]})];
 const rows=buildInventoryAging(checked,operations,'2026-12-16T12:00:00','W');
 assert.deepEqual(rows.map(x=>x.age),['0–30 days','61–90 days','Unknown','Check','Zero']);
 assert.equal(rows[0].days,0);assert.equal(rows[1].days,76);
 assert.equal(selectAging(rows,{...initialAging,by:'Batch',query:'LOT-2'}).length,1);
 assert.equal(selectAging(rows,{...initialAging,age:'Unknown'}).length,1);
 assert.deepEqual(agingTotals(rows).map(x=>[x.age,x.quantity]),[['0–30 days',1000000n],['61–90 days',1000000n],['Unknown',1000000n]]);
 const files=await reviewWorkbookXml(agingWorkbook(rows,scope,'2026-12-16T12:00:00', {...initialAging,age:'All accounts'},rows.length));
 const xml=[...files.values()].join('');
 for(const value of ['Stock age and inactivity','61–90 days','Latest movement','=AGING()','Unknown','does not reach the current balance revision'])assert.ok(xml.includes(value),value);
 assert.doesNotMatch(xml,/<f[ >]/);
});
test('HF185 reads balances and operations twice and refuses a changing movement snapshot',async()=>{
 const p=account(1),op=posting(1,p,'2026-12-15T00:00:00Z'),signal=new AbortController().signal;
 let balances=0,history=0,drift=false;
 const read=async(body:unknown)=>{
  const action=(body as {action:string}).action;
  if(action==='BALANCES'){balances++;return {state:'BALANCES_VERIFIED',rows:[p]};}
  history++;return {state:'HISTORY_VERIFIED',rows:[drift&&history===2?{...op,actor:'changed'}:op]};
 };
 const rows=await readInventoryAging(read,scope,signal,'2026-12-16T12:00:00');
 assert.equal(rows[0].age,'0–30 days');assert.deepEqual([balances,history],[2,2]);
 balances=0;history=0;drift=true;await assert.rejects(readInventoryAging(read,scope,signal,'2026-12-16T12:00:00'),/changed|incomplete/);
 await assert.rejects(readInventoryAging(read,scope,AbortSignal.abort(),'2026-12-16T12:00:00'));
});
