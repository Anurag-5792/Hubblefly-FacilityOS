-- HF138 provider installation wrapper; exact accepted source 7388d6826769587a7036b2f8a29fcdd6aea81b3d, SQL blob b1f11ccbc972b01e61c8048166fe346546713b15.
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
 THEN RAISE EXCEPTION 'HF138_TARGET_DENIED'; END IF;
END $target$;

SELECT pg_advisory_xact_lock(1212568624,77);

DO $preflight$
BEGIN
 IF to_regnamespace('hft_phase1_inventory') IS NULL
 OR (SELECT prosrc FROM pg_proc WHERE oid=to_regprocedure('hft_phase1.dispatch_v1(jsonb,jsonb)')) IS DISTINCT FROM $base_body$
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
END $base_body$
 OR (SELECT count(*) FROM pg_trigger WHERE tgrelid='hft.item_version_catalog'::regclass AND NOT tgisinternal)<>1
 OR NOT EXISTS(SELECT 1 FROM pg_trigger t JOIN pg_proc p ON p.oid=t.tgfoid WHERE t.tgrelid='hft.item_version_catalog'::regclass
  AND t.tgname='immutable_item_version_catalog' AND t.tgfoid='hft.deny_fact_mutation()'::regprocedure AND t.tgtype=27 AND t.tgenabled='O'
  AND encode(sha256(convert_to(p.prosrc,'UTF8')),'hex')='72020861294d9bc338ca4c426b604fd45c1b28c35251e8ede3bba8170394b0e9')
 OR EXISTS(SELECT 1 FROM pg_attribute WHERE attrelid='hft.item_version_catalog'::regclass AND attname='identity_kind' AND NOT attisdropped)
 OR EXISTS(SELECT 1 FROM hft.item_version_catalog WHERE version_code='STOCK')
 THEN RAISE EXCEPTION 'HF138_PREREQUISITES_DENIED'; END IF;
END $preflight$;

DO $provider_preflight$ BEGIN
 IF current_user<>session_user OR (SELECT count(*) FROM pg_auth_members m JOIN pg_roles r ON r.oid=m.roleid JOIN pg_roles g ON g.oid=m.grantor JOIN pg_roles u ON u.oid=m.member WHERE r.rolname IN('hft_engineering','hft_r1_phase1_owner') AND u.rolname=session_user AND g.rolname='cloud_admin' AND g.rolsuper AND m.admin_option AND NOT m.inherit_option AND NOT m.set_option)<>2
 OR EXISTS(SELECT 1 FROM pg_roles r WHERE r.rolname IN('hft_engineering','hft_r1_phase1_owner') AND (r.rolcanlogin OR r.rolinherit OR r.rolsuper OR r.rolcreaterole OR r.rolcreatedb OR r.rolreplication OR r.rolbypassrls OR pg_has_role(session_user,r.oid,'SET') OR pg_has_role(session_user,r.oid,'USAGE')))
 OR has_schema_privilege('hft_engineering','hft_phase1','USAGE,CREATE')
 OR EXISTS(SELECT 1 FROM pg_attribute a JOIN pg_class c ON c.oid=a.attrelid JOIN pg_namespace z ON z.oid=c.relnamespace WHERE z.nspname='hft_phase1' AND c.relname='operation' AND a.attname='request_id' AND has_column_privilege('hft_engineering',c.oid,a.attnum,'REFERENCES'))
 THEN RAISE EXCEPTION 'HF138_NEON_PROVIDER_PREFLIGHT_DENIED'; END IF; END $provider_preflight$;

GRANT hft_engineering,hft_r1_phase1_owner TO hft_r1_retained_masters_np077_owner WITH ADMIN FALSE, INHERIT FALSE, SET TRUE GRANTED BY CURRENT_USER;

SET LOCAL ROLE hft_r1_phase1_owner;

GRANT USAGE ON SCHEMA hft_phase1 TO hft_engineering;

GRANT REFERENCES(request_id) ON hft_phase1.operation TO hft_engineering;

RESET ROLE;

SET LOCAL ROLE hft_engineering;

-- LEGACY_ENGINEERING means the pre-existing version identity, not a claim of
-- engineering approval. Direct stock revisions do not activate a BOM.
ALTER TABLE hft.item_version_catalog ADD COLUMN identity_kind text NOT NULL DEFAULT 'LEGACY_ENGINEERING',
 ADD COLUMN phase1_creation_request_id uuid UNIQUE REFERENCES hft_phase1.operation(request_id) DEFERRABLE INITIALLY DEFERRED,
 ADD COLUMN phase1_state_request_id uuid UNIQUE REFERENCES hft_phase1.operation(request_id) DEFERRABLE INITIALLY DEFERRED;

ALTER TABLE hft.item_version_catalog ADD CONSTRAINT hf138_identity_boundary CHECK(
 (identity_kind='LEGACY_ENGINEERING' AND version_code<>'STOCK' AND phase1_creation_request_id IS NULL AND phase1_state_request_id IS NULL)
 OR (identity_kind IN('STOCK','STOCK_REVISION') AND (identity_kind='STOCK')=(version_code='STOCK')
 AND phase1_creation_request_id IS NOT NULL AND phase1_state_request_id IS NOT NULL));

ALTER TABLE hft.location ADD COLUMN display_name text CHECK(display_name IS NULL OR length(btrim(display_name)) BETWEEN 1 AND 240);

RESET ROLE;

SET LOCAL ROLE hft_r1_phase1_owner;

CREATE FUNCTION hft_phase1.stock_version_transition_v1() RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $transition$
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
END $transition$;

CREATE FUNCTION hft_phase1.stock_version_audit_v1() RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $audit$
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
END $audit$;

RESET ROLE;

SET LOCAL ROLE hft_engineering;

DROP TRIGGER immutable_item_version_catalog ON hft.item_version_catalog;

RESET ROLE;

SET LOCAL ROLE hft_r1_phase1_owner;

GRANT EXECUTE ON FUNCTION hft_phase1.stock_version_transition_v1() TO hft_engineering;

RESET ROLE;

SET LOCAL ROLE hft_engineering;

CREATE TRIGGER hf138_stock_version_transition BEFORE INSERT OR UPDATE OR DELETE ON hft.item_version_catalog FOR EACH ROW EXECUTE FUNCTION hft_phase1.stock_version_transition_v1();

CREATE TRIGGER hf138_stock_version_no_truncate BEFORE TRUNCATE ON hft.item_version_catalog FOR EACH STATEMENT EXECUTE FUNCTION hft_phase1.stock_version_transition_v1();

RESET ROLE;

SET LOCAL ROLE hft_r1_phase1_owner;

GRANT EXECUTE ON FUNCTION hft_phase1.stock_version_audit_v1() TO hft_engineering;

RESET ROLE;

SET LOCAL ROLE hft_engineering;

CREATE CONSTRAINT TRIGGER hf138_stock_version_audit AFTER INSERT OR UPDATE ON hft.item_version_catalog DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION hft_phase1.stock_version_audit_v1();

ALTER TABLE hft.item_version_catalog ENABLE ALWAYS TRIGGER hf138_stock_version_transition;

ALTER TABLE hft.item_version_catalog ENABLE ALWAYS TRIGGER hf138_stock_version_no_truncate;

ALTER TABLE hft.item_version_catalog ENABLE ALWAYS TRIGGER hf138_stock_version_audit;

RESET ROLE;

SET LOCAL ROLE hft_r1_phase1_owner;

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
END $phase1$;

RESET ROLE;

SET LOCAL ROLE hft_engineering;

-- Existing isolated owner only; no runtime direct relation access.
GRANT SELECT ON hft.item_version_catalog,hft.location,hft.stock_account TO hft_r1_phase1_owner;

GRANT INSERT(legal_entity_id,item_code,version_code,state,created_by,identity_kind,phase1_creation_request_id,phase1_state_request_id),UPDATE(state,phase1_state_request_id) ON hft.item_version_catalog TO hft_r1_phase1_owner;

GRANT INSERT(legal_entity_id,warehouse_id,location_id,parent_location_id,display_name),UPDATE(display_name,version) ON hft.location TO hft_r1_phase1_owner;

GRANT UPDATE(name,version) ON hft.warehouse TO hft_r1_phase1_owner;

RESET ROLE;

SET LOCAL ROLE hft_r1_phase1_owner;

ALTER FUNCTION hft_phase1.stock_version_transition_v1() OWNER TO hft_r1_phase1_owner;

ALTER FUNCTION hft_phase1.stock_version_audit_v1() OWNER TO hft_r1_phase1_owner;

REVOKE ALL ON FUNCTION hft_phase1.stock_version_transition_v1(),hft_phase1.stock_version_audit_v1() FROM PUBLIC;

REVOKE REFERENCES(request_id) ON hft_phase1.operation FROM hft_engineering;

REVOKE EXECUTE ON FUNCTION hft_phase1.stock_version_transition_v1() FROM hft_engineering;

REVOKE EXECUTE ON FUNCTION hft_phase1.stock_version_audit_v1() FROM hft_engineering;

REVOKE USAGE ON SCHEMA hft_phase1 FROM hft_engineering;

RESET ROLE;

REVOKE hft_engineering,hft_r1_phase1_owner FROM hft_r1_retained_masters_np077_owner GRANTED BY CURRENT_USER;

DO $provider_postflight$ BEGIN
 IF current_user<>session_user OR EXISTS(SELECT 1 FROM pg_roles r WHERE r.rolname IN('hft_engineering','hft_r1_phase1_owner','hft_r1_phase1_np_login') AND (pg_has_role(session_user,r.oid,'SET') OR pg_has_role(session_user,r.oid,'USAGE')))
 OR has_schema_privilege('hft_engineering','hft_phase1','USAGE,CREATE') OR EXISTS(SELECT 1 FROM pg_proc f JOIN pg_namespace z ON z.oid=f.pronamespace WHERE z.nspname='hft_phase1' AND has_function_privilege('hft_engineering',f.oid,'EXECUTE'))
 OR EXISTS(SELECT 1 FROM pg_attribute a JOIN pg_class c ON c.oid=a.attrelid JOIN pg_namespace z ON z.oid=c.relnamespace WHERE z.nspname='hft_phase1' AND c.relname='operation' AND a.attname='request_id' AND has_column_privilege('hft_engineering',c.oid,a.attnum,'REFERENCES'))
 OR (SELECT count(*) FROM pg_roles WHERE rolname='hft_r1_phase1_np_login' AND NOT(rolinherit OR rolsuper OR rolcreaterole OR rolcreatedb OR rolreplication OR rolbypassrls))<>1
 OR EXISTS(SELECT 1 FROM pg_class c JOIN pg_namespace z ON z.oid=c.relnamespace WHERE left(z.nspname,3)<>'pg_' AND z.nspname<>'information_schema' AND ((c.relkind IN('r','p','v','m','f') AND (has_table_privilege('hft_r1_phase1_np_login',c.oid,'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER,MAINTAIN') OR has_any_column_privilege('hft_r1_phase1_np_login',c.oid,'SELECT,INSERT,UPDATE,REFERENCES'))) OR (c.relkind='S' AND has_sequence_privilege('hft_r1_phase1_np_login',c.oid,'SELECT,USAGE,UPDATE'))))
 OR (SELECT count(*) FROM (VALUES ('hft_phase1','dispatch_v1','jsonb, jsonb','09f47ea80753b875ae9fdc5da000fd725be9afb54d50e6c5d8eade6f50e8d146','hft_r1_phase1_owner',true),
('hft_phase1','stock_version_transition_v1','','e149e84e31611b2bc2c38f4db26bcdd6a4c21e460d728fca90e0cbb95e197e2a','hft_r1_phase1_owner',false),
('hft_phase1','stock_version_audit_v1','','e56ab7221615de110004ea7cdb5d3b5950461ab3119eaae5518cbdca36d86d85','hft_r1_phase1_owner',false),
('hft_phase1','deny_audit_change_v1','','b1f08032edee397e72ef0ab6e86401464eac150293772b0b4b3206eeb3b41223','hft_r1_phase1_owner',false),
('hft_employee_login','employee_login_context_v1','text, text, text, text, bigint, bigint','60f09abd2701c1dda282ff648a0fe8cd7cf0a58d241a6c02022238bcdebf5d29','hft_r1_employee_login_owner',true)) ex(ns,name,args,sha,own,definer) JOIN pg_namespace z ON z.nspname=ex.ns JOIN pg_proc f ON f.pronamespace=z.oid AND f.proname=ex.name AND oidvectortypes(f.proargtypes)=ex.args WHERE encode(sha256(convert_to(f.prosrc,'UTF8')),'hex')=ex.sha AND pg_get_userbyid(f.proowner)=ex.own AND f.prosecdef=ex.definer AND f.provolatile='v' AND f.proconfig=ARRAY['search_path=pg_catalog, pg_temp'] AND has_function_privilege('hft_r1_phase1_np_login',f.oid,'EXECUTE')=(ex.ns='hft_phase1' AND ex.name='dispatch_v1') AND NOT has_function_privilege('hft_r1_phase1_np_login',f.oid,'EXECUTE WITH GRANT OPTION') AND NOT EXISTS(SELECT 1 FROM aclexplode(coalesce(f.proacl,acldefault('f',f.proowner))) a WHERE a.grantee=0))<>5
 OR (SELECT count(*) FROM (VALUES ('hft.item_version_catalog','hf138_stock_version_transition','hft_phase1','stock_version_transition_v1',31,false),
('hft.item_version_catalog','hf138_stock_version_no_truncate','hft_phase1','stock_version_transition_v1',34,false),
('hft.item_version_catalog','hf138_stock_version_audit','hft_phase1','stock_version_audit_v1',21,true)) ex(relation,name,fn_schema,fn,typ,deferred) JOIN pg_namespace z ON z.nspname=split_part(ex.relation,'.',1) JOIN pg_class c ON c.relnamespace=z.oid AND c.relname=split_part(ex.relation,'.',2) JOIN pg_trigger t ON t.tgrelid=c.oid AND t.tgname=ex.name JOIN pg_proc f ON f.oid=t.tgfoid JOIN pg_namespace pn ON pn.oid=f.pronamespace WHERE NOT t.tgisinternal AND pn.nspname=ex.fn_schema AND f.proname=ex.fn AND t.tgtype=ex.typ AND t.tgenabled='A' AND t.tgdeferrable=ex.deferred AND t.tginitdeferred=ex.deferred AND t.tgqual IS NULL AND t.tgnargs=0)<>3
 OR EXISTS(SELECT 1 FROM pg_trigger t WHERE t.tgrelid='hft.item_version_catalog'::regclass AND t.tgname='immutable_item_version_catalog')
 THEN RAISE EXCEPTION 'HF138_NEON_PROVIDER_POSTFLIGHT_DENIED'; END IF; END $provider_postflight$;

COMMIT;
