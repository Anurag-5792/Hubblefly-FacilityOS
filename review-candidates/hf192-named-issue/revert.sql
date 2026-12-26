DO $migration$
DECLARE fn oid:='hft_phase1_inventory.dispatch_v1(jsonb,jsonb)'::regprocedure; definition text;
BEGIN
 IF current_database()<>'hft_r1_retained_masters_np077' OR current_user<>'hft_r1_retained_masters_np077_owner' OR current_user<>session_user OR (SELECT oid FROM pg_database WHERE datname=current_database())<>16397 OR NOT pg_try_advisory_xact_lock(1212568624,77) THEN RAISE EXCEPTION 'wrong target or busy'; END IF;
 IF EXISTS(SELECT 1 FROM pg_roles WHERE rolname IN ('hft_engineering','hft_r1_phase1_inventory_owner') AND (pg_has_role(current_user,oid,'SET') OR pg_has_role(current_user,oid,'USAGE'))) THEN RAISE EXCEPTION 'unexpected membership'; END IF;
 SELECT pg_get_functiondef(oid) INTO STRICT definition FROM pg_proc WHERE oid=fn AND proowner='hft_r1_phase1_inventory_owner'::regrole AND encode(sha256(convert_to(prosrc,'UTF8')),'hex')='c93760a49b04403d9d5a66390827eeb5f75e045aeafe1039c91a0d3796aaaa20';
 IF has_any_column_privilege('hft_r1_phase1_inventory_owner','hft.employee','INSERT') IS DISTINCT FROM true THEN RAISE EXCEPTION 'unexpected grants'; END IF;
 EXECUTE 'GRANT hft_engineering TO hft_r1_retained_masters_np077_owner WITH ADMIN FALSE, INHERIT FALSE, SET TRUE GRANTED BY CURRENT_USER';
 EXECUTE 'SET LOCAL ROLE hft_engineering';
 EXECUTE 'REVOKE INSERT (legal_entity_id,employee_id,site_id,full_name,department,designation,active) ON hft.employee FROM hft_r1_phase1_inventory_owner';
 EXECUTE 'RESET ROLE';
 EXECUTE 'REVOKE hft_engineering FROM hft_r1_retained_masters_np077_owner GRANTED BY CURRENT_USER';
 IF pg_has_role(current_user,'hft_engineering','SET') OR pg_has_role(current_user,'hft_engineering','USAGE') THEN RAISE EXCEPTION 'membership mismatch'; END IF;
 EXECUTE 'GRANT hft_r1_phase1_inventory_owner TO hft_r1_retained_masters_np077_owner WITH ADMIN FALSE, INHERIT FALSE, SET TRUE GRANTED BY CURRENT_USER';
 EXECUTE 'SET LOCAL ROLE hft_r1_phase1_inventory_owner';
 EXECUTE replace(definition,$needle$  holder:=p->>'employeeId';holder_home:=coalesce(p->>'recipientHomeEntity',he);
  IF p ? 'recipientName' THEN
   IF jsonb_typeof(p->'recipientName') IS DISTINCT FROM 'string'
    OR holder IS DISTINCT FROM 'CUST-'||upper(replace(req::text,'-',''))
    OR holder_home IS DISTINCT FROM he OR length(btrim(p->>'recipientName')) NOT BETWEEN 2 AND 100
    OR (p->>'recipientName') ~ '[[:cntrl:]]' OR btrim(p->>'recipientName') <> (p->>'recipientName')
    OR (p->>'recipientName') ~ '[[:space:]]{2,}' THEN
     RAISE EXCEPTION 'HF135_ISSUE_INPUT_DENIED'; END IF;
   IF EXISTS (SELECT 1 FROM hft.employee em WHERE em.legal_entity_id=he AND em.site_id=hs
     AND lower(regexp_replace(btrim(em.full_name),'[[:space:]]+',' ','g'))=lower(p->>'recipientName')) THEN
    RAISE EXCEPTION 'HF135_NAME_EXISTS'; END IF;
   INSERT INTO hft.employee(legal_entity_id,employee_id,site_id,full_name,department,designation,active)
    VALUES(he,holder,hs,p->>'recipientName','Stores custody','Recipient only',true);
  END IF;$needle$,$replacement$  holder:=p->>'employeeId';holder_home:=coalesce(p->>'recipientHomeEntity',he);$replacement$);
 EXECUTE 'RESET ROLE';
 EXECUTE 'REVOKE hft_r1_phase1_inventory_owner FROM hft_r1_retained_masters_np077_owner GRANTED BY CURRENT_USER';
 IF pg_has_role(current_user,'hft_r1_phase1_inventory_owner','SET') OR pg_has_role(current_user,'hft_r1_phase1_inventory_owner','USAGE') THEN RAISE EXCEPTION 'membership mismatch'; END IF;
 IF NOT EXISTS(SELECT FROM pg_proc WHERE oid=fn AND encode(sha256(convert_to(prosrc,'UTF8')),'hex')='6060501ef1a1aff9827f518c60a39a15ed3e126a9351f79e11f8fb9673bb3807') THEN RAISE EXCEPTION 'body mismatch'; END IF;
END
$migration$;