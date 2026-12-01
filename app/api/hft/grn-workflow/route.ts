import {grnWorkflowProfileAdmitted} from '../../../../lib/hft/stores/grn-workflow-profile.ts';
import {readEmployeeSession} from '../../../../lib/hft/live/employee-login-session.ts';
import {grnWorkflowRequest} from '../../../../lib/hft/stores/grn-workflow-gateway.ts';
import {validateGrnWorkflow,assertCommittedGrnReadback} from '../../../../lib/hft/stores/grn-workflow-contract.ts';
export const runtime='nodejs';export const dynamic='force-dynamic';
const headers={'Cache-Control':'private, no-store, max-age=0','X-Content-Type-Options':'nosniff'};
const fail=(status:number,code:string)=>Response.json({state:'UNAVAILABLE',code,automaticRetryAllowed:false},{status,headers});
export async function GET(){return fail(405,'HF105_POST_REQUIRED');}
export async function POST(req:Request){
 if(!grnWorkflowProfileAdmitted(process.env))return fail(503,'HF105_PROFILE_NOT_ADMITTED');
 let actor:ReturnType<typeof readEmployeeSession>;try{actor=readEmployeeSession(req,process.env);}catch{return fail(401,'HF105_SESSION_REQUIRED');}
 if(req.headers.get('content-type')?.split(';')[0].trim()!=='application/json')return fail(415,'HF105_JSON_REQUIRED');
 let cmd:ReturnType<typeof validateGrnWorkflow>;
 try{const rd=req.body?.getReader();if(!rd)return fail(400,'HF105_BODY_REQUIRED');const chunks:Uint8Array[]=[];let n=0;
  try{for(;;){const x=await rd.read();if(x.done)break;n+=x.value.length;if(n>32768){await rd.cancel();return fail(413,'HF105_BODY_TOO_LARGE');}chunks.push(x.value);}}finally{rd.releaseLock();}
  cmd=validateGrnWorkflow(JSON.parse(Buffer.concat(chunks).toString('utf8')));
 }catch{return fail(422,'HF105_INPUT_DENIED');}
 const {warehouseId,payload}=cmd,write=['CREATE_GRN','RECORD_QC'].includes(payload.action);
 try{
  const out=await grnWorkflowRequest(process.env,actor,warehouseId,payload);
  if(write){try{const again=await grnWorkflowRequest(process.env,actor,warehouseId,{action:'READ_REQUEST',requestId:payload.requestId});const doc=await grnWorkflowRequest(process.env,actor,warehouseId,{action:'READ_GRN',grnId:out.grnId});
    return Response.json({...out,document:assertCommittedGrnReadback(payload,out,again,doc)},{headers});
   }catch{return fail(409,'HF105_COMMIT_UNCONFIRMED_RECONCILE_ORIGINAL_REQUEST');}}
  return Response.json(out,{headers});
 }catch(err){const e=err as {code?:string;message?:string};
  if(e.message?.includes('COMMIT_UNCONFIRMED'))return fail(409,'HF105_COMMIT_UNCONFIRMED_RECONCILE_ORIGINAL_REQUEST');
  if(e.code==='42501')return fail(e.message?.includes('SESSION_DENIED')?401:403,'HF105_ACCESS_DENIED');
  if(e.code==='23505'||e.code==='40001'||e.message?.includes('CONFLICT'))return fail(409,'HF105_CONFLICT_RECONCILE_ORIGINAL_REQUEST');
  if(e.message&&['HF105_VERIFIED_INVOICE_REQUIRED','HF105_ACTIVE_VERSION_REQUIRED','HF105_GRN_UNAVAILABLE','HF105_REQUEST_UNAVAILABLE','HF105_DRAFT_REQUIRED','HF105_ACTIVE_DRAFT_LINE_REQUIRED','HF105_INVOICE_CEILING_DENIED','HF105_QC_QUANTITY_MISMATCH','HF105_QUANTITY_DENIED','HF105_INVOICE_LINE_DENIED','HF105_INVOICE_TOO_MANY_LINES'].includes(e.message))return fail(422,e.message);
  return fail(503,'HF105_SOURCE_UNAVAILABLE');
 }
}
