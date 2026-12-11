import {test} from 'node:test';
import assert from 'node:assert/strict';
import {collectScan,emptyScanDraft,scanQuery,verifiedScanIdentity} from '../../lib/hft/stores/scan-draft.ts';
const scope={legalEntityId:'HFT',siteId:'SITE1',warehouseId:'WH1'};
const prefix='HFTQR1|';
const item=prefix+'ITEM|HFT|SITE1|WH1|PART001|V1';
const serial=prefix+'SERIAL|HFT|SITE1|WH1|PART001|V1|SER001';
const bin=prefix+'LOCATION|HFT|SITE1|WH1|BIN1';
const batch=prefix+'BATCH|HFT|SITE1|WH1|PART001|V1|LOT01';
const apply=(codes:string[])=>codes.reduce((d,c)=>collectScan(d,c,scope),emptyScanDraft);
const row={...scope,itemCode:'PART001',productVersion:'V1',leafLocationId:'BIN1',serialNo:'SER001',batchNo:''};
const reply=(rows:unknown[])=>({state:'AUTHORITATIVE_READ',intent:'BALANCES',durable:true,synthetic:false,sourceEpoch:'EPOCH1',nextCursor:'',rows});
test('all three scan orders and duplicates collect one identical identity, never quantity',()=>{
 const orders=[[item,serial,bin],[item,bin,serial],[serial,item,bin],[serial,bin,item],[bin,item,serial],[bin,serial,item]];
 const expected=apply(orders[0]);
 for(const order of orders)assert.deepEqual(apply([...order,serial]),expected);
 assert.equal(Object.hasOwn(expected,'quantity'),false);
 assert.equal(scanQuery(expected,scope).intent,'BALANCES');
 assert.deepEqual(verifiedScanIdentity(expected,scope,reply([row])),{itemCode:'PART001',productVersion:'V1',leafLocationId:'BIN1',serialNo:'SER001',batchNo:''});
});
test('unknown malformed cross-scope and conflicting locators cannot overwrite',()=>{
 for(const code of ['unknown',item+'|EXTRA',item.replace('WH1','WH2'),item.replace('V1','V2'),batch,bin.replace('BIN1','BIN2')])assert.throws(()=>collectScan(apply([serial,bin]),code,scope));
 assert.throws(()=>scanQuery(apply([bin]),scope));
});
test('only complete protected current readback can supply exact identity',()=>{
 const draft=apply([item,bin]);
 for(const v of [reply([]),{...reply([row]),synthetic:true},{...reply([row]),nextCursor:'2'},reply([{...row,warehouseId:'WH2'}]),reply([row,{...row,serialNo:'SER002'}])])assert.throws(()=>verifiedScanIdentity(draft,scope,v));
 assert.throws(()=>verifiedScanIdentity(apply([serial,bin]),scope,reply([{...row,serialNo:'SER002'}])));
 assert.equal(verifiedScanIdentity(apply([batch,bin]),scope,reply([{...row,serialNo:'',batchNo:'LOT01'}])).batchNo,'LOT01');
});
