-- HF188 Singapore test only. Accept legacy and new e-way bill lengths. No stock writer.
BEGIN;
SET LOCAL lock_timeout='5s';
SET LOCAL statement_timeout='20s';
DO $target$
BEGIN
 IF current_database()<>'hft_r1_retained_masters_np077' OR (SELECT oid::text FROM pg_database WHERE datname=current_database())<>'16397' OR current_setting('server_version_num')<>'180007' OR pg_is_in_recovery() OR session_user<>'hft_r1_retained_masters_np077_owner' THEN RAISE EXCEPTION 'HF188_TARGET_DENIED'; END IF;
END $target$;
SELECT pg_advisory_xact_lock(1212568624,77);
DO $permissions$ BEGIN
 IF session_user='hft_r1_retained_masters_np077_owner' THEN
  IF EXISTS(SELECT FROM pg_auth_members WHERE member=session_user::regrole AND grantor=session_user::regrole AND roleid IN('hft_r1_phase1_owner'::regrole)) THEN RAISE EXCEPTION 'HF188_ROLE_BASELINE'; END IF;
  GRANT hft_r1_phase1_owner TO hft_r1_retained_masters_np077_owner WITH SET TRUE, INHERIT FALSE, ADMIN FALSE;
 END IF;
END $permissions$;

SET LOCAL ROLE hft_r1_phase1_owner;
DO $patch$
DECLARE
 fn regprocedure:='hft_phase1.dispatch_v1(jsonb,jsonb)'::regprocedure;
 definition text;
BEGIN
 IF NOT EXISTS(SELECT FROM pg_proc WHERE oid=fn AND pg_get_userbyid(proowner)=current_user
 AND prosecdef=true AND encode(sha256(convert_to(prosrc,'UTF8')),'hex')='5c851d09b1b8ae881a8e170db783803fb4699b14fc2cb8409d9b4edecce44f8c') THEN RAISE EXCEPTION 'HF188_BASELINE_DENIED'; END IF;

 LOCK TABLE hft_phase1.operation IN SHARE MODE;
 IF EXISTS(SELECT FROM hft_phase1.operation o WHERE
     (o.result->>'kind' IN ('DISPATCH_EWAY','DISPATCH_EWAY_EVENT','EWAY_TRIAL') AND length(o.result#>>'{after,number}')=14)
     OR (o.result->>'kind'='DISPATCH_DOCUMENT' AND length(o.result#>>'{after,document,ewayBillNo}')=14))
 THEN RAISE EXCEPTION 'HF188_HAS_ACTIVITY'; END IF;
 definition:=pg_get_functiondef(fn);
 definition:=replace(definition,$old$p->>'number'!~'^[1-9][0-9]{11}([0-9]{2})?$'$old$,$new$p->>'number'!~'^[1-9][0-9]{11}$'$new$);
 definition:=replace(definition,$old$length(draft_doc->>'ewayBillNo')>14$old$,$new$length(draft_doc->>'ewayBillNo')>12$new$);
 definition:=replace(definition,$old$draft_doc->>'ewayBillNo'!~'^([0-9]{12}|[1-9][0-9]{13})$'$old$,$new$draft_doc->>'ewayBillNo'!~'^[0-9]{12}$'$new$);
 definition:=replace(definition,$old$))>0
    OR CASE WHEN btrim(p->>'query')~'^[0-9]{12}([0-9]{2})?$'
       THEN btrim(p->>'query')=d.record->'document'->>'ewayBillNo'
         OR btrim(p->>'query')=ANY(string_to_array(ew.numbers,' '))
       ELSE position(p->>'query' IN coalesce(d.record->'document'->>'ewayBillNo','')||' '||coalesce(ew.numbers,''))>0
       END$old$,$new$||' '||coalesce(d.record->'document'->>'ewayBillNo','')||' '||coalesce(ew.numbers,'')))>0$new$);
 EXECUTE definition;
 IF NOT EXISTS(SELECT FROM pg_proc WHERE oid=fn AND pg_get_userbyid(proowner)=current_user
 AND prosecdef=true AND encode(sha256(convert_to(prosrc,'UTF8')),'hex')='86c6f41b8af4ce7ca438144b693cc4686ada2bc831110dc7185357dab4baf9dd')
 THEN RAISE EXCEPTION 'HF188_READBACK_DENIED'; END IF;
END $patch$;
RESET ROLE;
DO $cleanup$ BEGIN
 IF session_user='hft_r1_retained_masters_np077_owner' THEN
  REVOKE hft_r1_phase1_owner FROM hft_r1_retained_masters_np077_owner GRANTED BY CURRENT_USER;
  IF pg_has_role(session_user,'hft_r1_phase1_owner','SET') THEN RAISE EXCEPTION 'HF188_ROLE_RESTORE'; END IF;
 END IF;
END $cleanup$;
COMMIT;
