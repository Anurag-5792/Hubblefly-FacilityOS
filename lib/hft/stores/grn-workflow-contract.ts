import {parseQuantity,formatQuantity} from '../domain/quantity.ts';
import {invoiceKey} from '../domain/grn.ts';
import {object,exactKeys,identifier} from '../roles/role-assignment.ts';
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const request=/^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/;
function id(v:unknown,rx=uuid){if(typeof v!=='string'||!rx.test(v))throw Error('HF105_ID_DENIED');return v;}
function text(v:unknown,min:number,max:number){if(typeof v!=='string'||v!==v.trim()||v.length<min||v.length>max||/[\x00-\x1f\x7f]/.test(v))throw Error('HF105_TEXT_DENIED');return v;}
function sha(v:unknown){if(typeof v!=='string'||!/^[0-9a-f]{64}$/.test(v)||v==='0'.repeat(64))throw Error('HF105_EVIDENCE_DENIED');return v;}
function amount(v:unknown,positive:boolean){if(typeof v!=='string'||v.length>26)throw Error('HF105_QUANTITY_DENIED');const n=parseQuantity(v);if(positive&&n<=0n)throw Error('HF105_QUANTITY_DENIED');return formatQuantity(n);}
export function validateGrnWorkflow(raw:unknown){
 const p={...object(raw)},warehouseId=identifier(p.warehouseId);delete p.warehouseId;
 const action=p.action;
 if(action==='LOOKUP_INVOICE'){exactKeys(p,['action','supplierId','invoiceNumber']);return {warehouseId,payload:{action,supplierId:identifier(p.supplierId),invoiceNumber:invoiceKey(text(p.invoiceNumber,1,96))}};}
 if(action==='READ_GRN'||action==='READ_REQUEST'){const key=action==='READ_GRN'?'grnId':'requestId';exactKeys(p,['action',key]);return {warehouseId,payload:{action,[key]:id(p[key],action==='READ_REQUEST'?request:uuid)}};}
 if(action==='CREATE_GRN'){
  exactKeys(p,['action','requestId','invoiceId','physicalReceiptId','reason','evidenceSha256','lines']);
  if(!Array.isArray(p.lines)||p.lines.length<1||p.lines.length>50)throw Error('HF105_LINE_COUNT_DENIED');
  const lines=p.lines.map(v=>{const l=object(v);exactKeys(l,['invoiceLineId','productVersion','quantity']);return {invoiceLineId:id(l.invoiceLineId),productVersion:identifier(l.productVersion),quantity:amount(l.quantity,true)};});
  if(new Set(lines.map(l=>l.invoiceLineId)).size!==lines.length)throw Error('HF105_DUPLICATE_INVOICE_LINE');
  return {warehouseId,payload:{action,requestId:id(p.requestId,request),invoiceId:id(p.invoiceId),physicalReceiptId:text(p.physicalReceiptId,2,128),reason:text(p.reason,8,500),evidenceSha256:sha(p.evidenceSha256),lines}};
 }
 if(action==='RECORD_QC'){
  exactKeys(p,['action','requestId','grnId','lineNo','observedQuantity','result','evidenceReference','evidenceSha256']);
  if(typeof p.lineNo!=='number'||!Number.isSafeInteger(p.lineNo)||p.lineNo<1||p.lineNo>50||!['PASS','FAIL'].includes(String(p.result)))throw Error('HF105_QC_DENIED');
  return {warehouseId,payload:{action,requestId:id(p.requestId,request),grnId:id(p.grnId),lineNo:p.lineNo,observedQuantity:amount(p.observedQuantity,false),result:p.result as string,evidenceReference:text(p.evidenceReference,2,128),evidenceSha256:sha(p.evidenceSha256)}};
 }
 throw Error('HF105_ACTION_DENIED');
}
export function assertCommittedGrnReadback(payload:Record<string,unknown>,receipt:Record<string,unknown>,again:Record<string,unknown>,doc:Record<string,unknown>){
 const must=(ok:unknown)=>{if(!ok)throw Error('HF105_COMMIT_UNCONFIRMED');};
 must(receipt.state==='REQUEST_RECORDED'&&again.state==='REQUEST_RECORDED'&&receipt.requestId===payload.requestId&&again.requestId===receipt.requestId&&receipt.action===payload.action&&again.action===receipt.action&&typeof receipt.grnId==='string'&&uuid.test(receipt.grnId)&&again.grnId===receipt.grnId&&again.observationId===receipt.observationId);
 for(const r of [receipt,again,doc])must(r.durable===true&&r.stockChanged===false&&r.postingAuthorized===false);
 must(doc.state==='GRN_READ'&&doc.grnId===receipt.grnId&&Array.isArray(doc.lines)&&doc.lines.length<=50);
 const lines=doc.lines as Record<string,unknown>[];
 if(payload.action==='CREATE_GRN'){
  const expected=payload.lines as {invoiceLineId:string;productVersion:string;quantity:string}[];
  must(doc.invoiceId===payload.invoiceId&&doc.physicalReceiptId===payload.physicalReceiptId&&lines.length===expected.length&&receipt.observationId===null);
  expected.forEach((x,i)=>must(lines[i]?.invoiceLineId===x.invoiceLineId&&lines[i]?.productVersion===x.productVersion&&lines[i]?.orderedMicro===String(parseQuantity(x.quantity))));
 }else{
  const line=lines.find(x=>x.lineNo===payload.lineNo),qc=object(line?.qc);
  must(doc.grnId===payload.grnId&&typeof receipt.observationId==='string'&&uuid.test(receipt.observationId)&&qc.observationId===receipt.observationId&&qc.result===payload.result&&qc.observedMicro===String(parseQuantity(String(payload.observedQuantity)))&&qc.evidenceReference===payload.evidenceReference&&qc.evidenceSha256===payload.evidenceSha256);
 }
 return doc;
}
