import {object,exactKeys,identifier} from '../roles/role-assignment.ts';
import {validateP0Operation,type P0In} from './p0-operations.ts';
import type {ScanScope} from './scan-draft.ts';
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const request=/^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/;
function id(v:unknown,rx=uuid){if(typeof v!=='string'||!rx.test(v))throw Error('HF107_ID_DENIED');return v;}
export function validateReceiptSource(raw:unknown):{warehouseId:string;payload:Record<string,unknown>}{
 const p={...object(raw)},warehouseId=identifier(p.warehouseId);delete p.warehouseId;
 if(p.action==='READ_RECEIPT_SOURCE'){exactKeys(p,['action','requestId']);return {warehouseId,payload:{action:p.action,requestId:id(p.requestId,request)}};}
 exactKeys(p,['action','requestId','grnId','reason','evidenceSha256','confirm','fragments']);
 if(p.action!=='ISSUE_RECEIPT_SOURCE'||p.confirm!==true||typeof p.reason!=='string'||p.reason!==p.reason.trim()||p.reason.length<8||p.reason.length>500||/[\x00-\x1f\x7f]/.test(p.reason)||typeof p.evidenceSha256!=='string'||!/^[a-f0-9]{64}$/.test(p.evidenceSha256)||p.evidenceSha256==='0'.repeat(64)||!Array.isArray(p.fragments)||p.fragments.length<1||p.fragments.length>50)throw Error('HF107_INPUT_DENIED');
 const fragments=p.fragments.map(x=>{const f=object(x);exactKeys(f,['fragmentId','expectedInspectionId','leafLocationId']);return {fragmentId:id(f.fragmentId),expectedInspectionId:id(f.expectedInspectionId),leafLocationId:identifier(f.leafLocationId)};});
 if(new Set(fragments.map(x=>x.fragmentId)).size!==fragments.length)throw Error('HF107_DUPLICATE_FRAGMENT');
 return {warehouseId,payload:{action:p.action,requestId:id(p.requestId,request),grnId:id(p.grnId),reason:p.reason,evidenceSha256:p.evidenceSha256,confirm:true,fragments}};
}
export function assertReceiptSourceBatch(raw:unknown,scope:ScanScope,expectedRequestId:string){
 const x=object(raw);
 if(x.state!=='CANONICAL_RECEIPT_SOURCE_RECORDED'||x.requestId!==expectedRequestId||x.durable!==true||x.stockChanged!==false||x.postingAuthorized!==false||typeof x.sourceRevision!=='string'||! /^[1-9][0-9]*$/.test(x.sourceRevision)||!Array.isArray(x.receipts)||x.receipts.length<1||x.receipts.length>50)throw Error('HF107_READBACK_DENIED');
 const grnId=id(x.grnId),receiptIds=new Set<string>(),fragmentIds=new Set<string>();
 for(const v of x.receipts){
  const row=object(v),receiptId=id(row.receiptId),fragmentId=id(row.fragmentId),p=object(row.request);
  exactKeys(row,['receiptId','fragmentId','sourceActionKey','posted','request']);
  if(receiptIds.has(receiptId)||fragmentIds.has(fragmentId)||typeof row.posted!=='boolean'||p.grnId!==grnId.toUpperCase()||p.legalEntityId!==scope.legalEntityId||p.siteId!==scope.siteId||p.warehouseId!==scope.warehouseId||p.qcState!=='ACCEPTED'||Object.hasOwn(p,'requestId')||typeof row.sourceActionKey!=='string'||typeof p.receiptKey!=='string'||!row.sourceActionKey.startsWith(p.receiptKey+':')||! /^[1-9][0-9]*$/.test(row.sourceActionKey.slice(p.receiptKey.length+1)))throw Error('HF107_RECEIPT_IDENTITY_DENIED');
  const op=validateP0Operation({...p,requestId:expectedRequestId});if(op.kind!=='IN')throw Error('HF107_RECEIVE_ONLY');
  receiptIds.add(receiptId);fragmentIds.add(fragmentId);
 }
 return x;
}
/** The existing protected RECEIVE route still authenticates its own operator,
 * resolves its canonical P2 source and approval, and reconciles the command.
 * This is not a stock command, signature, session or permission grant.
 */
export function prepareIssuedReceive(raw:unknown,scope:ScanScope,issuanceId:string,receiptId:string,newPostingRequestId:string):P0In{
 const x=assertReceiptSourceBatch(raw,scope,issuanceId);
 if(newPostingRequestId===issuanceId)throw Error('HF107_DISTINCT_POSTING_REQUEST_REQUIRED');
 const row=(x.receipts as Record<string,unknown>[]).find(v=>v.receiptId===receiptId);
 if(!row||row.posted!==false)throw Error('HF107_UNPOSTED_RECEIPT_REQUIRED');
 const op=validateP0Operation({...object(row.request),requestId:id(newPostingRequestId,request)});
 if(op.kind!=='IN')throw Error('HF107_RECEIVE_ONLY');return op;
}
