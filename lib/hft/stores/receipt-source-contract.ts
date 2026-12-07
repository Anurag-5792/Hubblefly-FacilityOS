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
 if(typeof x.issuedSourceRevision!=='string'||! /^[1-9][0-9]*$/.test(x.issuedSourceRevision)||BigInt(x.issuedSourceRevision)>BigInt(String(x.sourceRevision)))throw Error('HF108_ISSUANCE_REVISION_DENIED');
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

export const correctionActions=['PROPOSE_RECEIPT_CORRECTION','APPROVE_RECEIPT_CORRECTION','READ_RECEIPT_CORRECTION'] as const;
export function validateReceiptCorrection(raw:unknown):{warehouseId:string;payload:Record<string,unknown>}{
 const p={...object(raw)},warehouseId=identifier(p.warehouseId);delete p.warehouseId;
 if(p.action==='READ_RECEIPT_CORRECTION'){exactKeys(p,['action','proposalId']);return {warehouseId,payload:{action:p.action,proposalId:id(p.proposalId,request)}};}
 if(typeof p.reason!=='string'||p.reason!==p.reason.trim()||p.reason.length<8||p.reason.length>500||/[\x00-\x1f\x7f]/.test(p.reason)||typeof p.evidenceSha256!=='string'||!/^[a-f0-9]{64}$/.test(p.evidenceSha256)||p.evidenceSha256==='0'.repeat(64))throw Error('HF108_CORRECTION_EVIDENCE_REQUIRED');
 const base={action:p.action,requestId:id(p.requestId,request),reason:p.reason,evidenceSha256:p.evidenceSha256};
 if(p.action==='PROPOSE_RECEIPT_CORRECTION'){
  exactKeys(p,['action','requestId','reason','evidenceSha256','receiptId','expectedSourceRevision','destinationLeafId']);
  if(typeof p.expectedSourceRevision!=='string'||! /^[1-9][0-9]{0,17}$/.test(p.expectedSourceRevision))throw Error('HF108_REVISION_DENIED');
  return {warehouseId,payload:{...base,receiptId:id(p.receiptId),expectedSourceRevision:p.expectedSourceRevision,destinationLeafId:identifier(p.destinationLeafId)}};
 }
 exactKeys(p,['action','requestId','reason','evidenceSha256','proposalId','confirm']);
 if(p.action!=='APPROVE_RECEIPT_CORRECTION'||p.confirm!==true)throw Error('HF108_CORRECTION_CONFIRM_REQUIRED');
 return {warehouseId,payload:{...base,proposalId:id(p.proposalId,request),confirm:true}};
}
export function assertCorrectionRead(raw:unknown,proposalId:string){
 const x=object(raw);
 if(x.state!=='RECEIPT_CORRECTION_READ'||x.proposalId!==proposalId||x.durable!==true||x.stockChanged!==false||x.postingAuthorized!==false||typeof x.posted!=='boolean'||typeof x.quantityMicro!=='string'||! /^[1-9][0-9]*$/.test(x.quantityMicro)||typeof x.expectedSourceRevision!=='string'||! /^[1-9][0-9]*$/.test(x.expectedSourceRevision)||typeof x.sourceRevision!=='string'||! /^[1-9][0-9]*$/.test(x.sourceRevision))throw Error('HF108_CORRECTION_READ_DENIED');
 id(x.receiptId);id(x.grnId);identifier(x.beforeLeafId);identifier(x.destinationLeafId);identifier(x.currentLeafId);
 if(x.appliedRequestId!==null){id(x.appliedRequestId,request);if(typeof x.appliedSourceRevision!=='string'||BigInt(x.appliedSourceRevision)!==BigInt(x.expectedSourceRevision)+1n)throw Error('HF108_CORRECTION_REVISION_DENIED');}
 else if(x.appliedSourceRevision!==null)throw Error('HF108_CORRECTION_REVISION_DENIED');
 return x;
}
export function assertCorrectionResult(p:Record<string,unknown>,out:unknown,readback:unknown){
 const x=object(out),proposed=p.action==='PROPOSE_RECEIPT_CORRECTION',proposalId=id(x.proposalId,request),v=assertCorrectionRead(readback,proposalId);
 if(x.state!==(proposed?'RECEIPT_CORRECTION_PROPOSED':'RECEIPT_CORRECTION_APPLIED')||x.requestId!==p.requestId||x.receiptId!==v.receiptId||x.durable!==true||x.stockChanged!==false||x.postingAuthorized!==false)throw Error('HF108_COMMIT_UNCONFIRMED');
 if(proposed){if(proposalId!==p.requestId||v.receiptId!==p.receiptId||v.destinationLeafId!==p.destinationLeafId||v.expectedSourceRevision!==p.expectedSourceRevision||v.reason!==p.reason||v.evidenceSha256!==p.evidenceSha256||x.sourceRevision!==v.expectedSourceRevision)throw Error('HF108_COMMIT_UNCONFIRMED');}
 else if(proposalId!==p.proposalId||v.appliedRequestId!==p.requestId||x.sourceRevision!==v.appliedSourceRevision)throw Error('HF108_COMMIT_UNCONFIRMED');
 return v;
}
