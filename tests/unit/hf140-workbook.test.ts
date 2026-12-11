import {test} from 'node:test';
import assert from 'node:assert/strict';
import {randomUUID} from 'node:crypto';
import {directImportTemplate,readDirectImportMatrix,directWorkbookExport,MAX_DIRECT_IMPORT_ROWS} from '../../lib/hft/masters/p3-xlsx-transfer.ts';
import {importColumns,inspectDirectWorkbook,previewDirectWorkbook} from '../../lib/hft/masters/direct-workbook.ts';
const scope={hostEntity:'SYN-HFT',hostSite:'SITE-1',hostWarehouse:'WH-1'};
test('500 genuine XLSX data rows preserve identifiers and literal UOM',async()=>{
 const data=Array.from({length:MAX_DIRECT_IMPORT_ROWS},(_,i)=>['ITEM-'+String(i+1).padStart(4,'0'),'Synthetic item','Nos','NONE']);
 const matrix=await readDirectImportMatrix(directImportTemplate(importColumns.ITEM,data));
 const rows=previewDirectWorkbook(matrix,'ITEM',scope,randomUUID);
 assert.equal(rows.length,500);assert.equal(rows[499].row,501);assert.equal(rows[499].command.code,'ITEM-0500');assert.equal(rows[499].command.uom,'Nos');assert.equal(new Set(rows.map(x=>x.command.requestId)).size,500);
 assert.throws(()=>directImportTemplate(importColumns.ITEM,[...data,data[0]]),/ROW_SHAPE/);
});
test('all invalid and duplicate rows reported, entire commit preview blocked',()=>{
 const matrix=[importColumns.ITEM,['ITEM-1','Valid','Nos','NONE'],['ITEM-1','Duplicate','Nos','NONE'],['ITEM-2','Bad tracking','Nos','WRONG'],['ITEM-3','Valid','Nos','BATCH']];
 const r=inspectDirectWorkbook(matrix,'ITEM',scope,randomUUID);
 assert.deepEqual(r.errors.map(x=>x.row),[3,4]);assert.deepEqual(r.rows.map(x=>x.row),[2,5]);
 assert.throws(()=>previewDirectWorkbook(matrix,'ITEM',scope,randomUUID),/Excel row 3/);
});
test('duplicate serial identity across two locations remains denied',()=>{
 const m=[importColumns.OPENING,['ITEM-1','STOCK','Nos','BIN-1','','SER-1','1'],['ITEM-1','STOCK','Nos','BIN-2','','SER-1','1']];
 assert.equal(inspectDirectWorkbook(m,'OPENING',scope,randomUUID).errors[0].error,'Duplicate serial in workbook');
});
test('export text cells do not become spreadsheet formulas and retain row receipt',async()=>{
 const headers=['code','request_id','result'],rows=[['=1+2',randomUUID(),'Committed']];
 assert.deepEqual(await readDirectImportMatrix(directWorkbookExport(headers,rows)),[headers,...rows]);
});
