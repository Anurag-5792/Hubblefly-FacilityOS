import {providerCompatibleCatalog} from './provider-crypto-admission.ts';
import {createHash,X509Certificate} from 'node:crypto';
import {warmPgPool,cleanReadConnection,catalogSnapshot} from './warm-pg.ts';
import {assertVerifiedLiveTls} from './live-tls.ts';
import {employeeLoginProfileAdmitted,masterReadProfileAdmitted,rememberedDeviceProfileAdmitted} from './employee-login-profile.ts';
import {assertMasterReadCatalog} from './master-read-admission.ts';
import {validateMasterRead,validateMasterReadResult,type MasterReadRequest} from './master-read-contract.ts';
import {employeeAccess,type EmployeeLoginContext} from './employee-login-core.ts';
import type {RoleSqlClient} from '../roles/role-postgres.ts';
import {EMPLOYEE_FUNCTION_PINS} from './employee-login-pins.ts';
import {REMEMBERED_FUNCTION_PINS} from './employee-remembered-pins.ts';
import type {DeviceCredential} from './employee-remembered-device.ts';
type Env=Readonly<Record<string,string|undefined>>;
const gateway='hft_r1_employee_login_np_login',owner='hft_r1_employee_login_owner';
const gatewayFunctions=['employee_email_register_v1','employee_email_target_v1','employee_google_claim_v1','employee_login_context_v1','employee_directory_v1','employee_provider_rebind_v1'];
const noAmbient=['PGUSER','PGPASSWORD','PGHOSTADDR','PGSERVICE','PGSERVICEFILE','PGOPTIONS','PGSSLCERT','PGSSLKEY','PGSSLROOTCERT','PGPASSFILE','DATABASE_URL','POSTGRES_URL'];
export function assertEmployeeGatewayProfile(e:Env):void{
 if(!employeeLoginProfileAdmitted(e)||(e.HFT_EMPLOYEE_REMEMBERED_DEVICE_PROFILE!==undefined&&!rememberedDeviceProfileAdmitted(e))||e.HFT_EMPLOYEE_LOGIN_PG_LOGIN!==gateway||
  (e.HFT_EMPLOYEE_LOGIN_PG_PASSWORD??'').length<16||(e.HFT_EMPLOYEE_LOGIN_PG_PASSWORD??'').length>4096||
  e.HFT_ROLE_PG_HOST!=='ep-hidden-fire-b324s21q.c-4.ap-southeast-1.aws.neon.tech'||e.HFT_ROLE_PG_HOST!==e.HFT_ROLE_APPROVED_ENDPOINT_HOST||
  e.HFT_ROLE_PG_PORT!=='5432'||noAmbient.some(k=>e[k]!==undefined))throw Error('HF101_GATEWAY_NOT_ADMITTED');
 const origin=new URL(e.HFT_PUBLIC_ORIGIN??'');
 if(origin.protocol!=='https:'||origin.origin!==e.HFT_PUBLIC_ORIGIN)throw Error('HF101_ORIGIN_DENIED');
 const ca=e.HFT_ROLE_PG_CA_PEM??'',rx=/-----BEGIN CERTIFICATE-----[\s\S]*?-----END CERTIFICATE-----/g,certs=[...ca.matchAll(rx)].map(x=>x[0]);
 if(!certs.length||certs.length>8||ca.length>32768||ca.replace(rx,'').trim())throw Error('HF101_CA_DENIED');
 for(const p of certs){const c=new X509Certificate(p);if(!c.ca||Date.now()<Date.parse(c.validFrom)||Date.now()>=Date.parse(c.validTo))throw Error('HF101_CA_DENIED');}
}
const identitySql="SELECT current_database() AS db, (SELECT oid::text FROM pg_database WHERE datname=current_database()) AS oid, current_user AS actor, session_user AS login, current_setting('server_version_num') AS version, pg_is_in_recovery() AS replica, current_setting('session_replication_role') AS replication, (SELECT rolcanlogin AND NOT (rolsuper OR rolcreaterole OR rolcreatedb OR rolreplication OR rolbypassrls) FROM pg_roles WHERE rolname=current_user) AS restricted, (SELECT count(*)::int FROM pg_auth_members WHERE member=(SELECT oid FROM pg_roles WHERE rolname=current_user)) AS memberships, (SELECT pg_get_userbyid(nspowner) FROM pg_namespace WHERE nspname='hft_employee_login') AS schema_owner, has_schema_privilege(current_user,'hft_employee_login','USAGE') AS usage, has_schema_privilege(current_user,'hft_employee_login','CREATE') AS create_schema";
const functionsSql="SELECT p.proname AS name, oidvectortypes(p.proargtypes) AS args, p.prosrc AS body, p.prosecdef AS definer, p.provolatile AS volatility, p.proconfig AS config, p.prokind AS kind, pg_get_userbyid(p.proowner) AS owner, NOT (r.rolcanlogin OR r.rolsuper OR r.rolbypassrls OR r.rolcreatedb OR r.rolcreaterole OR r.rolreplication) AS secure_owner, has_function_privilege(current_user,p.oid,'EXECUTE') AS executable, EXISTS(SELECT 1 FROM aclexplode(COALESCE(p.proacl,acldefault('f',p.proowner))) a WHERE a.grantee=0 AND a.privilege_type='EXECUTE') AS public_execute FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace JOIN pg_roles r ON r.oid=p.proowner WHERE n.nspname='hft_employee_login' ORDER BY p.proname";
function aclSql(all:boolean):string{
 const scope=all?"left(n.nspname,3)<>'pg_' AND n.nspname<>'information_schema'":"n.nspname='hft_employee_login'";
 return "SELECT (SELECT count(*)::int FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace WHERE "+scope+" AND ((c.relkind IN('r','p','v','m','f') AND has_table_privilege(current_user,c.oid,'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER,MAINTAIN')) OR (c.relkind='S' AND has_sequence_privilege(current_user,c.oid,'USAGE,SELECT,UPDATE')))) AS tables, (SELECT count(*)::int FROM pg_attribute a JOIN pg_class c ON c.oid=a.attrelid JOIN pg_namespace n ON n.oid=c.relnamespace WHERE "+scope+" AND c.relkind IN('r','p','v','m','f') AND a.attnum>0 AND NOT a.attisdropped AND has_column_privilege(current_user,c.oid,a.attnum,'SELECT,INSERT,UPDATE,REFERENCES')) AS columns, (SELECT count(*)::int FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname NOT IN('pg_catalog','information_schema','hft_employee_login') AND left(n.nspname,3)<>'pg_' AND has_function_privilege(current_user,p.oid,'EXECUTE')) AS other_functions";
}
export function compatibleEmployeeAclSql(all:boolean,e:Env={}){
 return providerCompatibleCatalog(aclSql(all),e,[{alias:'p',anchor:"has_function_privilege(current_user,p.oid,'EXECUTE')"}]);
}
const ownerAclSql="SELECT (SELECT count(*)::int FROM pg_auth_members WHERE member=(SELECT oid FROM pg_roles WHERE rolname='hft_r1_employee_login_owner')) AS memberships, (SELECT count(*)::int FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname NOT IN('hft_employee_login','pg_catalog','information_schema') AND left(n.nspname,3)<>'pg_' AND ((c.relkind IN('r','p','v','m','f') AND (has_table_privilege('hft_r1_employee_login_owner',c.oid,'INSERT,UPDATE,DELETE,TRUNCATE,TRIGGER,MAINTAIN') OR (has_table_privilege('hft_r1_employee_login_owner',c.oid,'SELECT') AND (n.nspname,c.relname) NOT IN (('hft','employee'),('hft','legal_entity'),('hft','site'),('hft','warehouse'),('hft_app_roles','identity_binding'),('hft_app_roles','scope_lock'),('hft_app_roles','assignment'))) OR (has_table_privilege('hft_r1_employee_login_owner',c.oid,'REFERENCES') AND (n.nspname,c.relname)<>('hft_app_roles','identity_binding')))) OR (c.relkind='S' AND has_sequence_privilege('hft_r1_employee_login_owner',c.oid,'SELECT,USAGE,UPDATE')))) AS excess, (SELECT count(*)::int FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace WHERE (n.nspname,c.relname) IN (('hft','employee'),('hft','legal_entity'),('hft','site'),('hft','warehouse'),('hft_app_roles','identity_binding'),('hft_app_roles','scope_lock'),('hft_app_roles','assignment')) AND has_table_privilege('hft_r1_employee_login_owner',c.oid,'SELECT')) AS reads";
const triggerSql="SELECT c.relname AS relation,t.tgname AS name,t.tgenabled AS enabled,t.tgtype::int AS type,p.proname AS fn,pg_get_userbyid(c.relowner) AS owner, t.tgqual IS NULL AND t.tgnargs=0 AS unfiltered FROM pg_trigger t JOIN pg_class c ON c.oid=t.tgrelid JOIN pg_namespace n ON n.oid=c.relnamespace JOIN pg_proc p ON p.oid=t.tgfoid WHERE n.nspname='hft_employee_login' AND NOT t.tgisinternal";
const rememberedTableSql="SELECT pg_get_userbyid(c.relowner) AS owner,c.relkind AS kind,c.relpersistence AS persistence,c.relrowsecurity AS rls,(SELECT count(*)::int FROM pg_attribute a WHERE a.attrelid=c.oid AND a.attnum>0 AND NOT a.attisdropped) AS columns,EXISTS(SELECT 1 FROM aclexplode(coalesce(c.relacl,acldefault('r',c.relowner))) a WHERE a.grantee=0) AS public_access FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname='hft_employee_login' AND c.relname='employee_remembered_device_v1'";
async function admit(c:RoleSqlClient,e:Env,role:boolean){
 assertVerifiedLiveTls(c,e.HFT_ROLE_PG_HOST!,Number(e.HFT_ROLE_PG_PORT));
 const [i,f,acl,o,tr,device]=await catalogSnapshot(c,[{sql:identitySql},{sql:functionsSql},{sql:compatibleEmployeeAclSql(!role,e)},{sql:ownerAclSql},{sql:triggerSql},{sql:rememberedTableSql}]);
 const id=i.rows;
 if(id.length!==1||id[0].db!==e.HFT_ROLE_PG_DATABASE||id[0].oid!=='16397'||id[0].actor!==(role?'hft_r1_roles_np_login':gateway)||id[0].actor!==id[0].login||
  id[0].version!=='180007'||id[0].replica!==false||id[0].replication!=='origin'||id[0].restricted!==true||id[0].memberships!==0||id[0].schema_owner!==owner||id[0].usage!==true||id[0].create_schema!==false)throw Error('HF101_DATABASE_IDENTITY_DENIED');
 const fs=f.rows;
 const baseCount=Object.keys(EMPLOYEE_FUNCTION_PINS).length,rememberedCount=Object.keys(REMEMBERED_FUNCTION_PINS).length;
 const expanded=fs.length===baseCount+rememberedCount;
 if((!expanded&&fs.length!==baseCount)||new Set(fs.map(x=>x.name)).size!==fs.length||
    (rememberedDeviceProfileAdmitted(e)&&!expanded))throw Error('HF101_FUNCTION_CATALOG_DENIED');
 const pins=expanded?{...EMPLOYEE_FUNCTION_PINS,...REMEMBERED_FUNCTION_PINS}:EMPLOYEE_FUNCTION_PINS;
 if(expanded){
  const d=device.rows[0];if(device.rows.length!==1||d.owner!==owner||d.kind!=='r'||d.persistence!=='p'||d.rls!==false||d.columns!==12||d.public_access!==false)throw Error('HFREMEMBER_TABLE_CATALOG_DENIED');
 }else if(device.rows.length!==0)throw Error('HFREMEMBER_PARTIAL_INSTALL_DENIED');
 for(const f of fs){
  const expected=pins[String(f.name)];
  if(!expected||f.args!==expected.args||typeof f.body!=='string'||createHash('sha256').update(f.body).digest('hex')!==expected.sha256||
   f.owner!==owner||f.secure_owner!==true||f.definer!==expected.definer||f.kind!=='f'||f.volatility!=='v'||JSON.stringify(f.config)!=='["search_path=pg_catalog, pg_temp"]'||
   f.public_execute!==false||f.executable!==(role?f.name==='employee_session_assert_v1':(gatewayFunctions.includes(String(f.name))||(expanded&&Object.hasOwn(REMEMBERED_FUNCTION_PINS,String(f.name))))))throw Error('HF101_FUNCTION_CATALOG_DENIED');
 }
 const a=acl.rows;
 const extra=a[0]?.other_functions;
 if(a.length!==1||a[0].crypto_safe!==true||a[0].tables!==0||a[0].columns!==0||!(extra===0||(!role&&masterReadProfileAdmitted(e)&&extra===1)))throw Error('HF101_GATEWAY_ACL_DENIED');
 if(extra===1)await assertMasterReadCatalog(c,true,e);
 const ownerAcl=o.rows;
 if(ownerAcl.length!==1||ownerAcl[0].memberships!==0||ownerAcl[0].excess!==0||ownerAcl[0].reads!==7)throw Error('HF101_DEFINER_ACL_DENIED');
 const t=tr.rows;
 if(t.length!==1||t[0].relation!=='employee_login_event'||t[0].name!=='employee_login_audit_immutable'||t[0].enabled!=='A'||t[0].type!==58||t[0].fn!=='employee_login_audit_immutable_v1'||t[0].owner!==owner||t[0].unfiltered!==true)throw Error('HF101_AUDIT_TRIGGER_DENIED');
}
export async function assertEmployeeRoleConnection(c:RoleSqlClient,e:Env){if(!employeeLoginProfileAdmitted(e))throw Error('HF101_PROFILE_NOT_ADMITTED');await admit(c,e,true);}
async function gatewayQuery<T>(e:Env,sql:string,args:unknown[],readOnly=false,requireMasterReader=false):Promise<T>{
 assertEmployeeGatewayProfile(e);
 const p=warmPgPool('employee',{host:e.HFT_ROLE_PG_HOST,port:5432,database:e.HFT_ROLE_PG_DATABASE,user:gateway,password:e.HFT_EMPLOYEE_LOGIN_PG_PASSWORD,
 ssl:{rejectUnauthorized:true,servername:e.HFT_ROLE_PG_HOST,ca:e.HFT_ROLE_PG_CA_PEM,minVersion:'TLSv1.2'},max:1,connectionTimeoutMillis:4000,statement_timeout:10000,allowExitOnIdle:true});
 let c:RoleSqlClient|undefined,begun=false,committing=false,reuse=false;
 try{
  c=await p.connect();await admit(c,e,false);
  await c.query("SET lock_timeout='2500ms'");
  const lock=await c.query<{pid:number}>(readOnly?'SELECT pg_advisory_lock_shared(1212568624,77),pg_backend_pid() AS pid':'SELECT pg_advisory_lock(1212568624,77),pg_backend_pid() AS pid');
  const pid=lock.rows[0]?.pid;if(lock.rows.length!==1||!Number.isSafeInteger(pid))throw Error('HF101_SESSION_FENCE_DENIED');
  await c.query(readOnly?'BEGIN ISOLATION LEVEL REPEATABLE READ READ ONLY':'BEGIN ISOLATION LEVEL SERIALIZABLE');begun=true;
  await c.query("SET LOCAL lock_timeout='2500ms'");
  const held=await c.query<{pid:number;held:boolean}>("SELECT pg_backend_pid() AS pid,EXISTS(SELECT 1 FROM pg_locks WHERE locktype='advisory' AND database=(SELECT oid FROM pg_database WHERE datname=current_database()) AND pid=pg_backend_pid() AND classid=1212568624::oid AND objid=77::oid AND objsubid=2 AND mode=$1 AND granted) AS held",[readOnly?'ShareLock':'ExclusiveLock']);
  if(held.rows.length!==1||held.rows[0].pid!==pid||held.rows[0].held!==true)throw Error('HF101_SESSION_FENCE_DENIED');
  await admit(c,e,false);
  if(requireMasterReader)await assertMasterReadCatalog(c,true,e);
  const out=await c.query<{value:T}>(sql,args);if(out.rows.length!==1||out.rows[0].value===null||out.rows[0].value===undefined)throw Error('HF101_GATEWAY_READBACK_DENIED');
  committing=true;await c.query('COMMIT');begun=false;if(readOnly)reuse=await cleanReadConnection(c,pid);return out.rows[0].value;
 }catch(err){if(c&&begun&&!committing)try{await c.query('ROLLBACK');}catch{/* connection discarded */}
  if(committing)throw Error('HF101_COMMIT_UNCONFIRMED');throw err;
 }finally{c?.release(!reuse);}
}
export type EmployeeIdentity=Readonly<{legalEntityId:string;employeeId:string;subject:string;personId:string;siteId:string;employeeVersion:number;loginVersion:number}>;
const args=(a:EmployeeIdentity)=>[a.legalEntityId,a.employeeId,a.subject,a.personId,a.loginVersion,a.employeeVersion];
function checked(c:EmployeeLoginContext):EmployeeLoginContext{
 employeeAccess(c,new Date().toISOString());return c;
}
export async function claimEmployee(e:Env,email:string,providerSubject:string){
 const c=checked(await gatewayQuery<EmployeeLoginContext>(e,'SELECT hft_employee_login.employee_google_claim_v1($1,$2) AS value',[email,providerSubject]));
 if(c.email!==email)throw Error('HF101_IDENTITY_READBACK_DENIED');return c;
}
export async function currentEmployee(e:Env,a:EmployeeIdentity){
 const c=checked(await gatewayQuery<EmployeeLoginContext>(e,'SELECT hft_employee_login.employee_login_context_v1($1,$2,$3,$4,$5::bigint,$6::bigint) AS value',args(a),true));
 if(c.legalEntityId!==a.legalEntityId||c.employeeId!==a.employeeId||c.subject!==a.subject||c.personId!==a.personId||c.siteId!==a.siteId||c.loginVersion!==a.loginVersion||c.employeeVersion!==a.employeeVersion)throw Error('HF101_IDENTITY_READBACK_DENIED');
 return c;
}
export type EmailTarget={employeeId:string;fullName:string;email:string|null;version:number;employeeVersion:number;bound:boolean};
export async function emailTarget(e:Env,a:EmployeeIdentity,employeeId:string,warehouseId:string){
 const t=await gatewayQuery<EmailTarget>(e,'SELECT hft_employee_login.employee_email_target_v1($1,$2,$3,$4,$5,$6::bigint,$7::bigint,$8) AS value',[a.legalEntityId,employeeId,a.employeeId,a.subject,a.personId,a.loginVersion,a.employeeVersion,warehouseId],true);
 if(t.employeeId!==employeeId||!Number.isSafeInteger(t.version)||t.version<0||!Number.isSafeInteger(t.employeeVersion)||t.employeeVersion<1||typeof t.bound!=='boolean')throw Error('HF101_TARGET_READBACK_DENIED');return t;
}
export async function registerEmployeeEmail(e:Env,a:EmployeeIdentity,employeeId:string,warehouseId:string,email:string,version:number,reason:string){
 const result=await gatewayQuery<string>(e,'SELECT hft_employee_login.employee_email_register_v1($1,$2,$3,$4::bigint,$5,$6,$7,$8::bigint,$9::bigint,$10,$11)::text AS value',[a.legalEntityId,employeeId,email,version,a.employeeId,a.subject,a.personId,a.loginVersion,a.employeeVersion,warehouseId,reason]);
 try{const t=await emailTarget(e,a,employeeId,warehouseId);
  if(Number(result)!==version+1||t.version!==Number(result)||t.email!==email)throw Error('HF101_COMMIT_UNCONFIRMED');return t;
 }catch{throw Error('HF101_COMMIT_UNCONFIRMED');}
}

export type EmployeeDirectoryRow={employeeId:string;fullName:string;department:string;designation:string;active:boolean;email:string|null;registrationStatus:'INACTIVE'|'BINDING_REQUIRED'|'BINDING_CHANGED'|'UNREGISTERED'|'AWAITING_FIRST_SIGN_IN'|'REGISTERED'};
export async function employeeDirectory(e:Env,a:EmployeeIdentity,warehouseId:string,query:string){
 const rows=await gatewayQuery<EmployeeDirectoryRow[]>(e,'SELECT hft_employee_login.employee_directory_v1($1,$2,$3,$4,$5::bigint,$6::bigint,$7,$8) AS value',[a.legalEntityId,a.employeeId,a.subject,a.personId,a.loginVersion,a.employeeVersion,warehouseId,query],true);
 if(!Array.isArray(rows)||rows.length>30||new Set(rows.map(x=>x.employeeId)).size!==rows.length||rows.some(x=>x.employeeId===a.employeeId||typeof x.employeeId!=='string'||typeof x.active!=='boolean'||!['INACTIVE','BINDING_REQUIRED','BINDING_CHANGED','UNREGISTERED','AWAITING_FIRST_SIGN_IN','REGISTERED'].includes(x.registrationStatus)))throw Error('HF101_DIRECTORY_READBACK_DENIED');
 return rows;
}
export async function rebindEmployeeProvider(e:Env,a:EmployeeIdentity,employeeId:string,warehouseId:string,email:string,version:number,employeeVersion:number,reason:string,evidenceSha256:string){
 const result=await gatewayQuery<string>(e,'SELECT hft_employee_login.employee_provider_rebind_v1($1,$2,$3,$4::bigint,$5::bigint,$6,$7,$8,$9::bigint,$10::bigint,$11,$12,$13)::text AS value',[a.legalEntityId,employeeId,email,version,employeeVersion,a.employeeId,a.subject,a.personId,a.loginVersion,a.employeeVersion,warehouseId,reason,evidenceSha256]);
 try{const t=await emailTarget(e,a,employeeId,warehouseId);
  if(Number(result)!==version+1||t.version!==Number(result)||t.email!==email||t.bound!==false)throw Error('HF101_COMMIT_UNCONFIRMED');return t;
 }catch{throw Error('HF101_COMMIT_UNCONFIRMED');}
}

export async function readCanonicalMasters(e:Env,a:EmployeeIdentity,input:MasterReadRequest){
 if(!masterReadProfileAdmitted(e))throw Error('HF110_READ_PROFILE_DENIED');
 const q=validateMasterRead(input);
 const result=await gatewayQuery<unknown>(e,'SELECT hft_master_read.master_list_v1($1,$2,$3,$4,$5::bigint,$6::bigint,$7,$8,$9,$10,$11,$12) AS value',[...args(a),a.siteId,q.warehouseId,q.kind,q.query,q.after,q.recordId],true,true);
 return validateMasterReadResult(result,q,a.legalEntityId,a.siteId);
}

type RememberedResult=Readonly<{sessionId:string;expiresAt:number;context:EmployeeLoginContext}>;
function checkedRemembered(r:RememberedResult,credential:DeviceCredential){
 if(!r||r.sessionId!==credential.sessionId||!Number.isSafeInteger(r.expiresAt)||r.expiresAt<=Math.floor(Date.now()/1000))throw Error('HFREMEMBER_READBACK_DENIED');
 return {...r,context:checked(r.context)};
}
export async function createRememberedDevice(e:Env,a:EmployeeIdentity,credential:DeviceCredential,prior?:DeviceCredential){
 if(!rememberedDeviceProfileAdmitted(e))throw Error('HFREMEMBER_PROFILE_DENIED');
 const r=checkedRemembered(await gatewayQuery<RememberedResult>(e,
  'SELECT hft_employee_login.employee_remember_issue_v1($1::uuid,$2,$3,$4,$5,$6,$7,$8::bigint,$9::bigint,$10::uuid,$11) AS value',
  [credential.sessionId,credential.digest,a.legalEntityId,a.employeeId,a.subject,a.personId,a.siteId,a.loginVersion,a.employeeVersion,prior?.sessionId??null,prior?.digest??null]),credential);
 const c=r.context;
 if(c.legalEntityId!==a.legalEntityId||c.employeeId!==a.employeeId||c.subject!==a.subject||c.personId!==a.personId||c.siteId!==a.siteId||c.loginVersion!==a.loginVersion||c.employeeVersion!==a.employeeVersion)throw Error('HFREMEMBER_IDENTITY_READBACK_DENIED');
 return r;
}
export async function assertRememberedDevice(e:Env,credential:DeviceCredential){
 if(!rememberedDeviceProfileAdmitted(e))throw Error('HFREMEMBER_PROFILE_DENIED');
 return checkedRemembered(await gatewayQuery<RememberedResult>(e,'SELECT hft_employee_login.employee_remember_assert_v1($1::uuid,$2) AS value',[credential.sessionId,credential.digest],true),credential);
}
export async function revokeRememberedDevice(e:Env,credential:DeviceCredential){
 if(!rememberedDeviceProfileAdmitted(e))throw Error('HFREMEMBER_PROFILE_DENIED');
 const r=await gatewayQuery<boolean>(e,'SELECT hft_employee_login.employee_remember_revoke_v1($1::uuid,$2) AS value',[credential.sessionId,credential.digest]);
 if(typeof r!=='boolean')throw Error('HFREMEMBER_REVOKE_UNCONFIRMED');
 return r;
}
