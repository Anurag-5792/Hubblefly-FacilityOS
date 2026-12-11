import {createRequire} from 'node:module';
import {assertEmployeeGatewayProfile,emailTarget} from './employee-login-backend.ts';
import {assertVerifiedLiveTls} from './live-tls.ts';
import {employeeP3ProfileAdmitted,governedMastersProfileAdmitted,manufacturingVersionsProfileAdmitted} from './employee-login-profile.ts';
import {prepareEmployeeP3Call} from './employee-p3-proof.ts';
import {assertEmployeeP3Catalog} from './employee-p3-admission.ts';
import {readEmployeeSession} from './employee-login-session.ts';
import type {RoleSqlPool,RoleSqlClient} from '../roles/role-postgres.ts';

type Env=Readonly<Record<string,string|undefined>>;
type Pool=RoleSqlPool&{end():Promise<void>};
type Envelope=ReturnType<typeof prepareEmployeeP3Call>;
const kind=(a:Envelope)=>'kind' in a.payload?a.payload.kind:'EMPLOYEE';
const requestId=(a:Envelope)=>'requestId' in a.payload?a.payload.requestId:undefined;
const recordId=(a:Envelope)=>'recordId' in a.payload?a.payload.recordId:undefined;
const version=(a:Envelope)=>'expectedVersion' in a.payload?a.payload.expectedVersion:undefined;
export type EmployeeP3Result={state:string;[key:string]:unknown};
const gateway='hft_r1_p3_employee_np_login';
export function assertEmployeeP3TransportProfile(e:Env){
 assertEmployeeGatewayProfile(e);
 if(!employeeP3ProfileAdmitted(e)||e.HFT_EMPLOYEE_P3_PG_LOGIN!==gateway||
 (e.HFT_EMPLOYEE_P3_PG_PASSWORD??'').length<16||(e.HFT_EMPLOYEE_P3_PG_PASSWORD??'').length>4096||
 !/^[0-9a-f]{64}$/.test(e.HFT_EMPLOYEE_P3_DEPENDENCY_SHA256??'')||e.HFT_EMPLOYEE_P3_DEPENDENCY_SHA256==='0'.repeat(64))
 throw Error('HF111_TRANSPORT_DENIED');
}
const statement='SELECT hft_p3_employee.execute_v1($1,$2::jsonb,$3::jsonb,$4::jsonb,$5) AS value';
async function invoke(c:RoleSqlClient,mode:string,a:Envelope):Promise<EmployeeP3Result>{
 const r=await c.query<{value:EmployeeP3Result}>(statement,[mode,JSON.stringify(a.payload),JSON.stringify(a.proof),JSON.stringify(a.actor),a.bridgeMac]);
 if(r.rows.length!==1||!r.rows[0].value||typeof r.rows[0].value.state!=='string')throw Error('HF111_READBACK_DENIED');
 return r.rows[0].value;
}
/** Session-level role fence spans OPEN_READ commit and repeatable read. */
export async function executeEmployeeP3OnConnection(c:RoleSqlClient,a:Envelope,admit:()=>Promise<void>):Promise<EmployeeP3Result>{
 let begun=false,committing=false,writeAttempted=false;
 try{
  await admit();await c.query("SET lock_timeout='2500ms'");
  const lock=await c.query<{pid:number}>('SELECT pg_advisory_lock(1212568624,77),pg_backend_pid() AS pid');
  const pid=lock.rows[0]?.pid;
  if(lock.rows.length!==1||!Number.isSafeInteger(pid))throw Error('HF111_FENCE_DENIED');
  const begin=async(read:boolean)=>{
   await c.query(read?'BEGIN ISOLATION LEVEL REPEATABLE READ READ ONLY':'BEGIN ISOLATION LEVEL SERIALIZABLE');begun=true;
   await c.query("SET LOCAL lock_timeout='2500ms'");
   const held=await c.query<{ok:boolean}>(`SELECT pg_backend_pid()=$1 AND EXISTS(SELECT 1 FROM pg_locks WHERE locktype='advisory' AND pid=pg_backend_pid() AND database=(SELECT oid FROM pg_database WHERE datname=current_database()) AND classid=1212568624::oid AND objid=77::oid AND objsubid=2 AND mode='ExclusiveLock' AND granted) AS ok`,[pid]);
   if(held.rows.length!==1||held.rows[0].ok!==true)throw Error('HF111_FENCE_DENIED');
   await admit();
  };
  const commit=async()=>{committing=true;await c.query('COMMIT');begun=false;committing=false;};
  await begin(false);
  if(a.expiresAt<=Date.now()/1000)throw Error('HF111_SESSION_EXPIRED');
  if(a.action==='READ'){
   const opened=await invoke(c,'OPEN_READ',a);
   if(opened.state!=='SESSION_ADMITTED')throw Error('HF111_SESSION_ADMISSION_DENIED');
   await commit();await begin(true);
   const result=await invoke(c,'READ',a);
   if(result.state!=='AVAILABLE'||!Array.isArray(result.records)||result.records.length>50)throw Error('HF111_READBACK_DENIED');
   for(const row of result.records){
    if(!row||row.kind!==kind(a)||row.legal_entity_id!==a.payload.legalEntityId||!(row.site_id===a.payload.siteId||((kind(a)==='SUPPLIER'||kind(a)==='ITEM'||kind(a)==='ITEM_VERSION')&&row.site_id===''&&'intent' in a.payload&&['LIST','GET'].includes(a.payload.intent)))||!(row.warehouse_id===''||row.warehouse_id===a.payload.warehouseId))throw Error('HF111_READBACK_SCOPE_DENIED');
   }
   await commit();return result;
  }
  writeAttempted=true;
  const result=await invoke(c,a.action,a);
  if(a.action==='SUBMIT'&&(result.state!=='PENDING_APPROVAL'||result.requestId!==requestId(a)))throw Error('HF111_READBACK_DENIED');
  if(a.action==='DECIDE'&&(!['APPLIED','DENIED'].includes(result.state)||result.requestId!==requestId(a)||result.recordId!==recordId(a)||(kind(a)!=='EMPLOYEE'&&result.kind!==kind(a))||
   (result.state==='APPLIED'&&(typeof result.active!=='boolean'||!/^[1-9][0-9]*$/.test(String(result.version))))))throw Error('HF111_READBACK_DENIED');
  if(a.action==='BIND'&&(result.state!=='BINDING_VERIFIED'||result.employeeId!==recordId(a)||result.version!==version(a)||result.rolesGranted!==false||result.emailRegistrationRequired!==true))throw Error('HF111_READBACK_DENIED');
  await commit();return result;
 }catch(err){
  if(begun&&!committing){try{await c.query('ROLLBACK');}catch{if(writeAttempted)throw Error('HF111_COMMIT_UNCONFIRMED');}}
  if(committing&&writeAttempted)throw Error('HF111_COMMIT_UNCONFIRMED');
  throw err;
 }
}
async function gatewayCall(e:Env,a:Envelope):Promise<EmployeeP3Result>{
 assertEmployeeP3TransportProfile(e);
 const pg=createRequire(import.meta.url)('pg') as {Pool:new(options:Record<string,unknown>)=>Pool};
 const p=new pg.Pool({host:e.HFT_ROLE_PG_HOST,port:5432,database:e.HFT_ROLE_PG_DATABASE,user:gateway,password:e.HFT_EMPLOYEE_P3_PG_PASSWORD,
 ssl:{rejectUnauthorized:true,servername:e.HFT_ROLE_PG_HOST,ca:e.HFT_ROLE_PG_CA_PEM,minVersion:'TLSv1.2'},max:1,connectionTimeoutMillis:4000,statement_timeout:10000,allowExitOnIdle:true});
 let c:RoleSqlClient|undefined;
 try{c=await p.connect();const client=c;
  return await executeEmployeeP3OnConnection(client,a,async()=>{
   assertVerifiedLiveTls(client,e.HFT_ROLE_PG_HOST!,5432);
   const digest=await assertEmployeeP3Catalog(client,{db:e.HFT_ROLE_PG_DATABASE!,oid:'16397'},governedMastersProfileAdmitted(e),manufacturingVersionsProfileAdmitted(e),e);
   if(digest!==e.HFT_EMPLOYEE_P3_DEPENDENCY_SHA256)throw Error('HF111_DEPENDENCY_PIN_DENIED');
  });
 }finally{c?.release(true);await p.end();}
}
export async function employeeMasterRequest(req:Request,e:Env,raw:unknown,nonEmployee=false){
 const a=prepareEmployeeP3Call(req,e,raw,nonEmployee),out=await gatewayCall(e,a);
 if(a.action==='READ')return out;
 try{
  if(a.action==='SUBMIT'){
   const read=prepareEmployeeP3Call(req,e,{action:'READ',payload:{intent:'REQUESTS',kind:kind(a),legalEntityId:a.payload.legalEntityId,siteId:a.payload.siteId,warehouseId:a.payload.warehouseId,search:''}},nonEmployee);
   const observed=await gatewayCall(e,read);
   if(!Array.isArray(observed.records)||!observed.records.some(row=>row.request_id===requestId(a)&&row.state==='PENDING_APPROVAL'&&row.payload_sha256===a.proof.payloadSha256))throw Error('HF111_REQUEST_NOT_OBSERVED');
  }else if(a.action==='DECIDE'&&out.state==='APPLIED'){
   const read=prepareEmployeeP3Call(req,e,{action:'READ',payload:{intent:'GET',kind:kind(a),legalEntityId:a.payload.legalEntityId,siteId:a.payload.siteId,warehouseId:a.payload.warehouseId,search:'',recordId:recordId(a)}},nonEmployee);
   const observed=await gatewayCall(e,read);
   if(!Array.isArray(observed.records)||observed.records.length!==1||String(observed.records[0].version)!==out.version||observed.records[0].active!==out.active)throw Error('HF111_EMPLOYEE_NOT_OBSERVED');
  }else if(a.action==='BIND'){
   const session=readEmployeeSession(req,e),target=await emailTarget(e,session,recordId(a)!,a.payload.warehouseId);
   if(a.expiresAt<=Date.now()/1000||String(target.employeeVersion)!==out.version)throw Error('HF111_BINDING_NOT_OBSERVED');
   return {...out,target};
  }
  if(a.expiresAt<=Date.now()/1000)throw Error('HF111_SESSION_EXPIRED');
  return out;
 }catch{throw Error('HF111_COMMIT_UNCONFIRMED');}
}
