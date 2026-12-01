/** HF103: independent in-memory transaction lines. A scan is not a posting. */
import {mergeRegisteredScan,type RegisteredDraft,type ScanMode} from './registered-scan.ts';
import type {ScanScope} from './scan-draft.ts';
import {validateP0Operation,type P0Operation} from './p0-operations.ts';
import {validateOpsA2ReturnRequest,type OpsA2ReturnRequest} from './ops-a2-return-preparation.ts';
export type Line=Readonly<{id:string;resolved:RegisteredDraft;manual:Readonly<Record<string,string>>}>;
export type Slot='sourceLeafId'|'destinationLeafId';
export type Routed=Readonly<{state:'APPLIED';lines:readonly Line[];lineId:string}>|Readonly<{state:'CHOOSE_LINE';candidates:readonly string[]}>;
export const MAX_LINES=50;
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/;
const inFields=['quantity','qcState','qcEvidenceId','receiptKey'] as const;
export const manualFields:Readonly<Record<ScanMode,readonly string[]>>={
 GRN:inFields,QC:inFields,IN:inFields,OUT:['quantity','workOrderId','fragmentId','purpose'],
 RETURN:['quantity','returnLineKey','originalIssueId','inspectionEvidenceId','inspectedCondition'],
 TRANSFER:['quantity','reason'],COUNT:['quantity','lineId','condition','inventoryState','evidenceId']
};
export function newLine(lines:readonly Line[],id:string):readonly Line[]{
 if(lines.length>=MAX_LINES||!uuid.test(id)||lines.some(x=>x.id===id))throw Error('HF103_LINE_LIMIT_OR_ID');
 return Object.freeze([...lines,Object.freeze({id,resolved:Object.freeze({}),manual:Object.freeze({})})]);
}
export function editLine(lines:readonly Line[],id:string,mode:ScanMode,key:string,value:string):readonly Line[]{
 if(!manualFields[mode].includes(key)||typeof value!=='string'||value.length>240||/[\x00-\x1f\x7f]/.test(value)||!lines.some(l=>l.id===id))throw Error('HF103_LINE_FIELD_DENIED');
 return Object.freeze(lines.map(l=>l.id===id?Object.freeze({...l,manual:Object.freeze({...l.manual,[key]:value})}):l));
}
export function removeLine(lines:readonly Line[],id:string):readonly Line[]{
 if(!lines.some(l=>l.id===id))throw Error('HF103_LINE_UNKNOWN');
 return Object.freeze(lines.filter(l=>l.id!==id));
}
function serialKey(x:RegisteredDraft):string{return x.serialNo&&x.itemCode?JSON.stringify([x.itemCode,x.serialNo]):'';}
export function routeRegisteredScan(lines:readonly Line[],reply:unknown,scope:ScanScope,mode:ScanMode,slot?:Slot,chosen?:string):Routed{
 if(!lines.length||lines.length>MAX_LINES||new Set(lines.map(l=>l.id)).size!==lines.length)throw Error('HF103_LINE_SET_DENIED');
 // Validate the resolved identity even before comparing lines. No arbitrary
 // server keys, inferred quantities, or partial cross-scope mutations.
 const patch=mergeRegisteredScan({},reply,scope,mode,slot);
 const key=serialKey(patch),existing=key?lines.filter(l=>serialKey(l.resolved)===key):[];
 if(existing.length>1||chosen&&existing.length===1&&existing[0].id!==chosen)throw Error('HF103_SERIAL_ALREADY_ON_OTHER_LINE');
 const candidates:{id:string;resolved:RegisteredDraft}[]=[];
 for(const line of lines){
  if(existing.length===1&&line.id!==existing[0].id)continue;
  try{
   const resolved=mergeRegisteredScan(line.resolved,reply,scope,mode,slot);
   if(Object.entries(line.manual).some(([k,v])=>v&&resolved[k]&&resolved[k]!==v))continue;
   candidates.push({id:line.id,resolved});
  }catch(e){if(!(e instanceof Error)||e.message!=='HF102_SCAN_CONFLICT_CLEAR_OR_NEW_LINE')throw e;}
 }
 if(!candidates.length)throw Error('HF103_SCAN_CONFLICT_ADD_OR_CHOOSE_LINE');
 if(chosen&&!candidates.some(c=>c.id===chosen))throw Error('HF103_CHOSEN_LINE_CONFLICT');
 // A duplicate serial goes back to its original line. Other ambiguous
 // matches need explicit selection; there is no automatic overwrite.
 if(!chosen&&candidates.length>1)return Object.freeze({state:'CHOOSE_LINE',candidates:Object.freeze(candidates.map(c=>c.id))});
 const selected=chosen?candidates.find(c=>c.id===chosen)!:candidates[0];
 const out=lines.map(l=>l.id===selected.id?Object.freeze({...l,resolved:selected.resolved}):l);
 return Object.freeze({state:'APPLIED',lines:Object.freeze(out),lineId:selected.id});
}
const docFields=['grnId','issueDocumentId','returnDocumentId','transferDocumentId','sessionId'];
// Existing P0 writer uses uppercase UUIDs for document transport while
// canonical QR readback returns lowercase PostgreSQL UUID text.
const docId=(k:string,v:string)=>docFields.includes(k)&&/^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i.test(v)?v.toUpperCase():v;
export type PreparedLine=Readonly<{state:'VALIDATED_NOT_POSTED';request:P0Operation|OpsA2ReturnRequest;durable:false;stockChanged:false;businessAuthorityVerified:false}>;
export function prepareLine(line:Line,scope:ScanScope,mode:ScanMode):PreparedLine{
 if(!uuid.test(line.id))throw Error('HF103_LINE_ID_DENIED');
 // QR-resolved values win. Manual references may fill only the separately
 // designated evidence fields, never change identity or approval authority.
 const get=(k:string)=>docId(k,line.resolved[k]??line.manual[k]??'');
 const kind=mode==='GRN'||mode==='QC'?'IN':mode;
 const common={requestId:line.id,kind,...scope,itemCode:get('itemCode'),productVersion:get('productVersion'),controlType:get('controlType'),quantity:get('quantity'),uom:get('uom'),serialNo:get('serialNo'),batchNo:get('batchNo')};
 const extra:Record<string,string>={};
 const keys=kind==='IN'?['leafLocationId','grnId','receiptKey','supplierId','invoiceNumber','qcState','qcEvidenceId']:kind==='OUT'?['leafLocationId','employeeId','workOrderId','issueDocumentId','fragmentId','purpose']:kind==='COUNT'?['leafLocationId','sessionId','stockEpoch','lineId','condition','inventoryState','evidenceId']:kind==='TRANSFER'?['sourceLeafId','destinationLeafId','transferDocumentId','reason']:['leafLocationId','employeeId','returnDocumentId','returnLineKey','originalIssueId','inspectionEvidenceId','inspectedCondition'];
 for(const k of keys)extra[k]=get(k);
 const request=kind==='RETURN'?validateOpsA2ReturnRequest({contractVersion:'HFT-R1-OPS-A2-RETURN-PREPARE-V1',...common,...extra}):validateP0Operation({contractVersion:'HFT-R1-STORES-P0-PREPARE-V1',...common,...extra});
 return Object.freeze({state:'VALIDATED_NOT_POSTED',request,durable:false,stockChanged:false,businessAuthorityVerified:false});
}
