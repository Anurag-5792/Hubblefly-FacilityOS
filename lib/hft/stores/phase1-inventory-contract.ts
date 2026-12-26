import {object,exactKeys,identifier} from '../roles/role-assignment.ts';
import {parseQuantity} from '../domain/quantity.ts';
import {literalUom} from '../domain/uom.ts';
export type InventoryCommand=Record<string,string>;
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const requestUuid=/^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/;
const text=(v:unknown,n:number,empty=false)=>{if(typeof v!=='string'||v.length>n||(!empty&&!v.trim())||/[\x00-\x1f\x7f]/.test(v))throw Error('HF133_INPUT_DENIED');return v;};
function id(v:unknown,request=false){if(typeof v!=='string'||!(request?requestUuid:uuid).test(v))throw Error('HF133_UUID_DENIED');return v;}
function cursor(v:unknown){return v===''?'':id(v);}
function lot(v:unknown){if(typeof v!=='string'||v!==''&&!/^[A-Za-z0-9][A-Za-z0-9._:-]{0,127}$/.test(v))throw Error('HF133_TRACKING_DENIED');return v;}
function version(v:unknown){if(typeof v!=='string'||!/^(0|[1-9][0-9]{0,18})$/.test(v)||BigInt(v)>9223372036854775807n)throw Error('HF133_ACCOUNT_VERSION_DENIED');return v;}
export const inventoryReadActions=['BUILD_PLAN','SHIP_PLAN','CONTEXT','CATALOG','BALANCES','HISTORY','RECONCILE','INVOICES','RECEIPTS','CUSTODY','MOVEMENT_PHOTO'] as const;
export function parseInventoryCommand(raw:unknown):InventoryCommand{
 const p=object(raw),action=p.action;
 if(action==='CONTEXT'){exactKeys(p,['action']);return {action};}
 const scope={hostEntity:identifier(p.hostEntity),hostSite:identifier(p.hostSite),hostWarehouse:identifier(p.hostWarehouse)};
 const common=['action','hostEntity','hostSite','hostWarehouse'];
 if(action==='BUILD_PLAN'||action==='SHIP_PLAN'||action==='BUILD'||action==='SHIP'){
  const build=action==='BUILD'||action==='BUILD_PLAN';
  const keys=[...common,'code','revision',...(build?['units']:[])];
  const command:InventoryCommand={...scope,action,code:identifier(p.code),revision:build?id(p.revision):version(p.revision)};
  if(build){
   if(typeof p.units!=='string'||!/^[1-9][0-9]{0,6}$/.test(p.units))throw Error('HF165_UNITS');
   command.units=p.units;
  }
  if(action==='BUILD_PLAN'||action==='SHIP_PLAN'){exactKeys(p,keys);return command;}
  exactKeys(p,[...keys,'kind','requestId','picks',...(build?['reference','locationId','batch','serial']:[])]);
  if(p.kind!=='INVENTORY'||typeof p.picks!=='string'||p.picks.length>140000)throw Error('HF165_INPUT');
  const picks:unknown=JSON.parse(p.picks);
  if(!Array.isArray(picks)||!picks.length||picks.length>512)throw Error('HF165_PICKS');
  command.kind='INVENTORY';command.requestId=id(p.requestId,true);
  command.picks=JSON.stringify(picks.map((raw:unknown)=>{
   const q=object(raw);exactKeys(q,['line','accountId','version','quantity']);
   const quantityMicro=parseQuantity(text(q.quantity,24));
   if(typeof q.line!=='string'||!/^[1-9][0-9]{0,2}$/.test(q.line)||quantityMicro<=0n)throw Error('HF165_PICKS');
   return {line:q.line,accountId:id(q.accountId),version:version(q.version),quantityMicro:String(quantityMicro)};
  }));
  if(build){
   const reference=text(p.reference,64).trim().toUpperCase();
   if(!/^[A-Z0-9][A-Z0-9._:/-]{1,63}$/.test(reference))throw Error('HF165_OUTPUT');
   return {...command,reference,locationId:identifier(p.locationId),batch:lot(p.batch),serial:lot(p.serial)};
  }
  return command;
 }
 if(action==='CATALOG'){exactKeys(p,[...common,'query']);return {action,...scope,query:text(p.query,80,true)};}
 if(action==='BALANCES'){exactKeys(p,[...common,'query','locationId','after']);return {action,...scope,query:text(p.query,80,true),locationId:p.locationId===''?'':identifier(p.locationId),after:cursor(p.after)};}
 if(action==='RECEIPTS'){exactKeys(p,[...common,'after']);return {action,...scope,after:cursor(p.after)};}
 if(action==='HISTORY'||action==='INVOICES'||action==='CUSTODY'){exactKeys(p,[...common,'query','after']);return {action,...scope,query:text(p.query,80,true),after:cursor(p.after)};}
 if(action==='RECONCILE'||action==='MOVEMENT_PHOTO'){exactKeys(p,[...common,'requestId']);return {action,...scope,requestId:id(p.requestId,true)};}
 if(typeof action!=='string'||!['OPENING','TRANSFER','WAREHOUSE_TRANSFER','COUNT','RECONCILE_COUNT','INVOICE_LINE','RECEIVE','ISSUE','RETURN'].includes(action))throw Error('HF133_ACTION_DENIED');
 const b={...scope,action,kind:'INVENTORY',code:identifier(p.code),requestId:id(p.requestId,true)};
 const keys=[...common,'kind','code','requestId'];
 let evidence:Record<string,string>={};
 if(Object.hasOwn(p,'movementDetails')){
  if(!['RECEIVE','ISSUE'].includes(action)||typeof p.movementDetails!=='string'||p.movementDetails.length>183000)throw Error('HF159_MOVEMENT_EVIDENCE_DENIED');
  const m=object(JSON.parse(p.movementDetails));exactKeys(m,['date','reference','remarks','qrCode','photoBase64']);
  const date=text(m.date,10),reference=text(m.reference,128,true).trim(),remarks=text(m.remarks,500,true).trim(),qrCode=text(m.qrCode,42,true).trim(),photoBase64=text(m.photoBase64,180000,true);
  if(!/^\d{4}-\d{2}-\d{2}$/.test(date)||!Number.isFinite(Date.parse(date+'T00:00:00Z'))||new Date(date+'T00:00:00Z').toISOString().slice(0,10)!==date||qrCode&&!/^HFTQ2-[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/.test(qrCode)||photoBase64&&(!/^[A-Za-z0-9+/]+={0,2}$/.test(photoBase64)||photoBase64.length%4!==0))throw Error('HF159_MOVEMENT_EVIDENCE_DENIED');
  keys.push('movementDetails');evidence={movementDetails:JSON.stringify({date,reference,remarks,qrCode,photoBase64})};
 }
 if(p.kind!=='INVENTORY')throw Error('HF133_KIND_DENIED');
 if(action==='RECONCILE_COUNT'){exactKeys(p,[...keys,'countRequestId']);return {...b,countRequestId:id(p.countRequestId,true)};}
 if(typeof p.quantity!=='string')throw Error('HF133_QUANTITY_DENIED');
 const micro=parseQuantity(p.quantity);
 if(micro<0n||micro>9223372036854775807n||!['COUNT','RECEIVE'].includes(action)&&micro===0n)throw Error('HF133_QUANTITY_DENIED');
 const q={...b,...evidence,quantityMicro:micro.toString(),uom:literalUom(p.uom,'HF133_UOM_DENIED')};
 if(action==='INVOICE_LINE'||action==='RECEIVE'){
  if(typeof p.productVersion!=='string'||!/^[A-Z0-9][A-Z0-9._-]{0,63}$/.test(p.productVersion))throw Error('HF133_PRODUCT_VERSION_DENIED');
  if(action==='INVOICE_LINE'){
   exactKeys(p,[...keys,'quantity','uom','productVersion','supplierId','invoiceNumber','invoiceDate','lineNumber']);
   const invoiceNumber=text(p.invoiceNumber,96),invoiceDate=text(p.invoiceDate,10),lineNumber=text(p.lineNumber,4);
   if(invoiceNumber!==invoiceNumber.trim()||!/^\d{4}-\d{2}-\d{2}$/.test(invoiceDate)||!Number.isFinite(Date.parse(invoiceDate+'T00:00:00Z'))||new Date(invoiceDate+'T00:00:00Z').toISOString().slice(0,10)!==invoiceDate||!/^[1-9][0-9]{0,3}$/.test(lineNumber))throw Error('HF134_INVOICE_INPUT_DENIED');
   return {...q,productVersion:p.productVersion,supplierId:identifier(p.supplierId),invoiceNumber,invoiceDate,lineNumber};
  }
  exactKeys(p,[...keys,'quantity','deliveredQuantity','uom','productVersion','invoiceLineId','physicalReceiptId','locationId','batch','serial','qcNote']);
  if(typeof p.deliveredQuantity!=='string')throw Error('HF134_RECEIPT_INPUT_DENIED');
  const delivered=parseQuantity(p.deliveredQuantity);if(delivered<=0n||delivered<micro)throw Error('HF134_RECEIPT_CEILING');
  return {...q,productVersion:p.productVersion,deliveredMicro:delivered.toString(),invoiceLineId:id(p.invoiceLineId),physicalReceiptId:identifier(p.physicalReceiptId),locationId:identifier(p.locationId),batch:lot(p.batch),serial:lot(p.serial),qcNote:text(p.qcNote,500).trim()};
 }
 if(action==='OPENING'){
  exactKeys(p,[...keys,'quantity','uom','productVersion','locationId','batch','serial']);
  if(typeof p.productVersion!=='string'||!/^[A-Z0-9][A-Z0-9._-]{0,63}$/.test(p.productVersion))throw Error('HF133_PRODUCT_VERSION_DENIED');
  return {...q,productVersion:p.productVersion,locationId:identifier(p.locationId),batch:lot(p.batch),serial:lot(p.serial)};
 }
 if(action==='RETURN'){
  exactKeys(p,[...keys,'quantity','uom','issueCommandId','expectedVersion','expectedCustodyVersion','condition','inspectionNote']);
  const condition=text(p.condition,16);if(!['GOOD','DAMAGED','QUARANTINE'].includes(condition))throw Error('HF135_RETURN_INPUT_DENIED');
  return {...q,issueCommandId:id(p.issueCommandId,true),expectedVersion:version(p.expectedVersion),expectedCustodyVersion:version(p.expectedCustodyVersion),condition,inspectionNote:text(p.inspectionNote,500).trim()};
 }
 if(action==='COUNT'&&Object.hasOwn(p,'countEvidence')){
  exactKeys(p,[...keys,'quantity','uom','productVersion','locationId','batch','countEvidence']);
  if(micro<=0n||typeof p.productVersion!=='string'||!/^[A-Z0-9][A-Z0-9._-]{0,63}$/.test(p.productVersion))throw Error('HF133_COUNT_REFERENCE_DENIED');
  const batch=lot(p.batch),countEvidence=text(p.countEvidence,500).trim();
  if(!batch||!countEvidence)throw Error('HF133_COUNT_REFERENCE_DENIED');
  return {...q,productVersion:p.productVersion,locationId:identifier(p.locationId),batch,countEvidence};
 }
 const pos={...q,sourceAccountId:id(p.sourceAccountId),expectedVersion:version(p.expectedVersion)};
 if(action==='ISSUE'){
  if(Object.hasOwn(p,'recipientName')){
   exactKeys(p,[...keys,'quantity','uom','sourceAccountId','expectedVersion','recipientName','purpose','workOrderId']);
   const recipientName=text(p.recipientName,100).trim().replace(/\s+/gu,' ');
   if(recipientName.length<2||!/[\p{L}]/u.test(recipientName))throw Error('HF135_ISSUE_INPUT_DENIED');
   return {...pos,employeeId:'CUST-'+b.requestId.replaceAll('-','').toUpperCase(),recipientName,purpose:text(p.purpose,240).trim(),workOrderId:text(p.workOrderId,128,true).trim()};
  }
  exactKeys(p,[...keys,'quantity','uom','sourceAccountId','expectedVersion','employeeId','purpose','workOrderId',...('recipientHomeEntity' in p?['recipientHomeEntity']:[])]);
  return {...pos,employeeId:identifier(p.employeeId),...('recipientHomeEntity' in p?{recipientHomeEntity:identifier(p.recipientHomeEntity)}:{}),purpose:text(p.purpose,240).trim(),workOrderId:text(p.workOrderId,128,true).trim()};
 }
 if(action==='COUNT'){exactKeys(p,[...keys,'quantity','uom','sourceAccountId','expectedVersion']);return pos;}
 if(action==='WAREHOUSE_TRANSFER'){
  exactKeys(p,[...keys,'quantity','uom','sourceAccountId','expectedVersion','destinationLocation','destinationSiteId','destinationWarehouseId']);
  const destinationWarehouseId=identifier(p.destinationWarehouseId);
  if(destinationWarehouseId===scope.hostWarehouse)throw Error('HF136_DESTINATION_SCOPE_DENIED');
  return {...pos,destinationLocation:identifier(p.destinationLocation),destinationSiteId:identifier(p.destinationSiteId),destinationWarehouseId};
 }
 exactKeys(p,[...keys,'quantity','uom','sourceAccountId','expectedVersion','destinationLocation']);
 return {...pos,destinationLocation:identifier(p.destinationLocation)};
}
