import test from 'node:test';
import assert from 'node:assert/strict';
import {createHash,randomUUID} from 'node:crypto';
import {variantChecks,observationStatus,readOpening,packEstimate,validateOpening,type OpeningReview,type OpeningObservation} from '../../lib/hft/stores/opening-review.ts';
import {emptySpecifications,parseSpecifications,specCells,workbookMeasures} from '../../lib/hft/masters/item-specification.ts';
import {workbookColumns,importColumns,inspectDirectWorkbook} from '../../lib/hft/masters/direct-workbook.ts';
import {directImportTemplate,readDirectImportMatrix} from '../../lib/hft/masters/p3-xlsx-transfer.ts';
import {parsePhase1Command} from '../../lib/hft/live/phase1-direct-contract.ts';
const scope={legalEntityId:'FIX',siteId:'SITE',warehouseId:'STORE'};
const host={hostEntity:'FIX',hostSite:'SITE',hostWarehouse:'STORE'};
const row:OpeningObservation={row:3,no:'2',name:'Sample',size:'Small',code:'P-1',qty:'4',unit:'Pack',condition:'',location:'',date:'',tracking:'',batch:'',label:'',catalogueUnit:'Nos',catalogueName:'Sample',test:false,notes:''};
const other={...row,row:4,unit:'Pcs',qty:'1'};
const source:OpeningReview={schema:'OPENING_V1',opening:[row,other],movements:[],variances:[],comparableMatches:0,pack:{packRow:3,looseRow:4,piecesPerPack:2,verified:false}};
test('review reads are bound to the warehouse and digest',async()=>{
 const document=JSON.stringify(source);
 const packet={state:'OPENING_REVIEW_VERIFIED',revision:'2026-12-15T00:00:00Z',scope:Object.values(scope),reviewHash:createHash('sha256').update(document).digest('hex'),workbookHash:'b'.repeat(64),document};
 assert.deepEqual((await readOpening(packet,scope))?.opening,source.opening);
 await assert.rejects(readOpening({...packet,document:document+' '},scope),/digest/);
 await assert.rejects(readOpening(packet,{...scope,warehouseId:'OTHER'}),/Unexpected/);
 assert.throws(()=>validateOpening({...source,opening:[row,row]}));
 assert.throws(()=>parsePhase1Command({...host,action:'OPENING_REVIEW',quantity:'9'}));
});
test('pack estimate, pieces equivalence and conflicting descriptions never make inventory available',()=>{
 assert.equal(packEstimate(source)?.estimate,'9');
 assert.equal(observationStatus(other).availableForBuild,false);
 assert.equal(observationStatus(other).condition,'Unclassified');
 assert.equal(observationStatus(other).alias,true);
 assert.equal(observationStatus({...other,test:true}).alias,false);
 assert.equal(observationStatus(row).mismatch,true);
 assert.throws(()=>packEstimate({...source,opening:[row,{...other,size:'L'}]}));
 assert.equal(variantChecks(source.opening).mixed.size,0);
 assert.equal(variantChecks(source.opening).repeated.size,1);
 assert.deepEqual([...variantChecks([...source.opening,{...other,row:5,size:'Large'}]).mixed],['P-1']);
});
test('variable ratings with units and dimensions survive real XLSX transfer and direct command parsing',async()=>{
 const spec=parseSpecifications({...emptySpecifications(),make:'Sample',model:'Test',partNumber:'MP-07',dimensions:workbookMeasures('Length = 34.5 mm | Height = 8 mm'),ratings:workbookMeasures('Continuous current = 40 A | Peak current = 65 A | Voltage = 12–24 V | Power = 450 W')});
 const original=['COMP-1','Sample component','Nos','BATCH_SERIAL'];
 const file=directImportTemplate(workbookColumns.ITEM,[[...original,...specCells(spec)]]);
 const {rows,errors}=inspectDirectWorkbook(await readDirectImportMatrix(file),'ITEM',host,randomUUID);
 assert.deepEqual(errors,[]);assert.equal(rows.length,1);
 assert.deepEqual(JSON.parse(rows[0].command.specification),spec);
 assert.deepEqual(parsePhase1Command(rows[0].command),rows[0].command);
 assert.equal(spec.ratings[2].value,'12-24');
 assert.equal(inspectDirectWorkbook([importColumns.ITEM,original],'ITEM',host,randomUUID).rows.length,1);
 assert.throws(()=>parseSpecifications({...spec,ratings:[...spec.ratings,{parameter:'power',value:'4',unit:'W'}]}));
 assert.throws(()=>parseSpecifications({...spec,dimensions:[{parameter:'Width',value:'7',unit:''}]}));
 assert.throws(()=>parseSpecifications({...spec,other:'x'}));
 assert.throws(()=>workbookMeasures('Voltage = 12'));
 assert.throws(()=>parsePhase1Command({...rows[0].command,kind:'SUPPLIER'}));
});

test('battery fields use explicit units, distinct C-ratings and optional chemistry and cell configuration',async()=>{
 const original=['BAT-1','Fixture battery','Nos','BATCH_SERIAL'];
 const data=['Example','RX-01','M-01','Battery','Li-ion','6S2P','22.2','4.5','Ah','25','35','Length = 110 mm','Power = 120 W','Connector = Example'];
 const matrix=await readDirectImportMatrix(directImportTemplate(workbookColumns.ITEM,[[...original,...data]]));
 const r=inspectDirectWorkbook(matrix,'ITEM',host,randomUUID);
 assert.deepEqual(r.errors,[]);
 const s=parseSpecifications(JSON.parse(r.rows[0].command.specification));
 assert.deepEqual(specCells(s),data);
 assert.equal(s.ratings.length,5);
 assert.equal(s.properties.length,3);
 for(const [k,x] of [['capacityUnit',''],['capacityUnit','A'],['nominalVoltageV','0'],['continuousC','-1'],['componentType','ESC'],['otherProperties','Chemistry = Duplicate']]){
  const values=[...matrix[1]];values[workbookColumns.ITEM.indexOf(k)]=x;
  assert.equal(inspectDirectWorkbook([matrix[0],values],'ITEM',host,randomUUID).errors.length,1,k);
 }
 const noVoltage=[...matrix[1]];noVoltage[workbookColumns.ITEM.indexOf('nominalVoltageV')]='';
 const partial=inspectDirectWorkbook([matrix[0],noVoltage],'ITEM',host,randomUUID);
 assert.equal(partial.errors.length,0);
 assert.equal(partial.rows[0].command.specification.includes('Nominal voltage'),false);
});
