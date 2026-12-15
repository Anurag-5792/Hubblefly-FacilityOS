import test from 'node:test';
import assert from 'node:assert/strict';
import {arcs,grid,sections,panels,facts,spreadsheet,verified,type Summary} from '../../lib/hft/planning/operations-dashboard.ts';
import {directWorkbookExport,readDirectImportMatrix} from '../../lib/hft/masters/p3-xlsx-transfer.ts';
const scope={legalEntityId:'TEST',siteId:'SITE',warehouseId:'WH1'};
const report:Summary={state:'OPERATIONAL_MIS_VERIFIED',scope,asOf:'2026-06-01T12:01:03Z',metrics:{activeItems:17,activeIdentities:18,availableItems:3,employees:4,suppliers:2,serials:6,movements:7,recentMovements:5,models:1,bomRevisions:2,bomActivations:2,positiveAccounts:4},stockByUom:[{uom:'kg',availableMicro:'500001',custodyMicro:'1000000',exceptionMicro:'0'},{uom:'Nos',availableMicro:'9007199254740993',custodyMicro:'0',exceptionMicro:'0'}],movementCounts:[{kind:'ISSUE',total:5,recent:3},{kind:'RETURN',total:2,recent:2}],sourceRevision:'2026-05-25T07:30:00Z',sourceBaselineVerified:false,sourceCounts:{Opening:26,IN:0,HFT:12},unresolvedCandidates:null};
test('warehouse and period totals must match before drawing any chart',()=>{
 assert.equal(verified(report,scope),true);
 assert.equal(verified(report,{...scope,warehouseId:'WH2'}),false);
 assert.equal(verified({...report,metrics:{...report.metrics,recentMovements:3}},scope),false);
 assert.equal(verified({...report,stockByUom:[report.stockByUom[0],report.stockByUom[0]]},scope),false);
 assert.equal(verified({...report,sourceRevision:'unknown'},scope),false);
 assert.equal(verified({...report,stockByUom:[{...report.stockByUom[0],availableMicro:'-1'}]},scope),false);
});
test('all chart pages fit their allocated grid on small phones, short windows and desktops',()=>{
 for(const [w,h] of [[320,180],[390,485],[710,312],[740,454],[940,420],[1200,670]]){
  for(const section of sections){
   const show=panels[section],g=grid(w,h,show.length);
   assert.ok(g.size>0&&g.columns<=2&&g.rows<=2);
   assert.deepEqual(Array.from({length:g.pages},(_,i)=>show.slice(i*g.size,(i+1)*g.size)).flat(),show);
  }
 }
 assert.equal(grid(1200,670,4).pages,1);assert.equal(grid(390,485,4).pages,2);
});
test('exact units and readings survive switching from charts to numbers and exporting',async()=>{
 const view=facts(report),book=spreadsheet(report);
 assert.deepEqual(view.filter(r=>r.label==='Available').map(r=>[r.value,r.unit]),[['0.500001','kg'],['9007199254.740993','Nos']]);
 assert.deepEqual(view.filter(r=>r.label==='Outward'&&r.area==='Activity').map(r=>r.value),['5','3']);
 assert.deepEqual(view.filter(r=>r.area==='Register'&&['Outward','Inward'].includes(r.label)).map(r=>r.value),['0','Unknown']);
 assert.ok(book.rows.every(r=>r[2]===scope.warehouseId&&r[3]===report.asOf));
 const read=await readDirectImportMatrix(directWorkbookExport(book.headers,book.rows));
 assert.deepEqual(read.slice(1).map(r=>r.slice(4,9)),view.map(x=>[x.area,x.label,x.value,x.unit,x.note]));
});
test('empty and large micro balances yield truthful donut segments',()=>{
 assert.deepEqual(arcs([0n,0n]),[{start:0,span:0},{start:0,span:0}]);
 assert.deepEqual(arcs([2n**65n,2n**65n]),[{start:0,span:50},{start:50,span:50}]);
 const result=arcs([1n,2n,4n]);assert.equal(result[2].span+result[2].start,100);
});
