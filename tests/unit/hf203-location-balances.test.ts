import test from 'node:test';
import assert from 'node:assert/strict';
import {countMatches,transferDestinations,transferSnapshot} from '../../lib/hft/stores/balance-navigation.ts';

test('UAT-031 count search supports source names, labels and mixed fields without requiring a balance',()=>{
 const row={row:31,name:'Fixture Motor',code:'M-001',location:'Shelf-9',batch:'LOT07',label:'Sticker-61',catalogueName:'Propulsion',size:'14 mm'};
 for(const q of ['fixture motor','31','M-001','sticker-61','14 mm  Shelf-9','lot07 propulsion'])assert.ok(countMatches(row,q));
 assert.equal(countMatches(row,'sticker-62'),false);
});

test('UAT-033 requires a managing role on both scopes and a distinct warehouse in the same entity',()=>{
 const src={legalEntityId:'A',siteId:'S',warehouseId:'W',roles:['STORES_IN_CHARGE']};
 const target={...src,warehouseId:'W2',siteId:'B',roles:['OWNER_ADMIN']};
 const other=[src,{...src,siteId:'B'},{...target,legalEntityId:'B'},{...target,roles:['STORES_OPERATOR']}];
 assert.deepEqual(transferDestinations(other,src),[]);
 assert.deepEqual(transferDestinations([...other,target],src),[target]);
 assert.deepEqual(transferDestinations([target],{...src,roles:['STORES_OPERATOR']}),[]);
});

test('UAT-034 receipt uses confirmed quantities for the correct location, independent of entry order',()=>{
 const a={accountId:'a',location:'BIN1',afterMicro:'0',deltaMicro:'-2000000'};
 const b={accountId:'b',location:'BIN2',afterMicro:'7000000',deltaMicro:'2000000'};
 assert.deepEqual(transferSnapshot([b,a],'a','BIN2'),{from:'BIN1',fromQty:'0',to:'BIN2',toQty:'7000000'});
 for(const entries of [null,[a],[a,b,b],[a,{...b,location:'OTHER'}],[a,{...b,deltaMicro:'123'}],[a,{...b,afterMicro:null}]]){
  assert.equal(transferSnapshot(entries,'a','BIN2'),null);
 }
});

test('UAT-031 finds sheet number and compact component, size and shelf references without joining separate fields',()=>{
 const r={row:812,no:'REF-507',code:'M-001',name:'Fixture Motor',size:'14 mm',catalogueName:'Propulsion',label:'Sticker-61',location:'R01-L1',batch:'LOT07'};
 for(const q of ['REF-507','M001 14mm','R01L1 Sticker61','Fixture Motor 14mm'])assert.ok(countMatches(r,q),q);
 for(const q of ['REF-508','M0014','L1LOT07','15mm'])assert.equal(countMatches(r,q),false,q);
});
