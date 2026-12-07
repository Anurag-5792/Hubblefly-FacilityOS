/** Bounded scan-first locator collection; labels are lookup hints, NOT authority.
 * Existing protected stock read must verify the exact identity before form use.
 * No quantity, QC, approval, role or posting status is derived from a label.
 */
export type ScanScope=Readonly<{legalEntityId:string;siteId:string;warehouseId:string}>;
export type ScanKind='ITEM'|'BATCH'|'SERIAL'|'LOCATION';
export type ScanIdentity=Readonly<{itemCode:string;productVersion:string;leafLocationId:string;serialNo:string;batchNo:string}>;
export type ScanDraft=ScanIdentity;
export const emptyScanDraft:ScanDraft=Object.freeze({itemCode:'',productVersion:'',leafLocationId:'',serialNo:'',batchNo:''});
const id=/^[A-Z0-9][A-Z0-9._:-]{1,63}$/;
const fields=['itemCode','productVersion','leafLocationId','serialNo','batchNo'] as const;
function checkId(v:unknown):string{if(typeof v!=='string'||!id.test(v))throw Error('SCAN_INVALID_ID');return v;}
export function collectScan(draft:ScanDraft,raw:string,scope:ScanScope):ScanDraft{
 if(typeof raw!=='string'||raw.length>512||raw!==raw.trim())throw Error('SCAN_INVALID_CODE');
 const [format,kind,entity,site,warehouse,...values]=raw.split('|');
 if(format!=='HFTQR1'||!['ITEM','BATCH','SERIAL','LOCATION'].includes(kind))throw Error('SCAN_UNKNOWN_FORMAT');
 if(checkId(entity)!==scope.legalEntityId||checkId(site)!==scope.siteId||checkId(warehouse)!==scope.warehouseId)throw Error('SCAN_WRONG_SCOPE');
 const count=kind==='LOCATION'?1:kind==='ITEM'?2:3;
 if(values.length!==count)throw Error('SCAN_INVALID_CODE');
 values.forEach(checkId);
 const next:Partial<Record<keyof ScanDraft,string>>=kind==='LOCATION'?{leafLocationId:values[0]}:{itemCode:values[0],productVersion:values[1],...(kind==='BATCH'?{batchNo:values[2]}:kind==='SERIAL'?{serialNo:values[2]}:{})};
 for(const k of fields)if(next[k]&&draft[k]&&next[k]!==draft[k])throw Error('SCAN_CONFLICT_CLEAR_DRAFT_FIRST');
 const merged={...draft,...next};
 if(merged.serialNo&&merged.batchNo)throw Error('SCAN_CONFLICT_TRACEABILITY');
 return Object.freeze(merged);
}
export function scanReady(draft:ScanDraft):boolean{return !!(draft.itemCode&&draft.productVersion&&draft.leafLocationId);}
export function scanQuery(draft:ScanDraft,scope:ScanScope){
 if(!scanReady(draft))throw Error('SCAN_ITEM_VERSION_AND_LOCATION_REQUIRED');
 return {contractVersion:'HFT-R1-P0-READ-V1',intent:'BALANCES',...scope,itemCode:draft.itemCode,productVersion:draft.productVersion,leafLocationId:draft.leafLocationId,employeeId:'',cursor:'',limit:100};
}
function record(v:unknown):Record<string,unknown>{if(!v||typeof v!=='object'||Array.isArray(v))throw Error('SCAN_READBACK_INVALID');return v as Record<string,unknown>;}
export function verifiedScanIdentity(draft:ScanDraft,scope:ScanScope,response:unknown):ScanIdentity{
 if(!scanReady(draft))throw Error('SCAN_ITEM_VERSION_AND_LOCATION_REQUIRED');
 const a=record(response);
 if(a.state!=='AUTHORITATIVE_READ'||a.intent!=='BALANCES'||a.durable!==true||a.synthetic!==false||!id.test(String(a.sourceEpoch??''))||a.nextCursor!==''||!Array.isArray(a.rows)||a.rows.length>100)throw Error('SCAN_COMPLETE_PROTECTED_READ_REQUIRED');
 const candidates=new Map<string,ScanIdentity>();
 for(const v of a.rows){
  const row=record(v);
  if(row.legalEntityId!==scope.legalEntityId||row.siteId!==scope.siteId||row.warehouseId!==scope.warehouseId||row.itemCode!==draft.itemCode||row.productVersion!==draft.productVersion||row.leafLocationId!==draft.leafLocationId)throw Error('SCAN_READBACK_SCOPE_MISMATCH');
  const serial=row.serialNo===''?'':checkId(row.serialNo),batch=row.batchNo===''?'':checkId(row.batchNo);
  if(serial&&batch)throw Error('SCAN_READBACK_TRACEABILITY_INVALID');
  if(draft.serialNo&&draft.serialNo!==serial||draft.batchNo&&draft.batchNo!==batch)continue;
  const identity={itemCode:draft.itemCode,productVersion:draft.productVersion,leafLocationId:draft.leafLocationId,serialNo:serial,batchNo:batch};
  candidates.set(JSON.stringify(identity),identity);
 }
 if(candidates.size!==1)throw Error(candidates.size?'SCAN_AMBIGUOUS_SCAN_TRACEABILITY':'SCAN_NO_AUTHORITATIVE_MATCH');
 return Object.freeze([...candidates.values()][0]);
}
