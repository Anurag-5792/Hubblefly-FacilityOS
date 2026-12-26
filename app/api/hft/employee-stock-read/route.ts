import {stockReadProfileAdmitted} from '../../../../lib/hft/live/employee-login-profile.ts';
import {resolveEmployeeSession} from '../../../../lib/hft/live/employee-login-session.ts';
import {employeeStockRead} from '../../../../lib/hft/stores/employee-stock-read-backend.ts';
import {validateStoresQuery} from '../../../../lib/hft/stores/p0-readback.ts';
export const runtime='nodejs';export const dynamic='force-dynamic';
const headers={'Cache-Control':'private, no-store, max-age=0','X-Content-Type-Options':'nosniff'};
const fail=(status:number,code:string)=>Response.json({state:'UNAVAILABLE',code,durable:false,stockChanged:false},{status,headers});
export async function GET(){return fail(405,'HF120_POST_REQUIRED');}
export async function POST(req:Request){
 if(!stockReadProfileAdmitted(process.env))return fail(503,'HF120_PROFILE_NOT_ADMITTED');
 try{await resolveEmployeeSession(req,process.env);}catch{return fail(401,'HF120_SESSION_REQUIRED');}
 if(req.headers.get('content-type')?.split(';')[0].trim()!=='application/json')return fail(415,'HF120_JSON_REQUIRED');
 let p;try{const r=req.body?.getReader();if(!r)return fail(400,'HF120_BODY_REQUIRED');const chunks:Uint8Array[]=[];let n=0;try{for(;;){const x=await r.read();if(x.done)break;n+=x.value.length;if(n>4096){await r.cancel();return fail(413,'HF120_BODY_TOO_LARGE');}chunks.push(x.value);}}finally{r.releaseLock();}p=validateStoresQuery(JSON.parse(Buffer.concat(chunks).toString('utf8')));}catch{return fail(422,'HF120_INPUT_DENIED');}
 try{return Response.json(await employeeStockRead(req,process.env,p),{headers});}catch(err){const x=err as {code?:string;message?:string};if(x.code==='42501'||x.message?.includes('SCOPE_DENIED'))return fail(x.message?.includes('SESSION_DENIED')?401:403,'HF120_ACCESS_DENIED');return fail(503,'HF120_AUTHORITATIVE_SOURCE_UNAVAILABLE');}
}
