import {createHash,createHmac,randomBytes} from 'node:crypto';
import {readEmployeeSession} from './employee-login-session.ts';
import {employeeP3ProfileAdmitted,governedMastersProfileAdmitted,manufacturingVersionsProfileAdmitted} from './employee-login-profile.ts';
import {validateManufacturingRequest} from '../masters/manufacturing-version-contract.ts';
import {validateNonEmployeeDecision,nonEmployeeDecisionDigest} from '../masters/p3-nonemployee-decision-proofs.ts';
import {validateMasterChange,validateMasterRequest,masterPayloadSha256,type MasterScope} from '../masters/p3-contract.ts';
import {validateEmployeeDecision,employeeDecisionDigest,masterReadDigest} from '../masters/p3-employee-proofs.ts';
import {lengthPrefixedUtf8} from '../security/posting-invocation-proof.ts';
type Env=Readonly<Record<string,string|undefined>>;
export type EmployeeP3Action='SUBMIT'|'DECIDE'|'READ'|'BIND';
const fields=['legalEntityId','siteId','employeeId','subject','personId','loginVersion','employeeVersion','sessionId','expiresAt'] as const;
const proofFields=['proofVersion','actorSubject','sessionId','payloadSha256','issuedAt','expiresAt','nonce','keyVersion'] as const;
const bindFields=['requestId','kind','legalEntityId','siteId','warehouseId','recordId','expectedVersion','reason'] as const;
const id=/^[A-Z0-9][A-Z0-9._-]{1,63}$/;
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/;
function object(x:unknown):Record<string,unknown>{if(!x||typeof x!=='object'||Array.isArray(x))throw Error('HF111_INPUT_DENIED');return x as Record<string,unknown>;}
function exact(x:Record<string,unknown>,keys:readonly string[]){if(Object.keys(x).length!==keys.length||keys.some(k=>!Object.hasOwn(x,k)))throw Error('HF111_INPUT_DENIED');}
function binding(x:unknown){
 const p=object(x);exact(p,bindFields);
 if(bindFields.some(k=>typeof p[k]!=='string')||p.kind!=='EMPLOYEE'||!uuid.test(String(p.requestId))||
  ['legalEntityId','siteId','warehouseId','recordId'].some(k=>!id.test(String(p[k])))||
  !/^[1-9][0-9]{0,14}$/.test(String(p.expectedVersion))||String(p.reason).length<8||String(p.reason).length>300||
  String(p.reason)!==String(p.reason).trim()||/[\x00-\x1f\x7f]/.test(String(p.reason)))throw Error('HF111_INPUT_DENIED');
 return p as Record<typeof bindFields[number],string>;
}
export function validateEmployeeP3Request(raw:unknown,nonEmployee=false,manufacturing=false){
 const kinds=nonEmployee?['ITEM','SUPPLIER']:['EMPLOYEE'];
 const x=object(raw);exact(x,['action','payload']);const action=x.action;
 if(nonEmployee&&manufacturing&&object(x.payload).kind==='ITEM_VERSION')return validateManufacturingRequest(raw);
 if(action==='SUBMIT'){
  const p=validateMasterChange(x.payload);
  if(!kinds.includes(p.kind)||!['CREATE','EDIT','ACTIVATE'].includes(p.operation)||(p.kind==='ITEM'&&(p.operation==='ACTIVATE'||p.contractVersion!=='HFT-R1-P3-ITEM-DESCRIPTION-V2')))throw Error('HF111_EMPLOYEE_ACTION_DENIED');
  return {action,payload:p,digest:masterPayloadSha256(p),protocol:'HFT-R1-P3-MASTER-HMAC-V1'} as const;
 }
 if(action==='DECIDE'&&nonEmployee){const p=validateNonEmployeeDecision(x.payload);
  if(!kinds.includes(p.kind))throw Error('HF112_KIND_DENIED');
  return {action,payload:p,digest:nonEmployeeDecisionDigest(p),protocol:'HFT-R1-P3-NONEMPLOYEE-DECISION-HMAC-V1'} as const;}
 if(action==='DECIDE'){const p=validateEmployeeDecision(x.payload);return {action,payload:p,digest:employeeDecisionDigest(p),protocol:'HFT-R1-P3-EMPLOYEE-DECISION-HMAC-V1'} as const;}
 if(action==='READ'){
  const p=validateMasterRequest(x.payload);
  if(p.intent==='SUBMIT'||!kinds.includes(p.kind)||!['LIST','GET','REQUESTS','REVIEW_QUEUE'].includes(p.intent))throw Error('HF111_EMPLOYEE_ACTION_DENIED');
  return {action,payload:p,digest:masterReadDigest(p),protocol:'HFT-R1-P3-MASTER-READ-HMAC-V1'} as const;
 }
 if(action==='BIND'&&!nonEmployee){const p=binding(x.payload);return {action,payload:p,digest:createHash('sha256').update(lengthPrefixedUtf8(['HFT-R1-P3-EMPLOYEE-BIND-V1',...bindFields.map(k=>p[k])])).digest('hex'),protocol:'HFT-R1-P3-EMPLOYEE-BIND-HMAC-V1'} as const;}
 throw Error('HF111_EMPLOYEE_ACTION_DENIED');
}
/** Actual signed HF101 cookie only. Never constructs a generic/stock operator. */
export function prepareEmployeeP3Call(req:Request,e:Env,raw:unknown,nonEmployee=false){
 if(!employeeP3ProfileAdmitted(e)||(nonEmployee&&!governedMastersProfileAdmitted(e)))throw Error('HF111_PROFILE_DENIED');
 const a=readEmployeeSession(req,e),v=validateEmployeeP3Request(raw,nonEmployee,manufacturingVersionsProfileAdmitted(e)),scope:MasterScope=v.payload;
 if(a.legalEntityId!==scope.legalEntityId||a.siteId!==scope.siteId||
    (!nonEmployee&&v.action!=='READ'&&'recordId' in v.payload&&v.payload.recordId===a.employeeId))throw Error('HF111_SCOPE_OR_SELF_CHANGE_DENIED');
 const prefix=v.action==='DECIDE'?'HFT_P3_DECISION_SIGNING':'HFT_P3_SIGNING';
 const encoded=e[prefix+'_KEY_BASE64']??'',key=Buffer.from(encoded,'base64'),version=e[prefix+'_KEY_VERSION']??'';
 try{
  if(!/^[A-Za-z0-9+/]+={0,2}$/.test(encoded)||encoded.length>512||key.length<32||key.toString('base64')!==encoded||!/^[1-9][0-9]{0,8}$/.test(version))throw Error('HF111_SIGNER_DENIED');
  const now=Math.floor(Date.now()/1000);
  if(a.exp<=now)throw Error('HF111_SESSION_EXPIRED');
  const actor={legalEntityId:a.legalEntityId,siteId:a.siteId,employeeId:a.employeeId,subject:a.subject,personId:a.personId,loginVersion:String(a.loginVersion),employeeVersion:String(a.employeeVersion),sessionId:a.jti,expiresAt:String(a.exp)};
  const core={proofVersion:v.protocol,actorSubject:a.subject,sessionId:'HF111-P3-'+a.jti,payloadSha256:v.digest,issuedAt:String(now),expiresAt:String(Math.min(now+35,a.exp)),nonce:randomBytes(24).toString('hex'),keyVersion:version};
  const values=proofFields.map(k=>core[k]),proof={...core,macSha256:createHmac('sha256',key).update(lengthPrefixedUtf8(values)).digest('hex')};
  const bridgeMac=createHmac('sha256',key).update(lengthPrefixedUtf8(['HFT-R1-HF111-EMPLOYEE-P3-SESSION-V1',v.action,...fields.map(k=>actor[k]),...values,proof.macSha256])).digest('hex');
  return {action:v.action,payload:v.payload,actor,proof,bridgeMac,expiresAt:a.exp} as const;
 }finally{key.fill(0);}
}
