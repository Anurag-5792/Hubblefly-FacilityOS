import {validateReceiptSource,assertReceiptSourceBatch,correctionActions,validateReceiptCorrection,assertCorrectionRead,assertCorrectionResult} from '../../../../lib/hft/stores/receipt-source-contract.ts';
import {receivingActions,receivingWrites,validateReceiving,assertReceivingReadback} from '../../../../lib/hft/stores/receiving-contract.ts';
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
 let cmd:{warehouseId:string;payload:Record<string,unknown>};
 try{const rd=req.body?.getReader();if(!rd)return fail(400,'HF105_BODY_REQUIRED');const chunks:Uint8Array[]=[];let n=0;
  try{for(;;){const x=await rd.read();if(x.done)break;n+=x.value.length;if(n>32768){await rd.cancel();return fail(413,'HF105_BODY_TOO_LARGE');}chunks.push(x.value);}}finally{rd.releaseLock();}
  const body=JSON.parse(Buffer.concat(chunks).toString('utf8'));cmd=correctionActions.some(a=>a===body?.action)?validateReceiptCorrection(body):['ISSUE_RECEIPT_SOURCE','READ_RECEIPT_SOURCE'].includes(String(body?.action))?validateReceiptSource(body):receivingActions.some(a=>a===body?.action)?validateReceiving(body):validateGrnWorkflow(body);
 }catch{return fail(422,'HF105_INPUT_DENIED');}
 const {warehouseId,payload}=cmd,write=['CREATE_GRN','RECORD_QC'].includes(String(payload.action)),extended=receivingWrites.some(a=>a===payload.action);
 try{
  const out=await grnWorkflowRequest(process.env,actor,warehouseId,payload);
  if(correctionActions.some(a=>a===payload.action)){
   try{if(payload.action==='READ_RECEIPT_CORRECTION')return Response.json(assertCorrectionRead(out,String(payload.proposalId)),{headers});
    const v=await grnWorkflowRequest(process.env,actor,warehouseId,{action:'READ_RECEIPT_CORRECTION',proposalId:out.proposalId});
    return Response.json({...out,current:assertCorrectionResult(payload,out,v)},{headers});
   }catch{return fail(409,'HF108_COMMIT_UNCONFIRMED_RECONCILE_CORRECTION');}
  }
  if(payload.action==='ISSUE_RECEIPT_SOURCE'||payload.action==='READ_RECEIPT_SOURCE'){
   const scope={legalEntityId:actor.legalEntityId,siteId:actor.siteId,warehouseId};
   try{const verified=assertReceiptSourceBatch(out,scope,String(payload.requestId));if(payload.action==='ISSUE_RECEIPT_SOURCE'){const fresh=await grnWorkflowRequest(process.env,actor,warehouseId,{action:'READ_RECEIPT_SOURCE',requestId:payload.requestId});assertReceiptSourceBatch(fresh,scope,String(payload.requestId));if(JSON.stringify(verified)!==JSON.stringify(fresh))throw Error('HF107_SOURCE_DRIFT');}return Response.json(verified,{headers});}
   catch{return fail(409,'HF107_COMMIT_UNCONFIRMED_RECONCILE_ORIGINAL_REQUEST');}
  }
  if(extended){try{const again=await grnWorkflowRequest(process.env,actor,warehouseId,{action:'READ_RECEIVING_REQUEST',requestId:payload.requestId});
    const current=out.invoiceId?await grnWorkflowRequest(process.env,actor,warehouseId,{action:'READ_INVOICE_ADMISSION',invoiceId:out.invoiceId}):await grnWorkflowRequest(process.env,actor,warehouseId,{action:'READ_FRAGMENTS',grnId:out.grnId});
    return Response.json({...out,current:assertReceivingReadback(payload,out,again,current)},{headers});
   }catch{return fail(409,'HF106_COMMIT_UNCONFIRMED_RECONCILE_ORIGINAL_REQUEST');}}
  if(write){try{const again=await grnWorkflowRequest(process.env,actor,warehouseId,{action:'READ_REQUEST',requestId:payload.requestId});const doc=await grnWorkflowRequest(process.env,actor,warehouseId,{action:'READ_GRN',grnId:out.grnId});
    return Response.json({...out,document:assertCommittedGrnReadback(payload,out,again,doc)},{headers});
   }catch{return fail(409,'HF105_COMMIT_UNCONFIRMED_RECONCILE_ORIGINAL_REQUEST');}}
  return Response.json(out,{headers});
 }catch(err){const e=err as {code?:string;message?:string};
  if(e.message?.includes('COMMIT_UNCONFIRMED'))return fail(409,'HF105_COMMIT_UNCONFIRMED_RECONCILE_ORIGINAL_REQUEST');
  if(e.code==='42501')return fail(e.message?.includes('SESSION_DENIED')?401:403,'HF105_ACCESS_DENIED');
  if(e.code==='23505'||e.code==='40001'||e.message?.includes('CONFLICT'))return fail(409,'HF105_CONFLICT_RECONCILE_ORIGINAL_REQUEST');
  if(e.message&&['HF105_VERIFIED_INVOICE_REQUIRED','HF105_ACTIVE_VERSION_REQUIRED','HF105_GRN_UNAVAILABLE','HF105_REQUEST_UNAVAILABLE','HF105_DRAFT_REQUIRED','HF105_ACTIVE_DRAFT_LINE_REQUIRED','HF105_INVOICE_CEILING_DENIED','HF105_QC_QUANTITY_MISMATCH','HF105_QUANTITY_DENIED','HF105_INVOICE_LINE_DENIED','HF105_INVOICE_TOO_MANY_LINES'].includes(e.message))return fail(422,e.message);
  if(e.message&&['HF106_P3_ACTIVE_SUPPLIER_REQUIRED','HF106_INVOICE_UNAVAILABLE','HF106_INVOICE_OR_SUPPLIER_DRIFT','HF106_INVOICE_VERSION_OR_UOM_DRIFT','HF106_VERIFIED_INVOICE_SCOPE_REQUIRED','HF106_FRAGMENT_UNAVAILABLE','HF106_DRAFT_REQUIRED','HF106_ACTIVE_VERSION_REQUIRED','HF106_VERIFIED_INVOICE_REQUIRED','HF106_LEGACY_QC_EXISTS','HF106_FRAGMENT_INSPECTION_EXISTS','HF106_FRAGMENT_CEILING_DENIED','HF106_TRACE_OR_QUANTITY_DENIED','HF106_DUPLICATE_OBSERVED_SERIAL','HF106_REINSPECTION_DENIED','HF106_REINSPECTION_AUTHORITY_REQUIRED','HF106_PASS_REQUIRED','HF106_INDEPENDENT_CHECK_REQUIRED','HF106_FRAGMENT_RELEASED','HF106_CONFIRM_REQUIRED'].includes(e.message))return fail(422,e.message);
  if(e.message&&['HF108_CORRECTION_PROPOSAL_UNAVAILABLE','HF108_POSTED_OR_CLOSED_RECEIPT_DENIED','HF108_CORRECTION_NO_CHANGE','HF108_UNMANAGED_RECEIPT_SOURCE','HF107_FRAGMENT_SCOPE_OR_DUPLICATE','HF107_HEADER_CHECKER_MUST_MATCH','HF107_GRN_RECEIPT_CEILING','HF107_INVOICE_RECEIPT_CEILING','P0_COUNT_LOCATION_UNQUALIFIED'].includes(e.message))return fail(422,e.message);
  return fail(503,'HF105_SOURCE_UNAVAILABLE');
 }
}
