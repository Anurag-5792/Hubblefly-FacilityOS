/** Shared validated request and committed-result readback, no identity or SQL authority here. */
import {createHash} from 'node:crypto';
import QRCode from 'qrcode';
import {sanitizeCapture} from './qr-media-image.ts';
import {object,exactKeys,identifier} from '../roles/role-assignment.ts';
import {QR_KINDS,type QrKind} from './registered-scan.ts';
const validSha=(x:unknown)=>typeof x==='string'&&/^[0-9a-f]{64}$/.test(x)&&x!=='0'.repeat(64);
const reason=(x:unknown)=>typeof x==='string'&&x.trim().length>=8&&x.length<=500&&!/[\x00-\x1f\x7f]/.test(x);
const uuid=(x:unknown)=>typeof x==='string'&&/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/.test(x);

export async function prepareQrMediaPayload(raw:unknown){
  let p={...object(raw)};const w=identifier(p.warehouseId);delete p.warehouseId;
  let hostScope:{hostEntity:string;hostSite:string}|undefined;
  if(Object.hasOwn(p,'hostEntity')||Object.hasOwn(p,'hostSite')){hostScope={hostEntity:identifier(p.hostEntity),hostSite:identifier(p.hostSite)};delete p.hostEntity;delete p.hostSite;}
  const k=p.action;
  if(k==='ISSUE_LABEL'){
   const attested=Object.hasOwn(p,'confirmIdentity');
   exactKeys(p,['action','kind','identity','alias','reason',attested?'confirmIdentity':'evidenceSha256']);
   if(attested){if(p.confirmIdentity!==true)throw Error('INVALID');delete p.confirmIdentity;
    // Evidence of the explicit request attestation, not a physical count or independent approval.
    p.evidenceSha256=createHash('sha256').update(JSON.stringify({purpose:'QR_IDENTITY_ATTESTATION_V1',warehouseId:w,hostScope:hostScope??null,kind:p.kind,identity:p.identity,alias:p.alias,reason:p.reason})).digest('hex');
   }if(!QR_KINDS.includes(p.kind as QrKind)||!reason(p.reason)||!validSha(p.evidenceSha256)||typeof p.alias!=='string'||p.alias.length>128||/[\x00-\x1f\x7f]/.test(p.alias))throw Error('INVALID');
   const v=object(p.identity);const kind=p.kind;
   exactKeys(v,kind==='ITEM'?['itemCode','productVersion']:kind==='BATCH'?['itemCode','productVersion','batchNo']:kind==='SERIAL'?['itemCode','productVersion','serialNo']:['id']);Object.values(v).forEach(identifier);
  }else if(k==='RESOLVE'||k==='REPRINT'||k==='REVOKE'){
   exactKeys(p,k==='RESOLVE'?['action','code']:['action','code','reason']);if(typeof p.code!=='string'||p.code.length<1||p.code.length>128||p.code!==p.code.trim()||/[\x00-\x1f\x7f]/.test(p.code)||k!=='RESOLVE'&&!reason(p.reason))throw Error('INVALID');
  }else if(k==='CAPTURE'){
   exactKeys(p,['action','itemCode','productVersion','photoRole','expectedPreviousId','imageBase64','rightsEvidenceSha256']);identifier(p.itemCode);identifier(p.productVersion);
   if(!['PRIMARY','FRONT','SIDE','BACK','LABEL','DETAIL'].includes(String(p.photoRole))||p.expectedPreviousId!==''&&!uuid(p.expectedPreviousId)||!validSha(p.rightsEvidenceSha256))throw Error('INVALID');
   p={...p,...await sanitizeCapture(p.imageBase64)};
  }else if(k==='PUBLISH_PRIMARY'){
   exactKeys(p,['action','itemCode','productVersion','captureId','expectedPrimaryId','approvalEvidenceSha256','reason','confirm']);identifier(p.itemCode);identifier(p.productVersion);
   if(!uuid(p.captureId)||p.expectedPrimaryId!==''&&!uuid(p.expectedPrimaryId)||!validSha(p.approvalEvidenceSha256)||!reason(p.reason)||p.confirm!==true)throw Error('INVALID');
  }else if(k==='PHOTO_CENSUS'){exactKeys(p,['action','itemCode']);identifier(p.itemCode);}
  else if(k==='PHOTO_READ'||k==='PHOTO_APPROVED'){exactKeys(p,['action','itemCode','productVersion',k==='PHOTO_READ'?'captureId':'mediaId']);identifier(p.itemCode);identifier(p.productVersion);if(!uuid(p[k==='PHOTO_READ'?'captureId':'mediaId']))throw Error('INVALID');}
  else throw Error('INVALID');
 return {warehouseId:w,payload:p,hostScope};
}
export async function completeQrMediaOperation(p:Record<string,unknown>,call:(p:Record<string,unknown>)=>Promise<Record<string,unknown>>){
  const result=await call(p);
  // Committed identity issuance/reprint must resolve again through a fresh
  // scoped transaction before producing the printable QR. No stock authority.
  if(result.state==='LABEL_ISSUED'||result.state==='LABEL_REPRINTED'){
   const code=result.code;
   try{const reread=await call({action:'RESOLVE',code});
    if(reread.code!==code||reread.kind!==result.kind||JSON.stringify(reread.fields)!==JSON.stringify(result.fields)||reread.state!=='LABEL_RESOLVED'||typeof code!=='string'||!/^HFTQ2-[0-9a-f-]{36}$/.test(code))throw Error('READBACK');
    result.qrDataUrl=await QRCode.toDataURL(code,{errorCorrectionLevel:'M',width:320,margin:4});
   }catch{throw Error('HF102_COMMIT_UNCONFIRMED_RECONCILE');}
  }
  if(result.state==='PENDING_CAPTURE_SAVED'||result.state==='PRIMARY_PUBLISHED'){
   try{const pending=result.state==='PENDING_CAPTURE_SAVED',id=pending?result.captureId:result.mediaId;
    const reread=await call({action:pending?'PHOTO_READ':'PHOTO_APPROVED',itemCode:p.itemCode,productVersion:p.productVersion,[pending?'captureId':'mediaId']:id});
    if(reread.sha256!==result.sha256||reread[pending?'captureId':'mediaId']!==id||typeof reread.imageBase64!=='string'||createHash('sha256').update(Buffer.from(reread.imageBase64,'base64')).digest('hex')!==result.sha256)throw Error('READBACK');
   }catch{throw Error('HF102_COMMIT_UNCONFIRMED_RECONCILE');}
  }
 return result;
}
