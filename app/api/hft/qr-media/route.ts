import {qrMediaProfileAdmitted} from '../../../../lib/hft/stores/qr-media-profile.ts';
import {readEmployeeSession,resolveEmployeeSession} from '../../../../lib/hft/live/employee-login-session.ts';
import {qrMediaRequest} from '../../../../lib/hft/stores/qr-media-gateway.ts';
import {prepareQrMediaPayload,completeQrMediaOperation} from '../../../../lib/hft/stores/qr-media-service.ts';
export const runtime='nodejs';export const dynamic='force-dynamic';
const headers={'Cache-Control':'private, no-store, max-age=0','X-Content-Type-Options':'nosniff'};
const fail=(status:number,code:string)=>Response.json({state:'UNAVAILABLE',code},{status,headers});
export async function POST(req:Request){
 if(!qrMediaProfileAdmitted(process.env))return fail(503,'HF102_PROFILE_NOT_ADMITTED');
 let a:ReturnType<typeof readEmployeeSession>;try{a=await resolveEmployeeSession(req,process.env);}catch{return fail(401,'HF102_SESSION_REQUIRED');}
 if(req.headers.get('content-type')?.split(';')[0].trim()!=='application/json')return fail(415,'HF102_JSON_REQUIRED');
 let p:Record<string,unknown>,w:string,hostScope:{hostEntity:string;hostSite:string}|undefined;
 try{
  const reader=req.body?.getReader();if(!reader)return fail(400,'HF102_BODY_REQUIRED');const parts:Uint8Array[]=[];let n=0;
  try{for(;;){const v=await reader.read();if(v.done)break;n+=v.value.length;if(n>1450000){await reader.cancel();return fail(413,'HF102_BODY_TOO_LARGE');}parts.push(v.value);}}finally{reader.releaseLock();}
  const parsed=await prepareQrMediaPayload(JSON.parse(Buffer.concat(parts).toString('utf8')));p=parsed.payload;w=parsed.warehouseId;hostScope=parsed.hostScope;
 }catch{return fail(422,'HF102_INPUT_DENIED');}
 try{
  const result=await completeQrMediaOperation(p,payload=>qrMediaRequest(process.env,a,w,{...payload,...hostScope}));
  if(a.exp<=Date.now()/1000)return fail(401,'HF102_SESSION_REQUIRED');
  return Response.json(result,{headers});
 }catch(err){const e=err as {code?:string;message?:string};if((e.message==='HF102_COMMIT_UNCONFIRMED'||e.message==='HF102_COMMIT_UNCONFIRMED_RECONCILE'))return fail(409,'HF102_COMMIT_UNCONFIRMED_RECONCILE');
  if(e.code==='42501')return fail(e.message?.includes('SESSION_DENIED')?401:403,'HF102_ACCESS_DENIED');
  if(e.code==='23505'||e.code==='40001'||e.message?.includes('REVISION_CONFLICT'))return fail(409,'HF102_CONFLICT_RELOAD_NO_RETRY');
  if(e.message?.includes('UNKNOWN_OR_REVOKED')||e.message?.includes('CANONICAL_IDENTITY_UNAVAILABLE')||e.message?.includes('CAPTURE_UNAVAILABLE')||e.message?.includes('APPROVED_PHOTO_UNAVAILABLE'))return fail(404,'HF102_IDENTITY_UNAVAILABLE');
  return fail(503,'HF102_SOURCE_UNAVAILABLE');
 }
}
export async function GET(){return fail(405,'HF102_POST_REQUIRED');}
