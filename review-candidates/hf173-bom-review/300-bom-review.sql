-- HF173 Singapore test only. Exact scoped catalogue read and 200 component drafts.
BEGIN;
SET LOCAL lock_timeout='5s';
SET LOCAL statement_timeout='20s';
DO $target$
BEGIN
 IF current_database()<>'hft_r1_retained_masters_np077' OR (SELECT oid::text FROM pg_database WHERE datname=current_database())<>'16397' OR current_setting('server_version_num')<>'180007' OR pg_is_in_recovery() OR session_user<>'hft_r1_retained_masters_np077_owner' THEN RAISE EXCEPTION 'HF173_TARGET_DENIED'; END IF;
END $target$;
SELECT pg_advisory_xact_lock(1212568624,77);
DO $permissions$ BEGIN
 IF session_user='hft_r1_retained_masters_np077_owner' THEN
  IF EXISTS(SELECT FROM pg_auth_members WHERE member=session_user::regrole AND grantor=session_user::regrole AND roleid IN('hft_r1_phase1_owner'::regrole)) THEN RAISE EXCEPTION 'HF173_ROLE_BASELINE'; END IF;
  GRANT hft_r1_phase1_owner TO hft_r1_retained_masters_np077_owner WITH SET TRUE, INHERIT FALSE, ADMIN FALSE;
 END IF;
END $permissions$;

SET LOCAL ROLE hft_r1_phase1_owner;
DO $patch$
DECLARE fn regprocedure:='hft_phase1.plan_write_v1(jsonb,text,text,text,text,text,text,uuid)'::regprocedure; definition text;
BEGIN
 IF NOT EXISTS(SELECT FROM pg_proc WHERE oid=fn AND pg_get_userbyid(proowner)=current_user AND prosecdef=false
  AND encode(sha256(convert_to(prosrc,'UTF8')),'hex')='3129b17cc467b9cbeda67874597d9f593a9066d445264a29be40bd2380466889') THEN RAISE EXCEPTION 'HF173_BASELINE_DENIED'; END IF;
 SELECT pg_get_functiondef(fn) INTO STRICT definition;
 definition:=replace(definition,$old$jsonb_array_length(data->'lines') NOT BETWEEN 1 AND 50$old$,$new$jsonb_array_length(data->'lines') NOT BETWEEN 1 AND 200 OR octet_length(p->>'payload')>100000$new$);
 EXECUTE definition;
 IF NOT EXISTS(SELECT FROM pg_proc WHERE oid=fn AND pg_get_userbyid(proowner)=current_user AND prosecdef=false
  AND encode(sha256(convert_to(prosrc,'UTF8')),'hex')='5835701ee11668c18e7ee9614dcf17a60beff00d883182425929a52e45a80e9e') THEN RAISE EXCEPTION 'HF173_READBACK_DENIED'; END IF;
END $patch$;
DO $patch$
DECLARE fn regprocedure:='hft_phase1.plan_read_v1(jsonb,text,text,text,text,text,text)'::regprocedure; definition text;
BEGIN
 IF NOT EXISTS(SELECT FROM pg_proc WHERE oid=fn AND pg_get_userbyid(proowner)=current_user AND prosecdef=false
  AND encode(sha256(convert_to(prosrc,'UTF8')),'hex')='1160f3f83b8c125258890d8d3093751dae4c364fad8e5f09f3f9608cd3922373') THEN RAISE EXCEPTION 'HF173_BASELINE_DENIED'; END IF;
 SELECT pg_get_functiondef(fn) INTO STRICT definition;
 definition:=replace(definition,$old$  SELECT coalesce(jsonb_agg(to_jsonb(x)),'[]'::jsonb) INTO items FROM (
   SELECT i.item_code AS "itemCode",i.description,v.version_code AS "versionCode",i.uom
   FROM hft.item i JOIN hft.item_version_catalog v USING(legal_entity_id,item_code) WHERE i.legal_entity_id=e AND i.active AND v.state='ACTIVE'
   AND position(lower(coalesce(p->>'query','')) IN lower(i.item_code||' '||coalesce(i.description,'')))>0 ORDER BY i.item_code,v.version_code LIMIT 101) x;
$old$,$new$  IF p ? 'codes' THEN
   IF jsonb_typeof(p->'codes') IS DISTINCT FROM 'string' OR length(p->>'codes')>27000 OR p->>'query' IS DISTINCT FROM ''
    OR jsonb_typeof((p->>'codes')::jsonb) IS DISTINCT FROM 'array' THEN RAISE EXCEPTION 'HF132_INPUT_DENIED'; END IF;
   selected:=(p->>'codes')::jsonb;
   IF jsonb_array_length(selected)>200 OR EXISTS(SELECT FROM jsonb_array_elements(selected) c
    WHERE jsonb_typeof(c)<>'string' OR (c#>>'{}')!~'^[A-Za-z0-9][A-Za-z0-9._:-]{1,127}$')
    OR jsonb_array_length(selected)<>(SELECT count(DISTINCT c) FROM jsonb_array_elements_text(selected) c)
   THEN RAISE EXCEPTION 'HF132_INPUT_DENIED'; END IF;
   SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x."itemCode",x."versionCode"),'[]'::jsonb) INTO items FROM (
    SELECT i.item_code AS "itemCode",i.description,v.version_code AS "versionCode",i.uom,i.control_type AS tracking
     FROM jsonb_array_elements_text(selected) c(code)
     JOIN hft.item i ON i.legal_entity_id=e AND i.item_code=c.code AND i.active
     JOIN hft.item_version_catalog v ON v.legal_entity_id=e AND v.item_code=i.item_code AND v.state='ACTIVE'
     LIMIT 2001) x;
   IF jsonb_array_length(items)>2000 THEN RAISE EXCEPTION 'HF173_VERSION_LIMIT'; END IF;
   SELECT coalesce(jsonb_agg(r||jsonb_build_object('modelIds',(
    SELECT coalesce(jsonb_agg(a.model_id ORDER BY a.model_id),'[]'::jsonb) FROM hft.planning_bom_applicability a
    WHERE (a.legal_entity_id,a.site_id,a.warehouse_id,a.revision_id)=(e,s,w,(r->>'revisionId')::uuid)))),'[]'::jsonb)
    INTO revisions FROM jsonb_array_elements(revisions) r;
  ELSE
  SELECT coalesce(jsonb_agg(to_jsonb(x)),'[]'::jsonb) INTO items FROM (
   SELECT i.item_code AS "itemCode",i.description,v.version_code AS "versionCode",i.uom
   FROM hft.item i JOIN hft.item_version_catalog v USING(legal_entity_id,item_code) WHERE i.legal_entity_id=e AND i.active AND v.state='ACTIVE'
   AND position(lower(coalesce(p->>'query','')) IN lower(i.item_code||' '||coalesce(i.description,'')))>0 ORDER BY i.item_code,v.version_code LIMIT 101) x;
  END IF;
$new$);
 EXECUTE definition;
 IF NOT EXISTS(SELECT FROM pg_proc WHERE oid=fn AND pg_get_userbyid(proowner)=current_user AND prosecdef=false
  AND encode(sha256(convert_to(prosrc,'UTF8')),'hex')='241bb3f1e8e5fa9846221e0510e89a54733c3a6ca836d5ffae0408c675ba778f') THEN RAISE EXCEPTION 'HF173_READBACK_DENIED'; END IF;
END $patch$;
RESET ROLE;
DO $cleanup$ BEGIN
 IF session_user='hft_r1_retained_masters_np077_owner' THEN
  REVOKE hft_r1_phase1_owner FROM hft_r1_retained_masters_np077_owner GRANTED BY CURRENT_USER;
  IF pg_has_role(session_user,'hft_r1_phase1_owner','SET') THEN RAISE EXCEPTION 'HF173_ROLE_RESTORE'; END IF;
 END IF;
END $cleanup$;
COMMIT;
