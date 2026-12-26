-- PROPOSED HF111 provider crypto capsule. NOT retained executable or activation authority.
-- Exact SHA-256 adapter function bodies exercised in rollback-only Neon DB950706.
-- Integrate only after explicit provider-specific source/admission review and combined qualification.
-- Do not grant raw native schema access to application runtimes or to the protected P3/bridge owners.
BEGIN;
DO $STOP_HF111_ADAPTER$ BEGIN RAISE EXCEPTION 'HF111_ADAPTER_INSTALLATION_NOT_ADMITTED'; END $STOP_HF111_ADAPTER$;
DO $preflight$ BEGIN
 IF current_database()<>'hft_r1_retained_masters_np077'
 OR (SELECT oid FROM pg_database WHERE datname=current_database())<>16397
 OR current_setting('server_version_num')<>'180007'
 OR session_user<>'hft_r1_retained_masters_np077_owner' OR current_user<>session_user
 OR pg_is_in_recovery() OR current_setting('session_replication_role')<>'origin'
 OR to_regnamespace('hft_crypto_native') IS NOT NULL OR to_regnamespace('hft_crypto') IS NOT NULL
 OR EXISTS(SELECT 1 FROM pg_extension WHERE extname='pgcrypto')
 OR EXISTS(SELECT 1 FROM pg_roles WHERE rolname='hft_r1_crypto_adapter_owner')
 OR (SELECT count(*) FROM pg_roles WHERE rolname IN('hft_r1_p3_master_owner','hft_r1_p3_employee_bridge_owner')
 AND NOT(rolcanlogin OR rolinherit OR rolsuper OR rolcreaterole OR rolcreatedb OR rolreplication OR rolbypassrls))<>2
 THEN RAISE EXCEPTION 'HF111_ADAPTER_PREFLIGHT_DENIED'; END IF;
END $preflight$;
CREATE ROLE hft_r1_crypto_adapter_owner NOLOGIN NOINHERIT NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS;
GRANT hft_r1_crypto_adapter_owner TO hft_r1_retained_masters_np077_owner WITH ADMIN FALSE, INHERIT FALSE, SET TRUE GRANTED BY CURRENT_USER;
CREATE SCHEMA hft_crypto_native;
REVOKE ALL ON SCHEMA hft_crypto_native FROM PUBLIC;
CREATE EXTENSION pgcrypto WITH SCHEMA hft_crypto_native VERSION '1.4';
GRANT USAGE ON SCHEMA hft_crypto_native TO hft_r1_crypto_adapter_owner;
GRANT CREATE ON DATABASE hft_r1_retained_masters_np077 TO hft_r1_crypto_adapter_owner;
SET LOCAL ROLE hft_r1_crypto_adapter_owner;
CREATE SCHEMA hft_crypto AUTHORIZATION hft_r1_crypto_adapter_owner;
REVOKE ALL ON SCHEMA hft_crypto FROM PUBLIC;
CREATE FUNCTION hft_crypto.digest(payload bytea,algorithm text) RETURNS bytea LANGUAGE plpgsql IMMUTABLE STRICT SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $digest$ BEGIN IF algorithm IS DISTINCT FROM 'sha256' THEN RAISE EXCEPTION 'HF111_CRYPTO_ALGORITHM_DENIED' USING ERRCODE='22023'; END IF; RETURN hft_crypto_native.digest(payload,'sha256'); END $digest$;
CREATE FUNCTION hft_crypto.hmac(payload bytea,key_bytes bytea,algorithm text) RETURNS bytea LANGUAGE plpgsql IMMUTABLE STRICT SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $hmac$ BEGIN IF algorithm IS DISTINCT FROM 'sha256' THEN RAISE EXCEPTION 'HF111_CRYPTO_ALGORITHM_DENIED' USING ERRCODE='22023'; END IF; RETURN hft_crypto_native.hmac(payload,key_bytes,'sha256'); END $hmac$;
REVOKE ALL ON FUNCTION hft_crypto.digest(bytea,text),hft_crypto.hmac(bytea,bytea,text) FROM PUBLIC;
GRANT USAGE ON SCHEMA hft_crypto TO hft_r1_p3_master_owner,hft_r1_p3_employee_bridge_owner;
GRANT EXECUTE ON FUNCTION hft_crypto.digest(bytea,text),hft_crypto.hmac(bytea,bytea,text) TO hft_r1_p3_master_owner,hft_r1_p3_employee_bridge_owner;
RESET ROLE;
REVOKE CREATE ON DATABASE hft_r1_retained_masters_np077 FROM hft_r1_crypto_adapter_owner;
REVOKE hft_r1_crypto_adapter_owner FROM hft_r1_retained_masters_np077_owner GRANTED BY CURRENT_USER;
-- Proposed final census; full combined qualification is required, not inferred from the probe.
DO $postflight$ DECLARE raw_ns oid; adapter_ns oid; ext oid; adapter oid; BEGIN
 SELECT e.oid,e.extnamespace INTO STRICT ext,raw_ns FROM pg_extension e JOIN pg_namespace n ON n.oid=e.extnamespace
 WHERE e.extname='pgcrypto' AND e.extversion='1.4' AND n.nspname='hft_crypto_native'
 AND pg_get_userbyid(e.extowner)='hft_r1_retained_masters_np077_owner'
 AND pg_get_userbyid(n.nspowner)='hft_r1_retained_masters_np077_owner';
 SELECT n.oid,r.oid INTO STRICT adapter_ns,adapter FROM pg_namespace n JOIN pg_roles r ON r.oid=n.nspowner
 WHERE n.nspname='hft_crypto' AND r.rolname='hft_r1_crypto_adapter_owner'
 AND NOT(r.rolcanlogin OR r.rolinherit OR r.rolsuper OR r.rolcreatedb OR r.rolcreaterole OR r.rolreplication OR r.rolbypassrls);
 IF (SELECT count(*) FROM pg_proc WHERE pronamespace=raw_ns)<>37
 OR EXISTS(SELECT 1 FROM pg_proc p WHERE p.pronamespace=raw_ns AND (pg_get_userbyid(p.proowner)<>'cloud_admin' OR NOT EXISTS(SELECT 1 FROM pg_depend d WHERE d.classid='pg_proc'::regclass AND d.objid=p.oid AND d.refclassid='pg_extension'::regclass AND d.refobjid=ext AND d.deptype='e')))
 OR (SELECT count(*) FROM pg_proc p WHERE p.pronamespace=adapter_ns)<>2
 OR EXISTS(SELECT 1 FROM pg_proc p WHERE p.pronamespace=adapter_ns AND (p.proowner<>adapter OR NOT p.prosecdef OR NOT p.proisstrict OR p.provolatile<>'i' OR p.proconfig IS DISTINCT FROM ARRAY['search_path=pg_catalog, pg_temp'] OR EXISTS(SELECT 1 FROM aclexplode(COALESCE(p.proacl,acldefault('f',p.proowner))) a WHERE a.grantee=0)))
 OR EXISTS(SELECT 1 FROM pg_roles r WHERE NOT r.rolsuper AND r.oid<>adapter AND r.rolname<>'hft_r1_retained_masters_np077_owner' AND has_schema_privilege(r.oid,raw_ns,'USAGE'))
 OR EXISTS(SELECT 1 FROM pg_roles r WHERE NOT r.rolsuper AND r.oid<>adapter AND r.rolname NOT IN('hft_r1_retained_masters_np077_owner','hft_r1_p3_master_owner','hft_r1_p3_employee_bridge_owner') AND has_schema_privilege(r.oid,adapter_ns,'USAGE'))
 OR has_database_privilege(adapter,current_database(),'CREATE')
 OR EXISTS(SELECT 1 FROM pg_namespace n WHERE n.oid<>adapter_ns AND left(n.nspname,3)<>'pg_' AND n.nspname<>'information_schema' AND has_schema_privilege(adapter,n.oid,'CREATE'))
 OR EXISTS(SELECT 1 FROM pg_auth_members m WHERE (m.member=adapter OR m.roleid=adapter OR m.grantor=adapter) AND NOT(m.roleid=adapter AND m.admin_option AND NOT m.set_option AND NOT m.inherit_option AND pg_get_userbyid(m.member)='hft_r1_retained_masters_np077_owner' AND pg_get_userbyid(m.grantor)='cloud_admin'))
 OR EXISTS(SELECT 1 FROM pg_roles r WHERE NOT r.rolsuper AND r.oid<>adapter AND (pg_has_role(r.oid,adapter,'SET') OR pg_has_role(r.oid,adapter,'USAGE') OR (pg_has_role(r.oid,adapter,'MEMBER WITH ADMIN OPTION') AND r.rolname<>'hft_r1_retained_masters_np077_owner')))
 THEN RAISE EXCEPTION 'HF111_ADAPTER_CATALOG_DENIED'; END IF;
END $postflight$;
COMMIT;
