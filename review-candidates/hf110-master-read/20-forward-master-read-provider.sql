BEGIN ISOLATION LEVEL SERIALIZABLE;
SET LOCAL search_path=pg_catalog,pg_temp;
SET LOCAL lock_timeout='5s';
SET LOCAL statement_timeout='60s';
SELECT pg_advisory_xact_lock(1212568624,77);
SELECT pg_advisory_xact_lock(hashtextextended('HFT:R1:MIGRATIONS',0));
-- The outer executor MUST validate current explicit authority, exact provider identity,
-- exact source and recovery hashes, protected recovery, and admitted Preview stage.
-- These transaction-local admission markers are not signatures.
DO $hf110_guard$ BEGIN
 IF current_database()<>'hft_r1_retained_masters_np077' OR (SELECT oid FROM pg_database WHERE datname=current_database())<>16397 OR current_setting('server_version_num')<>'180007' OR session_user<>'hft_r1_retained_masters_np077_owner' OR current_user<>session_user OR pg_is_in_recovery() OR current_setting('session_replication_role')<>'origin' OR current_setting('transaction_isolation')<>'serializable' OR current_setting('hft.hf110_admitted',true) IS DISTINCT FROM 'scoped-master-read-v1' OR current_setting('hft.hf110_source_sha256',true) IS DISTINCT FROM '2ad57ecbe420db20fcf1d78c3a0c6693165a8f579d3bc894da24929f886fc1d0' OR COALESCE(current_setting('hft.hf110_authority_sha256',true),'') !~ '^[0-9a-f]{64}$' OR current_setting('hft.hf110_authority_sha256',true)=repeat('0',64) OR COALESCE(current_setting('hft.hf110_recovery_sha256',true),'') !~ '^[0-9a-f]{64}$' OR current_setting('hft.hf110_recovery_sha256',true)=repeat('0',64) OR COALESCE(current_setting('hft.hf110_execution_until',true),'')='' THEN RAISE EXCEPTION 'HF110_INSTALLATION_NOT_ADMITTED'; END IF;
 IF clock_timestamp()>=current_setting('hft.hf110_execution_until')::timestamptz THEN RAISE EXCEPTION 'HF110_EXECUTION_EXPIRED'; END IF;
 IF to_regnamespace('hft_master_read') IS NOT NULL OR EXISTS(SELECT 1 FROM pg_roles WHERE rolname='hft_r1_master_reader_owner') THEN RAISE EXCEPTION 'HF110_READER_COLLISION'; END IF;
 IF (SELECT count(*) FROM pg_auth_members m JOIN pg_roles r ON r.oid=m.roleid WHERE m.member=(SELECT oid FROM pg_roles WHERE rolname=session_user) AND r.rolname IN('hft_engineering','hft_r1_employee_login_owner') AND m.admin_option AND NOT m.inherit_option AND NOT m.set_option AND pg_get_userbyid(m.grantor)='cloud_admin')<>2 THEN RAISE EXCEPTION 'HF110_INSTALLER_MEMBERSHIP_DRIFT'; END IF;
 IF (SELECT count(*) FROM pg_roles r WHERE rolname IN('hft_r1_employee_login_np_login','hft_r1_roles_np_login') AND rolcanlogin AND NOT(rolinherit OR rolsuper OR rolcreatedb OR rolcreaterole OR rolreplication OR rolbypassrls) AND NOT EXISTS(SELECT 1 FROM pg_auth_members m WHERE m.member=r.oid))<>2 THEN RAISE EXCEPTION 'HF110_RUNTIME_ROLE_DRIFT'; END IF;
 IF (SELECT count(*) FROM hft.item)<>4 OR (SELECT count(*) FROM hft.location)<>42 OR EXISTS(SELECT 1 FROM hft.supplier) OR EXISTS(SELECT 1 FROM hft.stock_entry) OR EXISTS(SELECT 1 FROM hft.serial_registry) OR (SELECT count(*) FROM public.hf100_install_receipt)<>3 OR (SELECT count(*) FROM hft.schema_revision)<>6 OR (SELECT count(*) FROM hft_employee_login.employee_login_registration WHERE google_subject IS NOT NULL)<>1 OR (SELECT count(*) FROM pg_tables WHERE schemaname='hft_qr_media')<>4 THEN RAISE EXCEPTION 'HF110_BASELINE_DRIFT'; END IF;
END $hf110_guard$;
LOCK TABLE hft.item,hft.location,hft.supplier IN SHARE MODE;
CREATE TEMP VIEW hf110_preserved_catalog_v AS
SELECT 'schema:'||n.oid::text AS key,jsonb_build_object('owner',n.nspowner,'acl',COALESCE((SELECT jsonb_agg(to_jsonb(a) ORDER BY a.grantee,a.grantor,a.privilege_type,a.is_grantable) FROM aclexplode(COALESCE(n.nspacl,acldefault('n',n.nspowner))) a WHERE a.grantee NOT IN(SELECT oid FROM pg_roles WHERE rolname='hft_r1_master_reader_owner') AND a.grantor NOT IN(SELECT oid FROM pg_roles WHERE rolname='hft_r1_master_reader_owner')),'[]'::jsonb)) AS val FROM pg_namespace n WHERE n.nspname IN ('hft','hft_app_roles','hft_employee_login','hft_qr_media','public')
UNION ALL SELECT 'relation:'||c.oid::text,jsonb_build_object('owner',c.relowner,'kind',c.relkind,'acl',COALESCE((SELECT jsonb_agg(to_jsonb(a) ORDER BY a.grantee,a.grantor,a.privilege_type,a.is_grantable) FROM aclexplode(COALESCE(c.relacl,acldefault(CASE WHEN c.relkind='S' THEN 'S'::"char" ELSE 'r'::"char" END,c.relowner))) a WHERE a.grantee NOT IN(SELECT oid FROM pg_roles WHERE rolname='hft_r1_master_reader_owner') AND a.grantor NOT IN(SELECT oid FROM pg_roles WHERE rolname='hft_r1_master_reader_owner')),'[]'::jsonb),'rls',c.relrowsecurity,'force_rls',c.relforcerowsecurity) FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname IN ('hft','hft_app_roles','hft_employee_login','hft_qr_media','public') AND c.relkind IN('r','p','v','m','f','S')
UNION ALL SELECT 'column:'||c.oid::text||':'||at.attnum::text,jsonb_build_object('name',at.attname,'type',at.atttypid,'notnull',at.attnotnull,'acl',COALESCE((SELECT jsonb_agg(to_jsonb(a) ORDER BY a.grantee,a.grantor,a.privilege_type,a.is_grantable) FROM aclexplode(CASE WHEN cardinality(at.attacl)>0 THEN at.attacl ELSE NULL::aclitem[] END) a WHERE a.grantee NOT IN(SELECT oid FROM pg_roles WHERE rolname='hft_r1_master_reader_owner') AND a.grantor NOT IN(SELECT oid FROM pg_roles WHERE rolname='hft_r1_master_reader_owner')),'[]'::jsonb)) FROM pg_attribute at JOIN pg_class c ON c.oid=at.attrelid JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname IN ('hft','hft_app_roles','hft_employee_login','hft_qr_media','public') AND at.attnum>0 AND NOT at.attisdropped AND c.relkind IN('r','p','v','m','f')
UNION ALL SELECT 'function:'||p.oid::text,jsonb_build_object('owner',p.proowner,'body_sha',encode(sha256(convert_to(p.prosrc,'UTF8')),'hex'),'args',oidvectortypes(p.proargtypes),'definer',p.prosecdef,'volatility',p.provolatile,'config',p.proconfig,'acl',COALESCE((SELECT jsonb_agg(to_jsonb(a) ORDER BY a.grantee,a.grantor,a.privilege_type,a.is_grantable) FROM aclexplode(COALESCE(p.proacl,acldefault('f',p.proowner))) a WHERE a.grantee NOT IN(SELECT oid FROM pg_roles WHERE rolname='hft_r1_master_reader_owner') AND a.grantor NOT IN(SELECT oid FROM pg_roles WHERE rolname='hft_r1_master_reader_owner')),'[]'::jsonb)) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname IN ('hft','hft_app_roles','hft_employee_login','hft_qr_media','public')
UNION ALL SELECT 'trigger:'||t.oid::text,jsonb_build_object('definition',pg_get_triggerdef(t.oid),'enabled',t.tgenabled,'constraint',t.tgconstraint) FROM pg_trigger t JOIN pg_class c ON c.oid=t.tgrelid JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname IN ('hft','hft_app_roles','hft_employee_login','hft_qr_media','public')
UNION ALL SELECT 'role:'||r.oid::text,to_jsonb(r)-'rolpassword' FROM pg_roles r WHERE r.rolname<>'hft_r1_master_reader_owner'
UNION ALL SELECT 'membership:'||m.roleid::text||':'||m.member::text||':'||m.grantor::text,to_jsonb(m) FROM pg_auth_members m WHERE m.roleid NOT IN(SELECT oid FROM pg_roles WHERE rolname='hft_r1_master_reader_owner') AND m.member NOT IN(SELECT oid FROM pg_roles WHERE rolname='hft_r1_master_reader_owner') AND m.grantor NOT IN(SELECT oid FROM pg_roles WHERE rolname='hft_r1_master_reader_owner')
UNION ALL SELECT 'database:'||db.oid::text,jsonb_build_object('owner',db.datdba,'acl',COALESCE((SELECT jsonb_agg(to_jsonb(a) ORDER BY a.grantee,a.grantor,a.privilege_type,a.is_grantable) FROM aclexplode(COALESCE(db.datacl,acldefault('d',db.datdba))) a WHERE a.grantee NOT IN(SELECT oid FROM pg_roles WHERE rolname='hft_r1_master_reader_owner') AND a.grantor NOT IN(SELECT oid FROM pg_roles WHERE rolname='hft_r1_master_reader_owner')),'[]'::jsonb)) FROM pg_database db WHERE datname=current_database();
CREATE TEMP TABLE hf110_preserved_catalog ON COMMIT DROP AS SELECT * FROM pg_temp.hf110_preserved_catalog_v;
CREATE TEMP TABLE hf110_preserved_rows(schema_name text,relation_name text,n bigint,digest text,PRIMARY KEY(schema_name,relation_name)) ON COMMIT DROP;
DO $capture$ DECLARE preserved_table record; row_count bigint; row_digest text; BEGIN
 FOR preserved_table IN SELECT schemaname AS sn,tablename AS rn FROM pg_tables WHERE schemaname IN('hft','hft_app_roles','hft_employee_login','hft_qr_media') OR (schemaname='public' AND tablename='hf100_install_receipt') LOOP
  EXECUTE format('SELECT count(*),encode(sha256(convert_to(COALESCE(jsonb_agg(to_jsonb(t) ORDER BY to_jsonb(t)::text COLLATE "C"),''[]''::jsonb)::text,''UTF8'')),''hex'') FROM %I.%I t',preserved_table.sn,preserved_table.rn) INTO row_count,row_digest;
  INSERT INTO pg_temp.hf110_preserved_rows VALUES(preserved_table.sn,preserved_table.rn,row_count,row_digest);
 END LOOP;
END $capture$;
CREATE ROLE hft_r1_master_reader_owner NOLOGIN NOINHERIT NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS;
GRANT hft_engineering,hft_r1_employee_login_owner,hft_r1_master_reader_owner TO hft_r1_retained_masters_np077_owner WITH ADMIN FALSE, INHERIT FALSE, SET TRUE GRANTED BY CURRENT_USER;
GRANT CREATE ON DATABASE hft_r1_retained_masters_np077 TO hft_r1_master_reader_owner;
SET LOCAL ROLE hft_engineering;
GRANT USAGE ON SCHEMA hft TO hft_r1_master_reader_owner;
GRANT SELECT ON hft.item,hft.location,hft.supplier TO hft_r1_master_reader_owner;
RESET ROLE;
SET LOCAL ROLE hft_r1_employee_login_owner;
GRANT USAGE ON SCHEMA hft_employee_login TO hft_r1_master_reader_owner;
GRANT EXECUTE ON FUNCTION hft_employee_login.employee_login_context_v1(text,text,text,text,bigint,bigint) TO hft_r1_master_reader_owner;
RESET ROLE;
SET LOCAL ROLE hft_r1_master_reader_owner;
CREATE SCHEMA hft_master_read AUTHORIZATION hft_r1_master_reader_owner;
REVOKE ALL ON SCHEMA hft_master_read FROM PUBLIC;
CREATE FUNCTION hft_master_read.master_list_v1(p_entity text,p_employee text,p_subject text,p_person text,p_version bigint,p_employee_version bigint,p_site text,p_warehouse text,p_kind text,p_query text,p_after text,p_record text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER VOLATILE SET search_path=pg_catalog,pg_temp AS $master_read$
DECLARE actor jsonb; result jsonb; checked_at timestamptz;
BEGIN
 IF p_entity IS NULL OR p_site IS NULL OR p_warehouse IS NULL OR p_kind IS NULL
 OR p_query IS NULL OR p_after IS NULL OR p_record IS NULL
 OR p_kind NOT IN ('ITEM','LOCATION','SUPPLIER')
 OR length(p_query)>80 OR length(p_after)>256 OR length(p_record)>256
 OR p_query~'[[:cntrl:]]' OR p_after~'[[:cntrl:]]' OR p_record~'[[:cntrl:]]'
 OR (p_record<>'' AND (p_query<>'' OR p_after<>'')) THEN
  RAISE EXCEPTION 'HF110_READ_INPUT_DENIED' USING ERRCODE='22023';
 END IF;
 actor:=hft_employee_login.employee_login_context_v1(p_entity,p_employee,p_subject,p_person,p_version,p_employee_version);
 checked_at:=clock_timestamp();
 IF actor->>'siteId' IS DISTINCT FROM p_site OR NOT EXISTS(
 SELECT 1 FROM jsonb_array_elements(actor->'assignments') a
 CROSS JOIN LATERAL jsonb_array_elements(a->'periods') period
 WHERE a->>'employeeId'=p_employee AND a->'scope'->>'legalEntityId'=p_entity
 AND a->'scope'->>'siteId'=p_site AND a->'scope'->>'warehouseId'=p_warehouse
 AND (period->>'from')::timestamptz<=checked_at
 AND (period->>'to' IS NULL OR (period->>'to')::timestamptz>checked_at)
 AND period->'roles' @> '["OWNER_ADMIN"]'::jsonb)
 THEN RAISE EXCEPTION 'HF110_READ_SCOPE_DENIED' USING ERRCODE='42501'; END IF;
 IF p_kind='ITEM' THEN
 SELECT COALESCE(jsonb_agg(to_jsonb(x) ORDER BY x.code COLLATE "C"),'[]'::jsonb) INTO result FROM (
 SELECT item_code AS code,NULL::text AS name,uom,control_type AS tracking,NULL::text AS parent,active,version::text AS revision
 FROM hft.item WHERE legal_entity_id=p_entity
 AND (p_record='' OR item_code=p_record)
 AND (p_after='' OR item_code COLLATE "C">p_after COLLATE "C")
 AND position(lower(p_query) in lower(item_code))>0
 ORDER BY item_code COLLATE "C" LIMIT 101) x;
 ELSIF p_kind='LOCATION' THEN
 SELECT COALESCE(jsonb_agg(to_jsonb(x) ORDER BY x.code COLLATE "C"),'[]'::jsonb) INTO result FROM (
 SELECT location_id AS code,NULL::text AS name,NULL::text AS uom,NULL::text AS tracking,parent_location_id AS parent,active,version::text AS revision
 FROM hft.location WHERE legal_entity_id=p_entity AND warehouse_id=p_warehouse
 AND (p_record='' OR location_id=p_record)
 AND (p_after='' OR location_id COLLATE "C">p_after COLLATE "C")
 AND position(lower(p_query) in lower(location_id))>0
 ORDER BY location_id COLLATE "C" LIMIT 101) x;
 ELSE
 SELECT COALESCE(jsonb_agg(to_jsonb(x) ORDER BY x.code COLLATE "C"),'[]'::jsonb) INTO result FROM (
 SELECT supplier_id AS code,legal_name AS name,NULL::text AS uom,NULL::text AS tracking,NULL::text AS parent,active,version::text AS revision
 FROM hft.supplier WHERE legal_entity_id=p_entity
 AND (p_record='' OR supplier_id=p_record)
 AND (p_after='' OR supplier_id COLLATE "C">p_after COLLATE "C")
 AND (position(lower(p_query) in lower(supplier_id))>0 OR position(lower(p_query) in lower(legal_name))>0)
 ORDER BY supplier_id COLLATE "C" LIMIT 101) x;
 END IF;
 RETURN jsonb_build_object('kind',p_kind,'legalEntityId',p_entity,'siteId',p_site,'warehouseId',p_warehouse,'rows',result);
END $master_read$;
ALTER FUNCTION hft_master_read.master_list_v1(text,text,text,text,bigint,bigint,text,text,text,text,text,text) OWNER TO hft_r1_master_reader_owner;
REVOKE ALL ON FUNCTION hft_master_read.master_list_v1(text,text,text,text,bigint,bigint,text,text,text,text,text,text) FROM PUBLIC;
GRANT USAGE ON SCHEMA hft_master_read TO hft_r1_employee_login_np_login;
GRANT EXECUTE ON FUNCTION hft_master_read.master_list_v1(text,text,text,text,bigint,bigint,text,text,text,text,text,text) TO hft_r1_employee_login_np_login;
RESET ROLE;
REVOKE CREATE ON DATABASE hft_r1_retained_masters_np077 FROM hft_r1_master_reader_owner;
REVOKE hft_engineering,hft_r1_employee_login_owner,hft_r1_master_reader_owner FROM hft_r1_retained_masters_np077_owner GRANTED BY CURRENT_USER;
-- Preserve only the provider-created administrative edge already used by HF100/101/102.
-- The installer has ADMIN authority, not effective SET/INHERIT access.
-- All temporary installation grants must have been removed by the preceding REVOKE.
DO $membership_close$ BEGIN
 IF NOT EXISTS(SELECT 1 FROM pg_catalog.pg_roles r WHERE r.rolname='hft_r1_master_reader_owner'
 AND NOT EXISTS(
  SELECT 1 FROM pg_catalog.pg_auth_members m
  WHERE (m.member=r.oid OR m.roleid=r.oid OR m.grantor=r.oid)
  AND NOT (
   m.roleid=r.oid AND m.admin_option AND NOT m.inherit_option AND NOT m.set_option
   AND EXISTS(SELECT 1 FROM pg_catalog.pg_roles i JOIN pg_catalog.pg_database d ON d.datdba=i.oid
    WHERE i.oid=m.member AND d.datname=current_database()
    AND i.rolname='hft_r1_retained_masters_np077_owner' AND i.rolcreaterole AND i.rolcanlogin AND NOT i.rolsuper)
   AND EXISTS(SELECT 1 FROM pg_catalog.pg_roles g WHERE g.oid=m.grantor AND g.rolname='cloud_admin' AND g.rolsuper)
  ))
 AND NOT EXISTS(
  SELECT 1 FROM pg_catalog.pg_roles u WHERE NOT u.rolsuper AND u.oid<>r.oid
  AND (pg_has_role(u.oid,r.oid,'SET') OR pg_has_role(u.oid,r.oid,'USAGE')
   OR (pg_has_role(u.oid,r.oid,'MEMBER WITH ADMIN OPTION') AND u.rolname<>'hft_r1_retained_masters_np077_owner'))
 )) THEN RAISE EXCEPTION 'HF110_READER_MEMBERSHIP_NOT_CLOSED'; END IF;
END $membership_close$;
DO $hf110_postflight$ DECLARE preserved_table record; row_count bigint; row_digest text; actual_reader record; BEGIN
 IF EXISTS(SELECT 1 FROM pg_temp.hf110_preserved_catalog a LEFT JOIN pg_temp.hf110_preserved_catalog_v b USING(key) WHERE b.val IS DISTINCT FROM a.val) OR EXISTS(SELECT 1 FROM pg_temp.hf110_preserved_catalog_v b LEFT JOIN pg_temp.hf110_preserved_catalog a USING(key) WHERE a.key IS NULL) THEN RAISE EXCEPTION 'HF110_EXISTING_CATALOG_DRIFT'; END IF;
 FOR preserved_table IN SELECT * FROM pg_temp.hf110_preserved_rows LOOP
  EXECUTE format('SELECT count(*),encode(sha256(convert_to(COALESCE(jsonb_agg(to_jsonb(t) ORDER BY to_jsonb(t)::text COLLATE "C"),''[]''::jsonb)::text,''UTF8'')),''hex'') FROM %I.%I t',preserved_table.schema_name,preserved_table.relation_name) INTO row_count,row_digest;
  IF row_count IS DISTINCT FROM preserved_table.n OR row_digest IS DISTINCT FROM preserved_table.digest THEN RAISE EXCEPTION 'HF110_EXISTING_ROW_DRIFT'; END IF;
 END LOOP;
 SELECT * INTO STRICT actual_reader FROM (
SELECT p.prosrc AS body,
 (p.prosecdef AND p.prokind='f' AND p.provolatile='v' AND p.prorettype='pg_catalog.jsonb'::regtype
 AND oidvectortypes(p.proargtypes)='text, text, text, text, bigint, bigint, text, text, text, text, text, text'
 AND p.proconfig=ARRAY['search_path=pg_catalog, pg_temp'] AND n.nspowner=r.oid
 AND r.rolname='hft_r1_master_reader_owner'
 AND NOT(r.rolcanlogin OR r.rolinherit OR r.rolsuper OR r.rolcreatedb OR r.rolcreaterole OR r.rolreplication OR r.rolbypassrls)
 AND NOT EXISTS(
  SELECT 1 FROM pg_catalog.pg_auth_members m
  WHERE (m.member=r.oid OR m.roleid=r.oid OR m.grantor=r.oid)
  AND NOT (
   m.roleid=r.oid AND m.admin_option AND NOT m.inherit_option AND NOT m.set_option
   AND EXISTS(SELECT 1 FROM pg_catalog.pg_roles i JOIN pg_catalog.pg_database d ON d.datdba=i.oid
    WHERE i.oid=m.member AND d.datname=current_database()
    AND i.rolname='hft_r1_retained_masters_np077_owner' AND i.rolcreaterole AND i.rolcanlogin AND NOT i.rolsuper)
   AND EXISTS(SELECT 1 FROM pg_catalog.pg_roles g WHERE g.oid=m.grantor AND g.rolname='cloud_admin' AND g.rolsuper)
  ))
 AND NOT EXISTS(
  SELECT 1 FROM pg_catalog.pg_roles u WHERE NOT u.rolsuper AND u.oid<>r.oid
  AND (pg_has_role(u.oid,r.oid,'SET') OR pg_has_role(u.oid,r.oid,'USAGE')
   OR (pg_has_role(u.oid,r.oid,'MEMBER WITH ADMIN OPTION') AND u.rolname<>'hft_r1_retained_masters_np077_owner'))
 )
 AND NOT has_database_privilege(r.oid,current_database(),'CREATE')
 AND NOT EXISTS(SELECT 1 FROM pg_namespace sn WHERE sn.nspname NOT IN ('pg_catalog','information_schema','hft_master_read') AND left(sn.nspname,3)<>'pg_' AND has_schema_privilege(r.oid,sn.oid,'CREATE'))
 AND NOT EXISTS(SELECT 1 FROM aclexplode(COALESCE(p.proacl,acldefault('f',p.proowner))) a WHERE a.grantee=0 AND a.privilege_type='EXECUTE')
 AND NOT EXISTS(SELECT 1 FROM aclexplode(COALESCE(n.nspacl,acldefault('n',n.nspowner))) a WHERE a.grantee=0)
 AND (SELECT count(*) FROM pg_proc f WHERE f.pronamespace=n.oid)=1
 AND NOT EXISTS(SELECT 1 FROM pg_class c WHERE c.relnamespace=n.oid)
 AND (SELECT count(*) FROM pg_class c JOIN pg_namespace s ON s.oid=c.relnamespace WHERE s.nspname='hft' AND c.relname IN ('item','location','supplier') AND has_table_privilege(r.oid,c.oid,'SELECT'))=3
 AND NOT EXISTS(SELECT 1 FROM pg_class c JOIN pg_namespace s ON s.oid=c.relnamespace WHERE left(s.nspname,3)<>'pg_' AND s.nspname<>'information_schema'
 AND ((c.relkind IN ('r','p','v','m','f') AND (has_table_privilege(r.oid,c.oid,'INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER,MAINTAIN,SELECT WITH GRANT OPTION') OR (has_table_privilege(r.oid,c.oid,'SELECT') AND NOT(s.nspname='hft' AND c.relname IN ('item','location','supplier'))))) OR (c.relkind='S' AND has_sequence_privilege(r.oid,c.oid,'SELECT,USAGE,UPDATE'))))
 AND NOT EXISTS(SELECT 1 FROM pg_attribute a JOIN pg_class c ON c.oid=a.attrelid JOIN pg_namespace s ON s.oid=c.relnamespace WHERE left(s.nspname,3)<>'pg_' AND s.nspname<>'information_schema' AND c.relkind IN ('r','p','v','m','f') AND a.attnum>0 AND NOT a.attisdropped AND (has_column_privilege(r.oid,c.oid,a.attnum,'INSERT,UPDATE,REFERENCES,SELECT WITH GRANT OPTION') OR (has_column_privilege(r.oid,c.oid,a.attnum,'SELECT') AND NOT(s.nspname='hft' AND c.relname IN ('item','location','supplier')))))
 AND has_function_privilege(r.oid,'hft_employee_login.employee_login_context_v1(text,text,text,text,bigint,bigint)'::regprocedure,'EXECUTE')
 AND NOT EXISTS(SELECT 1 FROM pg_proc f JOIN pg_namespace s ON s.oid=f.pronamespace WHERE left(s.nspname,3)<>'pg_' AND s.nspname<>'information_schema' AND f.oid<>p.oid AND f.oid<>'hft_employee_login.employee_login_context_v1(text,text,text,text,bigint,bigint)'::regprocedure AND has_function_privilege(r.oid,f.oid,'EXECUTE'))
 ) AS safe,has_function_privilege('hft_r1_employee_login_np_login',p.oid,'EXECUTE') AS executable,
 has_function_privilege('hft_r1_employee_login_np_login',p.oid,'EXECUTE WITH GRANT OPTION') AS grantable
 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace JOIN pg_roles r ON r.oid=p.proowner
 WHERE n.nspname='hft_master_read' AND p.proname='master_list_v1'
 ) a;
 IF actual_reader.safe IS DISTINCT FROM true OR actual_reader.executable IS DISTINCT FROM true OR actual_reader.grantable IS DISTINCT FROM false OR encode(sha256(convert_to(actual_reader.body,'UTF8')),'hex') IS DISTINCT FROM 'ffa0edef465cd0ffa4732ce3c26742553ecbe39cbbeb54ada7b373c6dbd93cda' THEN RAISE EXCEPTION 'HF110_READER_CATALOG_DENIED'; END IF;
 IF has_function_privilege('hft_r1_roles_np_login','hft_master_read.master_list_v1(text,text,text,text,bigint,bigint,text,text,text,text,text,text)'::regprocedure,'EXECUTE') OR NOT has_schema_privilege('hft_r1_employee_login_np_login','hft_master_read','USAGE') OR has_schema_privilege('hft_r1_employee_login_np_login','hft_master_read','CREATE') OR (SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE left(n.nspname,3)<>'pg_' AND n.nspname NOT IN('information_schema','hft_employee_login') AND has_function_privilege('hft_r1_employee_login_np_login',p.oid,'EXECUTE'))<>1 THEN RAISE EXCEPTION 'HF110_GATEWAY_EXECUTE_DRIFT'; END IF;
 IF EXISTS(SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace WHERE left(n.nspname,3)<>'pg_' AND n.nspname<>'information_schema' AND ((c.relkind IN('r','p','v','m','f') AND has_table_privilege('hft_r1_employee_login_np_login',c.oid,'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER,MAINTAIN')) OR (c.relkind='S' AND has_sequence_privilege('hft_r1_employee_login_np_login',c.oid,'SELECT,USAGE,UPDATE')))) OR EXISTS(SELECT 1 FROM pg_attribute at JOIN pg_class c ON c.oid=at.attrelid JOIN pg_namespace n ON n.oid=c.relnamespace WHERE left(n.nspname,3)<>'pg_' AND n.nspname<>'information_schema' AND c.relkind IN('r','p','v','m','f') AND at.attnum>0 AND NOT at.attisdropped AND has_column_privilege('hft_r1_employee_login_np_login',c.oid,at.attnum,'SELECT,INSERT,UPDATE,REFERENCES')) THEN RAISE EXCEPTION 'HF110_GATEWAY_TABLE_PRIVILEGE_DRIFT'; END IF;
 IF clock_timestamp()>=current_setting('hft.hf110_execution_until')::timestamptz THEN RAISE EXCEPTION 'HF110_EXECUTION_EXPIRED_BEFORE_COMMIT'; END IF;
END $hf110_postflight$;
SELECT 'HF110_SCOPED_MASTER_READ_CATALOG_ACL_PASS'::text;
COMMIT;
