import {warmPgPool,cleanReadConnection,catalogSnapshot} from './warm-pg.ts';
import {createHash} from 'node:crypto';
import {phase1DirectProfileAdmitted} from './employee-login-profile.ts';
import {assertEmployeeGatewayProfile} from './employee-login-backend.ts';
import {assertVerifiedLiveTls} from './live-tls.ts';
import {providerCompatibleCatalog,providerAdminOnly} from './provider-crypto-admission.ts';
import {readEmployeeSession} from './employee-login-session.ts';
import {EMPLOYEE_FUNCTION_PINS} from './employee-login-pins.ts';
import {PHASE1_DIRECT_BODY,STOCK_VERSION_TRANSITION_BODY,STOCK_VERSION_AUDIT_BODY,PLANNING_DRAFT_BODY,PLANNING_REQUIREMENTS_BODY,PLANNING_WRITE_BODY,PLANNING_READ_BODY,ROLE_EVENT_CANONICAL_BODY,CREATE_WAREHOUSE_BODY,VERSION_RETIRABLE_BODY,LOCATION_PARENT_BODY,LOCATION_UNUSED_BODY} from './phase1-direct-pin.ts';
import {parsePhase1Command,type DirectCommand} from './phase1-direct-contract.ts';
import type {RoleSqlPool,RoleSqlClient} from '../roles/role-postgres.ts';
type Env=Readonly<Record<string,string|undefined>>;
type Session=ReturnType<typeof readEmployeeSession>;
const login='hft_r1_phase1_np_login',owner='hft_r1_phase1_owner';
const contextArgs='text, text, text, text, bigint, bigint';
const dispatchSig='hft_phase1.dispatch_v1(jsonb,jsonb)';
const planningTables="'hft.planning_drone_model','hft.planning_bom_subject','hft.planning_bom_revision','hft.planning_bom_applicability','hft.planning_bom_line','hft.planning_draft_request','hft.planning_drone_label_revision','hft.planning_bom_activation'";
const wholeInsertRelations="'hft.employee_revision',"+planningTables;
const selectRelations="'hft_phase1_inventory.dispatch_receipt_v1','hft.employee','hft.legal_entity','hft.site','hft.warehouse','hft.employee_custody','hft.item','hft.supplier','hft_app_roles.scope_lock','hft_app_roles.assignment','hft_app_roles.assignment_event','hft_employee_login.employee_login_registration','hft.item_version_catalog','hft.location','hft.stock_account','hft.stock_hold','hft_app_roles.identity_binding','hft.planning_current_drone_v1','hft.planning_effective_interval_v1','hft.serial_registry','hft.supplier_invoice_line',"+planningTables;
const insertColumns:Record<string,string[]>={
 'hft.legal_entity':['id','name'],
 'hft.site':['legal_entity_id','id','name','active'],
 'hft.employee':['legal_entity_id','employee_id','site_id','full_name','department','designation','active'],
 'hft_app_roles.identity_binding':['subject','legal_entity_id','employee_id','person_id','active'],
 'hft_employee_login.employee_login_registration':['legal_entity_id','employee_id','subject','person_id','email'],
 'hft_employee_login.employee_login_event':['legal_entity_id','employee_id','version','action','actor_subject','reason','new_email'],
 'hft.item':['legal_entity_id','item_code','description','uom','control_type'],
 'hft.supplier':['legal_entity_id','supplier_id','legal_name'],
 'hft.item_version_catalog':['legal_entity_id','item_code','version_code','state','created_by','identity_kind','phase1_creation_request_id','phase1_state_request_id'],
 'hft.location':['legal_entity_id','warehouse_id','location_id','parent_location_id','display_name'],
 'hft.warehouse':['legal_entity_id','warehouse_id','site_id','name'],
 'hft_app_roles.scope_lock':['legal_entity_id','site_id','warehouse_id'],
 'hft_app_roles.assignment':['legal_entity_id','site_id','warehouse_id','employee_id','revision','snapshot'],
 'hft_app_roles.assignment_event':['request_id','legal_entity_id','site_id','warehouse_id','employee_id','revision','event','event_sha256']
};
const updateColumns:Record<string,string[]>={'hft.employee':['full_name','department','designation','active','version','updated_at'],'hft.item':['description','version'],'hft.supplier':['legal_name','version'],'hft.item_version_catalog':['state','phase1_state_request_id'],'hft.location':['display_name','version','parent_location_id','active'],'hft.warehouse':['name','version']};
const tuples=(m:Record<string,string[]>)=>Object.entries(m).flatMap(([table,cols])=>cols.map(c=>"('"+table+"','"+c+"')")).join(',');
export function phase1CatalogSql(e:Env,provider:boolean){
 const roleFence=provider?providerAdminOnly('r'):"NOT EXISTS(SELECT 1 FROM pg_auth_members m WHERE m.member=r.oid OR m.roleid=r.oid OR m.grantor=r.oid)";
 const sql="SELECT current_database() db,(SELECT oid::text FROM pg_database WHERE datname=current_database()) oid,current_user actor,session_user login,current_setting('server_version_num') version,pg_is_in_recovery() replica,current_setting('session_replication_role') replication,"+
 "(SELECT count(*)::int FROM pg_roles r WHERE r.rolname IN('"+owner+"','"+login+"') AND r.rolcanlogin=(r.rolname='"+login+"') AND NOT(r.rolinherit OR r.rolsuper OR r.rolcreatedb OR r.rolcreaterole OR r.rolreplication OR r.rolbypassrls) AND ("+roleFence+")) roles,"+
 "NOT has_database_privilege(current_user,current_database(),'CREATE') AND NOT has_database_privilege('"+owner+"',current_database(),'CREATE') AND has_schema_privilege(current_user,'hft_phase1','USAGE') AND NOT has_schema_privilege(current_user,'hft_phase1','CREATE,USAGE WITH GRANT OPTION') AND NOT EXISTS(SELECT 1 FROM pg_namespace n WHERE left(n.nspname,3)<>'pg_' AND n.nspname<>'information_schema' AND (has_schema_privilege(current_user,n.oid,'CREATE') OR n.nspname NOT IN('public','hft_phase1') AND has_schema_privilege(current_user,n.oid,'USAGE') OR n.nspname<>'hft_phase1' AND has_schema_privilege('"+owner+"',n.oid,'CREATE'))) schema_safe,"+
 "(SELECT count(*)::int FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace WHERE left(n.nspname,3)<>'pg_' AND n.nspname<>'information_schema' AND ((c.relkind IN('r','p','v','m','f') AND (has_table_privilege(current_user,c.oid,'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER,MAINTAIN') OR has_any_column_privilege(current_user,c.oid,'SELECT,INSERT,UPDATE,REFERENCES'))) OR (c.relkind='S' AND has_sequence_privilege(current_user,c.oid,'SELECT,USAGE,UPDATE')))) runtime_relations,"+
 "(SELECT count(*)::int FROM pg_proc f JOIN pg_namespace n ON n.oid=f.pronamespace WHERE left(n.nspname,3)<>'pg_' AND n.nspname<>'information_schema' AND f.oid<>to_regprocedure('"+dispatchSig+"') AND has_function_privilege(current_user,f.oid,'EXECUTE')) runtime_functions,"+
 "(SELECT count(*)::int FROM pg_proc f JOIN pg_namespace n ON n.oid=f.pronamespace WHERE left(n.nspname,3)<>'pg_' AND n.nspname<>'information_schema' AND n.nspname<>'hft_phase1' AND NOT(n.nspname='hft_employee_login' AND f.proname='employee_login_context_v1' AND oidvectortypes(f.proargtypes)='"+contextArgs+"') AND NOT(n.nspname='hft' AND ((f.proname='planning_draft_write_v1' AND oidvectortypes(f.proargtypes)='text, text, text, text, text, text, uuid, text, text, jsonb') OR (f.proname='planning_requirements_read_v1' AND oidvectortypes(f.proargtypes)='text, text, text, text, text, text, uuid'))) AND has_function_privilege('"+owner+"',f.oid,'EXECUTE')) owner_functions,"+
 "(SELECT count(*)::int FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace WHERE left(n.nspname,3)<>'pg_' AND n.nspname NOT IN('information_schema','hft_phase1') AND ((c.relkind IN('r','p','v','m','f') AND (has_table_privilege('"+owner+"',c.oid,'UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER,MAINTAIN,SELECT WITH GRANT OPTION,INSERT WITH GRANT OPTION') OR (has_table_privilege('"+owner+"',c.oid,'SELECT') AND n.nspname||'.'||c.relname NOT IN("+selectRelations+")) OR (has_table_privilege('"+owner+"',c.oid,'INSERT') AND n.nspname||'.'||c.relname NOT IN("+wholeInsertRelations+")))) OR (c.relkind='S' AND has_sequence_privilege('"+owner+"',c.oid,'SELECT,USAGE,UPDATE')))) owner_tables,"+
 "(SELECT count(*)::int FROM pg_attribute a JOIN pg_class c ON c.oid=a.attrelid JOIN pg_namespace n ON n.oid=c.relnamespace WHERE a.attnum>0 AND NOT a.attisdropped AND c.relkind IN('r','p','v','m','f') AND left(n.nspname,3)<>'pg_' AND n.nspname NOT IN('information_schema','hft_phase1') AND (has_column_privilege('"+owner+"',c.oid,a.attnum,'REFERENCES,SELECT WITH GRANT OPTION,INSERT WITH GRANT OPTION,UPDATE WITH GRANT OPTION') OR has_column_privilege('"+owner+"',c.oid,a.attnum,'SELECT') AND n.nspname||'.'||c.relname NOT IN("+selectRelations+") AND NOT(n.nspname='hft' AND c.relname='stock_command' AND a.attname IN('legal_entity_id','site_id','warehouse_id','kind','committed_at','phase1_destination_site_id','phase1_destination_warehouse_id')) OR has_column_privilege('"+owner+"',c.oid,a.attnum,'INSERT') AND n.nspname||'.'||c.relname NOT IN("+wholeInsertRelations+") AND (n.nspname||'.'||c.relname,a.attname) NOT IN("+tuples(insertColumns)+") OR has_column_privilege('"+owner+"',c.oid,a.attnum,'UPDATE') AND (n.nspname||'.'||c.relname,a.attname) NOT IN("+tuples(updateColumns)+"))) owner_columns";
 return provider?providerCompatibleCatalog(sql,e,[{alias:'f',anchor:"has_function_privilege(current_user,f.oid,'EXECUTE')"},{alias:'f',anchor:"has_function_privilege('"+owner+"',f.oid,'EXECUTE')"}]):sql;
}
export async function admitPhase1Catalog(c:RoleSqlClient,e:Env,target:{db:string;oid:string;provider:boolean}){
 const tables=["planning_drone_model","planning_bom_subject","planning_bom_revision","planning_bom_applicability","planning_bom_line","planning_draft_request","planning_drone_label_revision","planning_bom_activation"];
 const [r,f,t,v,pt]=await catalogSnapshot(c,[{sql:phase1CatalogSql(e,target.provider)},
{sql:"SELECT n.nspname||'.'||p.proname AS name,p.prosrc body,oidvectortypes(p.proargtypes) args,pg_get_userbyid(p.proowner) owner,p.prosecdef definer,p.provolatile volatility,p.proconfig config,has_function_privilege(current_user,p.oid,'EXECUTE') executable,has_function_privilege(current_user,p.oid,'EXECUTE WITH GRANT OPTION') grantable,EXISTS(SELECT 1 FROM aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) a WHERE a.grantee=0) public_access FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='hft_phase1' OR (n.nspname='hft' AND p.proname IN('planning_draft_write_v1','planning_requirements_read_v1')) OR (n.nspname='hft_employee_login' AND p.proname='employee_login_context_v1' AND oidvectortypes(p.proargtypes)=$1) ORDER BY 1",values:[contextArgs]},
{sql:"SELECT c.relname,t.tgname,t.tgenabled enabled,t.tgtype::int type,p.proname function_name,pg_get_userbyid(c.relowner) owner,t.tgqual IS NULL AND t.tgnargs=0 exact FROM pg_trigger t JOIN pg_class c ON c.oid=t.tgrelid JOIN pg_namespace n ON n.oid=c.relnamespace JOIN pg_proc p ON p.oid=t.tgfoid WHERE n.nspname='hft_phase1' AND NOT t.tgisinternal ORDER BY c.relname"},
{sql:"SELECT t.tgname name,t.tgenabled enabled,t.tgtype::int type,t.tgdeferrable deferrable,t.tginitdeferred deferred,n.nspname schema,p.proname fn,t.tgqual IS NULL AND t.tgnargs=0 exact FROM pg_trigger t JOIN pg_class cl ON cl.oid=t.tgrelid JOIN pg_namespace ns ON ns.oid=cl.relnamespace JOIN pg_proc p ON p.oid=t.tgfoid JOIN pg_namespace n ON n.oid=p.pronamespace WHERE ns.nspname='hft' AND cl.relname='item_version_catalog' AND NOT t.tgisinternal"},
{sql:"SELECT cl.relname relation,t.tgname name,t.tgenabled enabled,t.tgtype::int type,n.nspname schema,p.proname fn,encode(sha256(convert_to(p.prosrc,'UTF8')),'hex') pin FROM pg_trigger t JOIN pg_class cl ON cl.oid=t.tgrelid JOIN pg_namespace ns ON ns.oid=cl.relnamespace JOIN pg_proc p ON p.oid=t.tgfoid JOIN pg_namespace n ON n.oid=p.pronamespace WHERE ns.nspname='hft' AND cl.relname=ANY($1) AND NOT t.tgisinternal",values:[tables]}]);
 const x=r.rows[0];
 if(r.rows.length!==1||x.db!==target.db||x.oid!==target.oid||x.actor!==login||x.login!==login||x.version!=='180007'||x.replica!==false||x.replication!=='origin'||x.roles!==2||x.schema_safe!==true||x.runtime_relations!==0||x.runtime_functions!==0||x.owner_functions!==0||x.owner_tables!==0||x.owner_columns!==0||target.provider&&(x.crypto_safe!==true||x.crypto_present!==true||x.secret_safe!==true))throw Error('HF132_CATALOG_DENIED');
 
 const d=f.rows.find(v=>v.name==='hft_phase1.dispatch_v1'),ctx=f.rows.find(v=>v.name==='hft_employee_login.employee_login_context_v1'),audit=f.rows.find(v=>v.name==='hft_phase1.deny_audit_change_v1');
 const versions=[['hft_phase1.stock_version_transition_v1',STOCK_VERSION_TRANSITION_BODY],['hft_phase1.stock_version_audit_v1',STOCK_VERSION_AUDIT_BODY]] as const;
 for(const [name,body] of versions){const fn=f.rows.find(v=>v.name===name);if(!fn||fn.body!==body||fn.owner!==owner||fn.args!==''||fn.definer!==false||fn.volatility!=='v')throw Error('HF138_VERSION_FUNCTION_DENIED');}
 const planning=[['hft_phase1.plan_write_v1',PLANNING_WRITE_BODY,'jsonb, text, text, text, text, text, text, uuid'],['hft_phase1.plan_read_v1',PLANNING_READ_BODY,'jsonb, text, text, text, text, text, text'],['hft.planning_draft_write_v1',PLANNING_DRAFT_BODY,'text, text, text, text, text, text, uuid, text, text, jsonb'],['hft.planning_requirements_read_v1',PLANNING_REQUIREMENTS_BODY,'text, text, text, text, text, text, uuid']] as const;
 for(const [name,body,args] of planning){const fn=f.rows.find(v=>v.name===name);if(!fn||fn.body!==body||fn.args!==args||fn.definer!==false||fn.volatility!=='v'||name.startsWith('hft_phase1.')&&fn.owner!==owner)throw Error('HF139_PLANNING_FUNCTION_DENIED');}
 const lifecycle=[['role_event_canonical_v1',ROLE_EVENT_CANONICAL_BODY,'jsonb'],['create_warehouse_v1',CREATE_WAREHOUSE_BODY,'jsonb, jsonb, uuid'],['assert_version_retirable_v1',VERSION_RETIRABLE_BODY,'text, text, text'],['assert_location_parent_v1',LOCATION_PARENT_BODY,'text, text, text, text'],['assert_location_unused_v1',LOCATION_UNUSED_BODY,'text, text, text']] as const;
 for(const [name,body,args] of lifecycle){const fn=f.rows.find(v=>v.name==='hft_phase1.'+name);if(!fn||fn.body!==body||fn.args!==args||fn.definer!==false||fn.volatility!=='v'||fn.owner!==owner)throw Error('HF141_MASTER_FUNCTION_DENIED');}
 if(f.rows.length!==14||!d||!ctx||!audit||f.rows.some(v=>v.public_access!==false||v.grantable!==false||v.executable!==(v.name==='hft_phase1.dispatch_v1')||JSON.stringify(v.config)!=='["search_path=pg_catalog, pg_temp"]')||d.owner!==owner||d.body!==PHASE1_DIRECT_BODY||d.args!=='jsonb, jsonb'||d.definer!==true||d.volatility!=='v'||ctx.owner!=='hft_r1_employee_login_owner'||ctx.definer!==true||typeof ctx.body!=='string'||createHash('sha256').update(ctx.body).digest('hex')!==EMPLOYEE_FUNCTION_PINS.employee_login_context_v1.sha256||audit.owner!==owner||audit.definer!==false||audit.body!=="\nBEGIN RAISE EXCEPTION 'HF132_AUDIT_IMMUTABLE'; END ")throw Error('HF132_FUNCTION_PIN_DENIED');
 
 if(t.rows.length!==8||t.rows.some(v=>v.owner!==owner||v.enabled!=='A'||v.exact!==true)||!t.rows.some(v=>v.relname==='operation'&&v.tgname==='phase1_operation_immutable'&&v.type===58&&v.function_name==='deny_audit_change_v1')||!t.rows.some(v=>v.relname==='host_assignment'&&v.tgname==='phase1_host_scope_fence'&&v.type===62&&v.function_name==='fence_role_mutation')||!t.rows.some(v=>v.relname==='inventory_source_snapshot'&&v.tgname==='hf152_source_immutable'&&v.type===58&&v.function_name==='deny_audit_change_v1')||!t.rows.some(v=>v.relname==='item_spec_revision'&&v.tgname==='hf170_spec_immutable'&&v.type===58&&v.function_name==='deny_audit_change_v1')||!t.rows.some(v=>v.relname==='opening_review'&&v.tgname==='hf170_review_immutable'&&v.type===58&&v.function_name==='deny_audit_change_v1')||!t.rows.some(v=>v.relname==='sfg_source_snapshot'&&v.tgname==='hf154_sfg_source_immutable'&&v.type===58&&v.function_name==='deny_audit_change_v1')||!t.rows.some(v=>v.relname==='inventory_traceability_chunk'&&v.tgname==='hf161_traceability_immutable'&&v.type===58&&v.function_name==='deny_audit_change_v1')||!t.rows.some(v=>v.relname==='supplier_contact_revision'&&v.tgname==='hf162_supplier_contact_immutable'&&v.type===58&&v.function_name==='deny_audit_change_v1'))throw Error('HF132_AUDIT_FENCE_DENIED');
 
 const gates=[['hf138_stock_version_transition','stock_version_transition_v1',31,false],['hf138_stock_version_no_truncate','stock_version_transition_v1',34,false],['hf138_stock_version_audit','stock_version_audit_v1',21,true]] as const;
 if(v.rows.length!==gates.length||gates.some(([name,fn,type,deferred])=>!v.rows.some(x=>x.name===name&&x.fn===fn&&x.type===type&&x.enabled==='A'&&x.schema==='hft_phase1'&&x.exact===true&&x.deferrable===deferred&&x.deferred===deferred)))throw Error('HF138_VERSION_TRIGGER_DENIED');
 
 if(pt.rows.length!==tables.length*2||tables.some(rel=>!['immutable_','no_truncate_'].every((prefix,i)=>pt.rows.some(v=>v.relation===rel&&v.name===prefix+rel&&v.type===(i?34:27)&&v.enabled==='A'&&v.schema==='hft'&&v.fn==='deny_fact_mutation'&&v.pin==='72020861294d9bc338ca4c426b604fd45c1b28c35251e8ede3bba8170394b0e9'))))throw Error('HF139_PLANNING_IMMUTABILITY_DENIED');
}
function envelope(a:Session){return {legalEntityId:a.legalEntityId,employeeId:a.employeeId,subject:a.subject,personId:a.personId,siteId:a.siteId,employeeVersion:String(a.employeeVersion),loginVersion:String(a.loginVersion),sessionId:a.jti,expiresAt:String(a.exp)};}
const readActions=['CONTEXT','LIST','RECONCILE','PLAN_DIRECTORY','PLAN_DETAIL','PLAN_SOURCE','SOURCE_RECONCILIATION','INVENTORY_REGISTER','OPENING_REVIEW','SFG_DIRECTORY','DISPATCH_DRAFT_LIST','DISPATCH_SOURCE','OPERATIONAL_MIS'];
export async function executePhase1OnPool(pool:RoleSqlPool,a:Session,p:DirectCommand,admit:(c:RoleSqlClient)=>Promise<void>){
 const actor=envelope(a);
 let committing=false;
 async function one(q:DirectCommand){
  const read=readActions.includes(q.action),c=await pool.connect();let begun=false,commitStarted=false,reuse=false;
  try{
   await admit(c);await c.query("SET lock_timeout='2500ms'");
   const lock=await c.query<{pid:number}>((read?'SELECT pg_advisory_lock_shared':'SELECT pg_advisory_lock')+'(1212568624,77),pg_backend_pid() AS pid');
   const pid=lock.rows[0]?.pid;if(lock.rows.length!==1||!Number.isSafeInteger(pid))throw Error('HF132_FENCE_DENIED');
   await c.query(read?'BEGIN ISOLATION LEVEL REPEATABLE READ READ ONLY':'BEGIN ISOLATION LEVEL SERIALIZABLE');begun=true;
   await admit(c);
   const fence=await c.query<{ok:boolean}>("SELECT pg_backend_pid()=$1 AND EXISTS(SELECT 1 FROM pg_locks WHERE locktype='advisory' AND pid=pg_backend_pid() AND database=(SELECT oid FROM pg_database WHERE datname=current_database()) AND classid=1212568624::oid AND objid=77::oid AND objsubid=2 AND mode=$2 AND granted) ok",[pid,read?'ShareLock':'ExclusiveLock']);
   if(fence.rows.length!==1||fence.rows[0].ok!==true||a.exp<=Date.now()/1000)throw Error('HF132_FENCE_DENIED');
   const r=await c.query<{value:Record<string,unknown>}>('SELECT hft_phase1.dispatch_v1($1::jsonb,$2::jsonb) AS value',[JSON.stringify(actor),JSON.stringify(q)]);
   if(r.rows.length!==1||!r.rows[0].value||typeof r.rows[0].value!=='object')throw Error('HF132_RESULT_DENIED');
   const value=r.rows[0].value;
   if(!read&&(value.state!=='COMMITTED'||value.requestId!==q.requestId||value.kind!==q.kind||value.code!==q.code||value.action!==q.action))throw Error('HF132_RESULT_DENIED');
   if(!read){committing=true;commitStarted=true;}
   await c.query('COMMIT');begun=false;if(read)reuse=await cleanReadConnection(c,pid);return value;
  }catch(err){if(begun&&!commitStarted)try{await c.query('ROLLBACK');}catch{/* discarded */}throw err;}
  finally{c.release(!reuse);}
 }
 if(readActions.includes(p.action))return one(p);
 let result:Record<string,unknown>|undefined;
 try{result=await one(p);}catch(err){if(!committing)throw err;}
 try{
  const got=await one({action:'RECONCILE',hostEntity:p.hostEntity,hostSite:p.hostSite,hostWarehouse:p.hostWarehouse,requestId:p.requestId});
  if(got.state!=='COMMITTED'||got.requestId!==p.requestId||got.kind!==p.kind||got.code!==p.code||got.action!==p.action||result&&JSON.stringify(result)!==JSON.stringify(got))throw Error('HF132_READBACK_DENIED');
  return {...got,durable:true};
 }catch{throw Error('HF132_COMMIT_UNCONFIRMED_NO_RETRY');}
}
export async function phase1Direct(req:Request,e:Env,raw:unknown){
 return dispatchOnSession(req,e,parsePhase1Command(raw));
}
// Internal journal only. The public phase1 command parser does not admit EWAY_TRIAL.
export async function writeTrial(req:Request,e:Env,p:DirectCommand){
 if(p.action!=='EWAY_TRIAL'||p.kind!=='EWAY_TRIAL')throw Error('HF187_INPUT_DENIED');
 return dispatchOnSession(req,e,p);
}
async function dispatchOnSession(req:Request,e:Env,p:DirectCommand){
 if(!phase1DirectProfileAdmitted(e))throw Error('HF132_PROFILE_DENIED');
 assertEmployeeGatewayProfile(e);
 const a=readEmployeeSession(req,e),pwd=e.HFT_PHASE1_DIRECT_PG_PASSWORD??'';
 if(pwd.length<16||pwd.length>4096||[e.HFT_EMPLOYEE_LOGIN_PG_PASSWORD,e.HFT_ROLE_PG_PASSWORD,e.HFT_STORES_PG_PASSWORD].includes(pwd))throw Error('HF132_CREDENTIAL_DENIED');
 const pool=warmPgPool('direct',{host:e.HFT_ROLE_PG_HOST,port:5432,database:e.HFT_ROLE_PG_DATABASE,user:login,password:pwd,ssl:{rejectUnauthorized:true,servername:e.HFT_ROLE_PG_HOST,ca:e.HFT_ROLE_PG_CA_PEM,minVersion:'TLSv1.2'},max:1,connectionTimeoutMillis:4000,statement_timeout:12000,allowExitOnIdle:true});
 return executePhase1OnPool(pool,a,p,async c=>{assertVerifiedLiveTls(c,e.HFT_ROLE_PG_HOST!,5432);await admitPhase1Catalog(c,e,{db:e.HFT_ROLE_PG_DATABASE!,oid:'16397',provider:true});});
}
