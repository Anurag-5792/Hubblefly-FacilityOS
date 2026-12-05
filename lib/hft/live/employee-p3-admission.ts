import {providerAdminOnly,providerCompatibleCatalog} from './provider-crypto-admission.ts';
import {createHash} from 'node:crypto';
import type {RoleSqlClient} from '../roles/role-postgres.ts';
import {EMPLOYEE_P3_BODY} from './employee-p3-pin.ts';
import {GOVERNED_MASTERS_BODY,GOVERNED_MASTERS_READ_BODY,GOVERNED_MASTERS_READ_FIELDS_BODY,GOVERNED_MASTERS_DECISION_BODY} from './governed-masters-pin.ts';

import {MANUFACTURING_BRIDGE_BODY,MANUFACTURING_MASTER_FIELDS_BODY,MANUFACTURING_READ_FIELDS_BODY,MANUFACTURING_READ_BODY,MANUFACTURING_DECISION_FIELDS_BODY,MANUFACTURING_DECISION_BODY,MANUFACTURING_TRANSITION_BODY,MANUFACTURING_AUDIT_BODY} from './manufacturing-version-pins.ts';

export const employeeP3CatalogSql=`SELECT p.prosrc AS body,
 (SELECT encode(sha256(convert_to(f.prosrc,'UTF8')),'hex') FROM pg_catalog.pg_proc f JOIN pg_catalog.pg_namespace fs ON fs.oid=f.pronamespace
 WHERE fs.nspname='hft_employee_login' AND f.proname='employee_login_context_v1'
 AND oidvectortypes(f.proargtypes)='text, text, text, text, bigint, bigint') AS context_sha,
 current_database() AS db,(SELECT oid::text FROM pg_database WHERE datname=current_database()) AS db_oid,
 (p.prosecdef AND p.prokind='f' AND p.provolatile='v' AND p.prorettype='pg_catalog.jsonb'::regtype
 AND oidvectortypes(p.proargtypes)='text, jsonb, jsonb, jsonb, text'
 AND p.proconfig=ARRAY['search_path=pg_catalog, pg_temp'] AND n.nspowner=o.oid
 AND o.rolname='hft_r1_p3_employee_bridge_owner'
 AND NOT(o.rolcanlogin OR o.rolinherit OR o.rolsuper OR o.rolcreatedb OR o.rolcreaterole OR o.rolreplication OR o.rolbypassrls)
 AND NOT EXISTS(SELECT 1 FROM pg_auth_members m WHERE m.member=o.oid)
 AND NOT has_database_privilege(o.oid,current_database(),'CREATE')
 AND NOT EXISTS(SELECT 1 FROM pg_namespace s WHERE s.oid<>n.oid AND left(s.nspname,3)<>'pg_' AND s.nspname<>'information_schema' AND has_schema_privilege(o.oid,s.oid,'CREATE'))
 AND (SELECT count(*) FROM pg_class c JOIN pg_namespace s ON s.oid=c.relnamespace WHERE (s.nspname,c.relname) IN(('hft_secret','p3_master_invocation_key'),('hft_secret','p3_master_decision_key'),('hft','posting_session'),('hft','approval_human'),('hft','approval_human_login'),('hft','approval_human_revocation'),('hft','employee_person_link'),('hft','employee_person_link_revocation'),('hft','p3_master_actor_grant'),('hft','p3_master_actor_grant_revocation'),('hft','employee'),('hft','employee_revision'),('hft_app_roles','identity_binding')) AND has_table_privilege(o.oid,c.oid,'SELECT'))=13
 AND NOT EXISTS(SELECT 1 FROM pg_class c JOIN pg_namespace s ON s.oid=c.relnamespace WHERE s.oid<>n.oid AND left(s.nspname,3)<>'pg_' AND s.nspname<>'information_schema'
 AND ((c.relkind IN('r','p','v','m','f') AND (has_table_privilege(o.oid,c.oid,'INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER,MAINTAIN,SELECT WITH GRANT OPTION') OR (has_table_privilege(o.oid,c.oid,'SELECT') AND (s.nspname,c.relname) NOT IN(('hft_secret','p3_master_invocation_key'),('hft_secret','p3_master_decision_key'),('hft','posting_session'),('hft','approval_human'),('hft','approval_human_login'),('hft','approval_human_revocation'),('hft','employee_person_link'),('hft','employee_person_link_revocation'),('hft','p3_master_actor_grant'),('hft','p3_master_actor_grant_revocation'),('hft','employee'),('hft','employee_revision'),('hft_app_roles','identity_binding'))))) OR (c.relkind='S' AND has_sequence_privilege(o.oid,c.oid,'SELECT,USAGE,UPDATE'))))
 AND (SELECT count(*) FROM pg_attribute ca JOIN pg_class c ON c.oid=ca.attrelid JOIN pg_namespace s ON s.oid=c.relnamespace WHERE ca.attnum>0 AND NOT ca.attisdropped AND (s.nspname,c.relname,ca.attname) IN(('hft','posting_session','session_id'),('hft','posting_session','actor_subject'),('hft','posting_session','expires_at'),('hft_app_roles','identity_binding','subject'),('hft_app_roles','identity_binding','legal_entity_id'),('hft_app_roles','identity_binding','employee_id'),('hft_app_roles','identity_binding','person_id'),('hft_app_roles','identity_binding','active')) AND has_column_privilege(o.oid,c.oid,ca.attnum,'INSERT'))=8
 AND NOT EXISTS(SELECT 1 FROM pg_attribute ca JOIN pg_class c ON c.oid=ca.attrelid JOIN pg_namespace s ON s.oid=c.relnamespace WHERE s.oid<>n.oid AND left(s.nspname,3)<>'pg_' AND s.nspname<>'information_schema' AND c.relkind IN('r','p','v','m','f') AND ca.attnum>0 AND NOT ca.attisdropped
 AND (has_column_privilege(o.oid,c.oid,ca.attnum,'UPDATE,REFERENCES,SELECT WITH GRANT OPTION,INSERT WITH GRANT OPTION') OR (has_column_privilege(o.oid,c.oid,ca.attnum,'SELECT') AND (s.nspname,c.relname) NOT IN(('hft_secret','p3_master_invocation_key'),('hft_secret','p3_master_decision_key'),('hft','posting_session'),('hft','approval_human'),('hft','approval_human_login'),('hft','approval_human_revocation'),('hft','employee_person_link'),('hft','employee_person_link_revocation'),('hft','p3_master_actor_grant'),('hft','p3_master_actor_grant_revocation'),('hft','employee'),('hft','employee_revision'),('hft_app_roles','identity_binding'))) OR (has_column_privilege(o.oid,c.oid,ca.attnum,'INSERT') AND (s.nspname,c.relname,ca.attname) NOT IN(('hft','posting_session','session_id'),('hft','posting_session','actor_subject'),('hft','posting_session','expires_at'),('hft_app_roles','identity_binding','subject'),('hft_app_roles','identity_binding','legal_entity_id'),('hft_app_roles','identity_binding','employee_id'),('hft_app_roles','identity_binding','person_id'),('hft_app_roles','identity_binding','active')))))
 AND (SELECT count(*) FROM pg_proc f JOIN pg_namespace s ON s.oid=f.pronamespace WHERE (s.nspname,f.proname,oidvectortypes(f.proargtypes)) IN(('hft_crypto','hmac','bytea, bytea, text'),('hft_crypto','digest','bytea, text'),('hft','p2_length_prefixed_v1','text[]'),('hft','p3_master_digest_v1','jsonb'),('hft','p3_master_fields_v1','jsonb'),('hft','p3_employee_decision_digest_v1','jsonb'),('hft','p3_employee_decision_fields_v1','jsonb'),('hft','p3_master_read_digest_v1','jsonb'),('hft','p3_master_read_fields_v1','jsonb'),('hft','p3_submit_master_change_v1','jsonb, jsonb'),('hft','p3_decide_apply_employee_v1','jsonb, jsonb'),('hft','p3_read_masters_v1','jsonb, jsonb'),('hft_employee_login','employee_login_context_v1','text, text, text, text, bigint, bigint')) AND has_function_privilege(o.oid,f.oid,'EXECUTE'))=13
 AND NOT EXISTS(SELECT 1 FROM pg_proc f JOIN pg_namespace s ON s.oid=f.pronamespace WHERE s.oid<>n.oid AND left(s.nspname,3)<>'pg_' AND s.nspname<>'information_schema' AND (has_function_privilege(o.oid,f.oid,'EXECUTE WITH GRANT OPTION') OR (has_function_privilege(o.oid,f.oid,'EXECUTE') AND (s.nspname,f.proname,oidvectortypes(f.proargtypes)) NOT IN(('hft_crypto','hmac','bytea, bytea, text'),('hft_crypto','digest','bytea, text'),('hft','p2_length_prefixed_v1','text[]'),('hft','p3_master_digest_v1','jsonb'),('hft','p3_master_fields_v1','jsonb'),('hft','p3_employee_decision_digest_v1','jsonb'),('hft','p3_employee_decision_fields_v1','jsonb'),('hft','p3_master_read_digest_v1','jsonb'),('hft','p3_master_read_fields_v1','jsonb'),('hft','p3_submit_master_change_v1','jsonb, jsonb'),('hft','p3_decide_apply_employee_v1','jsonb, jsonb'),('hft','p3_read_masters_v1','jsonb, jsonb'),('hft_employee_login','employee_login_context_v1','text, text, text, text, bigint, bigint')))))
 AND current_user=session_user AND u.rolname='hft_r1_p3_employee_np_login'
 AND u.rolcanlogin AND NOT(u.rolinherit OR u.rolsuper OR u.rolcreatedb OR u.rolcreaterole OR u.rolreplication OR u.rolbypassrls)
 AND current_setting('server_version_num')='180007' AND NOT pg_is_in_recovery()
 AND current_setting('session_replication_role')='origin'
 AND (SELECT count(*) FROM pg_auth_members m WHERE m.member=u.oid)=1
 AND EXISTS(SELECT 1 FROM pg_auth_members m JOIN pg_roles r ON r.oid=m.roleid
  WHERE m.member=u.oid AND r.rolname='hft_r1_p3_master_runtime' AND NOT m.admin_option AND NOT m.inherit_option AND NOT m.set_option)
 AND NOT pg_has_role(u.oid,o.oid,'MEMBER')
 AND NOT pg_has_role(u.oid,'hft_r1_p3_master_runtime','SET') AND NOT pg_has_role(u.oid,'hft_r1_p3_master_runtime','USAGE')
 AND NOT has_database_privilege(u.oid,current_database(),'CREATE')
 AND NOT EXISTS(SELECT 1 FROM pg_namespace s WHERE left(s.nspname,3)<>'pg_' AND s.nspname<>'information_schema' AND has_schema_privilege(u.oid,s.oid,'CREATE'))
 AND has_schema_privilege(u.oid,n.oid,'USAGE') AND NOT has_schema_privilege(u.oid,n.oid,'USAGE WITH GRANT OPTION')
 AND has_function_privilege(u.oid,p.oid,'EXECUTE') AND NOT has_function_privilege(u.oid,p.oid,'EXECUTE WITH GRANT OPTION')
 AND NOT EXISTS(SELECT 1 FROM pg_proc f JOIN pg_namespace s ON s.oid=f.pronamespace WHERE left(s.nspname,3)<>'pg_' AND s.nspname<>'information_schema' AND f.oid<>p.oid AND has_function_privilege(u.oid,f.oid,'EXECUTE'))
 AND NOT EXISTS(SELECT 1 FROM pg_class c JOIN pg_namespace s ON s.oid=c.relnamespace WHERE left(s.nspname,3)<>'pg_' AND s.nspname<>'information_schema'
  AND ((c.relkind IN('r','p','v','m','f') AND has_table_privilege(u.oid,c.oid,'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER,MAINTAIN'))
   OR (c.relkind='S' AND has_sequence_privilege(u.oid,c.oid,'USAGE,SELECT,UPDATE'))))
 AND NOT EXISTS(SELECT 1 FROM pg_attribute a JOIN pg_class c ON c.oid=a.attrelid JOIN pg_namespace s ON s.oid=c.relnamespace WHERE left(s.nspname,3)<>'pg_' AND s.nspname<>'information_schema' AND c.relkind IN('r','p','v','m','f') AND a.attnum>0 AND NOT a.attisdropped AND has_column_privilege(u.oid,c.oid,a.attnum,'SELECT,INSERT,UPDATE,REFERENCES'))
 AND NOT EXISTS(SELECT 1 FROM aclexplode(COALESCE(p.proacl,acldefault('f',p.proowner))) a WHERE a.grantee=0)
 AND NOT EXISTS(SELECT 1 FROM aclexplode(COALESCE(n.nspacl,acldefault('n',n.nspowner))) a WHERE a.grantee=0)
 AND (SELECT count(*) FROM pg_proc f WHERE f.pronamespace=n.oid)=2
 AND (SELECT count(*) FROM pg_class c WHERE c.relnamespace=n.oid AND c.relkind IN('r','p','v','m','f','S'))=1
 AND EXISTS(SELECT 1 FROM pg_class c JOIN pg_trigger t ON t.tgrelid=c.oid JOIN pg_proc f ON f.oid=t.tgfoid
 WHERE c.relnamespace=n.oid AND c.relname='binding_event' AND c.relowner=o.oid
 AND t.tgname='immutable_binding_event' AND t.tgenabled='A' AND t.tgtype=58 AND NOT t.tgisinternal AND t.tgqual IS NULL AND t.tgnargs=0
 AND f.pronamespace=n.oid AND f.proname='deny_binding_event_change_v1' AND f.pronargs=0 AND f.proowner=o.oid AND NOT f.prosecdef
 AND f.prosrc=E'\\nBEGIN RAISE EXCEPTION ''HF111_BINDING_AUDIT_IMMUTABLE''; END ')
 ) AS safe FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace JOIN pg_roles o ON o.oid=p.proowner
 JOIN pg_roles u ON u.rolname=current_user WHERE n.nspname='hft_p3_employee' AND p.proname='execute_v1'`;
export const governedMastersCatalogSql=employeeP3CatalogSql
 .replaceAll("('hft_app_roles','identity_binding')","('hft_app_roles','identity_binding'),('hft','item'),('hft','p3_master_change_request')")
 .replace("=13\n AND NOT EXISTS(SELECT 1 FROM pg_class","=15\n AND NOT EXISTS(SELECT 1 FROM pg_class")
 .replaceAll("('hft_employee_login','employee_login_context_v1','text, text, text, text, bigint, bigint')","('hft_employee_login','employee_login_context_v1','text, text, text, text, bigint, bigint'),('hft','p3_nonemployee_decision_fields_v1','jsonb'),('hft','p3_nonemployee_decision_digest_v1','jsonb'),('hft','p3_decide_apply_nonemployee_v1','jsonb, jsonb')")
 .replace("=13\n AND NOT EXISTS(SELECT 1 FROM pg_proc","=16\n AND NOT EXISTS(SELECT 1 FROM pg_proc");
export function compatibleEmployeeP3CatalogSql(sql:string,e:Readonly<Record<string,string|undefined>>={}){
 const member="NOT EXISTS(SELECT 1 FROM pg_auth_members m WHERE m.member=o.oid)";
 if(sql.split(member).length!==2)throw Error('HF111_OWNER_CENSUS_ANCHOR_DENIED');
 return providerCompatibleCatalog(sql.replace(member,()=>"(CASE WHEN EXISTS(SELECT 1 FROM pg_namespace WHERE nspname='hft_crypto_native') THEN ("+providerAdminOnly('o')+") ELSE "+member+" END)"),e,[
  {alias:'f',anchor:"(has_function_privilege(o.oid,f.oid,'EXECUTE WITH GRANT OPTION')"},
  {alias:'f',anchor:"f.oid<>p.oid AND has_function_privilege(u.oid,f.oid,'EXECUTE')"}
 ]);
}
export async function assertEmployeeP3Catalog(c:RoleSqlClient,expected:{db:string;oid:string},governed=false,manufacturing=false,e:Readonly<Record<string,string|undefined>>={}){
 const {rows}=await c.query<{body:string;context_sha:string;db:string;db_oid:string;safe:boolean;crypto_safe:boolean}>(compatibleEmployeeP3CatalogSql(governed?governedMastersCatalogSql:employeeP3CatalogSql,e));
 const a=rows[0];
 if(rows.length!==1||!a||a.body!==(manufacturing?MANUFACTURING_BRIDGE_BODY:governed?GOVERNED_MASTERS_BODY:EMPLOYEE_P3_BODY)||a.context_sha!=='60f09abd2701c1dda282ff648a0fe8cd7cf0a58d241a6c02022238bcdebf5d29'||a.db!==expected.db||a.db_oid!==expected.oid||a.safe!==true||a.crypto_safe!==true)
 throw Error('HF111_CATALOG_DENIED');
 // The independently accepted installer supplies the native dependency digest.
 // Include all application-schema functions invoked by the bridge, their
 // owners and configuration; no key bytes or corporate rows enter this pin.
 const deps=await c.query<{name:string;body:string;owner:string;config:unknown;definer:boolean;volatility:string;acl:string}>(`SELECT s.nspname||'.'||f.proname||'('||oidvectortypes(f.proargtypes)||')' AS name,
 f.prosrc AS body,pg_get_userbyid(f.proowner) AS owner,f.proconfig AS config,f.prosecdef AS definer,f.provolatile AS volatility,COALESCE(f.proacl::text,'') AS acl
 FROM pg_proc f JOIN pg_namespace s ON s.oid=f.pronamespace
 WHERE (s.nspname='hft' AND f.proname IN('p2_length_prefixed_v1','p3_master_digest_v1','p3_master_fields_v1','p3_employee_decision_digest_v1','p3_employee_decision_fields_v1','p3_master_read_digest_v1','p3_master_read_fields_v1','p3_submit_master_change_v1','p3_decide_apply_employee_v1','p3_read_masters_v1'${governed?",'p3_nonemployee_decision_fields_v1','p3_nonemployee_decision_digest_v1','p3_decide_apply_nonemployee_v1'":""}))
 OR (s.nspname='hft_p3_employee' AND f.proname='deny_binding_event_change_v1')
 ${manufacturing?"OR (s.nspname='hft' AND f.proname IN('hf113_version_transition_guard_v1','hf113_version_audit_guard_v1'))":""}
 ORDER BY 1`);
 if(deps.rows.length!==(manufacturing?16:governed?14:11))throw Error('HF111_DEPENDENCY_CATALOG_DENIED');
 if(governed){
  const pins:Record<string,string>=manufacturing?{
   'hft.p3_master_fields_v1(jsonb)':MANUFACTURING_MASTER_FIELDS_BODY,'hft.p3_master_read_fields_v1(jsonb)':MANUFACTURING_READ_FIELDS_BODY,
   'hft.p3_read_masters_v1(jsonb, jsonb)':MANUFACTURING_READ_BODY,'hft.p3_nonemployee_decision_fields_v1(jsonb)':MANUFACTURING_DECISION_FIELDS_BODY,
   'hft.p3_decide_apply_nonemployee_v1(jsonb, jsonb)':MANUFACTURING_DECISION_BODY,
   'hft.hf113_version_transition_guard_v1()':MANUFACTURING_TRANSITION_BODY,'hft.hf113_version_audit_guard_v1()':MANUFACTURING_AUDIT_BODY
  }:{'hft.p3_master_read_fields_v1(jsonb)':GOVERNED_MASTERS_READ_FIELDS_BODY,'hft.p3_read_masters_v1(jsonb, jsonb)':GOVERNED_MASTERS_READ_BODY,'hft.p3_decide_apply_nonemployee_v1(jsonb, jsonb)':GOVERNED_MASTERS_DECISION_BODY};
  if(Object.entries(pins).some(([name,body])=>!deps.rows.some(row=>row.name===name&&row.body===body)))throw Error('HF112_NATIVE_PIN_DENIED');
  const writer=deps.rows.find(row=>row.name==='hft.p3_decide_apply_nonemployee_v1(jsonb, jsonb)');
  if(!writer||writer.owner!=='hft_r1_p3_master_owner'||writer.definer!==true||writer.volatility!=='v'||JSON.stringify(writer.config)!==JSON.stringify(['search_path=pg_catalog, pg_temp']))throw Error('HF112_NATIVE_OWNER_DENIED');
 }
 const bound=deps.rows.map(x=>[x.name,x.body,x.owner,x.config,x.definer,x.volatility,x.acl]);
 if(!manufacturing)return createHash('sha256').update(JSON.stringify(bound)).digest('hex');
 if(!governed)throw Error('HF113_PROFILE_DENIED');
 const extra=(await c.query<{projection:string;safe:boolean}>(`SELECT pg_get_viewdef(v.oid,false) AS projection,
  (v.relkind='v' AND c.relkind='r'
  AND (SELECT count(*) FROM pg_trigger t WHERE t.tgrelid=c.oid AND NOT t.tgisinternal)=3
  AND NOT EXISTS(SELECT 1 FROM pg_trigger t JOIN pg_proc f ON f.oid=t.tgfoid JOIN pg_namespace fs ON fs.oid=f.pronamespace
   WHERE t.tgrelid=c.oid AND NOT t.tgisinternal AND NOT (
    fs.nspname='hft' AND t.tgenabled='A' AND t.tgqual IS NULL AND t.tgattr::text='' AND t.tgnargs=0 AND t.tgparentid=0
    AND ((t.tgname='hf113_version_transition' AND t.tgtype=31 AND NOT t.tgdeferrable AND t.tgconstraint=0 AND f.proname='hf113_version_transition_guard_v1' AND NOT f.prosecdef)
    OR (t.tgname='hf113_version_no_truncate' AND t.tgtype=34 AND NOT t.tgdeferrable AND t.tgconstraint=0 AND f.proname='hf113_version_transition_guard_v1' AND NOT f.prosecdef)
    OR (t.tgname='hf113_version_audit' AND t.tgtype=21 AND t.tgdeferrable AND t.tginitdeferred AND t.tgconstraint<>0 AND f.proname='hf113_version_audit_guard_v1' AND f.prosecdef AND f.proowner=o.oid))))
  AND has_table_privilege(o.oid,c.oid,'SELECT') AND has_table_privilege(o.oid,c.oid,'INSERT')
  AND NOT has_table_privilege(o.oid,c.oid,'UPDATE,DELETE,TRUNCATE,TRIGGER,MAINTAIN,REFERENCES,SELECT WITH GRANT OPTION,INSERT WITH GRANT OPTION')
  AND (SELECT count(*) FROM pg_attribute a WHERE a.attrelid=c.oid AND a.attnum>0 AND NOT a.attisdropped AND has_column_privilege(o.oid,c.oid,a.attnum,'UPDATE'))=1
  AND has_column_privilege(o.oid,c.oid,'state','UPDATE') AND NOT has_column_privilege(o.oid,c.oid,'state','UPDATE WITH GRANT OPTION')
  AND NOT pg_has_role(o.oid,c.relowner,'MEMBER')) AS safe
  FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
  JOIN pg_class v ON v.relnamespace=n.oid AND v.relname='p3_master_read_v1'
  JOIN pg_roles o ON o.rolname='hft_r1_p3_master_owner'
  WHERE n.nspname='hft' AND c.relname='item_version_catalog'`)).rows;
 const transition=deps.rows.find(x=>x.name==='hft.hf113_version_transition_guard_v1()'),audit=deps.rows.find(x=>x.name==='hft.hf113_version_audit_guard_v1()');
 if(extra.length!==1||extra[0].safe!==true||!transition||transition.definer!==false||!audit||audit.owner!=='hft_r1_p3_master_owner'||audit.definer!==true||[transition,audit].some(x=>JSON.stringify(x.config)!==JSON.stringify(['search_path=pg_catalog, pg_temp'])))throw Error('HF113_VERSION_CATALOG_DENIED');
 return createHash('sha256').update(JSON.stringify([bound,extra[0].projection])).digest('hex');
}
