-- HF132 Neon installation candidate; no activation, no operational DML.
-- Native function bodies unchanged from 38ac17eaa8aa35808f1477c934f5239811a16b80, blob 5c65b0e5b15d5a0dfccdb5a36ee0d46b9c8cddc0.
-- Provider transition pattern from HF094 10-role-bootstrap / 20-role-assignment.
-- Execute only through a single atomic transaction on an explicitly verified branch.
-- Qualification on the existing isolated provider branch is required before retained use.
-- HF132 Phase 1: direct employee and master operations. No approval or stock writer.
-- Execute as the admitted installer with grants from the existing object owners.
-- All changes atomic; leave the dedicated service role NOLOGIN until activation.
BEGIN;
SET LOCAL lock_timeout='5s';
SELECT pg_advisory_xact_lock(1212568624,77);
DO $target$
BEGIN
 IF current_database()<>'hft_r1_retained_masters_np077'
 OR (SELECT oid::text FROM pg_database WHERE datname=current_database())<>'16397'
 OR current_setting('server_version_num')<>'180007' OR pg_is_in_recovery()
 OR session_user<>'hft_r1_retained_masters_np077_owner'
 THEN RAISE EXCEPTION 'HF132_TARGET_DENIED'; END IF;
END $target$;
DO $preflight$
BEGIN
 IF to_regnamespace('hft_phase1') IS NOT NULL OR EXISTS(SELECT 1 FROM pg_roles WHERE rolname IN('hft_r1_phase1_owner','hft_r1_phase1_np_login'))
 OR NOT EXISTS(SELECT 1 FROM pg_proc WHERE oid=to_regprocedure('hft_employee_login.employee_login_context_v1(text,text,text,text,bigint,bigint)') AND prosecdef AND encode(sha256(convert_to(prosrc,'UTF8')),'hex')='60f09abd2701c1dda282ff648a0fe8cd7cf0a58d241a6c02022238bcdebf5d29')
 OR NOT EXISTS(SELECT 1 FROM pg_attribute WHERE attrelid='hft.item'::regclass AND attname='description' AND NOT attisdropped)
 THEN RAISE EXCEPTION 'HF132_INSTALLATION_PREREQUISITES_DENIED'; END IF;
END $preflight$;
-- Match existing Neon administrative-only memberships before temporary installation authority.
DO $provider_preflight$
BEGIN
 IF current_user<>session_user OR NOT EXISTS(SELECT 1 FROM pg_database WHERE datname=current_database() AND datdba=(SELECT oid FROM pg_roles WHERE rolname=session_user))
 OR (SELECT count(*) FROM pg_auth_members m JOIN pg_roles r ON r.oid=m.roleid JOIN pg_roles g ON g.oid=m.grantor JOIN pg_roles u ON u.oid=m.member WHERE r.rolname IN('hft_engineering','hft_r1_roles_owner','hft_r1_employee_login_owner') AND u.rolname=session_user AND g.rolname='cloud_admin' AND g.rolsuper AND m.admin_option AND NOT m.inherit_option AND NOT m.set_option)<>3
 OR EXISTS(SELECT 1 FROM pg_roles r WHERE r.rolname IN('hft_engineering','hft_r1_roles_owner','hft_r1_employee_login_owner') AND (r.rolcanlogin OR r.rolinherit OR r.rolsuper OR r.rolcreaterole OR r.rolcreatedb OR r.rolreplication OR r.rolbypassrls OR pg_has_role(session_user,r.oid,'SET') OR pg_has_role(session_user,r.oid,'USAGE')))
 OR EXISTS(SELECT 1 FROM pg_attribute a JOIN pg_class c ON c.oid=a.attrelid JOIN pg_namespace n ON n.oid=c.relnamespace WHERE (n.nspname,c.relname,a.attname) IN(('hft','employee','legal_entity_id'),('hft','employee','employee_id'),('hft_app_roles','scope_lock','legal_entity_id'),('hft_app_roles','scope_lock','site_id'),('hft_app_roles','scope_lock','warehouse_id')) AND has_column_privilege(session_user,c.oid,a.attnum,'REFERENCES'))
 OR has_function_privilege(session_user,'hft_app_roles.fence_role_mutation()','EXECUTE')
 THEN RAISE EXCEPTION 'HF132_NEON_PROVIDER_PREFLIGHT_DENIED'; END IF;
END $provider_preflight$;
CREATE ROLE hft_r1_phase1_owner NOLOGIN NOINHERIT NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS;
CREATE ROLE hft_r1_phase1_np_login NOLOGIN NOINHERIT NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS;
-- Established HF094 temporary DDL-owner transition. No service LOGIN.
GRANT hft_engineering,hft_r1_roles_owner,hft_r1_employee_login_owner,hft_r1_phase1_owner TO hft_r1_retained_masters_np077_owner WITH ADMIN FALSE, INHERIT FALSE, SET TRUE GRANTED BY CURRENT_USER;
GRANT CREATE ON DATABASE hft_r1_retained_masters_np077 TO hft_r1_phase1_owner;
GRANT CONNECT ON DATABASE hft_r1_retained_masters_np077 TO hft_r1_phase1_np_login;
SET LOCAL ROLE hft_engineering;
GRANT REFERENCES(legal_entity_id,employee_id) ON hft.employee TO hft_r1_retained_masters_np077_owner;
RESET ROLE;
SET LOCAL ROLE hft_r1_roles_owner;
GRANT REFERENCES(legal_entity_id,site_id,warehouse_id) ON hft_app_roles.scope_lock TO hft_r1_retained_masters_np077_owner;
GRANT EXECUTE ON FUNCTION hft_app_roles.fence_role_mutation() TO hft_r1_retained_masters_np077_owner;
RESET ROLE;
CREATE SCHEMA hft_phase1;
REVOKE ALL ON SCHEMA hft_phase1 FROM PUBLIC;
-- One canonical home employee; host scope is a separate assignment, not employment.
CREATE TABLE hft_phase1.host_assignment(
 home_entity text NOT NULL,employee_id text NOT NULL,
 host_entity text NOT NULL,host_site text NOT NULL,host_warehouse text NOT NULL,
 ordinary_role text NOT NULL CHECK(ordinary_role IN('STORES_OPERATOR','STORES_IN_CHARGE','VIEWER','PROCUREMENT','QC_INSPECTOR','INVENTORY_AUDITOR')),
 revision bigint NOT NULL CHECK(revision>0),active boolean NOT NULL,
 PRIMARY KEY(home_entity,employee_id,host_entity,host_site,host_warehouse),
 FOREIGN KEY(home_entity,employee_id) REFERENCES hft.employee(legal_entity_id,employee_id),
 FOREIGN KEY(host_entity,host_site,host_warehouse) REFERENCES hft_app_roles.scope_lock(legal_entity_id,site_id,warehouse_id),
 CHECK(home_entity<>host_entity)
);
CREATE TABLE hft_phase1.operation(
 request_id uuid PRIMARY KEY,actor_subject text NOT NULL,
 host_entity text NOT NULL,host_site text NOT NULL,host_warehouse text NOT NULL,
 payload_sha256 text NOT NULL CHECK(payload_sha256~'^[0-9a-f]{64}$'),
 result jsonb NOT NULL,recorded_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
CREATE FUNCTION hft_phase1.deny_audit_change_v1() RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $immutable$
BEGIN RAISE EXCEPTION 'HF132_AUDIT_IMMUTABLE'; END $immutable$;
CREATE TRIGGER phase1_operation_immutable BEFORE UPDATE OR DELETE OR TRUNCATE ON hft_phase1.operation FOR EACH STATEMENT EXECUTE FUNCTION hft_phase1.deny_audit_change_v1();
ALTER TABLE hft_phase1.operation ENABLE ALWAYS TRIGGER phase1_operation_immutable;
CREATE TRIGGER phase1_host_scope_fence BEFORE INSERT OR UPDATE OR DELETE OR TRUNCATE ON hft_phase1.host_assignment FOR EACH STATEMENT EXECUTE FUNCTION hft_app_roles.fence_role_mutation();
ALTER TABLE hft_phase1.host_assignment ENABLE ALWAYS TRIGGER phase1_host_scope_fence;
CREATE FUNCTION hft_phase1.dispatch_v1(a jsonb,p jsonb) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER VOLATILE SET search_path=pg_catalog,pg_temp AS $phase1$
DECLARE
 ctx jsonb; e text:=a->>'legalEntityId'; emp text:=a->>'employeeId'; sub text:=a->>'subject'; person text:=a->>'personId';
 site text:=a->>'siteId'; he text:=p->>'hostEntity'; hs text:=p->>'hostSite'; hw text:=p->>'hostWarehouse';
 action text:=p->>'action'; kind text:=p->>'kind'; code text:=p->>'code'; home text:=p->>'homeEntity'; hsite text:=p->>'homeSite';
 rid uuid; digest text; previous hft_phase1.operation%ROWTYPE; target hft.employee%ROWTYPE;
 before_row jsonb; after_row jsonb; result jsonb; rows jsonb; now_at timestamptz:=clock_timestamp();
 expected bigint; binding text; person_key text; owner_access boolean; shared_access boolean; f text;
BEGIN
 IF session_user<>'hft_r1_phase1_np_login' OR current_setting('session_replication_role')<>'origin'
 OR NOT EXISTS(SELECT 1 FROM pg_locks WHERE locktype='advisory' AND pid=pg_backend_pid() AND database=(SELECT oid FROM pg_database WHERE datname=current_database()) AND classid=1212568624::oid AND objid=77::oid AND objsubid=2 AND granted AND mode=CASE WHEN action IN('CONTEXT','LIST','RECONCILE') THEN 'ShareLock' ELSE 'ExclusiveLock' END)
 OR jsonb_typeof(a) IS DISTINCT FROM 'object' OR jsonb_typeof(p) IS DISTINCT FROM 'object'
 OR (SELECT count(*) FROM jsonb_object_keys(a))<>9
 THEN RAISE EXCEPTION 'HF132_TRANSPORT_DENIED' USING ERRCODE='42501'; END IF;
 FOREACH f IN ARRAY ARRAY['legalEntityId','employeeId','subject','personId','siteId','employeeVersion','loginVersion','sessionId','expiresAt'] LOOP
  IF jsonb_typeof(a->f) IS DISTINCT FROM 'string' THEN RAISE EXCEPTION 'HF132_TRANSPORT_DENIED'; END IF;
 END LOOP;
 IF a->>'expiresAt'!~'^[0-9]{1,12}$' OR (a->>'expiresAt')::bigint<=extract(epoch FROM clock_timestamp())
 OR (a->>'expiresAt')::bigint>extract(epoch FROM clock_timestamp())+630
 OR a->>'employeeVersion'!~'^[1-9][0-9]{0,15}$' OR a->>'loginVersion'!~'^[1-9][0-9]{0,15}$'
 THEN RAISE EXCEPTION 'HF132_SESSION_EXPIRED' USING ERRCODE='42501'; END IF;
 IF action IN('CONTEXT','LIST','RECONCILE') THEN
  IF current_setting('transaction_read_only')<>'on' OR current_setting('transaction_isolation')<>'repeatable read' THEN RAISE EXCEPTION 'HF132_READ_TRANSACTION_DENIED'; END IF;
  PERFORM pg_advisory_xact_lock_shared(1212568624,77);
 ELSE
  IF current_setting('transaction_read_only')<>'off' OR current_setting('transaction_isolation')<>'serializable' THEN RAISE EXCEPTION 'HF132_WRITE_TRANSACTION_DENIED'; END IF;
  PERFORM pg_advisory_xact_lock(1212568624,77);
 END IF;
 ctx:=hft_employee_login.employee_login_context_v1(e,emp,sub,person,(a->>'loginVersion')::bigint,(a->>'employeeVersion')::bigint);
 IF ctx->>'siteId' IS DISTINCT FROM site THEN RAISE EXCEPTION 'HF132_IDENTITY_DENIED' USING ERRCODE='42501'; END IF;
 IF action='CONTEXT' THEN
  IF (SELECT count(*) FROM jsonb_object_keys(p))<>1 THEN RAISE EXCEPTION 'HF132_INPUT_DENIED'; END IF;
  SELECT COALESCE(jsonb_agg(jsonb_build_object('legalEntityId',x.host_entity,'siteId',x.host_site,'warehouseId',x.host_warehouse,'role',x.ordinary_role) ORDER BY x.host_entity,x.host_site,x.host_warehouse),'[]'::jsonb)
  INTO rows FROM hft_phase1.host_assignment x JOIN hft.warehouse w ON (w.legal_entity_id,w.site_id,w.warehouse_id)=(x.host_entity,x.host_site,x.host_warehouse)
   JOIN hft.legal_entity le ON le.id=x.host_entity JOIN hft.site st ON (st.legal_entity_id,st.id)=(x.host_entity,x.host_site)
  WHERE x.home_entity=e AND x.employee_id=emp AND x.active AND w.active AND le.active AND st.active;
  RETURN jsonb_build_object('state','CONTEXT_VERIFIED','sharedScopes',rows);
 END IF;
 IF he IS NULL OR hs IS NULL OR hw IS NULL OR NOT EXISTS(SELECT 1 FROM hft_app_roles.scope_lock l
 JOIN hft.warehouse w ON (w.legal_entity_id,w.site_id,w.warehouse_id)=(l.legal_entity_id,l.site_id,l.warehouse_id)
 JOIN hft.site s ON (s.legal_entity_id,s.id)=(l.legal_entity_id,l.site_id) JOIN hft.legal_entity le ON le.id=l.legal_entity_id
 WHERE (l.legal_entity_id,l.site_id,l.warehouse_id)=(he,hs,hw) AND w.active AND s.active AND le.active)
 THEN RAISE EXCEPTION 'HF132_SCOPE_DENIED' USING ERRCODE='42501'; END IF;
 owner_access:=e=he AND site=hs AND EXISTS(
  SELECT 1 FROM jsonb_array_elements(ctx->'assignments') ass CROSS JOIN LATERAL jsonb_array_elements(ass->'periods') period
  WHERE ass->'scope'->>'legalEntityId'=he AND ass->'scope'->>'siteId'=hs AND ass->'scope'->>'warehouseId'=hw
  AND (period->>'from')::timestamptz<=now_at AND (period->>'to' IS NULL OR (period->>'to')::timestamptz>now_at)
  AND period->'roles' @> '["OWNER_ADMIN"]'::jsonb);
 shared_access:=EXISTS(SELECT 1 FROM hft_phase1.host_assignment x WHERE (x.home_entity,x.employee_id,x.host_entity,x.host_site,x.host_warehouse)=(e,emp,he,hs,hw) AND x.active);
 IF NOT owner_access AND NOT (shared_access AND action='LIST' AND kind IN('ITEM','SUPPLIER')) THEN RAISE EXCEPTION 'HF132_ACCESS_DENIED' USING ERRCODE='42501'; END IF;
 IF action='LIST' THEN
  IF (SELECT count(*) FROM jsonb_object_keys(p))<>7 OR p->>'query' IS NULL OR length(p->>'query')>80 OR p->>'after' IS NULL OR length(p->>'after')>128 THEN RAISE EXCEPTION 'HF132_INPUT_DENIED'; END IF;
  IF kind='EMPLOYEE' THEN
   SELECT COALESCE(jsonb_agg(to_jsonb(x) ORDER BY x."code"),'[]'::jsonb) INTO rows FROM (
    SELECT ee.employee_id AS code,ee.legal_entity_id AS "homeEntity",ee.site_id AS "homeSite",ee.full_name AS "fullName",ee.department,ee.designation,ee.active,ee.version::text AS version,r.email,
     COALESCE(r.google_subject IS NOT NULL,false) AS bound,sh.ordinary_role AS "sharedRole",sh.revision::text AS "sharedRevision",sh.active AS "sharedActive"
    FROM hft.employee ee LEFT JOIN hft_employee_login.employee_login_registration r USING(legal_entity_id,employee_id)
    LEFT JOIN hft_phase1.host_assignment sh ON (sh.home_entity,sh.employee_id,sh.host_entity,sh.host_site,sh.host_warehouse)=(ee.legal_entity_id,ee.employee_id,he,hs,hw)
    WHERE ((ee.legal_entity_id=he AND ee.site_id=hs) OR sh.employee_id IS NOT NULL)
    AND (ee.employee_id COLLATE "C")>p->>'after' AND (position(lower(p->>'query') IN lower(ee.employee_id))>0 OR position(lower(p->>'query') IN lower(ee.full_name))>0)
    ORDER BY ee.employee_id COLLATE "C" LIMIT 101) x;
  ELSIF kind='ITEM' THEN
   SELECT COALESCE(jsonb_agg(to_jsonb(x) ORDER BY x.code COLLATE "C"),'[]'::jsonb) INTO rows FROM (
    SELECT item_code AS code,description,uom,control_type AS tracking,active,version::text AS version FROM hft.item WHERE legal_entity_id=he
    AND item_code COLLATE "C">p->>'after' AND (position(lower(p->>'query') IN lower(item_code))>0 OR position(lower(p->>'query') IN lower(coalesce(description,'')))>0)
    ORDER BY item_code COLLATE "C" LIMIT 101) x;
  ELSIF kind='SUPPLIER' THEN
   SELECT COALESCE(jsonb_agg(to_jsonb(x) ORDER BY x.code COLLATE "C"),'[]'::jsonb) INTO rows FROM (
    SELECT supplier_id AS code,legal_name AS "legalName",active,version::text AS version FROM hft.supplier WHERE legal_entity_id=he
    AND supplier_id COLLATE "C">p->>'after' AND (position(lower(p->>'query') IN lower(supplier_id))>0 OR position(lower(p->>'query') IN lower(legal_name))>0)
    ORDER BY supplier_id COLLATE "C" LIMIT 101) x;
  ELSE RAISE EXCEPTION 'HF132_KIND_DENIED'; END IF;
  RETURN jsonb_build_object('state','LIST_VERIFIED','kind',kind,'rows',rows);
 END IF;
 IF action='RECONCILE' THEN
  IF (SELECT count(*) FROM jsonb_object_keys(p))<>5 THEN RAISE EXCEPTION 'HF132_INPUT_DENIED'; END IF;
  SELECT * INTO previous FROM hft_phase1.operation o WHERE o.request_id=(p->>'requestId')::uuid AND o.actor_subject=sub AND (o.host_entity,o.host_site,o.host_warehouse)=(he,hs,hw);
  IF NOT FOUND THEN RETURN jsonb_build_object('state','NOT_FOUND'); END IF;
  RETURN previous.result;
 END IF;
 IF action NOT IN('CREATE','EDIT','DEACTIVATE','CREATE_SHARED','SHARE_ROLE','REVOKE_SHARED') OR p->>'requestId' IS NULL
 OR p->>'expectedVersion' IS NULL OR p->>'expectedVersion'!~'^(0|[1-9][0-9]{0,15})$'
 OR code IS NULL OR code!~'^[A-Za-z0-9][A-Za-z0-9._:-]{1,127}$'
 THEN RAISE EXCEPTION 'HF132_INPUT_DENIED'; END IF;
 rid:=(p->>'requestId')::uuid;expected:=(p->>'expectedVersion')::bigint;
 digest:=encode(sha256(convert_to(p::text,'UTF8')),'hex');
 SELECT * INTO previous FROM hft_phase1.operation o WHERE o.request_id=rid;
 IF FOUND THEN
  IF previous.actor_subject<>sub OR previous.payload_sha256<>digest OR (previous.host_entity,previous.host_site,previous.host_warehouse)<>(he,hs,hw) THEN RAISE EXCEPTION 'HF132_REQUEST_CONFLICT' USING ERRCODE='23505'; END IF;
  RETURN previous.result;
 END IF;
 IF kind='EMPLOYEE' THEN
  IF action IN('CREATE','CREATE_SHARED') THEN
   IF expected<>0 OR code=emp OR EXISTS(SELECT 1 FROM hft.employee ee WHERE ee.employee_id=code) THEN RAISE EXCEPTION 'HF132_EMPLOYEE_DUPLICATE' USING ERRCODE='23505'; END IF;
   FOREACH f IN ARRAY ARRAY['fullName','department','designation','email'] LOOP
    IF jsonb_typeof(p->f) IS DISTINCT FROM 'string' OR length(btrim(p->>f)) NOT BETWEEN 1 AND 254 OR p->>f~'[[:cntrl:]]' THEN RAISE EXCEPTION 'HF132_INPUT_DENIED'; END IF;
   END LOOP;
   IF p->>'email'<>lower(btrim(p->>'email')) OR p->>'email'!~'^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$' THEN RAISE EXCEPTION 'HF132_EMAIL_DENIED'; END IF;
   IF action='CREATE' THEN home:=he;hsite:=hs;
   ELSE
    IF home IS NULL OR hsite IS NULL OR home=he OR p->>'ordinaryRole' IS NULL OR p->>'ordinaryRole' NOT IN('STORES_OPERATOR','STORES_IN_CHARGE','VIEWER','PROCUREMENT','QC_INSPECTOR','INVENTORY_AUDITOR') THEN RAISE EXCEPTION 'HF132_SHARED_ROLE_DENIED' USING ERRCODE='42501'; END IF;
    -- The administrative site is explicitly not a physical worksite.
    IF home!~'^[A-Z0-9][A-Z0-9._-]{1,63}$' OR jsonb_typeof(p->'homeLegalName') IS DISTINCT FROM 'string' OR length(btrim(p->>'homeLegalName')) NOT BETWEEN 1 AND 254 OR p->>'homeLegalName'~'[[:cntrl:]]' THEN RAISE EXCEPTION 'HF132_INPUT_DENIED'; END IF;
    IF NOT EXISTS(SELECT 1 FROM hft.legal_entity le WHERE le.id=home) THEN
     IF hsite<>'EMPLOYMENT-ADMIN' THEN RAISE EXCEPTION 'HF132_HOME_EMPLOYER_SITE_REQUIRED'; END IF;
     INSERT INTO hft.legal_entity(id,name) VALUES(home,btrim(p->>'homeLegalName'));
    END IF;
    IF NOT EXISTS(SELECT 1 FROM hft.legal_entity le WHERE le.id=home AND le.active AND le.name=btrim(p->>'homeLegalName')) THEN RAISE EXCEPTION 'HF132_HOME_EMPLOYER_SITE_REQUIRED'; END IF;
    IF NOT EXISTS(SELECT 1 FROM hft.site st WHERE st.legal_entity_id=home AND st.id=hsite) THEN
     IF hsite<>'EMPLOYMENT-ADMIN' OR EXISTS(SELECT 1 FROM hft.site st WHERE st.legal_entity_id=home) THEN RAISE EXCEPTION 'HF132_HOME_EMPLOYER_SITE_REQUIRED'; END IF;
     INSERT INTO hft.site(legal_entity_id,id,name,active) VALUES(home,hsite,'Employment administration (no physical worksite assigned)',true);
    END IF;
    IF NOT EXISTS(SELECT 1 FROM hft.site st WHERE st.legal_entity_id=home AND st.id=hsite AND st.active) THEN RAISE EXCEPTION 'HF132_HOME_EMPLOYER_SITE_REQUIRED'; END IF;
   END IF;
   IF EXISTS(SELECT 1 FROM hft_employee_login.employee_login_registration r WHERE r.email=p->>'email') THEN RAISE EXCEPTION 'HF132_EMAIL_DUPLICATE' USING ERRCODE='23505'; END IF;
   binding:='EMP-'||gen_random_uuid()::text;person_key:='PERSON-'||gen_random_uuid()::text;
   INSERT INTO hft.employee(legal_entity_id,employee_id,site_id,full_name,department,designation,active) VALUES(home,code,hsite,btrim(p->>'fullName'),btrim(p->>'department'),btrim(p->>'designation'),true) RETURNING * INTO target;
   INSERT INTO hft_app_roles.identity_binding(subject,legal_entity_id,employee_id,person_id,active) VALUES(binding,home,code,person_key,true);
   INSERT INTO hft_employee_login.employee_login_registration(legal_entity_id,employee_id,subject,person_id,email) VALUES(home,code,binding,person_key,p->>'email');
   INSERT INTO hft_employee_login.employee_login_event(legal_entity_id,employee_id,version,action,actor_subject,reason,new_email) VALUES(home,code,1,'REGISTER',sub,'Owner Admin employee creation',p->>'email');
   IF action='CREATE_SHARED' THEN
    INSERT INTO hft_phase1.host_assignment VALUES(home,code,he,hs,hw,p->>'ordinaryRole',1,true);
   END IF;
  ELSIF action IN('SHARE_ROLE','REVOKE_SHARED') THEN
   IF home IS NULL OR home=he OR code=emp THEN RAISE EXCEPTION 'HF132_SHARED_ROLE_DENIED' USING ERRCODE='42501'; END IF;
   SELECT to_jsonb(sh) INTO before_row FROM hft_phase1.host_assignment sh WHERE (sh.home_entity,sh.employee_id,sh.host_entity,sh.host_site,sh.host_warehouse)=(home,code,he,hs,hw);
   IF (before_row IS NULL AND (expected<>0 OR action<>'SHARE_ROLE')) OR (before_row IS NOT NULL AND (before_row->>'revision')::bigint<>expected) THEN RAISE EXCEPTION 'HF132_REVISION_CONFLICT' USING ERRCODE='23505'; END IF;
   IF action='SHARE_ROLE' THEN
    IF p->>'ordinaryRole' IS NULL OR p->>'ordinaryRole' NOT IN('STORES_OPERATOR','STORES_IN_CHARGE','VIEWER','PROCUREMENT','QC_INSPECTOR','INVENTORY_AUDITOR') OR NOT EXISTS(SELECT 1 FROM hft.employee ee WHERE ee.legal_entity_id=home AND ee.employee_id=code AND ee.active) THEN RAISE EXCEPTION 'HF132_SHARED_ROLE_DENIED' USING ERRCODE='42501'; END IF;
    IF before_row IS NULL THEN
     IF NOT EXISTS(SELECT 1 FROM hft_employee_login.employee_login_registration r WHERE r.legal_entity_id=home AND r.employee_id=code) THEN RAISE EXCEPTION 'HF132_SHARED_IDENTITY_REQUIRED' USING ERRCODE='42501'; END IF;
     INSERT INTO hft_phase1.host_assignment VALUES(home,code,he,hs,hw,p->>'ordinaryRole',1,true) RETURNING to_jsonb(host_assignment) INTO after_row;
    ELSE
     UPDATE hft_phase1.host_assignment sh SET ordinary_role=p->>'ordinaryRole',active=true,revision=revision+1 WHERE (sh.home_entity,sh.employee_id,sh.host_entity,sh.host_site,sh.host_warehouse)=(home,code,he,hs,hw) RETURNING to_jsonb(sh) INTO after_row;
    END IF;
   ELSE
    UPDATE hft_phase1.host_assignment sh SET active=false,revision=revision+1 WHERE (sh.home_entity,sh.employee_id,sh.host_entity,sh.host_site,sh.host_warehouse)=(home,code,he,hs,hw) AND active RETURNING to_jsonb(sh) INTO after_row;
    IF after_row IS NULL THEN RAISE EXCEPTION 'HF132_REVISION_CONFLICT' USING ERRCODE='23505'; END IF;
   END IF;
  ELSE
   -- Host admin cannot edit another company's employment, or their own/admin account.
   IF code=emp OR action NOT IN('EDIT','DEACTIVATE') THEN RAISE EXCEPTION 'HF132_EMPLOYEE_ACCESS_DENIED' USING ERRCODE='42501'; END IF;
   SELECT * INTO target FROM hft.employee ee WHERE ee.legal_entity_id=he AND ee.employee_id=code AND ee.site_id=hs AND ee.active AND ee.version=expected;
   IF NOT FOUND THEN RAISE EXCEPTION 'HF132_REVISION_CONFLICT' USING ERRCODE='23505'; END IF;
   IF EXISTS(SELECT 1 FROM hft_app_roles.assignment x CROSS JOIN LATERAL jsonb_array_elements(x.snapshot->'periods') per WHERE x.legal_entity_id=he AND x.employee_id=code AND (per->>'to' IS NULL OR (per->>'to')::timestamptz>now_at) AND per->'roles' ?| ARRAY['OWNER_ADMIN','ROLE_ADMINISTRATOR']) THEN RAISE EXCEPTION 'HF132_PRIVILEGED_EMPLOYEE_DENIED' USING ERRCODE='42501'; END IF;
   before_row:=to_jsonb(target);
   IF action='EDIT' THEN
    FOREACH f IN ARRAY ARRAY['fullName','department','designation'] LOOP
     IF jsonb_typeof(p->f) IS DISTINCT FROM 'string' OR length(btrim(p->>f)) NOT BETWEEN 1 AND 254 OR p->>f~'[[:cntrl:]]' THEN RAISE EXCEPTION 'HF132_INPUT_DENIED'; END IF;
    END LOOP;
    UPDATE hft.employee SET full_name=btrim(p->>'fullName'),department=btrim(p->>'department'),designation=btrim(p->>'designation'),version=version+1,updated_at=clock_timestamp()
    WHERE legal_entity_id=he AND employee_id=code AND version=expected RETURNING * INTO target;
   ELSE
    IF EXISTS(SELECT 1 FROM hft.employee_custody c WHERE c.legal_entity_id=he AND c.employee_id=code AND c.issued_micro>c.returned_micro) THEN RAISE EXCEPTION 'HF132_OPEN_CUSTODY_DENIED'; END IF;
    UPDATE hft.employee SET active=false,version=version+1,updated_at=clock_timestamp() WHERE legal_entity_id=he AND employee_id=code AND version=expected RETURNING * INTO target;
   END IF;
  END IF;
  IF action NOT IN('SHARE_ROLE','REVOKE_SHARED') THEN
   after_row:=jsonb_build_object('legalEntityId',target.legal_entity_id,'employeeId',target.employee_id,'siteId',target.site_id,'fullName',target.full_name,'department',target.department,'designation',target.designation,'active',target.active,'version',target.version::text);
   INSERT INTO hft.employee_revision(legal_entity_id,employee_id,version,snapshot,actor_subject) VALUES(target.legal_entity_id,target.employee_id,target.version,after_row,sub);
  END IF;
 ELSIF kind='ITEM' AND action IN('CREATE','EDIT') THEN
  IF jsonb_typeof(p->'description') IS DISTINCT FROM 'string' OR length(btrim(p->>'description')) NOT BETWEEN 1 AND 500 OR p->>'description'~'[[:cntrl:]]' THEN RAISE EXCEPTION 'HF132_INPUT_DENIED'; END IF;
  IF action='CREATE' THEN
   IF expected<>0 OR jsonb_typeof(p->'uom') IS DISTINCT FROM 'string' OR length(p->>'uom') NOT BETWEEN 1 AND 40 OR p->>'uom'<>btrim(p->>'uom') OR p->>'uom'~'[[:cntrl:]]' OR p->>'tracking' IS NULL OR p->>'tracking' NOT IN('NONE','BATCH','SERIAL') THEN RAISE EXCEPTION 'HF132_INPUT_DENIED'; END IF;
   INSERT INTO hft.item(legal_entity_id,item_code,description,uom,control_type) VALUES(he,code,btrim(p->>'description'),p->>'uom',p->>'tracking') RETURNING to_jsonb(item) INTO after_row;
  ELSE
   SELECT to_jsonb(i) INTO before_row FROM hft.item i WHERE i.legal_entity_id=he AND i.item_code=code AND i.version=expected AND i.active;
   IF NOT FOUND THEN RAISE EXCEPTION 'HF132_REVISION_CONFLICT' USING ERRCODE='23505'; END IF;
   UPDATE hft.item SET description=btrim(p->>'description'),version=version+1 WHERE legal_entity_id=he AND item_code=code AND version=expected RETURNING to_jsonb(item) INTO after_row;
  END IF;
 ELSIF kind='SUPPLIER' AND action IN('CREATE','EDIT') THEN
  IF jsonb_typeof(p->'legalName') IS DISTINCT FROM 'string' OR length(btrim(p->>'legalName')) NOT BETWEEN 1 AND 500 OR p->>'legalName'~'[[:cntrl:]]' THEN RAISE EXCEPTION 'HF132_INPUT_DENIED'; END IF;
  IF action='CREATE' THEN
   IF expected<>0 THEN RAISE EXCEPTION 'HF132_REVISION_CONFLICT' USING ERRCODE='23505'; END IF;
   INSERT INTO hft.supplier(legal_entity_id,supplier_id,legal_name) VALUES(he,code,btrim(p->>'legalName')) RETURNING to_jsonb(supplier) INTO after_row;
  ELSE
   SELECT to_jsonb(s) INTO before_row FROM hft.supplier s WHERE s.legal_entity_id=he AND s.supplier_id=code AND s.version=expected AND s.active;
   IF NOT FOUND THEN RAISE EXCEPTION 'HF132_REVISION_CONFLICT' USING ERRCODE='23505'; END IF;
   UPDATE hft.supplier SET legal_name=btrim(p->>'legalName'),version=version+1 WHERE legal_entity_id=he AND supplier_id=code AND version=expected RETURNING to_jsonb(supplier) INTO after_row;
  END IF;
 ELSE RAISE EXCEPTION 'HF132_ACTION_DENIED' USING ERRCODE='42501'; END IF;
 IF after_row IS NULL THEN RAISE EXCEPTION 'HF132_WRITE_NOT_APPLIED'; END IF;
 result:=jsonb_build_object('state','COMMITTED','requestId',rid::text,'kind',kind,'action',action,'code',code,'before',before_row,'after',after_row);
 IF action='CREATE_SHARED' THEN result:=result||jsonb_build_object('sharedAssignment',(SELECT to_jsonb(sh) FROM hft_phase1.host_assignment sh WHERE (sh.home_entity,sh.employee_id,sh.host_entity,sh.host_site,sh.host_warehouse)=(home,code,he,hs,hw))); END IF;
 INSERT INTO hft_phase1.operation(request_id,actor_subject,host_entity,host_site,host_warehouse,payload_sha256,result) VALUES(rid,sub,he,hs,hw,digest,result);
 RETURN result;
END $phase1$;
-- Grant the owner only the precise canonical relations and columns this function needs.
SET LOCAL ROLE hft_engineering;
GRANT USAGE ON SCHEMA hft TO hft_r1_phase1_owner;
GRANT SELECT ON hft.employee,hft.legal_entity,hft.site,hft.warehouse,hft.employee_custody,hft.item,hft.supplier TO hft_r1_phase1_owner;
GRANT INSERT(legal_entity_id,employee_id,site_id,full_name,department,designation,active) ON hft.employee TO hft_r1_phase1_owner;
GRANT UPDATE(full_name,department,designation,active,version,updated_at) ON hft.employee TO hft_r1_phase1_owner;
GRANT INSERT ON hft.employee_revision TO hft_r1_phase1_owner;
GRANT INSERT(id,name) ON hft.legal_entity TO hft_r1_phase1_owner;
GRANT INSERT(legal_entity_id,id,name,active) ON hft.site TO hft_r1_phase1_owner;
GRANT INSERT(legal_entity_id,item_code,description,uom,control_type),UPDATE(description,version) ON hft.item TO hft_r1_phase1_owner;
GRANT INSERT(legal_entity_id,supplier_id,legal_name),UPDATE(legal_name,version) ON hft.supplier TO hft_r1_phase1_owner;
REVOKE REFERENCES(legal_entity_id,employee_id) ON hft.employee FROM hft_r1_retained_masters_np077_owner;
RESET ROLE;
SET LOCAL ROLE hft_r1_roles_owner;
GRANT USAGE ON SCHEMA hft_app_roles TO hft_r1_phase1_owner;
GRANT SELECT ON hft_app_roles.scope_lock,hft_app_roles.assignment TO hft_r1_phase1_owner;
GRANT INSERT(subject,legal_entity_id,employee_id,person_id,active) ON hft_app_roles.identity_binding TO hft_r1_phase1_owner;
REVOKE REFERENCES(legal_entity_id,site_id,warehouse_id) ON hft_app_roles.scope_lock FROM hft_r1_retained_masters_np077_owner;
REVOKE EXECUTE ON FUNCTION hft_app_roles.fence_role_mutation() FROM hft_r1_retained_masters_np077_owner;
RESET ROLE;
SET LOCAL ROLE hft_r1_employee_login_owner;
GRANT USAGE ON SCHEMA hft_employee_login TO hft_r1_phase1_owner;
GRANT SELECT ON hft_employee_login.employee_login_registration TO hft_r1_phase1_owner;
GRANT INSERT(legal_entity_id,employee_id,subject,person_id,email) ON hft_employee_login.employee_login_registration TO hft_r1_phase1_owner;
GRANT INSERT(legal_entity_id,employee_id,version,action,actor_subject,reason,new_email) ON hft_employee_login.employee_login_event TO hft_r1_phase1_owner;
GRANT EXECUTE ON FUNCTION hft_employee_login.employee_login_context_v1(text,text,text,text,bigint,bigint) TO hft_r1_phase1_owner;
RESET ROLE;
-- Transfer objects under the admitted installer. No owner membership is granted to the runtime.
GRANT CREATE ON SCHEMA hft_phase1 TO hft_r1_phase1_owner;
ALTER TABLE hft_phase1.host_assignment OWNER TO hft_r1_phase1_owner;
ALTER TABLE hft_phase1.operation OWNER TO hft_r1_phase1_owner;
ALTER FUNCTION hft_phase1.deny_audit_change_v1() OWNER TO hft_r1_phase1_owner;
ALTER FUNCTION hft_phase1.dispatch_v1(jsonb,jsonb) OWNER TO hft_r1_phase1_owner;
ALTER SCHEMA hft_phase1 OWNER TO hft_r1_phase1_owner;
SET LOCAL ROLE hft_r1_phase1_owner;
REVOKE ALL ON ALL TABLES IN SCHEMA hft_phase1 FROM PUBLIC;
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA hft_phase1 FROM PUBLIC;
GRANT USAGE ON SCHEMA hft_phase1 TO hft_r1_phase1_np_login;
GRANT EXECUTE ON FUNCTION hft_phase1.dispatch_v1(jsonb,jsonb) TO hft_r1_phase1_np_login;
RESET ROLE;
REVOKE CREATE ON DATABASE hft_r1_retained_masters_np077 FROM hft_r1_phase1_owner;
REVOKE hft_engineering,hft_r1_roles_owner,hft_r1_employee_login_owner,hft_r1_phase1_owner FROM hft_r1_retained_masters_np077_owner GRANTED BY CURRENT_USER;
DO $provider_postflight$
BEGIN
 IF current_user<>session_user
 OR EXISTS(SELECT 1 FROM pg_roles r WHERE r.rolname IN('hft_engineering','hft_r1_roles_owner','hft_r1_employee_login_owner','hft_r1_phase1_owner','hft_r1_phase1_np_login') AND (r.rolcanlogin OR r.rolinherit OR r.rolsuper OR r.rolcreaterole OR r.rolcreatedb OR r.rolreplication OR r.rolbypassrls OR pg_has_role(session_user,r.oid,'SET') OR pg_has_role(session_user,r.oid,'USAGE')))
 OR EXISTS(SELECT 1 FROM pg_auth_members m JOIN pg_roles r ON r.oid=m.roleid JOIN pg_roles u ON u.oid=m.member JOIN pg_roles g ON g.oid=m.grantor WHERE r.rolname IN('hft_r1_phase1_owner','hft_r1_phase1_np_login') AND NOT(u.rolname=session_user AND g.rolname='cloud_admin' AND g.rolsuper AND m.admin_option AND NOT m.inherit_option AND NOT m.set_option))
 OR has_database_privilege('hft_r1_phase1_owner',current_database(),'CREATE')
 OR has_database_privilege('hft_r1_phase1_np_login',current_database(),'CREATE')
 OR NOT has_database_privilege('hft_r1_phase1_np_login',current_database(),'CONNECT')
 OR NOT EXISTS(SELECT 1 FROM pg_namespace n WHERE n.nspname='hft_phase1' AND pg_get_userbyid(n.nspowner)='hft_r1_phase1_owner' AND has_schema_privilege('hft_r1_phase1_np_login',n.oid,'USAGE') AND NOT has_schema_privilege('hft_r1_phase1_np_login',n.oid,'CREATE,USAGE WITH GRANT OPTION'))
 OR has_function_privilege(session_user,'hft_app_roles.fence_role_mutation()','EXECUTE')
 OR EXISTS(SELECT 1 FROM pg_attribute a JOIN pg_class c ON c.oid=a.attrelid JOIN pg_namespace n ON n.oid=c.relnamespace WHERE (n.nspname,c.relname,a.attname) IN(('hft','employee','legal_entity_id'),('hft','employee','employee_id'),('hft_app_roles','scope_lock','legal_entity_id'),('hft_app_roles','scope_lock','site_id'),('hft_app_roles','scope_lock','warehouse_id')) AND has_column_privilege(session_user,c.oid,a.attnum,'REFERENCES'))
 OR NOT EXISTS(SELECT 1 FROM pg_proc f JOIN pg_namespace n ON n.oid=f.pronamespace WHERE n.nspname='hft_phase1' AND f.proname='dispatch_v1' AND oidvectortypes(f.proargtypes)='jsonb, jsonb' AND f.prosecdef AND pg_get_userbyid(f.proowner)='hft_r1_phase1_owner' AND encode(sha256(convert_to(f.prosrc,'UTF8')),'hex')='c5b4b43041dea39e9b77ee9365bc5bd6c4e7d24a179838bc04180f0186700c06' AND has_function_privilege('hft_r1_phase1_np_login',f.oid,'EXECUTE') AND NOT has_function_privilege('hft_r1_phase1_np_login',f.oid,'EXECUTE WITH GRANT OPTION') AND NOT EXISTS(SELECT 1 FROM aclexplode(coalesce(f.proacl,acldefault('f',f.proowner))) a WHERE a.grantee=0))
 OR EXISTS(SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace WHERE left(n.nspname,3)<>'pg_' AND n.nspname<>'information_schema' AND ((c.relkind IN('r','p','v','m','f') AND (has_table_privilege('hft_r1_phase1_np_login',c.oid,'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER,MAINTAIN') OR has_any_column_privilege('hft_r1_phase1_np_login',c.oid,'SELECT,INSERT,UPDATE,REFERENCES'))) OR (c.relkind='S' AND has_sequence_privilege('hft_r1_phase1_np_login',c.oid,'SELECT,USAGE,UPDATE'))))
 OR (SELECT count(*) FROM pg_trigger t JOIN pg_class c ON c.oid=t.tgrelid JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname='hft_phase1' AND NOT t.tgisinternal AND t.tgenabled='A' AND t.tgqual IS NULL AND t.tgnargs=0 AND ((c.relname='operation' AND t.tgname='phase1_operation_immutable' AND t.tgtype=58 AND t.tgfoid=(SELECT p.oid FROM pg_proc p JOIN pg_namespace z ON z.oid=p.pronamespace WHERE z.nspname='hft_phase1' AND p.proname='deny_audit_change_v1' AND p.pronargs=0)) OR (c.relname='host_assignment' AND t.tgname='phase1_host_scope_fence' AND t.tgtype=62 AND t.tgfoid=to_regprocedure('hft_app_roles.fence_role_mutation()'))))<>2
 THEN RAISE EXCEPTION 'HF132_NEON_PROVIDER_POSTFLIGHT_DENIED'; END IF;
END $provider_postflight$;
COMMIT;
