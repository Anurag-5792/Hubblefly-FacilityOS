import {readStructured} from '../../../../lib/hft/stores/accounts-invoice.ts';
import {phase1DirectProfileAdmitted} from '../../../../lib/hft/live/employee-login-profile.ts';
import {resolveEmployeeSession} from '../../../../lib/hft/live/employee-login-session.ts';
import {phase1Direct} from '../../../../lib/hft/live/phase1-direct-backend.ts';
import {parsePhase1Command} from '../../../../lib/hft/live/phase1-direct-contract.ts';
import {largePlanningRequest} from '../../../../lib/hft/planning/bom-limits.ts';
export const runtime='nodejs';
export const dynamic='force-dynamic';
const headers={'Cache-Control':'private, no-store, max-age=0','X-Content-Type-Options':'nosniff'};
const fail=(status:number,code:string)=>Response.json({state:'UNAVAILABLE',code},{status,headers});
export async function POST(req:Request){
 if(!phase1DirectProfileAdmitted(process.env))return fail(503,'HF132_PROFILE_DENIED');
 try{await resolveEmployeeSession(req,process.env);}catch{return fail(401,'HF132_SESSION_REQUIRED');}
 if(req.headers.get('content-type')?.split(';')[0].trim()!=='application/json')return fail(415,'HF132_JSON_REQUIRED');
 const upload=req.headers.get('x-hft-invoice')==='attach';
 const planning=req.headers.get('x-hft-planning')==='bom';
 if(upload&&planning)return fail(422,'HF132_INPUT_DENIED');
 const limit=upload?4210000:planning?131072:8192;
 let input;
 try{const reader=req.body?.getReader();if(!reader)return fail(400,'HF132_INPUT_DENIED');let n=0;const parts:Uint8Array[]=[];
  try{for(;;){const x=await reader.read();if(x.done)break;n+=x.value.length;if(n>limit){await reader.cancel();return fail(413,'HF132_INPUT_DENIED');}parts.push(x.value);}}finally{reader.releaseLock();}
  input=parsePhase1Command(JSON.parse(Buffer.concat(parts).toString('utf8')));
  if(planning&&!largePlanningRequest(input.action,input.codes))return fail(422,'HF132_INPUT_DENIED');
  if(upload!==Boolean(input.source))return fail(422,'HF132_INPUT_DENIED');
  if(upload){
   const file=JSON.parse(input.source);
   if(file.kind==='QR'&&Buffer.byteLength(file.body,'base64')>32768)return fail(422,'HF169_SOURCE_INVALID');
   if(file.kind==='QR'||file.kind==='JSON'){
    const raw=Buffer.from(file.body,'base64').toString('utf8').trim();
    if(file.kind==='JSON'&&!/^[\[{]/.test(raw))return fail(422,'HF169_SOURCE_INVALID');
    const read=readStructured(raw);
    if(read.direction==='inward'||Object.entries(read.facts).some(([field,value])=>value&&file[field]!==value))return fail(422,'HF169_SOURCE_MISMATCH');
   }
  }
 }catch(e){return fail(422,e instanceof Error&&e.message==='HF170_SPEC_DENIED'?'HF170_SPEC_DENIED':e instanceof Error&&e.message==='HF158_CONTACT_DENIED'?'HF158_CONTACT_DENIED':'HF132_INPUT_DENIED');}
 try{return Response.json(await phase1Direct(req,process.env,input),{headers});}
 catch(error){const e=error as {code?:string;message?:string};
  if(e.message==='PLANNING_BOM_REVISION_CONFLICT')return fail(409,'HF132_REVISION_OR_DUPLICATE');
  if(e.message&&['HF173_VERSION_LIMIT','PLANNING_BOM_CANONICAL_LINE_DENIED','PLANNING_SFG_CHILD_SCOPE_DENIED','PLANNING_SFG_REVISION_REQUIRED','HF139_BOM_GRAPH_NOT_ACTIVE','PLANNING_BOM_CYCLE'].includes(e.message))return fail(422,e.message);
  if(e.message==='HF132_COMMIT_UNCONFIRMED_NO_RETRY')return fail(409,'HF132_COMMIT_UNCONFIRMED_NO_RETRY');
  if(e.code==='42501')return fail(403,'HF132_ACCESS_DENIED');
  if(e.message&&['HF176_EVENT_INPUT','HF176_EVENT_STALE','HF174_EWAY_INPUT','HF174_EWAY_BINDING','HF174_EWAY_TIME','HF174_EWAY_DUPLICATE','HF169_SOURCE_INVALID','HF169_SOURCE_MISSING','HF169_SOURCE_DUPLICATE','HF169_SOURCE_MISMATCH','HF169_TOTAL_MISMATCH','HF168_INVOICE_STATE','HF168_INVOICE_ITEM','HF168_INVOICE_DATE','HF168_INVOICE_DUPLICATE'].includes(e.message))return fail(422,e.message);
  if(e.message==='HF170_SPEC_DENIED'||e.message==='HF158_SUPPLIER_DUPLICATE'||e.message==='HF158_CONTACT_DENIED')return fail(422,e.message);
   if(e.code==='23505')return fail(409,'HF132_REVISION_OR_DUPLICATE');
  if(e.message?.includes('HF132_HOME_EMPLOYER_SITE_REQUIRED'))return fail(422,'HF132_HOME_EMPLOYER_SITE_REQUIRED');
  if(e.message?.includes('HF132_OPEN_CUSTODY_DENIED'))return fail(422,'HF132_OPEN_CUSTODY_DENIED');
  if(e.message&&['HF138_IDENTITY_KIND_CONFLICT','HF138_LOCATION_PARENT_DENIED','HF138_VERSION_LIMIT','HF138_VERSION_IMMUTABLE','HF141_VERSION_DEPENDENCY_DENIED','HF141_LOCATION_PARENT_DENIED','HF141_LOCATION_HISTORY_DENIED','HF141_LOCATION_CHILDREN_DENIED','HF141_WAREHOUSE_INPUT_DENIED'].includes(e.message))return fail(422,e.message);
  if(e.message?.includes('HF132_INPUT_DENIED'))return fail(422,'HF132_INPUT_DENIED');
  return fail(503,'HF132_SOURCE_UNAVAILABLE');
 }
}
export async function GET(){return fail(405,'HF132_POST_REQUIRED');}
