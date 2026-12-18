import {phase1DirectProfileAdmitted} from '../../../../lib/hft/live/employee-login-profile.ts';
import {resolveEmployeeSession} from '../../../../lib/hft/live/employee-login-session.ts';
import {phase1Direct,writeTrial} from '../../../../lib/hft/live/phase1-direct-backend.ts';
import {runTrial} from '../../../../lib/hft/live/eway-trial.ts';

export const runtime='nodejs';
export const dynamic='force-dynamic';
const reply=(state:string,status:number)=>Response.json({state},{status,headers:{'Cache-Control':'private, no-store'}});
export async function POST(req:Request){
 const env=process.env;
 if(!phase1DirectProfileAdmitted(env))return reply('DISABLED',503);
 if(!env.HFT_PUBLIC_ORIGIN?.startsWith('https://')||req.headers.get('origin')!==env.HFT_PUBLIC_ORIGIN||req.headers.get('content-type')!=='application/json')return reply('DENIED',403);
 try{await resolveEmployeeSession(req,env);}catch{return reply('DENIED',401);}
 try{
  const reader=req.body?.getReader();if(!reader)return reply('DENIED',400);
  const parts:Uint8Array[]=[];let n=0;
  try{
   for(;;){
    const part=await reader.read();if(part.done)break;
    n+=part.value.length;if(n>4096){await reader.cancel();return reply('DENIED',413);}
    parts.push(part.value);
   }
  }finally{reader.releaseLock();}
  const body=JSON.parse(Buffer.concat(parts).toString('utf8'));
  const result=await runTrial(body,env,p=>phase1Direct(req,env,p),p=>writeTrial(req,env,p));
  return Response.json(result,{headers:{'Cache-Control':'private, no-store','X-Content-Type-Options':'nosniff'}});
 }catch{return reply('CHECK_REGISTER',409);}
}
