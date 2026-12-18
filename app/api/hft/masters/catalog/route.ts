import {masterReadProfileAdmitted} from '../../../../../lib/hft/live/employee-login-profile.ts';
import {readEmployeeSession,resolveEmployeeSession} from '../../../../../lib/hft/live/employee-login-session.ts';
import {readCanonicalMasters} from '../../../../../lib/hft/live/employee-login-backend.ts';
import {validateMasterRead} from '../../../../../lib/hft/live/master-read-contract.ts';
export const runtime='nodejs';
export const dynamic='force-dynamic';
const headers={'Cache-Control':'private, no-store, max-age=0','X-Content-Type-Options':'nosniff'};
const fail=(status:number,code:string)=>Response.json({state:'UNAVAILABLE',code},{status,headers});
export async function GET(){return fail(405,'HF110_POST_REQUIRED');}
export async function POST(req:Request){
 if(!masterReadProfileAdmitted(process.env))return fail(503,'HF110_READ_PROFILE_DENIED');
 let session:ReturnType<typeof readEmployeeSession>;
 try{session=await resolveEmployeeSession(req,process.env);}catch{return fail(401,'HF101_SESSION_REQUIRED');}
 if(req.headers.get('content-type')?.split(';')[0].trim()!=='application/json')return fail(415,'HF110_JSON_REQUIRED');
 let q:ReturnType<typeof validateMasterRead>;
 try{
  const reader=req.body?.getReader();if(!reader)return fail(400,'HF110_BODY_REQUIRED');
  const chunks:Uint8Array[]=[];let n=0;
  try{for(;;){const part=await reader.read();if(part.done)break;n+=part.value.length;if(n>4096){await reader.cancel();return fail(413,'HF110_BODY_TOO_LARGE');}chunks.push(part.value);}}finally{reader.releaseLock();}
  q=validateMasterRead(JSON.parse(Buffer.concat(chunks).toString('utf8')));
 }catch{return fail(422,'HF110_INPUT_INVALID');}
 try{
  const result=await readCanonicalMasters(process.env,session,q);
  if(session.exp<=Date.now()/1000)return fail(401,'HF101_SESSION_REQUIRED');
  return Response.json({state:'READ_VERIFIED',...result},{headers});
 }catch(err){
  const e=err as {code?:string;message?:string};
  if(e.code==='42501')return fail(e.message==='HF101_EMPLOYEE_SESSION_DENIED'?401:403,'HF110_READ_ACCESS_DENIED');
  if(e.code==='22023')return fail(422,'HF110_INPUT_INVALID');
  return fail(503,'HF110_SOURCE_UNAVAILABLE');
 }
}
