import {literalUom} from '../domain/uom.ts';
import {parseQuantity,formatQuantity} from '../domain/quantity.ts';
import {invoiceKey} from '../domain/grn.ts';
import {object,exactKeys,identifier} from '../roles/role-assignment.ts';
export const receivingWrites=['SUBMIT_INVOICE','VERIFY_INVOICE','INSPECT_FRAGMENT','REINSPECT_FRAGMENT','AUTHORIZE_REINSPECTION','CHECK_FRAGMENT','RELEASE_FRAGMENT'] as const;
export const receivingActions=[...receivingWrites,'LOOKUP_SUPPLIER','READ_INVOICE_ADMISSION','READ_FRAGMENTS','READ_RECEIVING_REQUEST'] as const;
const uid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const rid=/^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/;
const trace=/^[A-Z0-9][A-Z0-9._:-]{1,63}$/;
function value(v:unknown,rx:RegExp){if(typeof v!=='string'||!rx.test(v))throw Error('HF106_INPUT_DENIED');return v;}
function text(v:unknown,min:number,max:number){if(typeof v!=='string'||v!==v.trim()||v.length<min||v.length>max||/[\x00-\x1f\x7f]/.test(v))throw Error('HF106_INPUT_DENIED');return v;}
function amount(v:unknown){if(typeof v!=='string'||v.length>26)throw Error('HF106_QUANTITY_DENIED');const n=parseQuantity(v);if(n<=0n)throw Error('HF106_QUANTITY_DENIED');return formatQuantity(n);}
export function validateReceiving(raw:unknown):{warehouseId:string;payload:Record<string,unknown>}{
 const p={...object(raw)},warehouseId=identifier(p.warehouseId);delete p.warehouseId;const action=String(p.action);
 if(!receivingActions.some(a=>a===action))throw Error('HF106_ACTION_DENIED');
 if(action==='LOOKUP_SUPPLIER'||action==='READ_INVOICE_ADMISSION'||action==='READ_FRAGMENTS'||action==='READ_RECEIVING_REQUEST'){
  const key=action==='LOOKUP_SUPPLIER'?'supplierId':action==='READ_INVOICE_ADMISSION'?'invoiceId':action==='READ_FRAGMENTS'?'grnId':'requestId';
  exactKeys(p,['action',key]);return {warehouseId,payload:{action,[key]:key==='supplierId'?identifier(p[key]):value(p[key],key==='requestId'?rid:uid)}};
 }
 const base={action,requestId:value(p.requestId,rid),reason:text(p.reason,8,500),evidenceSha256:value(p.evidenceSha256,/^[a-f0-9]{64}$/)};
 if(base.evidenceSha256==='0'.repeat(64))throw Error('HF106_EVIDENCE_REQUIRED');
 const keys=['action','requestId','reason','evidenceSha256'];
 if(action==='SUBMIT_INVOICE'){
  exactKeys(p,[...keys,'supplierId','invoiceNumber','invoiceDate','lines']);
  if(!Array.isArray(p.lines)||p.lines.length<1||p.lines.length>50)throw Error('HF106_LINE_COUNT');
  const date=value(p.invoiceDate,/^\d{4}-\d{2}-\d{2}$/);if(!Number.isFinite(Date.parse(date))||new Date(date).toISOString().slice(0,10)!==date||date>new Date().toISOString().slice(0,10))throw Error('HF106_DATE_DENIED');
  return {warehouseId,payload:{...base,supplierId:identifier(p.supplierId),invoiceNumber:invoiceKey(text(p.invoiceNumber,1,96)),invoiceDate:date,lines:p.lines.map(row=>{const l=object(row);exactKeys(l,['itemCode','productVersion','uom','quantity']);return {itemCode:identifier(l.itemCode),productVersion:identifier(l.productVersion),uom:literalUom(l.uom,'HF106_UOM_DENIED'),quantity:amount(l.quantity)};})}};
 }
 if(action==='VERIFY_INVOICE'){
  exactKeys(p,[...keys,'invoiceId','confirm']);if(p.confirm!==true)throw Error('HF106_CONFIRM_REQUIRED');return {warehouseId,payload:{...base,invoiceId:value(p.invoiceId,uid),confirm:true}};
 }
 if(action==='INSPECT_FRAGMENT'){
  exactKeys(p,[...keys,'grnId','lineNo','fragmentKey','quantity','batchNo','serialNo','result','evidenceReference']);
  if(typeof p.lineNo!=='number'||!Number.isSafeInteger(p.lineNo)||p.lineNo<1||p.lineNo>50||!['PASS','FAIL'].includes(String(p.result)))throw Error('HF106_FRAGMENT_INPUT_DENIED');
  return {warehouseId,payload:{...base,grnId:value(p.grnId,uid),lineNo:p.lineNo,fragmentKey:value(p.fragmentKey,trace),quantity:amount(p.quantity),batchNo:p.batchNo===''?'':value(p.batchNo,trace),serialNo:p.serialNo===''?'':value(p.serialNo,trace),result:p.result,evidenceReference:value(p.evidenceReference,trace)}};
 }
 const fragment={fragmentId:value(p.fragmentId,uid),expectedInspectionId:value(p.expectedInspectionId,uid)};
 if(action==='REINSPECT_FRAGMENT'){
  exactKeys(p,[...keys,'fragmentId','expectedInspectionId','result','evidenceReference']);if(!['PASS','FAIL'].includes(String(p.result)))throw Error('HF106_INPUT_DENIED');
  return {warehouseId,payload:{...base,...fragment,result:p.result,evidenceReference:value(p.evidenceReference,trace)}};
 }
 exactKeys(p,[...keys,'fragmentId','expectedInspectionId','confirm']);if(p.confirm!==true)throw Error('HF106_CONFIRM_REQUIRED');
 return {warehouseId,payload:{...base,...fragment,confirm:true}};
}
export function assertReceivingReadback(p:Record<string,unknown>,first:Record<string,unknown>,second:Record<string,unknown>,current:Record<string,unknown>){
 if(first.state!=='RECEIVING_REQUEST_RECORDED'||first.requestId!==p.requestId||first.action!==p.action||JSON.stringify(first)!==JSON.stringify(second)||[first,second,current].some(x=>x.durable!==true||x.stockChanged!==false||x.postingAuthorized!==false))throw Error('HF106_COMMIT_UNCONFIRMED');
 if(p.action==='SUBMIT_INVOICE'||p.action==='VERIFY_INVOICE'){
  if(current.state!=='INVOICE_ADMISSION_READ'||current.invoiceId!==first.invoiceId||current.invoiceStatus!==first.invoiceStatus||p.action==='VERIFY_INVOICE'&&current.verified!==true)throw Error('HF106_COMMIT_UNCONFIRMED');
 }else{
  if(current.state!=='FRAGMENTS_READ'||current.grnId!==first.grnId||!Array.isArray(current.fragments))throw Error('HF106_COMMIT_UNCONFIRMED');
  const f=current.fragments.map(object).find(x=>x.fragmentId===first.fragmentId);
  if(!f||f.inspectionId!==first.inspectionId||f.revision!==first.revision||f.result!==first.result||p.action==='CHECK_FRAGMENT'&&f.checked!==true||p.action==='RELEASE_FRAGMENT'&&f.released!==true||p.action==='AUTHORIZE_REINSPECTION'&&f.reinspectionAuthorized!==true)throw Error('HF106_COMMIT_UNCONFIRMED');
 }
 return current;
}
