-- HF139 provider installation wrapper; exact accepted source 2c3ed5f424e95602c07ea18e09d729f1f4ef560b, SQL blob 8143c449dfe04db32d942dc5604230a1c2e319dd.
-- Owner-role transitions, temporary FK/trigger privileges, and atomic postflight only.
-- Existing restricted services, credentials and business records unchanged.
BEGIN;

SET LOCAL lock_timeout='5s';

DO $target$
BEGIN
 IF current_database()<>'hft_r1_retained_masters_np077'
 OR (SELECT oid::text FROM pg_database WHERE datname=current_database())<>'16397'
 OR current_setting('server_version_num')<>'180007' OR pg_is_in_recovery()
 OR session_user<>'hft_r1_retained_masters_np077_owner'
 THEN RAISE EXCEPTION 'HF139_TARGET_DENIED'; END IF;
END $target$;

SELECT pg_advisory_xact_lock(1212568624,77);

DO $preflight$
BEGIN
 IF (SELECT prosrc FROM pg_proc WHERE oid=to_regprocedure('hft_phase1.dispatch_v1(jsonb,jsonb)')) IS DISTINCT FROM $parent$
DECLARE
 ctx jsonb; e text:=a->>'legalEntityId'; emp text:=a->>'employeeId'; sub text:=a->>'subject'; person text:=a->>'personId';
 site text:=a->>'siteId'; he text:=p->>'hostEntity'; hs text:=p->>'hostSite'; hw text:=p->>'hostWarehouse';
 action text:=p->>'action'; kind text:=p->>'kind'; code text:=p->>'code'; home text:=p->>'homeEntity'; hsite text:=p->>'homeSite';
 rid uuid; digest text; previous hft_phase1.operation%ROWTYPE; target hft.employee%ROWTYPE;
 before_row jsonb; after_row jsonb; result jsonb; rows jsonb; now_at timestamptz:=clock_timestamp();
 expected bigint; binding text; person_key text; owner_access boolean; shared_access boolean; f text;
 selected_version text; identity_kind_input text; version_state_input text; parent_location text; name_input text;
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
 IF NOT owner_access AND NOT (shared_access AND action='LIST' AND kind IN('ITEM','SUPPLIER','LOCATION')) THEN RAISE EXCEPTION 'HF132_ACCESS_DENIED' USING ERRCODE='42501'; END IF;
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
    SELECT i.item_code AS code,i.description,i.uom,i.control_type AS tracking,i.active,i.version::text AS version,
     (SELECT coalesce(jsonb_agg(to_jsonb(v) ORDER BY v.version_code),'[]'::jsonb) FROM hft.item_version_catalog v WHERE (v.legal_entity_id,v.item_code)=(i.legal_entity_id,i.item_code)) AS versions
    FROM hft.item i WHERE i.legal_entity_id=he
    AND item_code COLLATE "C">p->>'after' AND (position(lower(p->>'query') IN lower(item_code))>0 OR position(lower(p->>'query') IN lower(coalesce(description,'')))>0)
    ORDER BY item_code COLLATE "C" LIMIT 101) x;
  ELSIF kind='LOCATION' THEN
   SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.code COLLATE "C"),'[]'::jsonb) INTO rows FROM (
    SELECT l.location_id AS code,coalesce(l.display_name,l.location_id) AS "displayName",coalesce(l.parent_location_id,'') AS "parentLocation",l.active,l.version::text AS version,
    NOT EXISTS(SELECT 1 FROM hft.location c WHERE (c.legal_entity_id,c.warehouse_id,c.parent_location_id)=(l.legal_entity_id,l.warehouse_id,l.location_id)) AS leaf
    FROM hft.location l WHERE (l.legal_entity_id,l.warehouse_id)=(he,hw) AND l.location_id COLLATE "C">p->>'after'
    AND (position(lower(p->>'query') IN lower(l.location_id||' '||coalesce(l.display_name,'')))>0)
    ORDER BY l.location_id COLLATE "C" LIMIT 101) x;
  ELSIF kind='WAREHOUSE' THEN
   SELECT coalesce(jsonb_agg(to_jsonb(x)),'[]'::jsonb) INTO rows FROM (
    SELECT w.warehouse_id AS code,w.name AS "displayName",w.active,w.version::text AS version
    FROM hft.warehouse w WHERE (w.legal_entity_id,w.site_id,w.warehouse_id)=(he,hs,hw) AND w.warehouse_id COLLATE "C">p->>'after'
    AND position(lower(p->>'query') IN lower(w.warehouse_id||' '||w.name))>0) x;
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
 IF action NOT IN('CREATE','EDIT','DEACTIVATE','CREATE_SHARED','SHARE_ROLE','REVOKE_SHARED','CREATE_VERSION','ACTIVATE_VERSION') OR p->>'requestId' IS NULL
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
 ELSIF kind='ITEM' AND action IN('CREATE_VERSION','ACTIVATE_VERSION') THEN
  selected_version:=p->>'productVersion';
  IF selected_version IS NULL OR selected_version!~'^[A-Z0-9][A-Z0-9._-]{0,63}$'
  OR NOT EXISTS(SELECT 1 FROM hft.item i WHERE (i.legal_entity_id,i.item_code)=(he,code) AND i.active AND i.version=expected)
  THEN RAISE EXCEPTION 'HF138_ITEM_VERSION_DENIED' USING ERRCODE='23505'; END IF;
  IF action='CREATE_VERSION' THEN
   identity_kind_input:=p->>'identityKind';version_state_input:=p->>'versionState';
   IF identity_kind_input IS NULL OR identity_kind_input NOT IN('STOCK','STOCK_REVISION')
    OR (identity_kind_input='STOCK') IS DISTINCT FROM (selected_version='STOCK')
    OR version_state_input IS NULL OR version_state_input NOT IN('DRAFT','ACTIVE')
   THEN RAISE EXCEPTION 'HF132_INPUT_DENIED'; END IF;
   IF (SELECT count(*) FROM hft.item_version_catalog WHERE legal_entity_id=he AND item_code=code)>=100 THEN RAISE EXCEPTION 'HF138_VERSION_LIMIT'; END IF;
   INSERT INTO hft.item_version_catalog(legal_entity_id,item_code,version_code,state,created_by,identity_kind,phase1_creation_request_id,phase1_state_request_id)
   VALUES(he,code,selected_version,version_state_input,sub,identity_kind_input,rid,rid) RETURNING to_jsonb(item_version_catalog) INTO after_row;
  ELSE
   SELECT to_jsonb(v) INTO before_row FROM hft.item_version_catalog v WHERE (v.legal_entity_id,v.item_code,v.version_code)=(he,code,selected_version) AND v.identity_kind IN('STOCK','STOCK_REVISION') AND v.state='DRAFT';
   IF NOT FOUND THEN RAISE EXCEPTION 'HF138_ITEM_VERSION_DENIED' USING ERRCODE='23505'; END IF;
   UPDATE hft.item_version_catalog SET state='ACTIVE',phase1_state_request_id=rid WHERE (legal_entity_id,item_code,version_code)=(he,code,selected_version) AND state='DRAFT'
   RETURNING to_jsonb(item_version_catalog) INTO after_row;
  END IF;
 ELSIF kind='LOCATION' AND action IN('CREATE','EDIT') THEN
  name_input:=p->>'displayName';
  IF name_input IS NULL OR length(btrim(name_input)) NOT BETWEEN 1 AND 240 OR name_input~'[[:cntrl:]]' THEN RAISE EXCEPTION 'HF132_INPUT_DENIED'; END IF;
  IF action='CREATE' THEN
   parent_location:=nullif(p->>'parentLocation','');
   IF expected<>0 OR p->>'parentLocation' IS NULL OR parent_location=code OR (parent_location IS NOT NULL AND (
    NOT EXISTS(SELECT 1 FROM hft.location WHERE (legal_entity_id,warehouse_id,location_id)=(he,hw,parent_location) AND active)
    OR EXISTS(SELECT 1 FROM hft.stock_account WHERE (legal_entity_id,warehouse_id,location_key)=(he,hw,parent_location))
   )) THEN RAISE EXCEPTION 'HF138_LOCATION_PARENT_DENIED'; END IF;
   INSERT INTO hft.location(legal_entity_id,warehouse_id,location_id,parent_location_id,display_name)
    VALUES(he,hw,code,parent_location,btrim(name_input)) RETURNING to_jsonb(location) INTO after_row;
  ELSE
   SELECT to_jsonb(l) INTO before_row FROM hft.location l WHERE (l.legal_entity_id,l.warehouse_id,l.location_id)=(he,hw,code) AND l.version=expected AND l.active;
   IF NOT FOUND THEN RAISE EXCEPTION 'HF132_REVISION_CONFLICT' USING ERRCODE='23505'; END IF;
   UPDATE hft.location SET display_name=btrim(name_input),version=version+1 WHERE (legal_entity_id,warehouse_id,location_id)=(he,hw,code) AND version=expected
   RETURNING to_jsonb(location) INTO after_row;
  END IF;
 ELSIF kind='WAREHOUSE' AND action='EDIT' THEN
  name_input:=p->>'displayName';
  IF code<>hw OR name_input IS NULL OR length(btrim(name_input)) NOT BETWEEN 1 AND 240 OR name_input~'[[:cntrl:]]' THEN RAISE EXCEPTION 'HF132_INPUT_DENIED'; END IF;
  SELECT to_jsonb(w) INTO before_row FROM hft.warehouse w WHERE (w.legal_entity_id,w.site_id,w.warehouse_id)=(he,hs,hw) AND w.version=expected AND w.active;
  IF NOT FOUND THEN RAISE EXCEPTION 'HF132_REVISION_CONFLICT' USING ERRCODE='23505'; END IF;
  UPDATE hft.warehouse SET name=btrim(name_input),version=version+1 WHERE (legal_entity_id,site_id,warehouse_id)=(he,hs,hw) AND version=expected RETURNING to_jsonb(warehouse) INTO after_row;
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
 SET CONSTRAINTS ALL IMMEDIATE;
 RETURN result;
END $parent$
 OR NOT EXISTS(SELECT 1 FROM pg_attribute WHERE attrelid='hft.item_version_catalog'::regclass AND attname='identity_kind' AND NOT attisdropped)
 OR EXISTS(SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname='hft' AND c.relname LIKE 'planning_%')
 OR EXISTS(SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='hft' AND p.proname LIKE 'planning_%')
 THEN RAISE EXCEPTION 'HF139_PREREQUISITES_DENIED'; END IF;
END $preflight$;

DO $provider_preflight$ BEGIN
 IF current_user<>session_user OR (SELECT count(*) FROM pg_auth_members m JOIN pg_roles r ON r.oid=m.roleid JOIN pg_roles g ON g.oid=m.grantor JOIN pg_roles u ON u.oid=m.member WHERE r.rolname IN('hft_engineering','hft_r1_phase1_owner','hft_r1_roles_owner') AND u.rolname=session_user AND g.rolname='cloud_admin' AND g.rolsuper AND m.admin_option AND NOT m.inherit_option AND NOT m.set_option)<>3
 OR EXISTS(SELECT 1 FROM pg_roles r WHERE r.rolname IN('hft_engineering','hft_r1_phase1_owner','hft_r1_roles_owner') AND (r.rolcanlogin OR r.rolinherit OR r.rolsuper OR r.rolcreaterole OR r.rolcreatedb OR r.rolreplication OR r.rolbypassrls OR pg_has_role(session_user,r.oid,'SET') OR pg_has_role(session_user,r.oid,'USAGE')))
 OR has_schema_privilege('hft_engineering','hft_phase1','USAGE,CREATE')
 OR EXISTS(SELECT 1 FROM pg_attribute a JOIN pg_class c ON c.oid=a.attrelid JOIN pg_namespace z ON z.oid=c.relnamespace WHERE z.nspname='hft_phase1' AND c.relname='operation' AND a.attname='request_id' AND has_column_privilege('hft_engineering',c.oid,a.attnum,'REFERENCES'))
 THEN RAISE EXCEPTION 'HF139_NEON_PROVIDER_PREFLIGHT_DENIED'; END IF; END $provider_preflight$;

GRANT hft_engineering,hft_r1_phase1_owner,hft_r1_roles_owner TO hft_r1_retained_masters_np077_owner WITH ADMIN FALSE, INHERIT FALSE, SET TRUE GRANTED BY CURRENT_USER;

SET LOCAL ROLE hft_r1_phase1_owner;

GRANT USAGE ON SCHEMA hft_phase1 TO hft_engineering;

GRANT REFERENCES(request_id) ON hft_phase1.operation TO hft_engineering;

RESET ROLE;

SET LOCAL ROLE hft_engineering;

CREATE TABLE hft.planning_drone_model(
 legal_entity_id text NOT NULL,site_id text NOT NULL,warehouse_id text NOT NULL,
 model_id uuid NOT NULL DEFAULT pg_catalog.gen_random_uuid(),
 model_name text NOT NULL CHECK(length(btrim(model_name)) BETWEEN 1 AND 160),
 variant_name text NOT NULL CHECK(length(btrim(variant_name)) BETWEEN 1 AND 160),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 PRIMARY KEY(legal_entity_id,site_id,warehouse_id,model_id),
 FOREIGN KEY(legal_entity_id,site_id) REFERENCES hft.site(legal_entity_id,id),
 FOREIGN KEY(legal_entity_id,warehouse_id) REFERENCES hft.warehouse(legal_entity_id,warehouse_id)
);

-- Internal stable UUID is NOT an issued corporate drone code. No format guessed.
CREATE UNIQUE INDEX planning_drone_identity_unique ON hft.planning_drone_model
 (legal_entity_id,site_id,warehouse_id,lower(btrim(model_name)),lower(btrim(variant_name)));

CREATE TABLE hft.planning_bom_subject(
 legal_entity_id text NOT NULL,site_id text NOT NULL,warehouse_id text NOT NULL,
 bom_id uuid NOT NULL DEFAULT pg_catalog.gen_random_uuid(),
 subject_kind text NOT NULL CHECK(subject_kind IN('DRONE','SFG')),
 drone_model_id uuid,item_code text,version_code text,
 PRIMARY KEY(legal_entity_id,site_id,warehouse_id,bom_id),
 FOREIGN KEY(legal_entity_id,site_id,warehouse_id,drone_model_id)
 REFERENCES hft.planning_drone_model(legal_entity_id,site_id,warehouse_id,model_id),
 FOREIGN KEY(legal_entity_id,item_code,version_code)
 REFERENCES hft.item_version_catalog(legal_entity_id,item_code,version_code),
 CHECK((subject_kind='DRONE' AND drone_model_id IS NOT NULL AND item_code IS NULL AND version_code IS NULL)
 OR (subject_kind='SFG' AND drone_model_id IS NULL AND item_code IS NOT NULL AND version_code IS NOT NULL))
);

CREATE UNIQUE INDEX planning_drone_bom_unique ON hft.planning_bom_subject
 (legal_entity_id,site_id,warehouse_id,drone_model_id) WHERE subject_kind='DRONE';

CREATE UNIQUE INDEX planning_sfg_bom_unique ON hft.planning_bom_subject
 (legal_entity_id,site_id,warehouse_id,item_code,version_code) WHERE subject_kind='SFG';

CREATE TABLE hft.planning_bom_revision(
 legal_entity_id text NOT NULL,site_id text NOT NULL,warehouse_id text NOT NULL,bom_id uuid NOT NULL,
 revision_id uuid NOT NULL DEFAULT pg_catalog.gen_random_uuid(),
 revision_no integer NOT NULL CHECK(revision_no>0),
 prior_revision_id uuid, state text NOT NULL DEFAULT 'DRAFT' CHECK(state='DRAFT'),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 PRIMARY KEY(legal_entity_id,site_id,warehouse_id,bom_id,revision_id),
 UNIQUE(legal_entity_id,site_id,warehouse_id,revision_id),
 UNIQUE(legal_entity_id,site_id,warehouse_id,bom_id,revision_no),
 FOREIGN KEY(legal_entity_id,site_id,warehouse_id,bom_id)
 REFERENCES hft.planning_bom_subject,
 FOREIGN KEY(legal_entity_id,site_id,warehouse_id,bom_id,prior_revision_id)
 REFERENCES hft.planning_bom_revision,
 CHECK((revision_no=1)=(prior_revision_id IS NULL))
);

CREATE TABLE hft.planning_bom_applicability(
 legal_entity_id text NOT NULL,site_id text NOT NULL,warehouse_id text NOT NULL,revision_id uuid NOT NULL,
 model_id uuid NOT NULL,
 PRIMARY KEY(legal_entity_id,site_id,warehouse_id,revision_id,model_id),
 FOREIGN KEY(legal_entity_id,site_id,warehouse_id,revision_id)
 REFERENCES hft.planning_bom_revision(legal_entity_id,site_id,warehouse_id,revision_id),
 FOREIGN KEY(legal_entity_id,site_id,warehouse_id,model_id)
 REFERENCES hft.planning_drone_model(legal_entity_id,site_id,warehouse_id,model_id)
);

CREATE TABLE hft.planning_bom_line(
 legal_entity_id text NOT NULL,site_id text NOT NULL,warehouse_id text NOT NULL,revision_id uuid NOT NULL,
 item_code text NOT NULL,version_code text NOT NULL,uom text NOT NULL,
 quantity_micro bigint NOT NULL CHECK(quantity_micro>0),child_revision_id uuid,
 PRIMARY KEY(legal_entity_id,site_id,warehouse_id,revision_id,item_code,version_code,uom),
 FOREIGN KEY(legal_entity_id,site_id,warehouse_id,revision_id)
 REFERENCES hft.planning_bom_revision(legal_entity_id,site_id,warehouse_id,revision_id),
 FOREIGN KEY(legal_entity_id,site_id,warehouse_id,child_revision_id)
 REFERENCES hft.planning_bom_revision(legal_entity_id,site_id,warehouse_id,revision_id),
 FOREIGN KEY(legal_entity_id,item_code,version_code)
 REFERENCES hft.item_version_catalog(legal_entity_id,item_code,version_code)
);

CREATE TABLE hft.planning_draft_request(
 request_id uuid PRIMARY KEY,legal_entity_id text NOT NULL,site_id text NOT NULL,warehouse_id text NOT NULL,
 actor_subject text NOT NULL,actor_employee_id text NOT NULL,actor_person_id text NOT NULL,
 action text NOT NULL CHECK(action IN('DRONE_CREATE','BOM_CREATE','BOM_REVISE')),
 payload jsonb NOT NULL,payload_sha256 text NOT NULL CHECK(payload_sha256~'^[0-9a-f]{64}$'),
 reason text NOT NULL CHECK(length(btrim(reason)) BETWEEN 8 AND 300),
 result jsonb NOT NULL,created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 FOREIGN KEY(legal_entity_id,actor_employee_id) REFERENCES hft.employee(legal_entity_id,employee_id)
);

DO $immutable$
DECLARE t text;
BEGIN
 FOREACH t IN ARRAY ARRAY['planning_drone_model','planning_bom_subject','planning_bom_revision','planning_bom_applicability','planning_bom_line','planning_draft_request'] LOOP
 EXECUTE format('CREATE TRIGGER %I BEFORE UPDATE OR DELETE ON hft.%I FOR EACH ROW EXECUTE FUNCTION hft.deny_fact_mutation()', 'immutable_'||t,t);
 EXECUTE format('ALTER TABLE hft.%I ENABLE ALWAYS TRIGGER %I',t,'immutable_'||t);
 EXECUTE format('REVOKE ALL ON hft.%I FROM PUBLIC',t);
 END LOOP;
END $immutable$;

-- Owner-only source gateway. Explicit application action admission is NOT
-- inferred from this canonical identity check. No EXECUTE to any runtime.
CREATE FUNCTION hft.planning_draft_write_v1(
 p_entity text,p_site text,p_warehouse text,p_subject text,p_employee text,p_person text,
 p_request uuid,p_action text,p_reason text,p_payload jsonb
) RETURNS jsonb LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog,pg_temp AS $write$
DECLARE old hft.planning_draft_request%ROWTYPE; digest text; result jsonb;
 drone uuid; bid uuid; rid uuid; prior uuid; n integer; kind text; code text; ver text;
 model_ids uuid[]; m uuid; line jsonb; child uuid; q numeric; target hft.planning_bom_subject%ROWTYPE;
BEGIN
 IF p_request IS NULL OR p_payload IS NULL OR jsonb_typeof(p_payload)<>'object' OR p_action NOT IN('DRONE_CREATE','BOM_CREATE','BOM_REVISE')
 OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 8 AND 300 OR p_subject IS NULL OR p_employee IS NULL OR p_person IS NULL
 THEN RAISE EXCEPTION 'PLANNING_DRAFT_INVALID'; END IF;
 -- Preserve existing role revocation fence; actor linkage/scopes checked in
 -- the same transaction. No browser-provided authority or stock capability.
 PERFORM pg_advisory_xact_lock(1212568624,77);
 IF NOT EXISTS(SELECT 1 FROM hft_app_roles.identity_binding b JOIN hft.employee e
 ON e.legal_entity_id=b.legal_entity_id AND e.employee_id=b.employee_id
 JOIN hft.warehouse w ON w.legal_entity_id=e.legal_entity_id
 JOIN hft.site s ON s.legal_entity_id=w.legal_entity_id AND s.id=w.site_id
 JOIN hft.legal_entity z ON z.id=e.legal_entity_id
 JOIN hft_app_roles.scope_lock l ON l.legal_entity_id=w.legal_entity_id AND l.site_id=w.site_id AND l.warehouse_id=w.warehouse_id
 WHERE b.legal_entity_id=p_entity AND b.subject=p_subject AND b.employee_id=p_employee AND b.person_id=p_person AND b.active
 AND e.active AND e.site_id=p_site AND w.site_id=p_site AND w.warehouse_id=p_warehouse AND w.active AND s.active AND z.active)
 THEN RAISE EXCEPTION 'PLANNING_DRAFT_ACTOR_SCOPE_DENIED'; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('HFT:PLANNING:DRAFT:'||p_request::text,0));
 digest=encode(sha256(convert_to(p_payload::text,'UTF8')),'hex');
 SELECT * INTO old FROM hft.planning_draft_request WHERE request_id=p_request;
 IF FOUND THEN
  IF (old.legal_entity_id,old.site_id,old.warehouse_id,old.actor_subject,old.actor_employee_id,old.actor_person_id,old.action,old.reason,old.payload_sha256)
   IS DISTINCT FROM (p_entity,p_site,p_warehouse,p_subject,p_employee,p_person,p_action,p_reason,digest)
   OR old.payload IS DISTINCT FROM p_payload THEN RAISE EXCEPTION 'PLANNING_REQUEST_ID_REUSED'; END IF;
  RETURN old.result;
 END IF;
 IF p_action='DRONE_CREATE' THEN
  IF NOT (p_payload ?& ARRAY['name','variant']) OR (SELECT count(*) FROM jsonb_object_keys(p_payload))<>2
   OR jsonb_typeof(p_payload->'name')<>'string' OR jsonb_typeof(p_payload->'variant')<>'string'
   THEN RAISE EXCEPTION 'PLANNING_DRONE_FIELDS'; END IF;
  INSERT INTO hft.planning_drone_model(legal_entity_id,site_id,warehouse_id,model_name,variant_name)
   VALUES(p_entity,p_site,p_warehouse,btrim(p_payload->>'name'),btrim(p_payload->>'variant')) RETURNING model_id INTO drone;
  result=jsonb_build_object('state','DRAFT','modelId',drone,'corporateCode',NULL);
 ELSE
  IF NOT (p_payload ?& ARRAY['subjectKind','droneModelId','itemCode','versionCode','priorRevisionId','modelIds','lines'])
   OR (SELECT count(*) FROM jsonb_object_keys(p_payload))<>7 OR jsonb_typeof(p_payload->'modelIds')<>'array' OR jsonb_typeof(p_payload->'lines')<>'array'
   OR jsonb_array_length(p_payload->'modelIds') NOT BETWEEN 1 AND 100 OR jsonb_array_length(p_payload->'lines') NOT BETWEEN 1 AND 2000
  THEN RAISE EXCEPTION 'PLANNING_BOM_FIELDS'; END IF;
  kind=p_payload->>'subjectKind'; drone=(p_payload->>'droneModelId')::uuid; code=p_payload->>'itemCode';ver=p_payload->>'versionCode';prior=(p_payload->>'priorRevisionId')::uuid;
  IF kind IS NULL OR kind NOT IN('DRONE','SFG') OR (p_action='BOM_CREATE' AND prior IS NOT NULL) OR (p_action='BOM_REVISE' AND prior IS NULL)
   OR (kind='DRONE' AND (drone IS NULL OR code IS NOT NULL OR ver IS NOT NULL))
   OR (kind='SFG' AND (drone IS NOT NULL OR code IS NULL OR ver IS NULL))
   THEN RAISE EXCEPTION 'PLANNING_BOM_SUBJECT_INVALID'; END IF;
  SELECT array_agg(v::uuid ORDER BY v) INTO model_ids FROM jsonb_array_elements_text(p_payload->'modelIds') v;
  IF array_position(model_ids,NULL) IS NOT NULL OR cardinality(model_ids)<>(SELECT count(DISTINCT v) FROM unnest(model_ids) v)
   OR (SELECT count(*) FROM hft.planning_drone_model d WHERE (d.legal_entity_id,d.site_id,d.warehouse_id)=(p_entity,p_site,p_warehouse) AND d.model_id=ANY(model_ids))<>cardinality(model_ids)
   OR (kind='DRONE' AND model_ids<>ARRAY[drone])
   OR (kind='SFG' AND p_action='BOM_CREATE' AND cardinality(model_ids)<>1)
   THEN RAISE EXCEPTION 'PLANNING_BOM_APPLICABILITY_DENIED'; END IF;
  IF kind='SFG' AND NOT EXISTS(SELECT 1 FROM hft.item i JOIN hft.item_version_catalog v USING(legal_entity_id,item_code)
   WHERE i.legal_entity_id=p_entity AND i.item_code=code AND i.active AND v.version_code=ver AND v.state='ACTIVE')
   THEN RAISE EXCEPTION 'PLANNING_SFG_CANONICAL_VERSION_DENIED'; END IF;
  IF p_action='BOM_CREATE' THEN
   INSERT INTO hft.planning_bom_subject(legal_entity_id,site_id,warehouse_id,subject_kind,drone_model_id,item_code,version_code)
    VALUES(p_entity,p_site,p_warehouse,kind,drone,code,ver) RETURNING bom_id INTO bid;
   n=1;
  ELSE
   SELECT b.* INTO target FROM hft.planning_bom_subject b JOIN hft.planning_bom_revision r USING(legal_entity_id,site_id,warehouse_id,bom_id)
    WHERE (r.legal_entity_id,r.site_id,r.warehouse_id,r.revision_id)=(p_entity,p_site,p_warehouse,prior);
   IF NOT FOUND OR (target.subject_kind,target.drone_model_id,target.item_code,target.version_code) IS DISTINCT FROM (kind,drone,code,ver)
    THEN RAISE EXCEPTION 'PLANNING_BOM_PRIOR_SCOPE_DENIED'; END IF;
   bid=target.bom_id;
   SELECT r.revision_no+1 INTO n FROM hft.planning_bom_revision r WHERE (r.legal_entity_id,r.site_id,r.warehouse_id,r.bom_id,r.revision_id)=(p_entity,p_site,p_warehouse,bid,prior)
    AND NOT EXISTS(SELECT 1 FROM hft.planning_bom_revision later WHERE (later.legal_entity_id,later.site_id,later.warehouse_id,later.bom_id)=(p_entity,p_site,p_warehouse,bid) AND later.revision_no>r.revision_no);
   IF NOT FOUND THEN RAISE EXCEPTION 'PLANNING_BOM_REVISION_CONFLICT'; END IF;
  END IF;
  INSERT INTO hft.planning_bom_revision(legal_entity_id,site_id,warehouse_id,bom_id,revision_no,prior_revision_id)
   VALUES(p_entity,p_site,p_warehouse,bid,n,prior) RETURNING revision_id INTO rid;
  FOREACH m IN ARRAY model_ids LOOP
   INSERT INTO hft.planning_bom_applicability VALUES(p_entity,p_site,p_warehouse,rid,m);
  END LOOP;
  FOR line IN SELECT value FROM jsonb_array_elements(p_payload->'lines') LOOP
   IF jsonb_typeof(line)<>'object' OR NOT(line ?& ARRAY['itemCode','versionCode','uom','quantity','childRevisionId'])
    OR (SELECT count(*) FROM jsonb_object_keys(line))<>5 OR jsonb_typeof(line->'quantity')<>'string'
    OR (line->>'quantity')!~'^(0|[1-9][0-9]*)(\.[0-9]{1,6})?$'
    THEN RAISE EXCEPTION 'PLANNING_BOM_LINE_INVALID'; END IF;
   q=(line->>'quantity')::numeric*1000000;child=(line->>'childRevisionId')::uuid;
   IF q<=0 OR q>9223372036854775807 OR NOT EXISTS(SELECT 1 FROM hft.item i JOIN hft.item_version_catalog v USING(legal_entity_id,item_code)
    WHERE i.legal_entity_id=p_entity AND i.item_code=line->>'itemCode' AND i.active AND i.uom=line->>'uom' AND v.version_code=line->>'versionCode' AND v.state='ACTIVE')
    THEN RAISE EXCEPTION 'PLANNING_BOM_CANONICAL_LINE_DENIED'; END IF;
   IF child IS NOT NULL THEN
    IF NOT EXISTS(SELECT 1 FROM hft.planning_bom_revision r JOIN hft.planning_bom_subject b USING(legal_entity_id,site_id,warehouse_id,bom_id)
     WHERE (r.legal_entity_id,r.site_id,r.warehouse_id,r.revision_id)=(p_entity,p_site,p_warehouse,child) AND b.subject_kind='SFG' AND b.item_code=line->>'itemCode' AND b.version_code=line->>'versionCode')
     OR EXISTS(SELECT 1 FROM unnest(model_ids) x WHERE NOT EXISTS(SELECT 1 FROM hft.planning_bom_applicability a WHERE (a.legal_entity_id,a.site_id,a.warehouse_id,a.revision_id,a.model_id)=(p_entity,p_site,p_warehouse,child,x)))
     THEN RAISE EXCEPTION 'PLANNING_SFG_CHILD_SCOPE_DENIED'; END IF;
    IF EXISTS(WITH RECURSIVE edges(rev) AS (
     SELECT child UNION SELECT l.child_revision_id FROM edges e JOIN hft.planning_bom_line l ON (l.legal_entity_id,l.site_id,l.warehouse_id,l.revision_id)=(p_entity,p_site,p_warehouse,e.rev) WHERE l.child_revision_id IS NOT NULL
    ) SELECT 1 FROM edges e JOIN hft.planning_bom_revision r ON (r.legal_entity_id,r.site_id,r.warehouse_id,r.revision_id)=(p_entity,p_site,p_warehouse,e.rev) WHERE r.bom_id=bid)
     THEN RAISE EXCEPTION 'PLANNING_BOM_CYCLE'; END IF;
   ELSIF EXISTS(SELECT 1 FROM hft.planning_bom_subject b WHERE (b.legal_entity_id,b.site_id,b.warehouse_id)=(p_entity,p_site,p_warehouse) AND b.subject_kind='SFG' AND b.item_code=line->>'itemCode' AND b.version_code=line->>'versionCode')
    THEN RAISE EXCEPTION 'PLANNING_SFG_REVISION_REQUIRED';
   END IF;
   INSERT INTO hft.planning_bom_line VALUES(p_entity,p_site,p_warehouse,rid,line->>'itemCode',line->>'versionCode',line->>'uom',q::bigint,child);
  END LOOP;
  result=jsonb_build_object('state','DRAFT','bomId',bid,'revisionId',rid,'revision',n,'priorRevisionId',prior);
 END IF;
 INSERT INTO hft.planning_draft_request(request_id,legal_entity_id,site_id,warehouse_id,actor_subject,actor_employee_id,actor_person_id,action,payload,payload_sha256,reason,result)
 VALUES(p_request,p_entity,p_site,p_warehouse,p_subject,p_employee,p_person,p_action,p_payload,digest,p_reason,result);
 RETURN result;
END $write$;

REVOKE ALL ON FUNCTION hft.planning_draft_write_v1(text,text,text,text,text,text,uuid,text,text,jsonb) FROM PUBLIC;

-- Model edits are append-only labels on the existing stable model identity.
CREATE TABLE hft.planning_drone_label_revision(
 legal_entity_id text NOT NULL,site_id text NOT NULL,warehouse_id text NOT NULL,model_id uuid NOT NULL,
 revision_no integer NOT NULL CHECK(revision_no>1),model_name text NOT NULL CHECK(length(btrim(model_name)) BETWEEN 1 AND 160),
 variant_name text NOT NULL CHECK(length(btrim(variant_name)) BETWEEN 1 AND 160),
 request_id uuid NOT NULL UNIQUE REFERENCES hft_phase1.operation(request_id) DEFERRABLE INITIALLY DEFERRED,
 changed_by text NOT NULL,changed_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 PRIMARY KEY(legal_entity_id,site_id,warehouse_id,model_id,revision_no),
 FOREIGN KEY(legal_entity_id,site_id,warehouse_id,model_id) REFERENCES hft.planning_drone_model
);

CREATE VIEW hft.planning_current_drone_v1 WITH (security_invoker=true) AS
 SELECT m.legal_entity_id,m.site_id,m.warehouse_id,m.model_id,
 coalesce(r.model_name,m.model_name) AS model_name,coalesce(r.variant_name,m.variant_name) AS variant_name,coalesce(r.revision_no,1) AS revision_no
 FROM hft.planning_drone_model m LEFT JOIN LATERAL (
 SELECT x.model_name,x.variant_name,x.revision_no FROM hft.planning_drone_label_revision x
 WHERE (x.legal_entity_id,x.site_id,x.warehouse_id,x.model_id)=(m.legal_entity_id,m.site_id,m.warehouse_id,m.model_id) ORDER BY revision_no DESC LIMIT 1
 ) r ON true;

CREATE TABLE hft.planning_bom_activation(
 legal_entity_id text NOT NULL,site_id text NOT NULL,warehouse_id text NOT NULL,revision_id uuid NOT NULL,
 request_id uuid NOT NULL UNIQUE REFERENCES hft_phase1.operation(request_id) DEFERRABLE INITIALLY DEFERRED,
 activated_by text NOT NULL,activated_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 activation_sha256 text NOT NULL CHECK(activation_sha256~'^[0-9a-f]{64}$'),
 PRIMARY KEY(legal_entity_id,site_id,warehouse_id,revision_id),
 FOREIGN KEY(legal_entity_id,site_id,warehouse_id,revision_id) REFERENCES hft.planning_bom_revision(legal_entity_id,site_id,warehouse_id,revision_id)
);

-- Root models use the newest explicitly activated revision. Frozen SFG
-- references may continue to use their exact earlier activated revision.
CREATE VIEW hft.planning_effective_interval_v1 WITH (security_invoker=true) AS
 SELECT a.legal_entity_id,a.site_id,a.warehouse_id,a.revision_id,a.activation_sha256 AS evidence_sha256,a.activated_at AS effective_from,NULL::timestamptz AS effective_to
 FROM hft.planning_bom_activation a JOIN hft.planning_bom_revision r USING(legal_entity_id,site_id,warehouse_id,revision_id)
 JOIN hft.planning_bom_subject b USING(legal_entity_id,site_id,warehouse_id,bom_id)
 WHERE b.subject_kind='SFG' OR NOT EXISTS(
 SELECT 1 FROM hft.planning_bom_revision newer JOIN hft.planning_bom_activation aa USING(legal_entity_id,site_id,warehouse_id,revision_id)
 WHERE (newer.legal_entity_id,newer.site_id,newer.warehouse_id,newer.bom_id)=(r.legal_entity_id,r.site_id,r.warehouse_id,r.bom_id) AND newer.revision_no>r.revision_no);

DO $immutable$
DECLARE t text;
BEGIN
 FOREACH t IN ARRAY ARRAY['planning_drone_label_revision','planning_bom_activation'] LOOP
  EXECUTE format('CREATE TRIGGER %I BEFORE UPDATE OR DELETE ON hft.%I FOR EACH ROW EXECUTE FUNCTION hft.deny_fact_mutation()', 'immutable_'||t,t);
  EXECUTE format('ALTER TABLE hft.%I ENABLE ALWAYS TRIGGER %I',t,'immutable_'||t);
 END LOOP;
 FOREACH t IN ARRAY ARRAY['planning_drone_model','planning_bom_subject','planning_bom_revision','planning_bom_applicability','planning_bom_line','planning_draft_request','planning_drone_label_revision','planning_bom_activation'] LOOP
  EXECUTE format('CREATE TRIGGER %I BEFORE TRUNCATE ON hft.%I FOR EACH STATEMENT EXECUTE FUNCTION hft.deny_fact_mutation()', 'no_truncate_'||t,t);
  EXECUTE format('ALTER TABLE hft.%I ENABLE ALWAYS TRIGGER %I',t,'no_truncate_'||t);
  EXECUTE format('REVOKE ALL ON hft.%I FROM PUBLIC',t);
 END LOOP;
END $immutable$;

REVOKE ALL ON hft.planning_current_drone_v1,hft.planning_effective_interval_v1 FROM PUBLIC;

CREATE FUNCTION hft.planning_requirements_read_v1(e text,s text,w text,sub text,emp text,person text,model uuid)
 RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog,pg_temp AS $requirements$
DECLARE at timestamptz; model_rows jsonb; root uuid; nodes jsonb; scope_name jsonb; node_count integer; line_count bigint;
BEGIN
 PERFORM pg_advisory_xact_lock_shared(1212568624,77);
 IF current_user<>'hft_r1_phase1_owner'
 THEN RAISE EXCEPTION 'MIS_REQUIREMENTS_SCOPE_DENIED' USING ERRCODE='42501'; END IF;
 at=transaction_timestamp();
 SELECT jsonb_build_object('companyName',z.name,'siteName',t.name,'warehouseName',q.name) INTO STRICT scope_name
 FROM hft.legal_entity z JOIN hft.site t ON t.legal_entity_id=z.id
 JOIN hft.warehouse q ON q.legal_entity_id=t.legal_entity_id AND q.site_id=t.id
 WHERE z.id=e AND t.id=s AND q.warehouse_id=w;
 SELECT COALESCE(jsonb_agg(x.obj ORDER BY x.model_id),'[]'::jsonb) INTO model_rows FROM(
 SELECT m.model_id,jsonb_build_object('id',m.model_id,'name',m.model_name,'variant',m.variant_name,'revisionId',r.revision_id,
  'revision',r.revision_no,'evidenceSha256',p.evidence_sha256,'effectiveFrom',p.effective_from,'effectiveTo',p.effective_to) obj
 FROM hft.planning_current_drone_v1 m JOIN hft.planning_bom_subject b
 ON (b.legal_entity_id,b.site_id,b.warehouse_id,b.drone_model_id)=(m.legal_entity_id,m.site_id,m.warehouse_id,m.model_id)
 JOIN hft.planning_bom_revision r ON (r.legal_entity_id,r.site_id,r.warehouse_id,r.bom_id)=(b.legal_entity_id,b.site_id,b.warehouse_id,b.bom_id)
 JOIN hft.planning_effective_interval_v1 p ON (p.legal_entity_id,p.site_id,p.warehouse_id,p.revision_id)=(r.legal_entity_id,r.site_id,r.warehouse_id,r.revision_id)
 WHERE (m.legal_entity_id,m.site_id,m.warehouse_id)=(e,s,w) AND b.subject_kind='DRONE'
 AND tstzrange(p.effective_from,p.effective_to,'[)') @> at
 ORDER BY m.model_id LIMIT 101) x;
 IF jsonb_array_length(model_rows)>100 OR jsonb_array_length(model_rows)<>(SELECT count(DISTINCT x->>'id') FROM jsonb_array_elements(model_rows) x)
 THEN RAISE EXCEPTION 'MIS_APPROVED_MODEL_CATALOG_NOT_COMPLETE'; END IF;
 IF model IS NOT NULL THEN
  SELECT (x->>'revisionId')::uuid INTO root FROM jsonb_array_elements(model_rows) x WHERE (x->>'id')::uuid=model;
  IF NOT FOUND THEN RAISE EXCEPTION 'MIS_MODEL_NOT_EFFECTIVE'; END IF;
  WITH RECURSIVE reachable(id) AS (
    SELECT root UNION SELECT l.child_revision_id FROM reachable q JOIN hft.planning_bom_line l
      ON (l.legal_entity_id,l.site_id,l.warehouse_id,l.revision_id)=(e,s,w,q.id) WHERE l.child_revision_id IS NOT NULL
  ), checked AS (
    SELECT q.id,p.evidence_sha256,b.subject_kind,b.item_code,b.version_code,b.bom_id,
    (p.revision_id IS NOT NULL AND tstzrange(p.effective_from,p.effective_to,'[)') @> at
    AND EXISTS(SELECT 1 FROM hft.planning_bom_applicability a WHERE (a.legal_entity_id,a.site_id,a.warehouse_id,a.revision_id,a.model_id)=(e,s,w,q.id,model))) ok
    FROM reachable q LEFT JOIN hft.planning_bom_revision r ON (r.legal_entity_id,r.site_id,r.warehouse_id,r.revision_id)=(e,s,w,q.id)
    LEFT JOIN hft.planning_bom_subject b ON (b.legal_entity_id,b.site_id,b.warehouse_id,b.bom_id)=(e,s,w,r.bom_id)
    LEFT JOIN hft.planning_effective_interval_v1 p ON (p.legal_entity_id,p.site_id,p.warehouse_id,p.revision_id)=(e,s,w,q.id)
  ), line_rows AS (
    SELECT l.*, (i.active IS TRUE AND v.state='ACTIVE' AND i.uom=l.uom
      AND (l.child_revision_id IS NULL OR EXISTS(SELECT 1 FROM checked c WHERE c.id=l.child_revision_id AND c.subject_kind='SFG' AND c.item_code=l.item_code AND c.version_code=l.version_code))) AS ok
    FROM reachable q JOIN hft.planning_bom_line l ON (l.legal_entity_id,l.site_id,l.warehouse_id,l.revision_id)=(e,s,w,q.id)
    LEFT JOIN hft.item i USING(legal_entity_id,item_code)
    LEFT JOIN hft.item_version_catalog v ON (v.legal_entity_id,v.item_code,v.version_code)=(l.legal_entity_id,l.item_code,l.version_code)
  )
  SELECT count(*)::int,(SELECT count(*) FROM line_rows),
  COALESCE(jsonb_agg(jsonb_build_object('revisionId',c.id,'bomId',c.bom_id,'kind',c.subject_kind,'itemCode',c.item_code,'versionCode',c.version_code,
    'evidenceSha256',c.evidence_sha256,'verified',c.ok,
    'lines',(SELECT COALESCE(jsonb_agg(jsonb_build_object('itemCode',l.item_code,'productVersion',l.version_code,'uom',l.uom,
      'quantityMicro',l.quantity_micro::text,'childRevisionId',l.child_revision_id,'verified',l.ok) ORDER BY l.item_code,l.version_code,l.uom),'[]'::jsonb) FROM line_rows l WHERE l.revision_id=c.id)) ORDER BY c.id),'[]'::jsonb)
  INTO node_count,line_count,nodes FROM checked c;
  IF node_count NOT BETWEEN 1 AND 2000 OR line_count NOT BETWEEN 1 AND 10000
   OR EXISTS(SELECT 1 FROM jsonb_array_elements(nodes) n WHERE n->'verified' IS DISTINCT FROM 'true'::jsonb OR jsonb_array_length(n->'lines')=0
    OR EXISTS(SELECT 1 FROM jsonb_array_elements(n->'lines') l WHERE l->'verified' IS DISTINCT FROM 'true'::jsonb))
   THEN RAISE EXCEPTION 'MIS_REQUIREMENTS_GRAPH_NOT_VERIFIED'; END IF;
 END IF;
 -- Authorization checked again after reads; callers independently check signed expiry.
 IF current_user<>'hft_r1_phase1_owner'
 THEN RAISE EXCEPTION 'MIS_REQUIREMENTS_SCOPE_DENIED' USING ERRCODE='42501'; END IF;
 RETURN jsonb_build_object('state',CASE WHEN model IS NULL THEN 'CATALOG' ELSE 'REQUIREMENTS_SOURCE' END,
   'scope',jsonb_build_object('legalEntityId',e,'siteId',s,'warehouseId',w),'scopeName',scope_name,
   'asOf',to_char(at AT TIME ZONE 'UTC','YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'),'models',model_rows,
   'rootRevisionId',root,'nodes',nodes,'stockAdmitted',false,'sourceEpoch',encode(sha256(convert_to(jsonb_build_object('models',model_rows,'root',root,'nodes',nodes)::text,'UTF8')),'hex'));
END $requirements$;

RESET ROLE;

SET LOCAL ROLE hft_r1_phase1_owner;

CREATE FUNCTION hft_phase1.plan_write_v1(p jsonb,e text,s text,w text,sub text,emp text,person text,req uuid) RETURNS jsonb LANGUAGE plpgsql VOLATILE SET search_path=pg_catalog,pg_temp AS $planwrite$
DECLARE act text:=p->>'action'; data jsonb; model uuid; revision uuid; result jsonb; label_record record; bom_record record; now_at timestamptz; event_digest text;
BEGIN
 IF current_user<>'hft_r1_phase1_owner' OR current_setting('transaction_isolation')<>'serializable' OR current_setting('transaction_read_only')<>'off' THEN RAISE EXCEPTION 'HF139_WRITE_DENIED' USING ERRCODE='42501'; END IF;
 data:=(p->>'payload')::jsonb;
 IF jsonb_typeof(data) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'HF132_INPUT_DENIED'; END IF;
 IF act IN('DRONE_CREATE','DRONE_EDIT') THEN
  IF (SELECT count(*) FROM jsonb_object_keys(data))<>2 OR jsonb_typeof(data->'name') IS DISTINCT FROM 'string' OR jsonb_typeof(data->'variant') IS DISTINCT FROM 'string'
  OR length(btrim(data->>'name')) NOT BETWEEN 1 AND 160 OR length(btrim(data->>'variant')) NOT BETWEEN 1 AND 160
  OR (data->>'name')~'[[:cntrl:]]' OR (data->>'variant')~'[[:cntrl:]]' THEN RAISE EXCEPTION 'HF132_INPUT_DENIED'; END IF;
  IF act='DRONE_EDIT' THEN model:=(p->>'code')::uuid; END IF;
  IF EXISTS(SELECT 1 FROM hft.planning_current_drone_v1 d WHERE (d.legal_entity_id,d.site_id,d.warehouse_id)=(e,s,w)
   AND lower(btrim(d.model_name))=lower(btrim(data->>'name')) AND lower(btrim(d.variant_name))=lower(btrim(data->>'variant')) AND d.model_id IS DISTINCT FROM model)
  THEN RAISE EXCEPTION 'HF139_DRONE_DUPLICATE' USING ERRCODE='23505'; END IF;
 END IF;
 IF act IN('DRONE_CREATE','BOM_CREATE','BOM_REVISE') THEN
  IF (act IN('DRONE_CREATE','BOM_CREATE') AND p->>'expectedVersion'<>'0') THEN RAISE EXCEPTION 'HF132_REVISION_CONFLICT' USING ERRCODE='23505'; END IF;
  IF act='BOM_REVISE' THEN
   IF NOT EXISTS(SELECT 1 FROM hft.planning_bom_revision r WHERE (r.legal_entity_id,r.site_id,r.warehouse_id,r.revision_id)=(e,s,w,(data->>'priorRevisionId')::uuid) AND r.revision_no::text=p->>'expectedVersion')
   THEN RAISE EXCEPTION 'HF132_REVISION_CONFLICT' USING ERRCODE='23505'; END IF;
  END IF;
  IF act IN('BOM_CREATE','BOM_REVISE') AND (jsonb_typeof(data->'lines') IS DISTINCT FROM 'array' OR jsonb_array_length(data->'lines') NOT BETWEEN 1 AND 50) THEN RAISE EXCEPTION 'HF132_INPUT_DENIED'; END IF;
  result:=hft.planning_draft_write_v1(e,s,w,sub,emp,person,req,act,'Direct Owner Admin planning entry',data);
  RETURN result;
 ELSIF act='DRONE_EDIT' THEN
  SELECT * INTO label_record FROM hft.planning_current_drone_v1 d WHERE (d.legal_entity_id,d.site_id,d.warehouse_id,d.model_id)=(e,s,w,model);
  IF NOT FOUND OR label_record.revision_no::text<>p->>'expectedVersion' THEN RAISE EXCEPTION 'HF132_REVISION_CONFLICT' USING ERRCODE='23505'; END IF;
  INSERT INTO hft.planning_drone_label_revision(legal_entity_id,site_id,warehouse_id,model_id,revision_no,model_name,variant_name,request_id,changed_by)
  VALUES(e,s,w,model,label_record.revision_no+1,btrim(data->>'name'),btrim(data->>'variant'),req,sub);
  RETURN jsonb_build_object('modelId',model,'revision',label_record.revision_no+1,'name',btrim(data->>'name'),'variant',btrim(data->>'variant'),'before',to_jsonb(label_record));
 ELSIF act='BOM_ACTIVATE' THEN
  IF data<>'{}'::jsonb THEN RAISE EXCEPTION 'HF132_INPUT_DENIED'; END IF;
  revision:=(p->>'code')::uuid;
  SELECT r.* INTO bom_record FROM hft.planning_bom_revision r WHERE (r.legal_entity_id,r.site_id,r.warehouse_id,r.revision_id)=(e,s,w,revision);
  IF NOT FOUND OR bom_record.revision_no::text<>p->>'expectedVersion'
   OR EXISTS(SELECT 1 FROM hft.planning_bom_revision later WHERE (later.legal_entity_id,later.site_id,later.warehouse_id,later.bom_id)=(e,s,w,bom_record.bom_id) AND later.revision_no>bom_record.revision_no)
  THEN RAISE EXCEPTION 'HF132_REVISION_CONFLICT' USING ERRCODE='23505'; END IF;
  IF EXISTS(WITH RECURSIVE reachable(id) AS (
    SELECT revision UNION SELECT l.child_revision_id FROM reachable q JOIN hft.planning_bom_line l ON (l.legal_entity_id,l.site_id,l.warehouse_id,l.revision_id)=(e,s,w,q.id) WHERE l.child_revision_id IS NOT NULL
   ) SELECT 1 FROM reachable q WHERE
    (q.id<>revision AND NOT EXISTS(SELECT 1 FROM hft.planning_bom_activation a WHERE (a.legal_entity_id,a.site_id,a.warehouse_id,a.revision_id)=(e,s,w,q.id)))
    OR NOT EXISTS(SELECT 1 FROM hft.planning_bom_line l WHERE (l.legal_entity_id,l.site_id,l.warehouse_id,l.revision_id)=(e,s,w,q.id))
    OR EXISTS(SELECT 1 FROM hft.planning_bom_line l LEFT JOIN hft.item i USING(legal_entity_id,item_code) LEFT JOIN hft.item_version_catalog v ON (v.legal_entity_id,v.item_code,v.version_code)=(l.legal_entity_id,l.item_code,l.version_code)
      WHERE (l.legal_entity_id,l.site_id,l.warehouse_id,l.revision_id)=(e,s,w,q.id) AND (i.active IS DISTINCT FROM true OR i.uom IS DISTINCT FROM l.uom OR v.state IS DISTINCT FROM 'ACTIVE')))
  THEN RAISE EXCEPTION 'HF139_BOM_GRAPH_NOT_ACTIVE'; END IF;
  now_at:=clock_timestamp();
  event_digest:=encode(sha256(convert_to(jsonb_build_object('action','BOM_ACTIVATE','requestId',req,'entity',e,'site',s,'warehouse',w,'revisionId',revision,'actor',sub,'activatedAt',now_at)::text,'UTF8')),'hex');
  INSERT INTO hft.planning_bom_activation(legal_entity_id,site_id,warehouse_id,revision_id,request_id,activated_by,activated_at,activation_sha256)
  VALUES(e,s,w,revision,req,sub,now_at,event_digest);
  RETURN jsonb_build_object('revisionId',revision,'revision',bom_record.revision_no,'state','ACTIVE','activationSha256',event_digest);
 END IF;
 RAISE EXCEPTION 'HF139_ACTION_DENIED' USING ERRCODE='42501';
END $planwrite$;

CREATE FUNCTION hft_phase1.plan_read_v1(p jsonb,e text,s text,w text,sub text,emp text,person text) RETURNS jsonb LANGUAGE plpgsql VOLATILE SET search_path=pg_catalog,pg_temp AS $planread$
DECLARE act text:=p->>'action'; rows jsonb; models jsonb; revisions jsonb; lines jsonb; items jsonb; cat jsonb; sources jsonb:='[]'::jsonb; selected jsonb; pick jsonb; source_data jsonb; mid uuid; rid uuid; stocks jsonb;
BEGIN
 IF current_user<>'hft_r1_phase1_owner' OR current_setting('transaction_isolation')<>'repeatable read' OR current_setting('transaction_read_only')<>'on' THEN RAISE EXCEPTION 'HF139_READ_DENIED' USING ERRCODE='42501'; END IF;
 IF act='PLAN_DIRECTORY' THEN
  SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x."modelId"),'[]'::jsonb) INTO models FROM (
   SELECT d.model_id AS "modelId",d.model_name AS name,d.variant_name AS variant,d.revision_no AS revision FROM hft.planning_current_drone_v1 d WHERE (d.legal_entity_id,d.site_id,d.warehouse_id)=(e,s,w) ORDER BY model_id LIMIT 101) x;
  SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x."revisionId"),'[]'::jsonb) INTO revisions FROM (
   SELECT r.revision_id AS "revisionId",r.bom_id AS "bomId",r.revision_no AS revision,r.prior_revision_id AS "priorRevisionId",b.subject_kind AS "subjectKind",b.drone_model_id AS "droneModelId",b.item_code AS "itemCode",b.version_code AS "versionCode",
   (a.revision_id IS NOT NULL) AS active,NOT EXISTS(SELECT 1 FROM hft.planning_bom_revision n WHERE (n.legal_entity_id,n.site_id,n.warehouse_id,n.bom_id)=(e,s,w,r.bom_id) AND n.revision_no>r.revision_no) AS latest
   FROM hft.planning_bom_revision r JOIN hft.planning_bom_subject b USING(legal_entity_id,site_id,warehouse_id,bom_id)
   LEFT JOIN hft.planning_bom_activation a USING(legal_entity_id,site_id,warehouse_id,revision_id)
   WHERE (r.legal_entity_id,r.site_id,r.warehouse_id)=(e,s,w) ORDER BY r.revision_id LIMIT 501) x;
  SELECT coalesce(jsonb_agg(to_jsonb(x)),'[]'::jsonb) INTO items FROM (
   SELECT i.item_code AS "itemCode",i.description,v.version_code AS "versionCode",i.uom
   FROM hft.item i JOIN hft.item_version_catalog v USING(legal_entity_id,item_code) WHERE i.legal_entity_id=e AND i.active AND v.state='ACTIVE'
   AND position(lower(coalesce(p->>'query','')) IN lower(i.item_code||' '||coalesce(i.description,'')))>0 ORDER BY i.item_code,v.version_code LIMIT 101) x;
  IF jsonb_array_length(models)>100 OR jsonb_array_length(revisions)>500 THEN RAISE EXCEPTION 'HF139_DIRECTORY_LIMIT'; END IF;
  RETURN jsonb_build_object('state','PLANNING_DIRECTORY','models',models,'revisions',revisions,'items',items);
 ELSIF act='PLAN_DETAIL' THEN
  rid:=(p->>'revisionId')::uuid;
  IF NOT EXISTS(SELECT 1 FROM hft.planning_bom_revision r WHERE (r.legal_entity_id,r.site_id,r.warehouse_id,r.revision_id)=(e,s,w,rid)) THEN RAISE EXCEPTION 'HF139_SCOPE_DENIED' USING ERRCODE='42501'; END IF;
  SELECT coalesce(jsonb_agg(jsonb_build_object('itemCode',l.item_code,'versionCode',l.version_code,'uom',l.uom,'quantityMicro',l.quantity_micro::text,'childRevisionId',l.child_revision_id) ORDER BY l.item_code,l.version_code,l.uom),'[]'::jsonb) INTO lines
  FROM hft.planning_bom_line l WHERE (l.legal_entity_id,l.site_id,l.warehouse_id,l.revision_id)=(e,s,w,rid);
  SELECT coalesce(jsonb_agg(a.model_id ORDER BY a.model_id),'[]'::jsonb) INTO models FROM hft.planning_bom_applicability a WHERE (a.legal_entity_id,a.site_id,a.warehouse_id,a.revision_id)=(e,s,w,rid);
  RETURN jsonb_build_object('state','PLANNING_DETAIL','revisionId',rid,'lines',lines,'modelIds',models);
 ELSIF act='PLAN_SOURCE' THEN
  selected:=(p->>'selection')::jsonb;
  IF jsonb_typeof(selected) IS DISTINCT FROM 'array' OR jsonb_array_length(selected)>6 THEN RAISE EXCEPTION 'HF132_INPUT_DENIED'; END IF;
  cat:=hft.planning_requirements_read_v1(e,s,w,sub,emp,person,NULL);
  FOR pick IN SELECT value FROM jsonb_array_elements(selected) LOOP
   mid:=(pick->>'modelId')::uuid;
   IF NOT EXISTS(SELECT 1 FROM jsonb_array_elements(cat->'models') m WHERE m->>'id'=mid::text AND m->>'revisionId'=pick->>'revisionId')
   THEN RAISE EXCEPTION 'HF139_BOM_SOURCE_CHANGED' USING ERRCODE='23505'; END IF;
   source_data:=hft.planning_requirements_read_v1(e,s,w,sub,emp,person,mid);
   sources:=sources||jsonb_build_array(source_data);
  END LOOP;
  WITH needed AS (
    SELECT DISTINCT l->>'itemCode' AS code,l->>'productVersion' AS version_code,l->>'uom' AS uom
    FROM jsonb_array_elements(sources) src CROSS JOIN LATERAL jsonb_array_elements(src->'nodes') n CROSS JOIN LATERAL jsonb_array_elements(n->'lines') l
  ), available AS (
   SELECT n.code,n.version_code,n.uom,CASE WHEN EXISTS(SELECT 1 FROM hft.stock_hold sh WHERE (sh.legal_entity_id,sh.site_id,sh.warehouse_id)=(e,s,w) AND sh.active AND (sh.item_code IS NULL OR sh.item_code=n.code))
   THEN 0::numeric ELSE coalesce(sum(sa.qty_micro::numeric-sa.reserved_micro),0) END AS quantity
   FROM needed n LEFT JOIN hft.stock_account sa ON (sa.legal_entity_id,sa.site_id,sa.warehouse_id,sa.item_code,sa.product_version_code)=(e,s,w,n.code,n.version_code)
    AND sa.account_kind='AVAILABLE' AND sa.condition='GOOD' GROUP BY n.code,n.version_code,n.uom
  )
  SELECT coalesce(jsonb_agg(jsonb_build_object('itemCode',a.code,'productVersion',a.version_code,'uom',a.uom,'availableMicro',a.quantity::text) ORDER BY a.code,a.version_code,a.uom),'[]'::jsonb) INTO stocks FROM available a;
  RETURN jsonb_build_object('state','PLANNING_SOURCE','catalog',cat,'sources',sources,'stock',stocks);
 END IF;
 RAISE EXCEPTION 'HF139_ACTION_DENIED' USING ERRCODE='42501';
END $planread$;

CREATE OR REPLACE FUNCTION hft_phase1.dispatch_v1(a jsonb,p jsonb) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER VOLATILE SET search_path=pg_catalog,pg_temp AS $phase1$
DECLARE
 ctx jsonb; e text:=a->>'legalEntityId'; emp text:=a->>'employeeId'; sub text:=a->>'subject'; person text:=a->>'personId';
 site text:=a->>'siteId'; he text:=p->>'hostEntity'; hs text:=p->>'hostSite'; hw text:=p->>'hostWarehouse';
 action text:=p->>'action'; kind text:=p->>'kind'; code text:=p->>'code'; home text:=p->>'homeEntity'; hsite text:=p->>'homeSite';
 rid uuid; digest text; previous hft_phase1.operation%ROWTYPE; target hft.employee%ROWTYPE;
 before_row jsonb; after_row jsonb; result jsonb; rows jsonb; now_at timestamptz:=clock_timestamp();
 expected bigint; binding text; person_key text; owner_access boolean; shared_access boolean; f text;
 selected_version text; identity_kind_input text; version_state_input text; parent_location text; name_input text;
BEGIN
 IF session_user<>'hft_r1_phase1_np_login' OR current_setting('session_replication_role')<>'origin'
 OR NOT EXISTS(SELECT 1 FROM pg_locks WHERE locktype='advisory' AND pid=pg_backend_pid() AND database=(SELECT oid FROM pg_database WHERE datname=current_database()) AND classid=1212568624::oid AND objid=77::oid AND objsubid=2 AND granted AND mode=CASE WHEN action IN('CONTEXT','LIST','RECONCILE','PLAN_DIRECTORY','PLAN_DETAIL','PLAN_SOURCE') THEN 'ShareLock' ELSE 'ExclusiveLock' END)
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
 IF action IN('CONTEXT','LIST','RECONCILE','PLAN_DIRECTORY','PLAN_DETAIL','PLAN_SOURCE') THEN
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
 IF NOT owner_access AND NOT (shared_access AND action='LIST' AND kind IN('ITEM','SUPPLIER','LOCATION')) THEN RAISE EXCEPTION 'HF132_ACCESS_DENIED' USING ERRCODE='42501'; END IF;
 IF action IN('PLAN_DIRECTORY','PLAN_DETAIL','PLAN_SOURCE') THEN RETURN hft_phase1.plan_read_v1(p,he,hs,hw,sub,emp,person); END IF;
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
    SELECT i.item_code AS code,i.description,i.uom,i.control_type AS tracking,i.active,i.version::text AS version,
     (SELECT coalesce(jsonb_agg(to_jsonb(v) ORDER BY v.version_code),'[]'::jsonb) FROM hft.item_version_catalog v WHERE (v.legal_entity_id,v.item_code)=(i.legal_entity_id,i.item_code)) AS versions
    FROM hft.item i WHERE i.legal_entity_id=he
    AND item_code COLLATE "C">p->>'after' AND (position(lower(p->>'query') IN lower(item_code))>0 OR position(lower(p->>'query') IN lower(coalesce(description,'')))>0)
    ORDER BY item_code COLLATE "C" LIMIT 101) x;
  ELSIF kind='LOCATION' THEN
   SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.code COLLATE "C"),'[]'::jsonb) INTO rows FROM (
    SELECT l.location_id AS code,coalesce(l.display_name,l.location_id) AS "displayName",coalesce(l.parent_location_id,'') AS "parentLocation",l.active,l.version::text AS version,
    NOT EXISTS(SELECT 1 FROM hft.location c WHERE (c.legal_entity_id,c.warehouse_id,c.parent_location_id)=(l.legal_entity_id,l.warehouse_id,l.location_id)) AS leaf
    FROM hft.location l WHERE (l.legal_entity_id,l.warehouse_id)=(he,hw) AND l.location_id COLLATE "C">p->>'after'
    AND (position(lower(p->>'query') IN lower(l.location_id||' '||coalesce(l.display_name,'')))>0)
    ORDER BY l.location_id COLLATE "C" LIMIT 101) x;
  ELSIF kind='WAREHOUSE' THEN
   SELECT coalesce(jsonb_agg(to_jsonb(x)),'[]'::jsonb) INTO rows FROM (
    SELECT w.warehouse_id AS code,w.name AS "displayName",w.active,w.version::text AS version
    FROM hft.warehouse w WHERE (w.legal_entity_id,w.site_id,w.warehouse_id)=(he,hs,hw) AND w.warehouse_id COLLATE "C">p->>'after'
    AND position(lower(p->>'query') IN lower(w.warehouse_id||' '||w.name))>0) x;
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
 IF action NOT IN('CREATE','EDIT','DEACTIVATE','CREATE_SHARED','SHARE_ROLE','REVOKE_SHARED','CREATE_VERSION','ACTIVATE_VERSION','DRONE_CREATE','DRONE_EDIT','BOM_CREATE','BOM_REVISE','BOM_ACTIVATE') OR p->>'requestId' IS NULL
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
 ELSIF kind='PLANNING' AND action IN('DRONE_CREATE','DRONE_EDIT','BOM_CREATE','BOM_REVISE','BOM_ACTIVATE') THEN
  after_row:=hft_phase1.plan_write_v1(p,he,hs,hw,sub,emp,person,rid);
 ELSIF kind='ITEM' AND action IN('CREATE_VERSION','ACTIVATE_VERSION') THEN
  selected_version:=p->>'productVersion';
  IF selected_version IS NULL OR selected_version!~'^[A-Z0-9][A-Z0-9._-]{0,63}$'
  OR NOT EXISTS(SELECT 1 FROM hft.item i WHERE (i.legal_entity_id,i.item_code)=(he,code) AND i.active AND i.version=expected)
  THEN RAISE EXCEPTION 'HF138_ITEM_VERSION_DENIED' USING ERRCODE='23505'; END IF;
  IF action='CREATE_VERSION' THEN
   identity_kind_input:=p->>'identityKind';version_state_input:=p->>'versionState';
   IF identity_kind_input IS NULL OR identity_kind_input NOT IN('STOCK','STOCK_REVISION')
    OR (identity_kind_input='STOCK') IS DISTINCT FROM (selected_version='STOCK')
    OR version_state_input IS NULL OR version_state_input NOT IN('DRAFT','ACTIVE')
   THEN RAISE EXCEPTION 'HF132_INPUT_DENIED'; END IF;
   IF (SELECT count(*) FROM hft.item_version_catalog WHERE legal_entity_id=he AND item_code=code)>=100 THEN RAISE EXCEPTION 'HF138_VERSION_LIMIT'; END IF;
   INSERT INTO hft.item_version_catalog(legal_entity_id,item_code,version_code,state,created_by,identity_kind,phase1_creation_request_id,phase1_state_request_id)
   VALUES(he,code,selected_version,version_state_input,sub,identity_kind_input,rid,rid) RETURNING to_jsonb(item_version_catalog) INTO after_row;
  ELSE
   SELECT to_jsonb(v) INTO before_row FROM hft.item_version_catalog v WHERE (v.legal_entity_id,v.item_code,v.version_code)=(he,code,selected_version) AND v.identity_kind IN('STOCK','STOCK_REVISION') AND v.state='DRAFT';
   IF NOT FOUND THEN RAISE EXCEPTION 'HF138_ITEM_VERSION_DENIED' USING ERRCODE='23505'; END IF;
   UPDATE hft.item_version_catalog SET state='ACTIVE',phase1_state_request_id=rid WHERE (legal_entity_id,item_code,version_code)=(he,code,selected_version) AND state='DRAFT'
   RETURNING to_jsonb(item_version_catalog) INTO after_row;
  END IF;
 ELSIF kind='LOCATION' AND action IN('CREATE','EDIT') THEN
  name_input:=p->>'displayName';
  IF name_input IS NULL OR length(btrim(name_input)) NOT BETWEEN 1 AND 240 OR name_input~'[[:cntrl:]]' THEN RAISE EXCEPTION 'HF132_INPUT_DENIED'; END IF;
  IF action='CREATE' THEN
   parent_location:=nullif(p->>'parentLocation','');
   IF expected<>0 OR p->>'parentLocation' IS NULL OR parent_location=code OR (parent_location IS NOT NULL AND (
    NOT EXISTS(SELECT 1 FROM hft.location WHERE (legal_entity_id,warehouse_id,location_id)=(he,hw,parent_location) AND active)
    OR EXISTS(SELECT 1 FROM hft.stock_account WHERE (legal_entity_id,warehouse_id,location_key)=(he,hw,parent_location))
   )) THEN RAISE EXCEPTION 'HF138_LOCATION_PARENT_DENIED'; END IF;
   INSERT INTO hft.location(legal_entity_id,warehouse_id,location_id,parent_location_id,display_name)
    VALUES(he,hw,code,parent_location,btrim(name_input)) RETURNING to_jsonb(location) INTO after_row;
  ELSE
   SELECT to_jsonb(l) INTO before_row FROM hft.location l WHERE (l.legal_entity_id,l.warehouse_id,l.location_id)=(he,hw,code) AND l.version=expected AND l.active;
   IF NOT FOUND THEN RAISE EXCEPTION 'HF132_REVISION_CONFLICT' USING ERRCODE='23505'; END IF;
   UPDATE hft.location SET display_name=btrim(name_input),version=version+1 WHERE (legal_entity_id,warehouse_id,location_id)=(he,hw,code) AND version=expected
   RETURNING to_jsonb(location) INTO after_row;
  END IF;
 ELSIF kind='WAREHOUSE' AND action='EDIT' THEN
  name_input:=p->>'displayName';
  IF code<>hw OR name_input IS NULL OR length(btrim(name_input)) NOT BETWEEN 1 AND 240 OR name_input~'[[:cntrl:]]' THEN RAISE EXCEPTION 'HF132_INPUT_DENIED'; END IF;
  SELECT to_jsonb(w) INTO before_row FROM hft.warehouse w WHERE (w.legal_entity_id,w.site_id,w.warehouse_id)=(he,hs,hw) AND w.version=expected AND w.active;
  IF NOT FOUND THEN RAISE EXCEPTION 'HF132_REVISION_CONFLICT' USING ERRCODE='23505'; END IF;
  UPDATE hft.warehouse SET name=btrim(name_input),version=version+1 WHERE (legal_entity_id,site_id,warehouse_id)=(he,hs,hw) AND version=expected RETURNING to_jsonb(warehouse) INTO after_row;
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
 SET CONSTRAINTS ALL IMMEDIATE;
 RETURN result;
END $phase1$;

RESET ROLE;

SET LOCAL ROLE hft_engineering;

GRANT SELECT,INSERT ON hft.planning_drone_model,hft.planning_bom_subject,hft.planning_bom_revision,hft.planning_bom_applicability,hft.planning_bom_line,hft.planning_draft_request,hft.planning_drone_label_revision,hft.planning_bom_activation TO hft_r1_phase1_owner;

GRANT SELECT ON hft.planning_current_drone_v1,hft.planning_effective_interval_v1,hft.stock_hold TO hft_r1_phase1_owner;

RESET ROLE;

SET LOCAL ROLE hft_r1_roles_owner;

GRANT SELECT ON hft_app_roles.identity_binding TO hft_r1_phase1_owner;

RESET ROLE;

SET LOCAL ROLE hft_engineering;

GRANT EXECUTE ON FUNCTION hft.planning_draft_write_v1(text,text,text,text,text,text,uuid,text,text,jsonb),hft.planning_requirements_read_v1(text,text,text,text,text,text,uuid) TO hft_r1_phase1_owner;

REVOKE ALL ON FUNCTION hft.planning_requirements_read_v1(text,text,text,text,text,text,uuid) FROM PUBLIC;

RESET ROLE;

SET LOCAL ROLE hft_r1_phase1_owner;

ALTER FUNCTION hft_phase1.plan_write_v1(jsonb,text,text,text,text,text,text,uuid) OWNER TO hft_r1_phase1_owner;

ALTER FUNCTION hft_phase1.plan_read_v1(jsonb,text,text,text,text,text,text) OWNER TO hft_r1_phase1_owner;

REVOKE ALL ON FUNCTION hft_phase1.plan_write_v1(jsonb,text,text,text,text,text,text,uuid),hft_phase1.plan_read_v1(jsonb,text,text,text,text,text,text) FROM PUBLIC;

REVOKE REFERENCES(request_id) ON hft_phase1.operation FROM hft_engineering;

REVOKE USAGE ON SCHEMA hft_phase1 FROM hft_engineering;

RESET ROLE;

REVOKE hft_engineering,hft_r1_phase1_owner,hft_r1_roles_owner FROM hft_r1_retained_masters_np077_owner GRANTED BY CURRENT_USER;

DO $provider_postflight$ BEGIN
 IF current_user<>session_user OR EXISTS(SELECT 1 FROM pg_roles r WHERE r.rolname IN('hft_engineering','hft_r1_phase1_owner','hft_r1_roles_owner','hft_r1_phase1_np_login') AND (pg_has_role(session_user,r.oid,'SET') OR pg_has_role(session_user,r.oid,'USAGE')))
 OR has_schema_privilege('hft_engineering','hft_phase1','USAGE,CREATE') OR EXISTS(SELECT 1 FROM pg_proc f JOIN pg_namespace z ON z.oid=f.pronamespace WHERE z.nspname='hft_phase1' AND has_function_privilege('hft_engineering',f.oid,'EXECUTE'))
 OR EXISTS(SELECT 1 FROM pg_attribute a JOIN pg_class c ON c.oid=a.attrelid JOIN pg_namespace z ON z.oid=c.relnamespace WHERE z.nspname='hft_phase1' AND c.relname='operation' AND a.attname='request_id' AND has_column_privilege('hft_engineering',c.oid,a.attnum,'REFERENCES'))
 OR (SELECT count(*) FROM pg_roles WHERE rolname='hft_r1_phase1_np_login' AND NOT(rolinherit OR rolsuper OR rolcreaterole OR rolcreatedb OR rolreplication OR rolbypassrls))<>1
 OR EXISTS(SELECT 1 FROM pg_class c JOIN pg_namespace z ON z.oid=c.relnamespace WHERE left(z.nspname,3)<>'pg_' AND z.nspname<>'information_schema' AND ((c.relkind IN('r','p','v','m','f') AND (has_table_privilege('hft_r1_phase1_np_login',c.oid,'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER,MAINTAIN') OR has_any_column_privilege('hft_r1_phase1_np_login',c.oid,'SELECT,INSERT,UPDATE,REFERENCES'))) OR (c.relkind='S' AND has_sequence_privilege('hft_r1_phase1_np_login',c.oid,'SELECT,USAGE,UPDATE'))))
 OR (SELECT count(*) FROM (VALUES ('hft_phase1','dispatch_v1','jsonb, jsonb','b29b0c3f118ab988b70f47e5f4ee2e53e5ef409f4dfbab77f5d9c7a51a1e7e73','hft_r1_phase1_owner',true),
('hft_phase1','stock_version_transition_v1','','e149e84e31611b2bc2c38f4db26bcdd6a4c21e460d728fca90e0cbb95e197e2a','hft_r1_phase1_owner',false),
('hft_phase1','stock_version_audit_v1','','e56ab7221615de110004ea7cdb5d3b5950461ab3119eaae5518cbdca36d86d85','hft_r1_phase1_owner',false),
('hft_phase1','plan_write_v1','jsonb, text, text, text, text, text, text, uuid','3129b17cc467b9cbeda67874597d9f593a9066d445264a29be40bd2380466889','hft_r1_phase1_owner',false),
('hft_phase1','plan_read_v1','jsonb, text, text, text, text, text, text','1160f3f83b8c125258890d8d3093751dae4c364fad8e5f09f3f9608cd3922373','hft_r1_phase1_owner',false),
('hft','planning_draft_write_v1','text, text, text, text, text, text, uuid, text, text, jsonb','dff722d9ba473cffb27e82b0b7e378fd5b0254e2b84a5332d9f2c3d8e1336c23','hft_engineering',false),
('hft','planning_requirements_read_v1','text, text, text, text, text, text, uuid','75ecc9d2f383855faa0b69fb7de17a4e348db2266bc2d34cd4cb74c465e2da0d','hft_engineering',false),
('hft_phase1','deny_audit_change_v1','','b1f08032edee397e72ef0ab6e86401464eac150293772b0b4b3206eeb3b41223','hft_r1_phase1_owner',false),
('hft_employee_login','employee_login_context_v1','text, text, text, text, bigint, bigint','60f09abd2701c1dda282ff648a0fe8cd7cf0a58d241a6c02022238bcdebf5d29','hft_r1_employee_login_owner',true)) ex(ns,name,args,sha,own,definer) JOIN pg_namespace z ON z.nspname=ex.ns JOIN pg_proc f ON f.pronamespace=z.oid AND f.proname=ex.name AND oidvectortypes(f.proargtypes)=ex.args WHERE encode(sha256(convert_to(f.prosrc,'UTF8')),'hex')=ex.sha AND pg_get_userbyid(f.proowner)=ex.own AND f.prosecdef=ex.definer AND f.provolatile='v' AND f.proconfig=ARRAY['search_path=pg_catalog, pg_temp'] AND has_function_privilege('hft_r1_phase1_np_login',f.oid,'EXECUTE')=(ex.ns='hft_phase1' AND ex.name='dispatch_v1') AND NOT has_function_privilege('hft_r1_phase1_np_login',f.oid,'EXECUTE WITH GRANT OPTION') AND NOT EXISTS(SELECT 1 FROM aclexplode(coalesce(f.proacl,acldefault('f',f.proowner))) a WHERE a.grantee=0))<>9
 OR (SELECT count(*) FROM (VALUES ('hft.item_version_catalog','hf138_stock_version_transition','hft_phase1','stock_version_transition_v1',31,false),
('hft.item_version_catalog','hf138_stock_version_no_truncate','hft_phase1','stock_version_transition_v1',34,false),
('hft.item_version_catalog','hf138_stock_version_audit','hft_phase1','stock_version_audit_v1',21,true),
('hft.planning_drone_model','immutable_planning_drone_model','hft','deny_fact_mutation',27,false),
('hft.planning_drone_model','no_truncate_planning_drone_model','hft','deny_fact_mutation',34,false),
('hft.planning_bom_subject','immutable_planning_bom_subject','hft','deny_fact_mutation',27,false),
('hft.planning_bom_subject','no_truncate_planning_bom_subject','hft','deny_fact_mutation',34,false),
('hft.planning_bom_revision','immutable_planning_bom_revision','hft','deny_fact_mutation',27,false),
('hft.planning_bom_revision','no_truncate_planning_bom_revision','hft','deny_fact_mutation',34,false),
('hft.planning_bom_applicability','immutable_planning_bom_applicability','hft','deny_fact_mutation',27,false),
('hft.planning_bom_applicability','no_truncate_planning_bom_applicability','hft','deny_fact_mutation',34,false),
('hft.planning_bom_line','immutable_planning_bom_line','hft','deny_fact_mutation',27,false),
('hft.planning_bom_line','no_truncate_planning_bom_line','hft','deny_fact_mutation',34,false),
('hft.planning_draft_request','immutable_planning_draft_request','hft','deny_fact_mutation',27,false),
('hft.planning_draft_request','no_truncate_planning_draft_request','hft','deny_fact_mutation',34,false),
('hft.planning_drone_label_revision','immutable_planning_drone_label_revision','hft','deny_fact_mutation',27,false),
('hft.planning_drone_label_revision','no_truncate_planning_drone_label_revision','hft','deny_fact_mutation',34,false),
('hft.planning_bom_activation','immutable_planning_bom_activation','hft','deny_fact_mutation',27,false),
('hft.planning_bom_activation','no_truncate_planning_bom_activation','hft','deny_fact_mutation',34,false)) ex(relation,name,fn_schema,fn,typ,deferred) JOIN pg_namespace z ON z.nspname=split_part(ex.relation,'.',1) JOIN pg_class c ON c.relnamespace=z.oid AND c.relname=split_part(ex.relation,'.',2) JOIN pg_trigger t ON t.tgrelid=c.oid AND t.tgname=ex.name JOIN pg_proc f ON f.oid=t.tgfoid JOIN pg_namespace pn ON pn.oid=f.pronamespace WHERE NOT t.tgisinternal AND pn.nspname=ex.fn_schema AND f.proname=ex.fn AND t.tgtype=ex.typ AND t.tgenabled='A' AND t.tgdeferrable=ex.deferred AND t.tginitdeferred=ex.deferred AND t.tgqual IS NULL AND t.tgnargs=0)<>19
 OR EXISTS(SELECT 1 FROM pg_trigger t WHERE t.tgrelid='hft.item_version_catalog'::regclass AND t.tgname='immutable_item_version_catalog')
 THEN RAISE EXCEPTION 'HF139_NEON_PROVIDER_POSTFLIGHT_DENIED'; END IF; END $provider_postflight$;

COMMIT;
