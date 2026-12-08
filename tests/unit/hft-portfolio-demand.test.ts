import assert from 'node:assert/strict';
import test from 'node:test';
import {portfolioDemand,parsePortfolioSelection,assertPortfolioCatalog} from '../../lib/hft/planning/portfolio-demand.ts';
import type {RequirementsCatalog,RequirementsResult,RequirementsRow,EffectiveModel} from '../../lib/hft/planning/requirements.ts';
const id=(n:number)=>'00000000-0000-4000-8000-'+String(n).padStart(12,'0');
const scope={legalEntityId:'SYNTHETIC',siteId:'TEST',warehouseId:'QA'};
const scopeName={companyName:'Synthetic',siteName:'Test',warehouseName:'QA'};
const model=(n:number):EffectiveModel=>({id:id(n),name:'Test '+n,variant:'QA',revisionId:id(n+10),revision:1,evidenceSha256:'a'.repeat(64),effectiveFrom:'2026-01-01T00:00:00Z',effectiveTo:null});
const models=[model(1),model(2)];
const catalog:RequirementsCatalog={state:'CATALOG',scope,scopeName,asOf:'2026-12-01T00:00:00Z',models,sourceEpoch:'b'.repeat(64),stockAdmitted:false};
const closing={...catalog,asOf:'2026-12-01T00:00:03Z'};
const picks=models.map((m,i)=>({modelId:m.id,revisionId:m.revisionId,units:i+1}));
const row=(required:string,uom='mL',childRevisionId:string|null=null):RequirementsRow=>({itemCode:childRevisionId?'ASSY':'PART',productVersion:'V1',uom,required,available:null,shortage:null,childRevisionId});
const result=(i:number,qty:string):RequirementsResult=>({state:'REQUIREMENTS_VERIFIED',scope,scopeName,asOf:'2026-12-01T00:00:01Z',sourceEpoch:String(i+1).repeat(64),model:models[i],units:i+1,direct:[row(qty)],grossLeaf:[row(qty)],assemblies:[row('1','EA',id(33))],capacity:null,coverage:null,stockAdmitted:false,readiness:'NOT_ASSESSABLE',label:'Synthetic qualification'});
const original=[result(0,'1.000001'),result(1,'2.000002')];
const fresh=original.map(r=>({...r,asOf:'2026-12-01T00:00:02Z'}));
test('shared exact micro-unit demand, assembly separation, model traceability and no stock claims',()=>{
 const p=portfolioDemand(catalog,picks,original,fresh,closing);
 assert.equal(p.grossLeaf[0].required,'3.000003');assert.equal(p.grossLeaf[0].uom,'mL');
 assert.equal(p.assemblies[0].required,'2');assert.equal(p.grossLeaf[0].contributions.length,2);
 assert.equal(p.stockAdmitted,false);assert.equal(p.capacity,null);assert.equal(p.grossLeaf[0].shortage,null);
});
test('reject duplicate models, missing results, changed scope and catalog epoch',()=>{
 assert.throws(()=>parsePortfolioSelection([picks[0],picks[0]]),/DUPLICATE/);
 assert.throws(()=>portfolioDemand(catalog,picks,original,fresh.slice(0,1),closing),/INCOMPLETE/);
 assert.throws(()=>portfolioDemand(catalog,picks,original,fresh,{...closing,scope:{...scope,warehouseId:'OTHER'}}),/CATALOG_CHANGED/);
 assert.throws(()=>assertPortfolioCatalog('c'.repeat(64),catalog,closing),/CATALOG_CHANGED/);
});
test('reject revision drift, stale graph, literal UOM collision and overflow',()=>{
 assert.throws(()=>portfolioDemand(catalog,[{...picks[0],revisionId:id(88)},picks[1]],original,fresh,closing),/SOURCE_CHANGED/);
 assert.throws(()=>portfolioDemand(catalog,picks,original,[fresh[0],{...fresh[1],sourceEpoch:'d'.repeat(64)}],closing),/SOURCE_CHANGED/);
 const changed=[original[0],{...original[1],grossLeaf:[row('2','ML')]}];
 assert.throws(()=>portfolioDemand(catalog,picks,changed,changed,closing),/UOM_CONFLICT/);
 const high=[result(0,'9223372036854.775807'),result(1,'0.000001')];
 assert.throws(()=>portfolioDemand(catalog,picks,high,high,closing),/QUANTITY_DENIED/);
});
