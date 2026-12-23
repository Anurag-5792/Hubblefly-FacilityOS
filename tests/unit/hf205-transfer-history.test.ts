import test from 'node:test';
import assert from 'node:assert/strict';
import {shelfReceipt,readDestination,nextDestinationCursor} from '../../lib/hft/stores/balance-navigation.ts';

const scope={hostEntity:'E',hostSite:'S',hostWarehouse:'W'};
const source={accountId:'001',deltaMicro:'-2000000',location:'BIN1',afterMicro:'0'};
const target={accountId:'101',deltaMicro:'2000000',location:'BIN2',afterMicro:'7000000'};
const result={stockChanged:true,code:'TEST',productVersion:'R1',uom:'Nos',quantityMicro:'2000000',movements:[target,source]};
const receipt=shelfReceipt('TRANSFER',result)!;
const stock={...target,code:'TEST',productVersion:'R1',uom:'Nos',bucket:'AVAILABLE',locationId:'BIN2',quantityMicro:'0',batch:'LOT',serial:''};
const signal=new AbortController().signal;
test('UAT-034 uses two matching signed legs only for same warehouse shelf transfers',()=>{
 assert.equal(receipt.to,'BIN2');assert.equal(receipt.toQty,'7000000');
 assert.equal(shelfReceipt('WAREHOUSE_TRANSFER',result),null);
 for(const movements of [[],[source,target,target],[target,{...source,accountId:'101'}],[target,{...source,location:'BIN2'}],[target,{...source,deltaMicro:'-1'}]]){
  assert.equal(shelfReceipt('TRANSFER',{...result,movements}),null);
 }
});
test('UAT-034 finds the exact historical destination beyond 100 matches and distinguishes current zero from posted quantity',async()=>{
 const rows=Array.from({length:101},(_,i)=>({...stock,accountId:String(i+1).padStart(3,'0'),quantityMicro:i===100?'0':'9000000'}));
 let calls=0;
 const current=await readDestination(receipt,scope,async body=>{
  assert.deepEqual(body,{...scope,action:'BALANCES',query:'TEST',locationId:'BIN2',after:calls?'100':''});
  return {state:'BALANCES_VERIFIED',rows:calls++?rows.slice(100):rows};
 },signal);
 assert.equal(calls,2);assert.deepEqual(current,{quantity:'0',batch:'LOT',serial:'',cursors:['100']});
});
test('UAT-034 never infers stock on missing, denied, mismatched, malformed or cancelled readback',async()=>{
 for(const rows of [[],[{...stock,locationId:'BIN1'}],[{...stock,accountId:'100'}],[{...stock,code:'TEST2'}],[{...stock,productVersion:'R2'}],[{...stock,quantityMicro:null}]]){
  await assert.rejects(readDestination(receipt,scope,async()=>({state:'BALANCES_VERIFIED',rows}),signal));
 }
 await assert.rejects(readDestination(receipt,scope,async()=>({state:'DENIED',rows:[stock]}),signal));
 const c=new AbortController();
 await assert.rejects(readDestination(receipt,scope,async()=>{c.abort();return {state:'BALANCES_VERIFIED',rows:[stock]};},c.signal));
});

test('UAT-034 follows a confirmed shelf transfer past the 100 rendered accounts only when needed',()=>{
 const rows=Array.from({length:101},(_,i)=>({accountId:String(i+1).padStart(3,'0')}));
 assert.equal(nextDestinationCursor(rows,receipt.accountId,[]),'100');
 assert.equal(nextDestinationCursor(rows,'100',[]),'');
 assert.equal(nextDestinationCursor(rows,'',[]),'');
 assert.equal(nextDestinationCursor(rows.slice(0,100),receipt.accountId,[]),'');
 assert.equal(nextDestinationCursor(rows,receipt.accountId,['100']),'');
 assert.equal(nextDestinationCursor(rows,receipt.accountId,Array(29).fill('000')),'');
 assert.equal(nextDestinationCursor([...rows].reverse(),receipt.accountId,[]),'');
});
