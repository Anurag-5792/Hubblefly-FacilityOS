/** Actual isolated PG18.7 provider-shaped ACL admission. Never connect to Neon.
 * The fixture owns a private socket and exact HF101/HF110 predecessor.
 * Provider digest values here are synthetic catalog pins, not release pins.
 */
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import pg from 'pg';
import {providerNativeCatalogSql,providerSecretCatalogSql,providerCryptoCtes,providerCompatibleCatalog} from '../../lib/hft/live/provider-crypto-admission.ts';
import {assertMasterReadCatalog} from '../../lib/hft/live/master-read-admission.ts';
import {compatibleEmployeeAclSql} from '../../lib/hft/live/employee-login-backend.ts';
import {compatibleRoleCatalogSql} from '../../lib/hft/roles/role-backend.ts';
const {socket,db,oid}=JSON.parse(readFileSync(0,'utf8'));
assert.match(socket,/\/hf101-private-[^/]+\/hf101-pg-socket-[a-f0-9]{8}$/);assert.equal(db,'hft_r1_disposable_hf101');assert.match(oid,/^[1-9][0-9]+$/);
const admin=new pg.Client({host:socket,database:db,user:'cloud_admin',statement_timeout:20000});
const installer=new pg.Client({host:socket,database:db,user:'hft_r1_retained_masters_np077_owner',statement_timeout:20000});
const emp=new pg.Client({host:socket,database:db,user:'hf101_gateway',statement_timeout:20000});
const role=new pg.Client({host:socket,database:db,user:'hf101_role_runtime',statement_timeout:20000});
const clients=[admin,installer,emp,role];
const env={};
const capsule=async(c,e=env)=>(await c.query('WITH '+providerCryptoCtes(e)+' SELECT * FROM hf_capsule CROSS JOIN hf_secret_state')).rows[0];
const scopedRead="SELECT hft_master_read.master_list_v1('HF101-HFT','HF101-OWNER','HF101-OWNER-SUB','HF101-OWNER-PERSON',1,1,'HF101-SITE','HF101-WH','ITEM','rack','','')";
const ctx="SELECT hft_employee_login.employee_login_context_v1('HF101-HFT','HF101-OWNER','HF101-OWNER-SUB','HF101-OWNER-PERSON',1,1) AS value";
async function verifyReadAndRole(expectedSecret){
 const e=(await emp.query(compatibleEmployeeAclSql(true,env))).rows[0];assert.deepEqual([e.tables,e.columns,e.other_functions,e.crypto_safe],[0,0,1,true],e);
 const x=(await role.query(compatibleEmployeeAclSql(false,env))).rows[0];assert.deepEqual([x.tables,x.columns,x.other_functions,x.crypto_safe],[0,0,0,true],x);
 const rr=(await role.query(compatibleRoleCatalogSql(env))).rows[0];
 assert.equal(rr.crypto_safe,true);assert.equal(rr.secret_schema_present,expectedSecret);assert.equal(rr.secret_safe,true);
 assert.equal(rr.protected_function_execute_count,0);assert.equal(rr.protected_relation_write_count,0);assert.equal(rr.protected_column_write_count,0);assert.equal(rr.secret_schema_usage,false);
 await assertMasterReadCatalog(emp,true,env);await assertMasterReadCatalog(role,false,env);
 assert.equal((await emp.query(ctx)).rows[0].value.employeeId,'HF101-OWNER');
 assert.ok(Array.isArray((await emp.query(scopedRead)).rows[0].master_list_v1.rows));
}
async function rejectDrift(sql,check){
 await admin.query('BEGIN');
 try{
  await admin.query(sql);
  await admin.query('SET LOCAL ROLE hf101_gateway');
  const c=await capsule(admin);assert.equal(c.crypto_safe,false,check);
  await assert.rejects(()=>assertMasterReadCatalog(admin,true,env),/HF110_READ_CATALOG_DENIED/,check);
 }finally{await admin.query('ROLLBACK');}
 assert.equal((await capsule(emp)).crypto_safe,true,check+' rollback');
}
try{
 await Promise.all(clients.map(c=>c.connect()));
 const ident=(await admin.query("SELECT current_database() AS db,(SELECT oid::text FROM pg_database WHERE datname=current_database()) AS oid,inet_server_addr() IS NULL AS private,current_setting('server_version_num') AS version")).rows[0];
 assert.deepEqual(ident,{db,oid,private:true,version:'180007'});
 assert.deepEqual(await capsule(emp),{crypto_safe:true,crypto_present:false,secret_safe:true});
 await verifyReadAndRole(false);
 await admin.query("CREATE ROLE hft_r1_p3_master_owner NOLOGIN NOINHERIT; CREATE ROLE hft_r1_p3_employee_bridge_owner NOLOGIN NOINHERIT; CREATE ROLE hft_r1_posting_owner NOLOGIN NOINHERIT;");
 const original=readFileSync(new URL('../../review-candidates/hf111-provider-prerequisites/10-crypto-adapter.NONEXECUTABLE.sql',import.meta.url),'utf8');
 await assert.rejects(()=>installer.query(original),/HF111_ADAPTER_INSTALLATION_NOT_ADMITTED/);await installer.query('ROLLBACK');
 assert.equal((await capsule(emp)).crypto_present,false);
 // Only the disposable target guard is substituted. Original adapter bodies,
 // ownership, privileges and postflight are executed unchanged.
 const stop="DO $STOP_HF111_ADAPTER$ BEGIN RAISE EXCEPTION 'HF111_ADAPTER_INSTALLATION_NOT_ADMITTED'; END $STOP_HF111_ADAPTER$;";
 assert.equal(original.split(stop).length,2);
 const source=original.replace(stop,"DO $fixture$ BEGIN IF inet_server_addr() IS NOT NULL OR current_database()<>'"+db+"' OR (SELECT oid::text FROM pg_database WHERE datname=current_database())<>'"+oid+"' THEN RAISE EXCEPTION 'FIXTURE_DENIED'; END IF; END $fixture$;")
 .replace("current_database()<>'hft_r1_retained_masters_np077'","current_database()<>'"+db+"'").replace("<>16397","<>"+oid)
 .replaceAll("ON DATABASE hft_r1_retained_masters_np077 ","ON DATABASE "+db+" ");
 try{await installer.query(source);}catch(err){
  await installer.query('ROLLBACK');
  // Diagnostic only: repeat within a transaction that is always rolled back.
  const idx=source.indexOf('DO $postflight
 env.HFT_PROVIDER_CRYPTO_NATIVE_SHA256=(await admin.query(providerNativeCatalogSql)).rows[0].native_sha256;
 assert.match(env.HFT_PROVIDER_CRYPTO_NATIVE_SHA256,/^[0-9a-f]{64}$/);
 assert.equal((await capsule(emp,{})).crypto_safe,false);
 assert.equal((await capsule(emp)).crypto_safe,true);
 await verifyReadAndRole(false);
 await admin.query("SET ROLE hft_r1_p3_master_owner");
 try{
  assert.equal((await admin.query("SELECT encode(hft_crypto.digest(convert_to('abc','UTF8'),'sha256'),'hex') AS hash")).rows[0].hash,'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad');
  assert.equal((await admin.query("SELECT encode(hft_crypto.hmac(convert_to('Hi There','UTF8'),decode(repeat('0b',20),'hex'),'sha256'),'hex') AS hash")).rows[0].hash,'b0344c61d8db38535ca8afceaf0bf12b881dc200c9833da726e9376c2e32cff7');
  await assert.rejects(()=>admin.query("SELECT hft_crypto.digest('abc'::bytea,'sha512')"),/HF111_CRYPTO_ALGORITHM_DENIED/);
  await assert.rejects(()=>admin.query("SELECT hft_crypto_native.digest('abc'::bytea,'sha256')"),/permission denied/);
 }finally{await admin.query("RESET ROLE");}
 for(const c of [emp,role])for(const schema of ['hft_crypto','hft_crypto_native'])await assert.rejects(()=>c.query("SELECT "+schema+".digest('abc'::bytea,'sha256')"),/permission denied/);
 // Minimum P3 key catalog only. No real keys, no stock schema or stock writer.
 await admin.query("CREATE SCHEMA hft_secret AUTHORIZATION hft_r1_posting_owner; REVOKE ALL ON SCHEMA hft_secret FROM PUBLIC; CREATE TABLE hft_secret.p3_master_invocation_key(key_version integer PRIMARY KEY CHECK(key_version>0),key_bytes bytea NOT NULL CHECK(octet_length(key_bytes)>=32),not_before timestamptz NOT NULL,not_after timestamptz NOT NULL,revoked_at timestamptz,CHECK(not_before<not_after)); CREATE TABLE hft_secret.p3_master_decision_key(LIKE hft_secret.p3_master_invocation_key INCLUDING ALL); GRANT USAGE ON SCHEMA hft_secret TO hft_r1_p3_master_owner,hft_r1_p3_employee_bridge_owner; GRANT SELECT ON ALL TABLES IN SCHEMA hft_secret TO hft_r1_p3_master_owner,hft_r1_p3_employee_bridge_owner;");
 assert.equal((await capsule(role)).secret_safe,false);
 env.HFT_PROVIDER_P3_SECRET_CATALOG_SHA256=(await admin.query(providerSecretCatalogSql)).rows[0].secret_sha256;
 await verifyReadAndRole(true);
 for(const c of [emp,role])await assert.rejects(()=>c.query("SELECT key_bytes FROM hft_secret.p3_master_invocation_key"),/permission denied/);
 await rejectDrift("GRANT USAGE ON SCHEMA hft_crypto_native TO hf101_role_runtime",'raw schema access');
 await rejectDrift("GRANT USAGE ON SCHEMA hft_crypto_native TO PUBLIC",'PUBLIC raw schema access');
 await rejectDrift("CREATE FUNCTION hft_crypto_native.foreign_helper() RETURNS integer LANGUAGE sql AS 'SELECT 1'; ALTER EXTENSION pgcrypto ADD FUNCTION hft_crypto_native.foreign_helper()",'foreign extension member');
 await rejectDrift("CREATE OR REPLACE FUNCTION hft_crypto.digest(payload bytea,algorithm text) RETURNS bytea LANGUAGE plpgsql IMMUTABLE STRICT SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$ BEGIN RETURN payload; END $$",'wrapper body drift');
 await rejectDrift("GRANT EXECUTE ON FUNCTION hft_crypto.digest(bytea,text) TO hf101_gateway",'extra wrapper execution');
 await rejectDrift("GRANT hft_r1_crypto_adapter_owner TO hf101_role_runtime WITH SET TRUE, INHERIT FALSE, ADMIN FALSE",'unexpected role path');
 await rejectDrift("ALTER FUNCTION hft_crypto_native.digest(bytea,text) VOLATILE",'raw catalog pin drift');
 await admin.query('BEGIN');
 try{
  await admin.query("GRANT SELECT(key_bytes) ON hft_secret.p3_master_invocation_key TO hf101_role_runtime");
  await admin.query("SET LOCAL ROLE hf101_role_runtime");assert.equal((await capsule(admin)).secret_safe,false);
 }finally{await admin.query('ROLLBACK');}
 await admin.query('BEGIN');
 try{
  await admin.query("GRANT USAGE ON SCHEMA hft_secret TO hf101_role_runtime");
  await admin.query("SET LOCAL ROLE hf101_role_runtime");assert.equal((await capsule(admin)).secret_safe,false);
 }finally{await admin.query('ROLLBACK');}
 await verifyReadAndRole(true);
 // Exact postflight query uses the same predicate as every application census.
 const f=await emp.query(providerCompatibleCatalog("SELECT 1 AS value",env));
 assert.equal(f.rows[0].crypto_safe,true);
 console.log('HF_PROVIDER_CRYPTO_ADMISSION_PG18=PASS; legacy, capsule-only, private key schema, account/reader/role catalog and actual read; exact wrapper KAT; seven adverse crypto changes and secret privilege denials');
}finally{await Promise.allSettled(clients.map(c=>c.end()));}
);assert.ok(idx>0);
  try{
   await installer.query(source.slice(0,idx));
   const queries=[
    "SELECT e.extversion,pg_get_userbyid(e.extowner) AS owner,n.nspname,pg_get_userbyid(n.nspowner) AS schema_owner FROM pg_extension e JOIN pg_namespace n ON n.oid=e.extnamespace WHERE extname='pgcrypto'",
    "SELECT n.nspname,pg_get_userbyid(p.proowner) AS owner,count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname IN('hft_crypto','hft_crypto_native') GROUP BY 1,2",
    "SELECT pg_get_userbyid(m.roleid) AS role,pg_get_userbyid(m.member) AS member,pg_get_userbyid(m.grantor) AS grantor,m.admin_option,m.inherit_option,m.set_option FROM pg_auth_members m WHERE 'hft_r1_crypto_adapter_owner' IN(pg_get_userbyid(m.roleid),pg_get_userbyid(m.member),pg_get_userbyid(m.grantor))",
    "SELECT r.rolname,n.nspname,has_schema_privilege(r.oid,n.oid,'USAGE') AS usage,has_schema_privilege(r.oid,n.oid,'CREATE') AS creates FROM pg_roles r CROSS JOIN pg_namespace n WHERE n.nspname IN('hft_crypto','hft_crypto_native') AND NOT r.rolsuper AND (has_schema_privilege(r.oid,n.oid,'USAGE') OR has_schema_privilege(r.oid,n.oid,'CREATE'))",
    "SELECT rolname,pg_has_role(oid,'hft_r1_crypto_adapter_owner','SET') AS can_set,pg_has_role(oid,'hft_r1_crypto_adapter_owner','USAGE') AS usage,pg_has_role(oid,'hft_r1_crypto_adapter_owner','MEMBER WITH ADMIN OPTION') AS admin FROM pg_roles WHERE NOT rolsuper AND rolname<>'hft_r1_crypto_adapter_owner' AND (pg_has_role(oid,'hft_r1_crypto_adapter_owner','SET') OR pg_has_role(oid,'hft_r1_crypto_adapter_owner','USAGE') OR pg_has_role(oid,'hft_r1_crypto_adapter_owner','MEMBER WITH ADMIN OPTION'))",
    "SELECT n.nspname FROM pg_namespace n WHERE n.nspname<>'hft_crypto' AND left(n.nspname,3)<>'pg_' AND n.nspname<>'information_schema' AND has_schema_privilege('hft_r1_crypto_adapter_owner',n.oid,'CREATE')"
   ];
   for(const sql of queries)console.error('HF_PROVIDER_FIXTURE_DIAGNOSTIC',JSON.stringify((await installer.query(sql)).rows));
  }finally{await installer.query('ROLLBACK');}
  throw err;
 }
 env.HFT_PROVIDER_CRYPTO_NATIVE_SHA256=(await admin.query(providerNativeCatalogSql)).rows[0].native_sha256;
 assert.match(env.HFT_PROVIDER_CRYPTO_NATIVE_SHA256,/^[0-9a-f]{64}$/);
 assert.equal((await capsule(emp,{})).crypto_safe,false);
 assert.equal((await capsule(emp)).crypto_safe,true);
 await verifyReadAndRole(false);
 await admin.query("SET ROLE hft_r1_p3_master_owner");
 try{
  assert.equal((await admin.query("SELECT encode(hft_crypto.digest(convert_to('abc','UTF8'),'sha256'),'hex') AS hash")).rows[0].hash,'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad');
  assert.equal((await admin.query("SELECT encode(hft_crypto.hmac(convert_to('Hi There','UTF8'),decode(repeat('0b',20),'hex'),'sha256'),'hex') AS hash")).rows[0].hash,'b0344c61d8db38535ca8afceaf0bf12b881dc200c9833da726e9376c2e32cff7');
  await assert.rejects(()=>admin.query("SELECT hft_crypto.digest('abc'::bytea,'sha512')"),/HF111_CRYPTO_ALGORITHM_DENIED/);
  await assert.rejects(()=>admin.query("SELECT hft_crypto_native.digest('abc'::bytea,'sha256')"),/permission denied/);
 }finally{await admin.query("RESET ROLE");}
 for(const c of [emp,role])for(const schema of ['hft_crypto','hft_crypto_native'])await assert.rejects(()=>c.query("SELECT "+schema+".digest('abc'::bytea,'sha256')"),/permission denied/);
 // Minimum P3 key catalog only. No real keys, no stock schema or stock writer.
 await admin.query("CREATE SCHEMA hft_secret AUTHORIZATION hft_r1_posting_owner; REVOKE ALL ON SCHEMA hft_secret FROM PUBLIC; CREATE TABLE hft_secret.p3_master_invocation_key(key_version integer PRIMARY KEY CHECK(key_version>0),key_bytes bytea NOT NULL CHECK(octet_length(key_bytes)>=32),not_before timestamptz NOT NULL,not_after timestamptz NOT NULL,revoked_at timestamptz,CHECK(not_before<not_after)); CREATE TABLE hft_secret.p3_master_decision_key(LIKE hft_secret.p3_master_invocation_key INCLUDING ALL); GRANT USAGE ON SCHEMA hft_secret TO hft_r1_p3_master_owner,hft_r1_p3_employee_bridge_owner; GRANT SELECT ON ALL TABLES IN SCHEMA hft_secret TO hft_r1_p3_master_owner,hft_r1_p3_employee_bridge_owner;");
 assert.equal((await capsule(role)).secret_safe,false);
 env.HFT_PROVIDER_P3_SECRET_CATALOG_SHA256=(await admin.query(providerSecretCatalogSql)).rows[0].secret_sha256;
 await verifyReadAndRole(true);
 for(const c of [emp,role])await assert.rejects(()=>c.query("SELECT key_bytes FROM hft_secret.p3_master_invocation_key"),/permission denied/);
 await rejectDrift("GRANT USAGE ON SCHEMA hft_crypto_native TO hf101_role_runtime",'raw schema access');
 await rejectDrift("GRANT USAGE ON SCHEMA hft_crypto_native TO PUBLIC",'PUBLIC raw schema access');
 await rejectDrift("CREATE FUNCTION hft_crypto_native.foreign_helper() RETURNS integer LANGUAGE sql AS 'SELECT 1'; ALTER EXTENSION pgcrypto ADD FUNCTION hft_crypto_native.foreign_helper()",'foreign extension member');
 await rejectDrift("CREATE OR REPLACE FUNCTION hft_crypto.digest(payload bytea,algorithm text) RETURNS bytea LANGUAGE plpgsql IMMUTABLE STRICT SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$ BEGIN RETURN payload; END $$",'wrapper body drift');
 await rejectDrift("GRANT EXECUTE ON FUNCTION hft_crypto.digest(bytea,text) TO hf101_gateway",'extra wrapper execution');
 await rejectDrift("GRANT hft_r1_crypto_adapter_owner TO hf101_role_runtime WITH SET TRUE, INHERIT FALSE, ADMIN FALSE",'unexpected role path');
 await rejectDrift("ALTER FUNCTION hft_crypto_native.digest(bytea,text) VOLATILE",'raw catalog pin drift');
 await admin.query('BEGIN');
 try{
  await admin.query("GRANT SELECT(key_bytes) ON hft_secret.p3_master_invocation_key TO hf101_role_runtime");
  await admin.query("SET LOCAL ROLE hf101_role_runtime");assert.equal((await capsule(admin)).secret_safe,false);
 }finally{await admin.query('ROLLBACK');}
 await admin.query('BEGIN');
 try{
  await admin.query("GRANT USAGE ON SCHEMA hft_secret TO hf101_role_runtime");
  await admin.query("SET LOCAL ROLE hf101_role_runtime");assert.equal((await capsule(admin)).secret_safe,false);
 }finally{await admin.query('ROLLBACK');}
 await verifyReadAndRole(true);
 // Exact postflight query uses the same predicate as every application census.
 const f=await emp.query(providerCompatibleCatalog("SELECT 1 AS value",env));
 assert.equal(f.rows[0].crypto_safe,true);
 console.log('HF_PROVIDER_CRYPTO_ADMISSION_PG18=PASS; legacy, capsule-only, private key schema, account/reader/role catalog and actual read; exact wrapper KAT; seven adverse crypto changes and secret privilege denials');
}finally{await Promise.allSettled(clients.map(c=>c.end()));}
