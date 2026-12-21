DO $migration$
DECLARE fn oid:='hft_phase1_inventory.fulfil_v1(jsonb,jsonb)'::regprocedure; definition text; old_acl aclitem[]; old_config text[];
BEGIN
-- target
 IF current_database()<>'hft_r1_retained_masters_np077' OR current_user<>'hft_r1_retained_masters_np077_owner' OR current_user<>session_user OR (SELECT oid FROM pg_database WHERE datname=current_database())<>16397 OR NOT pg_try_advisory_xact_lock(1212568624,77) THEN RAISE EXCEPTION 'wrong target or busy'; END IF;
 IF EXISTS(SELECT 1 FROM pg_roles WHERE rolname IN ('hft_r1_phase1_inventory_owner') AND (pg_has_role(current_user,oid,'SET') OR pg_has_role(current_user,oid,'USAGE'))) THEN RAISE EXCEPTION 'unexpected membership'; END IF;
-- source
 SELECT pg_get_functiondef(oid),proacl,proconfig INTO STRICT definition,old_acl,old_config FROM pg_proc WHERE oid=fn AND proowner='hft_r1_phase1_inventory_owner'::regrole AND encode(sha256(convert_to(prosrc,'UTF8')),'hex')='26b88952b45a54910af10d5321591e8028875aac95d0dd15dd46d6b6c6430ce6';
-- owner
 EXECUTE 'GRANT hft_r1_phase1_inventory_owner TO hft_r1_retained_masters_np077_owner WITH ADMIN FALSE, INHERIT FALSE, SET TRUE GRANTED BY CURRENT_USER';
 EXECUTE 'SET LOCAL ROLE hft_r1_phase1_inventory_owner';
-- patch
 IF EXISTS(SELECT FROM hft_phase1_inventory.operation WHERE action='SHIP' AND result->>'reference' LIKE 'HFTD/%') THEN RAISE EXCEPTION 'issued documents exist'; END IF;
 EXECUTE replace(replace(definition,$src$series:='HFTD/'$src$,$dst$series:='TDC/'$dst$),$src$IF ref LIKE 'HFTD/%' OR ref LIKE 'TDC/%' OR ref LIKE 'TEST-%' THEN RAISE EXCEPTION 'HF198_RESERVED'; END IF;
   IF preview THEN ref:='HFTD number on posting';$src$,$dst$IF preview THEN ref:='Number on posting';$dst$);
-- restore
 EXECUTE 'RESET ROLE';
 EXECUTE 'REVOKE hft_r1_phase1_inventory_owner FROM hft_r1_retained_masters_np077_owner GRANTED BY CURRENT_USER';
 IF pg_has_role(current_user,'hft_r1_phase1_inventory_owner','SET') OR pg_has_role(current_user,'hft_r1_phase1_inventory_owner','USAGE') THEN RAISE EXCEPTION 'membership mismatch'; END IF;
-- verify
 IF NOT EXISTS(SELECT FROM pg_proc WHERE oid=fn AND proowner='hft_r1_phase1_inventory_owner'::regrole AND proacl IS NOT DISTINCT FROM old_acl AND proconfig IS NOT DISTINCT FROM old_config AND encode(sha256(convert_to(prosrc,'UTF8')),'hex')='882330539d6fb55113f5e8b2a7e112bbef43c60fed3cd94bb4f45d05a77f442b') THEN RAISE EXCEPTION 'function mismatch'; END IF;
END
$migration$;
