BEGIN ISOLATION LEVEL SERIALIZABLE;
SET LOCAL search_path=pg_catalog,pg_temp;
SET LOCAL lock_timeout='5s';
SET LOCAL statement_timeout='120s';
SELECT pg_advisory_xact_lock(1212568624,77);
SELECT pg_advisory_xact_lock(hashtextextended('HFT:R1:MIGRATIONS',0));
DO $hf111_guard$ BEGIN
 IF current_database()<>'hft_r1_retained_masters_np077' OR (SELECT oid FROM pg_database WHERE datname=current_database())<>16397 OR current_setting('server_version_num')<>'180007' OR session_user<>'hft_r1_retained_masters_np077_owner' OR current_user<>session_user OR pg_is_in_recovery() OR current_setting('session_replication_role')<>'origin' OR current_setting('transaction_isolation')<>'serializable'
 OR current_setting('hft.hf111_admitted',true) IS DISTINCT FROM 'shared-p3-native-v1' OR COALESCE(current_setting('hft.hf111_mode',true),'') NOT IN('fixture','retained') OR COALESCE(current_setting('hft.hf111_authority_sha256',true),'') !~ '^[0-9a-f]{64}$' OR COALESCE(current_setting('hft.hf111_recovery_sha256',true),'') !~ '^[0-9a-f]{64}$' OR COALESCE(current_setting('hft.hf111_execution_until',true),'')='' OR clock_timestamp()>=current_setting('hft.hf111_execution_until')::timestamptz THEN RAISE EXCEPTION 'HF111_INSTALLATION_NOT_ADMITTED'; END IF;
 IF NOT (NOT EXISTS(SELECT 1 FROM pg_roles r WHERE r.rolname IN('hft_r1_posting_owner','hft_r1_audit_verify','hft_r1_governance_issuer','hft_r1_p3_employee_bridge_owner','hft_r1_p3_employee_np_login','hft_r1_crypto_adapter_owner'))) OR EXISTS(SELECT 1 FROM pg_namespace WHERE nspname IN('hft_crypto','hft_crypto_native','hft_secret','hft_p3_employee')) OR EXISTS(SELECT 1 FROM pg_extension WHERE extname='pgcrypto') OR to_regclass('hft.posting_session') IS NOT NULL OR to_regclass('hft.p3_master_change_request') IS NOT NULL OR to_regnamespace('hft_master_read') IS NULL OR EXISTS(SELECT 1 FROM pg_attribute WHERE attrelid='hft.item'::regclass AND attname='description' AND NOT attisdropped) THEN RAISE EXCEPTION 'HF111_TARGET_COLLISION'; END IF;
 IF (SELECT count(*) FROM hft.item)<>4 OR (SELECT count(*) FROM hft.location)<>42 OR (SELECT count(*) FROM hft.employee)<>1 OR (SELECT count(*) FROM hft_employee_login.employee_login_registration WHERE google_subject IS NOT NULL)<>1 OR EXISTS(SELECT 1 FROM hft.stock_entry) OR EXISTS(SELECT 1 FROM hft.stock_command) OR EXISTS(SELECT 1 FROM hft.serial_registry) OR (SELECT count(*) FROM public.hf100_install_receipt)<>3 OR (SELECT count(*) FROM hft.schema_revision)<>6 OR (SELECT count(*) FROM pg_tables WHERE schemaname='hft_qr_media')<>4 THEN RAISE EXCEPTION 'HF111_BASELINE_DRIFT'; END IF;
 IF (SELECT count(*) FROM pg_roles r WHERE r.rolname IN('hft_r1_p3_master_owner','hft_r1_p3_master_runtime','hft_engineering','hft_r1_roles_owner','hft_r1_employee_login_owner') AND NOT(r.rolcanlogin OR r.rolinherit OR r.rolsuper OR r.rolcreatedb OR r.rolcreaterole OR r.rolreplication OR r.rolbypassrls) AND (NOT EXISTS(SELECT 1 FROM pg_catalog.pg_auth_members m
  WHERE (m.member=r.oid OR m.roleid=r.oid OR m.grantor=r.oid)
  AND NOT(m.roleid=r.oid AND m.admin_option AND NOT m.inherit_option AND NOT m.set_option
   AND EXISTS(SELECT 1 FROM pg_roles i JOIN pg_database db ON db.datdba=i.oid WHERE i.oid=m.member
    AND db.datname=current_database() AND i.rolname='hft_r1_retained_masters_np077_owner' AND i.rolcreaterole AND i.rolcanlogin AND NOT i.rolsuper)
   AND EXISTS(SELECT 1 FROM pg_roles g WHERE g.oid=m.grantor AND g.rolname='cloud_admin' AND g.rolsuper)))
 AND NOT EXISTS(SELECT 1 FROM pg_roles u WHERE NOT u.rolsuper AND u.oid<>r.oid
  AND (pg_has_role(u.oid,r.oid,'SET') OR pg_has_role(u.oid,r.oid,'USAGE')
   OR (pg_has_role(u.oid,r.oid,'MEMBER WITH ADMIN OPTION') AND u.rolname<>'hft_r1_retained_masters_np077_owner')))))<>5 THEN RAISE EXCEPTION 'HF111_EXISTING_OWNER_DRIFT'; END IF;
END $hf111_guard$;
LOCK TABLE hft.employee,hft.item,hft.location,hft.supplier,hft.legal_entity,hft.site,hft.warehouse IN SHARE MODE;
CREATE TEMP VIEW hf111_preserved_catalog_v AS
SELECT 'schema:'||n.oid::text AS key,jsonb_build_object('owner',n.nspowner,'acl',COALESCE((SELECT jsonb_agg(to_jsonb(a) ORDER BY a.grantee,a.grantor,a.privilege_type,a.is_grantable) FROM aclexplode(COALESCE(n.nspacl,acldefault('n',n.nspowner))) a WHERE a.grantee NOT IN(SELECT oid FROM pg_roles WHERE rolname IN('hft_r1_posting_owner','hft_r1_audit_verify','hft_r1_governance_issuer','hft_r1_p3_employee_bridge_owner','hft_r1_p3_employee_np_login','hft_r1_crypto_adapter_owner','hft_r1_p3_master_owner','hft_r1_p3_master_runtime')) AND a.grantor NOT IN(SELECT oid FROM pg_roles WHERE rolname IN('hft_r1_posting_owner','hft_r1_audit_verify','hft_r1_governance_issuer','hft_r1_p3_employee_bridge_owner','hft_r1_p3_employee_np_login','hft_r1_crypto_adapter_owner','hft_r1_p3_master_owner','hft_r1_p3_master_runtime'))),'[]'::jsonb)) AS val FROM pg_namespace n WHERE n.nspname IN ('hft','hft_app_roles','hft_employee_login','hft_qr_media','public')
UNION ALL SELECT 'relation:'||c.oid::text,jsonb_build_object('owner',c.relowner,'kind',c.relkind,'acl',COALESCE((SELECT jsonb_agg(to_jsonb(a) ORDER BY a.grantee,a.grantor,a.privilege_type,a.is_grantable) FROM aclexplode(COALESCE(c.relacl,acldefault(CASE WHEN c.relkind='S' THEN 'S'::"char" ELSE 'r'::"char" END,c.relowner))) a WHERE a.grantee NOT IN(SELECT oid FROM pg_roles WHERE rolname IN('hft_r1_posting_owner','hft_r1_audit_verify','hft_r1_governance_issuer','hft_r1_p3_employee_bridge_owner','hft_r1_p3_employee_np_login','hft_r1_crypto_adapter_owner','hft_r1_p3_master_owner','hft_r1_p3_master_runtime')) AND a.grantor NOT IN(SELECT oid FROM pg_roles WHERE rolname IN('hft_r1_posting_owner','hft_r1_audit_verify','hft_r1_governance_issuer','hft_r1_p3_employee_bridge_owner','hft_r1_p3_employee_np_login','hft_r1_crypto_adapter_owner','hft_r1_p3_master_owner','hft_r1_p3_master_runtime'))),'[]'::jsonb),'rls',c.relrowsecurity,'force_rls',c.relforcerowsecurity) FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname IN ('hft','hft_app_roles','hft_employee_login','hft_qr_media','public') AND c.relkind IN('r','p','v','m','f','S')
UNION ALL SELECT 'column:'||c.oid::text||':'||at.attnum::text,jsonb_build_object('name',at.attname,'type',at.atttypid,'notnull',at.attnotnull,'acl',COALESCE((SELECT jsonb_agg(to_jsonb(a) ORDER BY a.grantee,a.grantor,a.privilege_type,a.is_grantable) FROM aclexplode(CASE WHEN cardinality(at.attacl)>0 THEN at.attacl ELSE NULL::aclitem[] END) a WHERE a.grantee NOT IN(SELECT oid FROM pg_roles WHERE rolname IN('hft_r1_posting_owner','hft_r1_audit_verify','hft_r1_governance_issuer','hft_r1_p3_employee_bridge_owner','hft_r1_p3_employee_np_login','hft_r1_crypto_adapter_owner','hft_r1_p3_master_owner','hft_r1_p3_master_runtime')) AND a.grantor NOT IN(SELECT oid FROM pg_roles WHERE rolname IN('hft_r1_posting_owner','hft_r1_audit_verify','hft_r1_governance_issuer','hft_r1_p3_employee_bridge_owner','hft_r1_p3_employee_np_login','hft_r1_crypto_adapter_owner','hft_r1_p3_master_owner','hft_r1_p3_master_runtime'))),'[]'::jsonb)) FROM pg_attribute at JOIN pg_class c ON c.oid=at.attrelid JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname IN ('hft','hft_app_roles','hft_employee_login','hft_qr_media','public') AND at.attnum>0 AND NOT at.attisdropped AND c.relkind IN('r','p','v','m','f')
UNION ALL SELECT 'function:'||p.oid::text,jsonb_build_object('owner',p.proowner,'body_sha',encode(sha256(convert_to(p.prosrc,'UTF8')),'hex'),'args',oidvectortypes(p.proargtypes),'definer',p.prosecdef,'volatility',p.provolatile,'config',p.proconfig,'acl',COALESCE((SELECT jsonb_agg(to_jsonb(a) ORDER BY a.grantee,a.grantor,a.privilege_type,a.is_grantable) FROM aclexplode(COALESCE(p.proacl,acldefault('f',p.proowner))) a WHERE a.grantee NOT IN(SELECT oid FROM pg_roles WHERE rolname IN('hft_r1_posting_owner','hft_r1_audit_verify','hft_r1_governance_issuer','hft_r1_p3_employee_bridge_owner','hft_r1_p3_employee_np_login','hft_r1_crypto_adapter_owner','hft_r1_p3_master_owner','hft_r1_p3_master_runtime')) AND a.grantor NOT IN(SELECT oid FROM pg_roles WHERE rolname IN('hft_r1_posting_owner','hft_r1_audit_verify','hft_r1_governance_issuer','hft_r1_p3_employee_bridge_owner','hft_r1_p3_employee_np_login','hft_r1_crypto_adapter_owner','hft_r1_p3_master_owner','hft_r1_p3_master_runtime'))),'[]'::jsonb)) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname IN ('hft','hft_app_roles','hft_employee_login','hft_qr_media','public')
UNION ALL SELECT 'trigger:'||t.oid::text,jsonb_build_object('definition',pg_get_triggerdef(t.oid),'enabled',t.tgenabled,'constraint',t.tgconstraint) FROM pg_trigger t JOIN pg_class c ON c.oid=t.tgrelid JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname IN ('hft','hft_app_roles','hft_employee_login','hft_qr_media','public')
UNION ALL SELECT 'role:'||r.oid::text,to_jsonb(r)-'rolpassword' FROM pg_roles r WHERE r.rolname NOT IN('hft_r1_posting_owner','hft_r1_audit_verify','hft_r1_governance_issuer','hft_r1_p3_employee_bridge_owner','hft_r1_p3_employee_np_login','hft_r1_crypto_adapter_owner','hft_r1_p3_master_owner','hft_r1_p3_master_runtime')
UNION ALL SELECT 'membership:'||m.roleid::text||':'||m.member::text||':'||m.grantor::text,to_jsonb(m) FROM pg_auth_members m WHERE m.roleid NOT IN(SELECT oid FROM pg_roles WHERE rolname IN('hft_r1_posting_owner','hft_r1_audit_verify','hft_r1_governance_issuer','hft_r1_p3_employee_bridge_owner','hft_r1_p3_employee_np_login','hft_r1_crypto_adapter_owner','hft_r1_p3_master_owner','hft_r1_p3_master_runtime')) AND m.member NOT IN(SELECT oid FROM pg_roles WHERE rolname IN('hft_r1_posting_owner','hft_r1_audit_verify','hft_r1_governance_issuer','hft_r1_p3_employee_bridge_owner','hft_r1_p3_employee_np_login','hft_r1_crypto_adapter_owner','hft_r1_p3_master_owner','hft_r1_p3_master_runtime')) AND m.grantor NOT IN(SELECT oid FROM pg_roles WHERE rolname IN('hft_r1_posting_owner','hft_r1_audit_verify','hft_r1_governance_issuer','hft_r1_p3_employee_bridge_owner','hft_r1_p3_employee_np_login','hft_r1_crypto_adapter_owner','hft_r1_p3_master_owner','hft_r1_p3_master_runtime'))
UNION ALL SELECT 'database:'||db.oid::text,jsonb_build_object('owner',db.datdba,'acl',COALESCE((SELECT jsonb_agg(to_jsonb(a) ORDER BY a.grantee,a.grantor,a.privilege_type,a.is_grantable) FROM aclexplode(COALESCE(db.datacl,acldefault('d',db.datdba))) a WHERE a.grantee NOT IN(SELECT oid FROM pg_roles WHERE rolname IN('hft_r1_posting_owner','hft_r1_audit_verify','hft_r1_governance_issuer','hft_r1_p3_employee_bridge_owner','hft_r1_p3_employee_np_login','hft_r1_crypto_adapter_owner','hft_r1_p3_master_owner','hft_r1_p3_master_runtime')) AND a.grantor NOT IN(SELECT oid FROM pg_roles WHERE rolname IN('hft_r1_posting_owner','hft_r1_audit_verify','hft_r1_governance_issuer','hft_r1_p3_employee_bridge_owner','hft_r1_p3_employee_np_login','hft_r1_crypto_adapter_owner','hft_r1_p3_master_owner','hft_r1_p3_master_runtime'))),'[]'::jsonb)) FROM pg_database db WHERE datname=current_database();
CREATE TEMP TABLE hf111_preserved_catalog ON COMMIT DROP AS SELECT * FROM pg_temp.hf111_preserved_catalog_v;
CREATE TEMP TABLE hf111_preserved_rows(sn text,rn text,n bigint,digest text,PRIMARY KEY(sn,rn)) ON COMMIT DROP;
DO $capture$ DECLARE t record; nn bigint; dd text; BEGIN FOR t IN SELECT schemaname,tablename FROM pg_tables WHERE schemaname IN('hft','hft_app_roles','hft_employee_login','hft_qr_media') OR (schemaname='public' AND tablename='hf100_install_receipt') LOOP EXECUTE format('SELECT count(*),encode(sha256(convert_to(COALESCE(jsonb_agg((to_jsonb(z)-%L) ORDER BY (to_jsonb(z)-%L)::text COLLATE "C"),''[]''::jsonb)::text,''UTF8'')),''hex'') FROM %I.%I z',CASE WHEN t.schemaname='hft' AND t.tablename='item' THEN 'description' ELSE '__hf111_no_such_column__' END,CASE WHEN t.schemaname='hft' AND t.tablename='item' THEN 'description' ELSE '__hf111_no_such_column__' END,t.schemaname,t.tablename) INTO nn,dd; INSERT INTO pg_temp.hf111_preserved_rows VALUES(t.schemaname,t.tablename,nn,dd); END LOOP; IF (SELECT count(*) FROM pg_temp.hf111_preserved_rows)<>50 THEN RAISE EXCEPTION 'HF111_TABLE_CENSUS_DRIFT'; END IF; END $capture$;
CREATE ROLE hft_r1_posting_owner NOLOGIN NOINHERIT NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS;
CREATE ROLE hft_r1_audit_verify NOLOGIN NOINHERIT NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS;
CREATE ROLE hft_r1_governance_issuer NOLOGIN NOINHERIT NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS;
CREATE ROLE hft_r1_p3_employee_bridge_owner NOLOGIN NOINHERIT NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS;
CREATE ROLE hft_r1_p3_employee_np_login NOLOGIN NOINHERIT NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS;
GRANT hft_r1_p3_master_runtime TO hft_r1_p3_employee_np_login WITH ADMIN FALSE, INHERIT FALSE, SET FALSE GRANTED BY CURRENT_USER;
GRANT hft_engineering,hft_r1_roles_owner,hft_r1_employee_login_owner,hft_r1_p3_master_owner,hft_r1_posting_owner,hft_r1_p3_employee_bridge_owner TO hft_r1_retained_masters_np077_owner WITH ADMIN FALSE, INHERIT FALSE, SET TRUE GRANTED BY CURRENT_USER;
GRANT CREATE ON DATABASE hft_r1_retained_masters_np077 TO hft_r1_posting_owner,hft_r1_p3_employee_bridge_owner;
GRANT CONNECT ON DATABASE hft_r1_retained_masters_np077 TO hft_r1_p3_employee_np_login;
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
SET LOCAL ROLE hft_r1_crypto_adapter_owner;
GRANT USAGE ON SCHEMA hft_crypto TO hft_engineering;
GRANT EXECUTE ON FUNCTION hft_crypto.digest(bytea,text),hft_crypto.hmac(bytea,bytea,text) TO hft_engineering;
RESET ROLE;
REVOKE hft_r1_crypto_adapter_owner FROM hft_r1_retained_masters_np077_owner GRANTED BY CURRENT_USER;
SET LOCAL ROLE hft_r1_posting_owner;
CREATE SCHEMA hft_secret AUTHORIZATION hft_r1_posting_owner;
REVOKE ALL ON SCHEMA hft_secret FROM PUBLIC;
GRANT USAGE ON SCHEMA hft_secret TO hft_r1_p3_master_owner,hft_r1_p3_employee_bridge_owner;
CREATE TABLE hft_secret.p3_master_invocation_key(
 key_version integer PRIMARY KEY CHECK(key_version>0),
 key_bytes bytea NOT NULL CHECK(octet_length(key_bytes)>=32),
 not_before timestamptz NOT NULL,not_after timestamptz NOT NULL,
 revoked_at timestamptz,CHECK(not_before<not_after)
);
CREATE TABLE hft_secret.p3_master_decision_key(
 key_version integer PRIMARY KEY CHECK(key_version>0),
 key_bytes bytea NOT NULL CHECK(octet_length(key_bytes)>=32),
 not_before timestamptz NOT NULL,not_after timestamptz NOT NULL,
 revoked_at timestamptz,CHECK(not_before<not_after)
);
REVOKE ALL ON hft_secret.p3_master_invocation_key,hft_secret.p3_master_decision_key FROM PUBLIC;
GRANT SELECT ON hft_secret.p3_master_invocation_key,hft_secret.p3_master_decision_key TO hft_r1_p3_master_owner,hft_r1_p3_employee_bridge_owner;
RESET ROLE;
SET LOCAL ROLE hft_engineering;
CREATE TABLE hft.posting_session (
 session_id text NOT NULL,actor_subject text NOT NULL,
 expires_at timestamptz NOT NULL,revoked_at timestamptz,
 PRIMARY KEY(session_id),
 UNIQUE(session_id,actor_subject),
 CHECK(length(session_id)>0 AND length(actor_subject)>0)
);
CREATE TABLE hft.posting_policy_epoch (
 legal_entity_id text NOT NULL,site_id text NOT NULL,warehouse_id text NOT NULL,
 generation bigint NOT NULL CHECK(generation>0),
 PRIMARY KEY(legal_entity_id,site_id,warehouse_id),
 FOREIGN KEY(legal_entity_id,warehouse_id,site_id)
 REFERENCES hft.warehouse(legal_entity_id,warehouse_id,site_id)
);
CREATE TABLE hft.posting_policy_bootstrap (
 legal_entity_id text NOT NULL,site_id text NOT NULL,warehouse_id text NOT NULL,
 initial_generation bigint NOT NULL CHECK(initial_generation=1),
 existing_actor_grants bigint NOT NULL CHECK(existing_actor_grants>=0),
 existing_holds bigint NOT NULL CHECK(existing_holds>=0),
 recorded_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
 recorded_by text NOT NULL DEFAULT session_user,
 PRIMARY KEY(legal_entity_id,site_id,warehouse_id),
 FOREIGN KEY(legal_entity_id,site_id,warehouse_id)
 REFERENCES hft.posting_policy_epoch(legal_entity_id,site_id,warehouse_id)
);
CREATE TRIGGER p2_immutable_policy_bootstrap BEFORE UPDATE OR DELETE
 ON hft.posting_policy_bootstrap FOR EACH ROW
 EXECUTE FUNCTION hft.deny_fact_mutation();
INSERT INTO hft.posting_policy_epoch(legal_entity_id,site_id,warehouse_id,generation)
 SELECT w.legal_entity_id,w.site_id,w.warehouse_id,1
 FROM hft.warehouse AS w ORDER BY w.legal_entity_id,w.site_id,w.warehouse_id;
INSERT INTO hft.posting_policy_bootstrap(legal_entity_id,site_id,warehouse_id,
 initial_generation,existing_actor_grants,existing_holds)
 SELECT w.legal_entity_id,w.site_id,w.warehouse_id,1,
 (SELECT pg_catalog.count(*) FROM hft.actor_warehouse_grant AS ag
  WHERE ag.legal_entity_id=w.legal_entity_id AND ag.site_id=w.site_id
    AND ag.warehouse_id=w.warehouse_id),
 (SELECT pg_catalog.count(*) FROM hft.stock_hold AS hh
  WHERE hh.legal_entity_id=w.legal_entity_id AND hh.site_id=w.site_id
    AND hh.warehouse_id=w.warehouse_id)
 FROM hft.warehouse AS w ORDER BY w.legal_entity_id,w.site_id,w.warehouse_id;
CREATE OR REPLACE FUNCTION hft.p2_bootstrap_new_warehouse_v1()
RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
BEGIN
 INSERT INTO hft.posting_policy_epoch(legal_entity_id,site_id,warehouse_id,generation)
 VALUES(NEW.legal_entity_id,NEW.site_id,NEW.warehouse_id,1);
 INSERT INTO hft.posting_policy_bootstrap(legal_entity_id,site_id,warehouse_id,
 initial_generation,existing_actor_grants,existing_holds)
 VALUES(NEW.legal_entity_id,NEW.site_id,NEW.warehouse_id,1,0,0);
 RETURN NULL;
END $$;
CREATE TRIGGER p2_new_warehouse_epoch AFTER INSERT ON hft.warehouse
 FOR EACH ROW EXECUTE FUNCTION hft.p2_bootstrap_new_warehouse_v1();
CREATE TABLE hft.approval_human (
 legal_entity_id text NOT NULL REFERENCES hft.legal_entity(id),
 person_id text NOT NULL,identity_evidence_sha256 text NOT NULL
   CHECK(identity_evidence_sha256 ~ '^[0-9a-f]{64}$'),
 verified_by text NOT NULL,valid_from timestamptz NOT NULL,
 valid_until timestamptz NOT NULL,revoked_at timestamptz,
 PRIMARY KEY(legal_entity_id,person_id),
 CHECK(valid_from<valid_until)
);
CREATE TABLE hft.approval_human_login (
 legal_entity_id text NOT NULL,actor_subject text NOT NULL,person_id text NOT NULL,
 PRIMARY KEY(legal_entity_id,actor_subject),
 FOREIGN KEY(legal_entity_id,person_id) REFERENCES hft.approval_human(legal_entity_id,person_id)
);
CREATE TABLE hft.employee_person_link (
 legal_entity_id text NOT NULL,employee_id text NOT NULL,person_id text NOT NULL,
 identity_evidence_sha256 text NOT NULL CHECK(identity_evidence_sha256~'^[0-9a-f]{64}$'),
 verified_by_subject text NOT NULL,valid_from timestamptz NOT NULL,
 valid_until timestamptz NOT NULL,PRIMARY KEY(legal_entity_id,employee_id),
 FOREIGN KEY(legal_entity_id,employee_id) REFERENCES hft.employee(legal_entity_id,employee_id),
 FOREIGN KEY(legal_entity_id,person_id) REFERENCES hft.approval_human(legal_entity_id,person_id),
 CHECK(valid_from<valid_until)
);
CREATE TABLE hft.employee_person_link_revocation (
 legal_entity_id text NOT NULL,employee_id text NOT NULL,person_id text NOT NULL,
 revoked_by text NOT NULL,reason text NOT NULL CHECK(pg_catalog.length(pg_catalog.btrim(reason))>0),
 revoked_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
 PRIMARY KEY(legal_entity_id,employee_id),
 FOREIGN KEY(legal_entity_id,employee_id) REFERENCES hft.employee_person_link(legal_entity_id,employee_id)
);
CREATE TABLE hft.approval_human_revocation (
 legal_entity_id text NOT NULL,person_id text NOT NULL,
 revoked_by text NOT NULL,reason text NOT NULL CHECK(length(pg_catalog.btrim(reason))>0),
 revoked_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
 PRIMARY KEY(legal_entity_id,person_id),
 FOREIGN KEY(legal_entity_id,person_id)
 REFERENCES hft.approval_human(legal_entity_id,person_id)
);
CREATE TRIGGER p2_person_revocation_immutable BEFORE UPDATE OR DELETE ON hft.approval_human_revocation
 FOR EACH ROW EXECUTE FUNCTION hft.deny_fact_mutation();
CREATE OR REPLACE FUNCTION hft.p2_lock_human_revoke_v1()
RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $lock_human$
DECLARE w record;
BEGIN
 FOR w IN SELECT legal_entity_id,site_id,warehouse_id FROM hft.warehouse
  WHERE legal_entity_id=NEW.legal_entity_id
  ORDER BY legal_entity_id,site_id,warehouse_id LOOP
   PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(
     'HFT:GATE:'||w.legal_entity_id||':'||w.site_id||':'||w.warehouse_id,0));
 END LOOP;
 RETURN NEW;
END $lock_human$;
CREATE OR REPLACE FUNCTION hft.p2_epoch_human_revoke_v1()
RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $epoch_human$
DECLARE w record;
BEGIN
 FOR w IN SELECT legal_entity_id,site_id,warehouse_id FROM hft.warehouse
  WHERE legal_entity_id=NEW.legal_entity_id
  ORDER BY legal_entity_id,site_id,warehouse_id LOOP
   UPDATE hft.posting_policy_epoch SET generation=generation+1
   WHERE legal_entity_id=w.legal_entity_id AND site_id=w.site_id
     AND warehouse_id=w.warehouse_id;
   IF NOT FOUND THEN RAISE EXCEPTION 'P2_HUMAN_REVOCATION_SCOPE_NOT_BOOTSTRAPPED'; END IF;
 END LOOP;
 RETURN NULL;
END $epoch_human$;
CREATE TRIGGER p2_person_revocation_gate BEFORE INSERT ON hft.approval_human_revocation
 FOR EACH ROW EXECUTE FUNCTION hft.p2_lock_human_revoke_v1();
CREATE TRIGGER p2_person_revocation_epoch AFTER INSERT ON hft.approval_human_revocation
 FOR EACH ROW EXECUTE FUNCTION hft.p2_epoch_human_revoke_v1();
CREATE TRIGGER p2_employee_identity_enroll_gate BEFORE INSERT ON hft.employee_person_link
 FOR EACH ROW EXECUTE FUNCTION hft.p2_lock_human_revoke_v1();
CREATE TRIGGER p2_employee_identity_enroll_epoch AFTER INSERT ON hft.employee_person_link
 FOR EACH ROW EXECUTE FUNCTION hft.p2_epoch_human_revoke_v1();
CREATE TRIGGER p2_employee_identity_revoke_gate BEFORE INSERT ON hft.employee_person_link_revocation
 FOR EACH ROW EXECUTE FUNCTION hft.p2_lock_human_revoke_v1();
CREATE TRIGGER p2_employee_identity_revoke_epoch AFTER INSERT ON hft.employee_person_link_revocation
 FOR EACH ROW EXECUTE FUNCTION hft.p2_epoch_human_revoke_v1();
CREATE OR REPLACE FUNCTION hft.p2_length_prefixed_v1(fields text[]) RETURNS bytea
LANGUAGE plpgsql IMMUTABLE STRICT SET search_path=pg_catalog,pg_temp AS $$
DECLARE value text; part bytea; length_bytes bytea; combined bytea:=''::bytea;
BEGIN
 IF cardinality(fields)>64 THEN RAISE EXCEPTION 'P2_TOO_MANY_MAC_FIELDS'; END IF;
 FOREACH value IN ARRAY fields LOOP
   IF value IS NULL THEN RAISE EXCEPTION 'P2_NULL_MAC_FIELD'; END IF;
   part:=pg_catalog.convert_to(value,'UTF8');
   IF pg_catalog.octet_length(part)>65535 THEN RAISE EXCEPTION 'P2_MAC_FIELD_TOO_LARGE'; END IF;
   length_bytes:=pg_catalog.decode(pg_catalog.lpad(pg_catalog.to_hex(pg_catalog.octet_length(part)),8,'0'),'hex');
   combined:=combined||length_bytes||part;
 END LOOP;
 RETURN combined;
END $$;
CREATE TRIGGER immutable_approval_human_v1 BEFORE UPDATE OR DELETE ON hft.approval_human FOR EACH ROW EXECUTE FUNCTION hft.deny_fact_mutation();
CREATE TRIGGER immutable_approval_human_login_v1 BEFORE UPDATE OR DELETE ON hft.approval_human_login FOR EACH ROW EXECUTE FUNCTION hft.deny_fact_mutation();
CREATE TRIGGER immutable_employee_person_link_v1 BEFORE UPDATE OR DELETE ON hft.employee_person_link FOR EACH ROW EXECUTE FUNCTION hft.deny_fact_mutation();
CREATE TRIGGER immutable_employee_person_link_revocation_v1 BEFORE UPDATE OR DELETE ON hft.employee_person_link_revocation FOR EACH ROW EXECUTE FUNCTION hft.deny_fact_mutation();
ALTER TABLE hft.item ADD COLUMN description text
 CHECK(description IS NULL OR
 (length(description) BETWEEN 1 AND 160 AND description=btrim(description)
  AND description !~ '[[:cntrl:]]'));
CREATE TABLE hft.p3_master_actor_grant(
 legal_entity_id text NOT NULL,site_id text NOT NULL,warehouse_id text NOT NULL,
 actor_subject text NOT NULL,may_read boolean NOT NULL,may_submit boolean NOT NULL,
 active boolean NOT NULL,grant_evidence_sha256 text NOT NULL
 CHECK(grant_evidence_sha256~'^[0-9a-f]{64}$'),
 PRIMARY KEY(legal_entity_id,site_id,warehouse_id,actor_subject),
 FOREIGN KEY(legal_entity_id,warehouse_id,site_id)
 REFERENCES hft.warehouse(legal_entity_id,warehouse_id,site_id)
);
CREATE TABLE hft.p3_master_actor_grant_revocation(
 legal_entity_id text NOT NULL,site_id text NOT NULL,warehouse_id text NOT NULL,
 actor_subject text NOT NULL,revoked_by text NOT NULL,
 evidence_sha256 text NOT NULL CHECK(evidence_sha256~'^[0-9a-f]{64}$'),
 revoked_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
 PRIMARY KEY(legal_entity_id,site_id,warehouse_id,actor_subject),
 FOREIGN KEY(legal_entity_id,site_id,warehouse_id,actor_subject)
 REFERENCES hft.p3_master_actor_grant(legal_entity_id,site_id,warehouse_id,actor_subject)
);
CREATE TABLE hft.p3_master_invocation_nonce(
 key_version integer NOT NULL,nonce text NOT NULL CHECK(nonce~'^[0-9a-f]{48}$'),
 request_id uuid NOT NULL UNIQUE,payload_sha256 text NOT NULL,
 actor_subject text NOT NULL,session_id text NOT NULL,used_at timestamptz
 NOT NULL DEFAULT clock_timestamp(),
 PRIMARY KEY(key_version,nonce)
);
CREATE TABLE hft.p3_master_change_request(
 request_id uuid PRIMARY KEY,kind text NOT NULL
 CHECK(kind IN ('EMPLOYEE','ITEM','SUPPLIER','WAREHOUSE','LOCATION')),
 operation text NOT NULL CHECK(operation IN ('CREATE','EDIT','ACTIVATE','DEACTIVATE')),
 legal_entity_id text NOT NULL,site_id text NOT NULL,warehouse_id text NOT NULL,
 record_id text NOT NULL,expected_version bigint NOT NULL CHECK(expected_version>=0),
 reason text NOT NULL,proposed_values jsonb NOT NULL,payload_sha256 text NOT NULL,
 requester_subject text NOT NULL,requester_session_id text NOT NULL,
 requested_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 FOREIGN KEY(legal_entity_id,warehouse_id,site_id)
 REFERENCES hft.warehouse(legal_entity_id,warehouse_id,site_id),
 CHECK(payload_sha256~'^[0-9a-f]{64}$'),
 CHECK(jsonb_typeof(proposed_values)='object'),
 CHECK((operation='CREATE' AND expected_version=0) OR
       (operation<>'CREATE' AND expected_version>0))
);
CREATE TABLE hft.p3_master_action_policy(
 legal_entity_id text NOT NULL,site_id text NOT NULL,warehouse_id text NOT NULL,
 kind text NOT NULL CHECK(kind IN ('EMPLOYEE','ITEM','SUPPLIER','WAREHOUSE','LOCATION')),
 operation text NOT NULL CHECK(operation IN ('CREATE','EDIT','ACTIVATE','DEACTIVATE')),
 policy_revision bigint NOT NULL CHECK(policy_revision>0),
 allow_action boolean NOT NULL,require_independent_person boolean NOT NULL,
 require_checker boolean NOT NULL,
 evidence_sha256 text NOT NULL CHECK(evidence_sha256~'^[0-9a-f]{64}$'),
 valid_from timestamptz NOT NULL,valid_until timestamptz NOT NULL,
 PRIMARY KEY(legal_entity_id,site_id,warehouse_id,kind,operation,policy_revision),
 FOREIGN KEY(legal_entity_id,warehouse_id,site_id)
 REFERENCES hft.warehouse(legal_entity_id,warehouse_id,site_id),
 CHECK(valid_from<valid_until)
);
CREATE TABLE hft.p3_master_approver_qualification(
 legal_entity_id text NOT NULL,site_id text NOT NULL,warehouse_id text NOT NULL,
 person_id text NOT NULL,kind text NOT NULL CHECK(kind='EMPLOYEE'),
 operation text NOT NULL CHECK(operation IN ('CREATE','EDIT','ACTIVATE','DEACTIVATE')),
 valid_from timestamptz NOT NULL,valid_until timestamptz NOT NULL,
 evidence_sha256 text NOT NULL CHECK(evidence_sha256~'^[0-9a-f]{64}$'),
 PRIMARY KEY(legal_entity_id,site_id,warehouse_id,person_id,kind,operation),
 FOREIGN KEY(legal_entity_id,person_id)
 REFERENCES hft.approval_human(legal_entity_id,person_id),
 FOREIGN KEY(legal_entity_id,warehouse_id,site_id)
 REFERENCES hft.warehouse(legal_entity_id,warehouse_id,site_id),
 CHECK(valid_from<valid_until)
);
CREATE TABLE hft.p3_master_qualification_revocation(
 legal_entity_id text NOT NULL,site_id text NOT NULL,warehouse_id text NOT NULL,
 person_id text NOT NULL,kind text NOT NULL,operation text NOT NULL,
 revoked_by text NOT NULL,revocation_evidence_sha256 text NOT NULL
 CHECK(revocation_evidence_sha256~'^[0-9a-f]{64}$'),
 revoked_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
 PRIMARY KEY(legal_entity_id,site_id,warehouse_id,person_id,kind,operation),
 FOREIGN KEY(legal_entity_id,site_id,warehouse_id,person_id,kind,operation)
 REFERENCES hft.p3_master_approver_qualification
 (legal_entity_id,site_id,warehouse_id,person_id,kind,operation)
);
CREATE TABLE hft.p3_master_decision_nonce(
 key_version integer NOT NULL,nonce text NOT NULL CHECK(nonce~'^[0-9a-f]{48}$'),
 request_id uuid NOT NULL UNIQUE REFERENCES hft.p3_master_change_request(request_id),
 payload_sha256 text NOT NULL CHECK(payload_sha256~'^[0-9a-f]{64}$'),
 actor_subject text NOT NULL,session_id text NOT NULL,
 proof_mac_sha256 text NOT NULL CHECK(proof_mac_sha256~'^[0-9a-f]{64}$'),
 used_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
 PRIMARY KEY(key_version,nonce)
);
CREATE TABLE hft.p3_master_decision(
 request_id uuid PRIMARY KEY REFERENCES hft.p3_master_change_request(request_id),
 decision text NOT NULL CHECK(decision IN ('APPROVED','DENIED')),
 approver_subject text NOT NULL,approver_session_id text NOT NULL,
 approver_person_id text NOT NULL,policy_revision bigint NOT NULL,
 request_payload_sha256 text NOT NULL CHECK(request_payload_sha256~'^[0-9a-f]{64}$'),
 signed_decision_sha256 text NOT NULL CHECK(signed_decision_sha256~'^[0-9a-f]{64}$'),
 signed_proof_mac_sha256 text NOT NULL CHECK(signed_proof_mac_sha256~'^[0-9a-f]{64}$'),
 evidence_sha256 text NOT NULL CHECK(evidence_sha256~'^[0-9a-f]{64}$'),
 reason text NOT NULL CHECK(pg_catalog.length(reason) BETWEEN 8 AND 300),
 decided_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
 FOREIGN KEY(request_id) REFERENCES hft.p3_master_decision_nonce(request_id)
);
CREATE TABLE hft.p3_master_revision(
 legal_entity_id text NOT NULL,kind text NOT NULL,record_id text NOT NULL,
 version bigint NOT NULL CHECK(version>0),request_id uuid NOT NULL UNIQUE
 REFERENCES hft.p3_master_change_request(request_id),
 before_snapshot jsonb,after_snapshot jsonb NOT NULL,actor_subject text NOT NULL,
 recorded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 PRIMARY KEY(legal_entity_id,kind,record_id,version)
);
CREATE TABLE hft.p3_master_audit(
 id uuid PRIMARY KEY DEFAULT pg_catalog.gen_random_uuid(),
 request_id uuid NOT NULL REFERENCES hft.p3_master_change_request(request_id),
 event_type text NOT NULL CHECK(event_type IN ('REQUESTED','DENIED','BLOCKED','APPROVED','APPLIED')),
 evidence_sha256 text NOT NULL CHECK(evidence_sha256~'^[0-9a-f]{64}$'),
 actor_subject text NOT NULL,recorded_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
DO $facts$ DECLARE t text;
BEGIN
 FOREACH t IN ARRAY ARRAY['p3_master_invocation_nonce','p3_master_change_request',
 'p3_master_decision','p3_master_revision','p3_master_audit',
  'p3_master_decision_nonce','p3_master_action_policy',
  'p3_master_approver_qualification','p3_master_qualification_revocation',
  'p3_master_actor_grant','p3_master_actor_grant_revocation']
 LOOP
 EXECUTE pg_catalog.format('CREATE TRIGGER %I BEFORE UPDATE OR DELETE ON hft.%I '||
  'FOR EACH ROW EXECUTE FUNCTION hft.deny_fact_mutation()',
  'p3_immutable_'||t,t);
 END LOOP;
END $facts$;
CREATE VIEW hft.p3_master_read_v1 AS
 SELECT 'EMPLOYEE'::text kind,legal_entity_id,site_id,''::text warehouse_id,
 employee_id record_id,version,active,
 pg_catalog.jsonb_build_object('fullName',full_name,'department',department,
  'designation',designation,'siteId',site_id) AS master_values FROM hft.employee
 UNION ALL SELECT 'ITEM',legal_entity_id,''::text,''::text,item_code,
 version,active,pg_catalog.jsonb_build_object('uom',uom,'controlType',control_type)
 || CASE WHEN description IS NULL THEN '{}'::jsonb ELSE pg_catalog.jsonb_build_object('description',description) END
 FROM hft.item
 UNION ALL SELECT 'SUPPLIER',legal_entity_id,''::text,''::text,supplier_id,
 version,active,pg_catalog.jsonb_build_object('legalName',legal_name)
 FROM hft.supplier
 UNION ALL SELECT 'WAREHOUSE',legal_entity_id,site_id,warehouse_id,warehouse_id,
 version,active,pg_catalog.jsonb_build_object('name',name,'siteId',site_id)
 FROM hft.warehouse
 UNION ALL SELECT 'LOCATION',l.legal_entity_id,w.site_id,l.warehouse_id,l.location_id,
 l.version,l.active,pg_catalog.jsonb_build_object('parentLocationId',
 coalesce(l.parent_location_id,''))
 FROM hft.location l JOIN hft.warehouse w ON
 w.legal_entity_id=l.legal_entity_id AND w.warehouse_id=l.warehouse_id;
CREATE VIEW hft.p3_master_request_status_v1 AS
 SELECT r.request_id,r.kind,r.operation,r.legal_entity_id,r.site_id,r.warehouse_id,
 r.record_id,r.expected_version,r.reason,r.requester_subject,r.requested_at,
 CASE WHEN a.request_id IS NOT NULL THEN 'APPLIED'
 WHEN d.decision IS NOT NULL THEN d.decision ELSE 'PENDING_APPROVAL' END AS state,
 r.payload_sha256,r.proposed_values,d.approver_subject,d.policy_revision
 FROM hft.p3_master_change_request r LEFT JOIN hft.p3_master_decision d
 ON d.request_id=r.request_id
 LEFT JOIN hft.p3_master_revision a ON a.request_id=r.request_id;
CREATE FUNCTION hft.p3_master_fields_v1(p jsonb) RETURNS text[]
 LANGUAGE plpgsql IMMUTABLE SET search_path=pg_catalog,pg_temp AS $p3fields$
DECLARE names text[]:=ARRAY['contractVersion','requestId','kind','operation',
 'legalEntityId','siteId','warehouseId','recordId','expectedVersion','reason','values'];
 extra text[];k text;result text[];v text;
BEGIN
 IF pg_catalog.jsonb_typeof(p)<>'object'
  OR (SELECT count(*) FROM pg_catalog.jsonb_object_keys(p))<>11
 THEN RAISE EXCEPTION 'P3_PAYLOAD_SHAPE_INVALID'; END IF;
 FOREACH k IN ARRAY names LOOP
  IF NOT (p?k) THEN RAISE EXCEPTION 'P3_FIELD_MISSING:%',k; END IF;
 END LOOP;
 IF (p->>'contractVersion' NOT IN ('HFT-R1-P3-MASTER-V1','HFT-R1-P3-ITEM-DESCRIPTION-V2'))
 OR (p->>'contractVersion'='HFT-R1-P3-ITEM-DESCRIPTION-V2' AND
    (p->>'kind'<>'ITEM' OR p->>'operation' NOT IN ('CREATE','EDIT')))
  OR p->>'kind' NOT IN ('EMPLOYEE','ITEM','SUPPLIER','WAREHOUSE','LOCATION')
  OR p->>'operation' NOT IN ('CREATE','EDIT','ACTIVATE','DEACTIVATE')
  OR (p->>'requestId') !~ '^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'
 THEN RAISE EXCEPTION 'P3_PAYLOAD_ACTION_INVALID'; END IF;
 FOREACH k IN ARRAY ARRAY['legalEntityId','siteId','warehouseId','recordId'] LOOP
  IF pg_catalog.jsonb_typeof(p->k)<>'string' OR
   (p->>k) !~ '^[A-Z0-9][A-Z0-9._-]{1,63}$'
  THEN RAISE EXCEPTION 'P3_SCOPE_IDENTIFIER_INVALID:%',k; END IF;
 END LOOP;
 IF pg_catalog.jsonb_typeof(p->'expectedVersion')<>'string'
 OR (p->>'expectedVersion') !~ '^(0|[1-9][0-9]*)$'
 OR pg_catalog.length(p->>'expectedVersion')>19
 OR (p->>'expectedVersion')::numeric>9223372036854775807
 OR ((p->>'operation'='CREATE')<>(p->>'expectedVersion'='0'))
 THEN RAISE EXCEPTION 'P3_EXPECTED_VERSION_INVALID'; END IF;
 IF pg_catalog.jsonb_typeof(p->'reason')<>'string'
 OR pg_catalog.length(p->>'reason') NOT BETWEEN 8 AND 300
 OR pg_catalog.btrim(p->>'reason')<>p->>'reason'
 THEN RAISE EXCEPTION 'P3_REASON_INVALID'; END IF;
 IF pg_catalog.jsonb_typeof(p->'values')<>'object'
 THEN RAISE EXCEPTION 'P3_VALUES_SHAPE_INVALID'; END IF;
 extra:=CASE WHEN p->>'operation' IN ('ACTIVATE','DEACTIVATE') THEN ARRAY[]::text[]
 WHEN p->>'kind'='EMPLOYEE' THEN ARRAY['fullName','department','designation','siteId']
 WHEN p->>'kind'='ITEM' AND p->>'contractVersion'='HFT-R1-P3-ITEM-DESCRIPTION-V2' THEN ARRAY['uom','controlType','description']
 WHEN p->>'kind'='ITEM' THEN ARRAY['uom','controlType']
 WHEN p->>'kind'='SUPPLIER' THEN ARRAY['legalName']
 WHEN p->>'kind'='WAREHOUSE' THEN ARRAY['name','siteId']
 ELSE ARRAY['parentLocationId'] END;
 IF (SELECT count(*) FROM pg_catalog.jsonb_object_keys(p->'values'))<>
    pg_catalog.cardinality(extra) THEN RAISE EXCEPTION 'P3_VALUES_COUNT_INVALID'; END IF;
 FOREACH k IN ARRAY extra LOOP
  IF NOT (p->'values'?k) OR pg_catalog.jsonb_typeof(p->'values'->k)<>'string'
  THEN RAISE EXCEPTION 'P3_VALUE_MISSING_OR_NOT_STRING:%',k; END IF;
  v:=p->'values'->>k;
  IF k='description' AND v ~ '[[:cntrl:]]'
  THEN RAISE EXCEPTION 'P3_ITEM_DESCRIPTION_INVALID'; END IF;
  IF NOT (k='parentLocationId' AND v='') AND
    (v='' OR pg_catalog.length(v)>160 OR v<>pg_catalog.btrim(v))
  THEN RAISE EXCEPTION 'P3_VALUE_INVALID:%',k; END IF;
  IF k='uom' AND v COLLATE "C" !~ '^[A-Za-z0-9][A-Za-z0-9._-]{1,63}$'
  THEN RAISE EXCEPTION 'P3_VALUE_REFERENCE_INVALID:%',k; END IF;
  IF k IN ('siteId','parentLocationId') AND v<>'' AND
    v !~ '^[A-Z0-9][A-Z0-9._-]{1,63}$'
  THEN RAISE EXCEPTION 'P3_VALUE_REFERENCE_INVALID:%',k; END IF;
 END LOOP;
 IF p->>'kind'='ITEM' AND p->>'operation' IN ('CREATE','EDIT')
 AND p->'values'->>'controlType' NOT IN ('NONE','BATCH','SERIAL')
 THEN RAISE EXCEPTION 'P3_CONTROL_TYPE_INVALID'; END IF;
 IF p->>'kind'='WAREHOUSE' AND p->>'recordId'<>p->>'warehouseId'
 OR p->>'kind' IN ('EMPLOYEE','WAREHOUSE') AND p->>'operation' IN ('CREATE','EDIT')
   AND p->'values'->>'siteId'<>p->>'siteId'
 OR p->>'kind'='LOCATION' AND p->'values'->>'parentLocationId'=p->>'recordId'
 THEN RAISE EXCEPTION 'P3_SCOPE_FIELD_MISMATCH'; END IF;
 result:=ARRAY[p->>'contractVersion',p->>'requestId',p->>'kind',p->>'operation',
 p->>'legalEntityId',p->>'siteId',p->>'warehouseId',p->>'recordId',
 p->>'expectedVersion',p->>'reason'];
 RETURN result||ARRAY(SELECT p->'values'->>x.key
  FROM pg_catalog.unnest(extra) WITH ORDINALITY AS x(key,ordinality)
  ORDER BY x.ordinality);
END $p3fields$;
CREATE FUNCTION hft.p3_master_digest_v1(p jsonb) RETURNS text
 LANGUAGE sql STABLE SET search_path=pg_catalog,pg_temp AS $$
 SELECT pg_catalog.encode(hft_crypto.digest(
  hft.p2_length_prefixed_v1(hft.p3_master_fields_v1(p)),'sha256'),'hex')
$$;
CREATE FUNCTION hft.p3_master_read_fields_v1(q jsonb) RETURNS text[]
 LANGUAGE plpgsql IMMUTABLE SET search_path=pg_catalog,pg_temp AS $readfields$
DECLARE field text;expected text[]:=ARRAY['intent','kind','legalEntityId',
 'siteId','warehouseId','search'];v text;
BEGIN
 IF pg_catalog.jsonb_typeof(q)<>'object' THEN
  RAISE EXCEPTION 'P3_READ_SHAPE_INVALID'; END IF;
 IF q->>'intent' NOT IN ('LIST','GET','REQUESTS','REVIEW_QUEUE','ITEM_GALLERY')
  OR q->>'kind' NOT IN ('EMPLOYEE','ITEM','SUPPLIER','WAREHOUSE','LOCATION')
 THEN RAISE EXCEPTION 'P3_READ_KIND_INVALID'; END IF;
 IF q->>'intent'='REVIEW_QUEUE' AND q->>'kind'<>'EMPLOYEE'
 THEN RAISE EXCEPTION 'P3_EMPLOYEE_ONLY_REVIEW_QUEUE'; END IF;
 IF q->>'intent'='ITEM_GALLERY' AND q->>'kind'<>'ITEM'
 THEN RAISE EXCEPTION 'P3_ITEM_GALLERY_KIND_REQUIRED'; END IF;
 IF q->>'intent' IN ('GET','ITEM_GALLERY') THEN expected:=expected||ARRAY['recordId']; END IF;
 IF (SELECT count(*) FROM pg_catalog.jsonb_object_keys(q))<>pg_catalog.cardinality(expected)
 THEN RAISE EXCEPTION 'P3_READ_FIELD_COUNT_INVALID'; END IF;
 FOREACH field IN ARRAY expected LOOP
  IF NOT (q?field) OR pg_catalog.jsonb_typeof(q->field)<>'string'
  THEN RAISE EXCEPTION 'P3_READ_FIELD_MISSING:%',field; END IF;
 END LOOP;
 FOREACH field IN ARRAY ARRAY['legalEntityId','siteId','warehouseId'] LOOP
  IF (q->>field) !~ '^[A-Z0-9][A-Z0-9._-]{1,63}$'
  THEN RAISE EXCEPTION 'P3_READ_SCOPE_INVALID:%',field; END IF;
 END LOOP;
 v:=q->>'search';
 IF pg_catalog.length(v)>80 OR v !~ '^[A-Za-z0-9 ._-]*$'
 THEN RAISE EXCEPTION 'P3_READ_SEARCH_INVALID'; END IF;
 IF q->>'intent' IN ('GET','ITEM_GALLERY') AND (q->>'recordId') !~ '^[A-Z0-9][A-Z0-9._-]{1,63}$'
 THEN RAISE EXCEPTION 'P3_READ_RECORD_INVALID'; END IF;
 IF q->>'intent'='GET' AND q->>'kind'='WAREHOUSE' AND
 q->>'recordId'<>q->>'warehouseId'
 THEN RAISE EXCEPTION 'P3_READ_WAREHOUSE_CROSS_SCOPE'; END IF;
 RETURN ARRAY['HFT-R1-P3-MASTER-READ-V1',q->>'intent',q->>'kind',
 q->>'legalEntityId',q->>'siteId',q->>'warehouseId',q->>'search',
 coalesce(q->>'recordId','')];
END $readfields$;
CREATE FUNCTION hft.p3_master_read_digest_v1(q jsonb) RETURNS text
 LANGUAGE sql STABLE SET search_path=pg_catalog,pg_temp AS $readsha$
 SELECT pg_catalog.encode(hft_crypto.digest(
 hft.p2_length_prefixed_v1(hft.p3_master_read_fields_v1(q)),'sha256'),'hex')
$readsha$;
CREATE FUNCTION hft.p3_employee_decision_fields_v1(d jsonb) RETURNS text[]
 LANGUAGE plpgsql IMMUTABLE SET search_path=pg_catalog,pg_temp AS $decision_fields$
DECLARE
 names text[]:=ARRAY['decisionVersion','requestId','requestPayloadSha256',
 'recordId','expectedVersion','policyRevision','decision','evidenceSha256',
 'reason','legalEntityId','siteId','warehouseId'];name text;v text;
BEGIN
 IF pg_catalog.jsonb_typeof(d)<>'object'
 OR (SELECT count(*) FROM pg_catalog.jsonb_object_keys(d))<>12
 THEN RAISE EXCEPTION 'P3_DECISION_SHAPE_INVALID'; END IF;
 FOREACH name IN ARRAY names LOOP
  IF NOT (d?name) OR pg_catalog.jsonb_typeof(d->name)<>'string'
  THEN RAISE EXCEPTION 'P3_DECISION_FIELD_MISSING:%',name; END IF;
 END LOOP;
 IF d->>'decisionVersion'<>'HFT-R1-P3-EMPLOYEE-DECISION-V1'
 OR d->>'decision' NOT IN ('APPROVED','DENIED')
 OR (d->>'requestId') !~ '^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'
 OR (d->>'requestPayloadSha256') !~ '^[0-9a-f]{64}$'
 OR (d->>'evidenceSha256') !~ '^[0-9a-f]{64}$'
 THEN RAISE EXCEPTION 'P3_DECISION_IDENTITY_INVALID'; END IF;
 FOREACH name IN ARRAY ARRAY['recordId','legalEntityId','siteId','warehouseId'] LOOP
  IF (d->>name) !~ '^[A-Z0-9][A-Z0-9._-]{1,63}$'
  THEN RAISE EXCEPTION 'P3_DECISION_SCOPE_INVALID:%',name; END IF;
 END LOOP;
 IF (d->>'expectedVersion') !~ '^(0|[1-9][0-9]{0,17})$'
 OR (d->>'policyRevision') !~ '^[1-9][0-9]{0,17}$'
 OR pg_catalog.length(d->>'reason') NOT BETWEEN 8 AND 300
 OR pg_catalog.btrim(d->>'reason')<>d->>'reason'
 THEN RAISE EXCEPTION 'P3_DECISION_REVISION_OR_REASON_INVALID'; END IF;
 RETURN ARRAY(SELECT d->>x.name
 FROM pg_catalog.unnest(names) WITH ORDINALITY AS x(name,ordinality)
 ORDER BY x.ordinality);
END $decision_fields$;
CREATE FUNCTION hft.p3_employee_decision_digest_v1(d jsonb) RETURNS text
 LANGUAGE sql STABLE SET search_path=pg_catalog,pg_temp AS $decision_sha$
 SELECT pg_catalog.encode(hft_crypto.digest(hft.p2_length_prefixed_v1(
 hft.p3_employee_decision_fields_v1(d)),'sha256'),'hex')
$decision_sha$;
CREATE FUNCTION hft.p3_lock_policy_authority_gate_v1()
 RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $policy_gate$
BEGIN
 PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(
 'HFT:GATE:'||NEW.legal_entity_id||':'||NEW.site_id||':'||NEW.warehouse_id,0));
 IF TG_RELID='hft.p3_master_action_policy'::regclass THEN
 IF EXISTS(
  SELECT 1 FROM hft.p3_master_action_policy p
  WHERE p.legal_entity_id=NEW.legal_entity_id
   AND p.site_id=NEW.site_id AND p.warehouse_id=NEW.warehouse_id
   AND p.kind=NEW.kind AND p.operation=NEW.operation
   AND p.policy_revision>=NEW.policy_revision)
 THEN RAISE EXCEPTION 'P3_POLICY_REVISION_NOT_MONOTONIC'; END IF;
 END IF;
 RETURN NEW;
END $policy_gate$;
CREATE TRIGGER p3_policy_gate BEFORE INSERT ON hft.p3_master_action_policy
 FOR EACH ROW EXECUTE FUNCTION hft.p3_lock_policy_authority_gate_v1();
CREATE TRIGGER p3_qualify_gate BEFORE INSERT ON hft.p3_master_approver_qualification
 FOR EACH ROW EXECUTE FUNCTION hft.p3_lock_policy_authority_gate_v1();
CREATE TRIGGER p3_qualification_revoke_gate BEFORE INSERT ON hft.p3_master_qualification_revocation
 FOR EACH ROW EXECUTE FUNCTION hft.p3_lock_policy_authority_gate_v1();
CREATE TRIGGER p3_master_actor_revoke_gate BEFORE INSERT
 ON hft.p3_master_actor_grant_revocation FOR EACH ROW
 EXECUTE FUNCTION hft.p3_lock_policy_authority_gate_v1();
CREATE TRIGGER p3_employee_revision_immutable BEFORE UPDATE OR DELETE
 ON hft.employee_revision FOR EACH ROW EXECUTE FUNCTION hft.deny_fact_mutation();
GRANT USAGE ON SCHEMA hft TO hft_r1_p3_master_owner,hft_r1_p3_master_runtime;
GRANT SELECT ON hft.posting_session,hft.p3_master_actor_grant,
 hft.p3_master_read_v1,hft.p3_master_request_status_v1,
 hft.p3_master_change_request,hft.p3_master_decision,hft.p3_master_revision,
 hft.p3_master_audit,hft.p3_master_decision_nonce,hft.p3_master_invocation_nonce,
 hft.p3_master_action_policy,hft.p3_master_approver_qualification,
 hft.p3_master_qualification_revocation,hft.p3_master_actor_grant_revocation,
 hft.approval_human,
 hft.approval_human_login,hft.approval_human_revocation,
 hft.employee_revision,hft.employee_custody,hft.legal_entity,hft.site,
 hft.warehouse TO hft_r1_p3_master_owner;
GRANT SELECT,INSERT,UPDATE ON hft.employee TO hft_r1_p3_master_owner;
GRANT INSERT ON hft.employee_revision TO hft_r1_p3_master_owner;
GRANT INSERT ON hft.p3_master_invocation_nonce,hft.p3_master_change_request,
 hft.p3_master_audit,hft.p3_master_decision_nonce,hft.p3_master_decision,
 hft.p3_master_revision TO hft_r1_p3_master_owner;
GRANT SELECT ON hft.p3_master_change_request,hft.p3_master_decision,
 hft.p3_master_revision,hft.p3_master_audit,hft.p3_master_decision_nonce,
 hft.p3_master_actor_grant_revocation,hft.employee_revision TO hft_r1_audit_verify;
GRANT INSERT,SELECT ON hft.p3_master_actor_grant,
 hft.p3_master_actor_grant_revocation,hft.p3_master_action_policy,
 hft.p3_master_approver_qualification,hft.p3_master_qualification_revocation
 TO hft_r1_governance_issuer;
GRANT EXECUTE ON FUNCTION hft.p3_master_fields_v1(jsonb),
 hft.p3_master_digest_v1(jsonb),hft.p3_master_read_fields_v1(jsonb),
 hft.p3_master_read_digest_v1(jsonb),
 hft.p3_employee_decision_fields_v1(jsonb),
 hft.p3_employee_decision_digest_v1(jsonb),
 hft.p2_length_prefixed_v1(text[]) TO hft_r1_p3_master_owner;
GRANT USAGE ON SCHEMA hft TO hft_r1_p3_employee_bridge_owner,hft_r1_governance_issuer,hft_r1_audit_verify;
GRANT SELECT ON hft.warehouse TO hft_r1_governance_issuer;
GRANT SELECT,UPDATE(generation) ON hft.posting_policy_epoch TO hft_r1_governance_issuer;
GRANT INSERT ON hft.employee_person_link,hft.employee_person_link_revocation TO hft_r1_governance_issuer;
GRANT SELECT ON hft.posting_session,hft.approval_human,hft.approval_human_login,hft.approval_human_revocation,hft.employee_person_link,hft.employee_person_link_revocation,hft.p3_master_actor_grant,hft.p3_master_actor_grant_revocation,hft.employee,hft.employee_revision TO hft_r1_p3_employee_bridge_owner;
GRANT INSERT(session_id,actor_subject,expires_at) ON hft.posting_session TO hft_r1_p3_employee_bridge_owner;
GRANT EXECUTE ON FUNCTION hft.p2_length_prefixed_v1(text[]),hft.p3_master_digest_v1(jsonb),hft.p3_master_fields_v1(jsonb),hft.p3_employee_decision_digest_v1(jsonb),hft.p3_employee_decision_fields_v1(jsonb),hft.p3_master_read_digest_v1(jsonb),hft.p3_master_read_fields_v1(jsonb) TO hft_r1_p3_employee_bridge_owner;
REVOKE ALL ON FUNCTION hft.p2_length_prefixed_v1(text[]),hft.p3_master_digest_v1(jsonb),hft.p3_master_fields_v1(jsonb),hft.p3_employee_decision_digest_v1(jsonb),hft.p3_employee_decision_fields_v1(jsonb),hft.p3_master_read_digest_v1(jsonb),hft.p3_master_read_fields_v1(jsonb),hft.p2_bootstrap_new_warehouse_v1(),hft.p2_lock_human_revoke_v1(),hft.p2_epoch_human_revoke_v1(),hft.p3_lock_policy_authority_gate_v1() FROM PUBLIC;
GRANT CREATE ON SCHEMA hft TO hft_r1_p3_master_owner;
RESET ROLE;
SET LOCAL ROLE hft_r1_p3_master_owner;
CREATE FUNCTION hft.p3_read_masters_v1(q jsonb,proof jsonb) RETURNS jsonb
 LANGUAGE plpgsql VOLATILE SECURITY DEFINER
 SET search_path=pg_catalog,pg_temp AS $reader$
DECLARE
 e text:=q->>'legalEntityId';s text:=q->>'siteId';w text:=q->>'warehouseId';
 actor text; digest text;given bytea;expected bytea;difference integer:=0; idx integer;
 issued bigint;expires bigint;ver integer;now_epoch bigint;
 secret hft_secret.p3_master_invocation_key%ROWTYPE;
 rows_json jsonb:='[]'::jsonb; who text; decision_person text;
 version_count bigint; version_rows jsonb;
BEGIN
 IF pg_catalog.current_setting('transaction_read_only')<>'on'
 OR NOT pg_catalog.pg_has_role(session_user,'hft_r1_p3_master_runtime','MEMBER')
 OR pg_catalog.pg_has_role(session_user,'hft_r1_p3_master_owner','MEMBER')
 OR pg_catalog.pg_has_role(session_user,'hft_engineering','MEMBER')
 THEN RAISE EXCEPTION 'P3_RESTRICTED_READ_ONLY_LOGIN_REQUIRED'; END IF;
 PERFORM hft.p3_master_read_fields_v1(q);
 digest:=hft.p3_master_read_digest_v1(q);
 IF pg_catalog.jsonb_typeof(proof)<>'object'
 OR (SELECT count(*) FROM pg_catalog.jsonb_object_keys(proof))<>9
 OR proof->>'proofVersion'<>'HFT-R1-P3-MASTER-READ-HMAC-V1'
 OR proof->>'payloadSha256' IS DISTINCT FROM digest
 OR (proof->>'actorSubject') !~ '^[A-Za-z0-9][A-Za-z0-9._:-]{1,127}$'
 OR (proof->>'sessionId') !~ '^[A-Za-z0-9][A-Za-z0-9._:-]{1,127}$'
 OR (proof->>'nonce') !~ '^[0-9a-f]{48}$'
 OR (proof->>'macSha256') !~ '^[0-9a-f]{64}$'
 OR (proof->>'issuedAt') !~ '^[1-9][0-9]{0,18}$'
 OR (proof->>'expiresAt') !~ '^[1-9][0-9]{0,18}$'
 OR (proof->>'keyVersion') !~ '^[1-9][0-9]{0,9}$'
 THEN RAISE EXCEPTION 'P3_READ_PROOF_FORMAT_INVALID'; END IF;
 FOR who IN SELECT x.name FROM pg_catalog.unnest(ARRAY['proofVersion',
 'actorSubject','sessionId','payloadSha256','issuedAt','expiresAt',
 'nonce','keyVersion','macSha256']) AS x(name) LOOP
 IF pg_catalog.jsonb_typeof(proof->who)<>'string'
 THEN RAISE EXCEPTION 'P3_READ_PROOF_NOT_STRING'; END IF; END LOOP;
 IF (proof->>'issuedAt')::numeric>9223372036854775807
 OR (proof->>'expiresAt')::numeric>9223372036854775807
 OR (proof->>'keyVersion')::numeric>2147483647
 THEN RAISE EXCEPTION 'P3_READ_PROOF_NUMBER_RANGE'; END IF;
 actor:=proof->>'actorSubject';
 issued:=(proof->>'issuedAt')::bigint;expires:=(proof->>'expiresAt')::bigint;
 ver:=(proof->>'keyVersion')::integer;
 now_epoch:=pg_catalog.floor(extract(epoch FROM pg_catalog.clock_timestamp()))::bigint;
 IF issued>now_epoch+30 OR expires<=now_epoch OR expires<=issued OR expires-issued>60
 THEN RAISE EXCEPTION 'P3_READ_PROOF_EXPIRED'; END IF;
 SELECT * INTO secret FROM hft_secret.p3_master_invocation_key key
 WHERE key.key_version=ver;
 IF secret.key_version IS NULL OR secret.revoked_at IS NOT NULL
 OR pg_catalog.clock_timestamp()<secret.not_before OR
 pg_catalog.clock_timestamp()>=secret.not_after
 THEN RAISE EXCEPTION 'P3_READ_SIGNING_KEY_INACTIVE'; END IF;
 expected:=hft_crypto.hmac(hft.p2_length_prefixed_v1(ARRAY[
 'HFT-R1-P3-MASTER-READ-HMAC-V1',actor,proof->>'sessionId',digest,
 proof->>'issuedAt',proof->>'expiresAt',proof->>'nonce',proof->>'keyVersion']),
 secret.key_bytes,'sha256');
 given:=pg_catalog.decode(proof->>'macSha256','hex');
 IF pg_catalog.octet_length(expected)<>32 OR pg_catalog.octet_length(given)<>32
 THEN RAISE EXCEPTION 'P3_READ_MAC_LENGTH_INVALID'; END IF;
 FOR idx IN 0..31 LOOP difference:=difference |
  (pg_catalog.get_byte(expected,idx) # pg_catalog.get_byte(given,idx)); END LOOP;
 IF difference<>0 THEN RAISE EXCEPTION 'P3_READ_MAC_INVALID'; END IF;
 PERFORM 1 FROM hft.posting_session sess
 WHERE sess.session_id=proof->>'sessionId' AND sess.actor_subject=actor
 AND sess.revoked_at IS NULL AND sess.expires_at>pg_catalog.clock_timestamp();
 IF NOT FOUND THEN RAISE EXCEPTION 'P3_READ_SESSION_NOT_ACTIVE'; END IF;
 PERFORM 1 FROM hft.p3_master_actor_grant grant_row
 WHERE grant_row.legal_entity_id=e AND grant_row.site_id=s
 AND grant_row.warehouse_id=w AND grant_row.actor_subject=actor
 AND grant_row.active AND grant_row.may_read
 AND NOT EXISTS (SELECT 1 FROM hft.p3_master_actor_grant_revocation rev
  WHERE rev.legal_entity_id=e AND rev.site_id=s AND rev.warehouse_id=w
   AND rev.actor_subject=actor);
 IF NOT FOUND THEN RAISE EXCEPTION 'P3_READ_PERSISTED_SCOPE_DENIED'; END IF;
 PERFORM 1 FROM hft.warehouse wh JOIN hft.site site
  ON site.legal_entity_id=wh.legal_entity_id AND site.id=wh.site_id
 JOIN hft.legal_entity le ON le.id=wh.legal_entity_id
 WHERE wh.legal_entity_id=e AND wh.site_id=s AND wh.warehouse_id=w
 AND wh.active AND site.active AND le.active;
 IF NOT FOUND THEN RAISE EXCEPTION 'P3_READ_SCOPE_INACTIVE'; END IF;
 IF q->>'intent' IN ('LIST','GET') THEN
  SELECT coalesce(pg_catalog.jsonb_agg(pg_catalog.to_jsonb(t)
   ORDER BY t.record_id),'[]'::jsonb) INTO rows_json
  FROM (SELECT record_id,kind,legal_entity_id,site_id,warehouse_id,
   version,active,master_values AS "values"
   FROM hft.p3_master_read_v1
   WHERE legal_entity_id=e AND kind=q->>'kind'
   AND site_id IN ('',s) AND warehouse_id IN ('',w)
   AND (q->>'intent'<>'GET' OR record_id=q->>'recordId')
   AND (q->>'intent'<>'LIST' OR
     pg_catalog.strpos(pg_catalog.lower(record_id),pg_catalog.lower(q->>'search'))>0)
   ORDER BY record_id LIMIT 50) t;
 ELSIF q->>'intent'='ITEM_GALLERY' THEN
  -- This separate HFT media schema is governed and deliberately optional
  -- during Employee P3 qualification. It must exist before Item gallery use.
  IF pg_catalog.to_regclass('hft.item_version_photo_coverage_v1') IS NULL
  OR pg_catalog.to_regclass('hft.item_photo_asset') IS NULL
  OR pg_catalog.to_regclass('hft.item_version_photo_link_revocation') IS NULL
  THEN RAISE EXCEPTION 'P3_ITEM_GALLERY_CATALOG_NOT_QUALIFIED'; END IF;
  PERFORM 1 FROM hft.item AS i
  WHERE i.legal_entity_id=e AND i.item_code=q->>'recordId';
  IF NOT FOUND THEN RAISE EXCEPTION 'P3_ITEM_GALLERY_ITEM_NOT_FOUND'; END IF;
  SELECT pg_catalog.count(*) INTO version_count
  FROM hft.item_version_photo_coverage_v1 AS v
  WHERE v.legal_entity_id=e AND v.item_code=q->>'recordId';
  IF version_count=0 THEN RAISE EXCEPTION 'P3_ITEM_VERSION_CENSUS_NOT_VERIFIED'; END IF;
  IF version_count>500 THEN RAISE EXCEPTION 'P3_ITEM_VERSION_CENSUS_TOO_LARGE'; END IF;
  -- Exactly one response record, with ALL product versions (including retired).
  -- Do not truncate a version list and call partial coverage complete.
  SELECT coalesce(pg_catalog.jsonb_agg(
    pg_catalog.jsonb_build_object(
     'versionCode',v.version_code,'state',v.state,
     'linkedCount',v.linked_count,'primaryLinkedCount',v.primary_link_count,
     'approvedCount',v.approved_count,
     'approvedPrimaryCount',v.approved_primary_count,
     'photos',coalesce((
       SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object(
        'mediaId',p.media_id::text,'versionCode',l.version_code,
        'role',l.photo_role,'sha256',p.sha256,'mimeType',p.mime_type,
        'byteSize',p.byte_size,'width',p.width,'height',p.height,
        'storageKey',p.storage_key,'source',p.source,
        'rightsEvidenceSha256',p.rights_evidence_sha256,
        'verification',p.review_state)
        ORDER BY l.photo_role,p.media_id)
       FROM hft.item_version_photo_link AS l
       JOIN hft.item_photo_asset AS p
        ON p.legal_entity_id=l.legal_entity_id AND p.item_code=l.item_code
        AND p.captured_version_code=l.version_code AND p.media_id=l.media_id
       WHERE l.legal_entity_id=v.legal_entity_id AND l.item_code=v.item_code
        AND l.version_code=v.version_code AND l.active
        AND p.review_state='APPROVED'
        AND p.rights_evidence_sha256 IS NOT NULL
        AND p.verified_by IS NOT NULL AND p.verified_at IS NOT NULL
        AND NOT EXISTS(SELECT 1 FROM hft.item_version_photo_link_revocation AS rev
         WHERE rev.legal_entity_id=l.legal_entity_id AND rev.item_code=l.item_code
           AND rev.version_code=l.version_code AND rev.media_id=l.media_id)
      ),'[]'::jsonb))
    ORDER BY v.version_code),'[]'::jsonb)
    INTO version_rows
  FROM hft.item_version_photo_coverage_v1 AS v
  WHERE v.legal_entity_id=e AND v.item_code=q->>'recordId';
  rows_json:=pg_catalog.jsonb_build_array(pg_catalog.jsonb_build_object(
   'legal_entity_id',e,'site_id','','warehouse_id','',
   'kind','ITEM','record_id',q->>'recordId','versions',version_rows));
 ELSIF q->>'intent'='REQUESTS' THEN
  SELECT coalesce(pg_catalog.jsonb_agg(pg_catalog.to_jsonb(t)
   ORDER BY t.requested_at DESC,t.request_id DESC),'[]'::jsonb) INTO rows_json
  FROM (SELECT request_id::text AS request_id,kind,operation,record_id,
   expected_version,state,reason,requested_at,requester_subject,
   legal_entity_id,site_id,warehouse_id,payload_sha256
   FROM hft.p3_master_request_status_v1
   WHERE legal_entity_id=e AND site_id=s AND warehouse_id=w
     AND kind=q->>'kind' AND requester_subject=actor
   ORDER BY requested_at DESC,request_id DESC LIMIT 50) t;
 ELSIF q->>'intent'='REVIEW_QUEUE' THEN
  -- P2 human IDs prevent two login aliases being counted as two people.
  -- A reviewer sees only pending Employee requests they are eligible to
  -- decide, under a currently effective action-specific policy.
  SELECT l.person_id INTO decision_person FROM hft.approval_human_login l
  JOIN hft.approval_human h ON h.legal_entity_id=l.legal_entity_id
  AND h.person_id=l.person_id
  WHERE l.legal_entity_id=e AND l.actor_subject=actor
  AND h.revoked_at IS NULL AND h.valid_from<=pg_catalog.clock_timestamp()
  AND h.valid_until>pg_catalog.clock_timestamp()
  AND NOT EXISTS(SELECT 1 FROM hft.approval_human_revocation hr
    WHERE hr.legal_entity_id=e AND hr.person_id=h.person_id);
  IF decision_person IS NULL THEN RAISE EXCEPTION 'P3_REVIEWER_IDENTITY_NOT_VERIFIED'; END IF;
  SELECT coalesce(pg_catalog.jsonb_agg(pg_catalog.to_jsonb(t)
   ORDER BY t.requested_at DESC,t.request_id DESC),'[]'::jsonb) INTO rows_json
  FROM (
  SELECT r.request_id::text AS request_id,r.legal_entity_id,r.site_id,
   r.warehouse_id,r.kind,r.operation,r.record_id,r.expected_version,
   r.reason,r.requested_at,r.requester_subject,r.payload_sha256,
   r.proposed_values,pol.policy_revision::text AS policy_revision,
   'PENDING_APPROVAL'::text AS state
  FROM hft.p3_master_change_request r
  JOIN hft.approval_human_login maker ON maker.legal_entity_id=r.legal_entity_id
   AND maker.actor_subject=r.requester_subject
  JOIN hft.p3_master_action_policy pol ON pol.legal_entity_id=r.legal_entity_id
   AND pol.site_id=r.site_id AND pol.warehouse_id=r.warehouse_id
   AND pol.kind=r.kind AND pol.operation=r.operation
   AND pol.policy_revision=(SELECT pg_catalog.max(p2.policy_revision)
     FROM hft.p3_master_action_policy p2
     WHERE p2.legal_entity_id=pol.legal_entity_id AND p2.site_id=pol.site_id
     AND p2.warehouse_id=pol.warehouse_id AND p2.kind=pol.kind
     AND p2.operation=pol.operation)
  JOIN hft.p3_master_approver_qualification qual ON
   qual.legal_entity_id=r.legal_entity_id AND qual.site_id=r.site_id
   AND qual.warehouse_id=r.warehouse_id AND qual.kind=r.kind
   AND qual.operation=r.operation AND qual.person_id=decision_person
  WHERE r.legal_entity_id=e AND r.site_id=s AND r.warehouse_id=w
   AND r.kind='EMPLOYEE' AND maker.person_id<>decision_person
   AND pol.allow_action AND pol.require_independent_person
   AND NOT pol.require_checker
   AND pol.valid_from<=pg_catalog.clock_timestamp()
   AND pol.valid_until>pg_catalog.clock_timestamp()
   AND qual.valid_from<=pg_catalog.clock_timestamp()
   AND qual.valid_until>pg_catalog.clock_timestamp()
   AND NOT EXISTS(SELECT 1 FROM hft.p3_master_qualification_revocation rev
     WHERE rev.legal_entity_id=e AND rev.site_id=s AND rev.warehouse_id=w
       AND rev.person_id=decision_person AND rev.kind=r.kind
       AND rev.operation=r.operation)
   AND NOT EXISTS(SELECT 1 FROM hft.p3_master_decision d
      WHERE d.request_id=r.request_id)
  ORDER BY r.requested_at DESC,r.request_id DESC LIMIT 50
  ) t;
 ELSE RAISE EXCEPTION 'P3_READ_INTENT_DENIED'; END IF;
 RETURN pg_catalog.jsonb_build_object('state','AVAILABLE','records',rows_json);
END $reader$;
CREATE FUNCTION hft.p3_submit_master_change_v1(p jsonb,proof jsonb) RETURNS uuid
 LANGUAGE plpgsql VOLATILE SECURITY DEFINER
 SET search_path=pg_catalog,pg_temp AS $p3submit$
DECLARE
 e text:=p->>'legalEntityId';s text:=p->>'siteId';w text:=p->>'warehouseId';
 actor text;mac bytea;claim bytea;diff integer:=0;i integer;digest text;
 now_epoch bigint;iat bigint;exp bigint;ver integer;existing record;
 secret hft_secret.p3_master_invocation_key%ROWTYPE;
BEGIN
 IF pg_catalog.current_setting('transaction_isolation')<>'serializable'
  OR NOT pg_catalog.pg_has_role(session_user,'hft_r1_p3_master_runtime','MEMBER')
  OR pg_catalog.pg_has_role(session_user,'hft_engineering','MEMBER')
  OR pg_catalog.pg_has_role(session_user,'hft_r1_p3_master_owner','MEMBER')
 THEN RAISE EXCEPTION 'P3_SIGNED_ISOLATED_RUNTIME_REQUIRED'; END IF;
 PERFORM hft.p3_master_fields_v1(p);
 digest:=hft.p3_master_digest_v1(p);
 -- Gate first; master identity second; source/actor/session third; write last.
 PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(
  'HFT:GATE:'||e||':'||s||':'||w,0));
 PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(
  'HFT:P3:MASTER:'||e||':'||(p->>'kind')||':'||(p->>'recordId'),0));
 PERFORM 1 FROM hft.warehouse wh JOIN hft.site site
  ON site.legal_entity_id=wh.legal_entity_id AND site.id=wh.site_id
 JOIN hft.legal_entity le ON le.id=wh.legal_entity_id
 WHERE wh.legal_entity_id=e AND wh.site_id=s AND wh.warehouse_id=w
 AND wh.active AND site.active AND le.active;
 IF NOT FOUND THEN RAISE EXCEPTION 'P3_MASTER_SCOPE_INACTIVE'; END IF;
 IF pg_catalog.jsonb_typeof(proof)<>'object'
 OR (SELECT count(*) FROM pg_catalog.jsonb_object_keys(proof))<>9
 OR proof->>'proofVersion'<>'HFT-R1-P3-MASTER-HMAC-V1'
 OR proof->>'payloadSha256' IS DISTINCT FROM digest
 OR (proof->>'actorSubject') !~ '^[A-Za-z0-9][A-Za-z0-9._:-]{1,127}$'
 OR (proof->>'sessionId') !~ '^[A-Za-z0-9][A-Za-z0-9._:-]{1,127}$'
 OR (proof->>'nonce') !~ '^[0-9a-f]{48}$'
 OR (proof->>'macSha256') !~ '^[0-9a-f]{64}$'
 OR (proof->>'issuedAt') !~ '^[1-9][0-9]{0,18}$'
 OR (proof->>'expiresAt') !~ '^[1-9][0-9]{0,18}$'
 OR (proof->>'keyVersion') !~ '^[1-9][0-9]{0,9}$'
 THEN RAISE EXCEPTION 'P3_INVOCATION_PROOF_INVALID'; END IF;
 FOREACH actor IN ARRAY ARRAY['actorSubject','sessionId','payloadSha256',
  'issuedAt','expiresAt','nonce','keyVersion','macSha256']
 LOOP
  IF pg_catalog.jsonb_typeof(proof->actor)<>'string'
  THEN RAISE EXCEPTION 'P3_PROOF_NONSTRING_FIELD'; END IF;
 END LOOP;
 actor:=proof->>'actorSubject';
 IF (proof->>'issuedAt')::numeric>9223372036854775807
 OR (proof->>'expiresAt')::numeric>9223372036854775807
 OR (proof->>'keyVersion')::numeric>2147483647
 THEN RAISE EXCEPTION 'P3_PROOF_NUMBER_OUT_OF_RANGE'; END IF;
 iat:=(proof->>'issuedAt')::bigint;exp:=(proof->>'expiresAt')::bigint;
 ver:=(proof->>'keyVersion')::integer;
 now_epoch:=pg_catalog.floor(extract(epoch FROM pg_catalog.clock_timestamp()))::bigint;
 IF iat>now_epoch+30 OR exp<=now_epoch OR exp<=iat OR exp-iat>60
 THEN RAISE EXCEPTION 'P3_PROOF_EXPIRED_OR_FUTURE'; END IF;
 SELECT * INTO secret FROM hft_secret.p3_master_invocation_key sk
 WHERE sk.key_version=ver;
 IF secret.key_version IS NULL OR secret.revoked_at IS NOT NULL
 OR pg_catalog.clock_timestamp()<secret.not_before OR
 pg_catalog.clock_timestamp()>=secret.not_after
 THEN RAISE EXCEPTION 'P3_SIGNING_KEY_UNAVAILABLE'; END IF;
 mac:=hft_crypto.hmac(hft.p2_length_prefixed_v1(ARRAY[
  'HFT-R1-P3-MASTER-HMAC-V1',actor,proof->>'sessionId',digest,
  proof->>'issuedAt',proof->>'expiresAt',proof->>'nonce',proof->>'keyVersion']),
  secret.key_bytes,'sha256');
 claim:=pg_catalog.decode(proof->>'macSha256','hex');
 IF pg_catalog.octet_length(mac)<>32 OR pg_catalog.octet_length(claim)<>32
 THEN RAISE EXCEPTION 'P3_MAC_LENGTH_INVALID'; END IF;
 FOR i IN 0..31 LOOP
  diff:=diff | (pg_catalog.get_byte(mac,i) # pg_catalog.get_byte(claim,i));
 END LOOP;
 IF diff<>0 THEN RAISE EXCEPTION 'P3_MAC_MISMATCH'; END IF;
 PERFORM 1 FROM hft.posting_session ps
 WHERE ps.session_id=proof->>'sessionId' AND ps.actor_subject=actor
 AND ps.revoked_at IS NULL AND ps.expires_at>pg_catalog.clock_timestamp();
 IF NOT FOUND THEN RAISE EXCEPTION 'P3_SESSION_REVOKED_OR_UNKNOWN'; END IF;
 PERFORM 1 FROM hft.p3_master_actor_grant g
 WHERE g.legal_entity_id=e AND g.site_id=s AND g.warehouse_id=w
 AND g.actor_subject=actor AND g.active AND g.may_submit AND g.may_read
 AND NOT EXISTS(SELECT 1 FROM hft.p3_master_actor_grant_revocation rev
 WHERE rev.legal_entity_id=e AND rev.site_id=s AND rev.warehouse_id=w
 AND rev.actor_subject=actor);
 IF NOT FOUND THEN RAISE EXCEPTION 'P3_MASTER_SUBMIT_NOT_AUTHORIZED'; END IF;
 -- Independent approval cannot be issued for an unverifiable maker.
 -- Reuse the P2 verified person/login registry, never a submitted human ID.
 PERFORM 1 FROM hft.approval_human_login login
 JOIN hft.approval_human human ON
  human.legal_entity_id=login.legal_entity_id AND human.person_id=login.person_id
 WHERE login.legal_entity_id=e AND login.actor_subject=actor
 AND human.revoked_at IS NULL AND human.valid_from<=pg_catalog.clock_timestamp()
 AND human.valid_until>pg_catalog.clock_timestamp()
 AND NOT EXISTS(SELECT 1 FROM hft.approval_human_revocation rev
  WHERE rev.legal_entity_id=e AND rev.person_id=human.person_id);
 IF NOT FOUND THEN RAISE EXCEPTION 'P3_VERIFIED_REGISTERED_MAKER_REQUIRED'; END IF;
 SELECT * INTO existing FROM hft.p3_master_read_v1 rec WHERE
 rec.legal_entity_id=e AND rec.kind=p->>'kind' AND rec.record_id=p->>'recordId'
 AND (rec.site_id=s OR rec.site_id='')
 AND (rec.warehouse_id=w OR rec.warehouse_id='');
 -- Identity advisory lock above serializes all entity/kind/record candidates.
 -- Reject a second undetermined request for the same source action/revision
 -- regardless of a fresh request UUID or replacement MAC. A DENIED request
 -- is no longer pending; a new governed proposal remains possible.
 PERFORM 1 FROM hft.p3_master_change_request prior
 WHERE prior.legal_entity_id=e AND prior.kind=p->>'kind'
   AND prior.record_id=p->>'recordId' AND prior.operation=p->>'operation'
   AND prior.expected_version=(p->>'expectedVersion')::bigint
   AND NOT EXISTS(SELECT 1 FROM hft.p3_master_decision recorded_decision
     WHERE recorded_decision.request_id=prior.request_id);
 IF FOUND THEN RAISE EXCEPTION 'P3_PENDING_MASTER_REQUEST_ALREADY_EXISTS'; END IF;
 IF p->>'operation'='CREATE' AND existing.record_id IS NOT NULL
 THEN RAISE EXCEPTION 'P3_MASTER_ALREADY_EXISTS'; END IF;
 IF p->>'operation'<>'CREATE' AND (
 existing.record_id IS NULL OR existing.version::text<>p->>'expectedVersion'
 OR (p->>'operation'='ACTIVATE' AND existing.active)
 OR (p->>'operation'='DEACTIVATE' AND NOT existing.active))
 THEN RAISE EXCEPTION 'P3_MASTER_REVISION_OR_STATE_CONFLICT'; END IF;
 -- No direct master-table INSERT/UPDATE: only immutable draft request + audit.
 INSERT INTO hft.p3_master_invocation_nonce(key_version,nonce,request_id,payload_sha256,
 actor_subject,session_id) VALUES(ver,proof->>'nonce',(p->>'requestId')::uuid,digest,
 actor,proof->>'sessionId');
 INSERT INTO hft.p3_master_change_request(request_id,kind,operation,legal_entity_id,
 site_id,warehouse_id,record_id,expected_version,reason,proposed_values,payload_sha256,
 requester_subject,requester_session_id)
 VALUES((p->>'requestId')::uuid,p->>'kind',p->>'operation',e,s,w,p->>'recordId',
 (p->>'expectedVersion')::bigint,p->>'reason',p->'values',digest,actor,proof->>'sessionId');
 INSERT INTO hft.p3_master_audit(request_id,event_type,evidence_sha256,actor_subject)
 VALUES((p->>'requestId')::uuid,'REQUESTED',digest,actor);
 RETURN (p->>'requestId')::uuid;
END $p3submit$;
CREATE FUNCTION hft.p3_decide_apply_employee_v1(d jsonb,proof jsonb)
 RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER
 SET search_path=pg_catalog,pg_temp AS $employee_apply$
DECLARE
 entity_id text:=d->>'legalEntityId';site_id_input text:=d->>'siteId';
 warehouse_id_input text:=d->>'warehouseId';actor text;
 proof_digest text;mac_expected bytea;mac_given bytea;difference integer:=0;
 mac_index integer;issued bigint;expires bigint;ver integer;now_epoch bigint;
 decision_key hft_secret.p3_master_decision_key%ROWTYPE;
 req hft.p3_master_change_request%ROWTYPE;
 policy hft.p3_master_action_policy%ROWTYPE;
 previous_employee hft.employee%ROWTYPE;applied_employee hft.employee%ROWTYPE;
 requester_person text;approver_person text;
 before_fact jsonb;after_fact jsonb;after_sha text;v_version bigint;
 count_revision integer;count_audit integer;
BEGIN
 IF pg_catalog.current_setting('transaction_isolation')<>'serializable'
 OR NOT pg_catalog.pg_has_role(session_user,'hft_r1_p3_master_runtime','MEMBER')
 OR pg_catalog.pg_has_role(session_user,'hft_r1_p3_master_owner','MEMBER')
 OR pg_catalog.pg_has_role(session_user,'hft_engineering','MEMBER')
 OR pg_catalog.pg_has_role(session_user,'hft_r1_governance_issuer','MEMBER')
 THEN RAISE EXCEPTION 'P3_EMPLOYEE_RESTRICTED_RUNTIME_REQUIRED'; END IF;
 PERFORM hft.p3_employee_decision_fields_v1(d);
 proof_digest:=hft.p3_employee_decision_digest_v1(d);
 -- Gate -> exact employee master identity -> pending source/policy/human ->
 -- employee row and immutable decision, revision and audit in one COMMIT.
 PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(
 'HFT:GATE:'||entity_id||':'||site_id_input||':'||warehouse_id_input,0));
 PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(
 'HFT:P3:MASTER:'||entity_id||':EMPLOYEE:'||(d->>'recordId'),0));
 PERFORM 1 FROM hft.warehouse w JOIN hft.site s
   ON s.legal_entity_id=w.legal_entity_id AND s.id=w.site_id
 JOIN hft.legal_entity le ON le.id=w.legal_entity_id
 WHERE w.legal_entity_id=entity_id AND w.site_id=site_id_input
 AND w.warehouse_id=warehouse_id_input AND w.active AND s.active AND le.active;
 IF NOT FOUND THEN RAISE EXCEPTION 'P3_DECISION_WAREHOUSE_SCOPE_INACTIVE'; END IF;
 SELECT * INTO req FROM hft.p3_master_change_request r
 WHERE r.request_id=(d->>'requestId')::uuid
 AND r.legal_entity_id=entity_id AND r.site_id=site_id_input
 AND r.warehouse_id=warehouse_id_input AND r.record_id=d->>'recordId'
 AND r.kind='EMPLOYEE';
 IF req.request_id IS NULL
 OR req.payload_sha256<>d->>'requestPayloadSha256'
 OR req.expected_version::text<>d->>'expectedVersion'
 OR EXISTS(SELECT 1 FROM hft.p3_master_decision dec WHERE dec.request_id=req.request_id)
 THEN RAISE EXCEPTION 'P3_DECISION_SOURCE_OR_REVISION_CONFLICT'; END IF;
 SELECT * INTO policy FROM hft.p3_master_action_policy pol
 WHERE pol.legal_entity_id=entity_id AND pol.site_id=site_id_input
 AND pol.warehouse_id=warehouse_id_input AND pol.kind='EMPLOYEE'
 AND pol.operation=req.operation ORDER BY pol.policy_revision DESC LIMIT 1;
 IF policy.policy_revision IS NULL OR NOT policy.allow_action
 OR NOT policy.require_independent_person
 OR policy.policy_revision::text<>d->>'policyRevision'
 OR pg_catalog.clock_timestamp()<policy.valid_from
 OR pg_catalog.clock_timestamp()>=policy.valid_until
 THEN RAISE EXCEPTION 'P3_INDEPENDENT_EMPLOYEE_POLICY_REQUIRED'; END IF;
 -- Approved action-specific policy may require a separate CHECKER. No
 -- unverified checker identity or fabricated second human is accepted.
 -- Until a trusted signed checker issuance contract is qualified, DENY.
 IF policy.require_checker THEN
  RAISE EXCEPTION 'P3_MANDATORY_INDEPENDENT_CHECKER_NOT_QUALIFIED';
 END IF;
 IF pg_catalog.jsonb_typeof(proof)<>'object'
 OR (SELECT count(*) FROM pg_catalog.jsonb_object_keys(proof))<>9
 OR proof->>'proofVersion'<>'HFT-R1-P3-EMPLOYEE-DECISION-HMAC-V1'
 OR proof->>'payloadSha256' IS DISTINCT FROM proof_digest
 OR (proof->>'actorSubject') !~ '^[A-Za-z0-9][A-Za-z0-9._:-]{1,127}$'
 OR (proof->>'sessionId') !~ '^[A-Za-z0-9][A-Za-z0-9._:-]{1,127}$'
 OR (proof->>'nonce') !~ '^[0-9a-f]{48}$'
 OR (proof->>'macSha256') !~ '^[0-9a-f]{64}$'
 OR (proof->>'issuedAt') !~ '^[1-9][0-9]{0,18}$'
 OR (proof->>'expiresAt') !~ '^[1-9][0-9]{0,18}$'
 OR (proof->>'keyVersion') !~ '^[1-9][0-9]{0,9}$'
 THEN RAISE EXCEPTION 'P3_DECISION_PROOF_FORMAT_INVALID'; END IF;
 IF (SELECT pg_catalog.count(*) FROM pg_catalog.jsonb_each(proof) kv
  WHERE pg_catalog.jsonb_typeof(kv.value)<>'string')<>0
 THEN RAISE EXCEPTION 'P3_DECISION_PROOF_NONSTRING'; END IF;
 IF (proof->>'issuedAt')::numeric>9223372036854775807
 OR (proof->>'expiresAt')::numeric>9223372036854775807
 OR (proof->>'keyVersion')::numeric>2147483647
 THEN RAISE EXCEPTION 'P3_DECISION_PROOF_NUMBER_RANGE'; END IF;
 issued:=(proof->>'issuedAt')::bigint;expires:=(proof->>'expiresAt')::bigint;
 ver:=(proof->>'keyVersion')::integer;actor:=proof->>'actorSubject';
 now_epoch:=pg_catalog.floor(extract(epoch FROM pg_catalog.clock_timestamp()))::bigint;
 IF issued>now_epoch+30 OR expires<=now_epoch OR expires<=issued OR expires-issued>60
 THEN RAISE EXCEPTION 'P3_DECISION_PROOF_EXPIRED'; END IF;
 SELECT * INTO decision_key FROM hft_secret.p3_master_decision_key k
 WHERE k.key_version=ver;
 IF decision_key.key_version IS NULL OR decision_key.revoked_at IS NOT NULL
 OR pg_catalog.clock_timestamp()<decision_key.not_before
 OR pg_catalog.clock_timestamp()>=decision_key.not_after
 THEN RAISE EXCEPTION 'P3_DECISION_SIGNING_KEY_REVOKED_OR_ABSENT'; END IF;
 mac_expected:=hft_crypto.hmac(hft.p2_length_prefixed_v1(ARRAY[
 'HFT-R1-P3-EMPLOYEE-DECISION-HMAC-V1',actor,proof->>'sessionId',proof_digest,
 proof->>'issuedAt',proof->>'expiresAt',proof->>'nonce',proof->>'keyVersion']),
 decision_key.key_bytes,'sha256');
 mac_given:=pg_catalog.decode(proof->>'macSha256','hex');
 IF pg_catalog.octet_length(mac_expected)<>32 OR pg_catalog.octet_length(mac_given)<>32
 THEN RAISE EXCEPTION 'P3_DECISION_MAC_LENGTH_INVALID'; END IF;
 FOR mac_index IN 0..31 LOOP difference:=difference |
  (pg_catalog.get_byte(mac_expected,mac_index) #
   pg_catalog.get_byte(mac_given,mac_index)); END LOOP;
 IF difference<>0 THEN RAISE EXCEPTION 'P3_DECISION_MAC_INVALID'; END IF;
 PERFORM 1 FROM hft.posting_session sess
 WHERE sess.session_id=proof->>'sessionId'
 AND sess.actor_subject=actor AND sess.revoked_at IS NULL
 AND sess.expires_at>pg_catalog.clock_timestamp();
 IF NOT FOUND THEN RAISE EXCEPTION 'P3_DECISION_SESSION_NOT_VERIFIED'; END IF;
 -- Authenticated humans, not usernames, establish maker/approver difference.
 SELECT maker.person_id INTO requester_person FROM hft.approval_human_login maker
 JOIN hft.approval_human hm ON hm.legal_entity_id=maker.legal_entity_id
 AND hm.person_id=maker.person_id
 WHERE maker.legal_entity_id=entity_id AND maker.actor_subject=req.requester_subject
 AND hm.revoked_at IS NULL AND hm.valid_from<=pg_catalog.clock_timestamp()
 AND hm.valid_until>pg_catalog.clock_timestamp()
 AND NOT EXISTS(SELECT 1 FROM hft.approval_human_revocation rev
  WHERE rev.legal_entity_id=entity_id AND rev.person_id=hm.person_id);
 SELECT reviewer.person_id INTO approver_person FROM hft.approval_human_login reviewer
 JOIN hft.approval_human ha ON ha.legal_entity_id=reviewer.legal_entity_id
 AND ha.person_id=reviewer.person_id
 JOIN hft.p3_master_approver_qualification qual
 ON qual.legal_entity_id=reviewer.legal_entity_id AND qual.person_id=reviewer.person_id
 AND qual.site_id=site_id_input AND qual.warehouse_id=warehouse_id_input
 AND qual.kind='EMPLOYEE' AND qual.operation=req.operation
 WHERE reviewer.legal_entity_id=entity_id AND reviewer.actor_subject=actor
 AND ha.revoked_at IS NULL AND ha.valid_from<=pg_catalog.clock_timestamp()
 AND ha.valid_until>pg_catalog.clock_timestamp()
 AND qual.valid_from<=pg_catalog.clock_timestamp()
 AND qual.valid_until>pg_catalog.clock_timestamp()
 AND NOT EXISTS(SELECT 1 FROM hft.approval_human_revocation rev
  WHERE rev.legal_entity_id=entity_id AND rev.person_id=ha.person_id)
 AND NOT EXISTS(SELECT 1 FROM hft.p3_master_qualification_revocation revoked
  WHERE revoked.legal_entity_id=entity_id
  AND revoked.site_id=site_id_input AND revoked.warehouse_id=warehouse_id_input
  AND revoked.kind='EMPLOYEE' AND revoked.operation=req.operation
  AND revoked.person_id=reviewer.person_id);
 IF requester_person IS NULL OR approver_person IS NULL
 OR requester_person=approver_person
 THEN RAISE EXCEPTION 'P3_ELIGIBLE_INDEPENDENT_PERSON_REQUIRED'; END IF;
 -- Role grants are separate from human qualification. The signer does not
 -- grant the approver access to other companies, sites or warehouses.
 PERFORM 1 FROM hft.p3_master_actor_grant g
 WHERE g.legal_entity_id=entity_id AND g.site_id=site_id_input
 AND g.warehouse_id=warehouse_id_input AND g.actor_subject=actor
 AND g.active AND g.may_read
 AND NOT EXISTS(SELECT 1 FROM hft.p3_master_actor_grant_revocation rev
  WHERE rev.legal_entity_id=entity_id AND rev.site_id=site_id_input
  AND rev.warehouse_id=warehouse_id_input AND rev.actor_subject=actor);
 IF NOT FOUND THEN RAISE EXCEPTION 'P3_APPROVER_SCOPE_GRANT_MISSING'; END IF;
 -- If approved, lock authoritative employee and require exact expected revision.
 IF d->>'decision'='APPROVED' THEN
  SELECT * INTO previous_employee FROM hft.employee employee_row
  WHERE employee_row.legal_entity_id=entity_id
  AND employee_row.employee_id=req.record_id FOR UPDATE;
  IF req.operation='CREATE' THEN
   IF previous_employee.employee_id IS NOT NULL OR req.expected_version<>0
   THEN RAISE EXCEPTION 'P3_EMPLOYEE_CREATE_ALREADY_EXISTS'; END IF;
   IF req.proposed_values->>'siteId'<>site_id_input
   OR pg_catalog.length(pg_catalog.btrim(req.proposed_values->>'fullName'))=0
   OR pg_catalog.length(pg_catalog.btrim(req.proposed_values->>'department'))=0
   OR pg_catalog.length(pg_catalog.btrim(req.proposed_values->>'designation'))=0
   THEN RAISE EXCEPTION 'P3_EMPLOYEE_REGISTRATION_INVALID'; END IF;
   INSERT INTO hft.employee(legal_entity_id,employee_id,site_id,
   full_name,department,designation,active,version)
   VALUES(entity_id,req.record_id,site_id_input,
   req.proposed_values->>'fullName',req.proposed_values->>'department',
   req.proposed_values->>'designation',false,1)
   RETURNING * INTO applied_employee;
   before_fact:=NULL;
  ELSE
   IF previous_employee.employee_id IS NULL
    OR previous_employee.site_id<>site_id_input
    OR previous_employee.version<>req.expected_version
   THEN RAISE EXCEPTION 'P3_EMPLOYEE_STALE_OR_CROSS_SITE_REVISION'; END IF;
   before_fact:=pg_catalog.to_jsonb(previous_employee);
   IF req.operation='EDIT' THEN
    IF req.proposed_values->>'siteId'<>site_id_input
    THEN RAISE EXCEPTION 'P3_EMPLOYEE_SITE_REHOME_DENIED'; END IF;
    UPDATE hft.employee SET
     full_name=req.proposed_values->>'fullName',
     department=req.proposed_values->>'department',
     designation=req.proposed_values->>'designation',
     version=version+1,updated_at=pg_catalog.clock_timestamp()
    WHERE legal_entity_id=entity_id AND employee_id=req.record_id
     AND version=req.expected_version
    RETURNING * INTO applied_employee;
   ELSIF req.operation='ACTIVATE' THEN
    IF previous_employee.active THEN RAISE EXCEPTION 'P3_EMPLOYEE_ALREADY_ACTIVE'; END IF;
    UPDATE hft.employee SET active=true,version=version+1,
      updated_at=pg_catalog.clock_timestamp()
    WHERE legal_entity_id=entity_id AND employee_id=req.record_id
    AND version=req.expected_version AND active=false
    RETURNING * INTO applied_employee;
   ELSIF req.operation='DEACTIVATE' THEN
    IF NOT previous_employee.active THEN RAISE EXCEPTION 'P3_EMPLOYEE_ALREADY_INACTIVE'; END IF;
    IF EXISTS(SELECT 1 FROM hft.employee_custody custody
      WHERE custody.legal_entity_id=entity_id AND custody.employee_id=req.record_id
      AND custody.issued_micro>custody.returned_micro)
    THEN RAISE EXCEPTION 'P3_OPEN_CUSTODY_DEACTIVATION_BLOCKED'; END IF;
    UPDATE hft.employee SET active=false,version=version+1,
      updated_at=pg_catalog.clock_timestamp()
    WHERE legal_entity_id=entity_id AND employee_id=req.record_id
    AND version=req.expected_version AND active=true
    RETURNING * INTO applied_employee;
   ELSE RAISE EXCEPTION 'P3_EMPLOYEE_UNSUPPORTED_OPERATION'; END IF;
  END IF;
  IF applied_employee.employee_id IS NULL
  THEN RAISE EXCEPTION 'P3_EMPLOYEE_ATOMIC_APPLY_FAILED'; END IF;
 END IF;
 -- The signed decision and proof nonce are append-only and irrevocable.
 INSERT INTO hft.p3_master_decision_nonce(key_version,nonce,request_id,
  payload_sha256,actor_subject,session_id,proof_mac_sha256)
 VALUES(ver,proof->>'nonce',req.request_id,proof_digest,actor,
  proof->>'sessionId',pg_catalog.encode(hft_crypto.digest(mac_given,'sha256'),'hex'));
 INSERT INTO hft.p3_master_decision(request_id,decision,approver_subject,
  approver_session_id,approver_person_id,policy_revision,
  request_payload_sha256,signed_decision_sha256,signed_proof_mac_sha256,
  evidence_sha256,reason)
 VALUES(req.request_id,d->>'decision',actor,proof->>'sessionId',
 approver_person,policy.policy_revision,req.payload_sha256,proof_digest,
 pg_catalog.encode(hft_crypto.digest(mac_given,'sha256'),'hex'),
 d->>'evidenceSha256',d->>'reason');
 INSERT INTO hft.p3_master_audit(request_id,event_type,evidence_sha256,actor_subject)
 VALUES(req.request_id,CASE WHEN d->>'decision'='APPROVED' THEN 'APPROVED' ELSE 'DENIED' END,
  proof_digest,actor);
 IF d->>'decision'='DENIED' THEN
  RETURN pg_catalog.jsonb_build_object('state','DENIED','requestId',req.request_id::text,
   'recordId',req.record_id,'version',NULL,'active',NULL);
 END IF;
 after_fact:=pg_catalog.jsonb_build_object(
  'legalEntityId',applied_employee.legal_entity_id,
  'employeeId',applied_employee.employee_id,'siteId',applied_employee.site_id,
  'fullName',applied_employee.full_name,'department',applied_employee.department,
  'designation',applied_employee.designation,'active',applied_employee.active,
  'version',applied_employee.version::text);
 after_sha:=pg_catalog.encode(hft_crypto.digest(
  pg_catalog.convert_to(after_fact::text,'UTF8'),'sha256'),'hex');
 INSERT INTO hft.employee_revision(legal_entity_id,employee_id,version,snapshot,actor_subject)
 VALUES(entity_id,req.record_id,applied_employee.version,after_fact,actor);
 INSERT INTO hft.p3_master_revision(legal_entity_id,kind,record_id,version,
  request_id,before_snapshot,after_snapshot,actor_subject)
 VALUES(entity_id,'EMPLOYEE',req.record_id,applied_employee.version,
  req.request_id,before_fact,after_fact,actor);
 INSERT INTO hft.p3_master_audit(request_id,event_type,evidence_sha256,actor_subject)
 VALUES(req.request_id,'APPLIED',after_sha,actor);
 SELECT pg_catalog.count(*) INTO count_revision FROM hft.p3_master_revision mr
 WHERE mr.request_id=req.request_id AND mr.version=applied_employee.version;
 SELECT pg_catalog.count(*) INTO count_audit FROM hft.p3_master_audit ma
 WHERE ma.request_id=req.request_id AND ma.event_type='APPLIED'
 AND ma.evidence_sha256=after_sha;
 IF count_revision<>1 OR count_audit<>1
 OR NOT EXISTS(SELECT 1 FROM hft.employee_revision er
 WHERE er.legal_entity_id=entity_id AND er.employee_id=req.record_id
 AND er.version=applied_employee.version AND er.snapshot=after_fact)
 THEN RAISE EXCEPTION 'P3_EMPLOYEE_REVISION_OR_AUDIT_INCOMPLETE'; END IF;
 RETURN pg_catalog.jsonb_build_object('state','APPLIED',
  'requestId',req.request_id::text,'recordId',req.record_id,
  'version',applied_employee.version::text,'active',applied_employee.active);
END $employee_apply$;
REVOKE ALL ON FUNCTION hft.p3_submit_master_change_v1(jsonb,jsonb),hft.p3_read_masters_v1(jsonb,jsonb),hft.p3_decide_apply_employee_v1(jsonb,jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION hft.p3_submit_master_change_v1(jsonb,jsonb),hft.p3_read_masters_v1(jsonb,jsonb),hft.p3_decide_apply_employee_v1(jsonb,jsonb) TO hft_r1_p3_employee_bridge_owner;
RESET ROLE;
SET LOCAL ROLE hft_engineering;
REVOKE CREATE ON SCHEMA hft FROM hft_r1_p3_master_owner;
RESET ROLE;
SET LOCAL ROLE hft_r1_roles_owner;
GRANT USAGE ON SCHEMA hft_app_roles TO hft_r1_p3_employee_bridge_owner;
GRANT SELECT ON hft_app_roles.identity_binding TO hft_r1_p3_employee_bridge_owner;
GRANT INSERT(subject,legal_entity_id,employee_id,person_id,active) ON hft_app_roles.identity_binding TO hft_r1_p3_employee_bridge_owner;
RESET ROLE;
SET LOCAL ROLE hft_r1_employee_login_owner;
GRANT USAGE ON SCHEMA hft_employee_login TO hft_r1_p3_employee_bridge_owner;
GRANT EXECUTE ON FUNCTION hft_employee_login.employee_login_context_v1(text,text,text,text,bigint,bigint) TO hft_r1_p3_employee_bridge_owner;
RESET ROLE;
SET LOCAL ROLE hft_r1_p3_employee_bridge_owner;
CREATE SCHEMA hft_p3_employee AUTHORIZATION hft_r1_p3_employee_bridge_owner;
REVOKE ALL ON SCHEMA hft_p3_employee FROM PUBLIC;
CREATE TABLE hft_p3_employee.binding_event(
 request_id uuid PRIMARY KEY,legal_entity_id text NOT NULL,employee_id text NOT NULL,employee_version bigint NOT NULL,
 person_id text NOT NULL,subject text NOT NULL,actor_subject text NOT NULL,actor_person_id text NOT NULL,
 source_evidence_sha256 text NOT NULL CHECK(source_evidence_sha256~'^[0-9a-f]{64}$'),
 request_sha256 text NOT NULL CHECK(request_sha256~'^[0-9a-f]{64}$'),reason text NOT NULL,recorded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 UNIQUE(legal_entity_id,employee_id));
REVOKE ALL ON hft_p3_employee.binding_event FROM PUBLIC;
CREATE FUNCTION hft_p3_employee.deny_binding_event_change_v1() RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $audit$
BEGIN RAISE EXCEPTION 'HF111_BINDING_AUDIT_IMMUTABLE'; END $audit$;
REVOKE ALL ON FUNCTION hft_p3_employee.deny_binding_event_change_v1() FROM PUBLIC;
CREATE TRIGGER immutable_binding_event BEFORE UPDATE OR DELETE OR TRUNCATE ON hft_p3_employee.binding_event FOR EACH STATEMENT EXECUTE FUNCTION hft_p3_employee.deny_binding_event_change_v1();
ALTER TABLE hft_p3_employee.binding_event ENABLE ALWAYS TRIGGER immutable_binding_event;
CREATE FUNCTION hft_p3_employee.execute_v1(mode text,p jsonb,proof jsonb,a jsonb,mac text) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER VOLATILE SET search_path=pg_catalog,pg_temp AS $bridge$
DECLARE
 action text:=CASE WHEN mode='OPEN_READ' THEN 'READ' ELSE mode END;
 e text:=a->>'legalEntityId';s text:=a->>'siteId';w text:=p->>'warehouseId';
 actor text:=a->>'subject';employee text:=a->>'employeeId';person text:=a->>'personId';
 sk bytea;expected bytea;given bytea;digest text;protocol text;field text;
 issued bigint;expires bigint;session_exp bigint;now_epoch bigint;keyver integer;i integer;diff integer:=0;
 ctx jsonb;required_perm text;session_key text;target hft.employee%ROWTYPE;mapping record;n integer;
BEGIN
 IF session_user<>'hft_r1_p3_employee_np_login' OR NOT pg_has_role(session_user,'hft_r1_p3_master_runtime','MEMBER')
 OR pg_has_role(session_user,'hft_r1_p3_master_runtime','SET') OR pg_has_role(session_user,'hft_r1_p3_master_runtime','USAGE')
 OR mode NOT IN('READ','OPEN_READ','SUBMIT','DECIDE','BIND')
 OR (mode='READ' AND (current_setting('transaction_read_only')<>'on' OR current_setting('transaction_isolation')<>'repeatable read'))
 OR (mode<>'READ' AND (current_setting('transaction_read_only')<>'off' OR current_setting('transaction_isolation')<>'serializable'))
 OR NOT EXISTS(SELECT 1 FROM pg_locks WHERE locktype='advisory' AND pid=pg_backend_pid() AND database=(SELECT oid FROM pg_database WHERE datname=current_database())
  AND classid=1212568624::oid AND objid=77::oid AND objsubid=2 AND granted AND (CASE WHEN execute_v1.mode='READ' THEN pg_locks.mode IN('ShareLock','ExclusiveLock') ELSE pg_locks.mode='ExclusiveLock' END))
 THEN RAISE EXCEPTION 'HF111_RUNTIME_FENCE_DENIED' USING ERRCODE='42501'; END IF;
 IF jsonb_typeof(a) IS DISTINCT FROM 'object' OR (SELECT count(*) FROM jsonb_object_keys(a))<>9
 OR jsonb_typeof(proof) IS DISTINCT FROM 'object' OR (SELECT count(*) FROM jsonb_object_keys(proof))<>9
 OR jsonb_typeof(p) IS DISTINCT FROM 'object' OR mac IS NULL OR mac!~'^[0-9a-f]{64}$'
 THEN RAISE EXCEPTION 'HF111_ENVELOPE_DENIED'; END IF;
 FOREACH field IN ARRAY ARRAY['legalEntityId','siteId','employeeId','subject','personId','loginVersion','employeeVersion','sessionId','expiresAt'] LOOP
  IF jsonb_typeof(a->field) IS DISTINCT FROM 'string' THEN RAISE EXCEPTION 'HF111_ENVELOPE_DENIED'; END IF;
 END LOOP;
 FOREACH field IN ARRAY ARRAY['proofVersion','actorSubject','sessionId','payloadSha256','issuedAt','expiresAt','nonce','keyVersion','macSha256'] LOOP
  IF jsonb_typeof(proof->field) IS DISTINCT FROM 'string' THEN RAISE EXCEPTION 'HF111_ENVELOPE_DENIED'; END IF;
 END LOOP;
 FOREACH field IN ARRAY ARRAY['legalEntityId','siteId','employeeId','subject','personId'] LOOP
  IF a->>field!~'^[A-Za-z0-9][A-Za-z0-9._:-]{1,127}$' THEN RAISE EXCEPTION 'HF111_ENVELOPE_DENIED'; END IF;
 END LOOP;
 IF e IS DISTINCT FROM p->>'legalEntityId' OR s IS DISTINCT FROM p->>'siteId' OR w IS NULL
 OR a->>'loginVersion'!~'^[1-9][0-9]{0,15}$' OR a->>'employeeVersion'!~'^[1-9][0-9]{0,15}$'
 OR a->>'sessionId'!~'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'
 OR a->>'expiresAt'!~'^[1-9][0-9]{0,11}$' OR proof->>'issuedAt'!~'^[1-9][0-9]{0,11}$' OR proof->>'expiresAt'!~'^[1-9][0-9]{0,11}$'
 OR proof->>'keyVersion'!~'^[1-9][0-9]{0,8}$' OR proof->>'nonce'!~'^[0-9a-f]{48}$'
 OR proof->>'macSha256'!~'^[0-9a-f]{64}$' OR proof->>'payloadSha256'!~'^[0-9a-f]{64}$'
 OR proof->>'actorSubject' IS DISTINCT FROM actor OR proof->>'sessionId' IS DISTINCT FROM 'HF111-P3-'||(a->>'sessionId')
 OR (action<>'READ' AND p->>'recordId'=employee)
 THEN RAISE EXCEPTION 'HF111_SCOPE_OR_SELF_CHANGE_DENIED' USING ERRCODE='42501'; END IF;
 IF action='SUBMIT' THEN
  IF p->>'kind'<>'EMPLOYEE' OR p->>'operation' NOT IN('CREATE','EDIT','ACTIVATE') THEN RAISE EXCEPTION 'HF111_EMPLOYEE_ACTION_DENIED'; END IF;
  digest:=hft.p3_master_digest_v1(p);protocol:='HFT-R1-P3-MASTER-HMAC-V1';
  required_perm:=CASE WHEN p->>'operation'='CREATE' THEN 'module.EMPLOYEES.create' ELSE 'module.EMPLOYEES.update' END;
 ELSIF action='DECIDE' THEN
  digest:=hft.p3_employee_decision_digest_v1(p);protocol:='HFT-R1-P3-EMPLOYEE-DECISION-HMAC-V1';required_perm:='module.EMPLOYEES.update';
 ELSIF action='READ' THEN
  IF p->>'kind'<>'EMPLOYEE' OR p->>'intent' NOT IN('LIST','GET','REQUESTS','REVIEW_QUEUE') THEN RAISE EXCEPTION 'HF111_EMPLOYEE_ACTION_DENIED'; END IF;
  digest:=hft.p3_master_read_digest_v1(p);protocol:='HFT-R1-P3-MASTER-READ-HMAC-V1';required_perm:='module.EMPLOYEES.read';
 ELSE
  IF (SELECT count(*) FROM jsonb_object_keys(p))<>8 THEN RAISE EXCEPTION 'HF111_INPUT_DENIED'; END IF;
  FOREACH field IN ARRAY ARRAY['requestId','kind','legalEntityId','siteId','warehouseId','recordId','expectedVersion','reason'] LOOP
   IF jsonb_typeof(p->field) IS DISTINCT FROM 'string' THEN RAISE EXCEPTION 'HF111_INPUT_DENIED'; END IF;
  END LOOP;
  IF p->>'kind'<>'EMPLOYEE' OR p->>'requestId'!~'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'
  OR p->>'recordId'!~'^[A-Z0-9][A-Z0-9._-]{1,63}$' OR p->>'expectedVersion'!~'^[1-9][0-9]{0,14}$'
  OR length(p->>'reason') NOT BETWEEN 8 AND 300 OR p->>'reason'<>btrim(p->>'reason') OR p->>'reason'~'[[:cntrl:]]'
  THEN RAISE EXCEPTION 'HF111_INPUT_DENIED'; END IF;
  digest:=encode(hft_crypto.digest(hft.p2_length_prefixed_v1(ARRAY['HFT-R1-P3-EMPLOYEE-BIND-V1',p->>'requestId',p->>'kind',e,s,w,p->>'recordId',p->>'expectedVersion',p->>'reason']),'sha256'),'hex');
  protocol:='HFT-R1-P3-EMPLOYEE-BIND-HMAC-V1';required_perm:='module.EMPLOYEES.update';
 END IF;
 IF proof->>'proofVersion' IS DISTINCT FROM protocol OR proof->>'payloadSha256' IS DISTINCT FROM digest THEN RAISE EXCEPTION 'HF111_PROOF_BINDING_DENIED'; END IF;
 now_epoch:=floor(extract(epoch FROM clock_timestamp()))::bigint;
 issued:=(proof->>'issuedAt')::bigint;expires:=(proof->>'expiresAt')::bigint;session_exp:=(a->>'expiresAt')::bigint;keyver:=(proof->>'keyVersion')::integer;
 IF issued>now_epoch+30 OR expires<=now_epoch OR expires<=issued OR expires-issued>35 OR expires>session_exp OR session_exp>now_epoch+630
 THEN RAISE EXCEPTION 'HF111_PROOF_EXPIRED'; END IF;
 IF action='DECIDE' THEN
  SELECT key_bytes INTO sk FROM hft_secret.p3_master_decision_key k WHERE k.key_version=keyver AND k.revoked_at IS NULL AND clock_timestamp()>=k.not_before AND clock_timestamp()<k.not_after;
 ELSE
  SELECT key_bytes INTO sk FROM hft_secret.p3_master_invocation_key k WHERE k.key_version=keyver AND k.revoked_at IS NULL AND clock_timestamp()>=k.not_before AND clock_timestamp()<k.not_after;
 END IF;
 IF sk IS NULL THEN RAISE EXCEPTION 'HF111_SIGNER_DENIED'; END IF;
 expected:=hft_crypto.hmac(hft.p2_length_prefixed_v1(ARRAY[protocol,actor,proof->>'sessionId',digest,proof->>'issuedAt',proof->>'expiresAt',proof->>'nonce',proof->>'keyVersion']),sk,'sha256');
 given:=decode(proof->>'macSha256','hex');
 FOR i IN 0..31 LOOP diff:=diff|(get_byte(expected,i)#get_byte(given,i)); END LOOP;
 expected:=hft_crypto.hmac(hft.p2_length_prefixed_v1(ARRAY['HFT-R1-HF111-EMPLOYEE-P3-SESSION-V1',action,e,s,employee,actor,person,a->>'loginVersion',a->>'employeeVersion',a->>'sessionId',a->>'expiresAt',
 protocol,actor,proof->>'sessionId',digest,proof->>'issuedAt',proof->>'expiresAt',proof->>'nonce',proof->>'keyVersion',proof->>'macSha256']),sk,'sha256');
 given:=decode(mac,'hex');
 FOR i IN 0..31 LOOP diff:=diff|(get_byte(expected,i)#get_byte(given,i)); END LOOP;
 IF diff<>0 THEN RAISE EXCEPTION 'HF111_SESSION_MAC_DENIED' USING ERRCODE='42501'; END IF;
 ctx:=hft_employee_login.employee_login_context_v1(e,employee,actor,person,(a->>'loginVersion')::bigint,(a->>'employeeVersion')::bigint);
 IF ctx->>'siteId' IS DISTINCT FROM s OR NOT EXISTS(
  SELECT 1 FROM jsonb_array_elements(ctx->'assignments') AS ass CROSS JOIN LATERAL jsonb_array_elements(ass->'periods') AS period
  WHERE ass->>'employeeId'=employee AND ass->'scope'->>'legalEntityId'=e AND ass->'scope'->>'siteId'=s AND ass->'scope'->>'warehouseId'=w
  AND (period->>'from')::timestamptz<=clock_timestamp() AND (period->>'to' IS NULL OR (period->>'to')::timestamptz>clock_timestamp())
  AND (period->'roles' @> '["OWNER_ADMIN"]'::jsonb OR (action<>'BIND' AND period->'modulePermissions' @> jsonb_build_array(required_perm) AND period->'modulePermissions' @> '["module.EMPLOYEES.read"]'::jsonb)))
 THEN RAISE EXCEPTION 'HF111_CURRENT_ROLE_SCOPE_DENIED' USING ERRCODE='42501'; END IF;
 IF NOT EXISTS(SELECT 1 FROM hft.approval_human_login l JOIN hft.approval_human h USING(legal_entity_id,person_id)
  JOIN hft.employee_person_link link USING(legal_entity_id,person_id)
  WHERE l.legal_entity_id=e AND l.actor_subject=actor AND l.person_id=person AND link.employee_id=employee
  AND h.revoked_at IS NULL AND clock_timestamp()>=h.valid_from AND clock_timestamp()<h.valid_until AND clock_timestamp()>=link.valid_from AND clock_timestamp()<link.valid_until
  AND NOT EXISTS(SELECT 1 FROM hft.approval_human_revocation rev WHERE rev.legal_entity_id=e AND rev.person_id=person)
  AND NOT EXISTS(SELECT 1 FROM hft.employee_person_link_revocation rev WHERE rev.legal_entity_id=e AND rev.employee_id=employee))
 THEN RAISE EXCEPTION 'HF111_CANONICAL_PERSON_NOT_ADMITTED' USING ERRCODE='42501'; END IF;
 IF NOT EXISTS(SELECT 1 FROM hft.p3_master_actor_grant g WHERE g.legal_entity_id=e AND g.site_id=s AND g.warehouse_id=w AND g.actor_subject=actor AND g.active AND g.may_read
  AND (action NOT IN('SUBMIT','BIND') OR g.may_submit)
  AND NOT EXISTS(SELECT 1 FROM hft.p3_master_actor_grant_revocation rev WHERE rev.legal_entity_id=e AND rev.site_id=s AND rev.warehouse_id=w AND rev.actor_subject=actor))
 THEN RAISE EXCEPTION 'HF111_P3_SCOPE_DENIED' USING ERRCODE='42501'; END IF;
 session_key:=proof->>'sessionId';
 IF mode<>'READ' THEN
  INSERT INTO hft.posting_session(session_id,actor_subject,expires_at) VALUES(session_key,actor,to_timestamp(session_exp)) ON CONFLICT(session_id) DO NOTHING;
 END IF;
 IF NOT EXISTS(SELECT 1 FROM hft.posting_session ps WHERE ps.session_id=session_key AND ps.actor_subject=actor AND ps.expires_at=to_timestamp(session_exp) AND ps.revoked_at IS NULL AND ps.expires_at>clock_timestamp())
 THEN RAISE EXCEPTION 'HF111_SESSION_REVOKED_OR_CONFLICT' USING ERRCODE='42501'; END IF;
 IF mode='OPEN_READ' THEN RETURN jsonb_build_object('state','SESSION_ADMITTED'); END IF;
 IF action='READ' THEN RETURN hft.p3_read_masters_v1(p,proof); END IF;
 IF action='SUBMIT' THEN RETURN jsonb_build_object('state','PENDING_APPROVAL','requestId',hft.p3_submit_master_change_v1(p,proof)::text); END IF;
 IF action='DECIDE' THEN RETURN hft.p3_decide_apply_employee_v1(p,proof); END IF;
 -- Bind only already independently enrolled person evidence to an active,
 -- exact-revision employee. No subject/person/email/roles supplied by caller.
 SELECT * INTO target FROM hft.employee t WHERE t.legal_entity_id=e AND t.site_id=s AND t.employee_id=p->>'recordId' AND t.active AND t.version::text=p->>'expectedVersion';
 IF target.employee_id IS NULL OR NOT EXISTS(SELECT 1 FROM hft.employee_revision rev WHERE rev.legal_entity_id=e AND rev.employee_id=target.employee_id AND rev.version=target.version)
 THEN RAISE EXCEPTION 'HF111_TARGET_REVISION_DENIED'; END IF;
 SELECT count(*) INTO n FROM hft.employee_person_link link JOIN hft.approval_human h USING(legal_entity_id,person_id) JOIN hft.approval_human_login l USING(legal_entity_id,person_id)
 WHERE link.legal_entity_id=e AND link.employee_id=target.employee_id AND clock_timestamp()>=link.valid_from AND clock_timestamp()<link.valid_until
 AND h.revoked_at IS NULL AND clock_timestamp()>=h.valid_from AND clock_timestamp()<h.valid_until
 AND NOT EXISTS(SELECT 1 FROM hft.employee_person_link_revocation rev WHERE rev.legal_entity_id=e AND rev.employee_id=target.employee_id)
 AND NOT EXISTS(SELECT 1 FROM hft.approval_human_revocation rev WHERE rev.legal_entity_id=e AND rev.person_id=link.person_id);
 IF n<>1 THEN RAISE EXCEPTION 'HF111_TARGET_PERSON_EVIDENCE_REQUIRED'; END IF;
 SELECT link.person_id,l.actor_subject,link.identity_evidence_sha256 INTO STRICT mapping FROM hft.employee_person_link link JOIN hft.approval_human_login l USING(legal_entity_id,person_id)
 WHERE link.legal_entity_id=e AND link.employee_id=target.employee_id;
 IF mapping.person_id=person OR mapping.actor_subject=actor OR mapping.identity_evidence_sha256=repeat('0',64)
 OR EXISTS(SELECT 1 FROM hft_app_roles.identity_binding b WHERE b.person_id=mapping.person_id OR (b.legal_entity_id=e AND (b.employee_id=target.employee_id OR b.subject=mapping.actor_subject)))
 THEN RAISE EXCEPTION 'HF111_DUPLICATE_OR_SELF_BINDING_DENIED'; END IF;
 INSERT INTO hft_app_roles.identity_binding(subject,legal_entity_id,employee_id,person_id,active) VALUES(mapping.actor_subject,e,target.employee_id,mapping.person_id,true);
 INSERT INTO hft_p3_employee.binding_event(request_id,legal_entity_id,employee_id,employee_version,person_id,subject,actor_subject,actor_person_id,source_evidence_sha256,request_sha256,reason)
 VALUES((p->>'requestId')::uuid,e,target.employee_id,target.version,mapping.person_id,mapping.actor_subject,actor,person,mapping.identity_evidence_sha256,digest,p->>'reason');
 RETURN jsonb_build_object('state','BINDING_VERIFIED','employeeId',target.employee_id,'version',target.version::text,'emailRegistrationRequired',true,'rolesGranted',false);
END $bridge$;
REVOKE ALL ON FUNCTION hft_p3_employee.execute_v1(text,jsonb,jsonb,jsonb,text) FROM PUBLIC;
GRANT USAGE ON SCHEMA hft_p3_employee TO hft_r1_p3_employee_np_login;
GRANT EXECUTE ON FUNCTION hft_p3_employee.execute_v1(text,jsonb,jsonb,jsonb,text) TO hft_r1_p3_employee_np_login;
RESET ROLE;
SET LOCAL ROLE hft_engineering;
ALTER TABLE hft.p3_master_approver_qualification
 DROP CONSTRAINT p3_master_approver_qualification_kind_check;
ALTER TABLE hft.p3_master_approver_qualification
 ADD CONSTRAINT p3_master_approver_qualification_kind_check
 CHECK(kind IN('EMPLOYEE','ITEM','SUPPLIER','WAREHOUSE','LOCATION'));
CREATE FUNCTION hft.p3_nonemployee_decision_fields_v1(d jsonb)
RETURNS text[] LANGUAGE plpgsql IMMUTABLE SET search_path=pg_catalog,pg_temp
AS $nonemployee_fields$
DECLARE keys text[]:=ARRAY['decisionVersion','kind','requestId',
 'requestPayloadSha256','recordId','expectedVersion','policyRevision',
 'decision','evidenceSha256','reason','legalEntityId','siteId','warehouseId'];
 k text;
BEGIN
 IF pg_catalog.jsonb_typeof(d)<>'object' OR
    (SELECT count(*) FROM pg_catalog.jsonb_object_keys(d))<>13
 THEN RAISE EXCEPTION 'P3_R77_NONEMPLOYEE_EXACT_DECISION_FIELDS'; END IF;
 FOREACH k IN ARRAY keys LOOP
  IF NOT(d?k) OR pg_catalog.jsonb_typeof(d->k)<>'string'
  THEN RAISE EXCEPTION 'P3_R77_NONEMPLOYEE_DECISION_FIELD_INVALID:%',k; END IF;
 END LOOP;
 IF d->>'decisionVersion'<>'HFT-R1-P3-NONEMPLOYEE-DECISION-V1'
 OR d->>'kind' NOT IN('ITEM','SUPPLIER','WAREHOUSE','LOCATION')
 OR d->>'decision' NOT IN('APPROVED','DENIED')
 OR d->>'requestId' !~ '^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'
 OR d->>'requestPayloadSha256' !~ '^[0-9a-f]{64}$'
 OR d->>'evidenceSha256' !~ '^[0-9a-f]{64}$'
 OR d->>'expectedVersion' !~ '^(0|[1-9][0-9]{0,17})$'
 OR d->>'policyRevision' !~ '^[1-9][0-9]{0,17}$'
 OR pg_catalog.length(d->>'reason') NOT BETWEEN 8 AND 300
 OR pg_catalog.btrim(d->>'reason')<>d->>'reason'
 THEN RAISE EXCEPTION 'P3_R77_NONEMPLOYEE_DECISION_INVALID'; END IF;
 FOREACH k IN ARRAY ARRAY['recordId','legalEntityId','siteId','warehouseId'] LOOP
  IF d->>k !~ '^[A-Z0-9][A-Z0-9._-]{1,63}$'
  THEN RAISE EXCEPTION 'P3_R77_NONEMPLOYEE_SCOPE_ID_INVALID:%',k; END IF;
 END LOOP;
 RETURN ARRAY(SELECT d->>v.field FROM
   pg_catalog.unnest(keys) WITH ORDINALITY v(field,ord) ORDER BY v.ord);
END $nonemployee_fields$;
CREATE FUNCTION hft.p3_nonemployee_decision_digest_v1(d jsonb)
RETURNS text LANGUAGE sql STABLE SET search_path=pg_catalog,pg_temp
AS $nonemployee_sha$
 SELECT pg_catalog.encode(hft_crypto.digest(
   hft.p2_length_prefixed_v1(hft.p3_nonemployee_decision_fields_v1(d)),
   'sha256'),'hex')
$nonemployee_sha$;
REVOKE ALL ON FUNCTION hft.p3_nonemployee_decision_fields_v1(jsonb),hft.p3_nonemployee_decision_digest_v1(jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION hft.p3_nonemployee_decision_fields_v1(jsonb),hft.p3_nonemployee_decision_digest_v1(jsonb) TO hft_r1_p3_master_owner;
GRANT SELECT,INSERT ON hft.supplier,hft.item TO hft_r1_p3_master_owner;
GRANT UPDATE(legal_name,active,version) ON hft.supplier TO hft_r1_p3_master_owner;
GRANT UPDATE(uom,control_type,description,active,version) ON hft.item TO hft_r1_p3_master_owner;
GRANT SELECT ON hft.stock_command,hft.stock_account,hft.serial_registry,hft.grn_line,hft.item_version_photo_coverage_v1 TO hft_r1_p3_master_owner;
GRANT SELECT ON hft.item,hft.p3_master_change_request TO hft_r1_p3_employee_bridge_owner;
GRANT EXECUTE ON FUNCTION hft.p3_nonemployee_decision_fields_v1(jsonb),hft.p3_nonemployee_decision_digest_v1(jsonb) TO hft_r1_p3_employee_bridge_owner;
GRANT CREATE ON SCHEMA hft TO hft_r1_p3_master_owner;
RESET ROLE;
SET LOCAL ROLE hft_r1_p3_master_owner;
CREATE FUNCTION hft.p3_decide_apply_nonemployee_v1(d jsonb,proof jsonb)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER
SET search_path=pg_catalog,pg_temp AS $nonemployee_apply$
DECLARE
 e text:=d->>'legalEntityId'; s text:=d->>'siteId';
 w text:=d->>'warehouseId'; actor text;
 req hft.p3_master_change_request%ROWTYPE;
 policy hft.p3_master_action_policy%ROWTYPE;
 k hft_secret.p3_master_decision_key%ROWTYPE;
 prior jsonb;after_value jsonb; applied_version bigint;
 prior_version bigint; prior_active boolean;
 maker_person text;reviewer_person text;updated_count integer;
 digest text;mac_expected bytea;mac_given bytea;diff integer:=0;
 i integer;v integer;issued bigint;expires bigint;now_epoch bigint;
 result_id text; parent text;
BEGIN
 IF pg_catalog.current_setting('transaction_isolation')<>'serializable'
 OR NOT pg_catalog.pg_has_role(session_user,'hft_r1_p3_master_runtime','MEMBER')
 OR pg_catalog.pg_has_role(session_user,'hft_r1_p3_master_owner','MEMBER')
 OR pg_catalog.pg_has_role(session_user,'hft_engineering','MEMBER')
 OR pg_catalog.pg_has_role(session_user,'hft_r1_posting_owner','MEMBER')
 OR pg_catalog.pg_has_role(session_user,'hft_r1_governance_issuer','MEMBER')
 THEN RAISE EXCEPTION 'P3_R77_RESTRICTED_RUNTIME_REQUIRED'; END IF;
 PERFORM hft.p3_nonemployee_decision_fields_v1(d);
 digest:=hft.p3_nonemployee_decision_digest_v1(d);
 PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(
  'HFT:GATE:'||e||':'||s||':'||w,0));
 PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(
  'HFT:P3:MASTER:'||e||':'||(d->>'kind')||':'||(d->>'recordId'),0));
 SELECT * INTO req FROM hft.p3_master_change_request r
 WHERE r.request_id=(d->>'requestId')::uuid AND r.legal_entity_id=e
 AND r.site_id=s AND r.warehouse_id=w AND r.kind=d->>'kind'
 AND r.record_id=d->>'recordId'
 AND r.expected_version=(d->>'expectedVersion')::bigint
 AND r.payload_sha256=d->>'requestPayloadSha256' FOR UPDATE;
 IF req.request_id IS NULL OR
 EXISTS(SELECT 1 FROM hft.p3_master_decision dec WHERE dec.request_id=req.request_id)
 OR EXISTS(SELECT 1 FROM hft.p3_master_revision rev WHERE rev.request_id=req.request_id)
 THEN RAISE EXCEPTION 'P3_R77_SOURCE_ALREADY_DECIDED_OR_UNVERIFIED'; END IF;
 SELECT * INTO policy FROM hft.p3_master_action_policy pol
 WHERE pol.legal_entity_id=e AND pol.site_id=s AND pol.warehouse_id=w
 AND pol.kind=req.kind AND pol.operation=req.operation
 ORDER BY pol.policy_revision DESC LIMIT 1 FOR SHARE;
 IF policy.policy_revision IS NULL OR NOT policy.allow_action
 OR NOT policy.require_independent_person OR policy.require_checker
 OR policy.policy_revision::text<>d->>'policyRevision'
 OR pg_catalog.clock_timestamp()<policy.valid_from
 OR pg_catalog.clock_timestamp()>=policy.valid_until
 THEN RAISE EXCEPTION 'P3_R77_INDEPENDENT_POLICY_REQUIRED'; END IF;
 -- A checker-required policy remains DENIED until a separately qualified
 -- signed checker attestation and immutable chain exist. Never waive it.
 PERFORM 1 FROM hft.warehouse anchor
 JOIN hft.site site ON site.legal_entity_id=anchor.legal_entity_id
  AND site.id=anchor.site_id
 JOIN hft.legal_entity legal ON legal.id=anchor.legal_entity_id
 WHERE anchor.legal_entity_id=e AND anchor.site_id=s AND anchor.warehouse_id=w
 AND anchor.active AND site.active AND legal.active FOR SHARE OF anchor,site,legal;
 IF NOT FOUND THEN RAISE EXCEPTION 'P3_R77_ACTIVE_ANCHOR_REQUIRED'; END IF;
 IF pg_catalog.jsonb_typeof(proof)<>'object' OR
  (SELECT count(*) FROM pg_catalog.jsonb_object_keys(proof))<>9
 OR proof->>'proofVersion'<>'HFT-R1-P3-NONEMPLOYEE-DECISION-HMAC-V1'
 OR proof->>'actorSubject' !~ '^[A-Za-z0-9][A-Za-z0-9._:-]{1,127}$'
 OR proof->>'sessionId' !~ '^[A-Za-z0-9][A-Za-z0-9._:-]{1,127}$'
 OR proof->>'nonce' !~ '^[0-9a-f]{48}$'
 OR proof->>'macSha256' !~ '^[0-9a-f]{64}$'
 OR proof->>'payloadSha256' IS DISTINCT FROM digest
 OR proof->>'issuedAt' !~ '^[1-9][0-9]{0,18}$'
 OR proof->>'expiresAt' !~ '^[1-9][0-9]{0,18}$'
 OR proof->>'keyVersion' !~ '^[1-9][0-9]{0,8}$'
 THEN RAISE EXCEPTION 'P3_R77_SIGNED_PROOF_FORMAT_INVALID'; END IF;
 actor:=proof->>'actorSubject';
 issued:=(proof->>'issuedAt')::bigint;expires:=(proof->>'expiresAt')::bigint;
 v:=(proof->>'keyVersion')::integer;
 now_epoch:=pg_catalog.floor(extract(epoch FROM pg_catalog.clock_timestamp()))::bigint;
 IF issued>now_epoch+30 OR expires<=now_epoch OR expires<=issued OR
 expires-issued>40 THEN RAISE EXCEPTION 'P3_R77_SIGNED_PROOF_EXPIRED'; END IF;
 SELECT * INTO k FROM hft_secret.p3_master_decision_key
 WHERE key_version=v FOR SHARE;
 IF k.key_version IS NULL OR k.revoked_at IS NOT NULL OR
 pg_catalog.clock_timestamp()<k.not_before OR
 pg_catalog.clock_timestamp()>=k.not_after
 THEN RAISE EXCEPTION 'P3_R77_SIGNING_KEY_NOT_AUTHORIZED'; END IF;
 mac_expected:=hft_crypto.hmac(hft.p2_length_prefixed_v1(ARRAY[
  proof->>'proofVersion',actor,proof->>'sessionId',digest,
  proof->>'issuedAt',proof->>'expiresAt',proof->>'nonce',
  proof->>'keyVersion']),k.key_bytes,'sha256');
 mac_given:=pg_catalog.decode(proof->>'macSha256','hex');
 IF pg_catalog.octet_length(mac_expected)<>32 OR
  pg_catalog.octet_length(mac_given)<>32
 THEN RAISE EXCEPTION 'P3_R77_HMAC_SIZE_DENIED'; END IF;
 FOR i IN 0..31 LOOP
  diff:=diff | (pg_catalog.get_byte(mac_expected,i) #
                pg_catalog.get_byte(mac_given,i));
 END LOOP;
 IF diff<>0 THEN RAISE EXCEPTION 'P3_R77_HMAC_MISMATCH'; END IF;
 PERFORM 1 FROM hft.posting_session ss
 WHERE ss.session_id=proof->>'sessionId' AND ss.actor_subject=actor
 AND ss.revoked_at IS NULL AND ss.expires_at>pg_catalog.clock_timestamp()
 FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'P3_R77_REVIEWER_SESSION_REVOKED'; END IF;
 SELECT hm.person_id INTO maker_person FROM hft.approval_human_login hm
 JOIN hft.approval_human human
 ON human.legal_entity_id=hm.legal_entity_id AND human.person_id=hm.person_id
 WHERE hm.legal_entity_id=e AND hm.actor_subject=req.requester_subject
 AND human.revoked_at IS NULL AND human.valid_from<=pg_catalog.clock_timestamp()
 AND human.valid_until>pg_catalog.clock_timestamp();
 SELECT hm.person_id INTO reviewer_person FROM hft.approval_human_login hm
 JOIN hft.approval_human human
 ON human.legal_entity_id=hm.legal_entity_id AND human.person_id=hm.person_id
 JOIN hft.p3_master_approver_qualification qual
 ON qual.legal_entity_id=hm.legal_entity_id AND qual.person_id=hm.person_id
 AND qual.site_id=s AND qual.warehouse_id=w AND qual.kind=req.kind
 AND qual.operation=req.operation
 WHERE hm.legal_entity_id=e AND hm.actor_subject=actor
 AND human.revoked_at IS NULL
 AND human.valid_from<=pg_catalog.clock_timestamp()
 AND human.valid_until>pg_catalog.clock_timestamp()
 AND qual.valid_from<=pg_catalog.clock_timestamp()
 AND qual.valid_until>pg_catalog.clock_timestamp()
 AND NOT EXISTS(SELECT 1 FROM hft.p3_master_qualification_revocation rev
 WHERE rev.legal_entity_id=e AND rev.site_id=s AND rev.warehouse_id=w
 AND rev.person_id=hm.person_id AND rev.kind=req.kind
 AND rev.operation=req.operation);
 IF maker_person IS NULL OR reviewer_person IS NULL OR
 maker_person=reviewer_person OR req.requester_subject=actor OR
 EXISTS(SELECT 1 FROM hft.approval_human_revocation rr
 WHERE rr.legal_entity_id=e AND rr.person_id IN(maker_person,reviewer_person))
 THEN RAISE EXCEPTION 'P3_R77_INDEPENDENT_HUMAN_REVIEW_REQUIRED'; END IF;
 PERFORM 1 FROM hft.p3_master_actor_grant g
 WHERE g.legal_entity_id=e AND g.site_id=s AND g.warehouse_id=w
 AND g.actor_subject=actor AND g.active AND g.may_read AND
 NOT EXISTS(SELECT 1 FROM hft.p3_master_actor_grant_revocation rev
 WHERE rev.legal_entity_id=e AND rev.site_id=s
 AND rev.warehouse_id=w AND rev.actor_subject=actor);
 IF NOT FOUND THEN RAISE EXCEPTION 'P3_R77_REVIEWER_SCOPE_NOT_GRANTED'; END IF;
 -- Identity state is loaded under the same advisory lock as P3 submission.
 SELECT master_row.version,master_row.active,pg_catalog.to_jsonb(master_row)
 INTO prior_version,prior_active,prior FROM hft.p3_master_read_v1 master_row
 WHERE master_row.legal_entity_id=e AND master_row.kind=req.kind AND master_row.record_id=req.record_id
 AND master_row.site_id IN('',s) AND master_row.warehouse_id IN('',w);
 IF req.operation='CREATE' THEN
  IF prior_version IS NOT NULL OR req.expected_version<>0
  THEN RAISE EXCEPTION 'P3_R77_DUPLICATE_MASTER_IDENTITY'; END IF;
 ELSE
  IF prior_version IS NULL OR prior_version<>req.expected_version OR
   (req.operation='ACTIVATE' AND prior_active) OR
   (req.operation='DEACTIVATE' AND NOT prior_active)
  THEN RAISE EXCEPTION 'P3_R77_STALE_MASTER_REVISION_OR_STATE'; END IF;
 END IF;
 IF req.kind='WAREHOUSE' AND req.operation='CREATE'
 THEN RAISE EXCEPTION 'P3_R77_FIRST_OR_NEW_WAREHOUSE_REQUIRES_SEPARATE_BOOTSTRAP'; END IF;
 IF req.kind='LOCATION' AND req.operation IN('EDIT','DEACTIVATE')
  AND EXISTS(SELECT 1 FROM hft.stock_account stock
   WHERE stock.legal_entity_id=e AND stock.warehouse_id=w
   AND stock.location_key=req.record_id)
 THEN RAISE EXCEPTION 'P3_R77_LOCATION_HAS_PROTECTED_STOCK_HISTORY'; END IF;
 IF req.kind='ITEM' AND req.operation IN('EDIT','DEACTIVATE')
 AND (EXISTS(SELECT 1 FROM hft.stock_command sc
   WHERE sc.legal_entity_id=e AND sc.item_code=req.record_id)
 OR EXISTS(SELECT 1 FROM hft.stock_account a
   WHERE a.legal_entity_id=e AND a.item_code=req.record_id)
 OR EXISTS(SELECT 1 FROM hft.serial_registry serial
   WHERE serial.legal_entity_id=e AND serial.item_code=req.record_id)
 OR EXISTS(SELECT 1 FROM hft.grn_line grn
   WHERE grn.legal_entity_id=e AND grn.item_code=req.record_id))
 THEN RAISE EXCEPTION 'P3_R77_ITEM_HAS_PROTECTED_STOCK_HISTORY'; END IF;
 IF req.kind='ITEM' AND req.operation='ACTIVATE' AND
  (pg_catalog.to_regclass('hft.item_version_photo_coverage_v1') IS NULL
   OR NOT EXISTS(SELECT 1 FROM hft.item_version_photo_coverage_v1 photo
    WHERE photo.legal_entity_id=e AND photo.item_code=req.record_id
    AND photo.state='ACTIVE' AND photo.approved_primary_count=1))
 THEN RAISE EXCEPTION 'P3_R77_ITEM_VERSION_PRIMARY_PHOTO_REQUIRED'; END IF;
 IF req.kind='WAREHOUSE' AND req.operation='DEACTIVATE'
 AND (EXISTS(SELECT 1 FROM hft.stock_account acct
   WHERE acct.legal_entity_id=e AND acct.warehouse_id=w)
 OR EXISTS(SELECT 1 FROM hft.location loc
   WHERE loc.legal_entity_id=e AND loc.warehouse_id=w AND loc.active)
 OR EXISTS(SELECT 1 FROM hft.grn doc
   WHERE doc.legal_entity_id=e AND doc.warehouse_id=w))
 THEN RAISE EXCEPTION 'P3_R77_WAREHOUSE_OPERATIONAL_HISTORY_HOLD'; END IF;
 IF req.kind='LOCATION' AND req.operation='ACTIVATE'
 THEN RAISE EXCEPTION 'P3_R77_LOCATION_P0_CERTIFICATION_APPLY_NOT_QUALIFIED'; END IF;
 IF req.kind='LOCATION' THEN
  parent:=COALESCE(req.proposed_values->>'parentLocationId','');
  IF req.operation IN('CREATE','EDIT') THEN
   IF parent=req.record_id THEN
    RAISE EXCEPTION 'P3_R77_LOCATION_SELF_PARENT_DENIED'; END IF;
   IF parent<>'' AND NOT EXISTS(
    SELECT 1 FROM hft.location loc
    WHERE loc.legal_entity_id=e AND loc.warehouse_id=w
    AND loc.location_id=parent AND loc.active)
   THEN RAISE EXCEPTION 'P3_R77_LOCATION_PARENT_NOT_ACTIVE'; END IF;
   -- Recursive walk of the proposed parent chain. A direct/self/indirect
   -- cycle is denied before the UPDATE, not repaired after posting.
   IF parent<>'' AND req.operation='EDIT' AND EXISTS(
    WITH RECURSIVE ancestor AS (
      SELECT l.location_id,l.parent_location_id,
       ARRAY[l.location_id]::text[] AS visited
      FROM hft.location l WHERE l.legal_entity_id=e
       AND l.warehouse_id=w AND l.location_id=parent
      UNION ALL
      SELECT l.location_id,l.parent_location_id,
       a.visited||l.location_id
      FROM ancestor a JOIN hft.location l
       ON l.legal_entity_id=e AND l.warehouse_id=w
       AND l.location_id=a.parent_location_id
      WHERE NOT l.location_id=ANY(a.visited)
    )
    SELECT 1 FROM ancestor WHERE location_id=req.record_id)
   THEN RAISE EXCEPTION 'P3_R77_LOCATION_INDIRECT_PARENT_CYCLE'; END IF;
  END IF;
  IF req.operation='DEACTIVATE' AND EXISTS(
   SELECT 1 FROM hft.location child WHERE child.legal_entity_id=e
   AND child.warehouse_id=w AND child.parent_location_id=req.record_id
   AND child.active)
  THEN RAISE EXCEPTION 'P3_R77_LOCATION_HAS_ACTIVE_CHILDREN'; END IF;
 END IF;
 IF d->>'decision'='APPROVED' THEN
  -- The master remains INACTIVE after CREATE. No stock effect is possible.
  IF req.kind='ITEM' THEN
   IF req.operation='CREATE' THEN
    INSERT INTO hft.item(legal_entity_id,item_code,uom,control_type,active,version,description)
    VALUES(e,req.record_id,req.proposed_values->>'uom',
     req.proposed_values->>'controlType',false,1,req.proposed_values->>'description');
   ELSIF req.operation='EDIT' THEN
    UPDATE hft.item SET uom=req.proposed_values->>'uom',
      control_type=req.proposed_values->>'controlType',version=version+1,
      description=CASE WHEN req.proposed_values?'description' THEN req.proposed_values->>'description' ELSE description END
    WHERE legal_entity_id=e AND item_code=req.record_id
      AND version=req.expected_version;
   ELSE
    UPDATE hft.item SET active=(req.operation='ACTIVATE'),version=version+1
    WHERE legal_entity_id=e AND item_code=req.record_id
      AND version=req.expected_version;
   END IF;
  ELSIF req.kind='SUPPLIER' THEN
   IF req.operation='CREATE' THEN
    INSERT INTO hft.supplier(legal_entity_id,supplier_id,legal_name,active,version)
    VALUES(e,req.record_id,req.proposed_values->>'legalName',false,1);
   ELSIF req.operation='EDIT' THEN
    UPDATE hft.supplier SET legal_name=req.proposed_values->>'legalName',
     version=version+1 WHERE legal_entity_id=e AND supplier_id=req.record_id
     AND version=req.expected_version;
   ELSE
    UPDATE hft.supplier SET active=(req.operation='ACTIVATE'),version=version+1
    WHERE legal_entity_id=e AND supplier_id=req.record_id
    AND version=req.expected_version;
   END IF;
  ELSIF req.kind='WAREHOUSE' THEN
   IF req.operation='EDIT' THEN
    IF req.proposed_values->>'siteId'<>s THEN
     RAISE EXCEPTION 'P3_R77_WAREHOUSE_SITE_REHOME_DENIED'; END IF;
    UPDATE hft.warehouse SET name=req.proposed_values->>'name',
     version=version+1 WHERE legal_entity_id=e AND warehouse_id=w
     AND site_id=s AND version=req.expected_version;
   ELSE
    UPDATE hft.warehouse SET active=(req.operation='ACTIVATE'),
      version=version+1 WHERE legal_entity_id=e AND warehouse_id=w
      AND site_id=s AND version=req.expected_version;
   END IF;
  ELSIF req.kind='LOCATION' THEN
   IF req.operation='CREATE' THEN
    INSERT INTO hft.location(legal_entity_id,warehouse_id,location_id,
      parent_location_id,active,version)
    VALUES(e,w,req.record_id,NULLIF(parent,''),false,1);
   ELSIF req.operation='EDIT' THEN
    UPDATE hft.location SET parent_location_id=NULLIF(parent,''),
     version=version+1 WHERE legal_entity_id=e AND warehouse_id=w
      AND location_id=req.record_id AND version=req.expected_version;
   ELSE
    UPDATE hft.location SET active=(req.operation='ACTIVATE'),version=version+1
    WHERE legal_entity_id=e AND warehouse_id=w AND location_id=req.record_id
    AND version=req.expected_version;
   END IF;
  END IF;
  GET DIAGNOSTICS updated_count=ROW_COUNT;
  IF updated_count<>1 THEN
   RAISE EXCEPTION 'P3_R77_MASTER_ATOMIC_COMPARE_AND_SET_FAILED'; END IF;
 END IF;
 -- Decision and its original nonce must be unique and immutable.
 INSERT INTO hft.p3_master_decision_nonce(key_version,nonce,request_id,
 payload_sha256,actor_subject,session_id,proof_mac_sha256)
 VALUES(v,proof->>'nonce',req.request_id,digest,actor,
 proof->>'sessionId',pg_catalog.encode(hft_crypto.digest(mac_given,'sha256'),'hex'));
 INSERT INTO hft.p3_master_decision(request_id,decision,approver_subject,
 approver_session_id,approver_person_id,policy_revision,
 request_payload_sha256,signed_decision_sha256,signed_proof_mac_sha256,
 evidence_sha256,reason)
 VALUES(req.request_id,d->>'decision',actor,proof->>'sessionId',
 reviewer_person,policy.policy_revision,req.payload_sha256,digest,
 pg_catalog.encode(hft_crypto.digest(mac_given,'sha256'),'hex'),
 d->>'evidenceSha256',d->>'reason');
 INSERT INTO hft.p3_master_audit(request_id,event_type,evidence_sha256,actor_subject)
 VALUES(req.request_id,CASE WHEN d->>'decision'='DENIED' THEN 'DENIED' ELSE 'APPROVED' END,
 digest,actor);
 IF d->>'decision'='DENIED' THEN
  RETURN pg_catalog.jsonb_build_object('state','DENIED','kind',req.kind,
   'requestId',req.request_id::text,'recordId',req.record_id,
   'version',NULL,'active',NULL);
 END IF;
 SELECT master_row.version,master_row.active,pg_catalog.to_jsonb(master_row)
 INTO applied_version,prior_active,after_value FROM hft.p3_master_read_v1 master_row
 WHERE master_row.legal_entity_id=e AND master_row.kind=req.kind AND master_row.record_id=req.record_id
 AND master_row.site_id IN('',s) AND master_row.warehouse_id IN('',w);
 IF applied_version IS NULL OR applied_version<>req.expected_version+1 OR
  (req.operation='CREATE' AND prior_active)
 THEN RAISE EXCEPTION 'P3_R77_APPLIED_REVISION_OR_INACTIVE_CREATE_FAILED'; END IF;
 INSERT INTO hft.p3_master_revision(legal_entity_id,kind,record_id,version,
  request_id,before_snapshot,after_snapshot,actor_subject)
 VALUES(e,req.kind,req.record_id,applied_version,req.request_id,
  prior,after_value,actor);
 INSERT INTO hft.p3_master_audit(request_id,event_type,evidence_sha256,actor_subject)
 VALUES(req.request_id,'APPLIED',pg_catalog.encode(hft_crypto.digest(
  pg_catalog.convert_to(after_value::text,'UTF8'),'sha256'),'hex'),actor);
 RETURN pg_catalog.jsonb_build_object('state','APPLIED','kind',req.kind,
  'requestId',req.request_id::text,'recordId',req.record_id,
  'version',applied_version::text,'active',prior_active);
END $nonemployee_apply$;
REVOKE ALL ON FUNCTION hft.p3_decide_apply_nonemployee_v1(jsonb,jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION hft.p3_decide_apply_nonemployee_v1(jsonb,jsonb) TO hft_r1_p3_employee_bridge_owner;
RESET ROLE;
DO $hf112_preflight$ BEGIN
 IF NOT EXISTS(SELECT 1 FROM pg_proc p WHERE p.oid='hft_p3_employee.execute_v1(text,jsonb,jsonb,jsonb,text)'::regprocedure AND p.prosrc=$hf112_old_0$
DECLARE
 action text:=CASE WHEN mode='OPEN_READ' THEN 'READ' ELSE mode END;
 e text:=a->>'legalEntityId';s text:=a->>'siteId';w text:=p->>'warehouseId';
 actor text:=a->>'subject';employee text:=a->>'employeeId';person text:=a->>'personId';
 sk bytea;expected bytea;given bytea;digest text;protocol text;field text;
 issued bigint;expires bigint;session_exp bigint;now_epoch bigint;keyver integer;i integer;diff integer:=0;
 ctx jsonb;required_perm text;session_key text;target hft.employee%ROWTYPE;mapping record;n integer;
BEGIN
 IF session_user<>'hft_r1_p3_employee_np_login' OR NOT pg_has_role(session_user,'hft_r1_p3_master_runtime','MEMBER')
 OR pg_has_role(session_user,'hft_r1_p3_master_runtime','SET') OR pg_has_role(session_user,'hft_r1_p3_master_runtime','USAGE')
 OR mode NOT IN('READ','OPEN_READ','SUBMIT','DECIDE','BIND')
 OR (mode='READ' AND (current_setting('transaction_read_only')<>'on' OR current_setting('transaction_isolation')<>'repeatable read'))
 OR (mode<>'READ' AND (current_setting('transaction_read_only')<>'off' OR current_setting('transaction_isolation')<>'serializable'))
 OR NOT EXISTS(SELECT 1 FROM pg_locks WHERE locktype='advisory' AND pid=pg_backend_pid() AND database=(SELECT oid FROM pg_database WHERE datname=current_database())
  AND classid=1212568624::oid AND objid=77::oid AND objsubid=2 AND granted AND (CASE WHEN execute_v1.mode='READ' THEN pg_locks.mode IN('ShareLock','ExclusiveLock') ELSE pg_locks.mode='ExclusiveLock' END))
 THEN RAISE EXCEPTION 'HF111_RUNTIME_FENCE_DENIED' USING ERRCODE='42501'; END IF;
 IF jsonb_typeof(a) IS DISTINCT FROM 'object' OR (SELECT count(*) FROM jsonb_object_keys(a))<>9
 OR jsonb_typeof(proof) IS DISTINCT FROM 'object' OR (SELECT count(*) FROM jsonb_object_keys(proof))<>9
 OR jsonb_typeof(p) IS DISTINCT FROM 'object' OR mac IS NULL OR mac!~'^[0-9a-f]{64}$'
 THEN RAISE EXCEPTION 'HF111_ENVELOPE_DENIED'; END IF;
 FOREACH field IN ARRAY ARRAY['legalEntityId','siteId','employeeId','subject','personId','loginVersion','employeeVersion','sessionId','expiresAt'] LOOP
  IF jsonb_typeof(a->field) IS DISTINCT FROM 'string' THEN RAISE EXCEPTION 'HF111_ENVELOPE_DENIED'; END IF;
 END LOOP;
 FOREACH field IN ARRAY ARRAY['proofVersion','actorSubject','sessionId','payloadSha256','issuedAt','expiresAt','nonce','keyVersion','macSha256'] LOOP
  IF jsonb_typeof(proof->field) IS DISTINCT FROM 'string' THEN RAISE EXCEPTION 'HF111_ENVELOPE_DENIED'; END IF;
 END LOOP;
 FOREACH field IN ARRAY ARRAY['legalEntityId','siteId','employeeId','subject','personId'] LOOP
  IF a->>field!~'^[A-Za-z0-9][A-Za-z0-9._:-]{1,127}$' THEN RAISE EXCEPTION 'HF111_ENVELOPE_DENIED'; END IF;
 END LOOP;
 IF e IS DISTINCT FROM p->>'legalEntityId' OR s IS DISTINCT FROM p->>'siteId' OR w IS NULL
 OR a->>'loginVersion'!~'^[1-9][0-9]{0,15}$' OR a->>'employeeVersion'!~'^[1-9][0-9]{0,15}$'
 OR a->>'sessionId'!~'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'
 OR a->>'expiresAt'!~'^[1-9][0-9]{0,11}$' OR proof->>'issuedAt'!~'^[1-9][0-9]{0,11}$' OR proof->>'expiresAt'!~'^[1-9][0-9]{0,11}$'
 OR proof->>'keyVersion'!~'^[1-9][0-9]{0,8}$' OR proof->>'nonce'!~'^[0-9a-f]{48}$'
 OR proof->>'macSha256'!~'^[0-9a-f]{64}$' OR proof->>'payloadSha256'!~'^[0-9a-f]{64}$'
 OR proof->>'actorSubject' IS DISTINCT FROM actor OR proof->>'sessionId' IS DISTINCT FROM 'HF111-P3-'||(a->>'sessionId')
 OR (action<>'READ' AND p->>'recordId'=employee)
 THEN RAISE EXCEPTION 'HF111_SCOPE_OR_SELF_CHANGE_DENIED' USING ERRCODE='42501'; END IF;
 IF action='SUBMIT' THEN
  IF p->>'kind'<>'EMPLOYEE' OR p->>'operation' NOT IN('CREATE','EDIT','ACTIVATE') THEN RAISE EXCEPTION 'HF111_EMPLOYEE_ACTION_DENIED'; END IF;
  digest:=hft.p3_master_digest_v1(p);protocol:='HFT-R1-P3-MASTER-HMAC-V1';
  required_perm:=CASE WHEN p->>'operation'='CREATE' THEN 'module.EMPLOYEES.create' ELSE 'module.EMPLOYEES.update' END;
 ELSIF action='DECIDE' THEN
  digest:=hft.p3_employee_decision_digest_v1(p);protocol:='HFT-R1-P3-EMPLOYEE-DECISION-HMAC-V1';required_perm:='module.EMPLOYEES.update';
 ELSIF action='READ' THEN
  IF p->>'kind'<>'EMPLOYEE' OR p->>'intent' NOT IN('LIST','GET','REQUESTS','REVIEW_QUEUE') THEN RAISE EXCEPTION 'HF111_EMPLOYEE_ACTION_DENIED'; END IF;
  digest:=hft.p3_master_read_digest_v1(p);protocol:='HFT-R1-P3-MASTER-READ-HMAC-V1';required_perm:='module.EMPLOYEES.read';
 ELSE
  IF (SELECT count(*) FROM jsonb_object_keys(p))<>8 THEN RAISE EXCEPTION 'HF111_INPUT_DENIED'; END IF;
  FOREACH field IN ARRAY ARRAY['requestId','kind','legalEntityId','siteId','warehouseId','recordId','expectedVersion','reason'] LOOP
   IF jsonb_typeof(p->field) IS DISTINCT FROM 'string' THEN RAISE EXCEPTION 'HF111_INPUT_DENIED'; END IF;
  END LOOP;
  IF p->>'kind'<>'EMPLOYEE' OR p->>'requestId'!~'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'
  OR p->>'recordId'!~'^[A-Z0-9][A-Z0-9._-]{1,63}$' OR p->>'expectedVersion'!~'^[1-9][0-9]{0,14}$'
  OR length(p->>'reason') NOT BETWEEN 8 AND 300 OR p->>'reason'<>btrim(p->>'reason') OR p->>'reason'~'[[:cntrl:]]'
  THEN RAISE EXCEPTION 'HF111_INPUT_DENIED'; END IF;
  digest:=encode(hft_crypto.digest(hft.p2_length_prefixed_v1(ARRAY['HFT-R1-P3-EMPLOYEE-BIND-V1',p->>'requestId',p->>'kind',e,s,w,p->>'recordId',p->>'expectedVersion',p->>'reason']),'sha256'),'hex');
  protocol:='HFT-R1-P3-EMPLOYEE-BIND-HMAC-V1';required_perm:='module.EMPLOYEES.update';
 END IF;
 IF proof->>'proofVersion' IS DISTINCT FROM protocol OR proof->>'payloadSha256' IS DISTINCT FROM digest THEN RAISE EXCEPTION 'HF111_PROOF_BINDING_DENIED'; END IF;
 now_epoch:=floor(extract(epoch FROM clock_timestamp()))::bigint;
 issued:=(proof->>'issuedAt')::bigint;expires:=(proof->>'expiresAt')::bigint;session_exp:=(a->>'expiresAt')::bigint;keyver:=(proof->>'keyVersion')::integer;
 IF issued>now_epoch+30 OR expires<=now_epoch OR expires<=issued OR expires-issued>35 OR expires>session_exp OR session_exp>now_epoch+630
 THEN RAISE EXCEPTION 'HF111_PROOF_EXPIRED'; END IF;
 IF action='DECIDE' THEN
  SELECT key_bytes INTO sk FROM hft_secret.p3_master_decision_key k WHERE k.key_version=keyver AND k.revoked_at IS NULL AND clock_timestamp()>=k.not_before AND clock_timestamp()<k.not_after;
 ELSE
  SELECT key_bytes INTO sk FROM hft_secret.p3_master_invocation_key k WHERE k.key_version=keyver AND k.revoked_at IS NULL AND clock_timestamp()>=k.not_before AND clock_timestamp()<k.not_after;
 END IF;
 IF sk IS NULL THEN RAISE EXCEPTION 'HF111_SIGNER_DENIED'; END IF;
 expected:=hft_crypto.hmac(hft.p2_length_prefixed_v1(ARRAY[protocol,actor,proof->>'sessionId',digest,proof->>'issuedAt',proof->>'expiresAt',proof->>'nonce',proof->>'keyVersion']),sk,'sha256');
 given:=decode(proof->>'macSha256','hex');
 FOR i IN 0..31 LOOP diff:=diff|(get_byte(expected,i)#get_byte(given,i)); END LOOP;
 expected:=hft_crypto.hmac(hft.p2_length_prefixed_v1(ARRAY['HFT-R1-HF111-EMPLOYEE-P3-SESSION-V1',action,e,s,employee,actor,person,a->>'loginVersion',a->>'employeeVersion',a->>'sessionId',a->>'expiresAt',
 protocol,actor,proof->>'sessionId',digest,proof->>'issuedAt',proof->>'expiresAt',proof->>'nonce',proof->>'keyVersion',proof->>'macSha256']),sk,'sha256');
 given:=decode(mac,'hex');
 FOR i IN 0..31 LOOP diff:=diff|(get_byte(expected,i)#get_byte(given,i)); END LOOP;
 IF diff<>0 THEN RAISE EXCEPTION 'HF111_SESSION_MAC_DENIED' USING ERRCODE='42501'; END IF;
 ctx:=hft_employee_login.employee_login_context_v1(e,employee,actor,person,(a->>'loginVersion')::bigint,(a->>'employeeVersion')::bigint);
 IF ctx->>'siteId' IS DISTINCT FROM s OR NOT EXISTS(
  SELECT 1 FROM jsonb_array_elements(ctx->'assignments') AS ass CROSS JOIN LATERAL jsonb_array_elements(ass->'periods') AS period
  WHERE ass->>'employeeId'=employee AND ass->'scope'->>'legalEntityId'=e AND ass->'scope'->>'siteId'=s AND ass->'scope'->>'warehouseId'=w
  AND (period->>'from')::timestamptz<=clock_timestamp() AND (period->>'to' IS NULL OR (period->>'to')::timestamptz>clock_timestamp())
  AND (period->'roles' @> '["OWNER_ADMIN"]'::jsonb OR (action<>'BIND' AND period->'modulePermissions' @> jsonb_build_array(required_perm) AND period->'modulePermissions' @> '["module.EMPLOYEES.read"]'::jsonb)))
 THEN RAISE EXCEPTION 'HF111_CURRENT_ROLE_SCOPE_DENIED' USING ERRCODE='42501'; END IF;
 IF NOT EXISTS(SELECT 1 FROM hft.approval_human_login l JOIN hft.approval_human h USING(legal_entity_id,person_id)
  JOIN hft.employee_person_link link USING(legal_entity_id,person_id)
  WHERE l.legal_entity_id=e AND l.actor_subject=actor AND l.person_id=person AND link.employee_id=employee
  AND h.revoked_at IS NULL AND clock_timestamp()>=h.valid_from AND clock_timestamp()<h.valid_until AND clock_timestamp()>=link.valid_from AND clock_timestamp()<link.valid_until
  AND NOT EXISTS(SELECT 1 FROM hft.approval_human_revocation rev WHERE rev.legal_entity_id=e AND rev.person_id=person)
  AND NOT EXISTS(SELECT 1 FROM hft.employee_person_link_revocation rev WHERE rev.legal_entity_id=e AND rev.employee_id=employee))
 THEN RAISE EXCEPTION 'HF111_CANONICAL_PERSON_NOT_ADMITTED' USING ERRCODE='42501'; END IF;
 IF NOT EXISTS(SELECT 1 FROM hft.p3_master_actor_grant g WHERE g.legal_entity_id=e AND g.site_id=s AND g.warehouse_id=w AND g.actor_subject=actor AND g.active AND g.may_read
  AND (action NOT IN('SUBMIT','BIND') OR g.may_submit)
  AND NOT EXISTS(SELECT 1 FROM hft.p3_master_actor_grant_revocation rev WHERE rev.legal_entity_id=e AND rev.site_id=s AND rev.warehouse_id=w AND rev.actor_subject=actor))
 THEN RAISE EXCEPTION 'HF111_P3_SCOPE_DENIED' USING ERRCODE='42501'; END IF;
 session_key:=proof->>'sessionId';
 IF mode<>'READ' THEN
  INSERT INTO hft.posting_session(session_id,actor_subject,expires_at) VALUES(session_key,actor,to_timestamp(session_exp)) ON CONFLICT(session_id) DO NOTHING;
 END IF;
 IF NOT EXISTS(SELECT 1 FROM hft.posting_session ps WHERE ps.session_id=session_key AND ps.actor_subject=actor AND ps.expires_at=to_timestamp(session_exp) AND ps.revoked_at IS NULL AND ps.expires_at>clock_timestamp())
 THEN RAISE EXCEPTION 'HF111_SESSION_REVOKED_OR_CONFLICT' USING ERRCODE='42501'; END IF;
 IF mode='OPEN_READ' THEN RETURN jsonb_build_object('state','SESSION_ADMITTED'); END IF;
 IF action='READ' THEN RETURN hft.p3_read_masters_v1(p,proof); END IF;
 IF action='SUBMIT' THEN RETURN jsonb_build_object('state','PENDING_APPROVAL','requestId',hft.p3_submit_master_change_v1(p,proof)::text); END IF;
 IF action='DECIDE' THEN RETURN hft.p3_decide_apply_employee_v1(p,proof); END IF;
 -- Bind only already independently enrolled person evidence to an active,
 -- exact-revision employee. No subject/person/email/roles supplied by caller.
 SELECT * INTO target FROM hft.employee t WHERE t.legal_entity_id=e AND t.site_id=s AND t.employee_id=p->>'recordId' AND t.active AND t.version::text=p->>'expectedVersion';
 IF target.employee_id IS NULL OR NOT EXISTS(SELECT 1 FROM hft.employee_revision rev WHERE rev.legal_entity_id=e AND rev.employee_id=target.employee_id AND rev.version=target.version)
 THEN RAISE EXCEPTION 'HF111_TARGET_REVISION_DENIED'; END IF;
 SELECT count(*) INTO n FROM hft.employee_person_link link JOIN hft.approval_human h USING(legal_entity_id,person_id) JOIN hft.approval_human_login l USING(legal_entity_id,person_id)
 WHERE link.legal_entity_id=e AND link.employee_id=target.employee_id AND clock_timestamp()>=link.valid_from AND clock_timestamp()<link.valid_until
 AND h.revoked_at IS NULL AND clock_timestamp()>=h.valid_from AND clock_timestamp()<h.valid_until
 AND NOT EXISTS(SELECT 1 FROM hft.employee_person_link_revocation rev WHERE rev.legal_entity_id=e AND rev.employee_id=target.employee_id)
 AND NOT EXISTS(SELECT 1 FROM hft.approval_human_revocation rev WHERE rev.legal_entity_id=e AND rev.person_id=link.person_id);
 IF n<>1 THEN RAISE EXCEPTION 'HF111_TARGET_PERSON_EVIDENCE_REQUIRED'; END IF;
 SELECT link.person_id,l.actor_subject,link.identity_evidence_sha256 INTO STRICT mapping FROM hft.employee_person_link link JOIN hft.approval_human_login l USING(legal_entity_id,person_id)
 WHERE link.legal_entity_id=e AND link.employee_id=target.employee_id;
 IF mapping.person_id=person OR mapping.actor_subject=actor OR mapping.identity_evidence_sha256=repeat('0',64)
 OR EXISTS(SELECT 1 FROM hft_app_roles.identity_binding b WHERE b.person_id=mapping.person_id OR (b.legal_entity_id=e AND (b.employee_id=target.employee_id OR b.subject=mapping.actor_subject)))
 THEN RAISE EXCEPTION 'HF111_DUPLICATE_OR_SELF_BINDING_DENIED'; END IF;
 INSERT INTO hft_app_roles.identity_binding(subject,legal_entity_id,employee_id,person_id,active) VALUES(mapping.actor_subject,e,target.employee_id,mapping.person_id,true);
 INSERT INTO hft_p3_employee.binding_event(request_id,legal_entity_id,employee_id,employee_version,person_id,subject,actor_subject,actor_person_id,source_evidence_sha256,request_sha256,reason)
 VALUES((p->>'requestId')::uuid,e,target.employee_id,target.version,mapping.person_id,mapping.actor_subject,actor,person,mapping.identity_evidence_sha256,digest,p->>'reason');
 RETURN jsonb_build_object('state','BINDING_VERIFIED','employeeId',target.employee_id,'version',target.version::text,'emailRegistrationRequired',true,'rolesGranted',false);
END $hf112_old_0$ AND p.proowner='hft_r1_p3_employee_bridge_owner'::regrole) THEN RAISE EXCEPTION 'HF112_NATIVE_BASELINE_0_DENIED'; END IF;
 IF NOT EXISTS(SELECT 1 FROM pg_proc p WHERE p.oid='hft.p3_master_read_fields_v1(jsonb)'::regprocedure AND p.prosrc=$hf112_old_1$
DECLARE field text;expected text[]:=ARRAY['intent','kind','legalEntityId',
 'siteId','warehouseId','search'];v text;
BEGIN
 IF pg_catalog.jsonb_typeof(q)<>'object' THEN
  RAISE EXCEPTION 'P3_READ_SHAPE_INVALID'; END IF;
 IF q->>'intent' NOT IN ('LIST','GET','REQUESTS','REVIEW_QUEUE','ITEM_GALLERY')
  OR q->>'kind' NOT IN ('EMPLOYEE','ITEM','SUPPLIER','WAREHOUSE','LOCATION')
 THEN RAISE EXCEPTION 'P3_READ_KIND_INVALID'; END IF;
 IF q->>'intent'='REVIEW_QUEUE' AND q->>'kind'<>'EMPLOYEE'
 THEN RAISE EXCEPTION 'P3_EMPLOYEE_ONLY_REVIEW_QUEUE'; END IF;
 IF q->>'intent'='ITEM_GALLERY' AND q->>'kind'<>'ITEM'
 THEN RAISE EXCEPTION 'P3_ITEM_GALLERY_KIND_REQUIRED'; END IF;
 IF q->>'intent' IN ('GET','ITEM_GALLERY') THEN expected:=expected||ARRAY['recordId']; END IF;
 IF (SELECT count(*) FROM pg_catalog.jsonb_object_keys(q))<>pg_catalog.cardinality(expected)
 THEN RAISE EXCEPTION 'P3_READ_FIELD_COUNT_INVALID'; END IF;
 FOREACH field IN ARRAY expected LOOP
  IF NOT (q?field) OR pg_catalog.jsonb_typeof(q->field)<>'string'
  THEN RAISE EXCEPTION 'P3_READ_FIELD_MISSING:%',field; END IF;
 END LOOP;
 FOREACH field IN ARRAY ARRAY['legalEntityId','siteId','warehouseId'] LOOP
  IF (q->>field) !~ '^[A-Z0-9][A-Z0-9._-]{1,63}$'
  THEN RAISE EXCEPTION 'P3_READ_SCOPE_INVALID:%',field; END IF;
 END LOOP;
 v:=q->>'search';
 IF pg_catalog.length(v)>80 OR v !~ '^[A-Za-z0-9 ._-]*$'
 THEN RAISE EXCEPTION 'P3_READ_SEARCH_INVALID'; END IF;
 IF q->>'intent' IN ('GET','ITEM_GALLERY') AND (q->>'recordId') !~ '^[A-Z0-9][A-Z0-9._-]{1,63}$'
 THEN RAISE EXCEPTION 'P3_READ_RECORD_INVALID'; END IF;
 IF q->>'intent'='GET' AND q->>'kind'='WAREHOUSE' AND
 q->>'recordId'<>q->>'warehouseId'
 THEN RAISE EXCEPTION 'P3_READ_WAREHOUSE_CROSS_SCOPE'; END IF;
 RETURN ARRAY['HFT-R1-P3-MASTER-READ-V1',q->>'intent',q->>'kind',
 q->>'legalEntityId',q->>'siteId',q->>'warehouseId',q->>'search',
 coalesce(q->>'recordId','')];
END $hf112_old_1$) THEN RAISE EXCEPTION 'HF112_NATIVE_BASELINE_1_DENIED'; END IF;
 IF NOT EXISTS(SELECT 1 FROM pg_proc p WHERE p.oid='hft.p3_read_masters_v1(jsonb,jsonb)'::regprocedure AND p.prosrc=$hf112_old_2$
DECLARE
 e text:=q->>'legalEntityId';s text:=q->>'siteId';w text:=q->>'warehouseId';
 actor text; digest text;given bytea;expected bytea;difference integer:=0; idx integer;
 issued bigint;expires bigint;ver integer;now_epoch bigint;
 secret hft_secret.p3_master_invocation_key%ROWTYPE;
 rows_json jsonb:='[]'::jsonb; who text; decision_person text;
 version_count bigint; version_rows jsonb;
BEGIN
 IF pg_catalog.current_setting('transaction_read_only')<>'on'
 OR NOT pg_catalog.pg_has_role(session_user,'hft_r1_p3_master_runtime','MEMBER')
 OR pg_catalog.pg_has_role(session_user,'hft_r1_p3_master_owner','MEMBER')
 OR pg_catalog.pg_has_role(session_user,'hft_engineering','MEMBER')
 THEN RAISE EXCEPTION 'P3_RESTRICTED_READ_ONLY_LOGIN_REQUIRED'; END IF;
 PERFORM hft.p3_master_read_fields_v1(q);
 digest:=hft.p3_master_read_digest_v1(q);
 IF pg_catalog.jsonb_typeof(proof)<>'object'
 OR (SELECT count(*) FROM pg_catalog.jsonb_object_keys(proof))<>9
 OR proof->>'proofVersion'<>'HFT-R1-P3-MASTER-READ-HMAC-V1'
 OR proof->>'payloadSha256' IS DISTINCT FROM digest
 OR (proof->>'actorSubject') !~ '^[A-Za-z0-9][A-Za-z0-9._:-]{1,127}$'
 OR (proof->>'sessionId') !~ '^[A-Za-z0-9][A-Za-z0-9._:-]{1,127}$'
 OR (proof->>'nonce') !~ '^[0-9a-f]{48}$'
 OR (proof->>'macSha256') !~ '^[0-9a-f]{64}$'
 OR (proof->>'issuedAt') !~ '^[1-9][0-9]{0,18}$'
 OR (proof->>'expiresAt') !~ '^[1-9][0-9]{0,18}$'
 OR (proof->>'keyVersion') !~ '^[1-9][0-9]{0,9}$'
 THEN RAISE EXCEPTION 'P3_READ_PROOF_FORMAT_INVALID'; END IF;
 FOR who IN SELECT x.name FROM pg_catalog.unnest(ARRAY['proofVersion',
 'actorSubject','sessionId','payloadSha256','issuedAt','expiresAt',
 'nonce','keyVersion','macSha256']) AS x(name) LOOP
 IF pg_catalog.jsonb_typeof(proof->who)<>'string'
 THEN RAISE EXCEPTION 'P3_READ_PROOF_NOT_STRING'; END IF; END LOOP;
 IF (proof->>'issuedAt')::numeric>9223372036854775807
 OR (proof->>'expiresAt')::numeric>9223372036854775807
 OR (proof->>'keyVersion')::numeric>2147483647
 THEN RAISE EXCEPTION 'P3_READ_PROOF_NUMBER_RANGE'; END IF;
 actor:=proof->>'actorSubject';
 issued:=(proof->>'issuedAt')::bigint;expires:=(proof->>'expiresAt')::bigint;
 ver:=(proof->>'keyVersion')::integer;
 now_epoch:=pg_catalog.floor(extract(epoch FROM pg_catalog.clock_timestamp()))::bigint;
 IF issued>now_epoch+30 OR expires<=now_epoch OR expires<=issued OR expires-issued>60
 THEN RAISE EXCEPTION 'P3_READ_PROOF_EXPIRED'; END IF;
 SELECT * INTO secret FROM hft_secret.p3_master_invocation_key key
 WHERE key.key_version=ver;
 IF secret.key_version IS NULL OR secret.revoked_at IS NOT NULL
 OR pg_catalog.clock_timestamp()<secret.not_before OR
 pg_catalog.clock_timestamp()>=secret.not_after
 THEN RAISE EXCEPTION 'P3_READ_SIGNING_KEY_INACTIVE'; END IF;
 expected:=hft_crypto.hmac(hft.p2_length_prefixed_v1(ARRAY[
 'HFT-R1-P3-MASTER-READ-HMAC-V1',actor,proof->>'sessionId',digest,
 proof->>'issuedAt',proof->>'expiresAt',proof->>'nonce',proof->>'keyVersion']),
 secret.key_bytes,'sha256');
 given:=pg_catalog.decode(proof->>'macSha256','hex');
 IF pg_catalog.octet_length(expected)<>32 OR pg_catalog.octet_length(given)<>32
 THEN RAISE EXCEPTION 'P3_READ_MAC_LENGTH_INVALID'; END IF;
 FOR idx IN 0..31 LOOP difference:=difference |
  (pg_catalog.get_byte(expected,idx) # pg_catalog.get_byte(given,idx)); END LOOP;
 IF difference<>0 THEN RAISE EXCEPTION 'P3_READ_MAC_INVALID'; END IF;
 PERFORM 1 FROM hft.posting_session sess
 WHERE sess.session_id=proof->>'sessionId' AND sess.actor_subject=actor
 AND sess.revoked_at IS NULL AND sess.expires_at>pg_catalog.clock_timestamp();
 IF NOT FOUND THEN RAISE EXCEPTION 'P3_READ_SESSION_NOT_ACTIVE'; END IF;
 PERFORM 1 FROM hft.p3_master_actor_grant grant_row
 WHERE grant_row.legal_entity_id=e AND grant_row.site_id=s
 AND grant_row.warehouse_id=w AND grant_row.actor_subject=actor
 AND grant_row.active AND grant_row.may_read
 AND NOT EXISTS (SELECT 1 FROM hft.p3_master_actor_grant_revocation rev
  WHERE rev.legal_entity_id=e AND rev.site_id=s AND rev.warehouse_id=w
   AND rev.actor_subject=actor);
 IF NOT FOUND THEN RAISE EXCEPTION 'P3_READ_PERSISTED_SCOPE_DENIED'; END IF;
 PERFORM 1 FROM hft.warehouse wh JOIN hft.site site
  ON site.legal_entity_id=wh.legal_entity_id AND site.id=wh.site_id
 JOIN hft.legal_entity le ON le.id=wh.legal_entity_id
 WHERE wh.legal_entity_id=e AND wh.site_id=s AND wh.warehouse_id=w
 AND wh.active AND site.active AND le.active;
 IF NOT FOUND THEN RAISE EXCEPTION 'P3_READ_SCOPE_INACTIVE'; END IF;
 IF q->>'intent' IN ('LIST','GET') THEN
  SELECT coalesce(pg_catalog.jsonb_agg(pg_catalog.to_jsonb(t)
   ORDER BY t.record_id),'[]'::jsonb) INTO rows_json
  FROM (SELECT record_id,kind,legal_entity_id,site_id,warehouse_id,
   version,active,master_values AS "values"
   FROM hft.p3_master_read_v1
   WHERE legal_entity_id=e AND kind=q->>'kind'
   AND site_id IN ('',s) AND warehouse_id IN ('',w)
   AND (q->>'intent'<>'GET' OR record_id=q->>'recordId')
   AND (q->>'intent'<>'LIST' OR
     pg_catalog.strpos(pg_catalog.lower(record_id),pg_catalog.lower(q->>'search'))>0)
   ORDER BY record_id LIMIT 50) t;
 ELSIF q->>'intent'='ITEM_GALLERY' THEN
  -- This separate HFT media schema is governed and deliberately optional
  -- during Employee P3 qualification. It must exist before Item gallery use.
  IF pg_catalog.to_regclass('hft.item_version_photo_coverage_v1') IS NULL
  OR pg_catalog.to_regclass('hft.item_photo_asset') IS NULL
  OR pg_catalog.to_regclass('hft.item_version_photo_link_revocation') IS NULL
  THEN RAISE EXCEPTION 'P3_ITEM_GALLERY_CATALOG_NOT_QUALIFIED'; END IF;
  PERFORM 1 FROM hft.item AS i
  WHERE i.legal_entity_id=e AND i.item_code=q->>'recordId';
  IF NOT FOUND THEN RAISE EXCEPTION 'P3_ITEM_GALLERY_ITEM_NOT_FOUND'; END IF;
  SELECT pg_catalog.count(*) INTO version_count
  FROM hft.item_version_photo_coverage_v1 AS v
  WHERE v.legal_entity_id=e AND v.item_code=q->>'recordId';
  IF version_count=0 THEN RAISE EXCEPTION 'P3_ITEM_VERSION_CENSUS_NOT_VERIFIED'; END IF;
  IF version_count>500 THEN RAISE EXCEPTION 'P3_ITEM_VERSION_CENSUS_TOO_LARGE'; END IF;
  -- Exactly one response record, with ALL product versions (including retired).
  -- Do not truncate a version list and call partial coverage complete.
  SELECT coalesce(pg_catalog.jsonb_agg(
    pg_catalog.jsonb_build_object(
     'versionCode',v.version_code,'state',v.state,
     'linkedCount',v.linked_count,'primaryLinkedCount',v.primary_link_count,
     'approvedCount',v.approved_count,
     'approvedPrimaryCount',v.approved_primary_count,
     'photos',coalesce((
       SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object(
        'mediaId',p.media_id::text,'versionCode',l.version_code,
        'role',l.photo_role,'sha256',p.sha256,'mimeType',p.mime_type,
        'byteSize',p.byte_size,'width',p.width,'height',p.height,
        'storageKey',p.storage_key,'source',p.source,
        'rightsEvidenceSha256',p.rights_evidence_sha256,
        'verification',p.review_state)
        ORDER BY l.photo_role,p.media_id)
       FROM hft.item_version_photo_link AS l
       JOIN hft.item_photo_asset AS p
        ON p.legal_entity_id=l.legal_entity_id AND p.item_code=l.item_code
        AND p.captured_version_code=l.version_code AND p.media_id=l.media_id
       WHERE l.legal_entity_id=v.legal_entity_id AND l.item_code=v.item_code
        AND l.version_code=v.version_code AND l.active
        AND p.review_state='APPROVED'
        AND p.rights_evidence_sha256 IS NOT NULL
        AND p.verified_by IS NOT NULL AND p.verified_at IS NOT NULL
        AND NOT EXISTS(SELECT 1 FROM hft.item_version_photo_link_revocation AS rev
         WHERE rev.legal_entity_id=l.legal_entity_id AND rev.item_code=l.item_code
           AND rev.version_code=l.version_code AND rev.media_id=l.media_id)
      ),'[]'::jsonb))
    ORDER BY v.version_code),'[]'::jsonb)
    INTO version_rows
  FROM hft.item_version_photo_coverage_v1 AS v
  WHERE v.legal_entity_id=e AND v.item_code=q->>'recordId';
  rows_json:=pg_catalog.jsonb_build_array(pg_catalog.jsonb_build_object(
   'legal_entity_id',e,'site_id','','warehouse_id','',
   'kind','ITEM','record_id',q->>'recordId','versions',version_rows));
 ELSIF q->>'intent'='REQUESTS' THEN
  SELECT coalesce(pg_catalog.jsonb_agg(pg_catalog.to_jsonb(t)
   ORDER BY t.requested_at DESC,t.request_id DESC),'[]'::jsonb) INTO rows_json
  FROM (SELECT request_id::text AS request_id,kind,operation,record_id,
   expected_version,state,reason,requested_at,requester_subject,
   legal_entity_id,site_id,warehouse_id,payload_sha256
   FROM hft.p3_master_request_status_v1
   WHERE legal_entity_id=e AND site_id=s AND warehouse_id=w
     AND kind=q->>'kind' AND requester_subject=actor
   ORDER BY requested_at DESC,request_id DESC LIMIT 50) t;
 ELSIF q->>'intent'='REVIEW_QUEUE' THEN
  -- P2 human IDs prevent two login aliases being counted as two people.
  -- A reviewer sees only pending Employee requests they are eligible to
  -- decide, under a currently effective action-specific policy.
  SELECT l.person_id INTO decision_person FROM hft.approval_human_login l
  JOIN hft.approval_human h ON h.legal_entity_id=l.legal_entity_id
  AND h.person_id=l.person_id
  WHERE l.legal_entity_id=e AND l.actor_subject=actor
  AND h.revoked_at IS NULL AND h.valid_from<=pg_catalog.clock_timestamp()
  AND h.valid_until>pg_catalog.clock_timestamp()
  AND NOT EXISTS(SELECT 1 FROM hft.approval_human_revocation hr
    WHERE hr.legal_entity_id=e AND hr.person_id=h.person_id);
  IF decision_person IS NULL THEN RAISE EXCEPTION 'P3_REVIEWER_IDENTITY_NOT_VERIFIED'; END IF;
  SELECT coalesce(pg_catalog.jsonb_agg(pg_catalog.to_jsonb(t)
   ORDER BY t.requested_at DESC,t.request_id DESC),'[]'::jsonb) INTO rows_json
  FROM (
  SELECT r.request_id::text AS request_id,r.legal_entity_id,r.site_id,
   r.warehouse_id,r.kind,r.operation,r.record_id,r.expected_version,
   r.reason,r.requested_at,r.requester_subject,r.payload_sha256,
   r.proposed_values,pol.policy_revision::text AS policy_revision,
   'PENDING_APPROVAL'::text AS state
  FROM hft.p3_master_change_request r
  JOIN hft.approval_human_login maker ON maker.legal_entity_id=r.legal_entity_id
   AND maker.actor_subject=r.requester_subject
  JOIN hft.p3_master_action_policy pol ON pol.legal_entity_id=r.legal_entity_id
   AND pol.site_id=r.site_id AND pol.warehouse_id=r.warehouse_id
   AND pol.kind=r.kind AND pol.operation=r.operation
   AND pol.policy_revision=(SELECT pg_catalog.max(p2.policy_revision)
     FROM hft.p3_master_action_policy p2
     WHERE p2.legal_entity_id=pol.legal_entity_id AND p2.site_id=pol.site_id
     AND p2.warehouse_id=pol.warehouse_id AND p2.kind=pol.kind
     AND p2.operation=pol.operation)
  JOIN hft.p3_master_approver_qualification qual ON
   qual.legal_entity_id=r.legal_entity_id AND qual.site_id=r.site_id
   AND qual.warehouse_id=r.warehouse_id AND qual.kind=r.kind
   AND qual.operation=r.operation AND qual.person_id=decision_person
  WHERE r.legal_entity_id=e AND r.site_id=s AND r.warehouse_id=w
   AND r.kind='EMPLOYEE' AND maker.person_id<>decision_person
   AND pol.allow_action AND pol.require_independent_person
   AND NOT pol.require_checker
   AND pol.valid_from<=pg_catalog.clock_timestamp()
   AND pol.valid_until>pg_catalog.clock_timestamp()
   AND qual.valid_from<=pg_catalog.clock_timestamp()
   AND qual.valid_until>pg_catalog.clock_timestamp()
   AND NOT EXISTS(SELECT 1 FROM hft.p3_master_qualification_revocation rev
     WHERE rev.legal_entity_id=e AND rev.site_id=s AND rev.warehouse_id=w
       AND rev.person_id=decision_person AND rev.kind=r.kind
       AND rev.operation=r.operation)
   AND NOT EXISTS(SELECT 1 FROM hft.p3_master_decision d
      WHERE d.request_id=r.request_id)
  ORDER BY r.requested_at DESC,r.request_id DESC LIMIT 50
  ) t;
 ELSE RAISE EXCEPTION 'P3_READ_INTENT_DENIED'; END IF;
 RETURN pg_catalog.jsonb_build_object('state','AVAILABLE','records',rows_json);
END $hf112_old_2$ AND p.proowner='hft_r1_p3_master_owner'::regrole) THEN RAISE EXCEPTION 'HF112_NATIVE_BASELINE_2_DENIED'; END IF;
 IF NOT EXISTS(SELECT 1 FROM pg_proc p WHERE p.oid='hft.p3_decide_apply_nonemployee_v1(jsonb,jsonb)'::regprocedure AND p.prosrc=$hf112_old_3$
DECLARE
 e text:=d->>'legalEntityId'; s text:=d->>'siteId';
 w text:=d->>'warehouseId'; actor text;
 req hft.p3_master_change_request%ROWTYPE;
 policy hft.p3_master_action_policy%ROWTYPE;
 k hft_secret.p3_master_decision_key%ROWTYPE;
 prior jsonb;after_value jsonb; applied_version bigint;
 prior_version bigint; prior_active boolean;
 maker_person text;reviewer_person text;updated_count integer;
 digest text;mac_expected bytea;mac_given bytea;diff integer:=0;
 i integer;v integer;issued bigint;expires bigint;now_epoch bigint;
 result_id text; parent text;
BEGIN
 IF pg_catalog.current_setting('transaction_isolation')<>'serializable'
 OR NOT pg_catalog.pg_has_role(session_user,'hft_r1_p3_master_runtime','MEMBER')
 OR pg_catalog.pg_has_role(session_user,'hft_r1_p3_master_owner','MEMBER')
 OR pg_catalog.pg_has_role(session_user,'hft_engineering','MEMBER')
 OR pg_catalog.pg_has_role(session_user,'hft_r1_posting_owner','MEMBER')
 OR pg_catalog.pg_has_role(session_user,'hft_r1_governance_issuer','MEMBER')
 THEN RAISE EXCEPTION 'P3_R77_RESTRICTED_RUNTIME_REQUIRED'; END IF;
 PERFORM hft.p3_nonemployee_decision_fields_v1(d);
 digest:=hft.p3_nonemployee_decision_digest_v1(d);
 PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(
  'HFT:GATE:'||e||':'||s||':'||w,0));
 PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(
  'HFT:P3:MASTER:'||e||':'||(d->>'kind')||':'||(d->>'recordId'),0));
 SELECT * INTO req FROM hft.p3_master_change_request r
 WHERE r.request_id=(d->>'requestId')::uuid AND r.legal_entity_id=e
 AND r.site_id=s AND r.warehouse_id=w AND r.kind=d->>'kind'
 AND r.record_id=d->>'recordId'
 AND r.expected_version=(d->>'expectedVersion')::bigint
 AND r.payload_sha256=d->>'requestPayloadSha256' FOR UPDATE;
 IF req.request_id IS NULL OR
 EXISTS(SELECT 1 FROM hft.p3_master_decision dec WHERE dec.request_id=req.request_id)
 OR EXISTS(SELECT 1 FROM hft.p3_master_revision rev WHERE rev.request_id=req.request_id)
 THEN RAISE EXCEPTION 'P3_R77_SOURCE_ALREADY_DECIDED_OR_UNVERIFIED'; END IF;
 SELECT * INTO policy FROM hft.p3_master_action_policy pol
 WHERE pol.legal_entity_id=e AND pol.site_id=s AND pol.warehouse_id=w
 AND pol.kind=req.kind AND pol.operation=req.operation
 ORDER BY pol.policy_revision DESC LIMIT 1 FOR SHARE;
 IF policy.policy_revision IS NULL OR NOT policy.allow_action
 OR NOT policy.require_independent_person OR policy.require_checker
 OR policy.policy_revision::text<>d->>'policyRevision'
 OR pg_catalog.clock_timestamp()<policy.valid_from
 OR pg_catalog.clock_timestamp()>=policy.valid_until
 THEN RAISE EXCEPTION 'P3_R77_INDEPENDENT_POLICY_REQUIRED'; END IF;
 -- A checker-required policy remains DENIED until a separately qualified
 -- signed checker attestation and immutable chain exist. Never waive it.
 PERFORM 1 FROM hft.warehouse anchor
 JOIN hft.site site ON site.legal_entity_id=anchor.legal_entity_id
  AND site.id=anchor.site_id
 JOIN hft.legal_entity legal ON legal.id=anchor.legal_entity_id
 WHERE anchor.legal_entity_id=e AND anchor.site_id=s AND anchor.warehouse_id=w
 AND anchor.active AND site.active AND legal.active FOR SHARE OF anchor,site,legal;
 IF NOT FOUND THEN RAISE EXCEPTION 'P3_R77_ACTIVE_ANCHOR_REQUIRED'; END IF;
 IF pg_catalog.jsonb_typeof(proof)<>'object' OR
  (SELECT count(*) FROM pg_catalog.jsonb_object_keys(proof))<>9
 OR proof->>'proofVersion'<>'HFT-R1-P3-NONEMPLOYEE-DECISION-HMAC-V1'
 OR proof->>'actorSubject' !~ '^[A-Za-z0-9][A-Za-z0-9._:-]{1,127}$'
 OR proof->>'sessionId' !~ '^[A-Za-z0-9][A-Za-z0-9._:-]{1,127}$'
 OR proof->>'nonce' !~ '^[0-9a-f]{48}$'
 OR proof->>'macSha256' !~ '^[0-9a-f]{64}$'
 OR proof->>'payloadSha256' IS DISTINCT FROM digest
 OR proof->>'issuedAt' !~ '^[1-9][0-9]{0,18}$'
 OR proof->>'expiresAt' !~ '^[1-9][0-9]{0,18}$'
 OR proof->>'keyVersion' !~ '^[1-9][0-9]{0,8}$'
 THEN RAISE EXCEPTION 'P3_R77_SIGNED_PROOF_FORMAT_INVALID'; END IF;
 actor:=proof->>'actorSubject';
 issued:=(proof->>'issuedAt')::bigint;expires:=(proof->>'expiresAt')::bigint;
 v:=(proof->>'keyVersion')::integer;
 now_epoch:=pg_catalog.floor(extract(epoch FROM pg_catalog.clock_timestamp()))::bigint;
 IF issued>now_epoch+30 OR expires<=now_epoch OR expires<=issued OR
 expires-issued>40 THEN RAISE EXCEPTION 'P3_R77_SIGNED_PROOF_EXPIRED'; END IF;
 SELECT * INTO k FROM hft_secret.p3_master_decision_key
 WHERE key_version=v FOR SHARE;
 IF k.key_version IS NULL OR k.revoked_at IS NOT NULL OR
 pg_catalog.clock_timestamp()<k.not_before OR
 pg_catalog.clock_timestamp()>=k.not_after
 THEN RAISE EXCEPTION 'P3_R77_SIGNING_KEY_NOT_AUTHORIZED'; END IF;
 mac_expected:=hft_crypto.hmac(hft.p2_length_prefixed_v1(ARRAY[
  proof->>'proofVersion',actor,proof->>'sessionId',digest,
  proof->>'issuedAt',proof->>'expiresAt',proof->>'nonce',
  proof->>'keyVersion']),k.key_bytes,'sha256');
 mac_given:=pg_catalog.decode(proof->>'macSha256','hex');
 IF pg_catalog.octet_length(mac_expected)<>32 OR
  pg_catalog.octet_length(mac_given)<>32
 THEN RAISE EXCEPTION 'P3_R77_HMAC_SIZE_DENIED'; END IF;
 FOR i IN 0..31 LOOP
  diff:=diff | (pg_catalog.get_byte(mac_expected,i) #
                pg_catalog.get_byte(mac_given,i));
 END LOOP;
 IF diff<>0 THEN RAISE EXCEPTION 'P3_R77_HMAC_MISMATCH'; END IF;
 PERFORM 1 FROM hft.posting_session ss
 WHERE ss.session_id=proof->>'sessionId' AND ss.actor_subject=actor
 AND ss.revoked_at IS NULL AND ss.expires_at>pg_catalog.clock_timestamp()
 FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'P3_R77_REVIEWER_SESSION_REVOKED'; END IF;
 SELECT hm.person_id INTO maker_person FROM hft.approval_human_login hm
 JOIN hft.approval_human human
 ON human.legal_entity_id=hm.legal_entity_id AND human.person_id=hm.person_id
 WHERE hm.legal_entity_id=e AND hm.actor_subject=req.requester_subject
 AND human.revoked_at IS NULL AND human.valid_from<=pg_catalog.clock_timestamp()
 AND human.valid_until>pg_catalog.clock_timestamp();
 SELECT hm.person_id INTO reviewer_person FROM hft.approval_human_login hm
 JOIN hft.approval_human human
 ON human.legal_entity_id=hm.legal_entity_id AND human.person_id=hm.person_id
 JOIN hft.p3_master_approver_qualification qual
 ON qual.legal_entity_id=hm.legal_entity_id AND qual.person_id=hm.person_id
 AND qual.site_id=s AND qual.warehouse_id=w AND qual.kind=req.kind
 AND qual.operation=req.operation
 WHERE hm.legal_entity_id=e AND hm.actor_subject=actor
 AND human.revoked_at IS NULL
 AND human.valid_from<=pg_catalog.clock_timestamp()
 AND human.valid_until>pg_catalog.clock_timestamp()
 AND qual.valid_from<=pg_catalog.clock_timestamp()
 AND qual.valid_until>pg_catalog.clock_timestamp()
 AND NOT EXISTS(SELECT 1 FROM hft.p3_master_qualification_revocation rev
 WHERE rev.legal_entity_id=e AND rev.site_id=s AND rev.warehouse_id=w
 AND rev.person_id=hm.person_id AND rev.kind=req.kind
 AND rev.operation=req.operation);
 IF maker_person IS NULL OR reviewer_person IS NULL OR
 maker_person=reviewer_person OR req.requester_subject=actor OR
 EXISTS(SELECT 1 FROM hft.approval_human_revocation rr
 WHERE rr.legal_entity_id=e AND rr.person_id IN(maker_person,reviewer_person))
 THEN RAISE EXCEPTION 'P3_R77_INDEPENDENT_HUMAN_REVIEW_REQUIRED'; END IF;
 PERFORM 1 FROM hft.p3_master_actor_grant g
 WHERE g.legal_entity_id=e AND g.site_id=s AND g.warehouse_id=w
 AND g.actor_subject=actor AND g.active AND g.may_read AND
 NOT EXISTS(SELECT 1 FROM hft.p3_master_actor_grant_revocation rev
 WHERE rev.legal_entity_id=e AND rev.site_id=s
 AND rev.warehouse_id=w AND rev.actor_subject=actor);
 IF NOT FOUND THEN RAISE EXCEPTION 'P3_R77_REVIEWER_SCOPE_NOT_GRANTED'; END IF;
 -- Identity state is loaded under the same advisory lock as P3 submission.
 SELECT master_row.version,master_row.active,pg_catalog.to_jsonb(master_row)
 INTO prior_version,prior_active,prior FROM hft.p3_master_read_v1 master_row
 WHERE master_row.legal_entity_id=e AND master_row.kind=req.kind AND master_row.record_id=req.record_id
 AND master_row.site_id IN('',s) AND master_row.warehouse_id IN('',w);
 IF req.operation='CREATE' THEN
  IF prior_version IS NOT NULL OR req.expected_version<>0
  THEN RAISE EXCEPTION 'P3_R77_DUPLICATE_MASTER_IDENTITY'; END IF;
 ELSE
  IF prior_version IS NULL OR prior_version<>req.expected_version OR
   (req.operation='ACTIVATE' AND prior_active) OR
   (req.operation='DEACTIVATE' AND NOT prior_active)
  THEN RAISE EXCEPTION 'P3_R77_STALE_MASTER_REVISION_OR_STATE'; END IF;
 END IF;
 IF req.kind='WAREHOUSE' AND req.operation='CREATE'
 THEN RAISE EXCEPTION 'P3_R77_FIRST_OR_NEW_WAREHOUSE_REQUIRES_SEPARATE_BOOTSTRAP'; END IF;
 IF req.kind='LOCATION' AND req.operation IN('EDIT','DEACTIVATE')
  AND EXISTS(SELECT 1 FROM hft.stock_account stock
   WHERE stock.legal_entity_id=e AND stock.warehouse_id=w
   AND stock.location_key=req.record_id)
 THEN RAISE EXCEPTION 'P3_R77_LOCATION_HAS_PROTECTED_STOCK_HISTORY'; END IF;
 IF req.kind='ITEM' AND req.operation IN('EDIT','DEACTIVATE')
 AND (EXISTS(SELECT 1 FROM hft.stock_command sc
   WHERE sc.legal_entity_id=e AND sc.item_code=req.record_id)
 OR EXISTS(SELECT 1 FROM hft.stock_account a
   WHERE a.legal_entity_id=e AND a.item_code=req.record_id)
 OR EXISTS(SELECT 1 FROM hft.serial_registry serial
   WHERE serial.legal_entity_id=e AND serial.item_code=req.record_id)
 OR EXISTS(SELECT 1 FROM hft.grn_line grn
   WHERE grn.legal_entity_id=e AND grn.item_code=req.record_id))
 THEN RAISE EXCEPTION 'P3_R77_ITEM_HAS_PROTECTED_STOCK_HISTORY'; END IF;
 IF req.kind='ITEM' AND req.operation='ACTIVATE' AND
  (pg_catalog.to_regclass('hft.item_version_photo_coverage_v1') IS NULL
   OR NOT EXISTS(SELECT 1 FROM hft.item_version_photo_coverage_v1 photo
    WHERE photo.legal_entity_id=e AND photo.item_code=req.record_id
    AND photo.state='ACTIVE' AND photo.approved_primary_count=1))
 THEN RAISE EXCEPTION 'P3_R77_ITEM_VERSION_PRIMARY_PHOTO_REQUIRED'; END IF;
 IF req.kind='WAREHOUSE' AND req.operation='DEACTIVATE'
 AND (EXISTS(SELECT 1 FROM hft.stock_account acct
   WHERE acct.legal_entity_id=e AND acct.warehouse_id=w)
 OR EXISTS(SELECT 1 FROM hft.location loc
   WHERE loc.legal_entity_id=e AND loc.warehouse_id=w AND loc.active)
 OR EXISTS(SELECT 1 FROM hft.grn doc
   WHERE doc.legal_entity_id=e AND doc.warehouse_id=w))
 THEN RAISE EXCEPTION 'P3_R77_WAREHOUSE_OPERATIONAL_HISTORY_HOLD'; END IF;
 IF req.kind='LOCATION' AND req.operation='ACTIVATE'
 THEN RAISE EXCEPTION 'P3_R77_LOCATION_P0_CERTIFICATION_APPLY_NOT_QUALIFIED'; END IF;
 IF req.kind='LOCATION' THEN
  parent:=COALESCE(req.proposed_values->>'parentLocationId','');
  IF req.operation IN('CREATE','EDIT') THEN
   IF parent=req.record_id THEN
    RAISE EXCEPTION 'P3_R77_LOCATION_SELF_PARENT_DENIED'; END IF;
   IF parent<>'' AND NOT EXISTS(
    SELECT 1 FROM hft.location loc
    WHERE loc.legal_entity_id=e AND loc.warehouse_id=w
    AND loc.location_id=parent AND loc.active)
   THEN RAISE EXCEPTION 'P3_R77_LOCATION_PARENT_NOT_ACTIVE'; END IF;
   -- Recursive walk of the proposed parent chain. A direct/self/indirect
   -- cycle is denied before the UPDATE, not repaired after posting.
   IF parent<>'' AND req.operation='EDIT' AND EXISTS(
    WITH RECURSIVE ancestor AS (
      SELECT l.location_id,l.parent_location_id,
       ARRAY[l.location_id]::text[] AS visited
      FROM hft.location l WHERE l.legal_entity_id=e
       AND l.warehouse_id=w AND l.location_id=parent
      UNION ALL
      SELECT l.location_id,l.parent_location_id,
       a.visited||l.location_id
      FROM ancestor a JOIN hft.location l
       ON l.legal_entity_id=e AND l.warehouse_id=w
       AND l.location_id=a.parent_location_id
      WHERE NOT l.location_id=ANY(a.visited)
    )
    SELECT 1 FROM ancestor WHERE location_id=req.record_id)
   THEN RAISE EXCEPTION 'P3_R77_LOCATION_INDIRECT_PARENT_CYCLE'; END IF;
  END IF;
  IF req.operation='DEACTIVATE' AND EXISTS(
   SELECT 1 FROM hft.location child WHERE child.legal_entity_id=e
   AND child.warehouse_id=w AND child.parent_location_id=req.record_id
   AND child.active)
  THEN RAISE EXCEPTION 'P3_R77_LOCATION_HAS_ACTIVE_CHILDREN'; END IF;
 END IF;
 IF d->>'decision'='APPROVED' THEN
  -- The master remains INACTIVE after CREATE. No stock effect is possible.
  IF req.kind='ITEM' THEN
   IF req.operation='CREATE' THEN
    INSERT INTO hft.item(legal_entity_id,item_code,uom,control_type,active,version,description)
    VALUES(e,req.record_id,req.proposed_values->>'uom',
     req.proposed_values->>'controlType',false,1,req.proposed_values->>'description');
   ELSIF req.operation='EDIT' THEN
    UPDATE hft.item SET uom=req.proposed_values->>'uom',
      control_type=req.proposed_values->>'controlType',version=version+1,
      description=CASE WHEN req.proposed_values?'description' THEN req.proposed_values->>'description' ELSE description END
    WHERE legal_entity_id=e AND item_code=req.record_id
      AND version=req.expected_version;
   ELSE
    UPDATE hft.item SET active=(req.operation='ACTIVATE'),version=version+1
    WHERE legal_entity_id=e AND item_code=req.record_id
      AND version=req.expected_version;
   END IF;
  ELSIF req.kind='SUPPLIER' THEN
   IF req.operation='CREATE' THEN
    INSERT INTO hft.supplier(legal_entity_id,supplier_id,legal_name,active,version)
    VALUES(e,req.record_id,req.proposed_values->>'legalName',false,1);
   ELSIF req.operation='EDIT' THEN
    UPDATE hft.supplier SET legal_name=req.proposed_values->>'legalName',
     version=version+1 WHERE legal_entity_id=e AND supplier_id=req.record_id
     AND version=req.expected_version;
   ELSE
    UPDATE hft.supplier SET active=(req.operation='ACTIVATE'),version=version+1
    WHERE legal_entity_id=e AND supplier_id=req.record_id
    AND version=req.expected_version;
   END IF;
  ELSIF req.kind='WAREHOUSE' THEN
   IF req.operation='EDIT' THEN
    IF req.proposed_values->>'siteId'<>s THEN
     RAISE EXCEPTION 'P3_R77_WAREHOUSE_SITE_REHOME_DENIED'; END IF;
    UPDATE hft.warehouse SET name=req.proposed_values->>'name',
     version=version+1 WHERE legal_entity_id=e AND warehouse_id=w
     AND site_id=s AND version=req.expected_version;
   ELSE
    UPDATE hft.warehouse SET active=(req.operation='ACTIVATE'),
      version=version+1 WHERE legal_entity_id=e AND warehouse_id=w
      AND site_id=s AND version=req.expected_version;
   END IF;
  ELSIF req.kind='LOCATION' THEN
   IF req.operation='CREATE' THEN
    INSERT INTO hft.location(legal_entity_id,warehouse_id,location_id,
      parent_location_id,active,version)
    VALUES(e,w,req.record_id,NULLIF(parent,''),false,1);
   ELSIF req.operation='EDIT' THEN
    UPDATE hft.location SET parent_location_id=NULLIF(parent,''),
     version=version+1 WHERE legal_entity_id=e AND warehouse_id=w
      AND location_id=req.record_id AND version=req.expected_version;
   ELSE
    UPDATE hft.location SET active=(req.operation='ACTIVATE'),version=version+1
    WHERE legal_entity_id=e AND warehouse_id=w AND location_id=req.record_id
    AND version=req.expected_version;
   END IF;
  END IF;
  GET DIAGNOSTICS updated_count=ROW_COUNT;
  IF updated_count<>1 THEN
   RAISE EXCEPTION 'P3_R77_MASTER_ATOMIC_COMPARE_AND_SET_FAILED'; END IF;
 END IF;
 -- Decision and its original nonce must be unique and immutable.
 INSERT INTO hft.p3_master_decision_nonce(key_version,nonce,request_id,
 payload_sha256,actor_subject,session_id,proof_mac_sha256)
 VALUES(v,proof->>'nonce',req.request_id,digest,actor,
 proof->>'sessionId',pg_catalog.encode(hft_crypto.digest(mac_given,'sha256'),'hex'));
 INSERT INTO hft.p3_master_decision(request_id,decision,approver_subject,
 approver_session_id,approver_person_id,policy_revision,
 request_payload_sha256,signed_decision_sha256,signed_proof_mac_sha256,
 evidence_sha256,reason)
 VALUES(req.request_id,d->>'decision',actor,proof->>'sessionId',
 reviewer_person,policy.policy_revision,req.payload_sha256,digest,
 pg_catalog.encode(hft_crypto.digest(mac_given,'sha256'),'hex'),
 d->>'evidenceSha256',d->>'reason');
 INSERT INTO hft.p3_master_audit(request_id,event_type,evidence_sha256,actor_subject)
 VALUES(req.request_id,CASE WHEN d->>'decision'='DENIED' THEN 'DENIED' ELSE 'APPROVED' END,
 digest,actor);
 IF d->>'decision'='DENIED' THEN
  RETURN pg_catalog.jsonb_build_object('state','DENIED','kind',req.kind,
   'requestId',req.request_id::text,'recordId',req.record_id,
   'version',NULL,'active',NULL);
 END IF;
 SELECT master_row.version,master_row.active,pg_catalog.to_jsonb(master_row)
 INTO applied_version,prior_active,after_value FROM hft.p3_master_read_v1 master_row
 WHERE master_row.legal_entity_id=e AND master_row.kind=req.kind AND master_row.record_id=req.record_id
 AND master_row.site_id IN('',s) AND master_row.warehouse_id IN('',w);
 IF applied_version IS NULL OR applied_version<>req.expected_version+1 OR
  (req.operation='CREATE' AND prior_active)
 THEN RAISE EXCEPTION 'P3_R77_APPLIED_REVISION_OR_INACTIVE_CREATE_FAILED'; END IF;
 INSERT INTO hft.p3_master_revision(legal_entity_id,kind,record_id,version,
  request_id,before_snapshot,after_snapshot,actor_subject)
 VALUES(e,req.kind,req.record_id,applied_version,req.request_id,
  prior,after_value,actor);
 INSERT INTO hft.p3_master_audit(request_id,event_type,evidence_sha256,actor_subject)
 VALUES(req.request_id,'APPLIED',pg_catalog.encode(hft_crypto.digest(
  pg_catalog.convert_to(after_value::text,'UTF8'),'sha256'),'hex'),actor);
 RETURN pg_catalog.jsonb_build_object('state','APPLIED','kind',req.kind,
  'requestId',req.request_id::text,'recordId',req.record_id,
  'version',applied_version::text,'active',prior_active);
END $hf112_old_3$) THEN RAISE EXCEPTION 'HF112_NATIVE_BASELINE_3_DENIED'; END IF;
 IF NOT EXISTS(SELECT 1 FROM pg_attribute WHERE attrelid='hft.item'::regclass AND attname='description' AND NOT attisdropped AND atttypid='text'::regtype)
 THEN RAISE EXCEPTION 'HF112_DESCRIPTION_COLUMN_REQUIRED'; END IF;
END $hf112_preflight$;
SET LOCAL ROLE hft_engineering;
CREATE OR REPLACE FUNCTION hft.p3_master_read_fields_v1(q jsonb) RETURNS text[]
 LANGUAGE plpgsql IMMUTABLE SET search_path=pg_catalog,pg_temp AS $readfields$
DECLARE field text;expected text[]:=ARRAY['intent','kind','legalEntityId',
 'siteId','warehouseId','search'];v text;
BEGIN
 IF pg_catalog.jsonb_typeof(q)<>'object' THEN
  RAISE EXCEPTION 'P3_READ_SHAPE_INVALID'; END IF;
 IF q->>'intent' NOT IN ('LIST','GET','REQUESTS','REVIEW_QUEUE','ITEM_GALLERY')
  OR q->>'kind' NOT IN ('EMPLOYEE','ITEM','SUPPLIER','WAREHOUSE','LOCATION')
 THEN RAISE EXCEPTION 'P3_READ_KIND_INVALID'; END IF;
 IF q->>'intent'='REVIEW_QUEUE' AND q->>'kind' NOT IN('EMPLOYEE','SUPPLIER','ITEM')
 THEN RAISE EXCEPTION 'P3_EMPLOYEE_ONLY_REVIEW_QUEUE'; END IF;
 IF q->>'intent'='ITEM_GALLERY' AND q->>'kind'<>'ITEM'
 THEN RAISE EXCEPTION 'P3_ITEM_GALLERY_KIND_REQUIRED'; END IF;
 IF q->>'intent' IN ('GET','ITEM_GALLERY') THEN expected:=expected||ARRAY['recordId']; END IF;
 IF (SELECT count(*) FROM pg_catalog.jsonb_object_keys(q))<>pg_catalog.cardinality(expected)
 THEN RAISE EXCEPTION 'P3_READ_FIELD_COUNT_INVALID'; END IF;
 FOREACH field IN ARRAY expected LOOP
  IF NOT (q?field) OR pg_catalog.jsonb_typeof(q->field)<>'string'
  THEN RAISE EXCEPTION 'P3_READ_FIELD_MISSING:%',field; END IF;
 END LOOP;
 FOREACH field IN ARRAY ARRAY['legalEntityId','siteId','warehouseId'] LOOP
  IF (q->>field) !~ '^[A-Z0-9][A-Z0-9._-]{1,63}$'
  THEN RAISE EXCEPTION 'P3_READ_SCOPE_INVALID:%',field; END IF;
 END LOOP;
 v:=q->>'search';
 IF pg_catalog.length(v)>80 OR v !~ '^[A-Za-z0-9 ._-]*$'
 THEN RAISE EXCEPTION 'P3_READ_SEARCH_INVALID'; END IF;
 IF q->>'intent' IN ('GET','ITEM_GALLERY') AND (q->>'recordId') !~ '^[A-Z0-9][A-Z0-9._-]{1,63}$'
 THEN RAISE EXCEPTION 'P3_READ_RECORD_INVALID'; END IF;
 IF q->>'intent'='GET' AND q->>'kind'='WAREHOUSE' AND
 q->>'recordId'<>q->>'warehouseId'
 THEN RAISE EXCEPTION 'P3_READ_WAREHOUSE_CROSS_SCOPE'; END IF;
 RETURN ARRAY['HFT-R1-P3-MASTER-READ-V1',q->>'intent',q->>'kind',
 q->>'legalEntityId',q->>'siteId',q->>'warehouseId',q->>'search',
 coalesce(q->>'recordId','')];
END $readfields$;
RESET ROLE;
SET LOCAL ROLE hft_r1_p3_master_owner;
CREATE OR REPLACE FUNCTION hft.p3_read_masters_v1(q jsonb,proof jsonb) RETURNS jsonb
 LANGUAGE plpgsql VOLATILE SECURITY DEFINER
 SET search_path=pg_catalog,pg_temp AS $reader$
DECLARE
 e text:=q->>'legalEntityId';s text:=q->>'siteId';w text:=q->>'warehouseId';
 actor text; digest text;given bytea;expected bytea;difference integer:=0; idx integer;
 issued bigint;expires bigint;ver integer;now_epoch bigint;
 secret hft_secret.p3_master_invocation_key%ROWTYPE;
 rows_json jsonb:='[]'::jsonb; who text; decision_person text;
 version_count bigint; version_rows jsonb;
BEGIN
 IF pg_catalog.current_setting('transaction_read_only')<>'on'
 OR NOT pg_catalog.pg_has_role(session_user,'hft_r1_p3_master_runtime','MEMBER')
 OR pg_catalog.pg_has_role(session_user,'hft_r1_p3_master_owner','MEMBER')
 OR pg_catalog.pg_has_role(session_user,'hft_engineering','MEMBER')
 THEN RAISE EXCEPTION 'P3_RESTRICTED_READ_ONLY_LOGIN_REQUIRED'; END IF;
 PERFORM hft.p3_master_read_fields_v1(q);
 digest:=hft.p3_master_read_digest_v1(q);
 IF pg_catalog.jsonb_typeof(proof)<>'object'
 OR (SELECT count(*) FROM pg_catalog.jsonb_object_keys(proof))<>9
 OR proof->>'proofVersion'<>'HFT-R1-P3-MASTER-READ-HMAC-V1'
 OR proof->>'payloadSha256' IS DISTINCT FROM digest
 OR (proof->>'actorSubject') !~ '^[A-Za-z0-9][A-Za-z0-9._:-]{1,127}$'
 OR (proof->>'sessionId') !~ '^[A-Za-z0-9][A-Za-z0-9._:-]{1,127}$'
 OR (proof->>'nonce') !~ '^[0-9a-f]{48}$'
 OR (proof->>'macSha256') !~ '^[0-9a-f]{64}$'
 OR (proof->>'issuedAt') !~ '^[1-9][0-9]{0,18}$'
 OR (proof->>'expiresAt') !~ '^[1-9][0-9]{0,18}$'
 OR (proof->>'keyVersion') !~ '^[1-9][0-9]{0,9}$'
 THEN RAISE EXCEPTION 'P3_READ_PROOF_FORMAT_INVALID'; END IF;
 FOR who IN SELECT x.name FROM pg_catalog.unnest(ARRAY['proofVersion',
 'actorSubject','sessionId','payloadSha256','issuedAt','expiresAt',
 'nonce','keyVersion','macSha256']) AS x(name) LOOP
 IF pg_catalog.jsonb_typeof(proof->who)<>'string'
 THEN RAISE EXCEPTION 'P3_READ_PROOF_NOT_STRING'; END IF; END LOOP;
 IF (proof->>'issuedAt')::numeric>9223372036854775807
 OR (proof->>'expiresAt')::numeric>9223372036854775807
 OR (proof->>'keyVersion')::numeric>2147483647
 THEN RAISE EXCEPTION 'P3_READ_PROOF_NUMBER_RANGE'; END IF;
 actor:=proof->>'actorSubject';
 issued:=(proof->>'issuedAt')::bigint;expires:=(proof->>'expiresAt')::bigint;
 ver:=(proof->>'keyVersion')::integer;
 now_epoch:=pg_catalog.floor(extract(epoch FROM pg_catalog.clock_timestamp()))::bigint;
 IF issued>now_epoch+30 OR expires<=now_epoch OR expires<=issued OR expires-issued>60
 THEN RAISE EXCEPTION 'P3_READ_PROOF_EXPIRED'; END IF;
 SELECT * INTO secret FROM hft_secret.p3_master_invocation_key key
 WHERE key.key_version=ver;
 IF secret.key_version IS NULL OR secret.revoked_at IS NOT NULL
 OR pg_catalog.clock_timestamp()<secret.not_before OR
 pg_catalog.clock_timestamp()>=secret.not_after
 THEN RAISE EXCEPTION 'P3_READ_SIGNING_KEY_INACTIVE'; END IF;
 expected:=hft_crypto.hmac(hft.p2_length_prefixed_v1(ARRAY[
 'HFT-R1-P3-MASTER-READ-HMAC-V1',actor,proof->>'sessionId',digest,
 proof->>'issuedAt',proof->>'expiresAt',proof->>'nonce',proof->>'keyVersion']),
 secret.key_bytes,'sha256');
 given:=pg_catalog.decode(proof->>'macSha256','hex');
 IF pg_catalog.octet_length(expected)<>32 OR pg_catalog.octet_length(given)<>32
 THEN RAISE EXCEPTION 'P3_READ_MAC_LENGTH_INVALID'; END IF;
 FOR idx IN 0..31 LOOP difference:=difference |
  (pg_catalog.get_byte(expected,idx) # pg_catalog.get_byte(given,idx)); END LOOP;
 IF difference<>0 THEN RAISE EXCEPTION 'P3_READ_MAC_INVALID'; END IF;
 PERFORM 1 FROM hft.posting_session sess
 WHERE sess.session_id=proof->>'sessionId' AND sess.actor_subject=actor
 AND sess.revoked_at IS NULL AND sess.expires_at>pg_catalog.clock_timestamp();
 IF NOT FOUND THEN RAISE EXCEPTION 'P3_READ_SESSION_NOT_ACTIVE'; END IF;
 PERFORM 1 FROM hft.p3_master_actor_grant grant_row
 WHERE grant_row.legal_entity_id=e AND grant_row.site_id=s
 AND grant_row.warehouse_id=w AND grant_row.actor_subject=actor
 AND grant_row.active AND grant_row.may_read
 AND NOT EXISTS (SELECT 1 FROM hft.p3_master_actor_grant_revocation rev
  WHERE rev.legal_entity_id=e AND rev.site_id=s AND rev.warehouse_id=w
   AND rev.actor_subject=actor);
 IF NOT FOUND THEN RAISE EXCEPTION 'P3_READ_PERSISTED_SCOPE_DENIED'; END IF;
 PERFORM 1 FROM hft.warehouse wh JOIN hft.site site
  ON site.legal_entity_id=wh.legal_entity_id AND site.id=wh.site_id
 JOIN hft.legal_entity le ON le.id=wh.legal_entity_id
 WHERE wh.legal_entity_id=e AND wh.site_id=s AND wh.warehouse_id=w
 AND wh.active AND site.active AND le.active;
 IF NOT FOUND THEN RAISE EXCEPTION 'P3_READ_SCOPE_INACTIVE'; END IF;
 IF q->>'intent' IN ('LIST','GET') THEN
  SELECT coalesce(pg_catalog.jsonb_agg(pg_catalog.to_jsonb(t)
   ORDER BY t.record_id),'[]'::jsonb) INTO rows_json
  FROM (SELECT record_id,kind,legal_entity_id,site_id,warehouse_id,
   version,active,master_values AS "values"
   FROM hft.p3_master_read_v1
   WHERE legal_entity_id=e AND kind=q->>'kind'
   AND site_id IN ('',s) AND warehouse_id IN ('',w)
   AND (q->>'intent'<>'GET' OR record_id=q->>'recordId')
   AND (q->>'intent'<>'LIST' OR
     (pg_catalog.strpos(pg_catalog.lower(record_id),pg_catalog.lower(q->>'search'))>0
     OR (q->>'kind' IN('SUPPLIER','ITEM') AND pg_catalog.strpos(pg_catalog.lower(coalesce(master_values->>'legalName',master_values->>'description','')),pg_catalog.lower(q->>'search'))>0)))
   ORDER BY record_id LIMIT 50) t;
 ELSIF q->>'intent'='ITEM_GALLERY' THEN
  -- This separate HFT media schema is governed and deliberately optional
  -- during Employee P3 qualification. It must exist before Item gallery use.
  IF pg_catalog.to_regclass('hft.item_version_photo_coverage_v1') IS NULL
  OR pg_catalog.to_regclass('hft.item_photo_asset') IS NULL
  OR pg_catalog.to_regclass('hft.item_version_photo_link_revocation') IS NULL
  THEN RAISE EXCEPTION 'P3_ITEM_GALLERY_CATALOG_NOT_QUALIFIED'; END IF;
  PERFORM 1 FROM hft.item AS i
  WHERE i.legal_entity_id=e AND i.item_code=q->>'recordId';
  IF NOT FOUND THEN RAISE EXCEPTION 'P3_ITEM_GALLERY_ITEM_NOT_FOUND'; END IF;
  SELECT pg_catalog.count(*) INTO version_count
  FROM hft.item_version_photo_coverage_v1 AS v
  WHERE v.legal_entity_id=e AND v.item_code=q->>'recordId';
  IF version_count=0 THEN RAISE EXCEPTION 'P3_ITEM_VERSION_CENSUS_NOT_VERIFIED'; END IF;
  IF version_count>500 THEN RAISE EXCEPTION 'P3_ITEM_VERSION_CENSUS_TOO_LARGE'; END IF;
  -- Exactly one response record, with ALL product versions (including retired).
  -- Do not truncate a version list and call partial coverage complete.
  SELECT coalesce(pg_catalog.jsonb_agg(
    pg_catalog.jsonb_build_object(
     'versionCode',v.version_code,'state',v.state,
     'linkedCount',v.linked_count,'primaryLinkedCount',v.primary_link_count,
     'approvedCount',v.approved_count,
     'approvedPrimaryCount',v.approved_primary_count,
     'photos',coalesce((
       SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object(
        'mediaId',p.media_id::text,'versionCode',l.version_code,
        'role',l.photo_role,'sha256',p.sha256,'mimeType',p.mime_type,
        'byteSize',p.byte_size,'width',p.width,'height',p.height,
        'storageKey',p.storage_key,'source',p.source,
        'rightsEvidenceSha256',p.rights_evidence_sha256,
        'verification',p.review_state)
        ORDER BY l.photo_role,p.media_id)
       FROM hft.item_version_photo_link AS l
       JOIN hft.item_photo_asset AS p
        ON p.legal_entity_id=l.legal_entity_id AND p.item_code=l.item_code
        AND p.captured_version_code=l.version_code AND p.media_id=l.media_id
       WHERE l.legal_entity_id=v.legal_entity_id AND l.item_code=v.item_code
        AND l.version_code=v.version_code AND l.active
        AND p.review_state='APPROVED'
        AND p.rights_evidence_sha256 IS NOT NULL
        AND p.verified_by IS NOT NULL AND p.verified_at IS NOT NULL
        AND NOT EXISTS(SELECT 1 FROM hft.item_version_photo_link_revocation AS rev
         WHERE rev.legal_entity_id=l.legal_entity_id AND rev.item_code=l.item_code
           AND rev.version_code=l.version_code AND rev.media_id=l.media_id)
      ),'[]'::jsonb))
    ORDER BY v.version_code),'[]'::jsonb)
    INTO version_rows
  FROM hft.item_version_photo_coverage_v1 AS v
  WHERE v.legal_entity_id=e AND v.item_code=q->>'recordId';
  rows_json:=pg_catalog.jsonb_build_array(pg_catalog.jsonb_build_object(
   'legal_entity_id',e,'site_id','','warehouse_id','',
   'kind','ITEM','record_id',q->>'recordId','versions',version_rows));
 ELSIF q->>'intent'='REQUESTS' THEN
  SELECT coalesce(pg_catalog.jsonb_agg(pg_catalog.to_jsonb(t)
   ORDER BY t.requested_at DESC,t.request_id DESC),'[]'::jsonb) INTO rows_json
  FROM (SELECT request_id::text AS request_id,kind,operation,record_id,
   expected_version,state,reason,requested_at,requester_subject,
   legal_entity_id,site_id,warehouse_id,payload_sha256
   FROM hft.p3_master_request_status_v1
   WHERE legal_entity_id=e AND site_id=s AND warehouse_id=w
     AND kind=q->>'kind' AND requester_subject=actor
   ORDER BY requested_at DESC,request_id DESC LIMIT 50) t;
 ELSIF q->>'intent'='REVIEW_QUEUE' THEN
  -- P2 human IDs prevent two login aliases being counted as two people.
  -- A reviewer sees only pending Employee requests they are eligible to
  -- decide, under a currently effective action-specific policy.
  SELECT l.person_id INTO decision_person FROM hft.approval_human_login l
  JOIN hft.approval_human h ON h.legal_entity_id=l.legal_entity_id
  AND h.person_id=l.person_id
  WHERE l.legal_entity_id=e AND l.actor_subject=actor
  AND h.revoked_at IS NULL AND h.valid_from<=pg_catalog.clock_timestamp()
  AND h.valid_until>pg_catalog.clock_timestamp()
  AND NOT EXISTS(SELECT 1 FROM hft.approval_human_revocation hr
    WHERE hr.legal_entity_id=e AND hr.person_id=h.person_id);
  IF decision_person IS NULL THEN RAISE EXCEPTION 'P3_REVIEWER_IDENTITY_NOT_VERIFIED'; END IF;
  SELECT coalesce(pg_catalog.jsonb_agg(pg_catalog.to_jsonb(t)
   ORDER BY t.requested_at DESC,t.request_id DESC),'[]'::jsonb) INTO rows_json
  FROM (
  SELECT r.request_id::text AS request_id,r.legal_entity_id,r.site_id,
   r.warehouse_id,r.kind,r.operation,r.record_id,r.expected_version,
   r.reason,r.requested_at,r.requester_subject,r.payload_sha256,
   r.proposed_values,pol.policy_revision::text AS policy_revision,
   'PENDING_APPROVAL'::text AS state
  FROM hft.p3_master_change_request r
  JOIN hft.approval_human_login maker ON maker.legal_entity_id=r.legal_entity_id
   AND maker.actor_subject=r.requester_subject
  JOIN hft.p3_master_action_policy pol ON pol.legal_entity_id=r.legal_entity_id
   AND pol.site_id=r.site_id AND pol.warehouse_id=r.warehouse_id
   AND pol.kind=r.kind AND pol.operation=r.operation
   AND pol.policy_revision=(SELECT pg_catalog.max(p2.policy_revision)
     FROM hft.p3_master_action_policy p2
     WHERE p2.legal_entity_id=pol.legal_entity_id AND p2.site_id=pol.site_id
     AND p2.warehouse_id=pol.warehouse_id AND p2.kind=pol.kind
     AND p2.operation=pol.operation)
  JOIN hft.p3_master_approver_qualification qual ON
   qual.legal_entity_id=r.legal_entity_id AND qual.site_id=r.site_id
   AND qual.warehouse_id=r.warehouse_id AND qual.kind=r.kind
   AND qual.operation=r.operation AND qual.person_id=decision_person
  WHERE r.legal_entity_id=e AND r.site_id=s AND r.warehouse_id=w
   AND r.kind=q->>'kind' AND maker.person_id<>decision_person
   AND (r.kind='EMPLOYEE' OR (r.kind='SUPPLIER' AND r.operation IN('CREATE','EDIT','ACTIVATE'))
    OR (r.kind='ITEM' AND r.operation IN('CREATE','EDIT') AND r.proposed_values?'description'))
   AND pol.allow_action AND pol.require_independent_person
   AND NOT pol.require_checker
   AND pol.valid_from<=pg_catalog.clock_timestamp()
   AND pol.valid_until>pg_catalog.clock_timestamp()
   AND qual.valid_from<=pg_catalog.clock_timestamp()
   AND qual.valid_until>pg_catalog.clock_timestamp()
   AND NOT EXISTS(SELECT 1 FROM hft.p3_master_qualification_revocation rev
     WHERE rev.legal_entity_id=e AND rev.site_id=s AND rev.warehouse_id=w
       AND rev.person_id=decision_person AND rev.kind=r.kind
       AND rev.operation=r.operation)
   AND NOT EXISTS(SELECT 1 FROM hft.p3_master_decision d
      WHERE d.request_id=r.request_id)
  ORDER BY r.requested_at DESC,r.request_id DESC LIMIT 50
  ) t;
 ELSE RAISE EXCEPTION 'P3_READ_INTENT_DENIED'; END IF;
 RETURN pg_catalog.jsonb_build_object('state','AVAILABLE','records',rows_json);
END $reader$;
RESET ROLE;
SET LOCAL ROLE hft_engineering;
REVOKE CREATE ON SCHEMA hft FROM hft_r1_p3_master_owner;
RESET ROLE;
SET LOCAL ROLE hft_r1_p3_employee_bridge_owner;
CREATE OR REPLACE FUNCTION hft_p3_employee.execute_v1(mode text,p jsonb,proof jsonb,a jsonb,mac text) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER VOLATILE SET search_path=pg_catalog,pg_temp AS $bridge$
DECLARE
 action text:=CASE WHEN mode='OPEN_READ' THEN 'READ' ELSE mode END;
 e text:=a->>'legalEntityId';s text:=a->>'siteId';w text:=p->>'warehouseId';
 actor text:=a->>'subject';employee text:=a->>'employeeId';person text:=a->>'personId';
 master_kind text:=CASE WHEN mode='DECIDE' AND p->>'decisionVersion'='HFT-R1-P3-EMPLOYEE-DECISION-V1' THEN 'EMPLOYEE' ELSE p->>'kind' END;
 module_name text; pending_op text;
 sk bytea;expected bytea;given bytea;digest text;protocol text;field text;
 issued bigint;expires bigint;session_exp bigint;now_epoch bigint;keyver integer;i integer;diff integer:=0;
 ctx jsonb;required_perm text;session_key text;target hft.employee%ROWTYPE;mapping record;n integer;
BEGIN
 IF session_user<>'hft_r1_p3_employee_np_login' OR NOT pg_has_role(session_user,'hft_r1_p3_master_runtime','MEMBER')
 OR pg_has_role(session_user,'hft_r1_p3_master_runtime','SET') OR pg_has_role(session_user,'hft_r1_p3_master_runtime','USAGE')
 OR mode NOT IN('READ','OPEN_READ','SUBMIT','DECIDE','BIND')
 OR (mode='READ' AND (current_setting('transaction_read_only')<>'on' OR current_setting('transaction_isolation')<>'repeatable read'))
 OR (mode<>'READ' AND (current_setting('transaction_read_only')<>'off' OR current_setting('transaction_isolation')<>'serializable'))
 OR NOT EXISTS(SELECT 1 FROM pg_locks WHERE locktype='advisory' AND pid=pg_backend_pid() AND database=(SELECT oid FROM pg_database WHERE datname=current_database())
  AND classid=1212568624::oid AND objid=77::oid AND objsubid=2 AND granted AND (CASE WHEN execute_v1.mode='READ' THEN pg_locks.mode IN('ShareLock','ExclusiveLock') ELSE pg_locks.mode='ExclusiveLock' END))
 THEN RAISE EXCEPTION 'HF111_RUNTIME_FENCE_DENIED' USING ERRCODE='42501'; END IF;
 IF jsonb_typeof(a) IS DISTINCT FROM 'object' OR (SELECT count(*) FROM jsonb_object_keys(a))<>9
 OR jsonb_typeof(proof) IS DISTINCT FROM 'object' OR (SELECT count(*) FROM jsonb_object_keys(proof))<>9
 OR jsonb_typeof(p) IS DISTINCT FROM 'object' OR mac IS NULL OR mac!~'^[0-9a-f]{64}$'
 THEN RAISE EXCEPTION 'HF111_ENVELOPE_DENIED'; END IF;
 FOREACH field IN ARRAY ARRAY['legalEntityId','siteId','employeeId','subject','personId','loginVersion','employeeVersion','sessionId','expiresAt'] LOOP
  IF jsonb_typeof(a->field) IS DISTINCT FROM 'string' THEN RAISE EXCEPTION 'HF111_ENVELOPE_DENIED'; END IF;
 END LOOP;
 FOREACH field IN ARRAY ARRAY['proofVersion','actorSubject','sessionId','payloadSha256','issuedAt','expiresAt','nonce','keyVersion','macSha256'] LOOP
  IF jsonb_typeof(proof->field) IS DISTINCT FROM 'string' THEN RAISE EXCEPTION 'HF111_ENVELOPE_DENIED'; END IF;
 END LOOP;
 FOREACH field IN ARRAY ARRAY['legalEntityId','siteId','employeeId','subject','personId'] LOOP
  IF a->>field!~'^[A-Za-z0-9][A-Za-z0-9._:-]{1,127}$' THEN RAISE EXCEPTION 'HF111_ENVELOPE_DENIED'; END IF;
 END LOOP;
 IF e IS DISTINCT FROM p->>'legalEntityId' OR s IS DISTINCT FROM p->>'siteId' OR w IS NULL
 OR a->>'loginVersion'!~'^[1-9][0-9]{0,15}$' OR a->>'employeeVersion'!~'^[1-9][0-9]{0,15}$'
 OR a->>'sessionId'!~'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'
 OR a->>'expiresAt'!~'^[1-9][0-9]{0,11}$' OR proof->>'issuedAt'!~'^[1-9][0-9]{0,11}$' OR proof->>'expiresAt'!~'^[1-9][0-9]{0,11}$'
 OR proof->>'keyVersion'!~'^[1-9][0-9]{0,8}$' OR proof->>'nonce'!~'^[0-9a-f]{48}$'
 OR proof->>'macSha256'!~'^[0-9a-f]{64}$' OR proof->>'payloadSha256'!~'^[0-9a-f]{64}$'
 OR proof->>'actorSubject' IS DISTINCT FROM actor OR proof->>'sessionId' IS DISTINCT FROM 'HF111-P3-'||(a->>'sessionId')
 OR (master_kind='EMPLOYEE' AND action<>'READ' AND p->>'recordId'=employee)
 THEN RAISE EXCEPTION 'HF111_SCOPE_OR_SELF_CHANGE_DENIED' USING ERRCODE='42501'; END IF;
 IF master_kind IS NULL OR master_kind NOT IN('EMPLOYEE','ITEM','SUPPLIER')
 THEN RAISE EXCEPTION 'HF112_KIND_DENIED'; END IF;
 module_name:=CASE master_kind WHEN 'EMPLOYEE' THEN 'EMPLOYEES' WHEN 'ITEM' THEN 'ITEMS' ELSE 'SUPPLIERS' END;
 IF action='SUBMIT' THEN
  IF p->>'operation' NOT IN('CREATE','EDIT','ACTIVATE')
   OR (master_kind='ITEM' AND (p->>'operation' NOT IN('CREATE','EDIT') OR p->>'contractVersion'<>'HFT-R1-P3-ITEM-DESCRIPTION-V2'))
  THEN RAISE EXCEPTION 'HF112_MASTER_ACTION_DENIED'; END IF;
  digest:=hft.p3_master_digest_v1(p);protocol:='HFT-R1-P3-MASTER-HMAC-V1';
  required_perm:='module.'||module_name||CASE WHEN p->>'operation'='CREATE' THEN '.create' ELSE '.update' END;
 ELSIF action='DECIDE' THEN
  IF master_kind='EMPLOYEE' THEN
   digest:=hft.p3_employee_decision_digest_v1(p);protocol:='HFT-R1-P3-EMPLOYEE-DECISION-HMAC-V1';
  ELSE
   digest:=hft.p3_nonemployee_decision_digest_v1(p);protocol:='HFT-R1-P3-NONEMPLOYEE-DECISION-HMAC-V1';
  END IF;
  required_perm:='module.'||module_name||'.update';
 ELSIF action='READ' THEN
  IF p->>'intent' NOT IN('LIST','GET','REQUESTS','REVIEW_QUEUE') THEN RAISE EXCEPTION 'HF112_MASTER_ACTION_DENIED'; END IF;
  digest:=hft.p3_master_read_digest_v1(p);protocol:='HFT-R1-P3-MASTER-READ-HMAC-V1';required_perm:='module.'||module_name||'.read';
 ELSE
  IF master_kind<>'EMPLOYEE' THEN RAISE EXCEPTION 'HF112_MASTER_ACTION_DENIED'; END IF;
  IF (SELECT count(*) FROM jsonb_object_keys(p))<>8 THEN RAISE EXCEPTION 'HF111_INPUT_DENIED'; END IF;
  FOREACH field IN ARRAY ARRAY['requestId','kind','legalEntityId','siteId','warehouseId','recordId','expectedVersion','reason'] LOOP
   IF jsonb_typeof(p->field) IS DISTINCT FROM 'string' THEN RAISE EXCEPTION 'HF111_INPUT_DENIED'; END IF;
  END LOOP;
  IF p->>'kind'<>'EMPLOYEE' OR p->>'requestId'!~'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'
  OR p->>'recordId'!~'^[A-Z0-9][A-Z0-9._-]{1,63}$' OR p->>'expectedVersion'!~'^[1-9][0-9]{0,14}$'
  OR length(p->>'reason') NOT BETWEEN 8 AND 300 OR p->>'reason'<>btrim(p->>'reason') OR p->>'reason'~'[[:cntrl:]]'
  THEN RAISE EXCEPTION 'HF111_INPUT_DENIED'; END IF;
  digest:=encode(hft_crypto.digest(hft.p2_length_prefixed_v1(ARRAY['HFT-R1-P3-EMPLOYEE-BIND-V1',p->>'requestId',p->>'kind',e,s,w,p->>'recordId',p->>'expectedVersion',p->>'reason']),'sha256'),'hex');
  protocol:='HFT-R1-P3-EMPLOYEE-BIND-HMAC-V1';required_perm:='module.EMPLOYEES.update';
 END IF;
 IF proof->>'proofVersion' IS DISTINCT FROM protocol OR proof->>'payloadSha256' IS DISTINCT FROM digest THEN RAISE EXCEPTION 'HF111_PROOF_BINDING_DENIED'; END IF;
 now_epoch:=floor(extract(epoch FROM clock_timestamp()))::bigint;
 issued:=(proof->>'issuedAt')::bigint;expires:=(proof->>'expiresAt')::bigint;session_exp:=(a->>'expiresAt')::bigint;keyver:=(proof->>'keyVersion')::integer;
 IF issued>now_epoch+30 OR expires<=now_epoch OR expires<=issued OR expires-issued>35 OR expires>session_exp OR session_exp>now_epoch+630
 THEN RAISE EXCEPTION 'HF111_PROOF_EXPIRED'; END IF;
 IF action='DECIDE' THEN
  SELECT key_bytes INTO sk FROM hft_secret.p3_master_decision_key k WHERE k.key_version=keyver AND k.revoked_at IS NULL AND clock_timestamp()>=k.not_before AND clock_timestamp()<k.not_after;
 ELSE
  SELECT key_bytes INTO sk FROM hft_secret.p3_master_invocation_key k WHERE k.key_version=keyver AND k.revoked_at IS NULL AND clock_timestamp()>=k.not_before AND clock_timestamp()<k.not_after;
 END IF;
 IF sk IS NULL THEN RAISE EXCEPTION 'HF111_SIGNER_DENIED'; END IF;
 expected:=hft_crypto.hmac(hft.p2_length_prefixed_v1(ARRAY[protocol,actor,proof->>'sessionId',digest,proof->>'issuedAt',proof->>'expiresAt',proof->>'nonce',proof->>'keyVersion']),sk,'sha256');
 given:=decode(proof->>'macSha256','hex');
 FOR i IN 0..31 LOOP diff:=diff|(get_byte(expected,i)#get_byte(given,i)); END LOOP;
 expected:=hft_crypto.hmac(hft.p2_length_prefixed_v1(ARRAY['HFT-R1-HF111-EMPLOYEE-P3-SESSION-V1',action,e,s,employee,actor,person,a->>'loginVersion',a->>'employeeVersion',a->>'sessionId',a->>'expiresAt',
 protocol,actor,proof->>'sessionId',digest,proof->>'issuedAt',proof->>'expiresAt',proof->>'nonce',proof->>'keyVersion',proof->>'macSha256']),sk,'sha256');
 given:=decode(mac,'hex');
 FOR i IN 0..31 LOOP diff:=diff|(get_byte(expected,i)#get_byte(given,i)); END LOOP;
 IF diff<>0 THEN RAISE EXCEPTION 'HF111_SESSION_MAC_DENIED' USING ERRCODE='42501'; END IF;
 ctx:=hft_employee_login.employee_login_context_v1(e,employee,actor,person,(a->>'loginVersion')::bigint,(a->>'employeeVersion')::bigint);
 IF ctx->>'siteId' IS DISTINCT FROM s OR NOT EXISTS(
  SELECT 1 FROM jsonb_array_elements(ctx->'assignments') AS ass CROSS JOIN LATERAL jsonb_array_elements(ass->'periods') AS period
  WHERE ass->>'employeeId'=employee AND ass->'scope'->>'legalEntityId'=e AND ass->'scope'->>'siteId'=s AND ass->'scope'->>'warehouseId'=w
  AND (period->>'from')::timestamptz<=clock_timestamp() AND (period->>'to' IS NULL OR (period->>'to')::timestamptz>clock_timestamp())
  AND (period->'roles' @> '["OWNER_ADMIN"]'::jsonb OR (action<>'BIND' AND period->'modulePermissions' @> jsonb_build_array(required_perm) AND period->'modulePermissions' @> jsonb_build_array('module.'||module_name||'.read'))))
 THEN RAISE EXCEPTION 'HF111_CURRENT_ROLE_SCOPE_DENIED' USING ERRCODE='42501'; END IF;
 IF NOT EXISTS(SELECT 1 FROM hft.approval_human_login l JOIN hft.approval_human h USING(legal_entity_id,person_id)
  JOIN hft.employee_person_link link USING(legal_entity_id,person_id)
  WHERE l.legal_entity_id=e AND l.actor_subject=actor AND l.person_id=person AND link.employee_id=employee
  AND h.revoked_at IS NULL AND clock_timestamp()>=h.valid_from AND clock_timestamp()<h.valid_until AND clock_timestamp()>=link.valid_from AND clock_timestamp()<link.valid_until
  AND NOT EXISTS(SELECT 1 FROM hft.approval_human_revocation rev WHERE rev.legal_entity_id=e AND rev.person_id=person)
  AND NOT EXISTS(SELECT 1 FROM hft.employee_person_link_revocation rev WHERE rev.legal_entity_id=e AND rev.employee_id=employee))
 THEN RAISE EXCEPTION 'HF111_CANONICAL_PERSON_NOT_ADMITTED' USING ERRCODE='42501'; END IF;
 IF NOT EXISTS(SELECT 1 FROM hft.p3_master_actor_grant g WHERE g.legal_entity_id=e AND g.site_id=s AND g.warehouse_id=w AND g.actor_subject=actor AND g.active AND g.may_read
  AND (action NOT IN('SUBMIT','BIND') OR g.may_submit)
  AND NOT EXISTS(SELECT 1 FROM hft.p3_master_actor_grant_revocation rev WHERE rev.legal_entity_id=e AND rev.site_id=s AND rev.warehouse_id=w AND rev.actor_subject=actor))
 THEN RAISE EXCEPTION 'HF111_P3_SCOPE_DENIED' USING ERRCODE='42501'; END IF;
 session_key:=proof->>'sessionId';
 IF mode<>'READ' THEN
  INSERT INTO hft.posting_session(session_id,actor_subject,expires_at) VALUES(session_key,actor,to_timestamp(session_exp)) ON CONFLICT(session_id) DO NOTHING;
 END IF;
 IF NOT EXISTS(SELECT 1 FROM hft.posting_session ps WHERE ps.session_id=session_key AND ps.actor_subject=actor AND ps.expires_at=to_timestamp(session_exp) AND ps.revoked_at IS NULL AND ps.expires_at>clock_timestamp())
 THEN RAISE EXCEPTION 'HF111_SESSION_REVOKED_OR_CONFLICT' USING ERRCODE='42501'; END IF;
 IF mode='OPEN_READ' THEN RETURN jsonb_build_object('state','SESSION_ADMITTED'); END IF;
 IF action='READ' THEN RETURN hft.p3_read_masters_v1(p,proof); END IF;
 IF action='SUBMIT' THEN
  -- This slice admits description edits only; preserve existing literal UOM
  -- and tracking type. The original P3 compare-and-set still binds revision.
  IF master_kind='ITEM' AND p->>'operation'='EDIT' AND NOT EXISTS(
   SELECT 1 FROM hft.item i WHERE i.legal_entity_id=e AND i.item_code=p->>'recordId' AND i.version::text=p->>'expectedVersion'
   AND i.uom COLLATE "C"=(p->'values'->>'uom') COLLATE "C" AND i.control_type=p->'values'->>'controlType')
  THEN RAISE EXCEPTION 'HF112_ITEM_DESCRIPTION_ONLY'; END IF;
  RETURN jsonb_build_object('state','PENDING_APPROVAL','requestId',hft.p3_submit_master_change_v1(p,proof)::text);
 END IF;
 IF action='DECIDE' THEN
  IF master_kind='EMPLOYEE' THEN RETURN hft.p3_decide_apply_employee_v1(p,proof); END IF;
  SELECT r.operation INTO pending_op FROM hft.p3_master_change_request r WHERE r.request_id=(p->>'requestId')::uuid
   AND r.legal_entity_id=e AND r.site_id=s AND r.warehouse_id=w AND r.kind=master_kind AND r.record_id=p->>'recordId'
   AND r.expected_version::text=p->>'expectedVersion' AND r.payload_sha256=p->>'requestPayloadSha256'
   AND (master_kind<>'ITEM' OR (r.proposed_values?'description' AND (r.operation='CREATE' OR EXISTS(
    SELECT 1 FROM hft.item i WHERE i.legal_entity_id=e AND i.item_code=r.record_id AND i.version=r.expected_version
    AND i.uom COLLATE "C"=(r.proposed_values->>'uom') COLLATE "C" AND i.control_type=r.proposed_values->>'controlType'))));
  IF pending_op IS NULL OR pending_op NOT IN('CREATE','EDIT','ACTIVATE') OR (master_kind='ITEM' AND pending_op NOT IN('CREATE','EDIT'))
  THEN RAISE EXCEPTION 'HF112_MASTER_ACTION_DENIED'; END IF;
  RETURN hft.p3_decide_apply_nonemployee_v1(p,proof);
 END IF;
 -- Bind only already independently enrolled person evidence to an active,
 -- exact-revision employee. No subject/person/email/roles supplied by caller.
 SELECT * INTO target FROM hft.employee t WHERE t.legal_entity_id=e AND t.site_id=s AND t.employee_id=p->>'recordId' AND t.active AND t.version::text=p->>'expectedVersion';
 IF target.employee_id IS NULL OR NOT EXISTS(SELECT 1 FROM hft.employee_revision rev WHERE rev.legal_entity_id=e AND rev.employee_id=target.employee_id AND rev.version=target.version)
 THEN RAISE EXCEPTION 'HF111_TARGET_REVISION_DENIED'; END IF;
 SELECT count(*) INTO n FROM hft.employee_person_link link JOIN hft.approval_human h USING(legal_entity_id,person_id) JOIN hft.approval_human_login l USING(legal_entity_id,person_id)
 WHERE link.legal_entity_id=e AND link.employee_id=target.employee_id AND clock_timestamp()>=link.valid_from AND clock_timestamp()<link.valid_until
 AND h.revoked_at IS NULL AND clock_timestamp()>=h.valid_from AND clock_timestamp()<h.valid_until
 AND NOT EXISTS(SELECT 1 FROM hft.employee_person_link_revocation rev WHERE rev.legal_entity_id=e AND rev.employee_id=target.employee_id)
 AND NOT EXISTS(SELECT 1 FROM hft.approval_human_revocation rev WHERE rev.legal_entity_id=e AND rev.person_id=link.person_id);
 IF n<>1 THEN RAISE EXCEPTION 'HF111_TARGET_PERSON_EVIDENCE_REQUIRED'; END IF;
 SELECT link.person_id,l.actor_subject,link.identity_evidence_sha256 INTO STRICT mapping FROM hft.employee_person_link link JOIN hft.approval_human_login l USING(legal_entity_id,person_id)
 WHERE link.legal_entity_id=e AND link.employee_id=target.employee_id;
 IF mapping.person_id=person OR mapping.actor_subject=actor OR mapping.identity_evidence_sha256=repeat('0',64)
 OR EXISTS(SELECT 1 FROM hft_app_roles.identity_binding b WHERE b.person_id=mapping.person_id OR (b.legal_entity_id=e AND (b.employee_id=target.employee_id OR b.subject=mapping.actor_subject)))
 THEN RAISE EXCEPTION 'HF111_DUPLICATE_OR_SELF_BINDING_DENIED'; END IF;
 INSERT INTO hft_app_roles.identity_binding(subject,legal_entity_id,employee_id,person_id,active) VALUES(mapping.actor_subject,e,target.employee_id,mapping.person_id,true);
 INSERT INTO hft_p3_employee.binding_event(request_id,legal_entity_id,employee_id,employee_version,person_id,subject,actor_subject,actor_person_id,source_evidence_sha256,request_sha256,reason)
 VALUES((p->>'requestId')::uuid,e,target.employee_id,target.version,mapping.person_id,mapping.actor_subject,actor,person,mapping.identity_evidence_sha256,digest,p->>'reason');
 RETURN jsonb_build_object('state','BINDING_VERIFIED','employeeId',target.employee_id,'version',target.version::text,'emailRegistrationRequired',true,'rolesGranted',false);
END $bridge$;
RESET ROLE;
SET LOCAL ROLE hft_engineering;
CREATE FUNCTION hft.hf109_lock_column_guard_v1() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog,pg_temp AS $lock_guard$
BEGIN
 IF TG_OP<>'UPDATE' OR TG_LEVEL<>'STATEMENT' OR TG_WHEN<>'BEFORE'
 OR TG_RELID NOT IN('hft.p3_master_change_request'::regclass,'hft.p3_master_action_policy'::regclass,'hft.warehouse'::regclass,'hft.site'::regclass,'hft.legal_entity'::regclass,'hft.posting_session'::regclass,'hft_secret.p3_master_decision_key'::regclass)
 THEN RAISE EXCEPTION 'HF109_LOCK_TRIGGER_CONTEXT_DENIED'; END IF;
 IF current_user IN('hft_r1_posting_owner','hft_r1_p3_master_owner')
 THEN RAISE EXCEPTION 'HF109_LOCK_COLUMN_MUTATION_DENIED' USING ERRCODE='42501'; END IF;
 RETURN NULL;
END $lock_guard$;
REVOKE ALL ON FUNCTION hft.hf109_lock_column_guard_v1() FROM PUBLIC,hft_r1_p3_master_owner,hft_r1_posting_owner,hft_r1_p3_master_runtime,hft_r1_p3_employee_np_login;
GRANT USAGE ON SCHEMA hft TO hft_r1_posting_owner;
GRANT EXECUTE ON FUNCTION hft.hf109_lock_column_guard_v1() TO hft_r1_posting_owner;
CREATE TRIGGER hf109_lock_column_guard BEFORE UPDATE OF request_id ON hft.p3_master_change_request FOR EACH STATEMENT EXECUTE FUNCTION hft.hf109_lock_column_guard_v1();
ALTER TABLE hft.p3_master_change_request ENABLE ALWAYS TRIGGER hf109_lock_column_guard;
GRANT UPDATE(request_id) ON hft.p3_master_change_request TO hft_r1_p3_master_owner;
CREATE TRIGGER hf109_lock_column_guard BEFORE UPDATE OF policy_revision ON hft.p3_master_action_policy FOR EACH STATEMENT EXECUTE FUNCTION hft.hf109_lock_column_guard_v1();
ALTER TABLE hft.p3_master_action_policy ENABLE ALWAYS TRIGGER hf109_lock_column_guard;
GRANT UPDATE(policy_revision) ON hft.p3_master_action_policy TO hft_r1_p3_master_owner;
CREATE TRIGGER hf109_lock_column_guard BEFORE UPDATE OF warehouse_id ON hft.warehouse FOR EACH STATEMENT EXECUTE FUNCTION hft.hf109_lock_column_guard_v1();
ALTER TABLE hft.warehouse ENABLE ALWAYS TRIGGER hf109_lock_column_guard;
GRANT UPDATE(warehouse_id) ON hft.warehouse TO hft_r1_p3_master_owner;
CREATE TRIGGER hf109_lock_column_guard BEFORE UPDATE OF id ON hft.site FOR EACH STATEMENT EXECUTE FUNCTION hft.hf109_lock_column_guard_v1();
ALTER TABLE hft.site ENABLE ALWAYS TRIGGER hf109_lock_column_guard;
GRANT UPDATE(id) ON hft.site TO hft_r1_p3_master_owner;
CREATE TRIGGER hf109_lock_column_guard BEFORE UPDATE OF id ON hft.legal_entity FOR EACH STATEMENT EXECUTE FUNCTION hft.hf109_lock_column_guard_v1();
ALTER TABLE hft.legal_entity ENABLE ALWAYS TRIGGER hf109_lock_column_guard;
GRANT UPDATE(id) ON hft.legal_entity TO hft_r1_p3_master_owner;
CREATE TRIGGER hf109_lock_column_guard BEFORE UPDATE OF session_id ON hft.posting_session FOR EACH STATEMENT EXECUTE FUNCTION hft.hf109_lock_column_guard_v1();
ALTER TABLE hft.posting_session ENABLE ALWAYS TRIGGER hf109_lock_column_guard;
GRANT UPDATE(session_id) ON hft.posting_session TO hft_r1_p3_master_owner;
RESET ROLE;
SET LOCAL ROLE hft_r1_posting_owner;
CREATE TRIGGER hf109_lock_column_guard BEFORE UPDATE OF key_version ON hft_secret.p3_master_decision_key FOR EACH STATEMENT EXECUTE FUNCTION hft.hf109_lock_column_guard_v1();
ALTER TABLE hft_secret.p3_master_decision_key ENABLE ALWAYS TRIGGER hf109_lock_column_guard;
GRANT UPDATE(key_version) ON hft_secret.p3_master_decision_key TO hft_r1_p3_master_owner;
RESET ROLE;
SET LOCAL ROLE hft_engineering;
REVOKE EXECUTE ON FUNCTION hft.hf109_lock_column_guard_v1() FROM hft_r1_posting_owner;
REVOKE USAGE ON SCHEMA hft FROM hft_r1_posting_owner;
RESET ROLE;
GRANT hft_r1_crypto_adapter_owner TO hft_r1_retained_masters_np077_owner WITH ADMIN FALSE, INHERIT FALSE, SET TRUE GRANTED BY CURRENT_USER;
SET LOCAL ROLE hft_r1_crypto_adapter_owner;
REVOKE EXECUTE ON FUNCTION hft_crypto.digest(bytea,text),hft_crypto.hmac(bytea,bytea,text) FROM hft_engineering;
REVOKE USAGE ON SCHEMA hft_crypto FROM hft_engineering;
RESET ROLE;
REVOKE hft_r1_crypto_adapter_owner FROM hft_r1_retained_masters_np077_owner GRANTED BY CURRENT_USER;
REVOKE CREATE ON DATABASE hft_r1_retained_masters_np077 FROM hft_r1_posting_owner,hft_r1_p3_employee_bridge_owner;
REVOKE hft_engineering,hft_r1_roles_owner,hft_r1_employee_login_owner,hft_r1_p3_master_owner,hft_r1_posting_owner,hft_r1_p3_employee_bridge_owner FROM hft_r1_retained_masters_np077_owner GRANTED BY CURRENT_USER;
SELECT set_config('hft.hf111_observed_native_sha256',native_sha256,true) FROM (SELECT encode(sha256(convert_to(coalesce(jsonb_agg(jsonb_build_array(
 p.proname,oidvectortypes(p.proargtypes),pg_get_function_result(p.oid),pg_get_userbyid(p.proowner),
 l.lanname,p.prokind,p.provolatile,p.proparallel,p.proisstrict,p.prosecdef,p.proleakproof,
 p.prosrc,p.probin,p.proconfig,p.proretset,p.pronargdefaults,p.provariadic<>0,
 coalesce(p.proacl::text,'')) ORDER BY p.proname COLLATE "C",oidvectortypes(p.proargtypes) COLLATE "C"),'[]'::jsonb)::text,'UTF8')),'hex') AS native_sha256
 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace JOIN pg_language l ON l.oid=p.prolang
 WHERE n.nspname='hft_crypto_native') q;
SELECT set_config('hft.hf111_observed_secret_sha256',secret_sha256,true) FROM (SELECT encode(sha256(convert_to(coalesce(jsonb_agg(jsonb_build_array(
 c.relname,c.relkind,pg_get_userbyid(c.relowner),coalesce(c.relacl::text,''),c.relrowsecurity,c.relforcerowsecurity,
 (SELECT coalesce(jsonb_agg(jsonb_build_array(a.attname,format_type(a.atttypid,a.atttypmod),a.attnotnull,a.attidentity,a.attgenerated,coalesce(a.attacl::text,''),pg_get_expr(ad.adbin,ad.adrelid)) ORDER BY a.attnum),'[]'::jsonb)
  FROM pg_attribute a LEFT JOIN pg_attrdef ad ON ad.adrelid=a.attrelid AND ad.adnum=a.attnum WHERE a.attrelid=c.oid AND a.attnum>0 AND NOT a.attisdropped),
 (SELECT coalesce(jsonb_agg(jsonb_build_array(k.conname,pg_get_constraintdef(k.oid,false),k.convalidated,k.condeferrable,k.condeferred) ORDER BY k.conname COLLATE "C"),'[]'::jsonb) FROM pg_constraint k WHERE k.conrelid=c.oid)
 ) ORDER BY c.relname COLLATE "C"),'[]'::jsonb)::text,'UTF8')),'hex') AS secret_sha256
 FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname='hft_secret' AND c.relkind IN('r','p','v','m','f','S')) q;
DO $hf111_post$ DECLARE t record; nn bigint; dd text; BEGIN
 IF current_setting('hft.hf111_mode')='retained' AND (current_setting('hft.hf111_native_sha256',true) IS DISTINCT FROM current_setting('hft.hf111_observed_native_sha256') OR current_setting('hft.hf111_secret_sha256',true) IS DISTINCT FROM current_setting('hft.hf111_observed_secret_sha256')) THEN RAISE EXCEPTION 'HF111_PIN_DRIFT'; END IF;
 IF NOT EXISTS(WITH hf_provider_roles AS (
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
 ),
 hf_native_pin AS (SELECT encode(sha256(convert_to(coalesce(jsonb_agg(jsonb_build_array(
 p.proname,oidvectortypes(p.proargtypes),pg_get_function_result(p.oid),pg_get_userbyid(p.proowner),
 l.lanname,p.prokind,p.provolatile,p.proparallel,p.proisstrict,p.prosecdef,p.proleakproof,
 p.prosrc,p.probin,p.proconfig,p.proretset,p.pronargdefaults,p.provariadic<>0,
 coalesce(p.proacl::text,'')) ORDER BY p.proname COLLATE "C",oidvectortypes(p.proargtypes) COLLATE "C"),'[]'::jsonb)::text,'UTF8')),'hex') AS native_sha256
 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace JOIN pg_language l ON l.oid=p.prolang
 WHERE n.nspname='hft_crypto_native'),
 hf_secret_pin AS (SELECT encode(sha256(convert_to(coalesce(jsonb_agg(jsonb_build_array(
 c.relname,c.relkind,pg_get_userbyid(c.relowner),coalesce(c.relacl::text,''),c.relrowsecurity,c.relforcerowsecurity,
 (SELECT coalesce(jsonb_agg(jsonb_build_array(a.attname,format_type(a.atttypid,a.atttypmod),a.attnotnull,a.attidentity,a.attgenerated,coalesce(a.attacl::text,''),pg_get_expr(ad.adbin,ad.adrelid)) ORDER BY a.attnum),'[]'::jsonb)
  FROM pg_attribute a LEFT JOIN pg_attrdef ad ON ad.adrelid=a.attrelid AND ad.adnum=a.attnum WHERE a.attrelid=c.oid AND a.attnum>0 AND NOT a.attisdropped),
 (SELECT coalesce(jsonb_agg(jsonb_build_array(k.conname,pg_get_constraintdef(k.oid,false),k.convalidated,k.condeferrable,k.condeferred) ORDER BY k.conname COLLATE "C"),'[]'::jsonb) FROM pg_constraint k WHERE k.conrelid=c.oid)
 ) ORDER BY c.relname COLLATE "C"),'[]'::jsonb)::text,'UTF8')),'hex') AS secret_sha256
 FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname='hft_secret' AND c.relkind IN('r','p','v','m','f','S')),
 hf_capsule AS (
 SELECT CASE
 WHEN NOT EXISTS(SELECT 1 FROM pg_namespace WHERE nspname='hft_crypto_native')
  AND NOT EXISTS(SELECT 1 FROM pg_roles WHERE rolname='hft_r1_crypto_adapter_owner')
 THEN true
 ELSE EXISTS(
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
  AND np.native_sha256=current_setting('hft.hf111_observed_native_sha256')
  AND NOT EXISTS(SELECT 1 FROM pg_catalog.pg_auth_members m
  WHERE (m.member=a.oid OR m.roleid=a.oid OR m.grantor=a.oid)
  AND NOT(m.roleid=a.oid AND m.admin_option AND NOT m.inherit_option AND NOT m.set_option
   AND EXISTS(SELECT 1 FROM pg_roles i JOIN pg_database db ON db.datdba=i.oid WHERE i.oid=m.member
    AND db.datname=current_database() AND i.rolname='hft_r1_retained_masters_np077_owner' AND i.rolcreaterole AND i.rolcanlogin AND NOT i.rolsuper)
   AND EXISTS(SELECT 1 FROM pg_roles g WHERE g.oid=m.grantor AND g.rolname='cloud_admin' AND g.rolsuper)))
 AND NOT EXISTS(SELECT 1 FROM pg_roles u WHERE NOT u.rolsuper AND u.oid<>a.oid
  AND (pg_has_role(u.oid,a.oid,'SET') OR pg_has_role(u.oid,a.oid,'USAGE')
   OR (pg_has_role(u.oid,a.oid,'MEMBER WITH ADMIN OPTION') AND u.rolname<>'hft_r1_retained_masters_np077_owner')))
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
  AND (SELECT count(*) FROM pg_roles z WHERE z.rolname IN('hft_r1_p3_master_owner','hft_r1_p3_employee_bridge_owner')
   AND NOT(z.rolcanlogin OR z.rolinherit OR z.rolsuper OR z.rolcreatedb OR z.rolcreaterole OR z.rolreplication OR z.rolbypassrls)
   AND NOT EXISTS(SELECT 1 FROM pg_catalog.pg_auth_members m
  WHERE (m.member=z.oid OR m.roleid=z.oid OR m.grantor=z.oid)
  AND NOT(m.roleid=z.oid AND m.admin_option AND NOT m.inherit_option AND NOT m.set_option
   AND EXISTS(SELECT 1 FROM pg_roles i JOIN pg_database db ON db.datdba=i.oid WHERE i.oid=m.member
    AND db.datname=current_database() AND i.rolname='hft_r1_retained_masters_np077_owner' AND i.rolcreaterole AND i.rolcanlogin AND NOT i.rolsuper)
   AND EXISTS(SELECT 1 FROM pg_roles g WHERE g.oid=m.grantor AND g.rolname='cloud_admin' AND g.rolsuper)))
 AND NOT EXISTS(SELECT 1 FROM pg_roles u WHERE NOT u.rolsuper AND u.oid<>z.oid
  AND (pg_has_role(u.oid,z.oid,'SET') OR pg_has_role(u.oid,z.oid,'USAGE')
   OR (pg_has_role(u.oid,z.oid,'MEMBER WITH ADMIN OPTION') AND u.rolname<>'hft_r1_retained_masters_np077_owner')))
   AND has_schema_privilege(z.oid,box.oid,'USAGE') AND NOT has_schema_privilege(z.oid,box.oid,'CREATE,USAGE WITH GRANT OPTION'))=2
  AND NOT EXISTS(SELECT 1 FROM aclexplode(coalesce(box.nspacl,acldefault('n',box.nspowner))) c LEFT JOIN pg_roles z ON z.oid=c.grantee
   WHERE c.grantee<>a.oid AND (z.rolname IS NULL OR z.rolname NOT IN('hft_r1_p3_master_owner','hft_r1_p3_employee_bridge_owner') OR c.is_grantable OR c.privilege_type<>'USAGE' OR c.grantor<>a.oid))
  AND NOT EXISTS(SELECT 1 FROM pg_roles z WHERE NOT z.rolsuper AND z.oid<>a.oid AND z.rolname NOT IN('hft_r1_p3_master_owner','hft_r1_p3_employee_bridge_owner') AND z.oid NOT IN(SELECT oid FROM hf_provider_roles) AND z.oid<>i.oid AND has_schema_privilege(z.oid,box.oid,'USAGE,CREATE'))
  AND NOT EXISTS(SELECT 1 FROM pg_proc f JOIN pg_language l ON l.oid=f.prolang WHERE f.pronamespace=box.oid AND NOT (
   f.proowner=a.oid AND f.prokind='f' AND f.prosecdef AND f.proisstrict AND f.provolatile='i' AND NOT f.proretset AND NOT f.proleakproof
   AND f.pronargdefaults=0 AND f.provariadic=0 AND f.prorettype='bytea'::regtype AND l.lanname='plpgsql'
   AND f.proconfig=ARRAY['search_path=pg_catalog, pg_temp']
   AND ((f.proname='digest' AND oidvectortypes(f.proargtypes)='bytea, text' AND f.prosrc=$hf_digest$ BEGIN IF algorithm IS DISTINCT FROM 'sha256' THEN RAISE EXCEPTION 'HF111_CRYPTO_ALGORITHM_DENIED' USING ERRCODE='22023'; END IF; RETURN hft_crypto_native.digest(payload,'sha256'); END $hf_digest$)
    OR (f.proname='hmac' AND oidvectortypes(f.proargtypes)='bytea, bytea, text' AND f.prosrc=$hf_hmac$ BEGIN IF algorithm IS DISTINCT FROM 'sha256' THEN RAISE EXCEPTION 'HF111_CRYPTO_ALGORITHM_DENIED' USING ERRCODE='22023'; END IF; RETURN hft_crypto_native.hmac(payload,key_bytes,'sha256'); END $hf_hmac$))
   AND NOT EXISTS(SELECT 1 FROM aclexplode(coalesce(f.proacl,acldefault('f',f.proowner))) c LEFT JOIN pg_roles z ON z.oid=c.grantee
    WHERE c.grantee<>a.oid AND (z.rolname IS NULL OR z.rolname NOT IN('hft_r1_p3_master_owner','hft_r1_p3_employee_bridge_owner') OR c.is_grantable OR c.grantor<>a.oid OR c.privilege_type<>'EXECUTE'))
   AND (SELECT count(*) FROM pg_roles z WHERE z.rolname IN('hft_r1_p3_master_owner','hft_r1_p3_employee_bridge_owner') AND has_function_privilege(z.oid,f.oid,'EXECUTE') AND NOT has_function_privilege(z.oid,f.oid,'EXECUTE WITH GRANT OPTION'))=2
   AND NOT EXISTS(SELECT 1 FROM pg_roles z WHERE NOT z.rolsuper AND z.oid<>a.oid AND z.rolname NOT IN('hft_r1_p3_master_owner','hft_r1_p3_employee_bridge_owner') AND has_function_privilege(z.oid,f.oid,'EXECUTE'))))
 ) END AS crypto_safe,
 EXISTS(SELECT 1 FROM pg_namespace WHERE nspname='hft_crypto_native') AS crypto_present
 ),
 hf_admitted_native AS (
 SELECT f.oid FROM pg_proc f JOIN pg_namespace n ON n.oid=f.pronamespace CROSS JOIN hf_capsule c
 WHERE c.crypto_safe AND c.crypto_present AND n.nspname='hft_crypto_native'
 ),
 hf_secret_state AS (
 SELECT CASE WHEN NOT EXISTS(SELECT 1 FROM pg_namespace WHERE nspname='hft_secret') THEN true
 ELSE EXISTS(SELECT 1 FROM pg_namespace n JOIN pg_roles o ON o.oid=n.nspowner CROSS JOIN hf_secret_pin sp
 WHERE n.nspname='hft_secret' AND o.rolname='hft_r1_posting_owner' AND NOT(o.rolcanlogin OR o.rolinherit OR o.rolsuper OR o.rolcreaterole OR o.rolcreatedb OR o.rolreplication OR o.rolbypassrls)
 AND NOT EXISTS(SELECT 1 FROM pg_catalog.pg_auth_members m
  WHERE (m.member=o.oid OR m.roleid=o.oid OR m.grantor=o.oid)
  AND NOT(m.roleid=o.oid AND m.admin_option AND NOT m.inherit_option AND NOT m.set_option
   AND EXISTS(SELECT 1 FROM pg_roles i JOIN pg_database db ON db.datdba=i.oid WHERE i.oid=m.member
    AND db.datname=current_database() AND i.rolname='hft_r1_retained_masters_np077_owner' AND i.rolcreaterole AND i.rolcanlogin AND NOT i.rolsuper)
   AND EXISTS(SELECT 1 FROM pg_roles g WHERE g.oid=m.grantor AND g.rolname='cloud_admin' AND g.rolsuper)))
 AND NOT EXISTS(SELECT 1 FROM pg_roles u WHERE NOT u.rolsuper AND u.oid<>o.oid
  AND (pg_has_role(u.oid,o.oid,'SET') OR pg_has_role(u.oid,o.oid,'USAGE')
   OR (pg_has_role(u.oid,o.oid,'MEMBER WITH ADMIN OPTION') AND u.rolname<>'hft_r1_retained_masters_np077_owner')))
 AND (SELECT safe FROM hf_provider_infrastructure)
 AND sp.secret_sha256=current_setting('hft.hf111_observed_secret_sha256')
 AND (SELECT count(*) FROM pg_class c WHERE c.relnamespace=n.oid AND c.relkind='r' AND c.relname IN('p3_master_invocation_key','p3_master_decision_key'))=2
 AND NOT EXISTS(SELECT 1 FROM pg_class c WHERE c.relnamespace=n.oid AND c.relkind NOT IN('i','r'))
 AND NOT EXISTS(SELECT 1 FROM pg_class c WHERE c.relnamespace=n.oid AND c.relkind='r' AND c.relname NOT IN('p3_master_invocation_key','p3_master_decision_key'))
 AND NOT EXISTS(SELECT 1 FROM pg_proc f WHERE f.pronamespace=n.oid)
 AND NOT EXISTS(SELECT 1 FROM aclexplode(coalesce(n.nspacl,acldefault('n',n.nspowner))) c LEFT JOIN pg_roles z ON z.oid=c.grantee WHERE c.grantee<>o.oid AND (z.rolname IS NULL OR z.rolname NOT IN('hft_r1_retained_masters_np077_owner','hft_r1_p3_master_owner','hft_r1_p3_employee_bridge_owner') OR c.privilege_type<>'USAGE' OR c.is_grantable))
 AND NOT EXISTS(SELECT 1 FROM pg_roles z WHERE NOT z.rolsuper AND z.rolname NOT IN('hft_r1_retained_masters_np077_owner','hft_r1_posting_owner','hft_r1_p3_master_owner','hft_r1_p3_employee_bridge_owner') AND z.oid NOT IN(SELECT oid FROM hf_provider_roles) AND has_schema_privilege(z.oid,n.oid,'USAGE,CREATE'))
 AND NOT has_schema_privilege(current_user,n.oid,'USAGE,CREATE')
 AND NOT EXISTS(SELECT 1 FROM pg_class c WHERE c.relnamespace=n.oid AND c.relkind='r' AND (
  has_table_privilege(current_user,c.oid,'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER,MAINTAIN')
  OR EXISTS(SELECT 1 FROM aclexplode(coalesce(c.relacl,acldefault('r',c.relowner))) x WHERE x.grantee=0)
  OR EXISTS(SELECT 1 FROM pg_attribute a WHERE a.attrelid=c.oid AND a.attnum>0 AND NOT a.attisdropped AND (
   has_column_privilege(current_user,c.oid,a.attnum,'SELECT,INSERT,UPDATE,REFERENCES') OR EXISTS(SELECT 1 FROM aclexplode(a.attacl) x WHERE x.grantee=0)))))
 ) END AS secret_safe
 ) SELECT 1 FROM hf_capsule WHERE crypto_safe AND crypto_present) THEN RAISE EXCEPTION 'HF111_ADAPTER_CATALOG_DENIED'; END IF;
 IF EXISTS(SELECT 1 FROM pg_temp.hf111_preserved_catalog a LEFT JOIN pg_temp.hf111_preserved_catalog_v b USING(key) WHERE b.val IS DISTINCT FROM a.val) THEN RAISE EXCEPTION 'HF111_EXISTING_CATALOG_DRIFT'; END IF;
 FOR t IN SELECT * FROM pg_temp.hf111_preserved_rows LOOP EXECUTE format('SELECT count(*),encode(sha256(convert_to(COALESCE(jsonb_agg((to_jsonb(z)-%L) ORDER BY (to_jsonb(z)-%L)::text COLLATE "C"),''[]''::jsonb)::text,''UTF8'')),''hex'') FROM %I.%I z',CASE WHEN t.sn='hft' AND t.rn='item' THEN 'description' ELSE '__hf111_no_such_column__' END,CASE WHEN t.sn='hft' AND t.rn='item' THEN 'description' ELSE '__hf111_no_such_column__' END,t.sn,t.rn) INTO nn,dd; IF nn IS DISTINCT FROM t.n OR dd IS DISTINCT FROM t.digest THEN RAISE EXCEPTION 'HF111_EXISTING_ROW_DRIFT'; END IF; END LOOP;
 IF EXISTS(SELECT 1 FROM hft.item WHERE description IS NOT NULL) OR EXISTS(SELECT 1 FROM hft_secret.p3_master_invocation_key) OR EXISTS(SELECT 1 FROM hft_secret.p3_master_decision_key) OR EXISTS(SELECT 1 FROM hft.approval_human) OR EXISTS(SELECT 1 FROM hft.p3_master_change_request) OR EXISTS(SELECT 1 FROM hft.stock_entry) OR EXISTS(SELECT 1 FROM hft.stock_command) OR to_regprocedure('hft.post_stock_command_protected_v1(jsonb,jsonb)') IS NOT NULL THEN RAISE EXCEPTION 'HF111_UNAUTHORIZED_DATA_OR_STOCK_WRITER'; END IF;
 IF (SELECT count(*) FROM pg_roles r WHERE r.rolname IN('hft_r1_posting_owner','hft_r1_audit_verify','hft_r1_governance_issuer','hft_r1_p3_employee_bridge_owner','hft_r1_p3_employee_np_login','hft_r1_crypto_adapter_owner') AND NOT(r.rolcanlogin OR r.rolinherit OR r.rolsuper OR r.rolcreatedb OR r.rolcreaterole OR r.rolreplication OR r.rolbypassrls))<>6 THEN RAISE EXCEPTION 'HF111_NEW_ROLE_DRIFT'; END IF;
 IF NOT EXISTS(SELECT 1 FROM pg_roles r WHERE r.rolname='hft_r1_p3_employee_np_login' AND (SELECT count(*) FROM pg_auth_members m WHERE m.member=r.oid)=1 AND EXISTS(SELECT 1 FROM pg_auth_members m WHERE m.member=r.oid AND m.roleid='hft_r1_p3_master_runtime'::regrole AND NOT(m.admin_option OR m.set_option OR m.inherit_option)) AND NOT pg_has_role(r.oid,'hft_r1_p3_master_runtime','SET') AND NOT pg_has_role(r.oid,'hft_r1_p3_master_runtime','USAGE')) THEN RAISE EXCEPTION 'HF111_GATEWAY_MEMBERSHIP_DENIED'; END IF;
 IF NOT has_function_privilege('hft_r1_p3_employee_np_login','hft_p3_employee.execute_v1(text,jsonb,jsonb,jsonb,text)','EXECUTE') OR has_function_privilege('hft_r1_p3_employee_np_login','hft_p3_employee.execute_v1(text,jsonb,jsonb,jsonb,text)','EXECUTE WITH GRANT OPTION') OR has_schema_privilege('hft_r1_p3_employee_np_login','hft_secret','USAGE,CREATE') OR has_schema_privilege('hft_r1_p3_employee_np_login','hft_crypto_native','USAGE,CREATE') OR EXISTS(SELECT 1 FROM pg_proc f JOIN pg_namespace s ON s.oid=f.pronamespace WHERE left(s.nspname,3)<>'pg_' AND s.nspname NOT IN('information_schema','hft_crypto_native') AND f.oid<>'hft_p3_employee.execute_v1(text,jsonb,jsonb,jsonb,text)'::regprocedure AND has_function_privilege('hft_r1_p3_employee_np_login',f.oid,'EXECUTE')) OR EXISTS(SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace WHERE left(n.nspname,3)<>'pg_' AND n.nspname<>'information_schema' AND c.relkind IN('r','p','v','m','f') AND has_table_privilege('hft_r1_p3_employee_np_login',c.oid,'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER,MAINTAIN')) OR EXISTS(SELECT 1 FROM pg_attribute a JOIN pg_class c ON c.oid=a.attrelid JOIN pg_namespace n ON n.oid=c.relnamespace WHERE left(n.nspname,3)<>'pg_' AND n.nspname<>'information_schema' AND a.attnum>0 AND NOT a.attisdropped AND c.relkind IN('r','p','v','m','f') AND has_column_privilege('hft_r1_p3_employee_np_login',c.oid,a.attnum,'SELECT,INSERT,UPDATE,REFERENCES')) THEN RAISE EXCEPTION 'HF111_GATEWAY_ACL_DENIED'; END IF;
 IF clock_timestamp()>=current_setting('hft.hf111_execution_until')::timestamptz THEN RAISE EXCEPTION 'HF111_EXECUTION_EXPIRED_BEFORE_COMMIT'; END IF;
END $hf111_post$;
SELECT 'HF111_HF112_SHARED_NATIVE_NOLOGIN_PASS'::text AS terminal,current_setting('hft.hf111_observed_native_sha256') AS native_sha256,current_setting('hft.hf111_observed_secret_sha256') AS secret_sha256;
COMMIT;
