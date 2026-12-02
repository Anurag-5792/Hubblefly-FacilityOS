BEGIN ISOLATION LEVEL SERIALIZABLE;
SET LOCAL search_path=pg_catalog,pg_temp;
SET LOCAL lock_timeout='5s';
SET LOCAL statement_timeout='60s';
SELECT pg_advisory_xact_lock(1212568624,77);
SELECT pg_advisory_xact_lock(hashtextextended('HFT:R1:MIGRATIONS',0));
SELECT pg_advisory_xact_lock(hashtextextended('HFT:HF102:RETAINED:OID16397:FORWARD_SCHEMA',0));
-- Derived candidate: the original STOPs remain in the accepted source blobs.
-- Outer connected executor MUST verify a current specific owner authorization, source binding,
-- successful isolated recovery receipt and provider target before setting these local markers.
-- GUC markers are defense in depth, NOT cryptographic authorization.
DO $hf102_admission$ BEGIN
 IF current_database()<>'hft_r1_retained_masters_np077' OR (SELECT oid FROM pg_database WHERE datname=current_database())<>16397 OR current_setting('server_version_num')<>'180007' OR session_user<>'hft_r1_retained_masters_np077_owner' OR current_user<>session_user OR pg_is_in_recovery() OR current_setting('session_replication_role')<>'origin' OR current_setting('transaction_isolation')<>'serializable' OR current_setting('hft.hf102_admitted',true) IS DISTINCT FROM 'forward-schema-nologin-v1' OR current_setting('hft.hf102_source_chain_sha256',true) IS DISTINCT FROM 'ef34dedf06416246f342e6c8587faf9a4623f760fffeec84a5a2fea703a56b64' OR current_setting('hft.hf102_handoff_sha256',true) IS DISTINCT FROM '13fc28e4e341ce53c9010972448c02e2d9be7f1a865beb0f02af4da877fa3bba' OR COALESCE(current_setting('hft.hf102_owner_order_sha256',true),'') !~ '^[0-9a-f]{64}$' OR current_setting('hft.hf102_owner_order_sha256',true)=repeat('0',64) OR COALESCE(current_setting('hft.hf102_recovery_sha256',true),'') !~ '^[0-9a-f]{64}$' OR current_setting('hft.hf102_recovery_sha256',true)=repeat('0',64) OR COALESCE(current_setting('hft.hf102_execution_until',true),'')='' THEN RAISE EXCEPTION 'HF102_FORWARD_INSTALLATION_NOT_ADMITTED'; END IF;
 IF clock_timestamp()>=current_setting('hft.hf102_execution_until')::timestamptz THEN RAISE EXCEPTION 'HF102_FORWARD_ADMISSION_EXPIRED'; END IF;
 IF to_regnamespace('hft_qr_media') IS NOT NULL OR to_regnamespace('hft_secret') IS NOT NULL OR EXISTS(SELECT 1 FROM pg_roles WHERE rolname IN ('hft_r1_p3_master_owner','hft_r1_p3_master_runtime','hft_r1_qr_media_owner','hft_r1_qr_media_np_login')) OR EXISTS(SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname='hft' AND c.relname IN ('item_version_catalog','item_photo_asset','item_version_photo_link','item_version_photo_link_revocation','item_version_current_primary','item_version_photo_coverage_v1','item_version_one_active_primary_v1')) OR EXISTS(SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='hft' AND p.proname IN('hf102_primary_link_v1','hf102_primary_revoke_v1')) THEN RAISE EXCEPTION 'HF102_TARGET_COLLISION'; END IF;
 IF (SELECT count(*) FROM pg_auth_members m JOIN pg_roles r ON r.oid=m.roleid JOIN pg_roles u ON u.oid=m.member WHERE r.rolname IN ('hft_engineering','hft_r1_roles_owner','hft_r1_employee_login_owner') AND u.rolname=session_user AND m.admin_option AND NOT m.inherit_option AND NOT m.set_option)<>3 THEN RAISE EXCEPTION 'HF102_INSTALLER_AUTHORITY_DRIFT'; END IF;
 IF (SELECT count(*) FROM hft.schema_revision)<>6 OR EXISTS(SELECT 1 FROM (VALUES (1,'8e7253652591c5ce7ef3935d0dc8893e4f503479fa59e7748583ec9ec2215723'),(2,'6e1981c6314b604f470c4a5d9e7c255891fc7e3f693e5cde7780ea77ff12da36'),(3,'bf8a4987d1f3c82f3016a1d340edb79a6d238229e23f28dbc65cc75c0a181cf8'),(4,'27375f432d476e8e88f8402af1970422d62de898a1fbcc91a9ec30efce79d7e2'),(5,'01fe977d55540b31cf6a0691e88969ecb01c63e6e25d30c75e5c06a61b70aedf'),(6,'664c7fcb57bbc699cc8cd727046e8a1048ecb89792d27abe1dd3aef024754044')) e(version,sha) LEFT JOIN hft.schema_revision s USING(version) WHERE s.sha256 IS DISTINCT FROM e.sha) THEN RAISE EXCEPTION 'HF102_FROZEN_REVISIONS_DRIFT'; END IF;
 IF (SELECT count(*) FROM public.hf100_install_receipt)<>3 OR EXISTS(SELECT 1 FROM (VALUES (0,'64148e6ae7286e034faa9f7c7c39432485ef25a2891beabb94558644536a609f'),(1,'cbaad8ae22f319115da42f016e475b36e46ff932339970d1d71ada0b5ebf645c'),(2,'d84b60c0e780bd10e51a22466e8d53275ee9fbfd30a17dc4b421a575ec05c190')) e(seq,sha) LEFT JOIN public.hf100_install_receipt s USING(seq) WHERE s.sha IS DISTINCT FROM e.sha OR encode(sha256(convert_to(s.raw,'UTF8')),'hex') IS DISTINCT FROM e.sha) THEN RAISE EXCEPTION 'HF102_HF100_REGISTRY_DRIFT'; END IF;
 IF (SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='hft_employee_login')<>8 OR EXISTS(SELECT 1 FROM (VALUES ('employee_login_audit_immutable_v1','','b4136984bc538456d0ce26cded727d85ace3671977e84e93e0a1fbeb62d4bb81',false),('employee_login_context_v1','text, text, text, text, bigint, bigint','60f09abd2701c1dda282ff648a0fe8cd7cf0a58d241a6c02022238bcdebf5d29',true),('employee_google_claim_v1','text, text','3850b35eed972075d4e8ed9f737353d6f56bcb3ecd37a61ddb5267e9c46c7982',true),('employee_email_register_v1','text, text, text, bigint, text, text, text, bigint, bigint, text, text','1dee0046691028076992149f3a8cbb81ae3c362ebd0a76b4265c4ea4acd7cd80',true),('employee_email_target_v1','text, text, text, text, text, bigint, bigint, text','9ac8654cb6153dbdf07a7148cc924a1812320cab8148c91e15a73f906508508a',true),('employee_session_assert_v1','text, text, text, text, bigint, bigint, text','7604ece35ea5d30d9de29b84bd4c5d7ae9df29f48b9d19f25d110501c83d8897',true),('employee_directory_v1','text, text, text, text, bigint, bigint, text, text','9753600bab2ead74b99c793c3d6b5af3c0bd974d591a2e34b12c24ec67cdee44',true),('employee_provider_rebind_v1','text, text, text, bigint, bigint, text, text, text, bigint, bigint, text, text, text','7fada1eff115339d701d795f1fd9a96dfd681d46f162470dfb2d7693a577c15c',true)) e(name,args,sha,definer) LEFT JOIN (SELECT p.* FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='hft_employee_login') p ON p.proname=e.name AND oidvectortypes(p.proargtypes)=e.args WHERE p.oid IS NULL OR encode(sha256(convert_to(p.prosrc,'UTF8')),'hex') IS DISTINCT FROM e.sha OR p.prosecdef IS DISTINCT FROM e.definer OR pg_get_userbyid(p.proowner)<>'hft_r1_employee_login_owner' OR has_function_privilege('hft_r1_employee_login_np_login',p.oid,'EXECUTE') IS DISTINCT FROM (p.proname IN ('employee_email_register_v1','employee_email_target_v1','employee_google_claim_v1','employee_login_context_v1','employee_directory_v1','employee_provider_rebind_v1')) OR has_function_privilege('hft_r1_roles_np_login',p.oid,'EXECUTE') IS DISTINCT FROM (p.proname='employee_session_assert_v1')) THEN RAISE EXCEPTION 'HF102_HF101_PIN_DRIFT'; END IF;
 IF (SELECT count(*) FROM hft.item)<>4 OR (SELECT count(*) FROM hft.location)<>42 OR (SELECT count(*) FROM hft.item WHERE legal_entity_id='HFT' AND active AND version=1 AND control_type='BATCH')<>4 OR (SELECT count(*) FROM hft.location WHERE legal_entity_id='HFT' AND warehouse_id='HFT-STORE' AND active AND version=1 AND parent_location_id IS NULL)<>42 OR (SELECT count(*) FROM hft.warehouse WHERE legal_entity_id='HFT' AND site_id='HFT-BILASPUR' AND warehouse_id='HFT-STORE' AND active)<>1 OR EXISTS(SELECT 1 FROM hft.stock_entry) OR EXISTS(SELECT 1 FROM hft.serial_registry) THEN RAISE EXCEPTION 'HF102_MASTER_OR_STOCK_BASELINE_DRIFT'; END IF;
END $hf102_admission$;
LOCK TABLE hft.item,hft.location IN SHARE MODE;
CREATE TEMP TABLE hf102_preserved_rows(schema_name text,relation_name text,row_count bigint,digest text,PRIMARY KEY(schema_name,relation_name)) ON COMMIT DROP;
DO $hf102_capture$ DECLARE r record; n bigint; d text; BEGIN
 FOR r IN SELECT ns.nspname AS sn,c.relname AS rn FROM pg_class c JOIN pg_namespace ns ON ns.oid=c.relnamespace WHERE c.relkind IN('r','p') AND (ns.nspname IN('hft','hft_app_roles','hft_employee_login') OR (ns.nspname='public' AND c.relname='hf100_install_receipt')) LOOP
  EXECUTE format('SELECT count(*),encode(sha256(convert_to(COALESCE(jsonb_agg(to_jsonb(t) ORDER BY to_jsonb(t)::text),''[]''::jsonb)::text,''UTF8'')),''hex'') FROM %I.%I t',r.sn,r.rn) INTO n,d;
  INSERT INTO pg_temp.hf102_preserved_rows VALUES(r.sn,r.rn,n,d);
 END LOOP;
END $hf102_capture$;
CREATE TEMP VIEW hf102_preserved_catalog_v AS
 SELECT 'schema:'||n.oid::text AS key,jsonb_build_object('owner',n.nspowner,'acl',COALESCE((SELECT jsonb_agg(to_jsonb(a) ORDER BY a.grantee,a.grantor,a.privilege_type,a.is_grantable) FROM aclexplode(COALESCE(n.nspacl,acldefault('n',n.nspowner))) a WHERE a.grantee NOT IN (SELECT oid FROM pg_roles WHERE rolname IN ('hft_r1_p3_master_owner','hft_r1_p3_master_runtime','hft_r1_qr_media_owner','hft_r1_qr_media_np_login')) AND a.grantor NOT IN (SELECT oid FROM pg_roles WHERE rolname IN ('hft_r1_p3_master_owner','hft_r1_p3_master_runtime','hft_r1_qr_media_owner','hft_r1_qr_media_np_login'))),'[]'::jsonb)) AS val FROM pg_namespace n WHERE n.nspname IN('hft','hft_app_roles','hft_employee_login')
 UNION ALL
 SELECT 'relation:'||c.oid::text,jsonb_build_object('owner',c.relowner,'kind',c.relkind,'acl',COALESCE((SELECT jsonb_agg(to_jsonb(a) ORDER BY a.grantee,a.grantor,a.privilege_type,a.is_grantable) FROM aclexplode(COALESCE(c.relacl,acldefault(CASE WHEN c.relkind='S' THEN 'S'::"char" ELSE 'r'::"char" END,c.relowner))) a WHERE a.grantee NOT IN (SELECT oid FROM pg_roles WHERE rolname IN ('hft_r1_p3_master_owner','hft_r1_p3_master_runtime','hft_r1_qr_media_owner','hft_r1_qr_media_np_login')) AND a.grantor NOT IN (SELECT oid FROM pg_roles WHERE rolname IN ('hft_r1_p3_master_owner','hft_r1_p3_master_runtime','hft_r1_qr_media_owner','hft_r1_qr_media_np_login'))),'[]'::jsonb),'rls',c.relrowsecurity,'force_rls',c.relforcerowsecurity) FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace WHERE c.relkind IN('r','p','v','m','f','S') AND (n.nspname IN('hft','hft_app_roles','hft_employee_login') OR (n.nspname='public' AND c.relname='hf100_install_receipt'))
 UNION ALL
 SELECT 'column:'||c.oid::text||':'||at.attnum::text,jsonb_build_object('name',at.attname,'type',at.atttypid,'notnull',at.attnotnull,'acl',COALESCE((SELECT jsonb_agg(to_jsonb(a) ORDER BY a.grantee,a.grantor,a.privilege_type,a.is_grantable) FROM aclexplode(CASE WHEN cardinality(at.attacl)>0 THEN at.attacl ELSE NULL::aclitem[] END) a WHERE a.grantee NOT IN (SELECT oid FROM pg_roles WHERE rolname IN ('hft_r1_p3_master_owner','hft_r1_p3_master_runtime','hft_r1_qr_media_owner','hft_r1_qr_media_np_login')) AND a.grantor NOT IN (SELECT oid FROM pg_roles WHERE rolname IN ('hft_r1_p3_master_owner','hft_r1_p3_master_runtime','hft_r1_qr_media_owner','hft_r1_qr_media_np_login'))),'[]'::jsonb)) FROM pg_attribute at JOIN pg_class c ON c.oid=at.attrelid JOIN pg_namespace n ON n.oid=c.relnamespace WHERE at.attnum>0 AND NOT at.attisdropped AND c.relkind IN('r','p','v','m','f') AND (n.nspname IN('hft','hft_app_roles','hft_employee_login') OR (n.nspname='public' AND c.relname='hf100_install_receipt'))
 UNION ALL
 SELECT 'function:'||p.oid::text,jsonb_build_object('owner',p.proowner,'body_sha',encode(sha256(convert_to(p.prosrc,'UTF8')),'hex'),'args',oidvectortypes(p.proargtypes),'definer',p.prosecdef,'volatility',p.provolatile,'config',p.proconfig,'acl',COALESCE((SELECT jsonb_agg(to_jsonb(a) ORDER BY a.grantee,a.grantor,a.privilege_type,a.is_grantable) FROM aclexplode(COALESCE(p.proacl,acldefault('f',p.proowner))) a WHERE a.grantee NOT IN (SELECT oid FROM pg_roles WHERE rolname IN ('hft_r1_p3_master_owner','hft_r1_p3_master_runtime','hft_r1_qr_media_owner','hft_r1_qr_media_np_login')) AND a.grantor NOT IN (SELECT oid FROM pg_roles WHERE rolname IN ('hft_r1_p3_master_owner','hft_r1_p3_master_runtime','hft_r1_qr_media_owner','hft_r1_qr_media_np_login'))),'[]'::jsonb)) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname IN('hft','hft_app_roles','hft_employee_login') OR (n.nspname='public' AND p.proname='hf100_append_receipt')
 UNION ALL
 SELECT 'role:'||r.oid::text,to_jsonb(r)-'rolpassword' FROM pg_roles r WHERE r.rolname IN('hft_engineering','hft_r1_roles_owner','hft_r1_roles_np_login','hft_r1_employee_login_owner','hft_r1_employee_login_np_login','hft_r1_hf100_control_owner','hft_r1_retained_masters_np077_owner')
 UNION ALL
 SELECT 'membership:'||m.roleid::text||':'||m.member::text||':'||m.grantor::text,to_jsonb(m) FROM pg_auth_members m WHERE m.roleid NOT IN(SELECT oid FROM pg_roles WHERE rolname IN('hft_r1_p3_master_owner','hft_r1_p3_master_runtime','hft_r1_qr_media_owner','hft_r1_qr_media_np_login')) AND m.member NOT IN(SELECT oid FROM pg_roles WHERE rolname IN('hft_r1_p3_master_owner','hft_r1_p3_master_runtime','hft_r1_qr_media_owner','hft_r1_qr_media_np_login')) AND m.grantor NOT IN(SELECT oid FROM pg_roles WHERE rolname IN('hft_r1_p3_master_owner','hft_r1_p3_master_runtime','hft_r1_qr_media_owner','hft_r1_qr_media_np_login'));
CREATE TEMP TABLE hf102_preserved_catalog ON COMMIT DROP AS SELECT * FROM pg_temp.hf102_preserved_catalog_v;
CREATE ROLE hft_r1_p3_master_owner NOLOGIN NOINHERIT NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS;
CREATE ROLE hft_r1_p3_master_runtime NOLOGIN NOINHERIT NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS;
CREATE ROLE hft_r1_qr_media_owner NOLOGIN NOINHERIT NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS;
CREATE ROLE hft_r1_qr_media_np_login NOLOGIN NOINHERIT NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS;
GRANT hft_engineering,hft_r1_roles_owner,hft_r1_employee_login_owner,hft_r1_qr_media_owner TO hft_r1_retained_masters_np077_owner WITH ADMIN FALSE, INHERIT FALSE, SET TRUE GRANTED BY CURRENT_USER;
GRANT CREATE ON DATABASE hft_r1_retained_masters_np077 TO hft_r1_qr_media_owner;
GRANT CONNECT ON DATABASE hft_r1_retained_masters_np077 TO hft_r1_qr_media_np_login;
SET LOCAL ROLE hft_engineering;
-- HFT R1 Item Master version/photo data model — REVIEW ONLY, NOT AN EXECUTABLE MIGRATION.
-- Phase 1 standalone HFT; source-owned and approved HFT media only. NO DD runtime connection.
-- This candidate is outside db/migrations; DO NOT RUN, apply, or auto-promote.
-- Require owner-approved version census, effective ACL/approvals, media storage and
-- migration preflight for existing items BEFORE a future forward migration.
-- Every version is a product/manufacturing identity, not item.version (master-row revision).
CREATE TABLE hft.item_version_catalog (
 legal_entity_id text NOT NULL,
 item_code text NOT NULL,
 version_code text NOT NULL CHECK(version_code ~ '^[A-Z0-9][A-Z0-9._-]{0,63}$'),
 state text NOT NULL DEFAULT 'DRAFT' CHECK(state IN ('DRAFT','ACTIVE','RETIRED')),
 introduced_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
 created_by text NOT NULL,
 PRIMARY KEY(legal_entity_id,item_code,version_code),
 FOREIGN KEY(legal_entity_id,item_code) REFERENCES hft.item(legal_entity_id,item_code)
);
-- Media metadata is NOT evidence that bytes were ingested. HFT media service must
-- verify SHA-256 from actual bytes, MIME magic, dimensions and sanitized EXIF.
-- Source approval must include legal rights for a copied DD asset.
CREATE TABLE hft.item_photo_asset (
 legal_entity_id text NOT NULL,
 item_code text NOT NULL,
 captured_version_code text NOT NULL,
 media_id uuid NOT NULL DEFAULT pg_catalog.gen_random_uuid(),
 sha256 text NOT NULL CHECK(sha256 ~ '^[0-9a-f]{64}$'),
 mime_type text NOT NULL CHECK(mime_type IN ('image/jpeg','image/png','image/webp')),
 byte_size bigint NOT NULL CHECK(byte_size BETWEEN 1 AND 15000000),
 width integer NOT NULL CHECK(width BETWEEN 128 AND 10000),
 height integer NOT NULL CHECK(height BETWEEN 128 AND 10000),
 storage_key text NOT NULL CHECK(storage_key LIKE 'hft-item-media/%'),
 source text NOT NULL CHECK(source IN ('HFT_CAPTURE','DD_CODE_ASSET_COPY','SUPPLIER')),
 rights_evidence_sha256 text CHECK(rights_evidence_sha256 ~ '^[0-9a-f]{64}$'),
 review_state text NOT NULL DEFAULT 'PENDING' CHECK(review_state IN ('PENDING','APPROVED','REJECTED')),
 verified_by text,verified_at timestamptz,
 PRIMARY KEY(legal_entity_id,item_code,captured_version_code,media_id),
 FOREIGN KEY(legal_entity_id,item_code,captured_version_code)
 REFERENCES hft.item_version_catalog(legal_entity_id,item_code,version_code),
 CHECK(review_state<>'APPROVED' OR (rights_evidence_sha256 IS NOT NULL AND verified_by IS NOT NULL AND verified_at IS NOT NULL))
);
-- One photo may have multiple roles only through explicit new entries; the same
-- asset is bound to exactly one version and cannot silently label another one.
CREATE TABLE hft.item_version_photo_link (
 legal_entity_id text NOT NULL,
 item_code text NOT NULL,
 version_code text NOT NULL,
 media_id uuid NOT NULL,
 photo_role text NOT NULL CHECK(photo_role IN ('PRIMARY','FRONT','SIDE','BACK','LABEL','DETAIL')),
 active boolean NOT NULL DEFAULT true,
 linked_by text NOT NULL, linked_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
 PRIMARY KEY(legal_entity_id,item_code,version_code,media_id),
 FOREIGN KEY(legal_entity_id,item_code,version_code,media_id)
 REFERENCES hft.item_photo_asset(legal_entity_id,item_code,captured_version_code,media_id)
);
-- All media, version and link identities are immutable facts. A removed
-- association is represented by an append-only revocation, never an UPDATE
-- or hard DELETE. Replacement application requires independent governance.
CREATE TABLE hft.item_version_photo_link_revocation(
 legal_entity_id text NOT NULL,item_code text NOT NULL,version_code text NOT NULL,
 media_id uuid NOT NULL,revoked_by text NOT NULL,
 reason text NOT NULL CHECK(pg_catalog.length(pg_catalog.btrim(reason))>=8),
 decision_evidence_sha256 text NOT NULL
 CHECK(decision_evidence_sha256~'^[0-9a-f]{64}$'),
 revoked_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
 PRIMARY KEY(legal_entity_id,item_code,version_code,media_id),
 FOREIGN KEY(legal_entity_id,item_code,version_code,media_id)
 REFERENCES hft.item_version_photo_link(legal_entity_id,item_code,version_code,media_id)
);
DO $photo_immutable$
DECLARE tab text;
BEGIN
 FOREACH tab IN ARRAY ARRAY['item_version_catalog','item_photo_asset',
  'item_version_photo_link','item_version_photo_link_revocation']
 LOOP
 EXECUTE pg_catalog.format('CREATE TRIGGER %I BEFORE UPDATE OR DELETE ON hft.%I '||
  'FOR EACH ROW EXECUTE FUNCTION hft.deny_fact_mutation()','immutable_'||tab,tab);
 END LOOP;
END $photo_immutable$;
CREATE UNIQUE INDEX item_version_one_active_primary_v1 ON hft.item_version_photo_link
 (legal_entity_id,item_code,version_code)
 WHERE active AND photo_role='PRIMARY';
-- All link state changes require a separately governed approval + immutable audit.
-- Runtime must have no direct UPDATE/DELETE on version, media or photo-link rows.
-- A future activation guard MUST reject ACTIVE versions lacking one approved,
-- rights-cleared primary image. Historic RETIRED rows must remain in coverage.
CREATE VIEW hft.item_version_photo_coverage_v1 AS
 SELECT v.legal_entity_id,v.item_code,v.version_code,v.state,
 COUNT(l.media_id) FILTER(WHERE l.active AND rev.media_id IS NULL) AS linked_count,
 COUNT(l.media_id) FILTER(WHERE l.active AND rev.media_id IS NULL AND l.photo_role='PRIMARY') AS primary_link_count,
 COUNT(l.media_id) FILTER(WHERE l.active AND rev.media_id IS NULL
  AND a.review_state='APPROVED' AND a.rights_evidence_sha256 IS NOT NULL
  AND a.verified_by IS NOT NULL AND a.verified_at IS NOT NULL) AS approved_count,
 COUNT(l.media_id) FILTER(WHERE l.active AND rev.media_id IS NULL
  AND l.photo_role='PRIMARY' AND a.review_state='APPROVED'
  AND a.rights_evidence_sha256 IS NOT NULL
  AND a.verified_by IS NOT NULL AND a.verified_at IS NOT NULL) AS approved_primary_count
 FROM hft.item_version_catalog v
 LEFT JOIN hft.item_version_photo_link l
 ON l.legal_entity_id=v.legal_entity_id AND l.item_code=v.item_code
 AND l.version_code=v.version_code
 LEFT JOIN hft.item_photo_asset a
 ON a.legal_entity_id=l.legal_entity_id AND a.item_code=l.item_code
 AND a.captured_version_code=l.version_code AND a.media_id=l.media_id
 LEFT JOIN hft.item_version_photo_link_revocation rev
 ON rev.legal_entity_id=l.legal_entity_id AND rev.item_code=l.item_code
 AND rev.version_code=l.version_code AND rev.media_id=l.media_id
 GROUP BY v.legal_entity_id,v.item_code,v.version_code,v.state;
-- Only the existing signed, scope-checked P3 protected reader receives
-- metadata privileges via its NOLOGIN SECURITY DEFINER owner. Runtime has none.
GRANT SELECT ON hft.item,hft.item_version_photo_coverage_v1,
 hft.item_photo_asset,hft.item_version_photo_link,
 hft.item_version_photo_link_revocation
 TO hft_r1_p3_master_owner;
REVOKE ALL ON hft.item_version_catalog,hft.item_photo_asset,
 hft.item_version_photo_link,hft.item_version_photo_link_revocation,
 hft.item_version_photo_coverage_v1
 FROM PUBLIC,hft_r1_p3_master_runtime;
-- Existing unique-primary index still blocks replacement after revocation;
-- an approved prospective replacement writer/index design is a separate gate.
-- HF102 effective primary projection. Forward candidate ONLY.
-- Execute as the existing canonical photo-table owner, after the existing
-- item-version/photo source, before the QR/media gateway admission.
-- Preserve all immutable original associations and revocation records.
-- Replace the old uniqueness rule (which counted revoked links forever)
-- with an exact current projection protected by a primary key.
LOCK TABLE hft.item_version_photo_link,hft.item_version_photo_link_revocation IN SHARE ROW EXCLUSIVE MODE;
CREATE TABLE hft.item_version_current_primary(
 legal_entity_id text NOT NULL,item_code text NOT NULL,version_code text NOT NULL,media_id uuid NOT NULL,
 PRIMARY KEY(legal_entity_id,item_code,version_code),
 FOREIGN KEY(legal_entity_id,item_code,version_code,media_id)
 REFERENCES hft.item_version_photo_link(legal_entity_id,item_code,version_code,media_id)
);
INSERT INTO hft.item_version_current_primary
 SELECT l.legal_entity_id,l.item_code,l.version_code,l.media_id
 FROM hft.item_version_photo_link l
 WHERE l.active AND l.photo_role='PRIMARY' AND NOT EXISTS(
  SELECT 1 FROM hft.item_version_photo_link_revocation r
  WHERE (r.legal_entity_id,r.item_code,r.version_code,r.media_id)=(l.legal_entity_id,l.item_code,l.version_code,l.media_id));
CREATE FUNCTION hft.hf102_primary_link_v1() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
 SET search_path=pg_catalog,pg_temp AS $fn$
BEGIN
 IF NEW.active AND NEW.photo_role='PRIMARY' THEN
  INSERT INTO hft.item_version_current_primary VALUES(NEW.legal_entity_id,NEW.item_code,NEW.version_code,NEW.media_id);
 END IF;
 RETURN NEW;
END $fn$;
CREATE FUNCTION hft.hf102_primary_revoke_v1() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
 SET search_path=pg_catalog,pg_temp AS $fn$
BEGIN
 DELETE FROM hft.item_version_current_primary
 WHERE (legal_entity_id,item_code,version_code,media_id)=(NEW.legal_entity_id,NEW.item_code,NEW.version_code,NEW.media_id);
 RETURN NEW;
END $fn$;
CREATE TRIGGER hf102_current_primary_insert AFTER INSERT ON hft.item_version_photo_link FOR EACH ROW EXECUTE FUNCTION hft.hf102_primary_link_v1();
CREATE TRIGGER hf102_current_primary_revoke AFTER INSERT ON hft.item_version_photo_link_revocation FOR EACH ROW EXECUTE FUNCTION hft.hf102_primary_revoke_v1();
ALTER TABLE hft.item_version_photo_link ENABLE ALWAYS TRIGGER hf102_current_primary_insert;
ALTER TABLE hft.item_version_photo_link_revocation ENABLE ALWAYS TRIGGER hf102_current_primary_revoke;
REVOKE ALL ON FUNCTION hft.hf102_primary_link_v1(),hft.hf102_primary_revoke_v1() FROM PUBLIC;
REVOKE ALL ON hft.item_version_current_primary FROM PUBLIC;
-- Projection uniqueness is in place before replacing obsolete index.
DROP INDEX hft.item_version_one_active_primary_v1;
GRANT USAGE ON SCHEMA hft TO hft_r1_qr_media_owner;
GRANT SELECT ON hft.item,hft.item_version_catalog,hft.item_version_photo_coverage_v1,hft.warehouse,hft.location,hft.supplier,hft.employee,hft.supplier_invoice,hft.grn,hft.grn_partial_receipt,hft.material_issue,hft.material_return,hft.opening_count_session,hft.serial_registry,hft.stock_account,hft.item_version_current_primary,hft.item_photo_asset TO hft_r1_qr_media_owner;
GRANT INSERT ON hft.item_photo_asset,hft.item_version_photo_link,hft.item_version_photo_link_revocation TO hft_r1_qr_media_owner;
GRANT REFERENCES ON hft.item_version_catalog TO hft_r1_qr_media_owner;
RESET ROLE;
SET LOCAL ROLE hft_r1_roles_owner;
GRANT USAGE ON SCHEMA hft_app_roles TO hft_r1_qr_media_owner;
GRANT SELECT,REFERENCES ON hft_app_roles.scope_lock TO hft_r1_qr_media_owner;
RESET ROLE;
SET LOCAL ROLE hft_r1_employee_login_owner;
GRANT USAGE ON SCHEMA hft_employee_login TO hft_r1_qr_media_owner;
GRANT EXECUTE ON FUNCTION hft_employee_login.employee_login_context_v1(text,text,text,text,bigint,bigint) TO hft_r1_qr_media_owner;
RESET ROLE;
SET LOCAL ROLE hft_r1_qr_media_owner;
ALTER DEFAULT PRIVILEGES REVOKE EXECUTE ON FUNCTIONS FROM PUBLIC;
-- HF102 governed labels and persistent version-specific photo captures.
-- Forward candidate ONLY. No live activation, stock writer, runtime grant or master import.
-- Requires canonical HF100, admitted HF101 and existing item-version/photo catalog.
-- All new objects belong to a dedicated NOLOGIN owner. Existing canonical rows
-- are read only. Runtime may receive only the explicit dispatch EXECUTE after admission.
CREATE SCHEMA hft_qr_media;
REVOKE ALL ON SCHEMA hft_qr_media FROM PUBLIC;
CREATE TABLE hft_qr_media.label(
 code text PRIMARY KEY DEFAULT ('HFTQ2-'||gen_random_uuid()::text),
 alias text UNIQUE CHECK(alias IS NULL OR (length(alias) BETWEEN 1 AND 128 AND alias=btrim(alias) AND alias!~'[[:cntrl:]]' AND alias NOT LIKE 'HFTQ2-%')),
 legal_entity_id text NOT NULL,site_id text NOT NULL,warehouse_id text NOT NULL,
 kind text NOT NULL CHECK(kind IN('ITEM','LOCATION','BATCH','SERIAL','SUPPLIER','INVOICE','GRN','QC','EMPLOYEE','ISSUE','RETURN','COUNT','TRANSFER')),
 identity jsonb NOT NULL CHECK(jsonb_typeof(identity)='object'),
 issued_by text NOT NULL, evidence_sha256 text NOT NULL CHECK(evidence_sha256~'^[0-9a-f]{64}$' AND evidence_sha256<>repeat('0',64)),
 issued_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 UNIQUE(legal_entity_id,site_id,warehouse_id,kind,identity),
 FOREIGN KEY(legal_entity_id,site_id,warehouse_id) REFERENCES hft_app_roles.scope_lock
);
CREATE TABLE hft_qr_media.label_event(
 event_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),code text NOT NULL REFERENCES hft_qr_media.label(code),
 action text NOT NULL CHECK(action IN('ISSUE','REPRINT','REVOKE')),
 actor_subject text NOT NULL,reason text NOT NULL CHECK(length(btrim(reason)) BETWEEN 8 AND 500),
 occurred_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
CREATE UNIQUE INDEX qr_label_one_revocation ON hft_qr_media.label_event(code) WHERE action='REVOKE';
CREATE TABLE hft_qr_media.photo_capture(
 capture_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 legal_entity_id text NOT NULL,site_id text NOT NULL,warehouse_id text NOT NULL,
 item_code text NOT NULL,version_code text NOT NULL,
 photo_role text NOT NULL CHECK(photo_role IN('PRIMARY','FRONT','SIDE','BACK','LABEL','DETAIL')),
 previous_capture_id uuid UNIQUE REFERENCES hft_qr_media.photo_capture(capture_id),
 content_sha256 text NOT NULL CHECK(content_sha256~'^[0-9a-f]{64}$'),
 mime_type text NOT NULL CHECK(mime_type IN('image/jpeg','image/png','image/webp')),
 width integer NOT NULL CHECK(width BETWEEN 128 AND 4096),
 height integer NOT NULL CHECK(height BETWEEN 128 AND 4096),
 image_bytes bytea NOT NULL CHECK(octet_length(image_bytes) BETWEEN 1 AND 1048576),
 rights_evidence_sha256 text NOT NULL CHECK(rights_evidence_sha256~'^[0-9a-f]{64}$' AND rights_evidence_sha256<>repeat('0',64)),
 captured_by text NOT NULL,captured_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 CHECK(content_sha256=encode(sha256(image_bytes),'hex')),
 FOREIGN KEY(legal_entity_id,site_id,warehouse_id) REFERENCES hft_app_roles.scope_lock,
 FOREIGN KEY(legal_entity_id,item_code,version_code) REFERENCES hft.item_version_catalog(legal_entity_id,item_code,version_code)
);
CREATE UNIQUE INDEX photo_capture_initial_scope ON hft_qr_media.photo_capture
 (legal_entity_id,site_id,warehouse_id,item_code,version_code,photo_role) WHERE previous_capture_id IS NULL;
CREATE TABLE hft_qr_media.photo_publication(
 capture_id uuid PRIMARY KEY REFERENCES hft_qr_media.photo_capture(capture_id),
 previous_primary_id uuid,
 approved_by text NOT NULL,approval_evidence_sha256 text NOT NULL CHECK(approval_evidence_sha256~'^[0-9a-f]{64}$' AND approval_evidence_sha256<>repeat('0',64)),
 reason text NOT NULL CHECK(length(btrim(reason)) BETWEEN 8 AND 500),
 approved_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
CREATE FUNCTION hft_qr_media.deny_change_v1() RETURNS trigger LANGUAGE plpgsql
 SET search_path=pg_catalog,pg_temp AS $fn$
BEGIN RAISE EXCEPTION 'HF102_IMMUTABLE_EVIDENCE'; END $fn$;
DO $triggers$ DECLARE t text; BEGIN
 FOREACH t IN ARRAY ARRAY['label','label_event','photo_capture','photo_publication'] LOOP
  EXECUTE format('CREATE TRIGGER immutable_evidence BEFORE UPDATE OR DELETE OR TRUNCATE ON hft_qr_media.%I FOR EACH STATEMENT EXECUTE FUNCTION hft_qr_media.deny_change_v1()',t);
  EXECUTE format('ALTER TABLE hft_qr_media.%I ENABLE ALWAYS TRIGGER immutable_evidence',t);
 END LOOP;
END $triggers$;

-- Re-resolve from the actual canonical record at issuance AND use. Never
-- resolve a browser-supplied identity as an authorized label, or derive quantity.
CREATE FUNCTION hft_qr_media.canonical_identity_v1(e text,s text,w text,k text,v jsonb)
 RETURNS jsonb LANGUAGE plpgsql STABLE SET search_path=pg_catalog,pg_temp AS $fn$
DECLARE result jsonb; item text; ver text; obj text; tr text;
BEGIN
 IF jsonb_typeof(v) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'HF102_IDENTITY_DENIED'; END IF;
 IF k IN('ITEM','SERIAL','BATCH') THEN
  item:=v->>'itemCode';ver:=v->>'productVersion';
  IF v IS DISTINCT FROM (CASE k WHEN 'ITEM' THEN jsonb_build_object('itemCode',item,'productVersion',ver)
    WHEN 'SERIAL' THEN jsonb_build_object('itemCode',item,'productVersion',ver,'serialNo',v->>'serialNo')
    ELSE jsonb_build_object('itemCode',item,'productVersion',ver,'batchNo',v->>'batchNo') END)
    OR item IS NULL OR ver IS NULL THEN RAISE EXCEPTION 'HF102_IDENTITY_DENIED'; END IF;
  SELECT jsonb_build_object('itemCode',i.item_code,'productVersion',p.version_code,'uom',i.uom,'controlType',i.control_type)
   INTO result FROM hft.item i JOIN hft.item_version_catalog p USING(legal_entity_id,item_code)
   WHERE i.legal_entity_id=e AND i.item_code=item AND i.active AND p.version_code=ver AND p.state='ACTIVE';
  IF result IS NULL THEN RAISE EXCEPTION 'HF102_CANONICAL_IDENTITY_UNAVAILABLE'; END IF;
  IF k='SERIAL' THEN
   tr:=v->>'serialNo';
   IF result->>'controlType'<>'SERIAL' OR tr IS NULL OR tr='' OR NOT EXISTS(SELECT 1 FROM pg_attribute WHERE attrelid='hft.serial_registry'::regclass AND attname='product_version_code' AND NOT attisdropped) THEN RAISE EXCEPTION 'HF102_VERSIONED_TRACEABILITY_NOT_ADMITTED'; END IF;
   IF NOT EXISTS(SELECT 1 FROM hft.serial_registry x WHERE x.legal_entity_id=e AND x.warehouse_id=w AND x.item_code=item AND x.product_version_code=ver AND x.serial_no=tr) THEN RAISE EXCEPTION 'HF102_CANONICAL_IDENTITY_UNAVAILABLE'; END IF;
   result:=result||jsonb_build_object('serialNo',tr);
  ELSIF k='BATCH' THEN
   tr:=v->>'batchNo';
   IF result->>'controlType'<>'BATCH' OR tr IS NULL OR tr='' OR NOT EXISTS(SELECT 1 FROM pg_attribute WHERE attrelid='hft.stock_account'::regclass AND attname='product_version_code' AND NOT attisdropped) THEN RAISE EXCEPTION 'HF102_VERSIONED_TRACEABILITY_NOT_ADMITTED'; END IF;
   IF NOT EXISTS(SELECT 1 FROM hft.stock_account x WHERE x.legal_entity_id=e AND x.warehouse_id=w AND x.site_id=s AND x.item_code=item AND x.product_version_code=ver AND x.batch_key=tr) THEN RAISE EXCEPTION 'HF102_CANONICAL_IDENTITY_UNAVAILABLE'; END IF;
   result:=result||jsonb_build_object('batchNo',tr);
  END IF;
 ELSE
  obj:=v->>'id';
  IF obj IS NULL OR obj='' OR v IS DISTINCT FROM jsonb_build_object('id',obj) THEN RAISE EXCEPTION 'HF102_IDENTITY_DENIED'; END IF;
  CASE k
   WHEN 'LOCATION' THEN
    SELECT jsonb_build_object('locationId',l.location_id,'leaf',NOT EXISTS(SELECT 1 FROM hft.location c WHERE c.legal_entity_id=e AND c.warehouse_id=w AND c.parent_location_id=l.location_id))
     INTO result FROM hft.location l WHERE l.legal_entity_id=e AND l.warehouse_id=w AND l.location_id=obj AND l.active;
   WHEN 'SUPPLIER' THEN SELECT jsonb_build_object('supplierId',x.supplier_id) INTO result FROM hft.supplier x WHERE x.legal_entity_id=e AND x.supplier_id=obj AND x.active;
   WHEN 'EMPLOYEE' THEN SELECT jsonb_build_object('employeeId',x.employee_id) INTO result FROM hft.employee x WHERE x.legal_entity_id=e AND x.site_id=s AND x.employee_id=obj AND x.active;
   WHEN 'INVOICE' THEN SELECT jsonb_build_object('supplierId',x.supplier_id,'invoiceNumber',x.invoice_key) INTO result FROM hft.supplier_invoice x JOIN hft.supplier p USING(legal_entity_id,supplier_id) WHERE x.legal_entity_id=e AND x.id::text=obj AND x.status='VERIFIED' AND p.active;
   WHEN 'GRN' THEN SELECT jsonb_build_object('grnId',x.id::text,'supplierId',x.supplier_id,'invoiceNumber',x.invoice_key) INTO result FROM hft.grn x JOIN hft.supplier p USING(legal_entity_id,supplier_id) WHERE x.legal_entity_id=e AND x.warehouse_id=w AND x.id::text=obj AND x.status<>'CANCELLED' AND p.active;
   WHEN 'QC' THEN SELECT jsonb_build_object('grnId',g.id::text,'receiptKey',x.receipt_key) INTO result FROM hft.grn_partial_receipt x JOIN hft.grn g ON g.id=x.grn_id WHERE g.legal_entity_id=e AND g.warehouse_id=w AND x.id::text=obj AND g.status<>'CANCELLED';
   WHEN 'ISSUE' THEN SELECT jsonb_build_object('issueDocumentId',x.id::text,'employeeId',x.employee_id) INTO result FROM hft.material_issue x WHERE x.legal_entity_id=e AND x.warehouse_id=w AND x.id::text=obj AND x.status<>'CANCELLED';
   WHEN 'RETURN' THEN SELECT jsonb_build_object('returnDocumentId',x.id::text,'employeeId',g.employee_id) INTO result FROM hft.material_return x JOIN hft.material_issue g ON g.id=x.issue_id WHERE g.legal_entity_id=e AND g.warehouse_id=w AND x.id::text=obj AND x.status<>'REJECTED' AND g.status<>'CANCELLED';
   WHEN 'COUNT' THEN SELECT jsonb_build_object('sessionId',x.id::text,'stockEpoch',x.stock_epoch) INTO result FROM hft.opening_count_session x WHERE x.legal_entity_id=e AND x.warehouse_id=w AND x.id::text=obj AND x.status NOT IN('REJECTED','POSTED');
   WHEN 'TRANSFER' THEN
    IF to_regclass('hft.ops_a2_transfer_document') IS NULL THEN RAISE EXCEPTION 'HF102_TRANSFER_SOURCE_NOT_ADMITTED'; END IF;
    SELECT jsonb_build_object('transferDocumentId',x.id::text,'itemCode',x.item_code,'productVersion',x.product_version_code,'sourceLeafId',x.source_leaf,'destinationLeafId',x.destination_leaf)
     INTO result FROM hft.ops_a2_transfer_document x WHERE x.legal_entity_id=e AND x.site_id=s AND x.warehouse_id=w AND x.id::text=obj AND x.status NOT IN('CANCELLED','MOVED');
   ELSE RAISE EXCEPTION 'HF102_KIND_NOT_SUPPORTED';
  END CASE;
 END IF;
 IF result IS NULL THEN RAISE EXCEPTION 'HF102_CANONICAL_IDENTITY_UNAVAILABLE'; END IF;
 RETURN result;
END $fn$;

CREATE FUNCTION hft_qr_media.dispatch_v1(e text,employee text,subject text,person text,login_version bigint,employee_version bigint,s text,w text,p jsonb)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER VOLATILE SET search_path=pg_catalog,pg_temp AS $fn$
DECLARE ctx jsonb; owner_allowed boolean; read_allowed boolean; action text; k text; code_value text; labelrow hft_qr_media.label%ROWTYPE; identity_result jsonb; reason text; ev text;
 item text; ver text; angle text; previous_id uuid; head_id uuid; primary_id uuid; capture hft_qr_media.photo_capture%ROWTYPE; bytes bytea; mime text; width_value int; height_value int;
BEGIN
 ctx:=hft_employee_login.employee_login_context_v1(e,employee,subject,person,login_version,employee_version);
 IF ctx->>'siteId' IS DISTINCT FROM s OR NOT EXISTS(SELECT 1 FROM hft_app_roles.scope_lock WHERE legal_entity_id=e AND site_id=s AND warehouse_id=w)
 OR NOT EXISTS(SELECT 1 FROM hft.warehouse WHERE legal_entity_id=e AND warehouse_id=w AND site_id=s AND active) THEN RAISE EXCEPTION 'HF102_SCOPE_DENIED' USING ERRCODE='42501'; END IF;
 SELECT COALESCE(bool_or(period->'roles' @> '["OWNER_ADMIN"]'::jsonb),false),
 COALESCE(bool_or(period->'roles' ?| ARRAY['OWNER_ADMIN','STORES_IN_CHARGE','STORES_OPERATOR','STORES_CHECKER','QC_INSPECTOR','PROCUREMENT','INVENTORY_AUDITOR','VIEWER'] OR period->'modulePermissions' ? 'module.ITEMS.read'),false)
 INTO owner_allowed,read_allowed
 FROM jsonb_array_elements(ctx->'assignments') a CROSS JOIN LATERAL jsonb_array_elements(a->'periods') period
 WHERE a->'scope'->>'legalEntityId'=e AND a->'scope'->>'siteId'=s AND a->'scope'->>'warehouseId'=w
 AND (period->>'from')::timestamptz<=clock_timestamp() AND (period->>'to' IS NULL OR (period->>'to')::timestamptz>clock_timestamp());
 IF NOT read_allowed OR jsonb_typeof(p) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'HF102_ACCESS_DENIED' USING ERRCODE='42501'; END IF;
 action:=p->>'action';
 IF action IN('ISSUE_LABEL','REPRINT','REVOKE','CAPTURE','PUBLISH_PRIMARY') THEN
  IF NOT owner_allowed OR current_setting('transaction_isolation')<>'serializable' THEN RAISE EXCEPTION 'HF102_WRITE_DENIED' USING ERRCODE='42501'; END IF;
  PERFORM pg_advisory_xact_lock(1212568624,102);
 END IF;
 IF action='ISSUE_LABEL' THEN
  k:=p->>'kind';reason:=p->>'reason';ev:=p->>'evidenceSha256';
  IF reason IS NULL OR ev IS NULL OR length(btrim(reason)) NOT BETWEEN 8 AND 500 THEN RAISE EXCEPTION 'HF102_EVIDENCE_REQUIRED'; END IF;
  identity_result:=hft_qr_media.canonical_identity_v1(e,s,w,k,p->'identity');
  INSERT INTO hft_qr_media.label(alias,legal_entity_id,site_id,warehouse_id,kind,identity,issued_by,evidence_sha256)
   VALUES(NULLIF(p->>'alias',''),e,s,w,k,p->'identity',subject,ev) RETURNING * INTO labelrow;
  INSERT INTO hft_qr_media.label_event(code,action,actor_subject,reason) VALUES(labelrow.code,'ISSUE',subject,btrim(reason));
 ELSIF action IN('RESOLVE','REPRINT','REVOKE') THEN
  code_value:=p->>'code';
  IF code_value IS NULL OR length(code_value) NOT BETWEEN 1 AND 128 THEN RAISE EXCEPTION 'HF102_CODE_DENIED'; END IF;
  SELECT * INTO labelrow FROM hft_qr_media.label l WHERE (l.code=code_value OR l.alias=code_value)
    AND l.legal_entity_id=e AND l.site_id=s AND l.warehouse_id=w;
  IF NOT FOUND OR EXISTS(SELECT 1 FROM hft_qr_media.label_event x WHERE x.code=labelrow.code AND x.action='REVOKE') THEN RAISE EXCEPTION 'HF102_LABEL_UNKNOWN_OR_REVOKED'; END IF;
  IF action<>'REVOKE' THEN identity_result:=hft_qr_media.canonical_identity_v1(e,s,w,labelrow.kind,labelrow.identity); END IF;
  IF action<>'RESOLVE' THEN
   reason:=p->>'reason';IF reason IS NULL OR length(btrim(reason)) NOT BETWEEN 8 AND 500 THEN RAISE EXCEPTION 'HF102_REASON_REQUIRED'; END IF;
   INSERT INTO hft_qr_media.label_event(code,action,actor_subject,reason) VALUES(labelrow.code,action,subject,btrim(reason));
  END IF;
 ELSIF action='CAPTURE' THEN
  item:=p->>'itemCode';ver:=p->>'productVersion';angle:=p->>'photoRole';ev:=p->>'rightsEvidenceSha256';
  IF NOT EXISTS(SELECT 1 FROM hft.item_version_catalog WHERE legal_entity_id=e AND item_code=item AND version_code=ver) THEN RAISE EXCEPTION 'HF102_VERSION_UNAVAILABLE'; END IF;
  IF p->>'expectedPreviousId' IS NULL THEN RAISE EXCEPTION 'HF102_EXPECTED_CAPTURE_REQUIRED'; END IF;
  previous_id:=NULLIF(p->>'expectedPreviousId','')::uuid;
  SELECT c.capture_id INTO head_id FROM hft_qr_media.photo_capture c WHERE c.legal_entity_id=e AND c.site_id=s AND c.warehouse_id=w AND c.item_code=item AND c.version_code=ver AND c.photo_role=angle
   AND NOT EXISTS(SELECT 1 FROM hft_qr_media.photo_capture next WHERE next.previous_capture_id=c.capture_id);
  IF head_id IS DISTINCT FROM previous_id THEN RAISE EXCEPTION 'HF102_CAPTURE_REVISION_CONFLICT'; END IF;
  IF p->>'imageBase64' IS NULL OR length(p->>'imageBase64')>1398104 THEN RAISE EXCEPTION 'HF102_PHOTO_SIZE_DENIED'; END IF;
  bytes:=decode(p->>'imageBase64','base64');mime:=p->>'mimeType';width_value:=(p->>'width')::int;height_value:=(p->>'height')::int;
  -- Byte integrity is enforced in the table; the server also validates actual
  -- encoded dimensions. These are PENDING captures, not approved photos.
  IF mime IS NULL OR NOT (CASE mime WHEN 'image/png' THEN substring(bytes from 1 for 8)=decode('89504e470d0a1a0a','hex') WHEN 'image/jpeg' THEN substring(bytes from 1 for 2)=decode('ffd8','hex') WHEN 'image/webp' THEN substring(bytes from 1 for 4)=convert_to('RIFF','UTF8') AND substring(bytes from 9 for 4)=convert_to('WEBP','UTF8') ELSE false END) THEN RAISE EXCEPTION 'HF102_PHOTO_MAGIC_DENIED'; END IF;
  INSERT INTO hft_qr_media.photo_capture(legal_entity_id,site_id,warehouse_id,item_code,version_code,photo_role,previous_capture_id,content_sha256,mime_type,width,height,image_bytes,rights_evidence_sha256,captured_by)
   VALUES(e,s,w,item,ver,angle,previous_id,p->>'sha256',mime,width_value,height_value,bytes,ev,subject) RETURNING * INTO capture;
  RETURN jsonb_build_object('state','PENDING_CAPTURE_SAVED','captureId',capture.capture_id,'itemCode',item,'productVersion',ver,'photoRole',angle,'sha256',capture.content_sha256,'previousCaptureId',capture.previous_capture_id,'stockChanged',false);
 ELSIF action='PUBLISH_PRIMARY' THEN
  IF p->'confirm' IS DISTINCT FROM 'true'::jsonb OR p->>'expectedPrimaryId' IS NULL THEN RAISE EXCEPTION 'HF102_PUBLICATION_CONFIRMATION_REQUIRED'; END IF;
  item:=p->>'itemCode';ver:=p->>'productVersion';ev:=p->>'approvalEvidenceSha256';reason:=p->>'reason';
  IF ev IS NULL OR ev!~'^[0-9a-f]{64}$' OR ev=repeat('0',64) OR reason IS NULL OR length(btrim(reason)) NOT BETWEEN 8 AND 500 THEN RAISE EXCEPTION 'HF102_PUBLICATION_EVIDENCE_REQUIRED'; END IF;
  SELECT * INTO capture FROM hft_qr_media.photo_capture c WHERE c.capture_id::text=p->>'captureId' AND c.legal_entity_id=e AND c.site_id=s AND c.warehouse_id=w AND c.item_code=item AND c.version_code=ver AND c.photo_role='PRIMARY';
  IF NOT FOUND OR EXISTS(SELECT 1 FROM hft_qr_media.photo_capture next WHERE next.previous_capture_id=capture.capture_id)
   OR EXISTS(SELECT 1 FROM hft_qr_media.photo_publication x WHERE x.capture_id=capture.capture_id)
   THEN RAISE EXCEPTION 'HF102_CURRENT_UNPUBLISHED_CAPTURE_REQUIRED'; END IF;
  SELECT media_id INTO primary_id FROM hft.item_version_current_primary WHERE legal_entity_id=e AND item_code=item AND version_code=ver;
  IF primary_id IS DISTINCT FROM NULLIF(p->>'expectedPrimaryId','')::uuid THEN RAISE EXCEPTION 'HF102_PRIMARY_REVISION_CONFLICT'; END IF;
  IF primary_id IS NOT NULL THEN
   INSERT INTO hft.item_version_photo_link_revocation(legal_entity_id,item_code,version_code,media_id,revoked_by,reason,decision_evidence_sha256)
   VALUES(e,item,ver,primary_id,subject,btrim(reason),ev);
  END IF;
  INSERT INTO hft.item_photo_asset(legal_entity_id,item_code,captured_version_code,media_id,sha256,mime_type,byte_size,width,height,storage_key,source,rights_evidence_sha256,review_state,verified_by,verified_at)
   VALUES(e,item,ver,capture.capture_id,capture.content_sha256,capture.mime_type,octet_length(capture.image_bytes),capture.width,capture.height,'hft-item-media/'||capture.capture_id::text,'HFT_CAPTURE',capture.rights_evidence_sha256,'APPROVED',subject,clock_timestamp());
  INSERT INTO hft.item_version_photo_link(legal_entity_id,item_code,version_code,media_id,photo_role,linked_by)
   VALUES(e,item,ver,capture.capture_id,'PRIMARY',subject);
  INSERT INTO hft_qr_media.photo_publication(capture_id,previous_primary_id,approved_by,approval_evidence_sha256,reason)
   VALUES(capture.capture_id,primary_id,subject,ev,btrim(reason));
  IF NOT EXISTS(SELECT 1 FROM hft.item_version_current_primary WHERE legal_entity_id=e AND item_code=item AND version_code=ver AND media_id=capture.capture_id)
   OR NOT EXISTS(SELECT 1 FROM hft.item_version_photo_coverage_v1 WHERE legal_entity_id=e AND item_code=item AND version_code=ver AND approved_primary_count=1)
   THEN RAISE EXCEPTION 'HF102_PUBLICATION_READBACK_DENIED'; END IF;
  RETURN jsonb_build_object('state','PRIMARY_PUBLISHED','mediaId',capture.capture_id,'itemCode',item,'productVersion',ver,'sha256',capture.content_sha256,'previousPrimaryId',primary_id,'stockChanged',false);
 ELSIF action='PHOTO_APPROVED' THEN
  SELECT c.* INTO capture FROM hft_qr_media.photo_capture c
   JOIN hft_qr_media.photo_publication p1 USING(capture_id)
   JOIN hft.item_version_current_primary cp ON (cp.legal_entity_id,cp.item_code,cp.version_code,cp.media_id)=(c.legal_entity_id,c.item_code,c.version_code,c.capture_id)
   JOIN hft.item_photo_asset a ON (a.legal_entity_id,a.item_code,a.captured_version_code,a.media_id)=(cp.legal_entity_id,cp.item_code,cp.version_code,cp.media_id)
   WHERE c.legal_entity_id=e AND c.item_code=p->>'itemCode' AND c.version_code=p->>'productVersion'
   AND c.capture_id::text=p->>'mediaId' AND a.review_state='APPROVED' AND a.sha256=c.content_sha256 AND a.mime_type=c.mime_type AND a.byte_size=octet_length(c.image_bytes) AND a.width=c.width AND a.height=c.height;
  IF NOT FOUND THEN RAISE EXCEPTION 'HF102_APPROVED_PHOTO_UNAVAILABLE'; END IF;
  RETURN jsonb_build_object('state','APPROVED_PHOTO_READ','mediaId',capture.capture_id,'itemCode',capture.item_code,'productVersion',capture.version_code,'sha256',capture.content_sha256,'mimeType',capture.mime_type,'width',capture.width,'height',capture.height,'imageBase64',replace(encode(capture.image_bytes,'base64'),E'\n',''),'stockChanged',false);
 ELSIF action='PHOTO_READ' THEN
  IF NOT owner_allowed THEN RAISE EXCEPTION 'HF102_CAPTURE_READ_DENIED' USING ERRCODE='42501'; END IF;
  SELECT * INTO capture FROM hft_qr_media.photo_capture c WHERE c.capture_id::text=p->>'captureId' AND c.legal_entity_id=e AND c.site_id=s AND c.warehouse_id=w AND c.item_code=p->>'itemCode' AND c.version_code=p->>'productVersion';
  IF NOT FOUND THEN RAISE EXCEPTION 'HF102_CAPTURE_UNAVAILABLE'; END IF;
  RETURN jsonb_build_object('state','PENDING_CAPTURE_READ','captureId',capture.capture_id,'itemCode',capture.item_code,'productVersion',capture.version_code,'photoRole',capture.photo_role,'sha256',capture.content_sha256,'mimeType',capture.mime_type,'width',capture.width,'height',capture.height,'imageBase64',replace(encode(capture.image_bytes,'base64'),E'\n',''),'previousCaptureId',capture.previous_capture_id,'stockChanged',false);
 ELSIF action='PHOTO_CENSUS' THEN
  IF NOT owner_allowed THEN RAISE EXCEPTION 'HF102_CAPTURE_READ_DENIED' USING ERRCODE='42501'; END IF;
  item:=p->>'itemCode';
  SELECT COALESCE(jsonb_agg(jsonb_build_object('productVersion',v.version_code,'versionState',v.state,'approvedPrimaryCount',cov.approved_primary_count,'approvedPrimaryMediaId',(SELECT cp.media_id FROM hft.item_version_current_primary cp WHERE cp.legal_entity_id=e AND cp.item_code=item AND cp.version_code=v.version_code),'pendingCaptures',COALESCE((SELECT jsonb_agg(jsonb_build_object('captureId',c.capture_id,'photoRole',c.photo_role,'sha256',c.content_sha256,'previousCaptureId',c.previous_capture_id,'published',EXISTS(SELECT 1 FROM hft_qr_media.photo_publication pp WHERE pp.capture_id=c.capture_id)) ORDER BY c.captured_at,c.capture_id) FROM hft_qr_media.photo_capture c WHERE c.legal_entity_id=e AND c.site_id=s AND c.warehouse_id=w AND c.item_code=item AND c.version_code=v.version_code),'[]'::jsonb)) ORDER BY v.version_code),'[]'::jsonb)
  INTO identity_result FROM hft.item_version_catalog v JOIN hft.item_version_photo_coverage_v1 cov USING(legal_entity_id,item_code,version_code) WHERE v.legal_entity_id=e AND v.item_code=item;
  RETURN jsonb_build_object('state','PHOTO_CENSUS','itemCode',item,'versions',identity_result,'stockChanged',false);
 ELSE RAISE EXCEPTION 'HF102_ACTION_DENIED';
 END IF;
 RETURN jsonb_build_object('state',CASE action WHEN 'ISSUE_LABEL' THEN 'LABEL_ISSUED' WHEN 'REPRINT' THEN 'LABEL_REPRINTED' WHEN 'REVOKE' THEN 'LABEL_REVOKED' ELSE 'LABEL_RESOLVED' END,'code',labelrow.code,'kind',labelrow.kind,'legalEntityId',e,'siteId',s,'warehouseId',w,'fields',identity_result,'stockChanged',false);
END $fn$;
REVOKE ALL ON ALL TABLES IN SCHEMA hft_qr_media FROM PUBLIC;
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA hft_qr_media FROM PUBLIC;
-- No runtime grants here. Approval is explicit and independent of capture.
-- Install the guarded effective-primary projection first. No stock grants.
GRANT USAGE ON SCHEMA hft_qr_media TO hft_r1_qr_media_np_login;
GRANT EXECUTE ON FUNCTION hft_qr_media.dispatch_v1(text,text,text,text,bigint,bigint,text,text,jsonb) TO hft_r1_qr_media_np_login;
RESET ROLE;
REVOKE CREATE ON DATABASE hft_r1_retained_masters_np077 FROM hft_r1_qr_media_owner;
REVOKE hft_engineering,hft_r1_roles_owner,hft_r1_employee_login_owner,hft_r1_qr_media_owner FROM hft_r1_retained_masters_np077_owner GRANTED BY CURRENT_USER;
DO $hf102_postflight$ DECLARE preserved_row record; n bigint; d text; BEGIN
 IF (SELECT count(*) FROM hft.schema_revision)<>6 OR EXISTS(SELECT 1 FROM (VALUES (1,'8e7253652591c5ce7ef3935d0dc8893e4f503479fa59e7748583ec9ec2215723'),(2,'6e1981c6314b604f470c4a5d9e7c255891fc7e3f693e5cde7780ea77ff12da36'),(3,'bf8a4987d1f3c82f3016a1d340edb79a6d238229e23f28dbc65cc75c0a181cf8'),(4,'27375f432d476e8e88f8402af1970422d62de898a1fbcc91a9ec30efce79d7e2'),(5,'01fe977d55540b31cf6a0691e88969ecb01c63e6e25d30c75e5c06a61b70aedf'),(6,'664c7fcb57bbc699cc8cd727046e8a1048ecb89792d27abe1dd3aef024754044')) e(version,sha) LEFT JOIN hft.schema_revision s USING(version) WHERE s.sha256 IS DISTINCT FROM e.sha) THEN RAISE EXCEPTION 'HF102_FROZEN_REVISIONS_DRIFT'; END IF;
 IF (SELECT count(*) FROM public.hf100_install_receipt)<>3 OR EXISTS(SELECT 1 FROM (VALUES (0,'64148e6ae7286e034faa9f7c7c39432485ef25a2891beabb94558644536a609f'),(1,'cbaad8ae22f319115da42f016e475b36e46ff932339970d1d71ada0b5ebf645c'),(2,'d84b60c0e780bd10e51a22466e8d53275ee9fbfd30a17dc4b421a575ec05c190')) e(seq,sha) LEFT JOIN public.hf100_install_receipt s USING(seq) WHERE s.sha IS DISTINCT FROM e.sha OR encode(sha256(convert_to(s.raw,'UTF8')),'hex') IS DISTINCT FROM e.sha) THEN RAISE EXCEPTION 'HF102_HF100_REGISTRY_DRIFT'; END IF;
 IF (SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='hft_employee_login')<>8 OR EXISTS(SELECT 1 FROM (VALUES ('employee_login_audit_immutable_v1','','b4136984bc538456d0ce26cded727d85ace3671977e84e93e0a1fbeb62d4bb81',false),('employee_login_context_v1','text, text, text, text, bigint, bigint','60f09abd2701c1dda282ff648a0fe8cd7cf0a58d241a6c02022238bcdebf5d29',true),('employee_google_claim_v1','text, text','3850b35eed972075d4e8ed9f737353d6f56bcb3ecd37a61ddb5267e9c46c7982',true),('employee_email_register_v1','text, text, text, bigint, text, text, text, bigint, bigint, text, text','1dee0046691028076992149f3a8cbb81ae3c362ebd0a76b4265c4ea4acd7cd80',true),('employee_email_target_v1','text, text, text, text, text, bigint, bigint, text','9ac8654cb6153dbdf07a7148cc924a1812320cab8148c91e15a73f906508508a',true),('employee_session_assert_v1','text, text, text, text, bigint, bigint, text','7604ece35ea5d30d9de29b84bd4c5d7ae9df29f48b9d19f25d110501c83d8897',true),('employee_directory_v1','text, text, text, text, bigint, bigint, text, text','9753600bab2ead74b99c793c3d6b5af3c0bd974d591a2e34b12c24ec67cdee44',true),('employee_provider_rebind_v1','text, text, text, bigint, bigint, text, text, text, bigint, bigint, text, text, text','7fada1eff115339d701d795f1fd9a96dfd681d46f162470dfb2d7693a577c15c',true)) e(name,args,sha,definer) LEFT JOIN (SELECT p.* FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='hft_employee_login') p ON p.proname=e.name AND oidvectortypes(p.proargtypes)=e.args WHERE p.oid IS NULL OR encode(sha256(convert_to(p.prosrc,'UTF8')),'hex') IS DISTINCT FROM e.sha OR p.prosecdef IS DISTINCT FROM e.definer OR pg_get_userbyid(p.proowner)<>'hft_r1_employee_login_owner' OR has_function_privilege('hft_r1_employee_login_np_login',p.oid,'EXECUTE') IS DISTINCT FROM (p.proname IN ('employee_email_register_v1','employee_email_target_v1','employee_google_claim_v1','employee_login_context_v1','employee_directory_v1','employee_provider_rebind_v1')) OR has_function_privilege('hft_r1_roles_np_login',p.oid,'EXECUTE') IS DISTINCT FROM (p.proname='employee_session_assert_v1')) THEN RAISE EXCEPTION 'HF102_HF101_PIN_DRIFT'; END IF;
 IF EXISTS(SELECT 1 FROM pg_temp.hf102_preserved_catalog a LEFT JOIN pg_temp.hf102_preserved_catalog_v b USING(key) WHERE b.val IS DISTINCT FROM a.val) THEN RAISE EXCEPTION 'HF102_EXISTING_OWNER_ACL_DRIFT'; END IF;
 FOR preserved_row IN SELECT * FROM pg_temp.hf102_preserved_rows LOOP
  EXECUTE format('SELECT count(*),encode(sha256(convert_to(COALESCE(jsonb_agg(to_jsonb(t) ORDER BY to_jsonb(t)::text),''[]''::jsonb)::text,''UTF8'')),''hex'') FROM %I.%I t',preserved_row.schema_name,preserved_row.relation_name) INTO n,d;
  IF n IS DISTINCT FROM preserved_row.row_count OR d IS DISTINCT FROM preserved_row.digest THEN RAISE EXCEPTION 'HF102_EXISTING_ROW_DRIFT:%',preserved_row.schema_name||'.'||preserved_row.relation_name; END IF;
 END LOOP;
 IF (SELECT count(*) FROM pg_roles WHERE rolname IN('hft_r1_p3_master_owner','hft_r1_p3_master_runtime','hft_r1_qr_media_owner','hft_r1_qr_media_np_login') AND NOT (rolcanlogin OR rolinherit OR rolsuper OR rolcreatedb OR rolcreaterole OR rolreplication OR rolbypassrls))<>4 OR EXISTS(SELECT 1 FROM pg_auth_members m JOIN pg_roles r ON r.oid=m.member WHERE r.rolname IN('hft_r1_p3_master_owner','hft_r1_p3_master_runtime','hft_r1_qr_media_owner','hft_r1_qr_media_np_login')) OR EXISTS(SELECT 1 FROM pg_auth_members m JOIN pg_roles r ON r.oid=m.roleid JOIN pg_roles u ON u.oid=m.member WHERE r.rolname IN('hft_engineering','hft_r1_roles_owner','hft_r1_employee_login_owner','hft_r1_qr_media_owner') AND u.rolname=session_user AND (m.inherit_option OR m.set_option)) OR has_database_privilege('hft_r1_qr_media_owner',current_database(),'CREATE') THEN RAISE EXCEPTION 'HF102_ROLE_OR_TEMP_AUTHORITY_DRIFT'; END IF;
 IF (SELECT count(*) FROM pg_namespace WHERE nspname='hft_qr_media' AND pg_get_userbyid(nspowner)='hft_r1_qr_media_owner')<>1 OR (SELECT count(*) FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname='hft_qr_media' AND c.relkind IN('r','p'))<>4 OR (SELECT count(*) FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname='hft_qr_media' AND c.relkind='r' AND c.relname IN('label','label_event','photo_capture','photo_publication') AND pg_get_userbyid(c.relowner)='hft_r1_qr_media_owner')<>4 OR (SELECT count(*) FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname='hft' AND c.relkind='r' AND c.relname IN('item_version_catalog','item_photo_asset','item_version_photo_link','item_version_photo_link_revocation','item_version_current_primary') AND pg_get_userbyid(c.relowner)='hft_engineering')<>5 OR NOT EXISTS(SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname='hft' AND c.relname='item_version_photo_coverage_v1' AND c.relkind='v' AND pg_get_userbyid(c.relowner)='hft_engineering') OR to_regclass('hft.item_version_one_active_primary_v1') IS NOT NULL THEN RAISE EXCEPTION 'HF102_OBJECT_OWNER_OR_COUNT_DENIED'; END IF;
 IF (SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='hft_qr_media' OR (n.nspname='hft' AND p.proname IN('hf102_primary_link_v1','hf102_primary_revoke_v1')))<>5 OR EXISTS(SELECT 1 FROM (VALUES ('hft_qr_media','deny_change_v1','','667e23e264bd96250074b114c22e6763ee003e219f14cea4f87378ad8735ee39',false,'v','hft_r1_qr_media_owner'),('hft_qr_media','canonical_identity_v1','text, text, text, text, jsonb','a224f74cc9066458ec567ecb2a39b490138b32e4e608145faeea879c97dffd17',false,'s','hft_r1_qr_media_owner'),('hft_qr_media','dispatch_v1','text, text, text, text, bigint, bigint, text, text, jsonb','1ba3561c66aa4afbc047d81057c7aada4b1a88f12f34ddaac29f488ffcf7341b',true,'v','hft_r1_qr_media_owner'),('hft','hf102_primary_link_v1','','d267d2c7abe6aed102ff542daae560c89ea9e972fc25e0275a8803efcb0b503b',true,'v','hft_engineering'),('hft','hf102_primary_revoke_v1','','0c392c1faf6deea9f07fff58ea5aa8b5ce8f78d17c8bdc693bcdbeaa51e03b17',true,'v','hft_engineering')) e(ns,name,args,sha,definer,volatility,owner) LEFT JOIN (SELECT p.*,n.nspname FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace) p ON p.nspname=e.ns AND p.proname=e.name AND oidvectortypes(p.proargtypes)=e.args WHERE p.oid IS NULL OR encode(sha256(convert_to(p.prosrc,'UTF8')),'hex') IS DISTINCT FROM e.sha OR p.prosecdef IS DISTINCT FROM e.definer OR p.provolatile::text IS DISTINCT FROM e.volatility OR pg_get_userbyid(p.proowner)<>e.owner OR p.proconfig IS DISTINCT FROM ARRAY['search_path=pg_catalog, pg_temp'] OR EXISTS(SELECT 1 FROM aclexplode(COALESCE(p.proacl,acldefault('f',p.proowner))) a WHERE a.grantee=0 AND a.privilege_type='EXECUTE') OR has_function_privilege('hft_r1_qr_media_np_login',p.oid,'EXECUTE') IS DISTINCT FROM (e.ns='hft_qr_media' AND e.name='dispatch_v1')) THEN RAISE EXCEPTION 'HF102_FUNCTION_PIN_OR_ACL_DENIED'; END IF;
 IF (SELECT count(*) FROM pg_trigger t JOIN pg_class c ON c.oid=t.tgrelid JOIN pg_namespace n ON n.oid=c.relnamespace JOIN pg_proc p ON p.oid=t.tgfoid WHERE n.nspname='hft_qr_media' AND NOT t.tgisinternal AND t.tgname='immutable_evidence' AND t.tgenabled='A' AND t.tgtype=58 AND p.proname='deny_change_v1' AND t.tgqual IS NULL AND t.tgnargs=0)<>4 OR (SELECT count(*) FROM pg_trigger t JOIN pg_class c ON c.oid=t.tgrelid JOIN pg_namespace n ON n.oid=c.relnamespace JOIN pg_proc p ON p.oid=t.tgfoid WHERE n.nspname='hft' AND NOT t.tgisinternal AND (c.relname,t.tgname,p.proname) IN(('item_version_photo_link','hf102_current_primary_insert','hf102_primary_link_v1'),('item_version_photo_link_revocation','hf102_current_primary_revoke','hf102_primary_revoke_v1')) AND t.tgenabled='A' AND t.tgtype=5 AND t.tgqual IS NULL AND t.tgnargs=0)<>2 OR (SELECT count(*) FROM pg_trigger t JOIN pg_class c ON c.oid=t.tgrelid JOIN pg_namespace n ON n.oid=c.relnamespace JOIN pg_proc p ON p.oid=t.tgfoid WHERE n.nspname='hft' AND c.relname IN('item_version_catalog','item_photo_asset','item_version_photo_link','item_version_photo_link_revocation') AND NOT t.tgisinternal AND t.tgname='immutable_'||c.relname AND t.tgenabled<>'D' AND t.tgtype=27 AND p.proname='deny_fact_mutation')<>4 THEN RAISE EXCEPTION 'HF102_IMMUTABLE_TRIGGER_DENIED'; END IF;
 IF NOT has_schema_privilege('hft_r1_qr_media_np_login','hft_qr_media','USAGE') OR has_schema_privilege('hft_r1_qr_media_np_login','hft_qr_media','CREATE') OR EXISTS(SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace WHERE c.relkind IN('r','p','v','m','f') AND left(n.nspname,3)<>'pg_' AND n.nspname<>'information_schema' AND (has_table_privilege('hft_r1_qr_media_np_login',c.oid,'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER,MAINTAIN') OR has_table_privilege('hft_r1_p3_master_runtime',c.oid,'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER,MAINTAIN') OR (CASE WHEN n.nspname='hft_qr_media' THEN false ELSE (has_table_privilege('hft_r1_qr_media_owner',c.oid,'SELECT') IS DISTINCT FROM ((n.nspname||'.'||c.relname) IN ('hft.item','hft.item_version_catalog','hft.item_version_photo_coverage_v1','hft.warehouse','hft.location','hft.supplier','hft.employee','hft.supplier_invoice','hft.grn','hft.grn_partial_receipt','hft.material_issue','hft.material_return','hft.opening_count_session','hft.serial_registry','hft.stock_account','hft.item_version_current_primary','hft.item_photo_asset','hft_app_roles.scope_lock')) OR has_table_privilege('hft_r1_qr_media_owner',c.oid,'INSERT') IS DISTINCT FROM ((n.nspname||'.'||c.relname) IN ('hft.item_photo_asset','hft.item_version_photo_link','hft.item_version_photo_link_revocation')) OR has_table_privilege('hft_r1_qr_media_owner',c.oid,'REFERENCES') IS DISTINCT FROM ((n.nspname||'.'||c.relname) IN ('hft.item_version_catalog','hft_app_roles.scope_lock')) OR has_table_privilege('hft_r1_qr_media_owner',c.oid,'UPDATE,DELETE,TRUNCATE,TRIGGER,MAINTAIN')) END) OR (has_table_privilege('hft_r1_p3_master_owner',c.oid,'SELECT') IS DISTINCT FROM ((n.nspname||'.'||c.relname) IN('hft.item','hft.item_version_photo_coverage_v1','hft.item_photo_asset','hft.item_version_photo_link','hft.item_version_photo_link_revocation'))) OR has_table_privilege('hft_r1_p3_master_owner',c.oid,'INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER,MAINTAIN'))) THEN RAISE EXCEPTION 'HF102_RELATION_PRIVILEGE_DENIED'; END IF;
 IF EXISTS(SELECT 1 FROM pg_attribute at JOIN pg_class c ON c.oid=at.attrelid JOIN pg_namespace n ON n.oid=c.relnamespace WHERE c.relkind IN('r','p','v','m','f') AND left(n.nspname,3)<>'pg_' AND n.nspname<>'information_schema' AND at.attnum>0 AND NOT at.attisdropped AND (has_column_privilege('hft_r1_qr_media_np_login',c.oid,at.attnum,'SELECT,INSERT,UPDATE,REFERENCES') OR has_column_privilege('hft_r1_p3_master_runtime',c.oid,at.attnum,'SELECT,INSERT,UPDATE,REFERENCES') OR (n.nspname<>'hft_qr_media' AND EXISTS(SELECT 1 FROM unnest(ARRAY['SELECT','INSERT','UPDATE','REFERENCES']) priv WHERE has_column_privilege('hft_r1_qr_media_owner',c.oid,at.attnum,priv) AND NOT has_table_privilege('hft_r1_qr_media_owner',c.oid,priv))))) OR EXISTS(SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace WHERE c.relkind='S' AND left(n.nspname,3)<>'pg_' AND n.nspname<>'information_schema' AND (has_sequence_privilege('hft_r1_qr_media_np_login',c.oid,'USAGE,SELECT,UPDATE') OR has_sequence_privilege('hft_r1_p3_master_runtime',c.oid,'USAGE,SELECT,UPDATE'))) THEN RAISE EXCEPTION 'HF102_COLUMN_OR_SEQUENCE_DENIED'; END IF;
 IF EXISTS(SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE left(n.nspname,3)<>'pg_' AND n.nspname<>'information_schema' AND has_function_privilege('hft_r1_qr_media_np_login',p.oid,'EXECUTE') AND NOT(n.nspname='hft_qr_media' AND p.proname='dispatch_v1' AND oidvectortypes(p.proargtypes)='text, text, text, text, bigint, bigint, text, text, jsonb')) OR EXISTS(SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE left(n.nspname,3)<>'pg_' AND n.nspname<>'information_schema' AND has_function_privilege('hft_r1_p3_master_runtime',p.oid,'EXECUTE')) THEN RAISE EXCEPTION 'HF102_EXTRA_EXECUTE_DENIED'; END IF;
 IF EXISTS(SELECT 1 FROM hft.item_version_catalog) OR EXISTS(SELECT 1 FROM hft.item_photo_asset) OR EXISTS(SELECT 1 FROM hft.item_version_photo_link) OR EXISTS(SELECT 1 FROM hft.item_version_photo_link_revocation) OR EXISTS(SELECT 1 FROM hft.item_version_current_primary) OR EXISTS(SELECT 1 FROM hft_qr_media.label) OR EXISTS(SELECT 1 FROM hft_qr_media.label_event) OR EXISTS(SELECT 1 FROM hft_qr_media.photo_capture) OR EXISTS(SELECT 1 FROM hft_qr_media.photo_publication) THEN RAISE EXCEPTION 'HF102_UNAUTHORIZED_BUSINESS_ROWS'; END IF;
 IF clock_timestamp()>=current_setting('hft.hf102_execution_until')::timestamptz THEN RAISE EXCEPTION 'HF102_FORWARD_ADMISSION_EXPIRED_BEFORE_COMMIT'; END IF;
END $hf102_postflight$;
SELECT 'HF102_FORWARD_SCHEMA_NOLOGIN_CATALOG_ACL_PASS'::text;
COMMIT;
