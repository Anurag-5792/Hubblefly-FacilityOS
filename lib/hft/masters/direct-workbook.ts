import {parseSpecifications,workbookMeasures,specColumns,hasSpecifications} from './item-specification.ts';
import {parsePhase1Command} from '../live/phase1-direct-contract.ts';
import {parseInventoryCommand} from '../stores/phase1-inventory-contract.ts';
export type WorkbookKind='ITEM'|'ITEM_VERSION'|'SUPPLIER'|'LOCATION'|'OPENING';
export type ImportScope={hostEntity:string;hostSite:string;hostWarehouse:string};
export type WorkbookRow={row:number;command:Record<string,string>;displayValues?:Record<string,string>};
export function workbookDisplayValue(row:WorkbookRow,column:string):string{return row.displayValues?.[column]??row.command[column]??'';}
export const MAX_DIRECT_WORKBOOK_ROWS=500;
export type WorkbookDiagnostic={row:number;values:string[];error:string};
export const importColumns:Record<WorkbookKind,readonly string[]>={
 ITEM:['code','description','uom','tracking'],
 ITEM_VERSION:['code','expectedVersion','productVersion','identityKind','versionState'],
 SUPPLIER:['code','legalName','contactPerson','mobile','email','address','gstNumber'],
 LOCATION:['code','displayName','parentLocation'],
 OPENING:['code','productVersion','uom','locationId','batch','serial','quantity']
};
export const workbookColumns={...importColumns,ITEM:[...importColumns.ITEM,...specColumns]};
export function inspectDirectWorkbook(matrix:readonly (readonly string[])[],kind:WorkbookKind,scope:ImportScope,newId:()=>string):{rows:WorkbookRow[];errors:WorkbookDiagnostic[]}{
 const columns=kind==='ITEM'&&JSON.stringify(matrix[0])===JSON.stringify(workbookColumns.ITEM)?workbookColumns.ITEM:kind==='SUPPLIER'&&JSON.stringify(matrix[0])===JSON.stringify(['code','legalName'])?['code','legalName']:importColumns[kind];
 if(!columns||matrix.length<2||matrix.length>MAX_DIRECT_WORKBOOK_ROWS+1||JSON.stringify(matrix[0])!==JSON.stringify(columns))throw Error('HF138_WORKBOOK_HEADER_OR_SIZE_DENIED');
 const seen=new Set<string>(),serials=new Set<string>(),requests=new Set<string>(),out:WorkbookRow[]=[],errors:WorkbookDiagnostic[]=[];
 for(let i=1;i<matrix.length;i++){
  const values=matrix[i];
  if(values.every(v=>v===''))continue;
  try{
   if(values.length>columns.length)throw Error('Unexpected column');
   const fields=Object.fromEntries(columns.map((name,j)=>[name,values[j]??'']));
   if(Object.entries(fields).some(([k,v])=>typeof v!=='string'||/[\u0000-\u001f\u007f]/.test(kind==='SUPPLIER'&&k==='address'?v.replace(/\r\n?|\n/g,''):v)))throw Error('Invalid text cell');
   const requestId=newId();
   if(requests.has(requestId))throw Error('Duplicate request identity');
   requests.add(requestId);
   const command:Record<string,string>={...scope,requestId,kind:kind==='OPENING'?'INVENTORY':kind==='ITEM_VERSION'?'ITEM':kind,action:kind==='OPENING'?'OPENING':kind==='ITEM_VERSION'?'CREATE_VERSION':'CREATE',...fields};
   if(kind==='ITEM'&&columns.length>4){
    const specification=parseSpecifications({make:fields.make,model:fields.model,partNumber:fields.partNumber,
      dimensions:workbookMeasures(fields.dimensions),ratings:workbookMeasures(fields.ratings)});
    if(hasSpecifications(specification))command.specification=JSON.stringify(specification);
    for(const key of specColumns)delete command[key];
   }
   if(kind==='SUPPLIER'&&columns.length>2){command.supplierContact=JSON.stringify({contactPerson:fields.contactPerson,mobile:fields.mobile,email:fields.email,address:fields.address,gstNumber:fields.gstNumber});for(const k of ['contactPerson','mobile','email','address','gstNumber'])delete command[k];}
   if(kind!=='OPENING'){
    command.expectedVersion=kind==='ITEM_VERSION'?fields.expectedVersion:'0';
    parsePhase1Command(command);
   }else parseInventoryCommand(command);
   const key=JSON.stringify(kind==='ITEM_VERSION'?[fields.code,fields.productVersion]:kind==='OPENING'?[fields.code,fields.productVersion,fields.locationId,fields.batch,fields.serial]:[fields.code]);
   if(seen.has(key))throw Error('Duplicate identity in workbook');seen.add(key);
   if(kind==='OPENING'&&fields.serial){const identity=JSON.stringify([fields.code,fields.serial]);if(serials.has(identity))throw Error('Duplicate serial in workbook');serials.add(identity);}
   out.push(kind==='SUPPLIER'||kind==='ITEM'?{row:i+1,command,displayValues:fields}:{row:i+1,command});
  }catch(e){errors.push({row:i+1,values:[...values],error:e instanceof Error?e.message:'Invalid data'});}
 }
 if(!out.length&&!errors.length)throw Error('Workbook has no actual data rows');
 return {rows:out,errors};
}
export function previewDirectWorkbook(matrix:readonly (readonly string[])[],kind:WorkbookKind,scope:ImportScope,newId:()=>string):WorkbookRow[]{const result=inspectDirectWorkbook(matrix,kind,scope,newId);if(result.errors.length)throw Error('Excel row '+result.errors[0].row+': '+result.errors[0].error);return result.rows;}
export type StockCatalogItem={code:string;productVersion:string;uom:string;tracking:string};
export function validateOpeningWorkbookRow(row:WorkbookRow,catalog:{items:StockCatalogItem[];locations:{locationId:string}[]}){
 const c=row.command,normalized=parseInventoryCommand(c);
 if(c.action!=='OPENING')throw Error('Not an opening stock row');
 const item=catalog.items.find(x=>x.code===c.code&&x.productVersion===c.productVersion);
 if(!item||item.uom!==c.uom)throw Error('Excel row '+row.row+': active item identity or literal UOM not found');
 if(!catalog.locations.some(l=>l.locationId===c.locationId))throw Error('Excel row '+row.row+': active leaf storage position not found');
 if(!((item.tracking==='NONE'&&!c.batch&&!c.serial)||(item.tracking==='BATCH'&&!!c.batch&&!c.serial)||(item.tracking==='SERIAL'&&!c.batch&&!!c.serial&&normalized.quantityMicro==='1000000')||(item.tracking==='BATCH_SERIAL'&&!!c.batch&&!!c.serial&&normalized.quantityMicro==='1000000')))throw Error('Excel row '+row.row+': invalid tracking identity or serialized quantity');
}
