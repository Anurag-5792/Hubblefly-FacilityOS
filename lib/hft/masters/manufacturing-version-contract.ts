import {createHash} from 'node:crypto';
import {lengthPrefixedUtf8} from '../security/posting-invocation-proof.ts';
import {validateMasterRequest} from './p3-contract.ts';
import {NONEMPLOYEE_DECISION_FIELDS,validateNonEmployeeDecision} from './p3-nonemployee-decision-proofs.ts';
const id=/^[A-Z0-9][A-Z0-9._-]{1,63}$/;
const version=/^[A-Z0-9][A-Z0-9._-]{0,63}$/;
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/;
const sha=(fields:readonly string[])=>createHash('sha256').update(lengthPrefixedUtf8(fields)).digest('hex');
export function manufacturingVersionRecordId(entity:string,item:string,ver:string){return sha(['HFT-R1-P3-ITEM-VERSION-IDENTITY-V1',entity,item,ver]).toUpperCase();}
function object(v:unknown):Record<string,unknown>{if(!v||typeof v!=='object'||Array.isArray(v))throw Error('HF113_INPUT_DENIED');return v as Record<string,unknown>;}
function exact(v:Record<string,unknown>,keys:readonly string[]){if(Object.keys(v).length!==keys.length||keys.some(k=>!Object.hasOwn(v,k)))throw Error('HF113_INPUT_DENIED');}
function str(x:unknown,re:RegExp):string{if(typeof x!=='string'||!re.test(x))throw Error('HF113_INPUT_DENIED');return x;}
export function validateManufacturingRequest(raw:unknown){
 const x=object(raw);exact(x,['action','payload']);const p=object(x.payload);
 if(p.kind!=='ITEM_VERSION')throw Error('HF113_KIND_DENIED');
 if(x.action==='SUBMIT'){
  exact(p,['contractVersion','requestId','kind','operation','legalEntityId','siteId','warehouseId','recordId','expectedVersion','reason','values']);
  const op=p.operation,reason=p.reason;
  if(p.contractVersion!=='HFT-R1-P3-ITEM-VERSION-V3'||!['CREATE','ACTIVATE','DEACTIVATE'].includes(String(op))||
    p.expectedVersion!==(op==='CREATE'?'0':op==='ACTIVATE'?'1':'2')||typeof reason!=='string'||reason!==reason.trim()||reason.length<8||reason.length>300||/[\x00-\x1f\x7f]/.test(reason))throw Error('HF113_INPUT_DENIED');
  const values=object(p.values);exact(values,['itemCode','versionCode']);
  const legalEntityId=str(p.legalEntityId,id),itemCode=str(values.itemCode,id),versionCode=str(values.versionCode,version);
  const recordId=manufacturingVersionRecordId(legalEntityId,itemCode,versionCode);
  if(p.recordId!==recordId)throw Error('HF113_TYPED_VERSION_IDENTITY_DENIED');
  const payload={contractVersion:'HFT-R1-P3-ITEM-VERSION-V3',requestId:str(p.requestId,uuid),kind:'ITEM_VERSION',operation:String(op),legalEntityId,siteId:str(p.siteId,id),warehouseId:str(p.warehouseId,id),recordId,expectedVersion:String(p.expectedVersion),reason,values:{itemCode,versionCode}} as const;
  const digest=sha([payload.contractVersion,payload.requestId,payload.kind,payload.operation,payload.legalEntityId,payload.siteId,payload.warehouseId,payload.recordId,payload.expectedVersion,payload.reason,itemCode,versionCode]);
  return {action:'SUBMIT',payload,digest,protocol:'HFT-R1-P3-MASTER-HMAC-V1'} as const;
 }
 if(x.action==='READ'){
  const q=validateMasterRequest({...p,kind:'ITEM'});
  if(q.intent==='SUBMIT'||!['LIST','GET','REQUESTS','REVIEW_QUEUE'].includes(q.intent)||q.intent==='GET'&&!/^[0-9A-F]{64}$/.test(q.recordId??''))throw Error('HF113_READ_DENIED');
  const payload={...q,kind:'ITEM_VERSION'} as const;
  return {action:'READ',payload,digest:sha(['HFT-R1-P3-MASTER-READ-V1',q.intent,payload.kind,q.legalEntityId,q.siteId,q.warehouseId,q.search,q.recordId||'']),protocol:'HFT-R1-P3-MASTER-READ-HMAC-V1'} as const;
 }
 if(x.action==='DECIDE'){
  const d=validateNonEmployeeDecision({...p,kind:'ITEM'});
  if(!/^[0-9A-F]{64}$/.test(d.recordId)||!['0','1','2'].includes(d.expectedVersion))throw Error('HF113_DECISION_DENIED');
  const payload={...d,kind:'ITEM_VERSION'} as const;
  return {action:'DECIDE',payload,digest:sha(NONEMPLOYEE_DECISION_FIELDS.map(k=>payload[k])),protocol:'HFT-R1-P3-NONEMPLOYEE-DECISION-HMAC-V1'} as const;
 }
 throw Error('HF113_ACTION_DENIED');
}
