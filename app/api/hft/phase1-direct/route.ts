import {phase1DirectProfileAdmitted} from '../../../../lib/hft/live/employee-login-profile.ts';
import {readEmployeeSession} from '../../../../lib/hft/live/employee-login-session.ts';
import {phase1Direct} from '../../../../lib/hft/live/phase1-direct-backend.ts';
import {parsePhase1Command} from '../../../../lib/hft/live/phase1-direct-contract.ts';
export const runtime='nodejs';
export const dynamic='force-dynamic';
const headers={'Cache-Control':'private, no-store, max-age=0','X-Content-Type-Options':'nosniff'};
const fail=(status:number,code:string)=>Response.json({state:'UNAVAILABLE',code},{status,headers});
export async function POST(req:Request){
 if(!phase1DirectProfileAdmitted(process.env))return fail(503,'HF132_PROFILE_DENIED');
 try{readEmployeeSession(req,process.env);}catch{return fail(401,'HF132_SESSION_REQUIRED');}
 if(req.headers.get('content-type')?.split(';')[0].trim()!=='application/json')return fail(415,'HF132_JSON_REQUIRED');
 let input;
 try{const reader=req.body?.getReader();if(!reader)return fail(400,'HF132_INPUT_DENIED');let n=0;const parts:Uint8Array[]=[];
  try{for(;;){const x=await reader.read();if(x.done)break;n+=x.value.length;if(n>8192){await reader.cancel();return fail(413,'HF132_INPUT_DENIED');}parts.push(x.value);}}finally{reader.releaseLock();}
  input=parsePhase1Command(JSON.parse(Buffer.concat(parts).toString('utf8')));
 }catch(e){return fail(422,e instanceof Error&&e.message==='HF158_CONTACT_DENIED'?'HF158_CONTACT_DENIED':'HF132_INPUT_DENIED');}
 try{return Response.json(await phase1Direct(req,process.env,input),{headers});}
 catch(error){const e=error as {code?:string;message?:string};
  if(e.message==='HF132_COMMIT_UNCONFIRMED_NO_RETRY')return fail(409,'HF132_COMMIT_UNCONFIRMED_NO_RETRY');
  if(e.code==='42501')return fail(403,'HF132_ACCESS_DENIED');
  if(e.message&&['HF168_INVOICE_STATE','HF168_INVOICE_ITEM','HF168_INVOICE_DATE','HF168_INVOICE_DUPLICATE'].includes(e.message))return fail(422,e.message);
  if(e.message==='HF158_SUPPLIER_DUPLICATE'||e.message==='HF158_CONTACT_DENIED')return fail(422,e.message);
   if(e.code==='23505')return fail(409,'HF132_REVISION_OR_DUPLICATE');
  if(e.message?.includes('HF132_HOME_EMPLOYER_SITE_REQUIRED'))return fail(422,'HF132_HOME_EMPLOYER_SITE_REQUIRED');
  if(e.message?.includes('HF132_OPEN_CUSTODY_DENIED'))return fail(422,'HF132_OPEN_CUSTODY_DENIED');
  if(e.message&&['HF138_IDENTITY_KIND_CONFLICT','HF138_LOCATION_PARENT_DENIED','HF138_VERSION_LIMIT','HF138_VERSION_IMMUTABLE','HF141_VERSION_DEPENDENCY_DENIED','HF141_LOCATION_PARENT_DENIED','HF141_LOCATION_HISTORY_DENIED','HF141_LOCATION_CHILDREN_DENIED','HF141_WAREHOUSE_INPUT_DENIED'].includes(e.message))return fail(422,e.message);
  if(e.message?.includes('HF132_INPUT_DENIED'))return fail(422,'HF132_INPUT_DENIED');
  return fail(503,'HF132_SOURCE_UNAVAILABLE');
 }
}
export async function GET(){return fail(405,'HF132_POST_REQUIRED');}
