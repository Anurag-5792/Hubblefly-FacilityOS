import {createHash} from 'node:crypto';
import {createRequire} from 'node:module';
import {assertEmployeeGatewayProfile} from '../live/employee-login-backend.ts';
import {assertVerifiedLiveTls} from '../live/live-tls.ts';
import {providerAdminOnly,providerCompatibleCatalog} from '../live/provider-crypto-admission.ts';
import {EMPLOYEE_FUNCTION_PINS} from '../live/employee-login-pins.ts';
import {employeeCountProfileAdmitted} from '../live/employee-login-profile.ts';
import {parseQuantity,formatSignedQuantity} from '../domain/quantity.ts';
import {COUNT_BRIDGE_BODY} from './employee-count-pin.ts';
import {prepareEmployeeCount} from './employee-count-proof.ts';
import type {RoleSqlClient,RoleSqlPool} from '../roles/role-postgres.ts';
type Env=Readonly<Record<string,string|undefined>>;
type Envelope=ReturnType<typeof prepareEmployeeCount>;
const login='hft_r1_stores_np_login',owner='hft_r1_posting_owner';
// The single inert membership is required by the existing COUNT function.
// No SET or INHERIT, direct writer, relation access or additional membership.
const countLoginAdminOnly=providerAdminOnly('r').replace('(m.member=r.oid OR m.roleid=r.oid OR m.grantor=r.oid)',"(m.roleid=r.oid OR m.grantor=r.oid OR (m.member=r.oid AND NOT(m.roleid='hft_r1_app_runtime'::regrole AND NOT(m.admin_option OR m.inherit_option OR m.set_option))))");
export async function admitEmployeeCountCatalog(c:RoleSqlClient,e:Env,target:{db:string;oid:string;provider:boolean}){
 const sql="SELECT current_database() AS db,(SELECT oid::text FROM pg_database WHERE datname=current_database()) AS oid,current_user AS actor,session_user AS login,current_setting('server_version_num') AS version,pg_is_in_recovery() AS replica,current_setting('session_replication_role') AS replication, (SELECT count(*)::int FROM pg_roles r WHERE r.rolname IN('"+login+"','"+owner+"') AND NOT(r.rolinherit OR r.rolsuper OR r.rolcreatedb OR r.rolcreaterole OR r.rolreplication OR r.rolbypassrls) AND r.rolcanlogin=(r.rolname='"+login+"') AND (CASE WHEN r.rolname='"+login+"' THEN ((SELECT count(*) FROM pg_auth_members m WHERE m.member=r.oid)=1 AND EXISTS(SELECT 1 FROM pg_auth_members m WHERE m.member=r.oid AND m.roleid='hft_r1_app_runtime'::regrole AND NOT(m.admin_option OR m.inherit_option OR m.set_option)) AND NOT pg_has_role(r.oid,'hft_r1_app_runtime','SET') AND NOT pg_has_role(r.oid,'hft_r1_app_runtime','USAGE') AND (CASE WHEN EXISTS(SELECT 1 FROM pg_namespace WHERE nspname='hft_crypto_native') THEN ("+countLoginAdminOnly+") ELSE NOT EXISTS(SELECT 1 FROM pg_auth_members m WHERE m.roleid=r.oid OR m.grantor=r.oid) END)) WHEN EXISTS(SELECT 1 FROM pg_namespace WHERE nspname='hft_crypto_native') THEN ("+providerAdminOnly('r')+") ELSE NOT EXISTS(SELECT 1 FROM pg_auth_members m WHERE m.member=r.oid) END)) AS roles,NOT has_database_privilege(current_user,current_database(),'CREATE') AND has_schema_privilege(current_user,'hft_stores_command','USAGE') AND NOT has_schema_privilege(current_user,'hft_stores_command','CREATE,USAGE WITH GRANT OPTION') AND NOT EXISTS(SELECT 1 FROM pg_namespace n WHERE left(n.nspname,3)<>'pg_' AND n.nspname<>'information_schema' AND (has_schema_privilege(current_user,n.oid,'CREATE') OR n.nspname NOT IN('public','hft_stores_command') AND has_schema_privilege(current_user,n.oid,'USAGE'))) AS schema_safe, (SELECT count(*)::int FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace WHERE left(n.nspname,3)<>'pg_' AND n.nspname<>'information_schema' AND ((c.relkind IN('r','p','v','m','f') AND has_table_privilege(current_user,c.oid,'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER,MAINTAIN')) OR (c.relkind='S' AND has_sequence_privilege(current_user,c.oid,'SELECT,USAGE,UPDATE')))) AS relations,(SELECT count(*)::int FROM pg_attribute a JOIN pg_class c ON c.oid=a.attrelid JOIN pg_namespace n ON n.oid=c.relnamespace WHERE left(n.nspname,3)<>'pg_' AND n.nspname<>'information_schema' AND c.relkind IN('r','p','v','m','f') AND a.attnum>0 AND NOT a.attisdropped AND has_column_privilege(current_user,c.oid,a.attnum,'SELECT,INSERT,UPDATE,REFERENCES')) AS columns,(SELECT count(*)::int FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE left(n.nspname,3)<>'pg_' AND n.nspname<>'information_schema' AND p.oid<>'hft_stores_command.count_v1(text,jsonb,jsonb,jsonb,text)'::regprocedure AND has_function_privilege(current_user,p.oid,'EXECUTE')) AS other_functions";
 const {rows}=await c.query(providerCompatibleCatalog(sql,e,[{alias:'p',anchor:"has_function_privilege(current_user,p.oid,'EXECUTE')"}]));
 const x=rows[0];if(rows.length!==1||x.db!==target.db||x.oid!==target.oid||x.actor!==login||x.login!==login||x.version!=='180007'||x.replica!==false||x.replication!=='origin'||x.roles!==2||x.schema_safe!==true||x.relations!==0||x.columns!==0||x.other_functions!==0||x.crypto_safe!==true||(target.provider&&(x.crypto_present!==true||x.secret_safe!==true)))throw Error('HF121_GATEWAY_CATALOG_DENIED');
 const {rows:deps}=await c.query("SELECT n.nspname||'.'||p.proname AS name,p.prosrc AS body,oidvectortypes(p.proargtypes) AS args,p.proconfig AS config,p.prosecdef AS definer,p.provolatile AS volatility,pg_get_userbyid(p.proowner) AS owner,coalesce(p.proacl::text,'') AS acl,has_function_privilege(current_user,p.oid,'EXECUTE') AS executable,has_function_privilege(current_user,p.oid,'EXECUTE WITH GRANT OPTION') AS grantable,EXISTS(SELECT 1 FROM aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) a WHERE a.grantee=0) AS public_access FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='hft_stores_command' OR (n.nspname='hft' AND p.proname IN('p0_append_count_observation_v1','p0_reconcile_count_observation_v1','p0_stores_payload_fields_v1','p0_stores_payload_sha256_v1','p0_verify_stores_proof_v1','p0_resolve_count_leaf_v1','p2_length_prefixed_v1')) OR (n.nspname='hft_employee_login' AND p.proname='employee_login_context_v1') ORDER BY 1");
 if(deps.length!==9||new Set(deps.map(d=>d.name)).size!==9||deps.some(d=>d.grantable!==false||d.public_access!==false||d.executable!==(d.name==='hft_stores_command.count_v1')))throw Error('HF121_DEPENDENCY_ACL_DENIED');
 for(const [name,volatility] of [['hft_stores_command.count_v1','v'],['hft.p0_append_count_observation_v1','v'],['hft.p0_reconcile_count_observation_v1','s']]){
  const d=deps.find(x=>x.name===name);if(!d||d.owner!==owner||d.definer!==true||d.volatility!==volatility||JSON.stringify(d.config)!=='["search_path=pg_catalog, pg_temp"]'||d.args!==(name==='hft_stores_command.count_v1'?'text, jsonb, jsonb, jsonb, text':'jsonb, jsonb'))throw Error('HF121_NATIVE_OWNER_DENIED');
  if(name==='hft_stores_command.count_v1'&&d.body!==COUNT_BRIDGE_BODY)throw Error('HF121_GATEWAY_BODY_DENIED');
 }
 const ctx=deps.find(d=>d.name==='hft_employee_login.employee_login_context_v1');
 if(!ctx||ctx.owner!=='hft_r1_employee_login_owner'||ctx.definer!==true||typeof ctx.body!=='string'||createHash('sha256').update(ctx.body).digest('hex')!==EMPLOYEE_FUNCTION_PINS.employee_login_context_v1.sha256)throw Error('HF121_EMPLOYEE_CONTEXT_DENIED');
 return createHash('sha256').update(JSON.stringify(deps)).digest('hex');
}
export function checkedEmployeeCount(raw:unknown,a:Envelope){
 if(!raw||typeof raw!=='object'||Array.isArray(raw))throw Error('HF121_COUNT_RESULT_DENIED');
 const r=raw as Record<string,unknown>,p=a.payload;
 if(r.state!=='COUNT_OBSERVATION_COMMITTED'||r.durable!==true||r.stockChanged!==false||r.postingAuthorized!==false||r.recordedBy!==a.actor.subject||
 ['requestId','sessionId','stockEpoch','lineId','legalEntityId','siteId','warehouseId','leafLocationId','itemCode','productVersion','serialNo','batchNo','quantity'].some(k=>r[k]!==p[k as keyof typeof p])||
 typeof r.locationPath!=='string'||!r.locationPath.startsWith(p.warehouseId+'/')||!r.locationPath.endsWith('/'+p.leafLocationId)||
 typeof r.recordedAt!=='string'||!Number.isFinite(Date.parse(r.recordedAt))||typeof r.referenceQuantity!=='string'||r.variance!==formatSignedQuantity(parseQuantity(p.quantity)-parseQuantity(r.referenceQuantity)))throw Error('HF121_COUNT_RESULT_DENIED');
 return r;
}
/** Single write attempt. Original-proof readback on a fresh read-only connection, never automatic repost. */
export async function executeEmployeeCount(acquire:()=>Promise<RoleSqlClient>,a:Envelope,admit:(c:RoleSqlClient)=>Promise<void>){
 let attempted=false,commitStarted=false,expected:Record<string,unknown>|undefined;
 async function transact(read:boolean){
  const c=await acquire();let began=false;
  try{
   await admit(c);await c.query("SET lock_timeout='2500ms'");
   const lock=await c.query<{pid:number}>('SELECT pg_advisory_lock(1212568624,77),pg_backend_pid() AS pid');const pid=lock.rows[0]?.pid;
   if(lock.rows.length!==1||!Number.isSafeInteger(pid))throw Error('HF121_FENCE_DENIED');
   await c.query(read?'BEGIN ISOLATION LEVEL REPEATABLE READ READ ONLY':'BEGIN ISOLATION LEVEL SERIALIZABLE');began=true;
   const held=await c.query<{ok:boolean}>("SELECT pg_backend_pid()=$1 AND EXISTS(SELECT 1 FROM pg_locks WHERE locktype='advisory' AND pid=pg_backend_pid() AND database=(SELECT oid FROM pg_database WHERE datname=current_database()) AND classid=1212568624::oid AND objid=77::oid AND objsubid=2 AND mode='ExclusiveLock' AND granted) AS ok",[pid]);
   if(held.rows.length!==1||held.rows[0].ok!==true||a.expiresAt<=Date.now()/1000)throw Error('HF121_FENCE_DENIED');await admit(c);
   if(!read)attempted=true;
   const x=await c.query<{value:unknown}>('SELECT hft_stores_command.count_v1($1,$2::jsonb,$3::jsonb,$4::jsonb,$5) AS value',[read?'RECONCILE':'COUNT',JSON.stringify(a.payload),JSON.stringify(a.proof),JSON.stringify(a.actor),a.mac]);
   if(x.rows.length!==1)throw Error('HF121_READBACK_DENIED');
   if(!read)expected=checkedEmployeeCount(x.rows[0].value,a);
   if(!read)commitStarted=true;
   await c.query('COMMIT');began=false;return x.rows[0].value;
  }catch(err){
   if(began&&(read||!commitStarted)){try{await c.query('ROLLBACK');}catch{if(!read&&attempted)commitStarted=true;}}
   throw err;
  }finally{c.release(true);}
 }
 try{await transact(false);}catch(err){if(!commitStarted)throw err;}
 try{
  const recovered=await transact(true) as {state?:string;result?:unknown};
  if(recovered.state!=='COMMITTED_VERIFIED')throw Error('HF121_READBACK_UNCONFIRMED');
  const result=checkedEmployeeCount(recovered.result,a);
  if(expected&&JSON.stringify(expected)!==JSON.stringify(result))throw Error('HF121_READBACK_MISMATCH');
  return result;
 }catch{throw Error('HF121_COMMIT_UNCONFIRMED_NO_RETRY');}
}
export async function employeeCount(req:Request,e:Env,raw:unknown){
 if(!employeeCountProfileAdmitted(e)||(e.HFT_EMPLOYEE_COUNT_PG_PASSWORD??'').length<16||(e.HFT_EMPLOYEE_COUNT_PG_PASSWORD??'').length>4096)throw Error('HF121_PROFILE_DENIED');
 const a=prepareEmployeeCount(req,e,raw);assertEmployeeGatewayProfile(e);
 const pg=createRequire(import.meta.url)('pg') as {Pool:new(options:Record<string,unknown>)=>RoleSqlPool&{end():Promise<void>}};
 const pool=new pg.Pool({host:e.HFT_ROLE_PG_HOST,port:5432,database:e.HFT_ROLE_PG_DATABASE,user:login,password:e.HFT_EMPLOYEE_COUNT_PG_PASSWORD,ssl:{rejectUnauthorized:true,servername:e.HFT_ROLE_PG_HOST,ca:e.HFT_ROLE_PG_CA_PEM,minVersion:'TLSv1.2'},max:1,connectionTimeoutMillis:4000,statement_timeout:12000,allowExitOnIdle:true});
 try{return await executeEmployeeCount(()=>pool.connect(),a,async client=>{assertVerifiedLiveTls(client,e.HFT_ROLE_PG_HOST!,5432);const d=await admitEmployeeCountCatalog(client,e,{db:e.HFT_ROLE_PG_DATABASE!,oid:'16397',provider:true});if(d!==e.HFT_EMPLOYEE_COUNT_DEPENDENCY_SHA256)throw Error('HF121_DEPENDENCY_PIN_DENIED');});}
 finally{await pool.end();}
}
