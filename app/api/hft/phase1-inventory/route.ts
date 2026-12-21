import {phase1InventoryProfileAdmitted} from '../../../../lib/hft/live/employee-login-profile.ts';
import {resolveEmployeeSession} from '../../../../lib/hft/live/employee-login-session.ts';
import {phase1Inventory} from '../../../../lib/hft/stores/phase1-inventory-backend.ts';
import {parseInventoryCommand} from '../../../../lib/hft/stores/phase1-inventory-contract.ts';
export const runtime='nodejs';
export const dynamic='force-dynamic';
const headers={'Cache-Control':'private, no-store, max-age=0','X-Content-Type-Options':'nosniff'};
const fail=(status:number,code:string)=>Response.json({state:'UNAVAILABLE',code},{status,headers});
export async function POST(req:Request){
 if(!phase1InventoryProfileAdmitted(process.env))return fail(503,'HF133_PROFILE_DENIED');
 try{await resolveEmployeeSession(req,process.env);}catch{return fail(401,'HF133_SESSION_REQUIRED');}
 if(req.headers.get('content-type')?.split(';')[0].trim()!=='application/json')return fail(415,'HF133_JSON_REQUIRED');
 let input;
 try{const reader=req.body?.getReader();if(!reader)return fail(400,'HF133_INPUT_DENIED');let n=0;const parts:Uint8Array[]=[];
  try{for(;;){const v=await reader.read();if(v.done)break;n+=v.value.length;if(n>262144){await reader.cancel();return fail(413,'HF133_INPUT_DENIED');}parts.push(v.value);}}finally{reader.releaseLock();}
  input=parseInventoryCommand(JSON.parse(Buffer.concat(parts).toString('utf8')));
 }catch{return fail(422,'HF133_INPUT_DENIED');}
 try{return Response.json(await phase1Inventory(req,process.env,input),{headers});}
 catch(error){const e=error as {code?:string;message?:string};
  if(e.message==='HF133_COMMIT_UNCONFIRMED_NO_RETRY')return fail(409,e.message);
  if(e.code==='42501')return fail(403,'HF133_ACCESS_DENIED');
  if(e.message==='HF137_SERIAL_COUNT_STALE')return fail(409,'HF133_REVISION_OR_DUPLICATE');
  if(e.code==='23505')return fail(409,'HF133_REVISION_OR_DUPLICATE');
  const routine=['HF135_NAME_EXISTS','HF165_INPUT','HF165_PICKS','HF165_UNITS','HF165_BOM','HF165_OUTPUT','HF165_SERIAL','HF165_MIXED_LOT','HF165_DRAFT','HF165_DOCUMENT','HF167_SERIES_FULL','HF168_LOCK_REQUIRED','HF168_INVOICE_ITEM','HF165_ALREADY_POSTED','HF165_NO_LINES','HF165_COMPONENT','HF165_STALE','HF133_OPENING_CLOSED','HF133_INSUFFICIENT_AVAILABLE','HF133_ITEM_UOM_VERSION_TRACKING_DENIED','HF133_LEAF_REQUIRED','HF133_LOCATION_DENIED','HF133_QUANTITY_OR_HOLD_DENIED','HF133_SERIAL_VARIANCE_REQUIRES_TRACE_RECONCILIATION','HF133_COUNT_REFERENCE_DENIED','HF133_IDENTICAL_LOCATION_DENIED','HF133_SERIAL_STATE_DENIED','HF134_INVOICE_INPUT_DENIED','HF134_RECEIPT_INPUT_DENIED','HF134_RECEIPT_CEILING','HF135_RETURN_CEILING','HF135_RETURN_INPUT_DENIED','HF135_ISSUE_INPUT_DENIED','HF135_SERIAL_ISSUE_DENIED','HF135_SERIAL_RETURN_DENIED','HF136_SERIAL_TRANSFER_DENIED','HF137_SERIAL_COUNT_CONFLICT','HF137_SERIAL_NOT_REGISTERED','HF159_MOVEMENT_EVIDENCE_DENIED','HF159_PHOTO_DENIED','HF159_QR_MOVEMENT_MISMATCH'];
  if(e.message&&routine.includes(e.message))return fail(422,e.message);
  return fail(503,'HF133_SOURCE_UNAVAILABLE');
 }
}
export async function GET(){return fail(405,'HF133_POST_REQUIRED');}
