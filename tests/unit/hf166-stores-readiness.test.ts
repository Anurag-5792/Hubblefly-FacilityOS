import test from 'node:test';
import assert from 'node:assert/strict';
import {materialCoverage} from '../../lib/hft/planning/material-coverage.ts';
import {assemblyCoverage,matchesShipment,receiptReview} from '../../lib/hft/stores/operations-review.ts';

const ref={itemCode:'C',productVersion:'A',uom:'Nos'};
const order=[{modelId:'A',units:2,protect:0},{modelId:'B',units:2,protect:0}];
const demand=[{...ref,required:'4',childRevisionId:null,available:null,shortage:null,contributions:order.map(m=>({modelId:m.modelId,required:'2'}))}];
const stock=[{...ref,available:'2.5'}];
test('priority and protection never allocate the same common stock twice',()=>{
 const first=materialCoverage(order,demand,stock);
 assert.deepEqual(first.rows.map(x=>x.covered),[2,0]);
 assert.equal(first.balances[0].remaining,'0.5');
 const alt=materialCoverage([order[1],order[0]],demand,stock);
 assert.equal(alt.rows[0].modelId,'B');assert.equal(alt.rows[0].covered,2);
 const protectedKits=materialCoverage([order[0],{...order[1],protect:1}],demand,stock);
 assert.deepEqual(protectedKits.rows.map(r=>r.covered),[1,1]);
 assert.equal(protectedKits.rows[1].protectedKits,1);
 assert.deepEqual(materialCoverage(order,demand,stock,true).rows.map(r=>r.assessed),[false,false]);
 assert.throws(()=>materialCoverage(order,demand,[]));
 assert.throws(()=>materialCoverage(order,demand,[{...stock[0],uom:'Sets'}]));
});
test('scarce unique parts do not take common stock for incomplete kits',()=>{
 const unique={...demand[0],itemCode:'X',required:'0.5',contributions:[{modelId:'A',required:'0.5'}]};
 const result=materialCoverage(order,[...demand,unique],[...stock,{...ref,itemCode:'X',available:'0.249999'}]);
 assert.deepEqual(result.rows.map(x=>x.covered),[0,2]);
 assert.equal(result.rows[0].limiter,'X / A');
 assert.equal(result.balances[1].used,'0');
 assert.throws(()=>materialCoverage(order,[{...unique,required:'0.000001',contributions:[{modelId:'A',required:'0.000001'}]}],[{...stock[0],itemCode:'X'}]));
});
test('receipt preview uses exact units and allows full rejection without posting',()=>{
 assert.equal(receiptReview('3','2','7000000','BATCH').message,'Into stock 2 · Rejected 1 · Outstanding after QC 5');
 assert.equal(receiptReview('1','0','1000000','BATCH_SERIAL').ok,true);
 assert.equal(receiptReview('1','0.5','1000000','SERIAL').ok,false);
 assert.equal(receiptReview('1','2','1000000','BATCH').ok,false);
 assert.equal(receiptReview('1.000001','1','1000000','NONE').ok,false);
 assert.equal(receiptReview('0','0','1','NONE').ok,false);
});
test('kit coverage deduplicates accounts, respects holds and avoids unsupported lot estimates',()=>{
 const line={line:1,name:'Part',code:'X',productVersion:'A',uom:'Nos',quantityMicro:'1000000',held:false,batch:'',serial:'',options:[{locationId:'BIN',batch:'A',serial:'',accountId:'1',version:'1',freeMicro:'3000000'}]};
 assert.equal(assemblyCoverage([line,{...line,line:2}],'1')?.kits,'1');
 assert.equal(assemblyCoverage([{...line,held:true}],'1')?.kits,'0');
 assert.equal(assemblyCoverage([{...line,batch:'B'}],'1'),null);
});
test('dispatch copies reconcile split picks and reject missing or duplicate movements',()=>{
 const line={...ref,quantity:'1.25',batch:'A',serial:'',hsn:'',taxableValue:'',taxDetails:''};
 const pick={line:1,name:'part',code:'C',productVersion:'A',uom:'Nos',quantityMicro:'250000',locationId:'BIN',batch:'A',serial:'',stockKind:'DISPATCH',requestId:'one'};
 const other={...pick,quantityMicro:'1000000',requestId:'two'};
 assert.equal(matchesShipment([line],[pick,other]),true);
 assert.equal(matchesShipment([line],[other]),false);
 assert.equal(matchesShipment([line],[pick,{...other,requestId:'one'}]),false);
 assert.equal(matchesShipment([line],[pick,{...other,batch:'B'}]),false);
});
