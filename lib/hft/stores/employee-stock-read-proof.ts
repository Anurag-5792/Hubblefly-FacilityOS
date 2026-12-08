import {createHash,createHmac,randomBytes} from 'node:crypto';
import {readEmployeeSession} from '../live/employee-login-session.ts';
import {stockReadProfileAdmitted} from '../live/employee-login-profile.ts';
import {storesReadFields,validateStoresQuery} from './p0-readback.ts';
import {lengthPrefixedUtf8} from '../security/posting-invocation-proof.ts';
type Env=Readonly<Record<string,string|undefined>>;
const actorFields=['legalEntityId','siteId','employeeId','subject','personId','loginVersion','employeeVersion','sessionId','expiresAt'] as const;
const fields=['proofVersion','actorSubject','sessionId','payloadSha256','issuedAt','expiresAt','nonce','keyVersion'] as const;
export function prepareEmployeeStockRead(req:Request,e:Env,raw:unknown){
 if(!stockReadProfileAdmitted(e))throw Error('HF120_PROFILE_DENIED');
 const a=readEmployeeSession(req,e),payload=validateStoresQuery(raw);
 if(a.legalEntityId!==payload.legalEntityId||a.siteId!==payload.siteId||payload.cursor!=='')throw Error('HF120_SCOPE_DENIED');
 const encoded=e.HFT_P0_STORES_KEY_BASE64??'',key=Buffer.from(encoded,'base64'),version=e.HFT_P0_STORES_KEY_VERSION??'';
 try{
  if(!/^[A-Za-z0-9+/]+={0,2}$/.test(encoded)||key.length<32||key.length>128||key.toString('base64')!==encoded||!/^[1-9][0-9]{0,8}$/.test(version))throw Error('HF120_SIGNER_DENIED');
  const now=Math.floor(Date.now()/1000);if(a.exp<=now)throw Error('HF120_SESSION_EXPIRED');
  const actor={legalEntityId:a.legalEntityId,siteId:a.siteId,employeeId:a.employeeId,subject:a.subject,personId:a.personId,loginVersion:String(a.loginVersion),employeeVersion:String(a.employeeVersion),sessionId:a.jti,expiresAt:String(a.exp)};
  const core={proofVersion:'HFT-R1-P0-STORES-READ-HMAC-V1',actorSubject:a.subject,sessionId:'HF120-STORES-'+a.jti,payloadSha256:createHash('sha256').update(lengthPrefixedUtf8(storesReadFields(payload))).digest('hex'),issuedAt:String(now),expiresAt:String(Math.min(now+35,a.exp)),nonce:randomBytes(24).toString('hex'),keyVersion:version};
  const ordered=fields.map(k=>core[k]),proof={...core,macSha256:createHmac('sha256',key).update(lengthPrefixedUtf8(ordered)).digest('hex')};
  const mac=createHmac('sha256',key).update(lengthPrefixedUtf8(['HFT-R1-HF120-EMPLOYEE-STOCK-READ-V1',...actorFields.map(k=>actor[k]),...ordered,proof.macSha256])).digest('hex');
  return {payload,actor,proof,mac,expiresAt:a.exp};
 }finally{key.fill(0);}
}
