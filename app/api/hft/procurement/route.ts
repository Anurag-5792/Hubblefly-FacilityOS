import {createHmac} from 'node:crypto';
import {verifyPlanningLogin} from '../../../../lib/hft/procurement/login.ts';
import {pilotOnly,planningRelease} from '../../../../lib/hft/procurement/profile.ts';
import {transact} from '../../../../lib/hft/procurement/store.ts';
import {openLivePool,admitLiveConnection} from '../../../../lib/hft/live/live-service.ts';
import {resolveVerifiedRequestOperator} from '../../../../lib/hft/security/verified-request.ts';
import {oidcConfig} from '../../../../lib/hft/live/live-oidc.ts';
export const runtime='nodejs';
export const dynamic='force-dynamic';
const send=(status:number,value:unknown)=>Response.json(value,{status,headers:{'Cache-Control':'private, no-store','X-Content-Type-Options':'nosniff'}});
export async function POST(req:Request){
 const e=process.env;
 if(!planningRelease(e))return send(503,'DISABLED');
 let actor;
 try{
  actor=resolveVerifiedRequestOperator(req,e,'LIVE_R1_MASTERS');
  const a=actor;
  const config=oidcConfig(e);verifyPlanningLogin(e,config);
  const roster=Object.values(config.actors).filter(x=>x.subject===a.subject);
  if(roster.length!==1||roster[0].legalEntityId!==a.scope.legalEntityId||roster[0].siteId!==a.scope.siteId||
    a.scope.warehouseIds.some(w=>!roster[0].warehouseIds.includes(w)))throw Error('DENIED');
 }catch{return send(401,'SESSION');}
 if(req.headers.get('content-type')!=='application/json'||!req.body)return send(415,'INPUT');
 let input;
 try{
  const reader=req.body.getReader(),parts:Uint8Array[]=[];
  let size=0;
  for(;;){
   const part=await reader.read();if(part.done)break;
   size+=part.value.length;
   if(size>8192){await reader.cancel();return send(413,'INPUT');}
   parts.push(part.value);
  }
  input=JSON.parse(Buffer.concat(parts).toString());
  if(!input||typeof input.action!=='string')throw Error('INPUT');
 }catch{return send(400,'INPUT');}
 if(pilotOnly(e))return input.action==='ACCESS'?send(200,{pilot:true,expiresAt:actor.expiresAt}):send(403,'DENIED');
 // Reject old tabs after sign-out or an account switch, including between
 // two managers with the same department assignments.
 const context=createHmac('sha256',Buffer.from(e.HFT_LIVE_R1_OIDC_STATE_KEY_BASE64!,'base64'))
  .update(JSON.stringify(['hft.plan.v1',actor.subject,actor.sessionId,e.VERCEL_GIT_COMMIT_SHA])).digest('hex');
 if(input.action!=='ACCESS'&&input.context!==context)return send(401,'SESSION');
 const pool=openLivePool(e);
 try{
  const db=await pool.connect();
  try{
   await admitLiveConnection(db,e);
   await db.query('BEGIN ISOLATION LEVEL SERIALIZABLE');
   await db.query("SET LOCAL statement_timeout='5s'");
   const link=await db.query('SELECT singleton FROM hft_plan.release_binding WHERE admission=$1 AND commit_sha=$2',[e.HFT_PROCUREMENT_ADMISSION_SHA256,e.VERCEL_GIT_COMMIT_SHA]);
   if(link.rows.length!==1)throw Error('DISABLED');
   const result=await transact(db,{subject:actor.subject,entity:actor.scope.legalEntityId,site:actor.scope.siteId,warehouses:actor.scope.warehouseIds},input);
   if(actor.expiresAt<=Date.now()/1000)throw Error('DENIED');
   await db.query('COMMIT');
   return send(200,input.action==='ACCESS'?{pilot:false,context,expiresAt:actor.expiresAt,access:result}:result);
  }catch(err){await db.query('ROLLBACK').catch(()=>undefined);throw err;}
  finally{db.release(true);}
 }catch(err){
  const {message,code}=err as Error&{code?:string};
  if(message==='DENIED')return send(403,message);
  if(code==='40001'||code==='23505')return send(409,'STALE');
  if(['STALE','DUPLICATE','COVERED','SUPPLY','INPUT','DATE','AMOUNT'].includes(message))return send(422,message);
  return send(503,'UNCONFIRMED');
 }finally{await pool.end();}
}
