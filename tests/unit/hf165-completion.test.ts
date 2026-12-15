import test from 'node:test';
import assert from 'node:assert/strict';
import {parseInventoryCommand} from '../../lib/hft/stores/phase1-inventory-contract.ts';
import {reviewPicks,selectionKey,suggestedPicks} from '../../lib/hft/stores/completion.ts';

const scope={hostEntity:'HFT',hostSite:'HQ',hostWarehouse:'STORE'};
const accountId='a971c411-5325-4767-9985-58464e843afa',revision='64dae191-692a-4978-88bf-b6ad891cfb3b';
const opt={accountId,version:'3',locationId:'A1',batch:'Lot-1',serial:'',freeMicro:'1500000'};
const line={line:1,name:'Part',code:'ITEM-A',productVersion:'V1',uom:'Nos',quantityMicro:'1250000',batch:'',serial:'',held:false,options:[opt]};
const plan={...scope,action:'BUILD_PLAN',code:'SFG-001',units:'1',revision};
const inp=suggestedPicks([line]);
const post={...plan,kind:'INVENTORY',action:'BUILD',requestId:'8ea17872-313e-4310-b7f8-b229a89d0f41',picks:JSON.stringify(reviewPicks([line],inp).picks),reference:'job/123',locationId:'STORE-A',batch:'Lot-2',serial:'SN001'};
test('review uses exact micro units and preserves warehouse and stock version',()=>{
 assert.deepEqual(parseInventoryCommand(plan),plan);
 assert.equal(inp[selectionKey(1,accountId)],'1.25');
 const cmd=parseInventoryCommand(post);
 assert.equal(cmd.reference,'JOB/123');
 assert.deepEqual(JSON.parse(cmd.picks),[{line:'1',accountId,version:'3',quantityMicro:'1250000'}]);
 assert.equal(parseInventoryCommand({...scope,code:'DRAFT01',revision:'4',action:'SHIP_PLAN'}).action,'SHIP_PLAN');
});
test('reject hidden fields, empty allocations, altered or malformed operator requests',()=>{
 for(const raw of [{...plan,units:'1.1'},{...plan,units:'0'},{...plan,revision:'1'},{...post,reference:''},{...post,batch:'? ?'},{...post,picks:'[]'},{...post,action:'SHIP'},{...post,action:'CONSUME'},{...post,action:'DISPATCH'},{...post,action:'ASSEMBLE'},{...post,actor:'admin'},{...post,picks:JSON.stringify([{accountId,version:'3',quantity:'-0.5',line:'1'}])}])assert.throws(()=>parseInventoryCommand(raw));
});
test('split lots require explicit picks, with held and insufficient stock visible',()=>{
 const b={...opt,accountId:'another',batch:'Lot-3',freeMicro:'750000'};
 const l={...line,options:[opt,b]};
 assert.deepEqual(suggestedPicks([l]),{});
 assert.ok(reviewPicks([l],{[selectionKey(1,accountId)]:'0.5',[selectionKey(1,b.accountId)]:'0.75'}).ready);
 assert.ok(!reviewPicks([{...line,held:true}],inp).ready);
 assert.match(reviewPicks([{...line,options:[b]}],{}).errors[1],/0.5 Nos/);
});
test('combined picks cannot reuse one serial or overdraw another line',()=>{
 const serial={...line,quantityMicro:'1000000',options:[{...opt,serial:'S1',freeMicro:'1000000'}]};
 const rows=[serial,{...serial,line:2}];
 assert.equal(Object.keys(suggestedPicks(rows)).length,1);
 assert.ok(!reviewPicks(rows,{[selectionKey(1,accountId)]:'1',[selectionKey(2,accountId)]:'1'}).ready);
 assert.match(reviewPicks([serial],{[selectionKey(1,accountId)]:'0.5'}).errors[1],/one unit/);
 assert.ok(!reviewPicks([line],{[selectionKey(1,accountId)]:'0.0000001'}).ready);
});
