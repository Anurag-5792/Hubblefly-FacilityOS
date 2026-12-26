import {test} from 'node:test';
import assert from 'node:assert/strict';
import {randomUUID} from 'node:crypto';
import {directImportTemplate,readDirectImportMatrix} from '../../lib/hft/masters/p3-xlsx-transfer.ts';
import {importColumns,previewDirectWorkbook,validateOpeningWorkbookRow} from '../../lib/hft/masters/direct-workbook.ts';
const scope={hostEntity:'SYNTHETIC-HFT',hostSite:'SITE-1',hostWarehouse:'WH-1'};
test('real Excel master template, exact item UOM and explicit stock identity',async()=>{
 const bytes=directImportTemplate(importColumns.ITEM,[['ITEM-1','Synthetic part','Nos','BATCH']]);
 const rows=previewDirectWorkbook(await readDirectImportMatrix(bytes),'ITEM',scope,randomUUID);
 assert.equal(rows[0].command.uom,'Nos');assert.equal(rows[0].command.action,'CREATE');
 const identity=directImportTemplate(importColumns.ITEM_VERSION,[['ITEM-1','1','STOCK','STOCK','ACTIVE']]);
 assert.equal(previewDirectWorkbook(await readDirectImportMatrix(identity),'ITEM_VERSION',scope,randomUUID)[0].command.productVersion,'STOCK');
 assert.throws(()=>previewDirectWorkbook([importColumns.ITEM_VERSION,['ITEM-1','1','V1','STOCK','ACTIVE']],'ITEM_VERSION',scope,randomUUID),/Excel row 2/);
});
test('opening workbook requires active version, exact UOM, leaf and correct tracking',async()=>{
 const bytes=directImportTemplate(importColumns.OPENING,[['ITEM-1','STOCK','Nos','BIN-1','','SERIAL-1','1']]);
 const [row]=previewDirectWorkbook(await readDirectImportMatrix(bytes),'OPENING',scope,randomUUID);
 const catalog={items:[{code:'ITEM-1',productVersion:'STOCK',uom:'Nos',tracking:'SERIAL'}],locations:[{locationId:'BIN-1'}]};
 validateOpeningWorkbookRow(row,catalog);
 assert.throws(()=>validateOpeningWorkbookRow(row,{...catalog,locations:[]}),/storage position/);
 assert.throws(()=>validateOpeningWorkbookRow({...row,command:{...row.command,uom:'NOS'}},catalog),/UOM/);
 assert.throws(()=>validateOpeningWorkbookRow({...row,command:{...row.command,quantity:'2'}},catalog),/tracking/);
 assert.throws(()=>previewDirectWorkbook([importColumns.OPENING,['ITEM-1','STOCK','Nos','BIN-1','','SERIAL-1','1'],['ITEM-1','STOCK','Nos','BIN-2','','SERIAL-1','1']],'OPENING',scope,randomUUID),/Duplicate serial/);
});
test('duplicates and unexpected columns fail before writes',()=>{
 assert.throws(()=>previewDirectWorkbook([importColumns.SUPPLIER,['SUP-1','Synthetic supplier'],['SUP-1','Duplicate']],'SUPPLIER',scope,randomUUID),/Duplicate identity/);
 assert.throws(()=>previewDirectWorkbook([['code','legalName','extra'],['SUP-1','Name','unexpected']],'SUPPLIER',scope,randomUUID),/HEADER/);
});
