import {governedMastersProfileAdmitted,manufacturingVersionsProfileAdmitted} from '../../../../lib/hft/live/employee-login-profile.ts';
import {resolveEmployeeSession} from '../../../../lib/hft/live/employee-login-session.ts';
import {validateEmployeeP3Request} from '../../../../lib/hft/live/employee-p3-proof.ts';
import {employeeMasterRequest} from '../../../../lib/hft/live/employee-p3-backend.ts';
export const runtime='nodejs';
export const dynamic='force-dynamic';
const headers={'Cache-Control':'private, no-store, max-age=0','X-Content-Type-Options':'nosniff'};
const fail=(status:number,code:string)=>Response.json({state:'UNAVAILABLE',code},{status,headers});
export async function GET(){return fail(405,'HF111_POST_REQUIRED');}
export async function POST(req:Request){
 if(!governedMastersProfileAdmitted(process.env))return fail(503,'HF111_PROFILE_DENIED');
 try{await resolveEmployeeSession(req,process.env);}catch{return fail(401,'HF101_SESSION_REQUIRED');}
 if(req.headers.get('content-type')?.split(';')[0].trim()!=='application/json')return fail(415,'HF111_JSON_REQUIRED');
 let raw:unknown;
 try{const reader=req.body?.getReader();if(!reader)return fail(400,'HF111_BODY_REQUIRED');const chunks:Uint8Array[]=[];let n=0;
  try{for(;;){const part=await reader.read();if(part.done)break;n+=part.value.length;if(n>8192){await reader.cancel();return fail(413,'HF111_BODY_TOO_LARGE');}chunks.push(part.value);}}finally{reader.releaseLock();}
  raw=JSON.parse(Buffer.concat(chunks).toString('utf8'));validateEmployeeP3Request(raw,true,manufacturingVersionsProfileAdmitted(process.env));
 }catch{return fail(422,'HF111_INPUT_DENIED');}
 try{return Response.json(await employeeMasterRequest(req,process.env,raw,true),{headers});}
 catch(err){const e=err as {code?:string;message?:string};
  if(e.message==='HF111_COMMIT_UNCONFIRMED')return Response.json({state:'UNCONFIRMED',code:'HF111_COMMIT_UNCONFIRMED'},{status:409,headers});
  if(e.message==='HF101_EMPLOYEE_SESSION_DENIED'||e.message==='HF111_SESSION_EXPIRED')return fail(401,'HF101_SESSION_REQUIRED');
  if(e.code==='42501'||e.message==='HF111_SCOPE_OR_SELF_CHANGE_DENIED')return fail(403,'HF111_ACCESS_DENIED');
  if(e.message?.includes('HF111_TARGET_PERSON_EVIDENCE_REQUIRED'))return fail(409,'HF111_TARGET_PERSON_EVIDENCE_REQUIRED');
  if((e.message?.includes('INDEPENDENT_PERSON_REQUIRED')||e.message?.includes('INDEPENDENT_HUMAN_REVIEW_REQUIRED')))return fail(409,'HF111_INDEPENDENT_REVIEW_REQUIRED');
  if(e.message==='HF112_ITEM_DESCRIPTION_ONLY'||e.message==='HF112_MASTER_ACTION_DENIED')return fail(409,e.message);
  if(e.message?.startsWith('HF113_')&&['HF113_APPROVED_PRIMARY_REQUIRED','HF113_CANONICAL_ITEM_REQUIRED','HF113_EXISTING_VERSION_HISTORY_REQUIRED','HF113_VERSION_OPERATIONAL_HISTORY_HOLD','HF113_VERSION_ACTION_DENIED'].includes(e.message))return fail(409,e.message);
  if(e.message?.includes('PROTECTED_STOCK_HISTORY'))return fail(409,'HF112_PROTECTED_HISTORY');
  if(e.message?.includes('REVISION')||e.message?.includes('CONFLICT')||e.message?.includes('ALREADY_EXISTS')||e.message?.includes('DUPLICATE'))return fail(409,'HF111_REVISION_OR_STATE_CONFLICT');
  return fail(503,'HF111_SOURCE_UNAVAILABLE');
 }
}
