import {test} from 'node:test';
import assert from 'node:assert/strict';
import {randomUUID} from 'node:crypto';
import {importColumns,previewDirectWorkbook,validateOpeningWorkbookRow} from '../../lib/hft/masters/direct-workbook.ts';
import {directImportTemplate,readDirectImportMatrix} from '../../lib/hft/masters/p3-xlsx-transfer.ts';
import {mergeRegisteredScan} from '../../lib/hft/stores/registered-scan.ts';
const scope={hostEntity:'HFT',hostSite:'SITE',hostWarehouse:'WH'};
test('combined workbook requires both identifiers, one serialized unit and literal UOM',async()=>{
 const [m]=previewDirectWorkbook(await readDirectImportMatrix(directImportTemplate(importColumns.ITEM,[['ITEM1','Nuts & Bolts','Nos','BATCH_SERIAL']])),'ITEM',scope,randomUUID);assert.equal(m.command.tracking,'BATCH_SERIAL');
 const data=['ITEM1','STOCK','Nos','BIN1','LOT1','SERIAL1','1'];
 const [row]=previewDirectWorkbook(await readDirectImportMatrix(directImportTemplate(importColumns.OPENING,[data])),'OPENING',scope,randomUUID);
 const catalog={items:[{code:'ITEM1',productVersion:'STOCK',uom:'Nos',tracking:'BATCH_SERIAL'}],locations:[{locationId:'BIN1'}]};validateOpeningWorkbookRow(row,catalog);
 for(const fields of ([{batch:''},{serial:''},{quantity:'2'},{uom:'NOS'}] as Record<string,string>[]))assert.throws(()=>validateOpeningWorkbookRow({...row,command:{...row.command,...fields}},catalog));
 assert.throws(()=>previewDirectWorkbook([importColumns.OPENING,data,[...data.slice(0,4),'LOT2',...data.slice(5)]],'OPENING',scope,randomUUID),/Duplicate serial/);
});
test('registered combined serial carries actual original batch and refuses conflicts',()=>{
 const s={legalEntityId:'HFT',siteId:'SITE',warehouseId:'WH'};
 const r={...s,state:'LABEL_RESOLVED',stockChanged:false,code:'HFTQ2-12345678-1234-4234-8234-123456789abc',kind:'SERIAL',fields:{itemCode:'ITEM1',productVersion:'STOCK',uom:'Nos',controlType:'BATCH_SERIAL',batchNo:'LOT1',serialNo:'SERIAL1'}};
 assert.equal(mergeRegisteredScan({},r,s,'IN').batchNo,'LOT1');assert.throws(()=>mergeRegisteredScan({batchNo:'LOT2'},r,s,'IN'));
 assert.throws(()=>mergeRegisteredScan({}, {...r,fields:{...r.fields,batchNo:''}},s,'IN'));
});
