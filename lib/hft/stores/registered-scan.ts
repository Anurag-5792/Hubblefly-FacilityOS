import type {ScanScope} from './scan-draft.ts';
export const QR_KINDS=['ITEM','LOCATION','BATCH','SERIAL','SUPPLIER','INVOICE','GRN','QC','EMPLOYEE','ISSUE','RETURN','COUNT','TRANSFER','SFG','DRONE_MODEL','CONTAINER'] as const;
export const SCAN_MODES=['GRN','QC','IN','OUT','RETURN','TRANSFER','COUNT'] as const;
export type ScanMode=typeof SCAN_MODES[number];
export type QrKind=typeof QR_KINDS[number];
export type RegisteredDraft=Readonly<Record<string,string>>;
const fields:Record<QrKind,readonly string[]>={
 ITEM:['itemCode','productVersion','uom','controlType'],BATCH:['itemCode','productVersion','uom','controlType','batchNo'],SERIAL:['itemCode','productVersion','uom','controlType','serialNo'],
 LOCATION:['locationId','leaf'],SUPPLIER:['supplierId'],INVOICE:['supplierId','invoiceNumber'],GRN:['grnId','supplierId','invoiceNumber'],QC:['grnId','receiptKey'],
 EMPLOYEE:['employeeId'],ISSUE:['issueDocumentId','employeeId'],RETURN:['returnDocumentId','employeeId'],COUNT:['sessionId','stockEpoch'],SFG:['sfgBomId','itemCode','productVersion','uom','controlType'],DRONE_MODEL:['droneModelId','modelName','variantName'],CONTAINER:['locationId','leaf','containerPath'],TRANSFER:['transferDocumentId','itemCode','productVersion','sourceLeafId','destinationLeafId']
};
const common:QrKind[]=['ITEM','LOCATION','BATCH','SERIAL','SFG','CONTAINER'];
const allowed:Record<ScanMode,readonly QrKind[]>={
 GRN:[...common,'SUPPLIER','INVOICE','GRN','QC'],QC:[...common,'SUPPLIER','INVOICE','GRN','QC'],IN:[...common,'SUPPLIER','INVOICE','GRN','QC'],
 OUT:[...common,'EMPLOYEE','ISSUE'],RETURN:[...common,'EMPLOYEE','ISSUE','RETURN'],TRANSFER:[...common,'TRANSFER'],COUNT:[...common,'COUNT']
};
function obj(x:unknown):Record<string,unknown>{if(!x||typeof x!=='object'||Array.isArray(x))throw Error('HF102_RESOLUTION_INVALID');return x as Record<string,unknown>;}
const value=(v:unknown):v is string=>typeof v==='string'&&v.length>0&&v.length<=128&&!/[\x00-\x1f\x7f]/.test(v);
export function mergeRegisteredScan(draft:RegisteredDraft,reply:unknown,scope:ScanScope,mode:ScanMode,slot?:'sourceLeafId'|'destinationLeafId'):RegisteredDraft{
 const r=obj(reply),kind=r.kind as QrKind;
 if(r.state!=='LABEL_RESOLVED'||r.stockChanged!==false||r.legalEntityId!==scope.legalEntityId||r.siteId!==scope.siteId||r.warehouseId!==scope.warehouseId||
  typeof r.code!=='string'||!/^HFTQ2-[0-9a-f-]{36}$/.test(r.code)||!QR_KINDS.includes(kind)||!allowed[mode].includes(kind))throw Error('HF102_SCAN_SCOPE_OR_KIND_DENIED');
 const f=obj(r.fields),expected=fields[kind];
 if(Object.keys(f).length!==expected.length||expected.some(k=>!Object.hasOwn(f,k)))throw Error('HF102_RESOLUTION_FIELDS_DENIED');
 const patch:Record<string,string>={};
 for(const k of expected){if(k==='leaf'){if(f.leaf!==true)throw Error('HF102_LEAF_LOCATION_REQUIRED');continue;}if(k==='containerPath'){if(typeof f[k]!=='string'||f[k].length>2048||!f[k].startsWith(scope.warehouseId+'/')||!f[k].endsWith('/'+String(f.locationId)))throw Error('HF104_CONTAINER_PATH_DENIED');continue;}if(!value(f[k]))throw Error('HF102_RESOLUTION_FIELDS_DENIED');patch[k]=f[k] as string;}
 if(kind==='LOCATION'||kind==='CONTAINER'){
  const id=patch.locationId;delete patch.locationId;
  if(mode==='TRANSFER'){
   if(draft.sourceLeafId===id||draft.destinationLeafId===id)return draft;
   if(!slot)throw Error('HF102_CHOOSE_TRANSFER_LOCATION_SLOT');
   patch[slot]=id;
  }else patch.leafLocationId=id;
 }
 if(patch.controlType&&!['NONE','BATCH','SERIAL'].includes(patch.controlType))throw Error('HF102_TRACEABILITY_DENIED');
 for(const k of Object.keys(patch))if(draft[k]&&draft[k]!==patch[k])throw Error('HF102_SCAN_CONFLICT_CLEAR_OR_NEW_LINE');
 const out={...draft,...patch};
 if(out.batchNo&&out.serialNo||out.sourceLeafId&&out.sourceLeafId===out.destinationLeafId)throw Error('HF102_SCAN_CONFLICT_CLEAR_OR_NEW_LINE');
 return Object.freeze(out);
}

/** Model labels never become a finished-drone unit or an inventory line. */
export function readRegisteredDroneModel(reply:unknown,scope:ScanScope){
 const r=obj(reply),f=obj(r.fields);
 if(r.state!=='LABEL_RESOLVED'||r.stockChanged!==false||r.kind!=='DRONE_MODEL'||r.legalEntityId!==scope.legalEntityId||r.siteId!==scope.siteId||r.warehouseId!==scope.warehouseId||typeof r.code!=='string'||!/^HFTQ2-[0-9a-f-]{36}$/.test(r.code)||Object.keys(f).length!==3||typeof f.droneModelId!=='string'||! /^[0-9a-f-]{36}$/.test(f.droneModelId)||[f.modelName,f.variantName].some(x=>typeof x!=='string'||!x.trim()||x.length>160||/[\x00-\x1f\x7f]/.test(x)))throw Error('HF104_MODEL_LOOKUP_DENIED');
 return Object.freeze({droneModelId:f.droneModelId,modelName:f.modelName as string,variantName:f.variantName as string});
}
