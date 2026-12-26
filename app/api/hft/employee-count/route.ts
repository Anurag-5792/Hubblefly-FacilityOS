import {employeeCountProfileAdmitted} from '../../../../lib/hft/live/employee-login-profile.ts';
import {resolveEmployeeSession} from '../../../../lib/hft/live/employee-login-session.ts';
import {employeeCount} from '../../../../lib/hft/stores/employee-count-backend.ts';
import {validateP0Operation} from '../../../../lib/hft/stores/p0-operations.ts';
export const runtime='nodejs';export const dynamic='force-dynamic';
const headers={'Cache-Control':'private, no-store, max-age=0','X-Content-Type-Options':'nosniff'};
const fail=(status:number,code:string)=>Response.json({state:'UNAVAILABLE',code,durable:false,stockChanged:false},{status,headers});
export async function GET(){return fail(405,'HF121_POST_REQUIRED');}
export async function POST(req:Request){
 if(!employeeCountProfileAdmitted(process.env))return fail(503,'HF121_PROFILE_NOT_ADMITTED');
 try{await resolveEmployeeSession(req,process.env);}catch{return fail(401,'HF121_SESSION_REQUIRED');}
 if(req.headers.get('content-type')?.split(';')[0].trim()!=='application/json')return fail(415,'HF121_JSON_REQUIRED');
 let p;try{const r=req.body?.getReader();if(!r)return fail(400,'HF121_BODY_REQUIRED');const chunks:Uint8Array[]=[];let n=0;try{for(;;){const x=await r.read();if(x.done)break;n+=x.value.length;if(n>4096){await r.cancel();return fail(413,'HF121_BODY_TOO_LARGE');}chunks.push(x.value);}}finally{r.releaseLock();}p=validateP0Operation(JSON.parse(Buffer.concat(chunks).toString('utf8')));if(p.kind!=='COUNT')throw Error('HF121_COUNT_ONLY_DENIED');}catch{return fail(422,'HF121_INPUT_DENIED');}
 try{return Response.json(await employeeCount(req,process.env,p),{headers});}catch(err){const x=err as {code?:string;message?:string};if(x.message==='HF121_COMMIT_UNCONFIRMED_NO_RETRY')return Response.json({state:'UNCONFIRMED',code:'HF121_COMMIT_UNCONFIRMED_NO_RETRY',stockChanged:false,automaticRetryAllowed:false},{status:409,headers});if(x.code==='42501'||x.message?.includes('SCOPE_DENIED'))return fail(x.message?.includes('SESSION_DENIED')?401:403,'HF121_ACCESS_DENIED');return fail(503,'HF121_AUTHORITATIVE_SOURCE_UNAVAILABLE');}
}
