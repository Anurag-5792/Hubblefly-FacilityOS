-- HF183 Singapore test only. Complete read-only operation history. No stock writes.
BEGIN;
SET LOCAL lock_timeout='5s';
SET LOCAL statement_timeout='20s';
DO $target$
BEGIN
 IF current_database()<>'hft_r1_retained_masters_np077' OR (SELECT oid::text FROM pg_database WHERE datname=current_database())<>'16397' OR current_setting('server_version_num')<>'180007' OR pg_is_in_recovery() OR session_user<>'hft_r1_retained_masters_np077_owner' THEN RAISE EXCEPTION 'HF183_TARGET_DENIED'; END IF;
END $target$;
SELECT pg_advisory_xact_lock(1212568624,77);
DO $permissions$ BEGIN
 IF session_user='hft_r1_retained_masters_np077_owner' THEN
  IF EXISTS(SELECT FROM pg_auth_members WHERE member=session_user::regrole AND grantor=session_user::regrole AND roleid='hft_r1_phase1_inventory_owner'::regrole) THEN RAISE EXCEPTION 'HF183_ROLE_BASELINE'; END IF;
  GRANT hft_r1_phase1_inventory_owner TO hft_r1_retained_masters_np077_owner WITH SET TRUE, INHERIT FALSE, ADMIN FALSE;
 END IF;
END $permissions$;

SET LOCAL ROLE hft_r1_phase1_inventory_owner;
DO $patch$
DECLARE
 fn regprocedure:='hft_phase1_inventory.dispatch_v1(jsonb,jsonb)'::regprocedure;
 definition text; before_definition text;
BEGIN
 IF NOT EXISTS(SELECT FROM pg_proc WHERE oid=fn AND pg_get_userbyid(proowner)=current_user AND prosecdef=true
 AND encode(sha256(convert_to(prosrc,'UTF8')),'hex')='efd112eee6ac59ec99458f7723195bd5e57ad976ec94ae05440ade3093bb8cb2')
 THEN RAISE EXCEPTION 'HF183_BASELINE_DENIED'; END IF;
 before_definition:=pg_get_functiondef(fn);definition:=before_definition;
 definition:=replace(definition,$old$FROM hft_phase1_inventory.operation op WHERE op.action NOT IN('BUILD','SHIP') AND ((op.host_entity,op.host_site,op.host_warehouse)=(he,hs,hw)$old$,
 $new$FROM hft_phase1_inventory.operation op WHERE ((op.host_entity,op.host_site,op.host_warehouse)=(he,hs,hw)$new$);
 definition:=replace(definition,$old$concat_ws(' ',op.payload->>'code',op.employee_id,op.action,op.result->>'reference',op.result->>'entryMethod',op.result->>'movementDate')$old$,
 $new$concat_ws(' ',op.payload->>'code',op.payload->>'batch',op.payload->>'serial',op.payload->>'locationId',op.payload->>'groupRequestId',op.employee_id,op.action,op.result->>'code',op.result->>'productVersion',op.result->>'reference',op.result->>'batch',op.result->>'serial',op.result->>'groupRequestId',op.result->>'entryMethod',op.result->>'movementDate')$new$);
 IF definition=before_definition OR position('op.action NOT IN(''BUILD'',''SHIP'')' IN definition)>0 OR position('op.payload->>''groupRequestId''' IN definition)=0 THEN RAISE EXCEPTION 'HF183_PATCH_DENIED'; END IF;
 EXECUTE definition;
 IF NOT EXISTS(SELECT FROM pg_proc WHERE oid=fn AND pg_get_userbyid(proowner)=current_user AND prosecdef=true AND encode(sha256(convert_to(prosrc,'UTF8')),'hex')='6b16193f76fe89c47e590189f8ec83be35b34e971db30d512a23ba6055f0d379' AND position('op.action NOT IN(''BUILD'',''SHIP'')' IN prosrc)=0 AND position('op.payload->>''groupRequestId''' IN prosrc)>0) THEN RAISE EXCEPTION 'HF183_READBACK_DENIED'; END IF;
END $patch$;
RESET ROLE;
DO $cleanup$ BEGIN
 IF session_user='hft_r1_retained_masters_np077_owner' THEN
  REVOKE hft_r1_phase1_inventory_owner FROM hft_r1_retained_masters_np077_owner GRANTED BY CURRENT_USER;
  IF pg_has_role(session_user,'hft_r1_phase1_inventory_owner','SET') THEN RAISE EXCEPTION 'HF183_ROLE_RESTORE'; END IF;
 END IF;
END $cleanup$;
COMMIT;
