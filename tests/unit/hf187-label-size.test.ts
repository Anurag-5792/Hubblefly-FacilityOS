import test from 'node:test';
import assert from 'node:assert/strict';
import {sizes,printLayout,readPresets,validSize} from '../../lib/hft/stores/label-size.ts';
test('physical dimensions, margins, compact fallback, roll and sheet profiles',()=>{
 for(const p of sizes){
  const layout=printLayout(p);
  assert.ok(layout.edge>=16&&layout.edge+2*p.margin<=Math.min(p.width,p.height));
  assert.equal(layout.page,p.width+'mm '+p.height+'mm');
 }
 const compact={...sizes[0],width:20,height:20};
 assert.deepEqual(printLayout(compact),{edge:16,text:false,side:false,page:'20mm 20mm',inset:0});
 assert.equal(printLayout({...compact,format:'A4'}).page,'210mm 297mm');
 for(const p of [{height:0},{margin:-1},{width:19.9},{height:400},{width:40.75},{width:NaN},{format:'A4' as const,height:280}]){
  assert.equal(validSize({...compact,...p}),false);
 }
 assert.deepEqual(readPresets('broken'),[]);
 assert.deepEqual(readPresets(JSON.stringify([null,{},compact,{...compact,width:'20'}])),[compact]);
});
