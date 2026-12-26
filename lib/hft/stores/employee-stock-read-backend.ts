import {createHash} from 'node:crypto';
import {createRequire} from 'node:module';
import {assertEmployeeGatewayProfile} from '../live/employee-login-backend.ts';
import {assertVerifiedLiveTls} from '../live/live-tls.ts';
import {providerAdminOnly,providerCompatibleCatalog} from '../live/provider-crypto-admission.ts';
import {EMPLOYEE_FUNCTION_PINS} from '../live/employee-login-pins.ts';
import {stockReadProfileAdmitted} from '../live/employee-login-profile.ts';
import {checkOpsA2Readback} from '../persistence/ops-a2-stores-readback.ts';
import {literalUom} from '../domain/uom.ts';
import {STOCK_READ_BODY_PINS} from './employee-stock-read-pins.ts';
import {prepareEmployeeStockRead} from './employee-stock-read-proof.ts';
import type {RoleSqlClient,RoleSqlPool} from '../roles/role-postgres.ts';
type Env=Readonly<Record<string,string|undefined>>;
type Envelope=ReturnType<typeof prepareEmployeeStockRead>;
const login='hft_r1_stores_read_np_login',owner='hft_r1_posting_owner';
export async function admitEmployeeStockReadCatalog(c:RoleSqlClient,e:Env,target:{db:string;oid:string;provider:boolean}){
 const sql="SELECT current_database() AS db,(SELECT oid::text FROM pg_database WHERE datname=current_database()) AS oid,current_user AS actor,session_user AS login,current_setting('server_version_num') AS version,pg_is_in_recovery() AS replica,current_setting('session_replication_role') AS replication, (SELECT count(*)::int FROM pg_roles r WHERE r.rolname IN('"+login+"','"+owner+"') AND NOT(r.rolinherit OR r.rolsuper OR r.rolcreatedb OR r.rolcreaterole OR r.rolreplication OR r.rolbypassrls) AND r.rolcanlogin=(r.rolname='"+login+"') AND (CASE WHEN EXISTS(SELECT 1 FROM pg_namespace WHERE nspname='hft_crypto_native') THEN ("+providerAdminOnly('r')+") ELSE NOT EXISTS(SELECT 1 FROM pg_auth_members m WHERE m.member=r.oid) END)) AS roles,NOT has_database_privilege(current_user,current_database(),'CREATE') AND has_schema_privilege(current_user,'hft_stores_employee','USAGE') AND NOT has_schema_privilege(current_user,'hft_stores_employee','CREATE,USAGE WITH GRANT OPTION') AND NOT EXISTS(SELECT 1 FROM pg_namespace n WHERE left(n.nspname,3)<>'pg_' AND n.nspname<>'information_schema' AND (has_schema_privilege(current_user,n.oid,'CREATE') OR n.nspname IN('hft','hft_secret','hft_crypto','hft_employee_login','hft_app_roles') AND has_schema_privilege(current_user,n.oid,'USAGE'))) AS schema_safe, (SELECT count(*)::int FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace WHERE left(n.nspname,3)<>'pg_' AND n.nspname<>'information_schema' AND ((c.relkind IN('r','p','v','m','f') AND has_table_privilege(current_user,c.oid,'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER,MAINTAIN')) OR (c.relkind='S' AND has_sequence_privilege(current_user,c.oid,'SELECT,USAGE,UPDATE')))) AS relations,(SELECT count(*)::int FROM pg_attribute a JOIN pg_class c ON c.oid=a.attrelid JOIN pg_namespace n ON n.oid=c.relnamespace WHERE left(n.nspname,3)<>'pg_' AND n.nspname<>'information_schema' AND c.relkind IN('r','p','v','m','f') AND a.attnum>0 AND NOT a.attisdropped AND has_column_privilege(current_user,c.oid,a.attnum,'SELECT,INSERT,UPDATE,REFERENCES')) AS columns,(SELECT count(*)::int FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE left(n.nspname,3)<>'pg_' AND n.nspname<>'information_schema' AND p.oid<>'hft_stores_employee.read_v1(text,jsonb,jsonb,jsonb,text)'::regprocedure AND has_function_privilege(current_user,p.oid,'EXECUTE')) AS other_functions";
 const {rows}=await c.query(providerCompatibleCatalog(sql,e,[{alias:'p',anchor:"has_function_privilege(current_user,p.oid,'EXECUTE')"}]));
 const x=rows[0];if(rows.length!==1||x.db!==target.db||x.oid!==target.oid||x.actor!==login||x.login!==login||x.version!=='180007'||x.replica!==false||x.replication!=='origin'||x.roles!==2||x.schema_safe!==true||x.relations!==0||x.columns!==0||x.other_functions!==0||x.crypto_safe!==true||(target.provider&&(x.crypto_present!==true||x.secret_safe!==true)))throw Error('HF120_GATEWAY_CATALOG_DENIED');
 const {rows:deps}=await c.query("SELECT n.nspname||'.'||p.proname AS name,p.prosrc AS body,oidvectortypes(p.proargtypes) AS args,p.proconfig AS config,p.prosecdef AS definer,p.provolatile AS volatility,pg_get_userbyid(p.proowner) AS owner,coalesce(p.proacl::text,'') AS acl,has_function_privilege(current_user,p.oid,'EXECUTE') AS executable,has_function_privilege(current_user,p.oid,'EXECUTE WITH GRANT OPTION') AS grantable,EXISTS(SELECT 1 FROM aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) a WHERE a.grantee=0) AS public_access FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='hft_stores_employee' OR (n.nspname='hft' AND p.proname IN('ops_a2_read_authoritative_v2','ops_a2_verify_readproof_v2','ops_a2_assert_command_seal_v2','ops_a2_fact_v2','ops_a2_assert_outstanding_custody_census_v3','p2_length_prefixed_v1','format_signed_micro_v2')) OR (n.nspname='hft_employee_login' AND p.proname='employee_login_context_v1') ORDER BY 1");
 if(deps.length!==9||new Set(deps.map(d=>d.name)).size!==9||deps.some(d=>d.grantable!==false||d.public_access!==false||d.executable!==(d.name==='hft_stores_employee.read_v1')))throw Error('HF120_DEPENDENCY_ACL_DENIED');
 for(const [name,body] of Object.entries(STOCK_READ_BODY_PINS)){const d=deps.find(row=>row.name===name);if(!d||d.body!==body||JSON.stringify(d.config)!=='["search_path=pg_catalog, pg_temp"]'||(name!=='hft.ops_a2_verify_readproof_v2'&&(d.owner!==owner||d.definer!==true)))throw Error('HF120_NATIVE_BODY_DENIED');}
 const ctx=deps.find(d=>d.name==='hft_employee_login.employee_login_context_v1');
 if(!ctx||typeof ctx.body!=='string'||ctx.owner!=='hft_r1_employee_login_owner'||ctx.definer!==true||createHash('sha256').update(ctx.body).digest('hex')!==EMPLOYEE_FUNCTION_PINS.employee_login_context_v1.sha256)throw Error('HF120_EMPLOYEE_CONTEXT_DENIED');
 const gate=deps.find(d=>d.name==='hft_stores_employee.read_v1');
 if(!gate||gate.args!=='text, jsonb, jsonb, jsonb, text'||gate.volatility!=='v')throw Error('HF120_GATEWAY_BODY_DENIED');
 return createHash('sha256').update(JSON.stringify(deps)).digest('hex');
}
export async function executeEmployeeStockReadOnConnection(c:RoleSqlClient,a:Envelope,admit:()=>Promise<void>){
 let begun=false;
 try{
  await admit();await c.query("SET lock_timeout='2500ms'");
  const lock=await c.query<{pid:number}>('SELECT pg_advisory_lock(1212568624,77),pg_backend_pid() AS pid');const pid=lock.rows[0]?.pid;
  if(lock.rows.length!==1||!Number.isSafeInteger(pid))throw Error('HF120_FENCE_DENIED');
  const begin=async(read:boolean)=>{await c.query(read?'BEGIN ISOLATION LEVEL REPEATABLE READ READ ONLY':'BEGIN ISOLATION LEVEL SERIALIZABLE');begun=true;
   const held=await c.query<{ok:boolean}>("SELECT pg_backend_pid()=$1 AND EXISTS(SELECT 1 FROM pg_locks WHERE locktype='advisory' AND pid=pg_backend_pid() AND database=(SELECT oid FROM pg_database WHERE datname=current_database()) AND classid=1212568624::oid AND objid=77::oid AND objsubid=2 AND mode='ExclusiveLock' AND granted) AS ok",[pid]);
   if(held.rows.length!==1||held.rows[0].ok!==true||a.expiresAt<=Date.now()/1000)throw Error('HF120_FENCE_DENIED');await admit();};
  const invoke=async(mode:string)=>{const out=await c.query<{value:Record<string,unknown>}>('SELECT hft_stores_employee.read_v1($1,$2::jsonb,$3::jsonb,$4::jsonb,$5) AS value',[mode,JSON.stringify(a.payload),JSON.stringify(a.proof),JSON.stringify(a.actor),a.mac]);if(out.rows.length!==1||!out.rows[0].value)throw Error('HF120_READBACK_DENIED');return out.rows[0].value;};
  await begin(false);if((await invoke('OPEN_READ')).state!=='SESSION_ADMITTED')throw Error('HF120_SESSION_DENIED');
  await c.query('COMMIT');begun=false;await begin(true);
  const checked=checkOpsA2Readback(await invoke('READ'),a.payload);
  if(checked.nextCursor!==''||a.expiresAt<=Date.now()/1000)throw Error('HF120_READBACK_DENIED');
  const rows=checked.rows.map(row=>({...row,uom:literalUom((row as unknown as Record<string,unknown>).uom,'HF120_UOM_DENIED')}));
  await c.query('COMMIT');begun=false;return {state:'AUTHORITATIVE_READ',intent:checked.intent,sourceEpoch:checked.sourceEpoch,rows,durable:true,synthetic:false,stockChanged:false};
 }catch(err){if(begun)try{await c.query('ROLLBACK');}catch{/* discard connection */}throw err;}
}
export async function employeeStockRead(req:Request,e:Env,raw:unknown){
 if(!stockReadProfileAdmitted(e)||(e.HFT_EMPLOYEE_STOCK_READ_PG_PASSWORD??'').length<16||(e.HFT_EMPLOYEE_STOCK_READ_PG_PASSWORD??'').length>4096)throw Error('HF120_PROFILE_DENIED');
 const a=prepareEmployeeStockRead(req,e,raw);assertEmployeeGatewayProfile(e);
 const pg=createRequire(import.meta.url)('pg') as {Pool:new(options:Record<string,unknown>)=>RoleSqlPool&{end():Promise<void>}};
 const pool=new pg.Pool({host:e.HFT_ROLE_PG_HOST,port:5432,database:e.HFT_ROLE_PG_DATABASE,user:login,password:e.HFT_EMPLOYEE_STOCK_READ_PG_PASSWORD,ssl:{rejectUnauthorized:true,servername:e.HFT_ROLE_PG_HOST,ca:e.HFT_ROLE_PG_CA_PEM,minVersion:'TLSv1.2'},max:1,connectionTimeoutMillis:4000,statement_timeout:12000,allowExitOnIdle:true});
 let c:RoleSqlClient|undefined;
 try{c=await pool.connect();const client=c;return await executeEmployeeStockReadOnConnection(client,a,async()=>{assertVerifiedLiveTls(client,e.HFT_ROLE_PG_HOST!,5432);const d=await admitEmployeeStockReadCatalog(client,e,{db:e.HFT_ROLE_PG_DATABASE!,oid:'16397',provider:true});if(d!==e.HFT_EMPLOYEE_STOCK_READ_DEPENDENCY_SHA256)throw Error('HF120_DEPENDENCY_PIN_DENIED');});}
 finally{c?.release(true);await pool.end();}
}
