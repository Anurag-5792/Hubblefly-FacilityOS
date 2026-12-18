-- V13-013 exact-target candidate; requires separate retained installation approval.
BEGIN;
SET LOCAL lock_timeout='5s';
SET LOCAL statement_timeout='20s';
DO $target$
BEGIN
 IF current_database()<>'hft_r1_retained_masters_np077' OR (SELECT oid::text FROM pg_database WHERE datname=current_database())<>'16397' OR current_setting('server_version_num')<>'180007' OR pg_is_in_recovery() OR session_user<>'hft_r1_retained_masters_np077_owner' THEN RAISE EXCEPTION 'V13013_TARGET_DENIED'; END IF;
END $target$;
SELECT pg_advisory_xact_lock(1212568624,77);
DO $permissions$ BEGIN
 IF session_user='hft_r1_retained_masters_np077_owner' THEN
  IF EXISTS(SELECT FROM pg_auth_members WHERE member=session_user::regrole AND grantor=session_user::regrole AND roleid='hft_r1_phase1_inventory_owner'::regrole) THEN RAISE EXCEPTION 'V13013_ROLE_BASELINE'; END IF;
  GRANT hft_r1_phase1_inventory_owner TO hft_r1_retained_masters_np077_owner WITH SET TRUE, INHERIT FALSE, ADMIN FALSE;
 END IF;
END $permissions$;
SET LOCAL ROLE hft_r1_phase1_inventory_owner;
DO $patch$
DECLARE fn regprocedure:='hft_phase1_inventory.dispatch_v1(jsonb,jsonb)'::regprocedure; definition text;
BEGIN
 IF NOT EXISTS(SELECT FROM pg_proc WHERE oid=fn AND pg_get_userbyid(proowner)=current_user AND prosecdef=true AND encode(sha256(convert_to(prosrc,'UTF8')),'hex')='cd92d7209ccd4bd78cc893806018e46d7b019f7dcec757f68f030b2ad72b6441') THEN RAISE EXCEPTION 'V13013_BASELINE_DENIED'; END IF;
 IF EXISTS(SELECT 1 FROM hft_phase1_inventory.operation ob WHERE ob.action='COUNT' AND ob.payload ? 'countEvidence') THEN RAISE EXCEPTION 'V13013_HAS_ACTIVITY'; END IF;
 definition:=pg_get_functiondef(fn);
 definition:=replace(definition,$old$  IF absent_count THEN result:=result||jsonb_build_object('missingAccount',true,'countRequestId',count_id::text,'batch',lot,'countEvidence',count_evidence); END IF;
  IF serial_disposition IS NOT NULL THEN result:=result||$old$,$new$  IF serial_disposition IS NOT NULL THEN result:=result||$new$);
 definition:=replace(definition,$old$  IF absent_count THEN result:=result||jsonb_build_object('missingAccount',true,'batch',lot,'countEvidence',count_evidence); END IF;
  IF serial<>'' THEN result:=result||jsonb_build_object('serialNumber',serial,'serialRegistryVersion'$old$,$new$  IF serial<>'' THEN result:=result||jsonb_build_object('serialNumber',serial,'serialRegistryVersion'$new$);
 definition:=replace(definition,$old$ PERFORM hft_phase1_inventory.assert_leaf_v1(he,hw,loc);
 IF absent_count THEN
  IF im.control_type<>'BATCH' OR lot='' OR serial<>'' THEN RAISE EXCEPTION 'HF133_ITEM_UOM_VERSION_TRACKING_DENIED'; END IF;
  -- An absence observation cannot overwrite a balance, custody, or other condition at this identity. Any intervening account creation invalidates it.
  IF EXISTS(SELECT 1 FROM hft.stock_account WHERE (legal_entity_id,site_id,warehouse_id,item_code,product_version_code,location_key,batch_key,serial_key)=(he,hs,hw,code,selected_version,loc,lot,''))
  THEN RAISE EXCEPTION 'HF133_COUNT_STALE' USING ERRCODE='23505'; END IF;
  IF action='RECONCILE_COUNT' THEN
   INSERT INTO hft.stock_account(legal_entity_id,site_id,warehouse_id,item_code,product_version_code,location_key,batch_key,serial_key,condition,account_kind,custodian_employee_id)
   VALUES(he,hs,hw,code,selected_version,loc,lot,'','GOOD','AVAILABLE','') RETURNING * INTO chosen;
   IF chosen.qty_micro<>0 OR chosen.version<>0 OR chosen.reserved_micro<>0 THEN RAISE EXCEPTION 'HF133_COUNT_REFERENCE_DENIED'; END IF;
  END IF;
 END IF;
 IF movement_details$old$,$new$ PERFORM hft_phase1_inventory.assert_leaf_v1(he,hw,loc);
 IF movement_details$new$);
 definition:=replace(definition,$old$  loc:=chosen.location_key;selected_version:=chosen.product_version_code;lot:=chosen.batch_key;serial:=chosen.serial_key;
  END IF;
 END IF;
 PERFORM pg_advisory_xact_lock$old$,$new$  loc:=chosen.location_key;selected_version:=chosen.product_version_code;lot:=chosen.batch_key;serial:=chosen.serial_key;
 END IF;
 PERFORM pg_advisory_xact_lock$new$);
 definition:=replace(definition,$old$  IF NOT absent_count THEN
  SELECT * INTO chosen FROM hft.stock_account WHERE id=source_id FOR UPDATE;
  IF NOT FOUND OR$old$,$new$  SELECT * INTO chosen FROM hft.stock_account WHERE id=source_id FOR UPDATE;
  IF NOT FOUND OR$new$);
 definition:=replace(definition,$old$   IF observation.payload ? 'countEvidence' THEN
    absent_count:=true;count_evidence:=observation.payload->>'countEvidence';
    IF observation.result->>'referenceMicro' IS DISTINCT FROM '0' OR observation.result->>'missingAccount' IS DISTINCT FROM 'true'
     OR observation.result->>'accountId' IS NOT NULL OR observation.result->>'observedMicro' IS DISTINCT FROM observation.result->>'varianceMicro'
     OR observation.result->>'varianceMicro' IS NULL OR observation.result->>'varianceMicro'!~'^[1-9][0-9]{0,18}$'
    THEN RAISE EXCEPTION 'HF133_COUNT_REFERENCE_DENIED'; END IF;
    loc:=observation.payload->>'locationId';selected_version:=observation.payload->>'productVersion';lot:=observation.payload->>'batch';serial:='';uom:=observation.result->>'uom';
    delta:=(observation.result->>'varianceMicro')::bigint;qty:=delta;
   ELSE source_id:=(observation.result->>'accountId')::uuid; END IF;
  ELSE source_id$old$,$new$   source_id:=(observation.result->>'accountId')::uuid;
  ELSE source_id$new$);
 definition:=replace(definition,$old$ ELSIF action='COUNT' AND p ? 'countEvidence' THEN
  IF NOT roles&&ARRAY['OWNER_ADMIN','STORES_IN_CHARGE'] THEN RAISE EXCEPTION 'HF133_ACTION_DENIED' USING ERRCODE='42501'; END IF;
  absent_count:=true;count_evidence:=p->>'countEvidence';loc:=p->>'locationId';selected_version:=p->>'productVersion';lot:=p->>'batch';serial:='';uom:=p->>'uom';
  IF count_evidence IS NULL OR length(btrim(count_evidence)) NOT BETWEEN 1 AND 500 OR count_evidence~'[[:cntrl:]]'
   OR p->>'quantityMicro' IS NULL OR p->>'quantityMicro'!~'^[1-9][0-9]{0,18}$'
   OR p ? 'serial' OR p ? 'sourceAccountId' OR p ? 'expectedVersion'
  THEN RAISE EXCEPTION 'HF133_COUNT_REFERENCE_DENIED'; END IF;
  qty:=(p->>'quantityMicro')::bigint;
  chosen.qty_micro:=0;chosen.version:=0;
 ELSIF action='OPENING' THEN
  loc:=p->>'locationId';$old$,$new$ ELSIF action='OPENING' THEN
  loc:=p->>'locationId';$new$);
 definition:=replace(definition,$old$ absent_count boolean:=false; count_evidence text;
 count_id uuid; cmd_id uuid;$old$,$new$ count_id uuid; cmd_id uuid;$new$);
 EXECUTE definition;
 IF NOT EXISTS(SELECT FROM pg_proc WHERE oid=fn AND pg_get_userbyid(proowner)=current_user AND prosecdef=true AND encode(sha256(convert_to(prosrc,'UTF8')),'hex')='6b16193f76fe89c47e590189f8ec83be35b34e971db30d512a23ba6055f0d379') THEN RAISE EXCEPTION 'V13013_READBACK_DENIED'; END IF;
END $patch$;
RESET ROLE;
DO $cleanup$ BEGIN
 IF session_user='hft_r1_retained_masters_np077_owner' THEN
  REVOKE hft_r1_phase1_inventory_owner FROM hft_r1_retained_masters_np077_owner GRANTED BY CURRENT_USER;
  IF pg_has_role(session_user,'hft_r1_phase1_inventory_owner','SET') THEN RAISE EXCEPTION 'V13013_ROLE_RESTORE'; END IF;
 END IF;
END $cleanup$;
COMMIT;
