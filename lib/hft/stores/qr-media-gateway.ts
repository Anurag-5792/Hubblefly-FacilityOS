import {providerAdminOnly,providerCompatibleCatalog} from '../live/provider-crypto-admission.ts';
import {createHash} from 'node:crypto';
import {createRequire} from 'node:module';
import {assertEmployeeGatewayProfile,type EmployeeIdentity} from '../live/employee-login-backend.ts';
import {assertVerifiedLiveTls} from '../live/live-tls.ts';
import type {RoleSqlClient,RoleSqlPool} from '../roles/role-postgres.ts';
import {qrMediaProfileAdmitted} from './qr-media-profile.ts';
import {QR_MEDIA_FUNCTION_PINS} from './qr-media-pins.ts';
type Env=Readonly<Record<string,string|undefined>>;
type Actor=EmployeeIdentity&{exp:number};
type Pool=RoleSqlPool&{end():Promise<void>};
const gateway='hft_r1_qr_media_np_login',owner='hft_r1_qr_media_owner';
const writes=['ISSUE_LABEL','REPRINT','REVOKE','CAPTURE','PUBLISH_PRIMARY'];
const allowedReads=['hft.item','hft.item_version_catalog','hft.item_version_photo_coverage_v1','hft.item_version_current_primary','hft.item_photo_asset','hft.warehouse','hft.location','hft.supplier','hft.employee','hft.supplier_invoice','hft.grn','hft.grn_partial_receipt','hft.material_issue','hft.material_return','hft.opening_count_session','hft.serial_registry','hft.stock_account','hft_app_roles.scope_lock'];
const allowedInserts=['hft.item_photo_asset','hft.item_version_photo_link','hft.item_version_photo_link_revocation'];
export async function admitQrMediaCatalog(c:RoleSqlClient,e:Env,target:{db:string;oid:string}){
 // Exact database supplied by the production TLS wrapper or the private
 // disposable qualification; no request field controls this binding.
 const ids=(await c.query("SELECT current_database() AS db,(SELECT oid::text FROM pg_database WHERE datname=current_database()) AS oid,current_user AS actor,session_user AS login,current_setting('server_version_num') AS version,pg_is_in_recovery() AS replica,current_setting('session_replication_role') AS replication,(SELECT rolcanlogin AND NOT(rolsuper OR rolcreaterole OR rolcreatedb OR rolreplication OR rolbypassrls) FROM pg_roles WHERE rolname=current_user) AS restricted,(SELECT count(*)::int FROM pg_roles r WHERE r.rolname IN('hft_r1_qr_media_np_login','hft_r1_qr_media_owner') AND NOT(r.rolinherit OR r.rolsuper OR r.rolcreatedb OR r.rolcreaterole OR r.rolreplication OR r.rolbypassrls) AND "+providerAdminOnly('r')+") AS members_safe,(SELECT pg_get_userbyid(nspowner) FROM pg_namespace WHERE nspname='hft_qr_media') AS schema_owner,has_schema_privilege(current_user,'hft_qr_media','USAGE') AS usage,has_schema_privilege(current_user,'hft_qr_media','CREATE') AS creates")).rows;
 const i=ids[0];if(ids.length!==1||i.db!==target.db||i.oid!==target.oid||i.actor!==gateway||i.login!==gateway||i.version!=='180007'||i.replica!==false||i.replication!=='origin'||i.restricted!==true||i.members_safe!==2||i.schema_owner!==owner||i.usage!==true||i.creates!==false)throw Error('HF102_DB_IDENTITY_DENIED');
 const fs=(await c.query("SELECT n.nspname||'.'||p.proname AS name,oidvectortypes(p.proargtypes) AS args,p.prosrc AS body,p.prosecdef AS definer,p.provolatile AS volatility,p.proconfig AS config,p.prokind AS kind,r.rolname AS owner,NOT(r.rolcanlogin OR r.rolsuper OR r.rolbypassrls OR r.rolcreatedb OR r.rolcreaterole OR r.rolreplication) AS secure,has_function_privilege(current_user,p.oid,'EXECUTE') AS executable,EXISTS(SELECT 1 FROM aclexplode(COALESCE(p.proacl,acldefault('f',p.proowner))) a WHERE a.grantee=0 AND a.privilege_type='EXECUTE') AS public_execute FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace JOIN pg_roles r ON r.oid=p.proowner WHERE n.nspname='hft_qr_media' OR (n.nspname='hft' AND p.proname IN('hf102_primary_link_v1','hf102_primary_revoke_v1'))")).rows;
 if(fs.length!==Object.keys(QR_MEDIA_FUNCTION_PINS).length||new Set(fs.map(f=>f.name)).size!==fs.length)throw Error('HF102_FUNCTION_CATALOG_DENIED');
 for(const f of fs){const pin=QR_MEDIA_FUNCTION_PINS[String(f.name)];if(!pin||f.args!==pin.args||typeof f.body!=='string'||createHash('sha256').update(f.body).digest('hex')!==pin.sha256||f.definer!==pin.definer||f.volatility!==pin.volatility||f.kind!=='f'||f.secure!==true||f.owner!==(String(f.name).startsWith('hft_qr_media.')?owner:'hft_engineering')||JSON.stringify(f.config)!=='["search_path=pg_catalog, pg_temp"]'||f.public_execute!==false||f.executable!==(f.name==='hft_qr_media.dispatch_v1'))throw Error('HF102_FUNCTION_CATALOG_DENIED');}
 const acl=(await c.query(providerCompatibleCatalog("SELECT (SELECT count(*)::int FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace WHERE left(n.nspname,3)<>'pg_' AND n.nspname<>'information_schema' AND ((c.relkind IN('r','p','v','m','f') AND has_table_privilege(current_user,c.oid,'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER,MAINTAIN')) OR (c.relkind='S' AND has_sequence_privilege(current_user,c.oid,'SELECT,USAGE,UPDATE')))) AS tables,(SELECT count(*)::int FROM pg_attribute a JOIN pg_class c ON c.oid=a.attrelid JOIN pg_namespace n ON n.oid=c.relnamespace WHERE left(n.nspname,3)<>'pg_' AND n.nspname<>'information_schema' AND c.relkind IN('r','p','v','m','f') AND a.attnum>0 AND NOT a.attisdropped AND has_column_privilege(current_user,c.oid,a.attnum,'SELECT,INSERT,UPDATE,REFERENCES')) AS columns,(SELECT count(*)::int FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE left(n.nspname,3)<>'pg_' AND n.nspname<>'information_schema' AND NOT(n.nspname='hft_qr_media' AND p.proname='dispatch_v1') AND has_function_privilege(current_user,p.oid,'EXECUTE')) AS functions",e,[{alias:'p',anchor:"has_function_privilege(current_user,p.oid,'EXECUTE')"}]))).rows;
 if(acl.length!==1||acl[0].tables!==0||acl[0].columns!==0||acl[0].functions!==0||acl[0].crypto_safe!==true)throw Error('HF102_GATEWAY_ACL_DENIED');
 const rights=(await c.query("SELECT n.nspname||'.'||t.relname AS name,has_table_privilege($1,t.oid,'SELECT') AS rd,has_table_privilege($1,t.oid,'INSERT') AS ins,has_table_privilege($1,t.oid,'UPDATE,DELETE,TRUNCATE,TRIGGER,MAINTAIN,SELECT WITH GRANT OPTION,INSERT WITH GRANT OPTION') AS excess,has_table_privilege($1,t.oid,'REFERENCES') AS refs FROM pg_class t JOIN pg_namespace n ON n.oid=t.relnamespace WHERE left(n.nspname,3)<>'pg_' AND n.nspname NOT IN('information_schema','hft_qr_media') AND t.relkind IN('r','p','v','m','f')",[owner])).rows;
 const required=new Set(allowedReads);
 for(const row of rights){const n=String(row.name);if(row.excess===true||row.rd===true&&!required.has(n)&&n!=='hft.ops_a2_transfer_document'||row.ins===true&&!allowedInserts.includes(n)||row.refs===true&&!['hft.item_version_catalog','hft_app_roles.scope_lock'].includes(n))throw Error('HF102_OWNER_ACL_DENIED');if(row.rd===true)required.delete(n);}
 if(required.size||allowedInserts.some(n=>!rights.some(row=>row.name===n&&row.ins===true)))throw Error('HF102_OWNER_ACL_DENIED');
 const triggers=(await c.query("SELECT n.nspname||'.'||t.relname AS relation,g.tgname AS name,g.tgenabled AS enabled,g.tgtype::int AS type,p.proname AS fn,pg_get_userbyid(p.proowner) AS fn_owner,fn_ns.nspname AS fn_schema,p.pronargs AS fn_args,g.tgqual IS NULL AND g.tgnargs=0 AND g.tgattr::text='' AND g.tgparentid=0 AND g.tgconstraint=0 AS exact FROM pg_trigger g JOIN pg_class t ON t.oid=g.tgrelid JOIN pg_namespace n ON n.oid=t.relnamespace JOIN pg_proc p ON p.oid=g.tgfoid JOIN pg_namespace fn_ns ON fn_ns.oid=p.pronamespace WHERE NOT g.tgisinternal AND (n.nspname='hft_qr_media' OR g.tgname IN('hf102_current_primary_insert','hf102_current_primary_revoke'))")).rows;
 const expected=['hft_qr_media.label','hft_qr_media.label_event','hft_qr_media.photo_capture','hft_qr_media.photo_publication'];
 if(triggers.length!==6||triggers.some(t=>t.exact!==true||t.fn_args!==0||t.fn_schema!==(String(t.relation).startsWith('hft_qr_media.')?'hft_qr_media':'hft')||t.fn_owner!==(String(t.relation).startsWith('hft_qr_media.')?owner:'hft_engineering'))||expected.some(n=>!triggers.some(t=>t.relation===n&&t.name==='immutable_evidence'&&t.enabled==='A'&&t.type===58&&t.fn==='deny_change_v1'))||!triggers.some(t=>t.relation==='hft.item_version_photo_link'&&t.name==='hf102_current_primary_insert'&&t.enabled==='A'&&t.type===5&&t.fn==='hf102_primary_link_v1')||!triggers.some(t=>t.relation==='hft.item_version_photo_link_revocation'&&t.name==='hf102_current_primary_revoke'&&t.enabled==='A'&&t.type===5&&t.fn==='hf102_primary_revoke_v1'))throw Error('HF102_HISTORY_TRIGGER_DENIED');
}
export async function admitQrMediaConnection(c:RoleSqlClient,e:Env){
 assertVerifiedLiveTls(c,e.HFT_ROLE_PG_HOST!,5432);
 return admitQrMediaCatalog(c,e,{db:e.HFT_ROLE_PG_DATABASE!,oid:'16397'});
}
export async function qrMediaRequest(e:Env,a:Actor,w:string,payload:Record<string,unknown>):Promise<Record<string,unknown>>{
 if(!qrMediaProfileAdmitted(e)||a.exp<=Date.now()/1000||(e.HFT_HF102_QR_MEDIA_PG_PASSWORD??'').length<16||(e.HFT_HF102_QR_MEDIA_PG_PASSWORD??'').length>4096)throw Error('HF102_PROFILE_OR_SESSION_DENIED');
 assertEmployeeGatewayProfile(e);
 const pg=createRequire(import.meta.url)('pg') as {Pool:new(options:Record<string,unknown>)=>Pool};
 const pool=new pg.Pool({host:e.HFT_ROLE_PG_HOST,port:5432,database:e.HFT_ROLE_PG_DATABASE,user:gateway,password:e.HFT_HF102_QR_MEDIA_PG_PASSWORD,ssl:{rejectUnauthorized:true,servername:e.HFT_ROLE_PG_HOST,ca:e.HFT_ROLE_PG_CA_PEM,minVersion:'TLSv1.2'},max:1,connectionTimeoutMillis:4000,statement_timeout:10000,allowExitOnIdle:true});
 let c:RoleSqlClient|undefined;
 try{c=await pool.connect();const client=c;return await executeQrMediaOnConnection(client,a,w,payload,()=>admitQrMediaConnection(client,e));}
 finally{c?.release(true);await pool.end();}
}
/** The exact same checked transaction runs in the isolated qualification. */
export async function executeQrMediaOnConnection(c:RoleSqlClient,a:Actor,w:string,payload:Record<string,unknown>,admit:()=>Promise<void>):Promise<Record<string,unknown>>{
 const write=writes.includes(String(payload.action));let begun=false,committing=false;
 try{
  await admit();await c.query("SET lock_timeout='2500ms'");
  const lock=await c.query<{pid:number}>(write?'SELECT pg_advisory_lock(1212568624,77),pg_backend_pid() AS pid':'SELECT pg_advisory_lock_shared(1212568624,77),pg_backend_pid() AS pid');
  const pid=lock.rows[0]?.pid;if(lock.rows.length!==1||!Number.isSafeInteger(pid))throw Error('HF102_SESSION_FENCE_DENIED');
  await c.query(write?'BEGIN ISOLATION LEVEL SERIALIZABLE':'BEGIN ISOLATION LEVEL REPEATABLE READ READ ONLY');begun=true;
  await c.query("SET LOCAL lock_timeout='2500ms'");
  const held=await c.query<{pid:number;held:boolean}>("SELECT pg_backend_pid() AS pid,EXISTS(SELECT 1 FROM pg_locks WHERE locktype='advisory' AND database=(SELECT oid FROM pg_database WHERE datname=current_database()) AND pid=pg_backend_pid() AND classid=1212568624::oid AND objid=77::oid AND objsubid=2 AND mode=$1 AND granted) AS held",[write?'ExclusiveLock':'ShareLock']);
  if(held.rows.length!==1||held.rows[0].pid!==pid||held.rows[0].held!==true||a.exp<=Date.now()/1000)throw Error('HF102_SESSION_FENCE_DENIED');
  await admit();
  const out=await c.query<{value:Record<string,unknown>}>('SELECT hft_qr_media.dispatch_v1($1,$2,$3,$4,$5::bigint,$6::bigint,$7,$8,$9::jsonb) AS value',[a.legalEntityId,a.employeeId,a.subject,a.personId,a.loginVersion,a.employeeVersion,a.siteId,w,JSON.stringify(payload)]);
  const value=out.rows[0]?.value;if(out.rows.length!==1||!value||typeof value.state!=='string'||value.stockChanged!==false||a.exp<=Date.now()/1000)throw Error('HF102_READBACK_DENIED');
  committing=true;await c.query('COMMIT');begun=false;return value;
 }catch(err){if(begun&&!committing)try{await c.query('ROLLBACK');}catch{if(write)throw Error('HF102_COMMIT_UNCONFIRMED');}if(committing&&write)throw Error('HF102_COMMIT_UNCONFIRMED');throw err;}
}
