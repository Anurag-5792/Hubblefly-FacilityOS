/** HF098 dedicated read-only canonical MIS connector. No stock permission,
 * no writer, no ambient pool or identity fallback. Installation is separate.
 */
import {createRequire} from 'node:module';
import {createHash} from 'node:crypto';
import {assertEmployeeGatewayProfile,currentEmployee} from '../live/employee-login-backend.ts';
import {employeeAccess,type EmployeeLoginContext} from '../live/employee-login-core.ts';
import {readEmployeeSession} from '../live/employee-login-session.ts';
import {employeeMisRequirementsProfileAdmitted} from '../live/employee-login-profile.ts';
import {providerAdminOnly,providerCompatibleCatalog} from '../live/provider-crypto-admission.ts';
import {assertVerifiedLiveTls} from '../live/live-tls.ts';
import {assertRoleBackendProfile,rolePoolOptions,type RoleBackendEnv,type ManagedRolePool} from '../roles/role-backend.ts';
import {hostedOperatorMode} from '../roles/hosted-operator-profile.ts';
import type {RoleSqlClient} from '../roles/role-postgres.ts';
import {assertVerifiedRequestOperator,type VerifiedRequestOperator} from '../security/verified-request.ts';
import {sameScope,type Scope} from '../roles/role-assignment.ts';
import {misRequirementsConfigured,MIS_READER_LOGIN,MIS_READER_OWNER} from './mis-profile.ts';
import {parseRequirementsCatalog,calculateRequirements,type RequirementsCatalog} from './requirements.ts';
import {assertPortfolioCatalog,parsePortfolioSelection,portfolioDemand,type PortfolioSelection} from './portfolio-demand.ts';

const readSig='hft.planning_requirements_read_v1(text,text,text,text,text,text,uuid)';
const actionSig='hft.planning_action_allowed_v1(text,text,text,text,text,text,text)';
const reads=['hft.employee','hft.legal_entity','hft.site','hft.warehouse','hft.item','hft.item_version_catalog',
 'hft_app_roles.identity_binding','hft_app_roles.scope_lock','hft.planning_action_event','hft.planning_bom_decision',
 'hft.planning_effective_interval_v1','hft.planning_drone_model','hft.planning_bom_subject','hft.planning_bom_revision',
 'hft.planning_bom_applicability','hft.planning_bom_line'];
const sha=/^[0-9a-f]{64}$/;
export function assertMisRequirementsProfile(e:RoleBackendEnv){
 hostedOperatorMode(e);assertRoleBackendProfile(e);
 const pwd=e.HFT_MIS_PG_PASSWORD||'';
 if(!misRequirementsConfigured(e)||pwd.length<16||pwd.length>4096||pwd===e.HFT_ROLE_PG_PASSWORD||
 pwd===e.HFT_STORES_PG_PASSWORD||e.HFT_ROLE_PG_HOST!=='ep-hidden-fire-b324s21q.c-4.ap-southeast-1.aws.neon.tech'||
 e.HFT_ROLE_PG_PORT!=='5432'||!sha.test(e.HFT_MIS_VIEW_SHA256||'')||e.HFT_MIS_VIEW_SHA256==='0'.repeat(64))
  throw Error('MIS_REQUIREMENTS_BACKEND_NOT_ADMITTED');
}
export function openMisReadPool(e:RoleBackendEnv):ManagedRolePool{
 assertMisRequirementsProfile(e);
 const pg=createRequire(import.meta.url)('pg') as {Pool:new(o:Record<string,unknown>)=>ManagedRolePool};
 return new pg.Pool({...rolePoolOptions(e),user:MIS_READER_LOGIN,password:e.HFT_MIS_PG_PASSWORD,
  application_name:'hft-098-mis-requirements-readonly',max:1,statement_timeout:12000});
}
export const MIS_READER_CATALOG_SQL=String.raw` 
WITH runtime AS (SELECT * FROM pg_roles WHERE rolname=current_user),
 owner_role AS (SELECT * FROM pg_roles WHERE rolname=$1),
 rfn AS (SELECT * FROM pg_proc WHERE oid=to_regprocedure($2)),
 afn AS (SELECT * FROM pg_proc WHERE oid=to_regprocedure($3)),
 user_ns AS (SELECT * FROM pg_namespace WHERE nspname!~'^pg_' AND nspname<>'information_schema'),
 rels AS (SELECT c.*,n.nspname FROM pg_class c JOIN user_ns n ON n.oid=c.relnamespace WHERE c.relkind IN('r','p','v','m','f','S')),
 funcs AS (SELECT p.* FROM pg_proc p JOIN user_ns n ON n.oid=p.pronamespace)
SELECT current_database() db,session_user login,current_user active_role,
 (SELECT oid::text FROM pg_database WHERE datname=current_database()) db_oid,
 current_setting('server_version_num') pg_version,pg_is_in_recovery() replica,
 current_setting('session_replication_role') replication_mode,
 (SELECT count(*)::int FROM runtime r WHERE r.rolcanlogin AND NOT(r.rolsuper OR r.rolcreaterole OR r.rolcreatedb OR r.rolreplication OR r.rolbypassrls OR r.rolinherit)) runtime_ok,
 (SELECT count(*)::int FROM owner_role r WHERE NOT(r.rolcanlogin OR r.rolsuper OR r.rolcreaterole OR r.rolcreatedb OR r.rolreplication OR r.rolbypassrls OR r.rolinherit)) owner_ok,
 (SELECT count(*)::int FROM pg_auth_members m WHERE m.member IN((SELECT oid FROM runtime),(SELECT oid FROM owner_role))
 OR (m.roleid IN((SELECT oid FROM runtime),(SELECT oid FROM owner_role)) AND (m.set_option OR m.inherit_option))) membership_count,
 has_database_privilege(current_user,current_database(),'CREATE,TEMP,CONNECT WITH GRANT OPTION') runtime_db_extra,
 (SELECT has_database_privilege(o.oid,current_database(),'CREATE,TEMP,CONNECT WITH GRANT OPTION') FROM owner_role o) owner_db_extra,
 (SELECT count(*)::int FROM user_ns n WHERE has_schema_privilege(current_user,n.oid,'CREATE')
 OR (n.nspname<>'hft' AND n.nspname<>'public' AND has_schema_privilege(current_user,n.oid,'USAGE'))) runtime_schema_extra,
 (SELECT count(*)::int FROM user_ns n CROSS JOIN owner_role o WHERE has_schema_privilege(o.oid,n.oid,'CREATE')
 OR (n.nspname NOT IN('hft','hft_app_roles','public') AND has_schema_privilege(o.oid,n.oid,'USAGE'))) owner_schema_extra,
 (SELECT count(*)::int FROM rels c WHERE c.relowner=(SELECT oid FROM runtime) OR CASE WHEN c.relkind='S'
 THEN has_sequence_privilege(current_user,c.oid,'USAGE,SELECT,UPDATE')
 ELSE has_table_privilege(current_user,c.oid,'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER,MAINTAIN')
 OR has_any_column_privilege(current_user,c.oid,'SELECT,INSERT,UPDATE,REFERENCES') END) runtime_rel_extra,
 (SELECT count(*)::int FROM rels c CROSS JOIN owner_role o WHERE c.relowner=o.oid OR CASE WHEN c.relkind='S'
 THEN has_sequence_privilege(o.oid,c.oid,'USAGE,SELECT,UPDATE')
 ELSE has_table_privilege(o.oid,c.oid,'INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER,MAINTAIN,SELECT WITH GRANT OPTION')
 OR has_any_column_privilege(o.oid,c.oid,'INSERT,UPDATE,REFERENCES,SELECT WITH GRANT OPTION')
 OR (has_any_column_privilege(o.oid,c.oid,'SELECT') AND NOT (c.nspname||'.'||c.relname=ANY($4::text[]))) END) owner_rel_extra,
 (SELECT count(*)::int FROM rels c CROSS JOIN owner_role o WHERE c.nspname||'.'||c.relname=ANY($4::text[]) AND has_table_privilege(o.oid,c.oid,'SELECT')) owner_read_count,
 (SELECT count(*)::int FROM funcs f WHERE f.oid IS DISTINCT FROM (SELECT oid FROM rfn) AND
  (has_function_privilege(current_user,f.oid,'EXECUTE') OR f.proowner=(SELECT oid FROM runtime))) runtime_fn_extra,
 (SELECT count(*)::int FROM funcs f CROSS JOIN owner_role o WHERE f.oid NOT IN((SELECT oid FROM rfn),(SELECT oid FROM afn))
  AND (has_function_privilege(o.oid,f.oid,'EXECUTE') OR f.proowner=o.oid)) owner_fn_extra,
 (SELECT count(*)::int FROM rfn f JOIN owner_role o ON o.oid=f.proowner WHERE f.prosecdef AND f.provolatile='v' AND f.prokind='f'
  AND f.prorettype='jsonb'::regtype AND NOT f.proretset AND f.pronargs=7 AND f.proconfig=ARRAY['search_path=pg_catalog, pg_temp']
  AND f.prolang=(SELECT oid FROM pg_language WHERE lanname='plpgsql')
  AND encode(sha256(convert_to(f.prosrc,'UTF8')),'hex')=$5
  AND has_function_privilege(current_user,f.oid,'EXECUTE') AND NOT has_function_privilege(current_user,f.oid,'EXECUTE WITH GRANT OPTION')) reader_fn_ok,
 (SELECT count(*)::int FROM afn f CROSS JOIN owner_role o WHERE NOT f.prosecdef AND f.provolatile='v' AND f.prokind='f'
  AND f.prorettype='boolean'::regtype AND NOT f.proretset AND f.pronargs=7 AND f.proconfig=ARRAY['search_path=pg_catalog, pg_temp']
  AND f.prolang=(SELECT oid FROM pg_language WHERE lanname='sql')
  AND encode(sha256(convert_to(f.prosrc,'UTF8')),'hex')=$6
  AND has_function_privilege(o.oid,f.oid,'EXECUTE') AND NOT has_function_privilege(o.oid,f.oid,'EXECUTE WITH GRANT OPTION')) action_fn_ok,
 (SELECT count(*)::int FROM rels c WHERE c.nspname='hft' AND c.relname='planning_effective_interval_v1' AND c.relkind='v'
  AND c.reloptions=ARRAY['security_invoker=true']::text[] AND encode(sha256(convert_to(pg_get_viewdef(c.oid,true),'UTF8')),'hex')=$7) interval_view_ok,
 (SELECT count(*)::int FROM pg_trigger t JOIN pg_proc p ON p.oid=t.tgfoid JOIN rels c ON c.oid=t.tgrelid
  WHERE c.nspname='hft' AND c.relname='planning_action_event' AND t.tgname='planning_action_fence' AND t.tgenabled='A'
  AND t.tgtype=7 AND t.tgqual IS NULL AND t.tgnargs=0 AND NOT p.prosecdef
  AND p.proconfig=ARRAY['search_path=pg_catalog, pg_temp'] AND encode(sha256(convert_to(p.prosrc,'UTF8')),'hex')=$8) action_fence_ok
`;
function catalogArguments(e:RoleBackendEnv){return [MIS_READER_OWNER,readSig,actionSig,reads,
  e.HFT_MIS_READER_BODY_SHA256,e.HFT_MIS_ACTION_BODY_SHA256,e.HFT_MIS_VIEW_SHA256,'9ca99043f2c17378aa7451d85b01ed69b4f4d54f160a746d32506421a2644668'];}
function assertCatalogRows(r:{rows:Record<string,unknown>[]},target:{db:string;oid:string}){
 const v=r.rows[0];
 if(r.rows.length!==1||!v||v.db!==target.db||v.db_oid!==target.oid||v.login!==MIS_READER_LOGIN||v.active_role!==v.login||
 v.pg_version!=='180007'||v.replica!==false||v.replication_mode!=='origin'||v.runtime_ok!==1||v.owner_ok!==1||
 v.membership_count!==0||v.runtime_db_extra!==false||v.owner_db_extra!==false||v.runtime_schema_extra!==0||v.owner_schema_extra!==0||
 v.runtime_rel_extra!==0||v.owner_rel_extra!==0||v.owner_read_count!==reads.length||v.runtime_fn_extra!==0||v.owner_fn_extra!==0||
 v.reader_fn_ok!==1||v.action_fn_ok!==1||v.interval_view_ok!==1||v.action_fence_ok!==1)
  throw Error('MIS_READER_CATALOG_NOT_ADMITTED');
}
export async function assertMisReaderConnection(c:RoleSqlClient,e:RoleBackendEnv){
 assertMisRequirementsProfile(e);
 assertVerifiedLiveTls(c,e.HFT_ROLE_PG_HOST!,Number(e.HFT_ROLE_PG_PORT));
 assertCatalogRows(await c.query<Record<string,unknown>>(MIS_READER_CATALOG_SQL,catalogArguments(e)),{db:e.HFT_ROLE_PG_DATABASE!,oid:'16397'});
}
export const MIS_READ_SQL='SELECT hft.planning_requirements_read_v1($1,$2,$3,$4,$5,$6,$7::uuid) AS data';
function params(actor:VerifiedRequestOperator,scope:Scope,model:string|null){
 assertVerifiedRequestOperator(actor,scope);
 if(!actor.canonicalEmployeeId||!actor.canonicalPersonId||!actor.hostedOperatorContext)throw Error('MIS_CANONICAL_ACTOR_REQUIRED');
 return [scope.legalEntityId,scope.siteId,scope.warehouseId,actor.subject,actor.canonicalEmployeeId,actor.canonicalPersonId,model];
}
async function read(c:RoleSqlClient,actor:VerifiedRequestOperator,scope:Scope,model:string|null){
 const r=await c.query<{data:unknown}>(MIS_READ_SQL,params(actor,scope,model));
 assertVerifiedRequestOperator(actor,scope);
 if(r.rows.length!==1)throw Error('MIS_SOURCE_UNAVAILABLE');return r.rows[0].data;
}
export type MisInput={intent:'CONTEXT'}|{intent:'OVERVIEW';scope:Scope}|{intent:'REQUIREMENTS';scope:Scope;modelId:string;units:number}|{intent:'PORTFOLIO';scope:Scope;catalogEpoch:string;selection:PortfolioSelection[]};
async function evaluateMisQuery(c:RoleSqlClient,input:MisInput,scope:VerifiedRequestOperator['scope'],contextId:string,expiresAt:number,readRaw:(scope:Scope,model:string|null)=>Promise<unknown>){
 const actor={scope,hostedOperatorContext:contextId,expiresAt};
  let result:unknown;
  if(input.intent==='CONTEXT'){
   const scopes:RequirementsCatalog[]=[];
   for(const warehouseId of actor.scope.warehouseIds){
    const scope={legalEntityId:actor.scope.legalEntityId,siteId:actor.scope.siteId,warehouseId};
    await c.query('SAVEPOINT mis_scope');
    try{scopes.push(parseRequirementsCatalog(await readRaw(scope,null),scope));await c.query('RELEASE SAVEPOINT mis_scope');}
    catch(e){
     await c.query('ROLLBACK TO SAVEPOINT mis_scope');await c.query('RELEASE SAVEPOINT mis_scope');
     if((e as {code?:string}).code!=='42501')throw e;
    }
   }
   if(!scopes.length)throw Object.assign(Error('MIS_SCOPE_DENIED'),{code:'42501'});
   result={state:'MIS_CONTEXT',contextId:actor.hostedOperatorContext,expiresAt:actor.expiresAt,
    scopes:scopes.map(x=>({scope:x.scope,scopeName:x.scopeName})),stockAdmitted:false};
  }else if(input.intent==='PORTFOLIO'){
   // The admitted native reader holds its shared role-operation fence for this
   // read-only transaction. Recheck each model and catalog; effective-date
   // changes or revised approval evidence invalidate the entire result.
   const selected=parsePortfolioSelection(input.selection);
   const first=parseRequirementsCatalog(await readRaw(input.scope,null),input.scope);
   assertPortfolioCatalog(input.catalogEpoch,first,first);
   for(const pick of selected)if(!first.models.some(m=>m.id===pick.modelId&&m.revisionId===pick.revisionId))throw Error('MIS_PORTFOLIO_MODEL_CHANGED');
   const initial=[],fresh=[];
   for(const pick of selected)initial.push(calculateRequirements(await readRaw(input.scope,pick.modelId),input.scope,pick.modelId,pick.units));
   for(const pick of selected)fresh.push(calculateRequirements(await readRaw(input.scope,pick.modelId),input.scope,pick.modelId,pick.units));
   const closing=parseRequirementsCatalog(await readRaw(input.scope,null),input.scope);
   result=portfolioDemand(first,selected,initial,fresh,closing);
  }else{
   const raw=await readRaw(input.scope,input.intent==='REQUIREMENTS'?input.modelId:null);
   result=input.intent==='OVERVIEW'?parseRequirementsCatalog(raw,input.scope):calculateRequirements(raw,input.scope,input.modelId,input.units);
   if(!sameScope((result as {scope:Scope}).scope,input.scope))throw Error('MIS_SOURCE_SCOPE_DENIED');
  }

 return result;
}
export async function executeMisRead(pool:ManagedRolePool,env:RoleBackendEnv,actor:VerifiedRequestOperator,input:MisInput){
 const c=await pool.connect();let began=false,discard=false;
 try{
  await assertMisReaderConnection(c,env);
  await c.query('BEGIN ISOLATION LEVEL READ COMMITTED READ ONLY');began=true;
  await c.query('SET LOCAL search_path=pg_catalog,pg_temp');
  const result=await evaluateMisQuery(c,input,actor.scope,actor.hostedOperatorContext!,actor.expiresAt,(scope,model)=>read(c,actor,scope,model));
  if(actor.expiresAt<=Date.now()/1000)throw Error('MIS_SESSION_EXPIRED');
  await c.query('COMMIT');began=false;
  if(actor.expiresAt<=Date.now()/1000)throw Error('MIS_SESSION_EXPIRED');
  return result;
 }catch(e){if(began)try{await c.query('ROLLBACK');}catch{discard=true;}else discard=true;throw e;}
 finally{c.release(discard);}
}

/** HF130: same canonical MIS reader with the admitted HF101 employee session.
 * No legacy operator profile, new role grant, planning writer or stock permission. */
export function assertEmployeeMisProfile(e:RoleBackendEnv){
 if(!employeeMisRequirementsProfileAdmitted(e))throw Error('MIS_EMPLOYEE_PROFILE_NOT_ADMITTED');
 assertEmployeeGatewayProfile(e);
 const pwd=e.HFT_MIS_PG_PASSWORD??'';
 if(pwd.length<16||pwd.length>4096||[e.HFT_ROLE_PG_PASSWORD,e.HFT_EMPLOYEE_LOGIN_PG_PASSWORD,e.HFT_STORES_PG_PASSWORD].includes(pwd))throw Error('MIS_EMPLOYEE_READER_NOT_ADMITTED');
}
function employeeMisCatalogSql(e:RoleBackendEnv,provider:boolean){
 if(!provider)return MIS_READER_CATALOG_SQL;
 const anchor="(SELECT count(*)::int FROM pg_auth_members m WHERE m.member IN((SELECT oid FROM runtime),(SELECT oid FROM owner_role))\n OR (m.roleid IN((SELECT oid FROM runtime),(SELECT oid FROM owner_role)) AND (m.set_option OR m.inherit_option))) membership_count";
 if(MIS_READER_CATALOG_SQL.split(anchor).length!==2)throw Error('MIS_MEMBERSHIP_CENSUS_DRIFT');
 const sql=MIS_READER_CATALOG_SQL.replace(anchor,"(SELECT count(*)::int FROM pg_roles r WHERE r.oid IN((SELECT oid FROM runtime),(SELECT oid FROM owner_role)) AND NOT("+providerAdminOnly('r')+")) membership_count");
 return providerCompatibleCatalog(sql,e,[
  {alias:'f',anchor:"(has_function_privilege(current_user,f.oid,'EXECUTE') OR f.proowner=(SELECT oid FROM runtime))"},
  {alias:'f',anchor:"(has_function_privilege(o.oid,f.oid,'EXECUTE') OR f.proowner=o.oid)"}
 ]);
}
export async function admitEmployeeMisCatalog(c:RoleSqlClient,e:RoleBackendEnv,target:{db:string;oid:string;provider:boolean}){
 const result=await c.query<Record<string,unknown>>(employeeMisCatalogSql(e,target.provider),catalogArguments(e));
 assertCatalogRows(result,target);
 if(target.provider&&(result.rows[0].crypto_safe!==true||result.rows[0].crypto_present!==true||result.rows[0].secret_safe!==true))throw Error('MIS_PROVIDER_CENSUS_DENIED');
 const extra=await c.query<{public_exec:number;count:number}>("SELECT count(*)::int AS count,count(*) FILTER(WHERE EXISTS(SELECT 1 FROM aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) a WHERE a.grantee=0 AND a.privilege_type='EXECUTE'))::int AS public_exec FROM pg_proc p WHERE p.oid IN(to_regprocedure($1),to_regprocedure($2))",[readSig,actionSig]);
 if(extra.rows.length!==1||extra.rows[0].count!==2||extra.rows[0].public_exec!==0)throw Error('MIS_PUBLIC_EXECUTE_DENIED');
}
type EmployeeSession=ReturnType<typeof readEmployeeSession>;
function employeeMisIdentity(a:EmployeeSession,c:EmployeeLoginContext){
 if(a.legalEntityId!==c.legalEntityId||a.siteId!==c.siteId||a.subject!==c.subject||a.personId!==c.personId||a.employeeId!==c.employeeId||a.loginVersion!==c.loginVersion||a.employeeVersion!==c.employeeVersion||a.exp<=Date.now()/1000)throw Error('MIS_EMPLOYEE_SESSION_DENIED');
 const warehouseIds=employeeAccess(c,new Date().toISOString()).scopes.map(x=>x.warehouseId).sort();
 if(!warehouseIds.length||warehouseIds.length>32)throw Object.assign(Error('MIS_SCOPE_DENIED'),{code:'42501'});
 const contextId=createHash('sha256').update(JSON.stringify(['HF130-MIS',a.jti,a.subject,a.personId,a.employeeId,a.legalEntityId,a.siteId,a.loginVersion,a.employeeVersion,a.exp,warehouseIds])).digest('hex');
 return {scope:{legalEntityId:a.legalEntityId,siteId:a.siteId,warehouseIds},contextId};
}
/** All requests use a fresh, authenticated employee cookie; the shared role
 * fence spans the fresh HF101 context and native planning action checks. The
 * reader connection is discarded to release its session lock, never reused. */
export async function executeEmployeeMisReadOnConnection(c:RoleSqlClient,a:EmployeeSession,input:MisInput,supplied:string|null,admit:()=>Promise<void>,freshEmployee:()=>Promise<EmployeeLoginContext>){
 let began=false;
 try{
  await admit();await c.query("SET lock_timeout='2500ms'");
  const lock=await c.query<{pid:number}>('SELECT pg_advisory_lock_shared(1212568624,77),pg_backend_pid() AS pid');
  const pid=lock.rows[0]?.pid;if(lock.rows.length!==1||!Number.isSafeInteger(pid))throw Error('MIS_EMPLOYEE_FENCE_DENIED');
  await c.query('BEGIN ISOLATION LEVEL REPEATABLE READ READ ONLY');began=true;
  const held=await c.query<{pid:number;held:boolean}>("SELECT pg_backend_pid() AS pid,EXISTS(SELECT 1 FROM pg_locks WHERE locktype='advisory' AND database=(SELECT oid FROM pg_database WHERE datname=current_database()) AND pid=pg_backend_pid() AND classid=1212568624::oid AND objid=77::oid AND objsubid=2 AND mode='ShareLock' AND granted) AS held");
  if(held.rows.length!==1||held.rows[0].pid!==pid||held.rows[0].held!==true)throw Error('MIS_EMPLOYEE_FENCE_DENIED');
  await admit();
  const {scope,contextId}=employeeMisIdentity(a,await freshEmployee());
  if(supplied!==contextId&&!(supplied===null&&input.intent==='CONTEXT'))throw Error('MIS_CONTEXT_CHANGED');
  async function readRaw(s:Scope,model:string|null){
   if(a.exp<=Date.now()/1000)throw Error('MIS_EMPLOYEE_SESSION_DENIED');
   if(s.legalEntityId!==scope.legalEntityId||s.siteId!==scope.siteId||!scope.warehouseIds.includes(s.warehouseId))throw Object.assign(Error('MIS_SCOPE_DENIED'),{code:'42501'});
   const r=await c.query<{data:unknown}>(MIS_READ_SQL,[s.legalEntityId,s.siteId,s.warehouseId,a.subject,a.employeeId,a.personId,model]);
   if(r.rows.length!==1||a.exp<=Date.now()/1000)throw Error('MIS_EMPLOYEE_READ_DENIED');return r.rows[0].data;
  }
  const result=await evaluateMisQuery(c,input,scope,contextId,a.exp,readRaw);
  if(a.exp<=Date.now()/1000)throw Error('MIS_EMPLOYEE_SESSION_DENIED');
  await c.query('COMMIT');began=false;
  if(a.exp<=Date.now()/1000)throw Error('MIS_EMPLOYEE_SESSION_DENIED');return result;
 }catch(e){if(began)try{await c.query('ROLLBACK');}catch{/* connection discarded */}throw e;}
 finally{c.release(true);}
}
export async function executeEmployeeMisRead(req:Request,e:RoleBackendEnv,input:MisInput){
 assertEmployeeMisProfile(e);
 const a=readEmployeeSession(req,e);
 const pg=createRequire(import.meta.url)('pg') as {Pool:new(o:Record<string,unknown>)=>ManagedRolePool};
 const pool=new pg.Pool({host:e.HFT_ROLE_PG_HOST,port:5432,database:e.HFT_ROLE_PG_DATABASE,user:MIS_READER_LOGIN,password:e.HFT_MIS_PG_PASSWORD,ssl:{rejectUnauthorized:true,servername:e.HFT_ROLE_PG_HOST,ca:e.HFT_ROLE_PG_CA_PEM,minVersion:'TLSv1.2'},max:1,connectionTimeoutMillis:4000,statement_timeout:12000,allowExitOnIdle:true});
 try{const c=await pool.connect();return await executeEmployeeMisReadOnConnection(c,a,input,req.headers.get('x-hft-operator-context'),async()=>{assertVerifiedLiveTls(c,e.HFT_ROLE_PG_HOST!,5432);await admitEmployeeMisCatalog(c,e,{db:e.HFT_ROLE_PG_DATABASE!,oid:'16397',provider:true});},()=>currentEmployee(e,a));}
 finally{await pool.end();}
}
