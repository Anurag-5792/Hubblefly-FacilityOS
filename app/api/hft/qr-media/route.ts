import {createHash} from 'node:crypto';
import QRCode from 'qrcode';
import {qrMediaProfileAdmitted} from '../../../../lib/hft/stores/qr-media-profile.ts';
import {readEmployeeSession} from '../../../../lib/hft/live/employee-login-session.ts';
import {qrMediaRequest} from '../../../../lib/hft/stores/qr-media-gateway.ts';
import {sanitizeCapture} from '../../../../lib/hft/stores/qr-media-image.ts';
import {object,exactKeys,identifier} from '../../../../lib/hft/roles/role-assignment.ts';
import {QR_KINDS,type QrKind} from '../../../../lib/hft/stores/registered-scan.ts';
export const runtime='nodejs';export const dynamic='force-dynamic';
const headers={'Cache-Control':'private, no-store, max-age=0','X-Content-Type-Options':'nosniff'};
const fail=(status:number,code:string)=>Response.json({state:'UNAVAILABLE',code},{status,headers});
const validSha=(x:unknown)=>typeof x==='string'&&/^[0-9a-f]{64}$/.test(x)&&x!=='0'.repeat(64);
const reason=(x:unknown)=>typeof x==='string'&&x.trim().length>=8&&x.length<=500&&!/[\x00-\x1f\x7f]/.test(x);
const uuid=(x:unknown)=>typeof x==='string'&&/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/.test(x);
export async function POST(req:Request){
 if(!qrMediaProfileAdmitted(process.env))return fail(503,'HF102_PROFILE_NOT_ADMITTED');
 let a:ReturnType<typeof readEmployeeSession>;try{a=readEmployeeSession(req,process.env);}catch{return fail(401,'HF102_SESSION_REQUIRED');}
 if(req.headers.get('content-type')?.split(';')[0].trim()!=='application/json')return fail(415,'HF102_JSON_REQUIRED');
 let p:Record<string,unknown>,w:string;
 try{
  const reader=req.body?.getReader();if(!reader)return fail(400,'HF102_BODY_REQUIRED');const parts:Uint8Array[]=[];let n=0;
  try{for(;;){const v=await reader.read();if(v.done)break;n+=v.value.length;if(n>1450000){await reader.cancel();return fail(413,'HF102_BODY_TOO_LARGE');}parts.push(v.value);}}finally{reader.releaseLock();}
  p=object(JSON.parse(Buffer.concat(parts).toString('utf8')));w=identifier(p.warehouseId);delete p.warehouseId;
  const k=p.action;
  if(k==='ISSUE_LABEL'){
   exactKeys(p,['action','kind','identity','alias','reason','evidenceSha256']);if(!QR_KINDS.includes(p.kind as QrKind)||!reason(p.reason)||!validSha(p.evidenceSha256)||typeof p.alias!=='string'||p.alias.length>128||/[\x00-\x1f\x7f]/.test(p.alias))throw Error('INVALID');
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
 }catch{return fail(422,'HF102_INPUT_DENIED');}
 try{
  const result=await qrMediaRequest(process.env,a,w,p);
  // Committed identity issuance/reprint must resolve again through a fresh
  // scoped transaction before producing the printable QR. No stock authority.
  if(result.state==='LABEL_ISSUED'||result.state==='LABEL_REPRINTED'){
   const code=result.code;
   try{const reread=await qrMediaRequest(process.env,a,w,{action:'RESOLVE',code});
    if(reread.code!==code||reread.kind!==result.kind||JSON.stringify(reread.fields)!==JSON.stringify(result.fields)||reread.state!=='LABEL_RESOLVED'||typeof code!=='string'||!/^HFTQ2-[0-9a-f-]{36}$/.test(code))throw Error('READBACK');
    result.qrDataUrl=await QRCode.toDataURL(code,{errorCorrectionLevel:'M',width:320,margin:4});
   }catch{return fail(409,'HF102_COMMIT_UNCONFIRMED_RECONCILE');}
  }
  if(result.state==='PENDING_CAPTURE_SAVED'||result.state==='PRIMARY_PUBLISHED'){
   try{const pending=result.state==='PENDING_CAPTURE_SAVED',id=pending?result.captureId:result.mediaId;
    const reread=await qrMediaRequest(process.env,a,w,{action:pending?'PHOTO_READ':'PHOTO_APPROVED',itemCode:p.itemCode,productVersion:p.productVersion,[pending?'captureId':'mediaId']:id});
    if(reread.sha256!==result.sha256||reread[pending?'captureId':'mediaId']!==id||typeof reread.imageBase64!=='string'||createHash('sha256').update(Buffer.from(reread.imageBase64,'base64')).digest('hex')!==result.sha256)throw Error('READBACK');
   }catch{return fail(409,'HF102_COMMIT_UNCONFIRMED_RECONCILE');}
  }
  if(a.exp<=Date.now()/1000)return fail(401,'HF102_SESSION_REQUIRED');
  return Response.json(result,{headers});
 }catch(err){const e=err as {code?:string;message?:string};if(e.message==='HF102_COMMIT_UNCONFIRMED')return fail(409,'HF102_COMMIT_UNCONFIRMED_RECONCILE');
  if(e.code==='42501')return fail(e.message?.includes('SESSION_DENIED')?401:403,'HF102_ACCESS_DENIED');
  if(e.code==='23505'||e.code==='40001'||e.message?.includes('REVISION_CONFLICT'))return fail(409,'HF102_CONFLICT_RELOAD_NO_RETRY');
  if(e.message?.includes('UNKNOWN_OR_REVOKED')||e.message?.includes('CANONICAL_IDENTITY_UNAVAILABLE')||e.message?.includes('CAPTURE_UNAVAILABLE')||e.message?.includes('APPROVED_PHOTO_UNAVAILABLE'))return fail(404,'HF102_IDENTITY_UNAVAILABLE');
  return fail(503,'HF102_SOURCE_UNAVAILABLE');
 }
}
export async function GET(){return fail(405,'HF102_POST_REQUIRED');}
