import assert from 'node:assert/strict';
import test from 'node:test';
import {materialCoverage,materialKey} from '../../lib/hft/planning/material-coverage.ts';
const order=[{modelId:'A',units:4,protect:0},{modelId:'B',units:2,protect:0}];
function part(itemCode:string,available:string,a:number,b:number){
 const contributions=[{modelId:'A',required:String(a)},{modelId:'B',required:String(b)}].filter(c=>c.required!=='0');
 return {itemCode,available,productVersion:'v1',uom:'Nos',childRevisionId:null,required:String(a+b),contributions};
}
const stock=[part('Shared','6',4,4),part('Body A','12',4,0),part('Body B','8',0,2),part('Glue','0.5',2,0)];
const bom=stock.map(p=>({...p,available:null,shortage:null}));
const skip=new Set([materialKey(stock[3])]);
test('exact ratio, common stock, consumables and four scenarios',()=>{
 const run=(common:boolean,consumables:boolean)=>materialCoverage(order,bom,stock,common,consumables?skip:undefined);
 assert.equal(run(false,false).mixed?.total,0n);
 assert.equal(run(true,false).mixed?.total,0n);
 assert.deepEqual(run(false,true).mixed?.counts,[2n,1n]);
 assert.equal(run(true,true).mixed?.total,18n);
 assert.deepEqual(run(false,true).rows.map(r=>r.covered),[4,1]);
 assert.deepEqual(materialCoverage([...order].reverse(),bom,stock,false,skip).rows.map(r=>r.covered),[2,2]);
 assert.deepEqual(materialCoverage([{...order[0]},{...order[1],protect:2}],bom,stock,false,skip).rows.map(r=>r.covered),[2,2]);
});
test('no fabricated capacity or guessed stock',()=>{
 assert.equal(materialCoverage(order,bom.slice(0,1),stock.slice(0,1),true).mixed,null);
 assert.throws(()=>materialCoverage(order,bom,stock.slice(1)));
 assert.throws(()=>materialCoverage(order,bom,stock,false,new Set(['unknown'])));
 assert.throws(()=>materialCoverage(order,bom,[...stock,stock[0]]));
});
