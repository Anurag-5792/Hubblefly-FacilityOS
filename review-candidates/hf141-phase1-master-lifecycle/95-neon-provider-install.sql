-- Provider-only owner transitions. Accepted source 70a9964b049ea57ee26d73b291995c2307fc42d4, SQL blob 3fa3f512e7961229ad347358b3b8a38edf60c0cb. No business DML.
BEGIN;

SET LOCAL lock_timeout='5s';

DO $target$
BEGIN
 IF current_database()<>'hft_r1_retained_masters_np077'
 OR (SELECT oid::text FROM pg_database WHERE datname=current_database())<>'16397'
 OR current_setting('server_version_num')<>'180007' OR pg_is_in_recovery()
 OR session_user<>'hft_r1_retained_masters_np077_owner'
 THEN RAISE EXCEPTION 'HF141_TARGET_DENIED'; END IF;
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
END $parent$
 OR (SELECT prosrc FROM pg_proc WHERE oid=to_regprocedure('hft_phase1.stock_version_transition_v1()')) IS DISTINCT FROM $transition_parent$
BEGIN
 IF TG_RELID<>'hft.item_version_catalog'::regclass OR TG_OP IN('DELETE','TRUNCATE') THEN RAISE EXCEPTION 'HF138_VERSION_IMMUTABLE'; END IF;
 IF TG_OP='INSERT' THEN
  IF NEW.identity_kind='LEGACY_ENGINEERING' THEN
   IF EXISTS(SELECT 1 FROM hft.item_version_catalog v WHERE (v.legal_entity_id,v.item_code)=(NEW.legal_entity_id,NEW.item_code) AND v.identity_kind='STOCK')
   THEN RAISE EXCEPTION 'HF138_IDENTITY_KIND_CONFLICT'; END IF;
   RETURN NEW;
  END IF;
  IF current_user<>'hft_r1_phase1_owner' OR NEW.state NOT IN('DRAFT','ACTIVE') OR NEW.phase1_creation_request_id IS DISTINCT FROM NEW.phase1_state_request_id
  OR EXISTS(SELECT 1 FROM hft.item_version_catalog v WHERE (v.legal_entity_id,v.item_code)=(NEW.legal_entity_id,NEW.item_code)
     AND (NEW.identity_kind='STOCK' OR v.identity_kind='STOCK'))
  THEN RAISE EXCEPTION 'HF138_IDENTITY_KIND_CONFLICT'; END IF;
 ELSE
  IF current_user<>'hft_r1_phase1_owner' OR OLD.identity_kind='LEGACY_ENGINEERING'
   OR (to_jsonb(NEW)-ARRAY['state','phase1_state_request_id']) IS DISTINCT FROM (to_jsonb(OLD)-ARRAY['state','phase1_state_request_id'])
   OR OLD.state<>'DRAFT' OR NEW.state<>'ACTIVE'
   OR NEW.phase1_state_request_id IS NOT DISTINCT FROM OLD.phase1_state_request_id
  THEN RAISE EXCEPTION 'HF138_VERSION_IMMUTABLE'; END IF;
 END IF;
 RETURN NEW;
END $transition_parent$
 OR (SELECT prosrc FROM pg_proc WHERE oid=to_regprocedure('hft_phase1.stock_version_audit_v1()')) IS DISTINCT FROM $audit_parent$
DECLARE ev hft_phase1.operation%ROWTYPE; creation hft_phase1.operation%ROWTYPE;
BEGIN
 IF NEW.identity_kind='LEGACY_ENGINEERING' THEN RETURN NULL; END IF;
 SELECT * INTO STRICT ev FROM hft_phase1.operation WHERE request_id=NEW.phase1_state_request_id;
 SELECT * INTO STRICT creation FROM hft_phase1.operation WHERE request_id=NEW.phase1_creation_request_id;
 IF ev.host_entity<>NEW.legal_entity_id OR creation.host_entity<>NEW.legal_entity_id
 OR ev.result->>'kind'<>'ITEM' OR ev.result->>'code'<>NEW.item_code OR ev.result->'after' IS DISTINCT FROM to_jsonb(NEW)
 OR ev.result->>'action' IS DISTINCT FROM (CASE WHEN TG_OP='INSERT' THEN 'CREATE_VERSION' ELSE 'ACTIVATE_VERSION' END)
 OR creation.result->>'action'<>'CREATE_VERSION' OR creation.result->>'code'<>NEW.item_code
 OR creation.result->'after'->>'version_code'<>NEW.version_code OR creation.actor_subject<>NEW.created_by
 OR (TG_OP='UPDATE' AND ev.result->'before' IS DISTINCT FROM to_jsonb(OLD))
 THEN RAISE EXCEPTION 'HF138_VERSION_AUDIT_DENIED'; END IF;
 RETURN NULL;
END $audit_parent$
 OR to_regclass('hft.planning_bom_activation') IS NULL
 OR to_regprocedure('hft_phase1.create_warehouse_v1(jsonb,jsonb,uuid)') IS NOT NULL
 THEN RAISE EXCEPTION 'HF141_PREREQUISITES_DENIED'; END IF;
END $preflight$;

DO $provider_preflight$ BEGIN IF current_user<>session_user OR (SELECT count(*) FROM pg_auth_members m JOIN pg_roles r ON r.oid=m.roleid JOIN pg_roles g ON g.oid=m.grantor JOIN pg_roles u ON u.oid=m.member WHERE r.rolname IN('hft_engineering','hft_r1_phase1_owner','hft_r1_roles_owner') AND u.rolname=session_user AND g.rolname='cloud_admin' AND g.rolsuper AND m.admin_option AND NOT m.inherit_option AND NOT m.set_option)<>3 OR EXISTS(SELECT 1 FROM pg_roles r WHERE r.rolname IN('hft_engineering','hft_r1_phase1_owner','hft_r1_roles_owner') AND (r.rolcanlogin OR r.rolinherit OR r.rolsuper OR r.rolcreaterole OR r.rolcreatedb OR r.rolreplication OR r.rolbypassrls OR pg_has_role(session_user,r.oid,'SET') OR pg_has_role(session_user,r.oid,'USAGE'))) THEN RAISE EXCEPTION 'HF141_NEON_PROVIDER_PREFLIGHT_DENIED'; END IF; END $provider_preflight$;

GRANT hft_engineering,hft_r1_phase1_owner,hft_r1_roles_owner TO hft_r1_retained_masters_np077_owner WITH ADMIN FALSE, INHERIT FALSE, SET TRUE GRANTED BY CURRENT_USER;

SET LOCAL ROLE hft_r1_phase1_owner;

ALTER TABLE hft_phase1.host_assignment DROP CONSTRAINT host_assignment_ordinary_role_check;

ALTER TABLE hft_phase1.host_assignment ADD CONSTRAINT host_assignment_ordinary_role_check CHECK(ordinary_role IN('STORES_OPERATOR','STORES_IN_CHARGE','VIEWER','PROCUREMENT','QC_INSPECTOR','INVENTORY_AUDITOR','PLANNING_VIEWER'));

CREATE FUNCTION hft_phase1.role_event_canonical_v1(v jsonb) RETURNS text
 LANGUAGE plpgsql VOLATILE SET search_path=pg_catalog,pg_temp AS $canon$
DECLARE out_text text;
BEGIN
 IF jsonb_typeof(v)='object' THEN
  SELECT '{'||coalesce(string_agg(to_jsonb(j.key)::text||':'||hft_phase1.role_event_canonical_v1(j.value),',' ORDER BY j.key COLLATE "C"),'')||'}' INTO out_text FROM jsonb_each(v) j;
 ELSIF jsonb_typeof(v)='array' THEN
  SELECT '['||coalesce(string_agg(hft_phase1.role_event_canonical_v1(j.value),',' ORDER BY j.ordinality),'')||']' INTO out_text FROM jsonb_array_elements(v) WITH ORDINALITY j(value,ordinality);
 ELSE out_text:=v::text;
 END IF;
 RETURN out_text;
END $canon$;

CREATE FUNCTION hft_phase1.create_warehouse_v1(a jsonb,p jsonb,req uuid) RETURNS jsonb LANGUAGE plpgsql VOLATILE SET search_path=pg_catalog,pg_temp AS $warehouse$
DECLARE e text:=p->>'hostEntity';s text:=p->>'hostSite';w text:=p->>'code';emp text:=a->>'employeeId';sub text:=a->>'subject';
 nm text:=p->>'displayName';at text;target_scope jsonb;old_assignment jsonb;new_assignment jsonb;event jsonb;change jsonb;created jsonb;
BEGIN
 IF current_user<>'hft_r1_phase1_owner' OR current_setting('transaction_isolation')<>'serializable' OR current_setting('transaction_read_only')<>'off'
 OR p->>'expectedVersion'<>'0' OR p->>'grantCreatorOwner' IS DISTINCT FROM 'YES' OR e IS DISTINCT FROM a->>'legalEntityId' OR s IS DISTINCT FROM a->>'siteId'
 OR w IS NULL OR nm IS NULL OR length(btrim(nm)) NOT BETWEEN 1 AND 240 OR nm~'[[:cntrl:]]'
 THEN RAISE EXCEPTION 'HF141_WAREHOUSE_INPUT_DENIED'; END IF;
 IF EXISTS(SELECT 1 FROM hft.warehouse WHERE legal_entity_id=e AND warehouse_id=w) THEN RAISE EXCEPTION 'HF132_REVISION_CONFLICT' USING ERRCODE='23505'; END IF;
 IF NOT EXISTS(SELECT 1 FROM hft.employee WHERE (legal_entity_id,site_id,employee_id)=(e,s,emp) AND active AND version=(a->>'employeeVersion')::bigint)
 OR NOT EXISTS(SELECT 1 FROM hft_app_roles.assignment x CROSS JOIN LATERAL jsonb_array_elements(x.snapshot->'periods') per
 WHERE (x.legal_entity_id,x.site_id,x.warehouse_id,x.employee_id)=(e,s,p->>'hostWarehouse',emp)
 AND per->'roles' @> '["OWNER_ADMIN"]'::jsonb AND (per->>'from')::timestamptz<=clock_timestamp() AND (per->>'to' IS NULL OR (per->>'to')::timestamptz>clock_timestamp()))
 THEN RAISE EXCEPTION 'HF132_ACCESS_DENIED' USING ERRCODE='42501'; END IF;
 INSERT INTO hft.warehouse(legal_entity_id,warehouse_id,site_id,name) VALUES(e,w,s,btrim(nm)) RETURNING to_jsonb(warehouse) INTO created;
 INSERT INTO hft_app_roles.scope_lock(legal_entity_id,site_id,warehouse_id) VALUES(e,s,w);
 at:=to_char(clock_timestamp() AT TIME ZONE 'UTC','YYYY-MM-DD"T"HH24:MI:SS.MS"Z"');
 target_scope:=jsonb_build_object('legalEntityId',e,'siteId',s,'warehouseId',w);
 old_assignment:=jsonb_build_object('employeeId',emp,'scope',target_scope,'revision',0,'revokedFrom',NULL,'periods','[]'::jsonb);
 new_assignment:=jsonb_build_object('employeeId',emp,'scope',target_scope,'revision',1,'revokedFrom',NULL,'periods',jsonb_build_array(jsonb_build_object('from',at,'to',NULL,'roles',jsonb_build_array('OWNER_ADMIN'),'modulePermissions','[]'::jsonb,'administrationDelegated',false)));
 change:=jsonb_build_object('requestId',req::text,'action','ASSIGN','employeeId',emp,'employeeVersion',(a->>'employeeVersion')::bigint,'scope',target_scope,'roles',jsonb_build_array('OWNER_ADMIN'),'modulePermissions','[]'::jsonb,'delegateAdministration',false,'expectedRevision',0,'effectiveFrom',at,'effectiveTo',NULL,'reason','Initial owner for newly created warehouse');
 event:=jsonb_build_object('requestId',req::text,'action','ASSIGN','actorSubject',sub,'actorSessionId',a->>'sessionId','actorEmployeeId',emp,'actorPersonId',a->>'personId','recordedAt',at,'reason','Initial owner for newly created warehouse','command',change,'before',old_assignment,'after',new_assignment);
 INSERT INTO hft_app_roles.assignment(legal_entity_id,site_id,warehouse_id,employee_id,revision,snapshot) VALUES(e,s,w,emp,1,new_assignment);
 INSERT INTO hft_app_roles.assignment_event(request_id,legal_entity_id,site_id,warehouse_id,employee_id,revision,event,event_sha256)
 VALUES(req,e,s,w,emp,1,event,encode(sha256(convert_to(hft_phase1.role_event_canonical_v1(event),'UTF8')),'hex'));
 RETURN created||jsonb_build_object('initialOwner',new_assignment,'roleEvent',event);
END $warehouse$;

CREATE FUNCTION hft_phase1.assert_version_retirable_v1(e text,c text,v text) RETURNS void LANGUAGE plpgsql VOLATILE SET search_path=pg_catalog,pg_temp AS $retirable$
BEGIN
 IF EXISTS(SELECT 1 FROM hft.stock_account sa WHERE (sa.legal_entity_id,sa.item_code,sa.product_version_code)=(e,c,v) AND (sa.qty_micro<>0 OR sa.reserved_micro<>0))
 OR EXISTS(SELECT 1 FROM hft.employee_custody ec WHERE (ec.legal_entity_id,ec.item_code,ec.product_version_code)=(e,c,v) AND ec.issued_micro>ec.returned_micro)
 OR EXISTS(SELECT 1 FROM hft.serial_registry sr WHERE (sr.legal_entity_id,sr.item_code,sr.product_version_code)=(e,c,v))
 OR EXISTS(SELECT 1 FROM hft.supplier_invoice_line il WHERE (il.legal_entity_id,il.item_code)=(e,c) AND il.received_micro<il.authorized_micro)
 OR EXISTS(SELECT 1 FROM hft.planning_effective_interval_v1 f JOIN hft.planning_bom_line l USING(legal_entity_id,site_id,warehouse_id,revision_id) WHERE (l.legal_entity_id,l.item_code,l.version_code)=(e,c,v))
 OR EXISTS(SELECT 1 FROM hft.planning_effective_interval_v1 f JOIN hft.planning_bom_revision r USING(legal_entity_id,site_id,warehouse_id,revision_id) JOIN hft.planning_bom_subject b USING(legal_entity_id,site_id,warehouse_id,bom_id) WHERE (b.legal_entity_id,b.item_code,b.version_code)=(e,c,v))
 THEN RAISE EXCEPTION 'HF141_VERSION_DEPENDENCY_DENIED'; END IF;
END $retirable$;

CREATE FUNCTION hft_phase1.assert_location_parent_v1(e text,w text,c text,parent text) RETURNS void LANGUAGE plpgsql VOLATILE SET search_path=pg_catalog,pg_temp AS $parentcheck$
BEGIN
 IF parent IS NULL THEN RETURN; END IF;
 IF parent=c OR NOT EXISTS(SELECT 1 FROM hft.location l WHERE (l.legal_entity_id,l.warehouse_id,l.location_id)=(e,w,parent) AND l.active)
 OR EXISTS(SELECT 1 FROM hft.stock_account sa WHERE (sa.legal_entity_id,sa.warehouse_id,sa.location_key)=(e,w,parent))
 OR EXISTS(WITH RECURSIVE ancestors(id,up,active,path,cycle) AS (
  SELECT l.location_id,l.parent_location_id,l.active,ARRAY[l.location_id],false FROM hft.location l WHERE (l.legal_entity_id,l.warehouse_id,l.location_id)=(e,w,parent)
  UNION ALL SELECT l.location_id,l.parent_location_id,l.active,a.path||l.location_id,l.location_id=ANY(a.path)
  FROM ancestors a JOIN hft.location l ON (l.legal_entity_id,l.warehouse_id,l.location_id)=(e,w,a.up) WHERE NOT a.cycle AND cardinality(a.path)<128
 ) SELECT 1 FROM ancestors a WHERE a.id=c OR NOT a.active OR a.cycle OR cardinality(a.path)>=128 AND a.up IS NOT NULL)
 THEN RAISE EXCEPTION 'HF141_LOCATION_PARENT_DENIED'; END IF;
END $parentcheck$;

CREATE FUNCTION hft_phase1.assert_location_unused_v1(e text,w text,c text) RETURNS void LANGUAGE plpgsql VOLATILE SET search_path=pg_catalog,pg_temp AS $unused$
BEGIN
 IF EXISTS(WITH RECURSIVE descendants(id) AS (
  SELECT c UNION SELECT l.location_id FROM descendants d JOIN hft.location l ON (l.legal_entity_id,l.warehouse_id,l.parent_location_id)=(e,w,d.id)
 ) SELECT 1 FROM descendants d JOIN hft.stock_account sa ON (sa.legal_entity_id,sa.warehouse_id,sa.location_key)=(e,w,d.id))
 THEN RAISE EXCEPTION 'HF141_LOCATION_HISTORY_DENIED'; END IF;
END $unused$;

CREATE OR REPLACE FUNCTION hft_phase1.stock_version_transition_v1() RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $transition$
BEGIN
 IF TG_RELID<>'hft.item_version_catalog'::regclass OR TG_OP IN('DELETE','TRUNCATE') THEN RAISE EXCEPTION 'HF138_VERSION_IMMUTABLE'; END IF;
 IF TG_OP='INSERT' THEN
  IF NEW.identity_kind='LEGACY_ENGINEERING' THEN
   IF EXISTS(SELECT 1 FROM hft.item_version_catalog v WHERE (v.legal_entity_id,v.item_code)=(NEW.legal_entity_id,NEW.item_code) AND v.identity_kind='STOCK')
   THEN RAISE EXCEPTION 'HF138_IDENTITY_KIND_CONFLICT'; END IF;
   RETURN NEW;
  END IF;
  IF current_user<>'hft_r1_phase1_owner' OR NEW.state NOT IN('DRAFT','ACTIVE') OR NEW.phase1_creation_request_id IS DISTINCT FROM NEW.phase1_state_request_id
  OR EXISTS(SELECT 1 FROM hft.item_version_catalog v WHERE (v.legal_entity_id,v.item_code)=(NEW.legal_entity_id,NEW.item_code)
     AND (NEW.identity_kind='STOCK' OR v.identity_kind='STOCK'))
  THEN RAISE EXCEPTION 'HF138_IDENTITY_KIND_CONFLICT'; END IF;
 ELSE
  IF current_user<>'hft_r1_phase1_owner' OR OLD.identity_kind='LEGACY_ENGINEERING'
   OR (to_jsonb(NEW)-ARRAY['state','phase1_state_request_id']) IS DISTINCT FROM (to_jsonb(OLD)-ARRAY['state','phase1_state_request_id'])
   OR NOT ((OLD.state='DRAFT' AND NEW.state='ACTIVE') OR (OLD.state='ACTIVE' AND NEW.state='RETIRED'))
   OR NEW.phase1_state_request_id IS NOT DISTINCT FROM OLD.phase1_state_request_id
  THEN RAISE EXCEPTION 'HF138_VERSION_IMMUTABLE'; END IF;
  IF NEW.state='RETIRED' THEN PERFORM hft_phase1.assert_version_retirable_v1(NEW.legal_entity_id,NEW.item_code,NEW.version_code); END IF;
 END IF;
 RETURN NEW;
END $transition$;

CREATE OR REPLACE FUNCTION hft_phase1.stock_version_audit_v1() RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $audit$
DECLARE ev hft_phase1.operation%ROWTYPE; creation hft_phase1.operation%ROWTYPE;
BEGIN
 IF NEW.identity_kind='LEGACY_ENGINEERING' THEN RETURN NULL; END IF;
 SELECT * INTO STRICT ev FROM hft_phase1.operation WHERE request_id=NEW.phase1_state_request_id;
 SELECT * INTO STRICT creation FROM hft_phase1.operation WHERE request_id=NEW.phase1_creation_request_id;
 IF ev.host_entity<>NEW.legal_entity_id OR creation.host_entity<>NEW.legal_entity_id
 OR ev.result->>'kind'<>'ITEM' OR ev.result->>'code'<>NEW.item_code OR ev.result->'after' IS DISTINCT FROM to_jsonb(NEW)
 OR ev.result->>'action' IS DISTINCT FROM (CASE WHEN TG_OP='INSERT' THEN 'CREATE_VERSION' WHEN NEW.state='RETIRED' THEN 'RETIRE_VERSION' ELSE 'ACTIVATE_VERSION' END)
 OR creation.result->>'action'<>'CREATE_VERSION' OR creation.result->>'code'<>NEW.item_code
 OR creation.result->'after'->>'version_code'<>NEW.version_code OR creation.actor_subject<>NEW.created_by
 OR (TG_OP='UPDATE' AND ev.result->'before' IS DISTINCT FROM to_jsonb(OLD))
 THEN RAISE EXCEPTION 'HF138_VERSION_AUDIT_DENIED'; END IF;
 RETURN NULL;
END $audit$;

CREATE OR REPLACE FUNCTION hft_phase1.dispatch_v1(a jsonb,p jsonb) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER VOLATILE SET search_path=pg_catalog,pg_temp AS $phase1$
DECLARE
 ctx jsonb; e text:=a->>'legalEntityId'; emp text:=a->>'employeeId'; sub text:=a->>'subject'; person text:=a->>'personId';
 site text:=a->>'siteId'; he text:=p->>'hostEntity'; hs text:=p->>'hostSite'; hw text:=p->>'hostWarehouse';
 action text:=p->>'action'; kind text:=p->>'kind'; code text:=p->>'code'; home text:=p->>'homeEntity'; hsite text:=p->>'homeSite';
 rid uuid; digest text; previous hft_phase1.operation%ROWTYPE; target hft.employee%ROWTYPE;
 before_row jsonb; after_row jsonb; result jsonb; rows jsonb; now_at timestamptz:=clock_timestamp();
 expected bigint; binding text; person_key text; owner_access boolean; shared_access boolean; planning_access boolean; f text;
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
 planning_access:= (e=he AND site=hs AND EXISTS(
  SELECT 1 FROM jsonb_array_elements(ctx->'assignments') ass CROSS JOIN LATERAL jsonb_array_elements(ass->'periods') period
  WHERE (ass->'scope'->>'legalEntityId',ass->'scope'->>'siteId',ass->'scope'->>'warehouseId')=(he,hs,hw)
  AND (period->>'from')::timestamptz<=now_at AND (period->>'to' IS NULL OR (period->>'to')::timestamptz>now_at)
  AND period->'roles' @> '["PLANNING_VIEWER"]'::jsonb))
 OR EXISTS(SELECT 1 FROM hft_phase1.host_assignment sh WHERE (sh.home_entity,sh.employee_id,sh.host_entity,sh.host_site,sh.host_warehouse)=(e,emp,he,hs,hw) AND sh.active AND sh.ordinary_role='PLANNING_VIEWER');
 IF NOT owner_access AND NOT (shared_access AND action='LIST' AND kind IN('ITEM','SUPPLIER','LOCATION')) AND NOT (planning_access AND action IN('PLAN_DIRECTORY','PLAN_DETAIL','PLAN_SOURCE')) THEN RAISE EXCEPTION 'HF132_ACCESS_DENIED' USING ERRCODE='42501'; END IF;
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
 IF action NOT IN('CREATE','EDIT','DEACTIVATE','CREATE_SHARED','SHARE_ROLE','REVOKE_SHARED','CREATE_VERSION','ACTIVATE_VERSION','RETIRE_VERSION','LOCATION_MOVE','LOCATION_DEACTIVATE','LOCATION_REACTIVATE','DRONE_CREATE','DRONE_EDIT','BOM_CREATE','BOM_REVISE','BOM_ACTIVATE') OR p->>'requestId' IS NULL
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
    IF home IS NULL OR hsite IS NULL OR home=he OR p->>'ordinaryRole' IS NULL OR p->>'ordinaryRole' NOT IN('STORES_OPERATOR','STORES_IN_CHARGE','VIEWER','PROCUREMENT','QC_INSPECTOR','INVENTORY_AUDITOR','PLANNING_VIEWER') THEN RAISE EXCEPTION 'HF132_SHARED_ROLE_DENIED' USING ERRCODE='42501'; END IF;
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
    IF p->>'ordinaryRole' IS NULL OR p->>'ordinaryRole' NOT IN('STORES_OPERATOR','STORES_IN_CHARGE','VIEWER','PROCUREMENT','QC_INSPECTOR','INVENTORY_AUDITOR','PLANNING_VIEWER') OR NOT EXISTS(SELECT 1 FROM hft.employee ee WHERE ee.legal_entity_id=home AND ee.employee_id=code AND ee.active) THEN RAISE EXCEPTION 'HF132_SHARED_ROLE_DENIED' USING ERRCODE='42501'; END IF;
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
 ELSIF kind='ITEM' AND action IN('CREATE_VERSION','ACTIVATE_VERSION','RETIRE_VERSION') THEN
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
   SELECT to_jsonb(v) INTO before_row FROM hft.item_version_catalog v WHERE (v.legal_entity_id,v.item_code,v.version_code)=(he,code,selected_version) AND v.identity_kind IN('STOCK','STOCK_REVISION') AND v.state=(CASE WHEN action='RETIRE_VERSION' THEN 'ACTIVE' ELSE 'DRAFT' END);
   IF NOT FOUND THEN RAISE EXCEPTION 'HF138_ITEM_VERSION_DENIED' USING ERRCODE='23505'; END IF;
   UPDATE hft.item_version_catalog SET state=CASE WHEN action='RETIRE_VERSION' THEN 'RETIRED' ELSE 'ACTIVE' END,phase1_state_request_id=rid WHERE (legal_entity_id,item_code,version_code)=(he,code,selected_version) AND state=(CASE WHEN action='RETIRE_VERSION' THEN 'ACTIVE' ELSE 'DRAFT' END)
   RETURNING to_jsonb(item_version_catalog) INTO after_row;
  END IF;
 ELSIF kind='LOCATION' AND action IN('LOCATION_MOVE','LOCATION_DEACTIVATE','LOCATION_REACTIVATE') THEN
  SELECT to_jsonb(l) INTO before_row FROM hft.location l WHERE (l.legal_entity_id,l.warehouse_id,l.location_id)=(he,hw,code) AND l.version=expected;
  IF NOT FOUND OR (action='LOCATION_REACTIVATE') IS DISTINCT FROM (before_row->>'active'='false') THEN RAISE EXCEPTION 'HF132_REVISION_CONFLICT' USING ERRCODE='23505'; END IF;
  IF action='LOCATION_MOVE' THEN
   IF p->>'parentLocation' IS NULL THEN RAISE EXCEPTION 'HF132_INPUT_DENIED'; END IF;
   parent_location:=nullif(p->>'parentLocation','');
   IF parent_location IS NOT DISTINCT FROM before_row->>'parent_location_id' THEN RAISE EXCEPTION 'HF141_LOCATION_PARENT_DENIED'; END IF;
   PERFORM hft_phase1.assert_location_unused_v1(he,hw,code);
   PERFORM hft_phase1.assert_location_parent_v1(he,hw,code,parent_location);
   UPDATE hft.location SET parent_location_id=parent_location,version=version+1 WHERE (legal_entity_id,warehouse_id,location_id)=(he,hw,code) AND version=expected RETURNING to_jsonb(location) INTO after_row;
  ELSIF action='LOCATION_DEACTIVATE' THEN
   PERFORM hft_phase1.assert_location_unused_v1(he,hw,code);
   IF EXISTS(SELECT 1 FROM hft.location l WHERE (l.legal_entity_id,l.warehouse_id,l.parent_location_id)=(he,hw,code) AND l.active) THEN RAISE EXCEPTION 'HF141_LOCATION_CHILDREN_DENIED'; END IF;
   UPDATE hft.location SET active=false,version=version+1 WHERE (legal_entity_id,warehouse_id,location_id)=(he,hw,code) AND version=expected RETURNING to_jsonb(location) INTO after_row;
  ELSE
   PERFORM hft_phase1.assert_location_parent_v1(he,hw,code,before_row->>'parent_location_id');
   UPDATE hft.location SET active=true,version=version+1 WHERE (legal_entity_id,warehouse_id,location_id)=(he,hw,code) AND version=expected RETURNING to_jsonb(location) INTO after_row;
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
   PERFORM hft_phase1.assert_location_parent_v1(he,hw,code,parent_location);
   INSERT INTO hft.location(legal_entity_id,warehouse_id,location_id,parent_location_id,display_name)
    VALUES(he,hw,code,parent_location,btrim(name_input)) RETURNING to_jsonb(location) INTO after_row;
  ELSE
   SELECT to_jsonb(l) INTO before_row FROM hft.location l WHERE (l.legal_entity_id,l.warehouse_id,l.location_id)=(he,hw,code) AND l.version=expected AND l.active;
   IF NOT FOUND THEN RAISE EXCEPTION 'HF132_REVISION_CONFLICT' USING ERRCODE='23505'; END IF;
   UPDATE hft.location SET display_name=btrim(name_input),version=version+1 WHERE (legal_entity_id,warehouse_id,location_id)=(he,hw,code) AND version=expected
   RETURNING to_jsonb(location) INTO after_row;
  END IF;
 ELSIF kind='WAREHOUSE' AND action='CREATE' THEN
  after_row:=hft_phase1.create_warehouse_v1(a,p,rid);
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

GRANT SELECT ON hft.serial_registry,hft.supplier_invoice_line TO hft_r1_phase1_owner;

GRANT INSERT(legal_entity_id,warehouse_id,site_id,name) ON hft.warehouse TO hft_r1_phase1_owner;

RESET ROLE;

SET LOCAL ROLE hft_r1_roles_owner;

GRANT INSERT(legal_entity_id,site_id,warehouse_id) ON hft_app_roles.scope_lock TO hft_r1_phase1_owner;

GRANT INSERT(legal_entity_id,site_id,warehouse_id,employee_id,revision,snapshot) ON hft_app_roles.assignment TO hft_r1_phase1_owner;

GRANT INSERT(request_id,legal_entity_id,site_id,warehouse_id,employee_id,revision,event,event_sha256) ON hft_app_roles.assignment_event TO hft_r1_phase1_owner;

-- Existing deferred role snapshot reconstruction requires these exact read columns.
GRANT SELECT(legal_entity_id,site_id,warehouse_id,employee_id,revision,event) ON hft_app_roles.assignment_event TO hft_r1_phase1_owner;

RESET ROLE;

SET LOCAL ROLE hft_engineering;

GRANT UPDATE(parent_location_id,active) ON hft.location TO hft_r1_phase1_owner;

RESET ROLE;

SET LOCAL ROLE hft_r1_phase1_owner;

ALTER FUNCTION hft_phase1.role_event_canonical_v1(jsonb) OWNER TO hft_r1_phase1_owner;

REVOKE ALL ON FUNCTION hft_phase1.role_event_canonical_v1(jsonb) FROM PUBLIC;

ALTER FUNCTION hft_phase1.create_warehouse_v1(jsonb,jsonb,uuid) OWNER TO hft_r1_phase1_owner;

REVOKE ALL ON FUNCTION hft_phase1.create_warehouse_v1(jsonb,jsonb,uuid) FROM PUBLIC;

ALTER FUNCTION hft_phase1.assert_version_retirable_v1(text,text,text) OWNER TO hft_r1_phase1_owner;

REVOKE ALL ON FUNCTION hft_phase1.assert_version_retirable_v1(text,text,text) FROM PUBLIC;

ALTER FUNCTION hft_phase1.assert_location_parent_v1(text,text,text,text) OWNER TO hft_r1_phase1_owner;

REVOKE ALL ON FUNCTION hft_phase1.assert_location_parent_v1(text,text,text,text) FROM PUBLIC;

ALTER FUNCTION hft_phase1.assert_location_unused_v1(text,text,text) OWNER TO hft_r1_phase1_owner;

REVOKE ALL ON FUNCTION hft_phase1.assert_location_unused_v1(text,text,text) FROM PUBLIC;

RESET ROLE;

REVOKE hft_engineering,hft_r1_phase1_owner,hft_r1_roles_owner FROM hft_r1_retained_masters_np077_owner GRANTED BY CURRENT_USER;

DO $provider_postflight$ BEGIN IF current_user<>session_user OR EXISTS(SELECT 1 FROM pg_roles r WHERE r.rolname IN('hft_engineering','hft_r1_phase1_owner','hft_r1_roles_owner') AND (pg_has_role(session_user,r.oid,'SET') OR pg_has_role(session_user,r.oid,'USAGE')))
 OR EXISTS(SELECT 1 FROM pg_roles r WHERE r.rolname IN('hft_r1_phase1_np_login','hft_r1_phase1_inventory_np_login') AND (r.rolinherit OR r.rolsuper OR r.rolcreaterole OR r.rolcreatedb OR r.rolreplication OR r.rolbypassrls))
 OR EXISTS(SELECT 1 FROM pg_class c JOIN pg_namespace z ON z.oid=c.relnamespace CROSS JOIN (VALUES ('hft_r1_phase1_np_login'),('hft_r1_phase1_inventory_np_login')) s(role_name) WHERE left(z.nspname,3)<>'pg_' AND z.nspname<>'information_schema' AND ((c.relkind IN('r','p','v','m','f') AND (has_table_privilege(s.role_name::name,c.oid,'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER,MAINTAIN') OR has_any_column_privilege(s.role_name::name,c.oid,'SELECT,INSERT,UPDATE,REFERENCES'))) OR (c.relkind='S' AND has_sequence_privilege(s.role_name::name,c.oid,'SELECT,USAGE,UPDATE'))))
 OR (SELECT count(*) FROM (VALUES ('hft_phase1','dispatch_v1','jsonb, jsonb','5b6522ad72c329ebf1300367c13291ed0d36d29f9a761291f5b0555f334d7d51','hft_r1_phase1_owner',true,true),
('hft_phase1','stock_version_transition_v1','','4e4c40a9767e49b6c36f42df450532048c607f689b8034e0760c74b307eb405f','hft_r1_phase1_owner',false,true),
('hft_phase1','stock_version_audit_v1','','ac43b211f4806ccf2b1e97b6beb8f18651552df91fc5178b691aa9fcb335da23','hft_r1_phase1_owner',false,true),
('hft_phase1','plan_write_v1','jsonb, text, text, text, text, text, text, uuid','3129b17cc467b9cbeda67874597d9f593a9066d445264a29be40bd2380466889','hft_r1_phase1_owner',false,true),
('hft_phase1','plan_read_v1','jsonb, text, text, text, text, text, text','1160f3f83b8c125258890d8d3093751dae4c364fad8e5f09f3f9608cd3922373','hft_r1_phase1_owner',false,true),
('hft','planning_draft_write_v1','text, text, text, text, text, text, uuid, text, text, jsonb','dff722d9ba473cffb27e82b0b7e378fd5b0254e2b84a5332d9f2c3d8e1336c23','hft_engineering',false,true),
('hft','planning_requirements_read_v1','text, text, text, text, text, text, uuid','75ecc9d2f383855faa0b69fb7de17a4e348db2266bc2d34cd4cb74c465e2da0d','hft_engineering',false,true),
('hft_phase1','role_event_canonical_v1','jsonb','e8a5dca6aa0d53428acf00bf1cc4f256793b06f52037eda61b3469dbb370141a','hft_r1_phase1_owner',false,true),
('hft_phase1','create_warehouse_v1','jsonb, jsonb, uuid','bde35c8874a849821eac8a3b5dee564454c7b20dd95d1350f7a162fae6a4f01a','hft_r1_phase1_owner',false,true),
('hft_phase1','assert_version_retirable_v1','text, text, text','fc673531007ba74e8da5296b30a5ca03a8488b65537114db183951a3ddd8017b','hft_r1_phase1_owner',false,true),
('hft_phase1','assert_location_parent_v1','text, text, text, text','242bd00af66a3668432af309febff34d5fcf42fc9f980c4b648b460e8bfba8af','hft_r1_phase1_owner',false,true),
('hft_phase1','assert_location_unused_v1','text, text, text','65b2c1a1ac4921b56fd4f835430d8d18c712c6a125731d11dd6797058f6bb93f','hft_r1_phase1_owner',false,true),
('hft_phase1','deny_audit_change_v1','','b1f08032edee397e72ef0ab6e86401464eac150293772b0b4b3206eeb3b41223','hft_r1_phase1_owner',false,true),
('hft_employee_login','employee_login_context_v1','text, text, text, text, bigint, bigint','60f09abd2701c1dda282ff648a0fe8cd7cf0a58d241a6c02022238bcdebf5d29','hft_r1_employee_login_owner',true,true),
('hft_phase1_inventory','dispatch_v1','jsonb, jsonb','d42a27e38fda76847e0147efb9bc9d9d2213ee43a71c3499d96927b750f49cfe','hft_r1_phase1_inventory_owner',true,true),
('hft_phase1_inventory','assert_seal_v1','uuid','06dc7f46d96e096756294a667b8eac4ef207806be083d211bcbd5281d8c2da87','hft_r1_phase1_inventory_owner',false,true),
('hft_phase1_inventory','assert_account_version_v1','','3a21dce5e1bb9eebe272531e8a046443f268f397b289814b549dbb715fd0966a','hft_r1_phase1_inventory_owner',false,true),
('hft_phase1_inventory','assert_leaf_v1','text, text, text','e7cf38d128d298a29b6365be65a57d8e6fc0608975322a9bc819e46058beb117','hft_r1_phase1_inventory_owner',false,true),
('hft_phase1_inventory','freeze_opening_source_v1','','04538e48d5cceacb10868bdb709b2b224eb31a026689713dd081387ddbbd7bc8','hft_r1_phase1_inventory_owner',false,true),
('hft_phase1_inventory','assert_invoice_source_v1','uuid','9ce5cdc0a4a987ecccf10b120dcf0998cef855d4c493fc21a448876bab8cd14f','hft_r1_phase1_inventory_owner',false,true),
('hft_phase1_inventory','assert_receipt_source_v1','uuid, integer','8c65bd33c06b378d58330eb93acfc82fd6ff1ac66d0d8a7d554e518caa1432a0','hft_r1_phase1_inventory_owner',false,true),
('hft_phase1_inventory','freeze_receiving_v1','','c41302c388b241f5846fcc13f1427daad04bf34ff8b904e8e310a66fa7cd3c40','hft_r1_phase1_inventory_owner',false,true),
('hft_phase1_inventory','assert_custody_source_v1','uuid','37562f551328660e7425452553d8175034d8c46d016997eb1f2317a80399aa4f','hft_r1_phase1_inventory_owner',false,true),
('hft_phase1_inventory','freeze_custody_v1','','bfef7d29e9f2a06e8530150740ce903f34a7c4fafe29b765e32f80d0c19d5dab','hft_r1_phase1_inventory_owner',false,true),
('hft_phase1_inventory','require_custody_reconstruction_v1','','ca1ed5eb97459fdd25288ca42147d7b89a2fa1869fa20294d1422f7440cbbc23','hft_r1_phase1_inventory_owner',false,true),
('hft_phase1_inventory','assert_serial_state_v1','text, text, text','382b380be85aca2f7f9c1ea9db0383a65c7942cb70aaa7c1a1a99c60bc0e9133','hft_r1_phase1_inventory_owner',false,true),
('hft_phase1_inventory','serial_state_gate_v1','','323a00e30edbdcb7ea8b5dd5f149f723cea8d5438eb568a8f55035933e4b7628','hft_r1_phase1_inventory_owner',false,true),
('hft_phase1_inventory','freeze_serial_identity_v1','','57d1eb2fe6e37033e2761e6605a08a3d3496ca54217243154bbbff40ccf60b5a','hft_r1_phase1_inventory_owner',false,true),
('hft','assert_grn_receipt_cumulative_v2','uuid','1e5ecc69b2d037b5e99a0856303e363afcd7ed1e686b979c90eccc218cd48479','hft_engineering',false,false),
('hft_phase1_inventory','deny_operation_change_v1','','602caae644ce9ea2c6df15e66f9fef011dd0d4e8aaf02bdb51bed5455146d75b','hft_r1_phase1_inventory_owner',false,true),
('hft','enforce_stock_command_parent_v3','','1785cb8b82a4b6b2c8fba851ab0e6a93380626d7e68d183f78d36d2d51bbd67a','hft_engineering',false,false),
('hft','verify_stock_entry_account_v2','','ef49e8223d494a0f1802707588fd90c221e90a7fb1d10939403c58b7f5e68291','hft_engineering',false,false),
('hft','require_stock_command_seal_v1','','aeea9ff9429bb0960322c199ee34b6661971c2a35d16c6980c247939747d8570','hft_engineering',false,false),
('hft','ops_a_assert_immutable_versioned_entry_v1','','e9ef5447948ec5c4762f0e987d16a58ea6893501beff429228f784a807d415a3','hft_engineering',false,true),
('hft','ops_a_deny_versioned_account_identity_change_v1','','b4db860a79d50e9f0042e16c740b31fe551f38ef30b51ff9671ef9354e79e4d9','hft_engineering',false,true),
('hft','deny_fact_mutation','','72020861294d9bc338ca4c426b604fd45c1b28c35251e8ede3bba8170394b0e9','hft_engineering',false,false),
('hft','require_balanced_command','','320987ceeb3325eea2bc117f191aff71d4a49f22aa4f1f07a764a6fa4e128097','hft_engineering',false,false),
('hft','require_command_entries','','3931072187bf70dc337bc5c1c38e8ed6b23c0dbbf2d1134877d5a6d381502723','hft_engineering',false,false),
('hft','require_command_completion','','2a183f9d15f97f2cb44fd5c87efeebe965031e89bb598fd49062a1535c75c252','hft_engineering',false,false),
('hft','assert_account_reconstruction_v2','','c32c443565784a9f1c460d9765b63abaeb40e5d43f7521a62d05f0d3cae86552','hft_engineering',false,false),
('hft','deny_stock_account_identity_change_v1','','0ac5455ecfbe4a4f0434ba4a2ec9c9f324c80d3816d1162c6f9868e0e05dc37e','hft_engineering',false,false),
('hft','block_postseal_entry_insert_v1','','2137603f984417e1240ccc63498831da7145194f531ed547a7d324384aaad4d9','hft_engineering',false,false),
('hft','verify_invoice_line_reconstruction_v2','','0b39d0684db43c4b6866262937b1ced230312986b414c80f8b89abb2129bc860','hft_engineering',false,false),
('hft','verify_posted_invoice_receipt_v2','','2e61c2244d71f8b8bc523f631bd56249c6ab68aac3ae42f8f19277983eca6022','hft_engineering',false,false),
('hft','enforce_grn_cumulative_trigger_v2','','b5acfe4d9abf19b58aa63ac42b52e4a6ef9c6db64669483d76bc74707347b5d8','hft_engineering',false,false),
('hft','deny_posted_receipt_mutation_v1','','f05d4d2fd4bcd5526aeb0f5337fb0e19b5676acd96be599d43479a5fff282277','hft_engineering',false,false),
('hft','deny_posted_grn_line_rewrite_v1','','f0a1c596927ee471c43f9a340b0e6a591a9084994c2c3d05943fa0c3f0f1045a','hft_engineering',false,false),
('hft','deny_posted_grn_header_rewrite_v1','','9caafc0b942781c052c62b24d2c86b1ec035ceb152afc22eeffecca6efac836e','hft_engineering',false,false),
('hft','deny_posted_invoice_line_rewrite_v1','','04ba7fbfb115a3a8ca4c46b3d78ea2d8a7f52cefbdf9bc4de001b274bb6f39a7','hft_engineering',false,false),
('hft','deny_posted_invoice_header_rewrite_v1','','1a4726fd71b5d18e4c042eb1aeceb1cd6c66df0629cdc183d99c714b7e3d3060','hft_engineering',false,false),
('hft','enforce_original_issue_line_v3','','0d69419047112c1ee766abfdc7a816ec3ef24f3706b259f42c1f2051e2ed31c2','hft_engineering',false,false)) ex(ns,name,args,sha,own,definer,scoped) JOIN pg_namespace z ON z.nspname=ex.ns JOIN pg_proc f ON f.pronamespace=z.oid AND f.proname=ex.name AND oidvectortypes(f.proargtypes)=ex.args WHERE encode(sha256(convert_to(f.prosrc,'UTF8')),'hex')=ex.sha AND pg_get_userbyid(f.proowner)=ex.own AND f.prosecdef=ex.definer AND f.provolatile='v' AND (NOT ex.scoped OR f.proconfig=ARRAY['search_path=pg_catalog, pg_temp']) AND has_function_privilege('hft_r1_phase1_np_login',f.oid,'EXECUTE')=(ex.ns='hft_phase1' AND ex.name='dispatch_v1') AND has_function_privilege('hft_r1_phase1_inventory_np_login',f.oid,'EXECUTE')=(ex.ns='hft_phase1_inventory' AND ex.name='dispatch_v1') AND NOT EXISTS(SELECT 1 FROM aclexplode(coalesce(f.proacl,acldefault('f',f.proowner))) a WHERE a.grantee=0))<>51
 OR (SELECT count(*) FROM (VALUES ('hft_phase1_inventory.operation','phase1_inventory_immutable','deny_operation_change_v1',58,true),
('hft.stock_account','hf133_account_version_gate','assert_account_version_v1',21,false),
('hft.stock_entry','hf133_entry_version_gate','assert_account_version_v1',5,false),
('hft.opening_count_session','hf133_opening_session_immutable','freeze_opening_source_v1',27,true),
('hft.opening_count_line','hf133_opening_line_immutable','freeze_opening_source_v1',27,true),
('hft.stock_account','ops_a_account_identity_version_immutable_v1','ops_a_deny_versioned_account_identity_change_v1',27,false),
('hft.stock_entry','ops_a_entry_version_commit_gate_v1','ops_a_assert_immutable_versioned_entry_v1',5,false),
('hft.stock_command','stock_command_scoped_parent_v3','enforce_stock_command_parent_v3',7,false),
('hft.stock_entry','stock_entry_account_identity_v2','verify_stock_entry_account_v2',7,false),
('hft.stock_command','stock_command_requires_seal_v1','require_stock_command_seal_v1',5,false),
('hft.stock_entry','balanced_stock_command','require_balanced_command',5,false),
('hft.stock_command','command_requires_entries','require_command_entries',5,false),
('hft.stock_command','command_requires_completion','require_command_completion',5,false),
('hft.stock_account','stock_account_reconstruction_v2','assert_account_reconstruction_v2',17,false),
('hft.stock_account','stock_account_insert_reconstruction_v2','assert_account_reconstruction_v2',5,false),
('hft.stock_entry','stock_entry_reconstruction_v2','assert_account_reconstruction_v2',5,false),
('hft.stock_entry','block_stock_entry_after_seal_v1','block_postseal_entry_insert_v1',7,false),
('hft.stock_command','no_stock_command_change','deny_fact_mutation',27,false),
('hft.stock_entry','no_stock_entry_change','deny_fact_mutation',27,false),
('hft.stock_command_seal','immutable_stock_command_seal_v1','deny_fact_mutation',27,false),
('hft.stock_account','immutable_stock_account_identity_v1','deny_stock_account_identity_change_v1',27,false),
('hft.stock_command_outcome','no_stock_command_outcome_change','deny_fact_mutation',27,false),
('hft.audit_outbox','no_audit_outbox_change','deny_fact_mutation',27,false),
('hft.supplier_invoice','hf134_invoice_identity','freeze_receiving_v1',27,true),
('hft.supplier_invoice_line','hf134_invoice_line_identity','freeze_receiving_v1',27,true),
('hft.grn','hf134_grn_identity','freeze_receiving_v1',27,true),
('hft.grn_line','hf134_grn_line_identity','freeze_receiving_v1',27,true),
('hft.supplier_invoice_line','invoice_line_reconstruction_v2','verify_invoice_line_reconstruction_v2',17,false),
('hft.supplier_invoice_line','invoice_line_insert_reconstruction_v2','verify_invoice_line_reconstruction_v2',5,false),
('hft.stock_command','posted_receipt_reconstruction_v2','verify_posted_invoice_receipt_v2',5,false),
('hft.grn_line','grn_line_requires_posted_receipts_v2','enforce_grn_cumulative_trigger_v2',29,false),
('hft.grn','grn_header_requires_posted_receipts_v2','enforce_grn_cumulative_trigger_v2',21,false),
('hft.grn_partial_receipt','physical_receipt_requires_posting_consistency_v2','enforce_grn_cumulative_trigger_v2',29,false),
('hft.stock_command','stock_command_receipt_counter_v2','enforce_grn_cumulative_trigger_v2',5,false),
('hft.grn_partial_receipt','posted_receipt_immutable_v1','deny_posted_receipt_mutation_v1',27,false),
('hft.grn_line','posted_grn_line_immutable_v1','deny_posted_grn_line_rewrite_v1',27,false),
('hft.grn','posted_grn_header_immutable_v1','deny_posted_grn_header_rewrite_v1',27,false),
('hft.supplier_invoice_line','posted_invoice_line_immutable_v1','deny_posted_invoice_line_rewrite_v1',27,false),
('hft.supplier_invoice','posted_invoice_header_immutable_v1','deny_posted_invoice_header_rewrite_v1',27,false),
('hft.material_issue','hf135_issue_immutable','freeze_custody_v1',27,true),
('hft.material_issue_line','hf135_issue_line_immutable','freeze_custody_v1',27,true),
('hft.material_return','hf135_return_immutable','freeze_custody_v1',27,true),
('hft.material_return_line','hf135_return_line_immutable','freeze_custody_v1',27,true),
('hft.employee_custody','hf135_custody_identity','freeze_custody_v1',27,true),
('hft.employee_custody','hf135_custody_reconstruction','require_custody_reconstruction_v1',21,false),
('hft.serial_registry','hf137_serial_registry_reconstruction','serial_state_gate_v1',21,false),
('hft.stock_account','hf137_serial_account_reconstruction','serial_state_gate_v1',21,false),
('hft.serial_registry','hf137_serial_identity','freeze_serial_identity_v1',27,true),
('hft.material_return_line','material_return_line_origin_v3','enforce_original_issue_line_v3',23,false)) ex(relation,name,fn,typ,always) JOIN pg_namespace z ON z.nspname=split_part(ex.relation,'.',1) JOIN pg_class c ON c.relnamespace=z.oid AND c.relname=split_part(ex.relation,'.',2) JOIN pg_trigger t ON t.tgrelid=c.oid AND t.tgname=ex.name JOIN pg_proc f ON f.oid=t.tgfoid WHERE NOT t.tgisinternal AND f.proname=ex.fn AND t.tgtype=ex.typ AND t.tgqual IS NULL AND t.tgnargs=0 AND t.tgenabled=CASE WHEN ex.always THEN 'A' ELSE 'O' END AND (ex.typ NOT IN(5,17,21,29) OR (t.tgdeferrable AND t.tginitdeferred)))<>49
 
 THEN RAISE EXCEPTION 'HF141_NEON_PROVIDER_POSTFLIGHT_DENIED'; END IF; END $provider_postflight$;

COMMIT;
