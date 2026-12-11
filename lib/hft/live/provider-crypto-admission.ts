/** HF111 provider crypto boundary: same-census, fail-closed admission.
 * Original Chat13 capsule: 2c3e6748e872793836c51b6392fd620c65a55563.
 * Pins bind catalog metadata, never key values. An independently admitted
 * provider digest is required when the private native capsule exists.
 */
type Env=Readonly<Record<string,string|undefined>>;
const hex=/^[0-9a-f]{64}$/;
const pin=(x:string|undefined)=>x&&hex.test(x)&&x!=='0'.repeat(64)?"'"+x+"'":"NULL";
export const PROVIDER_DIGEST_BODY=" BEGIN IF algorithm IS DISTINCT FROM 'sha256' THEN RAISE EXCEPTION 'HF111_CRYPTO_ALGORITHM_DENIED' USING ERRCODE='22023'; END IF; RETURN hft_crypto_native.digest(payload,'sha256'); END ";
export const PROVIDER_HMAC_BODY=" BEGIN IF algorithm IS DISTINCT FROM 'sha256' THEN RAISE EXCEPTION 'HF111_CRYPTO_ALGORITHM_DENIED' USING ERRCODE='22023'; END IF; RETURN hft_crypto_native.hmac(payload,key_bytes,'sha256'); END ";

/** Reuse HF110's exact provider-created administrative-only relationship. */
export function providerAdminOnly(role:string):string{
 if(!/^[a-z]+$/.test(role))throw Error('HF111_ROLE_ALIAS_DENIED');
 return `NOT EXISTS(SELECT 1 FROM pg_catalog.pg_auth_members m
  WHERE (m.member=${role}.oid OR m.roleid=${role}.oid OR m.grantor=${role}.oid)
  AND NOT(m.roleid=${role}.oid AND m.admin_option AND NOT m.inherit_option AND NOT m.set_option
   AND EXISTS(SELECT 1 FROM pg_roles i JOIN pg_database db ON db.datdba=i.oid WHERE i.oid=m.member
    AND db.datname=current_database() AND i.rolname='hft_r1_retained_masters_np077_owner' AND i.rolcreaterole AND i.rolcanlogin AND NOT i.rolsuper)
   AND EXISTS(SELECT 1 FROM pg_roles g WHERE g.oid=m.grantor AND g.rolname='cloud_admin' AND g.rolsuper)))
 AND NOT EXISTS(SELECT 1 FROM pg_roles u WHERE NOT u.rolsuper AND u.oid<>${role}.oid
  AND (pg_has_role(u.oid,${role}.oid,'SET') OR pg_has_role(u.oid,${role}.oid,'USAGE')
   OR (pg_has_role(u.oid,${role}.oid,'MEMBER WITH ADMIN OPTION') AND u.rolname<>'hft_r1_retained_masters_np077_owner')))`;
}
/** Native provider catalog fingerprint. It deliberately binds identity,
 * signatures, implementation, attributes and privileges, not unstable OIDs.
 * Chat13 must independently retrieve and approve this exact digest.
 */
export const providerNativeCatalogSql=`SELECT encode(sha256(convert_to(coalesce(jsonb_agg(jsonb_build_array(
 p.proname,oidvectortypes(p.proargtypes),pg_get_function_result(p.oid),pg_get_userbyid(p.proowner),
 l.lanname,p.prokind,p.provolatile,p.proparallel,p.proisstrict,p.prosecdef,p.proleakproof,
 p.prosrc,p.probin,p.proconfig,p.proretset,p.pronargdefaults,p.provariadic<>0,
 coalesce(p.proacl::text,'')) ORDER BY p.proname COLLATE "C",oidvectortypes(p.proargtypes) COLLATE "C"),'[]'::jsonb)::text,'UTF8')),'hex') AS native_sha256
 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace JOIN pg_language l ON l.oid=p.prolang
 WHERE n.nspname='hft_crypto_native'`;
/** Secret catalog only, no key-table row access. A second independent pin
 * binds the additive minimum-master key schema and its constraints/ACLs. */
export const providerSecretCatalogSql=`SELECT encode(sha256(convert_to(coalesce(jsonb_agg(jsonb_build_array(
 c.relname,c.relkind,pg_get_userbyid(c.relowner),coalesce(c.relacl::text,''),c.relrowsecurity,c.relforcerowsecurity,
 (SELECT coalesce(jsonb_agg(jsonb_build_array(a.attname,format_type(a.atttypid,a.atttypmod),a.attnotnull,a.attidentity,a.attgenerated,coalesce(a.attacl::text,''),pg_get_expr(ad.adbin,ad.adrelid)) ORDER BY a.attnum),'[]'::jsonb)
  FROM pg_attribute a LEFT JOIN pg_attrdef ad ON ad.adrelid=a.attrelid AND ad.adnum=a.attnum WHERE a.attrelid=c.oid AND a.attnum>0 AND NOT a.attisdropped),
 (SELECT coalesce(jsonb_agg(jsonb_build_array(k.conname,pg_get_constraintdef(k.oid,false),k.convalidated,k.condeferrable,k.condeferred) ORDER BY k.conname COLLATE "C"),'[]'::jsonb) FROM pg_constraint k WHERE k.conrelid=c.oid)
 ) ORDER BY c.relname COLLATE "C"),'[]'::jsonb)::text,'UTF8')),'hex') AS secret_sha256
 FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname='hft_secret' AND c.relkind IN('r','p','v','m','f','S')`;

/** PostgreSQL's two fixed predefined roles have implicit namespace USAGE.
 * Neon exposes them through the existing cloud_admin-granted service/admin
 * chain (verified retained catalog 7412907817 continuation). No application
 * or protected role may acquire any direct/transitive membership in it.
 * The plain PostgreSQL isolated case permits no inbound built-in memberships.
 */
export const providerInfrastructureCtes=`hf_provider_roles AS (
 SELECT r.oid,r.rolname FROM pg_roles r WHERE
 ((r.oid=6181 AND r.rolname='pg_read_all_data') OR (r.oid=6182 AND r.rolname='pg_write_all_data'))
 AND NOT(r.rolcanlogin OR r.rolsuper OR r.rolcreaterole OR r.rolcreatedb OR r.rolreplication OR r.rolbypassrls) AND r.rolinherit
 UNION ALL SELECT r.oid,r.rolname FROM pg_roles r
 WHERE r.rolname IN('neon_superuser','neon_service') AND r.rolcanlogin=(r.rolname='neon_service')
 AND NOT r.rolsuper AND r.rolinherit AND r.rolcreaterole AND r.rolcreatedb AND r.rolreplication AND r.rolbypassrls
 ),
 hf_provider_infrastructure AS (
 SELECT (SELECT count(*) FROM hf_provider_roles WHERE oid IN(6181,6182))=2
 AND CASE WHEN NOT EXISTS(SELECT 1 FROM pg_roles WHERE rolname IN('neon_superuser','neon_service'))
 THEN NOT EXISTS(SELECT 1 FROM pg_auth_members m WHERE m.roleid IN(6181,6182))
 ELSE (SELECT count(*) FROM hf_provider_roles WHERE rolname IN('neon_superuser','neon_service'))=2
  AND (SELECT count(*) FROM pg_auth_members m JOIN hf_provider_roles pr ON pr.oid=m.roleid)=4
  AND NOT EXISTS(SELECT 1 FROM pg_auth_members m JOIN hf_provider_roles pr ON pr.oid=m.roleid
   JOIN pg_roles member ON member.oid=m.member JOIN pg_roles grantor ON grantor.oid=m.grantor
   WHERE NOT(grantor.rolname='cloud_admin' AND grantor.oid=10 AND grantor.rolsuper AND m.inherit_option AND m.set_option AND
    ((pr.oid IN(6181,6182) AND member.rolname='neon_superuser' AND m.admin_option)
    OR (pr.rolname='neon_superuser' AND member.rolname IN('neon_service','hft_r1_retained_masters_np077_owner') AND NOT m.admin_option))))
 END
 AND NOT EXISTS(SELECT 1 FROM pg_roles z CROSS JOIN hf_provider_roles pr WHERE NOT z.rolsuper
  AND z.oid NOT IN(SELECT oid FROM hf_provider_roles) AND z.rolname<>'hft_r1_retained_masters_np077_owner'
  AND (pg_has_role(z.oid,pr.oid,'MEMBER') OR pg_has_role(z.oid,pr.oid,'SET') OR pg_has_role(z.oid,pr.oid,'USAGE')
    OR pg_has_role(z.oid,pr.oid,'MEMBER WITH ADMIN OPTION'))) AS safe
 )`;
/** All checks and exclusions share the statement snapshot. No namespace-wide
 * exemption or trust in caller-supplied role/actor identity. */
export const POSTING_CATALOG_PROFILE='HFT_R1_POSTING_CATALOG_V1';
const postingKeyNames="'invocation_key','governance_evidence_key','p0_stores_proof_key','ops_a2_scope_key_v1'";
/** Exact additive profile only. The existing minimal P3 predicate is unchanged
 * without this profile; no runtime consumer or raw crypto schema grant. */
export function providerCryptoCtes(e:Env={}):string{
 const attempted=e.HFT_PROVIDER_POSTING_CATALOG_PROFILE!==undefined;
 const posting=e.HFT_PROVIDER_POSTING_CATALOG_PROFILE===POSTING_CATALOG_PROFILE;
 const profileSafe=!attempted||posting;
 const consumerNames="'hft_r1_p3_master_owner','hft_r1_p3_employee_bridge_owner'"+(posting?",'hft_r1_posting_owner'":'');
 const consumerCount=posting?3:2;
 const keyNames="'p3_master_invocation_key','p3_master_decision_key'"+(posting?','+postingKeyNames:'');
 const secretDigest=pin(posting?e.HFT_PROVIDER_POSTING_SECRET_CATALOG_SHA256:e.HFT_PROVIDER_P3_SECRET_CATALOG_SHA256);
 const secretOwners="'hft_r1_retained_masters_np077_owner','hft_r1_p3_master_owner','hft_r1_p3_employee_bridge_owner'"+(posting?",'hft_engineering'":'');
 const keyOwnerGuard=posting?`
 AND EXISTS(SELECT 1 FROM pg_roles er WHERE er.rolname='hft_engineering'
  AND NOT(er.rolcanlogin OR er.rolinherit OR er.rolsuper OR er.rolcreatedb OR er.rolcreaterole OR er.rolreplication OR er.rolbypassrls)
  AND ${providerAdminOnly('er')})
 AND NOT EXISTS(SELECT 1 FROM pg_class k JOIN pg_roles own ON own.oid=k.relowner
  WHERE k.relnamespace=n.oid AND k.relkind='r' AND k.relname IN(${postingKeyNames}) AND (
   own.rolname<>CASE WHEN k.relname='p0_stores_proof_key' THEN 'hft_engineering' ELSE 'hft_r1_posting_owner' END
   OR k.relrowsecurity OR k.relforcerowsecurity
   OR EXISTS(SELECT 1 FROM aclexplode(coalesce(k.relacl,acldefault('r',k.relowner))) a WHERE a.grantee<>k.relowner AND
    NOT(k.relname='p0_stores_proof_key' AND a.grantee=o.oid AND a.grantor=k.relowner AND a.privilege_type='SELECT' AND NOT a.is_grantable))
   OR EXISTS(SELECT 1 FROM pg_attribute ca CROSS JOIN LATERAL aclexplode(ca.attacl) a
    WHERE ca.attrelid=k.oid AND ca.attnum>0 AND NOT ca.attisdropped AND
    NOT(k.relname='p0_stores_proof_key' AND ca.attname='key_version' AND a.grantee=o.oid AND a.grantor=k.relowner AND a.privilege_type='UPDATE' AND NOT a.is_grantable))
   OR NOT has_table_privilege(o.oid,k.oid,'SELECT')
   OR (k.relname='p0_stores_proof_key' AND NOT has_column_privilege(o.oid,k.oid,'key_version','UPDATE'))
   OR EXISTS(SELECT 1 FROM pg_roles z WHERE z.rolname IN('hft_r1_p3_master_owner','hft_r1_p3_employee_bridge_owner') AND
     (has_table_privilege(z.oid,k.oid,'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER,MAINTAIN') OR has_any_column_privilege(z.oid,k.oid,'SELECT,INSERT,UPDATE,REFERENCES')))
  ))`:'';
 return `${providerInfrastructureCtes},
 hf_native_pin AS (${providerNativeCatalogSql}),
 hf_secret_pin AS (${providerSecretCatalogSql}),
 hf_capsule AS (
 SELECT CASE
 WHEN NOT EXISTS(SELECT 1 FROM pg_namespace WHERE nspname='hft_crypto_native')
  AND NOT EXISTS(SELECT 1 FROM pg_roles WHERE rolname='hft_r1_crypto_adapter_owner')
 THEN ${!attempted}
 ELSE ${profileSafe} AND EXISTS(
  SELECT 1 FROM pg_extension x JOIN pg_namespace raw ON raw.oid=x.extnamespace
  JOIN pg_namespace box ON box.nspname='hft_crypto'
  JOIN pg_roles a ON a.oid=box.nspowner
  JOIN pg_roles i ON i.oid=raw.nspowner AND i.oid=x.extowner
  JOIN pg_database db ON db.datname=current_database() AND db.datdba=i.oid
  JOIN pg_roles cloud ON cloud.rolname='cloud_admin' AND cloud.rolsuper
  CROSS JOIN hf_native_pin np
  WHERE x.extname='pgcrypto' AND x.extversion='1.4' AND raw.nspname='hft_crypto_native'
  AND i.rolname='hft_r1_retained_masters_np077_owner' AND i.rolcreaterole AND i.rolcanlogin AND NOT i.rolsuper
  AND a.rolname='hft_r1_crypto_adapter_owner'
  AND NOT(a.rolcanlogin OR a.rolinherit OR a.rolsuper OR a.rolcreatedb OR a.rolcreaterole OR a.rolreplication OR a.rolbypassrls)
  AND (SELECT safe FROM hf_provider_infrastructure)
  AND np.native_sha256=${pin(e.HFT_PROVIDER_CRYPTO_NATIVE_SHA256)}
  AND ${providerAdminOnly('a')}
  AND NOT EXISTS(SELECT 1 FROM pg_roles z WHERE NOT z.rolsuper AND z.oid<>i.oid AND
   (pg_has_role(z.oid,i.oid,'SET') OR pg_has_role(z.oid,i.oid,'USAGE') OR pg_has_role(z.oid,i.oid,'MEMBER WITH ADMIN OPTION')))
  AND NOT has_database_privilege(a.oid,current_database(),'CREATE')
  AND NOT EXISTS(SELECT 1 FROM pg_namespace n WHERE n.oid<>box.oid AND left(n.nspname,3)<>'pg_' AND n.nspname<>'information_schema' AND has_schema_privilege(a.oid,n.oid,'CREATE'))
  AND has_schema_privilege(a.oid,raw.oid,'USAGE') AND NOT has_schema_privilege(a.oid,raw.oid,'CREATE,USAGE WITH GRANT OPTION')
  AND NOT EXISTS(SELECT 1 FROM aclexplode(coalesce(raw.nspacl,acldefault('n',raw.nspowner))) c WHERE c.grantee NOT IN(i.oid,a.oid) OR c.grantee=a.oid AND (c.privilege_type<>'USAGE' OR c.is_grantable OR c.grantor<>i.oid))
  AND NOT EXISTS(SELECT 1 FROM pg_roles z WHERE NOT z.rolsuper AND z.oid NOT IN(i.oid,a.oid) AND z.oid NOT IN(SELECT oid FROM hf_provider_roles) AND has_schema_privilege(z.oid,raw.oid,'USAGE,CREATE'))
  AND (SELECT count(*) FROM pg_proc f WHERE f.pronamespace=raw.oid)=37
  AND (SELECT count(*) FROM pg_depend dep WHERE dep.refclassid='pg_extension'::regclass AND dep.refobjid=x.oid AND dep.deptype='e')=37
  AND NOT EXISTS(SELECT 1 FROM pg_class c WHERE c.relnamespace IN(raw.oid,box.oid))
  AND NOT EXISTS(SELECT 1 FROM pg_proc f WHERE f.pronamespace=raw.oid AND (
   f.proowner<>cloud.oid OR f.prokind<>'f' OR NOT EXISTS(SELECT 1 FROM pg_depend dep WHERE dep.classid='pg_proc'::regclass AND dep.objid=f.oid AND dep.objsubid=0 AND dep.refclassid='pg_extension'::regclass AND dep.refobjid=x.oid AND dep.deptype='e')
   OR NOT EXISTS(SELECT 1 FROM aclexplode(coalesce(f.proacl,acldefault('f',f.proowner))) c WHERE c.grantee=0 AND c.privilege_type='EXECUTE' AND NOT c.is_grantable AND c.grantor=cloud.oid)
   OR EXISTS(SELECT 1 FROM aclexplode(coalesce(f.proacl,acldefault('f',f.proowner))) c WHERE c.grantee NOT IN(0,cloud.oid) OR c.grantee=0 AND c.is_grantable)
   OR EXISTS(SELECT 1 FROM pg_roles z WHERE NOT z.rolsuper AND has_function_privilege(z.oid,f.oid,'EXECUTE WITH GRANT OPTION'))))
  AND (SELECT count(*) FROM pg_proc f WHERE f.pronamespace=box.oid)=2
  AND (SELECT count(*) FROM pg_roles z WHERE z.rolname IN(${consumerNames})
   AND NOT(z.rolcanlogin OR z.rolinherit OR z.rolsuper OR z.rolcreatedb OR z.rolcreaterole OR z.rolreplication OR z.rolbypassrls)
   AND ${providerAdminOnly('z')}
   AND has_schema_privilege(z.oid,box.oid,'USAGE') AND NOT has_schema_privilege(z.oid,box.oid,'CREATE,USAGE WITH GRANT OPTION'))=${consumerCount}
  AND NOT EXISTS(SELECT 1 FROM aclexplode(coalesce(box.nspacl,acldefault('n',box.nspowner))) c LEFT JOIN pg_roles z ON z.oid=c.grantee
   WHERE c.grantee<>a.oid AND (z.rolname IS NULL OR z.rolname NOT IN(${consumerNames}) OR c.is_grantable OR c.privilege_type<>'USAGE' OR c.grantor<>a.oid))
  AND NOT EXISTS(SELECT 1 FROM pg_roles z WHERE NOT z.rolsuper AND z.oid<>a.oid AND z.rolname NOT IN(${consumerNames}) AND z.oid NOT IN(SELECT oid FROM hf_provider_roles) AND z.oid<>i.oid AND has_schema_privilege(z.oid,box.oid,'USAGE,CREATE'))
  AND NOT EXISTS(SELECT 1 FROM pg_proc f JOIN pg_language l ON l.oid=f.prolang WHERE f.pronamespace=box.oid AND NOT (
   f.proowner=a.oid AND f.prokind='f' AND f.prosecdef AND f.proisstrict AND f.provolatile='i' AND NOT f.proretset AND NOT f.proleakproof
   AND f.pronargdefaults=0 AND f.provariadic=0 AND f.prorettype='bytea'::regtype AND l.lanname='plpgsql'
   AND f.proconfig=ARRAY['search_path=pg_catalog, pg_temp']
   AND ((f.proname='digest' AND oidvectortypes(f.proargtypes)='bytea, text' AND f.prosrc=$hf_digest$${PROVIDER_DIGEST_BODY}$hf_digest$)
    OR (f.proname='hmac' AND oidvectortypes(f.proargtypes)='bytea, bytea, text' AND f.prosrc=$hf_hmac$${PROVIDER_HMAC_BODY}$hf_hmac$))
   AND NOT EXISTS(SELECT 1 FROM aclexplode(coalesce(f.proacl,acldefault('f',f.proowner))) c LEFT JOIN pg_roles z ON z.oid=c.grantee
    WHERE c.grantee<>a.oid AND (z.rolname IS NULL OR z.rolname NOT IN(${consumerNames}) OR c.is_grantable OR c.grantor<>a.oid OR c.privilege_type<>'EXECUTE'))
   AND (SELECT count(*) FROM pg_roles z WHERE z.rolname IN(${consumerNames}) AND has_function_privilege(z.oid,f.oid,'EXECUTE') AND NOT has_function_privilege(z.oid,f.oid,'EXECUTE WITH GRANT OPTION'))=${consumerCount}
   AND NOT EXISTS(SELECT 1 FROM pg_roles z WHERE NOT z.rolsuper AND z.oid<>a.oid AND z.rolname NOT IN(${consumerNames}) AND has_function_privilege(z.oid,f.oid,'EXECUTE'))))
 ) END AS crypto_safe,
 EXISTS(SELECT 1 FROM pg_namespace WHERE nspname='hft_crypto_native') AS crypto_present
 ),
 hf_admitted_native AS (
 SELECT f.oid FROM pg_proc f JOIN pg_namespace n ON n.oid=f.pronamespace CROSS JOIN hf_capsule c
 WHERE c.crypto_safe AND c.crypto_present AND n.nspname='hft_crypto_native'
 ),
 hf_secret_state AS (
 SELECT CASE WHEN NOT EXISTS(SELECT 1 FROM pg_namespace WHERE nspname='hft_secret') THEN ${!attempted}
 ELSE ${profileSafe} AND EXISTS(SELECT 1 FROM pg_namespace n JOIN pg_roles o ON o.oid=n.nspowner CROSS JOIN hf_secret_pin sp
 WHERE n.nspname='hft_secret' AND o.rolname='hft_r1_posting_owner' AND NOT(o.rolcanlogin OR o.rolinherit OR o.rolsuper OR o.rolcreaterole OR o.rolcreatedb OR o.rolreplication OR o.rolbypassrls)
 AND ${providerAdminOnly('o')}
 AND (SELECT safe FROM hf_provider_infrastructure)
 AND sp.secret_sha256=${secretDigest}
 AND (SELECT count(*) FROM pg_class c WHERE c.relnamespace=n.oid AND c.relkind='r' AND c.relname IN(${keyNames}))=${posting?6:2}
 AND NOT EXISTS(SELECT 1 FROM pg_class c WHERE c.relnamespace=n.oid AND c.relkind NOT IN('i','r'))
 AND NOT EXISTS(SELECT 1 FROM pg_class c WHERE c.relnamespace=n.oid AND c.relkind='r' AND c.relname NOT IN(${keyNames}))
 AND NOT EXISTS(SELECT 1 FROM pg_proc f WHERE f.pronamespace=n.oid)
 AND NOT EXISTS(SELECT 1 FROM aclexplode(coalesce(n.nspacl,acldefault('n',n.nspowner))) c LEFT JOIN pg_roles z ON z.oid=c.grantee WHERE c.grantee<>o.oid AND (z.rolname IS NULL OR z.rolname NOT IN(${secretOwners}) OR c.privilege_type<>'USAGE' OR c.is_grantable))
 AND NOT EXISTS(SELECT 1 FROM pg_roles z WHERE NOT z.rolsuper AND z.rolname NOT IN(${secretOwners},'hft_r1_posting_owner') AND z.oid NOT IN(SELECT oid FROM hf_provider_roles) AND has_schema_privilege(z.oid,n.oid,'USAGE,CREATE'))
 ${keyOwnerGuard}
 AND NOT has_schema_privilege(current_user,n.oid,'USAGE,CREATE')
 AND NOT EXISTS(SELECT 1 FROM pg_class c WHERE c.relnamespace=n.oid AND c.relkind='r' AND (
  has_table_privilege(current_user,c.oid,'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER,MAINTAIN')
  OR EXISTS(SELECT 1 FROM aclexplode(coalesce(c.relacl,acldefault('r',c.relowner))) x WHERE x.grantee=0)
  OR EXISTS(SELECT 1 FROM pg_attribute a WHERE a.attrelid=c.oid AND a.attnum>0 AND NOT a.attisdropped AND (
   has_column_privilege(current_user,c.oid,a.attnum,'SELECT,INSERT,UPDATE,REFERENCES') OR EXISTS(SELECT 1 FROM aclexplode(a.attacl) x WHERE x.grantee=0)))))
 ) END AS secret_safe
 )`;
}
export const excludeAdmittedNative=(alias:string)=>{
 if(!/^[a-z]+$/.test(alias))throw Error('HF111_FUNCTION_ALIAS_DENIED');
 return `NOT EXISTS(SELECT 1 FROM hf_admitted_native hfc WHERE hfc.oid=${alias}.oid)`;
};
/** Apply to a literal existing census with only exact, reviewed anchors. */
export function providerCompatibleCatalog(sql:string,e:Env,exclusions:readonly {anchor:string;alias:string}[]=[]):string{
 for(const {anchor,alias} of exclusions){
  if(sql.split(anchor).length!==2)throw Error('HF111_CENSUS_SOURCE_ANCHOR_DENIED');
  sql=sql.replace(anchor,()=>excludeAdmittedNative(alias)+' AND '+anchor);
 }
 return `WITH ${providerCryptoCtes(e)} SELECT checked.*, hf_capsule.crypto_safe,hf_capsule.crypto_present,hf_secret_state.secret_safe
 FROM (${sql.trim().replace(/;$/,'')}) checked CROSS JOIN hf_capsule CROSS JOIN hf_secret_state`;
}
