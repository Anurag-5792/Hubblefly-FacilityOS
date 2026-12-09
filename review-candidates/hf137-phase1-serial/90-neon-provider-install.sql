-- HF137 provider installation wrapper; exact accepted source ccd953214022d3216a42d958cc355acea86c0b2d, SQL blob dc76594d8a9e741a2069b56d5a3f29ddce36d86e.
-- Owner-role transitions, temporary FK/trigger privileges, and atomic postflight only.
-- Existing runtime credentials and business records untouched.
BEGIN;

SET LOCAL lock_timeout='5s';

DO $target$
BEGIN
 IF current_database()<>'hft_r1_retained_masters_np077'
 OR (SELECT oid::text FROM pg_database WHERE datname=current_database())<>'16397'
 OR current_setting('server_version_num')<>'180007' OR pg_is_in_recovery()
 OR session_user<>'hft_r1_retained_masters_np077_owner'
 THEN RAISE EXCEPTION 'HF137_TARGET_DENIED'; END IF;
END $target$;

SELECT pg_advisory_xact_lock(1212568624,77);

DO $preflight$
BEGIN
 IF EXISTS(SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='hft_phase1_inventory' AND p.proname='assert_serial_state_v1')
 OR NOT EXISTS(SELECT 1 FROM pg_proc WHERE oid=to_regprocedure('hft_phase1_inventory.dispatch_v1(jsonb,jsonb)') AND encode(sha256(convert_to(prosrc,'UTF8')),'hex')='0ffd38a5c88de75dd70f95a6124f7283df3899096eaa34dd56863d95c91506fb')
 OR NOT EXISTS(SELECT 1 FROM pg_proc WHERE oid=to_regprocedure('hft_phase1_inventory.assert_seal_v1(uuid)') AND encode(sha256(convert_to(prosrc,'UTF8')),'hex')='60f88e89fe5627e5776aa8a8a8a4189b8fb0018720db60e80996c01c237691a1')
 OR NOT EXISTS(SELECT 1 FROM pg_proc WHERE oid=to_regprocedure('hft_phase1_inventory.assert_custody_source_v1(uuid)') AND encode(sha256(convert_to(prosrc,'UTF8')),'hex')='6071968afdb4a04312e382859729c1b9663505aa8c6ff46176ec7a674d6b6a17')
 OR NOT EXISTS(SELECT 1 FROM pg_proc WHERE oid=to_regprocedure('hft.verify_stock_entry_account_v2()') AND encode(sha256(convert_to(prosrc,'UTF8')),'hex')='ef49e8223d494a0f1802707588fd90c221e90a7fb1d10939403c58b7f5e68291')
 OR NOT EXISTS(SELECT 1 FROM pg_proc WHERE oid=to_regprocedure('hft.ops_a_assert_immutable_versioned_entry_v1()') AND encode(sha256(convert_to(prosrc,'UTF8')),'hex')='e9ef5447948ec5c4762f0e987d16a58ea6893501beff429228f784a807d415a3')
 OR EXISTS(SELECT 1 FROM hft.stock_command WHERE payload_contract_version<>'HFT_PHASE1_STOCK_V1')
 THEN RAISE EXCEPTION 'HF137_PREREQUISITES_DENIED'; END IF;
END $preflight$;

DO $provider_preflight$ BEGIN
 IF current_user<>session_user OR (SELECT count(*) FROM pg_auth_members m JOIN pg_roles r ON r.oid=m.roleid JOIN pg_roles g ON g.oid=m.grantor JOIN pg_roles u ON u.oid=m.member WHERE r.rolname IN('hft_engineering','hft_r1_phase1_inventory_owner') AND u.rolname=session_user AND g.rolname='cloud_admin' AND g.rolsuper AND m.admin_option AND NOT m.inherit_option AND NOT m.set_option)<>2
 OR EXISTS(SELECT 1 FROM pg_roles r WHERE r.rolname IN('hft_engineering','hft_r1_phase1_inventory_owner') AND (r.rolcanlogin OR r.rolinherit OR r.rolsuper OR r.rolcreaterole OR r.rolcreatedb OR r.rolreplication OR r.rolbypassrls OR pg_has_role(session_user,r.oid,'SET') OR pg_has_role(session_user,r.oid,'USAGE')))
 OR has_schema_privilege('hft_engineering','hft_phase1_inventory','USAGE,CREATE')
 OR EXISTS(SELECT 1 FROM pg_attribute a JOIN pg_class c ON c.oid=a.attrelid JOIN pg_namespace z ON z.oid=c.relnamespace WHERE z.nspname='hft_phase1_inventory' AND c.relname='operation' AND a.attname='request_id' AND has_column_privilege('hft_engineering',c.oid,a.attnum,'REFERENCES'))
 THEN RAISE EXCEPTION 'HF137_NEON_PROVIDER_PREFLIGHT_DENIED'; END IF; END $provider_preflight$;

GRANT hft_engineering,hft_r1_phase1_inventory_owner TO hft_r1_retained_masters_np077_owner WITH ADMIN FALSE, INHERIT FALSE, SET TRUE GRANTED BY CURRENT_USER;

SET LOCAL ROLE hft_r1_phase1_inventory_owner;

GRANT USAGE ON SCHEMA hft_phase1_inventory TO hft_engineering;

RESET ROLE;

SET LOCAL ROLE hft_engineering;

ALTER TABLE hft.serial_registry DROP CONSTRAINT serial_registry_state_check;

ALTER TABLE hft.serial_registry ADD CONSTRAINT serial_registry_state_check CHECK(state IN('AVAILABLE','CUSTODY','QUARANTINE','DAMAGED','MISSING'));

RESET ROLE;

SET LOCAL ROLE hft_r1_phase1_inventory_owner;

CREATE FUNCTION hft_phase1_inventory.assert_serial_state_v1(p_entity text,p_code text,p_serial text) RETURNS void LANGUAGE plpgsql VOLATILE SET search_path=pg_catalog,pg_temp AS $serialcheck$
DECLARE sr hft.serial_registry%ROWTYPE; physical hft.stock_account%ROWTYPE; total_qty numeric; positions bigint; outstanding numeric;
BEGIN
 IF p_serial IS NULL OR p_serial='' THEN RAISE EXCEPTION 'HF137_SERIAL_IDENTITY_DENIED'; END IF;
 SELECT * INTO sr FROM hft.serial_registry WHERE (legal_entity_id,item_code,serial_no)=(p_entity,p_code,p_serial);
 IF NOT FOUND THEN RAISE EXCEPTION 'HF137_SERIAL_NOT_REGISTERED'; END IF;
 IF EXISTS(SELECT 1 FROM hft.stock_account WHERE (legal_entity_id,item_code,serial_key)=(p_entity,p_code,p_serial) AND product_version_code<>sr.product_version_code)
 THEN RAISE EXCEPTION 'HF137_SERIAL_VERSION_DENIED'; END IF;
 SELECT coalesce(sum(qty_micro),0),count(*) FILTER(WHERE qty_micro>0) INTO total_qty,positions FROM hft.stock_account
 WHERE (legal_entity_id,item_code,serial_key)=(p_entity,p_code,p_serial);
 SELECT coalesce(sum(issued_micro::numeric-returned_micro),0) INTO outstanding FROM hft.employee_custody
 WHERE (legal_entity_id,item_code,serial_no)=(p_entity,p_code,p_serial);
 IF sr.state='MISSING' THEN
  IF total_qty<>0 OR positions<>0 OR outstanding<>0 OR sr.custodian_employee_id IS NOT NULL OR NOT EXISTS(
   SELECT 1 FROM hft.stock_command c JOIN hft_phase1_inventory.operation o ON o.command_uuid=c.id AND o.request_id=c.phase1_request_id
   JOIN hft.stock_command_seal s ON s.command_id=c.id
   WHERE (c.legal_entity_id,c.item_code,c.serial_no,c.product_version_code,c.warehouse_id)=(p_entity,p_code,p_serial,sr.product_version_code,sr.warehouse_id)
   AND c.kind='COUNT_ADJUSTMENT' AND c.payload_contract_version='HFT_PHASE1_STOCK_V1' AND o.action='RECONCILE_COUNT'
   AND o.result->>'serialDisposition'='MISSING' AND o.result->>'serialRegistryAfterVersion'=sr.version::text
   AND c.phase1_source_account_id IS NOT NULL AND c.phase1_destination_account_id IS NULL AND c.quantity_micro=1000000)
  THEN RAISE EXCEPTION 'HF137_MISSING_STATE_DENIED'; END IF;
  RETURN;
 END IF;
 IF total_qty<>1000000 OR positions<>1 THEN RAISE EXCEPTION 'HF137_SERIAL_POSITION_DENIED'; END IF;
 SELECT * INTO STRICT physical FROM hft.stock_account WHERE (legal_entity_id,item_code,serial_key)=(p_entity,p_code,p_serial) AND qty_micro>0;
 IF (sr.warehouse_id,sr.product_version_code,sr.state,coalesce(sr.custodian_employee_id,'')) IS DISTINCT FROM
 (physical.warehouse_id,physical.product_version_code,physical.account_kind,physical.custodian_employee_id)
 OR outstanding IS DISTINCT FROM (CASE WHEN sr.state='CUSTODY' THEN 1000000::numeric ELSE 0::numeric END)
 THEN RAISE EXCEPTION 'HF137_SERIAL_REGISTRY_RECONSTRUCTION_DENIED'; END IF;
END $serialcheck$;

CREATE FUNCTION hft_phase1_inventory.serial_state_gate_v1() RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $serialgate$
BEGIN
 IF TG_TABLE_SCHEMA<>'hft' THEN RAISE EXCEPTION 'HF137_SERIAL_TRIGGER_DENIED'; END IF;
 IF TG_TABLE_NAME='serial_registry' THEN
  PERFORM hft_phase1_inventory.assert_serial_state_v1(NEW.legal_entity_id,NEW.item_code,NEW.serial_no);
 ELSIF TG_TABLE_NAME='stock_account' THEN
  IF NEW.serial_key<>'' THEN PERFORM hft_phase1_inventory.assert_serial_state_v1(NEW.legal_entity_id,NEW.item_code,NEW.serial_key); END IF;
 ELSE RAISE EXCEPTION 'HF137_SERIAL_TRIGGER_DENIED'; END IF;
 RETURN NULL;
END $serialgate$;

CREATE FUNCTION hft_phase1_inventory.freeze_serial_identity_v1() RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $serialfreeze$
BEGIN
 IF TG_TABLE_SCHEMA<>'hft' OR TG_TABLE_NAME<>'serial_registry' OR TG_OP='DELETE' THEN RAISE EXCEPTION 'HF137_SERIAL_IDENTITY_IMMUTABLE'; END IF;
 IF (NEW.legal_entity_id,NEW.item_code,NEW.serial_no,NEW.product_version_code) IS DISTINCT FROM
 (OLD.legal_entity_id,OLD.item_code,OLD.serial_no,OLD.product_version_code)
 OR NEW.version<>OLD.version+1 OR (NEW.state,NEW.warehouse_id,NEW.custodian_employee_id) IS NOT DISTINCT FROM (OLD.state,OLD.warehouse_id,OLD.custodian_employee_id)
 THEN RAISE EXCEPTION 'HF137_SERIAL_IDENTITY_IMMUTABLE'; END IF;
 RETURN NEW;
END $serialfreeze$;

-- Verify existing direct facts before enabling the new integrity gates.
DO $existing$
DECLARE row_data record;
BEGIN
 FOR row_data IN SELECT legal_entity_id,item_code,serial_no FROM hft.serial_registry LOOP
  PERFORM hft_phase1_inventory.assert_serial_state_v1(row_data.legal_entity_id,row_data.item_code,row_data.serial_no);
 END LOOP;
 IF EXISTS(SELECT 1 FROM hft.stock_account sa WHERE sa.serial_key<>'' AND NOT EXISTS(SELECT 1 FROM hft.serial_registry sr WHERE (sr.legal_entity_id,sr.item_code,sr.serial_no)=(sa.legal_entity_id,sa.item_code,sa.serial_key)))
 THEN RAISE EXCEPTION 'HF137_ORPHAN_SERIAL_ACCOUNT_DENIED'; END IF;
END $existing$;

GRANT EXECUTE ON FUNCTION hft_phase1_inventory.serial_state_gate_v1() TO hft_engineering;

RESET ROLE;

SET LOCAL ROLE hft_engineering;

CREATE CONSTRAINT TRIGGER hf137_serial_registry_reconstruction AFTER INSERT OR UPDATE ON hft.serial_registry DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION hft_phase1_inventory.serial_state_gate_v1();

CREATE CONSTRAINT TRIGGER hf137_serial_account_reconstruction AFTER INSERT OR UPDATE ON hft.stock_account DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION hft_phase1_inventory.serial_state_gate_v1();

RESET ROLE;

SET LOCAL ROLE hft_r1_phase1_inventory_owner;

GRANT EXECUTE ON FUNCTION hft_phase1_inventory.freeze_serial_identity_v1() TO hft_engineering;

RESET ROLE;

SET LOCAL ROLE hft_engineering;

CREATE TRIGGER hf137_serial_identity BEFORE UPDATE OR DELETE ON hft.serial_registry FOR EACH ROW EXECUTE FUNCTION hft_phase1_inventory.freeze_serial_identity_v1();

ALTER TABLE hft.serial_registry ENABLE ALWAYS TRIGGER hf137_serial_identity;

RESET ROLE;

SET LOCAL ROLE hft_r1_phase1_inventory_owner;

CREATE OR REPLACE FUNCTION hft_phase1_inventory.assert_custody_source_v1(p_id uuid) RETURNS void LANGUAGE plpgsql VOLATILE SET search_path=pg_catalog,pg_temp AS $custodycheck$
DECLARE c hft.stock_command%ROWTYPE; orig hft.stock_command%ROWTYPE; mi hft.material_issue%ROWTYPE; il hft.material_issue_line%ROWTYPE;
 mr hft.material_return%ROWTYPE; rl hft.material_return_line%ROWTYPE; cu hft.employee_custody%ROWTYPE;
 op hft_phase1_inventory.operation%ROWTYPE; issue_op hft_phase1_inventory.operation%ROWTYPE;
 s hft.stock_command_seal%ROWTYPE; holder_account hft.stock_account%ROWTYPE;
 returned_total numeric; returned_count bigint; outstanding_total numeric;
BEGIN
 SELECT * INTO STRICT c FROM hft.stock_command WHERE id=p_id;
 IF c.payload_contract_version<>'HFT_PHASE1_STOCK_V1' OR c.kind NOT IN('ISSUE','RETURN') THEN RAISE EXCEPTION 'HF135_CUSTODY_SOURCE_DENIED'; END IF;
 SELECT * INTO STRICT op FROM hft_phase1_inventory.operation WHERE request_id=c.phase1_request_id AND command_uuid=c.id;
 SELECT * INTO STRICT s FROM hft.stock_command_seal WHERE command_id=c.id;
 IF c.kind='ISSUE' THEN orig:=c;
 ELSE
  SELECT * INTO STRICT mr FROM hft.material_return WHERE id::text=c.source_document_id;
  SELECT * INTO STRICT rl FROM hft.material_return_line WHERE return_id=mr.id AND source_action_key=c.source_action_key;
  SELECT * INTO STRICT orig FROM hft.stock_command WHERE legal_entity_id=c.legal_entity_id AND command_id=rl.original_issue_command_id;
 END IF;
 SELECT * INTO STRICT mi FROM hft.material_issue WHERE id::text=orig.source_document_id;
 SELECT * INTO STRICT il FROM hft.material_issue_line WHERE issue_id=mi.id AND source_action_key=orig.source_action_key;
 SELECT * INTO STRICT cu FROM hft.employee_custody WHERE issue_command_id=orig.id AND legal_entity_id=orig.legal_entity_id;
 SELECT * INTO STRICT issue_op FROM hft_phase1_inventory.operation WHERE request_id=orig.phase1_request_id AND command_uuid=orig.id AND action='ISSUE';
 SELECT * INTO STRICT holder_account FROM hft.stock_account WHERE id=orig.phase1_destination_account_id;
 IF orig.kind<>'ISSUE' OR orig.payload_contract_version<>'HFT_PHASE1_STOCK_V1'
 OR (orig.legal_entity_id,orig.site_id,orig.warehouse_id,orig.item_code,orig.product_version_code,orig.location_id,orig.batch_no,orig.serial_no)
 IS DISTINCT FROM (c.legal_entity_id,c.site_id,c.warehouse_id,c.item_code,c.product_version_code,c.location_id,c.batch_no,c.serial_no)
 OR mi.phase1_request_id IS DISTINCT FROM orig.phase1_request_id OR mi.status<>'ISSUED' OR mi.approved_by IS NOT NULL OR mi.prepared_by<>orig.actor_subject
 OR (mi.legal_entity_id,mi.warehouse_id,mi.employee_id) IS DISTINCT FROM (orig.legal_entity_id,orig.warehouse_id,cu.employee_id)
 OR mi.purpose IS DISTINCT FROM issue_op.payload->>'purpose' OR coalesce(mi.work_order_id,'') IS DISTINCT FROM issue_op.payload->>'workOrderId'
 OR issue_op.payload->>'employeeId' IS DISTINCT FROM cu.employee_id OR issue_op.payload->>'sourceAccountId' IS DISTINCT FROM orig.phase1_source_account_id::text
 OR issue_op.payload->>'quantityMicro' IS DISTINCT FROM orig.quantity_micro::text OR issue_op.result->>'employeeId' IS DISTINCT FROM cu.employee_id
 OR (SELECT count(*) FROM hft.material_issue_line WHERE issue_id=mi.id)<>1
 OR (il.legal_entity_id,il.warehouse_id,il.item_code,il.location_id,il.batch_no,il.serial_no) IS DISTINCT FROM
 (orig.legal_entity_id,orig.warehouse_id,orig.item_code,orig.location_id,orig.batch_no,orig.serial_no)
 OR il.authorized_micro<>orig.quantity_micro OR il.issued_micro<>orig.quantity_micro
 OR (cu.legal_entity_id,cu.warehouse_id,cu.item_code,cu.product_version_code,cu.location_id,cu.batch_no,cu.serial_no) IS DISTINCT FROM
 (orig.legal_entity_id,orig.warehouse_id,orig.item_code,orig.product_version_code,orig.location_id,orig.batch_no,orig.serial_no)
 OR cu.issued_micro<>orig.quantity_micro OR s.employee_id<>cu.employee_id
 OR (holder_account.legal_entity_id,holder_account.site_id,holder_account.warehouse_id,holder_account.item_code,holder_account.product_version_code,holder_account.location_key,holder_account.batch_key,holder_account.serial_key,holder_account.account_kind,holder_account.custodian_employee_id)
 IS DISTINCT FROM (orig.legal_entity_id,orig.site_id,orig.warehouse_id,orig.item_code,orig.product_version_code,orig.location_id,orig.batch_no,orig.serial_no,'CUSTODY',cu.employee_id)
 THEN RAISE EXCEPTION 'HF135_ISSUE_SOURCE_DENIED'; END IF;
 IF c.kind='ISSUE' THEN
  IF op.action<>'ISSUE' OR s.original_issue_command_id<>'' OR s.available_account_id<>orig.phase1_source_account_id
  OR c.phase1_source_account_id IS NULL OR c.phase1_destination_account_id IS NULL
  THEN RAISE EXCEPTION 'HF135_ISSUE_SEAL_DENIED'; END IF;
 ELSE
  IF op.action<>'RETURN' OR mr.phase1_request_id IS DISTINCT FROM c.phase1_request_id OR mr.issue_id<>mi.id OR mr.status<>'RETURNED'
  OR mr.accepted_by IS DISTINCT FROM c.actor_subject OR mr.condition IS DISTINCT FROM op.payload->>'condition'
  OR mr.evidence_reference IS DISTINCT FROM op.payload->>'inspectionNote' OR length(btrim(mr.evidence_reference)) NOT BETWEEN 1 AND 500
  OR (mr.legal_entity_id,mr.warehouse_id) IS DISTINCT FROM (c.legal_entity_id,c.warehouse_id)
  OR (SELECT count(*) FROM hft.material_return_line WHERE return_id=mr.id)<>1
  OR (rl.legal_entity_id,rl.warehouse_id,rl.item_code,rl.location_id,rl.batch_no,rl.serial_no) IS DISTINCT FROM
   (c.legal_entity_id,c.warehouse_id,c.item_code,c.location_id,c.batch_no,c.serial_no)
  OR rl.authorized_micro<>c.quantity_micro OR rl.returned_micro<>c.quantity_micro OR rl.original_issue_command_id<>orig.command_id
  OR op.payload->>'issueCommandId' IS DISTINCT FROM orig.command_id OR op.payload->>'quantityMicro' IS DISTINCT FROM c.quantity_micro::text
  OR op.result->>'originalIssueId' IS DISTINCT FROM orig.command_id OR op.result->>'employeeId' IS DISTINCT FROM cu.employee_id
  OR s.original_issue_command_id<>orig.command_id OR s.available_account_id<>orig.phase1_source_account_id
  OR c.phase1_source_account_id IS DISTINCT FROM orig.phase1_destination_account_id
  OR (mr.condition='GOOD' AND c.phase1_destination_account_id IS DISTINCT FROM orig.phase1_source_account_id)
  OR NOT EXISTS(SELECT 1 FROM hft.stock_account sa WHERE sa.id=c.phase1_destination_account_id AND sa.location_key=c.location_id
   AND sa.account_kind=CASE WHEN mr.condition='GOOD' THEN 'AVAILABLE' ELSE mr.condition END AND sa.condition=mr.condition AND sa.custodian_employee_id='')
  THEN RAISE EXCEPTION 'HF135_RETURN_SOURCE_DENIED'; END IF;
 END IF;
 SELECT coalesce(sum(rc.quantity_micro),0),count(*) INTO returned_total,returned_count
 FROM hft.material_return_line ret JOIN hft.material_return hd ON hd.id=ret.return_id
 JOIN hft.stock_command rc ON rc.source_document_id=hd.id::text AND rc.source_action_key=ret.source_action_key AND rc.kind='RETURN'
 WHERE ret.legal_entity_id=orig.legal_entity_id AND ret.original_issue_command_id=orig.command_id;
 IF cu.returned_micro::numeric<>returned_total OR cu.version<>returned_count OR returned_total>cu.issued_micro
 THEN RAISE EXCEPTION 'HF135_CUSTODY_RECONSTRUCTION_DENIED'; END IF;
 SELECT coalesce(sum(ec.issued_micro::numeric-ec.returned_micro),0) INTO outstanding_total
 FROM hft.employee_custody ec JOIN hft.stock_command ic ON ic.id=ec.issue_command_id
 WHERE ic.kind='ISSUE' AND ic.phase1_destination_account_id=holder_account.id;
 IF holder_account.qty_micro::numeric<>outstanding_total OR holder_account.reserved_micro<>0
 THEN RAISE EXCEPTION 'HF135_CUSTODY_BALANCE_DENIED'; END IF;
 IF c.serial_no<>'' THEN PERFORM hft_phase1_inventory.assert_serial_state_v1(c.legal_entity_id,c.item_code,c.serial_no); END IF;
END $custodycheck$;

CREATE OR REPLACE FUNCTION hft_phase1_inventory.assert_seal_v1(p_id uuid) RETURNS void LANGUAGE plpgsql VOLATILE SET search_path=pg_catalog,pg_temp AS $directseal$
DECLARE c hft.stock_command%ROWTYPE; s hft.stock_command_seal%ROWTYPE;
 o hft_phase1_inventory.operation%ROWTYPE; audit hft.audit_outbox%ROWTYPE; sealed_result jsonb;
 before_qty numeric; after_qty numeric; leg record; movement_digest text; expected_account uuid; expected_location text; expected_bucket text; holder text; available_historic numeric; serial_obs hft_phase1_inventory.operation%ROWTYPE; serial_expected_state text;
BEGIN
 SELECT * INTO STRICT c FROM hft.stock_command WHERE id=p_id;
 IF c.payload_contract_version<>'HFT_PHASE1_STOCK_V1' THEN RAISE EXCEPTION 'HF133_SEAL_CONTRACT_DENIED'; END IF;
 SELECT * INTO STRICT o FROM hft_phase1_inventory.operation WHERE request_id=c.phase1_request_id AND command_uuid=p_id;
 SELECT * INTO STRICT s FROM hft.stock_command_seal WHERE command_id=p_id;
 SELECT * INTO STRICT audit FROM hft.audit_outbox WHERE command_id=p_id;
 SELECT x.result INTO STRICT sealed_result FROM hft.stock_command_outcome x WHERE command_id=p_id AND committed_by=c.actor_subject;
 IF o.actor_subject<>c.actor_subject OR (o.host_entity,o.host_site,o.host_warehouse)<>(c.legal_entity_id,c.site_id,c.warehouse_id)
 OR o.payload_sha256<>c.payload_sha256 OR o.payload_sha256<>encode(sha256(convert_to(o.payload::text,'UTF8')),'hex')
 OR o.payload->>'requestId' IS DISTINCT FROM c.command_id OR o.payload->>'code' IS DISTINCT FROM c.item_code
 OR sealed_result IS DISTINCT FROM o.result OR sealed_result->>'commandId' IS DISTINCT FROM c.command_id
 OR sealed_result->>'requestId' IS DISTINCT FROM c.phase1_request_id::text OR sealed_result->>'authorizationMode' IS DISTINCT FROM 'PHASE1_DIRECT'
 OR sealed_result->>'productVersion' IS DISTINCT FROM c.product_version_code OR sealed_result->>'quantityMicro' IS DISTINCT FROM c.quantity_micro::text
 OR s.quantity_micro<>c.quantity_micro OR s.product_version_code<>c.product_version_code OR s.sealed_by<>c.actor_subject OR (c.kind NOT IN('ISSUE','RETURN') AND (s.employee_id<>'' OR s.original_issue_command_id<>''))
 OR audit.canonical_event IS DISTINCT FROM jsonb_build_object('schema','HFT_PHASE1_STOCK_EVENT_V1','actor',c.actor_subject,'homeEntity',o.home_entity,'employeeId',o.employee_id,'personId',o.person_id,'sessionId',o.session_id,'payloadSha256',o.payload_sha256,'result',sealed_result)
 OR audit.canonical_text::jsonb IS DISTINCT FROM audit.canonical_event
 OR audit.canonical_sha256<>encode(sha256(convert_to(audit.canonical_text,'UTF8')),'hex')
 OR s.audit_sha256<>audit.canonical_sha256 OR s.outcome_sha256<>encode(sha256(convert_to(sealed_result::text,'UTF8')),'hex')
 THEN RAISE EXCEPTION 'HF133_SEAL_PROVENANCE_DENIED'; END IF;
 IF (SELECT count(*) FROM hft.stock_entry WHERE command_id=p_id)<>2 OR
 (SELECT count(*) FROM hft.stock_entry WHERE command_id=p_id AND qty_delta_micro=-c.quantity_micro AND account_id IS NOT DISTINCT FROM c.phase1_source_account_id)<>1 OR
 (SELECT count(*) FROM hft.stock_entry WHERE command_id=p_id AND qty_delta_micro=c.quantity_micro AND account_id IS NOT DISTINCT FROM c.phase1_destination_account_id)<>1
 THEN RAISE EXCEPTION 'HF133_SEAL_MOVEMENT_SHAPE_DENIED'; END IF;
 holder:=s.employee_id;
 FOR leg IN SELECT en.*,acct.location_key,acct.account_kind,acct.condition,acct.custodian_employee_id,acct.legal_entity_id,acct.site_id,acct.warehouse_id,acct.item_code,acct.batch_key,acct.serial_key,acct.product_version_code AS account_product_version
 FROM hft.stock_entry en LEFT JOIN hft.stock_account acct ON acct.id=en.account_id WHERE en.command_id=p_id ORDER BY en.id LOOP
  expected_bucket:=CASE WHEN leg.account_id IS NULL THEN 'EXTERNAL'
   WHEN c.kind='ISSUE' AND leg.qty_delta_micro>0 OR c.kind='RETURN' AND leg.qty_delta_micro<0 THEN 'CUSTODY'
   WHEN c.kind='RETURN' AND leg.qty_delta_micro>0 AND o.payload->>'condition'<>'GOOD' THEN o.payload->>'condition' ELSE 'AVAILABLE' END;
  IF leg.product_version_code<>c.product_version_code OR COALESCE(leg.batch_no,'')<>c.batch_no OR COALESCE(leg.serial_no,'')<>c.serial_no OR COALESCE(leg.employee_id,'')<>holder OR leg.bucket<>expected_bucket THEN RAISE EXCEPTION 'HF133_SEAL_ENTRY_DENIED'; END IF;
  IF leg.account_id IS NULL THEN
   IF leg.bucket<>'EXTERNAL' OR leg.account_before_version IS NOT NULL OR leg.account_after_version IS NOT NULL THEN RAISE EXCEPTION 'HF133_SEAL_EXTERNAL_DENIED'; END IF;
  ELSE
   IF leg.account_kind<>expected_bucket OR leg.condition<>(CASE WHEN expected_bucket IN('DAMAGED','QUARANTINE') THEN expected_bucket ELSE 'GOOD' END) OR leg.custodian_employee_id<>(CASE WHEN expected_bucket='CUSTODY' THEN holder ELSE '' END)
    OR (leg.legal_entity_id,leg.site_id,leg.warehouse_id,leg.item_code,leg.account_product_version,leg.batch_key,leg.serial_key)
     IS DISTINCT FROM (c.legal_entity_id,
       CASE WHEN leg.qty_delta_micro>0 THEN coalesce(c.phase1_destination_site_id,c.site_id) ELSE c.site_id END,
       CASE WHEN leg.qty_delta_micro>0 THEN coalesce(c.phase1_destination_warehouse_id,c.warehouse_id) ELSE c.warehouse_id END,
       c.item_code,c.product_version_code,c.batch_no,c.serial_no)
    OR leg.account_before_version IS NULL OR leg.account_after_version IS DISTINCT FROM leg.account_before_version+1
   THEN RAISE EXCEPTION 'HF133_SEAL_ACCOUNT_DENIED'; END IF;
   SELECT COALESCE(sum(qty_delta_micro),0) INTO before_qty FROM hft.stock_entry WHERE account_id=leg.account_id AND account_after_version<=leg.account_before_version;
   after_qty:=before_qty+leg.qty_delta_micro;
   IF before_qty<0 OR after_qty<0 OR NOT EXISTS(SELECT 1 FROM jsonb_array_elements(sealed_result->'movements') mv WHERE
     mv->>'accountId'=leg.account_id::text AND mv->>'entryId'=leg.id::text AND mv->>'location'=leg.location_key AND mv->>'bucket'=leg.bucket
     AND (c.phase1_destination_warehouse_id IS NULL OR (mv->>'siteId',mv->>'warehouseId')=(leg.site_id,leg.warehouse_id))
     AND mv->>'deltaMicro'=leg.qty_delta_micro::text AND mv->>'beforeVersion'=leg.account_before_version::text
     AND mv->>'afterVersion'=leg.account_after_version::text AND mv->>'beforeMicro'=before_qty::text AND mv->>'afterMicro'=after_qty::text)
   THEN RAISE EXCEPTION 'HF133_SEAL_HISTORIC_BALANCE_DENIED'; END IF;
  END IF;
 END LOOP;
 IF jsonb_typeof(sealed_result->'movements') IS DISTINCT FROM 'array' OR jsonb_array_length(sealed_result->'movements')<>2
 OR EXISTS(SELECT 1 FROM hft.stock_entry en WHERE en.command_id=p_id AND en.account_id IS NULL AND NOT EXISTS(
 SELECT 1 FROM jsonb_array_elements(sealed_result->'movements') mv WHERE mv->>'entryId'=en.id::text AND mv->>'bucket'='EXTERNAL' AND mv->>'deltaMicro'=en.qty_delta_micro::text AND mv->>'accountId' IS NULL))
 THEN RAISE EXCEPTION 'HF133_SEAL_RESULT_DENIED'; END IF;
 expected_account:=COALESCE(c.phase1_source_account_id,c.phase1_destination_account_id);
 IF c.kind='RETURN' THEN
  expected_account:=s.available_account_id;
  SELECT coalesce(sum(qty_delta_micro),0) INTO available_historic FROM hft.stock_entry WHERE account_id=expected_account AND account_after_version<=s.available_after_version;
  IF sealed_result->>'availableAccountId' IS DISTINCT FROM expected_account::text OR sealed_result->>'availableAfterMicro' IS DISTINCT FROM s.available_after_micro::text
  OR sealed_result->>'availableAfterVersion' IS DISTINCT FROM s.available_after_version::text OR available_historic<>s.available_after_micro
  OR NOT EXISTS(SELECT 1 FROM hft.stock_account WHERE id=expected_account AND account_kind='AVAILABLE' AND condition='GOOD' AND location_key=c.location_id AND product_version_code=c.product_version_code)
  THEN RAISE EXCEPTION 'HF135_RETURN_AVAILABLE_SEAL_DENIED'; END IF;
 ELSIF s.available_account_id<>expected_account OR NOT EXISTS(SELECT 1 FROM jsonb_array_elements(sealed_result->'movements') mv WHERE mv->>'accountId'=expected_account::text AND mv->>'afterMicro'=s.available_after_micro::text AND mv->>'afterVersion'=s.available_after_version::text)
 THEN RAISE EXCEPTION 'HF133_SEAL_AVAILABLE_DENIED'; END IF;
 IF c.kind='OPENING' THEN
  IF o.action<>'OPENING' OR c.phase1_source_account_id IS NOT NULL OR c.phase1_destination_account_id IS NULL OR NOT EXISTS(
   SELECT 1 FROM hft.opening_count_session os JOIN hft.opening_count_line ol ON ol.session_id=os.id JOIN hft.stock_account sa ON sa.id=c.phase1_destination_account_id
   WHERE os.id::text=c.source_document_id AND os.legal_entity_id=c.legal_entity_id AND os.warehouse_id=c.warehouse_id AND os.status='POSTED' AND os.counted_by=c.actor_subject
   AND os.stock_epoch='PHASE1-'||o.request_id::text AND os.reviewed_by IS NULL AND os.approved_by IS NULL AND ol.line_no=1 AND ol.item_code=c.item_code AND ol.counted_micro=c.quantity_micro AND ol.variance_micro=c.quantity_micro
   AND ol.inventory_state='LOOSE' AND ol.location_key=c.location_id AND ol.location_key=sa.location_key AND ol.batch_key=c.batch_no AND ol.serial_key=c.serial_no
   AND o.payload->>'locationId'=ol.location_key AND o.payload->>'productVersion'=c.product_version_code)
  THEN RAISE EXCEPTION 'HF133_OPENING_SOURCE_DENIED'; END IF;
 ELSIF c.kind='TRANSFER' THEN
  SELECT location_key INTO expected_location FROM hft.stock_account WHERE id=c.phase1_destination_account_id;
  IF o.action IS DISTINCT FROM (CASE WHEN c.phase1_destination_warehouse_id IS NULL THEN 'TRANSFER' ELSE 'WAREHOUSE_TRANSFER' END) OR c.source_document_id<>o.request_id::text OR c.phase1_source_account_id IS NULL OR c.phase1_destination_account_id IS NULL
   OR o.payload->>'sourceAccountId' IS DISTINCT FROM c.phase1_source_account_id::text OR o.payload->>'destinationLocation' IS DISTINCT FROM expected_location
   OR (c.phase1_destination_warehouse_id IS NULL AND c.location_id=expected_location)
   OR (c.phase1_destination_warehouse_id IS NOT NULL AND (
     o.payload->>'destinationSiteId' IS DISTINCT FROM c.phase1_destination_site_id OR o.payload->>'destinationWarehouseId' IS DISTINCT FROM c.phase1_destination_warehouse_id
     OR sealed_result->>'destinationSiteId' IS DISTINCT FROM c.phase1_destination_site_id OR sealed_result->>'destinationWarehouseId' IS DISTINCT FROM c.phase1_destination_warehouse_id
     OR NOT EXISTS(SELECT 1 FROM hft.stock_account sa WHERE sa.id=c.phase1_destination_account_id AND (sa.legal_entity_id,sa.site_id,sa.warehouse_id,sa.location_key)=(c.legal_entity_id,c.phase1_destination_site_id,c.phase1_destination_warehouse_id,expected_location))))
   OR NOT EXISTS(SELECT 1 FROM hft.stock_account WHERE id=c.phase1_source_account_id AND location_key=c.location_id)
  THEN RAISE EXCEPTION 'HF133_TRANSFER_SOURCE_DENIED'; END IF;
 ELSIF c.kind IN('ISSUE','RETURN') THEN
  PERFORM hft_phase1_inventory.assert_custody_source_v1(c.id);
 ELSIF c.kind='RECEIVE' THEN
  IF o.action<>'RECEIVE' OR c.phase1_source_account_id IS NOT NULL OR c.phase1_destination_account_id IS NULL THEN RAISE EXCEPTION 'HF134_RECEIVE_SEAL_DENIED'; END IF;
  PERFORM hft_phase1_inventory.assert_receipt_source_v1(c.source_document_id::uuid,c.source_line_no);
 ELSE
  IF c.kind<>'COUNT_ADJUSTMENT' OR o.action<>'RECONCILE_COUNT' OR c.source_document_id IS DISTINCT FROM o.count_request_id::text OR NOT EXISTS(
   SELECT 1 FROM hft_phase1_inventory.operation obs WHERE obs.request_id=o.count_request_id AND obs.action='COUNT'
   AND (obs.host_entity,obs.host_site,obs.host_warehouse)=(o.host_entity,o.host_site,o.host_warehouse)
   AND obs.result->>'code'=c.item_code AND obs.result->>'productVersion'=c.product_version_code
   AND obs.result->>'accountId'=expected_account::text AND abs((obs.result->>'varianceMicro')::numeric)=c.quantity_micro
   AND ((obs.result->>'varianceMicro')::numeric>0)=(c.phase1_source_account_id IS NULL)
   AND EXISTS(SELECT 1 FROM jsonb_array_elements(sealed_result->'movements') mv WHERE mv->>'accountId'=expected_account::text
    AND mv->>'beforeVersion'=obs.result->>'accountVersion' AND mv->>'beforeMicro'=obs.result->>'referenceMicro'))
  THEN RAISE EXCEPTION 'HF133_COUNT_SOURCE_DENIED'; END IF;
  IF c.serial_no<>'' THEN
   SELECT * INTO STRICT serial_obs FROM hft_phase1_inventory.operation WHERE request_id=o.count_request_id;
   serial_expected_state:=CASE WHEN c.phase1_source_account_id IS NOT NULL THEN 'AVAILABLE' ELSE 'MISSING' END;
   IF c.quantity_micro<>1000000 OR serial_obs.result->>'serialNumber' IS DISTINCT FROM c.serial_no
    OR serial_obs.result->>'serialRegistryWarehouseId' IS DISTINCT FROM c.warehouse_id
    OR serial_obs.result->>'serialRegistryState' IS DISTINCT FROM serial_expected_state
    OR serial_obs.result->>'serialRegistryVersion' IS NULL OR serial_obs.result->>'serialRegistryVersion'!~'^(0|[1-9][0-9]{0,18})$'
    OR sealed_result->>'serialRegistryBeforeVersion' IS DISTINCT FROM serial_obs.result->>'serialRegistryVersion'
    OR sealed_result->>'serialRegistryAfterVersion' IS DISTINCT FROM ((serial_obs.result->>'serialRegistryVersion')::bigint+1)::text
    OR sealed_result->>'serialNumber' IS DISTINCT FROM c.serial_no
    OR sealed_result->>'serialDisposition' IS DISTINCT FROM (CASE WHEN serial_expected_state='AVAILABLE' THEN 'MISSING' ELSE 'RESTORED' END)
   THEN RAISE EXCEPTION 'HF137_SERIAL_COUNT_SEAL_DENIED'; END IF;
  END IF;
 END IF;
 IF c.serial_no<>'' THEN PERFORM hft_phase1_inventory.assert_serial_state_v1(c.legal_entity_id,c.item_code,c.serial_no); END IF;
 SELECT encode(sha256(convert_to(COALESCE(string_agg(en.id::text||'/'||en.bucket||'/'||COALESCE(en.account_id::text,'-')||'/'||en.qty_delta_micro::text||'/'||COALESCE(en.employee_id,'')||'/'||COALESCE(en.batch_no,'')||'/'||COALESCE(en.serial_no,''),E'\n' ORDER BY en.id),''),'UTF8')),'hex')
 INTO movement_digest FROM hft.stock_entry en WHERE en.command_id=p_id;
 IF movement_digest<>s.movement_sha256 THEN RAISE EXCEPTION 'HF133_MOVEMENT_DIGEST_DENIED'; END IF;
END $directseal$;

CREATE OR REPLACE FUNCTION hft_phase1_inventory.dispatch_v1(a jsonb,p jsonb) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER VOLATILE SET search_path=pg_catalog,pg_temp AS $dispatch$
DECLARE
 e text:=a->>'legalEntityId'; emp text:=a->>'employeeId'; sub text:=a->>'subject'; person text:=a->>'personId'; site text:=a->>'siteId';
 he text:=p->>'hostEntity'; hs text:=p->>'hostSite'; hw text:=p->>'hostWarehouse'; action text:=p->>'action'; code text:=p->>'code';
 ctx jsonb; roles text[]; scope_rows jsonb; rows jsonb; now_at timestamptz:=clock_timestamp();
 req uuid; payload_digest text; previous hft_phase1_inventory.operation%ROWTYPE; observation hft_phase1_inventory.operation%ROWTYPE;
 count_id uuid; cmd_id uuid; doc_id uuid; outbox_id uuid; source_id uuid; dest_id uuid;
 source hft.stock_account%ROWTYPE; dest hft.stock_account%ROWTYPE; chosen hft.stock_account%ROWTYPE;
 im hft.item%ROWTYPE; selected_version text; lot text; serial text; loc text; dest_loc text; uom text; qty bigint; delta bigint; observed bigint;
 stock_kind text; source_doc text; source_action text:='1'; result jsonb; movements jsonb; audit_event jsonb; audit_text text;
 movement_digest text; read_only boolean; f text; affected integer;
 inv hft.supplier_invoice%ROWTYPE; il hft.supplier_invoice_line%ROWTYPE; gr hft.grn%ROWTYPE; invoice_op hft_phase1_inventory.operation%ROWTYPE;
 invoice_id uuid; invoice_line_id uuid; receipt_id uuid; receipt_line integer; invoice_date_value date; delivered bigint; qc_note text;
 orig hft.stock_command%ROWTYPE; cu hft.employee_custody%ROWTYPE; issue_doc hft.material_issue%ROWTYPE;
 holder text:=''; original_issue text:=''; return_condition text:='GOOD'; target_bucket text:='AVAILABLE'; target_condition text:='GOOD'; target_holder text:='';
 dest_site text:=hs;dest_warehouse text:=hw;dest_roles text[]; cross_transfer boolean:=false;
 serial_record hft.serial_registry%ROWTYPE;serial_disposition text;serial_after_version bigint;
BEGIN
 IF session_user<>'hft_r1_phase1_inventory_np_login' OR current_setting('session_replication_role')<>'origin'
 OR jsonb_typeof(a) IS DISTINCT FROM 'object' OR jsonb_typeof(p) IS DISTINCT FROM 'object'
 OR (SELECT count(*) FROM jsonb_object_keys(a))<>9 OR action IS NULL
 THEN RAISE EXCEPTION 'HF133_TRANSPORT_DENIED' USING ERRCODE='42501'; END IF;
 FOREACH f IN ARRAY ARRAY['legalEntityId','employeeId','subject','personId','siteId','employeeVersion','loginVersion','sessionId','expiresAt'] LOOP
  IF jsonb_typeof(a->f) IS DISTINCT FROM 'string' THEN RAISE EXCEPTION 'HF133_TRANSPORT_DENIED'; END IF;
 END LOOP;
 IF a->>'expiresAt'!~'^[0-9]{1,12}$' OR (a->>'expiresAt')::bigint<=extract(epoch FROM clock_timestamp()) OR (a->>'expiresAt')::bigint>extract(epoch FROM clock_timestamp())+630
 OR a->>'employeeVersion'!~'^[1-9][0-9]{0,15}$' OR a->>'loginVersion'!~'^[1-9][0-9]{0,15}$'
 THEN RAISE EXCEPTION 'HF133_SESSION_DENIED' USING ERRCODE='42501'; END IF;
 read_only:=action IN('CONTEXT','CATALOG','BALANCES','HISTORY','RECONCILE','INVOICES','CUSTODY');
 IF NOT EXISTS(SELECT 1 FROM pg_locks WHERE locktype='advisory' AND pid=pg_backend_pid() AND database=(SELECT oid FROM pg_database WHERE datname=current_database())
 AND classid=1212568624::oid AND objid=77::oid AND objsubid=2 AND granted AND mode=CASE WHEN read_only THEN 'ShareLock' ELSE 'ExclusiveLock' END)
 OR (read_only AND (current_setting('transaction_read_only')<>'on' OR current_setting('transaction_isolation')<>'repeatable read'))
 OR (NOT read_only AND (current_setting('transaction_read_only')<>'off' OR current_setting('transaction_isolation')<>'serializable'))
 THEN RAISE EXCEPTION 'HF133_TRANSACTION_FENCE_DENIED' USING ERRCODE='42501'; END IF;
 ctx:=hft_employee_login.employee_login_context_v1(e,emp,sub,person,(a->>'loginVersion')::bigint,(a->>'employeeVersion')::bigint);
 IF ctx->>'siteId' IS DISTINCT FROM site THEN RAISE EXCEPTION 'HF133_IDENTITY_DENIED' USING ERRCODE='42501'; END IF;
 WITH candidates AS (
 SELECT e AS entity,site AS site_id,x->'scope'->>'warehouseId' AS warehouse,role
 FROM jsonb_array_elements(ctx->'assignments') x CROSS JOIN LATERAL jsonb_array_elements(x->'periods') per CROSS JOIN LATERAL jsonb_array_elements_text(per->'roles') role
 WHERE x->'scope'->>'legalEntityId'=e AND x->'scope'->>'siteId'=site
 AND (per->>'from')::timestamptz<=now_at AND (per->>'to' IS NULL OR (per->>'to')::timestamptz>now_at)
 UNION ALL
 SELECT host_entity,host_site,host_warehouse,ordinary_role FROM hft_phase1.host_assignment WHERE home_entity=e AND employee_id=emp AND active
 ), allowed AS (
 SELECT c.entity,c.site_id,c.warehouse,array_agg(DISTINCT c.role ORDER BY c.role) AS roles FROM candidates c
 JOIN hft_app_roles.scope_lock sl ON (sl.legal_entity_id,sl.site_id,sl.warehouse_id)=(c.entity,c.site_id,c.warehouse)
 JOIN hft.warehouse w ON (w.legal_entity_id,w.site_id,w.warehouse_id)=(c.entity,c.site_id,c.warehouse)
 JOIN hft.legal_entity le ON le.id=c.entity JOIN hft.site st ON (st.legal_entity_id,st.id)=(c.entity,c.site_id)
 WHERE w.active AND le.active AND st.active AND c.role IN('OWNER_ADMIN','STORES_OPERATOR','STORES_IN_CHARGE','STORES_CHECKER','QC_INSPECTOR','PROCUREMENT','INVENTORY_AUDITOR','VIEWER')
 GROUP BY c.entity,c.site_id,c.warehouse
 )
 SELECT COALESCE(jsonb_agg(jsonb_build_object('legalEntityId',entity,'siteId',site_id,'warehouseId',allowed.warehouse,'roles',allowed.roles) ORDER BY allowed.entity,allowed.site_id,allowed.warehouse),'[]'::jsonb)
 INTO scope_rows FROM allowed;
 IF action='CONTEXT' THEN RETURN jsonb_build_object('state','CONTEXT_VERIFIED','scopes',scope_rows); END IF;
 SELECT ARRAY(SELECT jsonb_array_elements_text(sc->'roles')) INTO roles FROM jsonb_array_elements(scope_rows) sc
 WHERE sc->>'legalEntityId'=he AND sc->>'siteId'=hs AND sc->>'warehouseId'=hw;
 IF roles IS NULL OR cardinality(roles)=0 THEN RAISE EXCEPTION 'HF133_SCOPE_DENIED' USING ERRCODE='42501'; END IF;
 IF action IN('OPENING','TRANSFER','WAREHOUSE_TRANSFER','RECONCILE_COUNT') AND NOT roles&&ARRAY['OWNER_ADMIN','STORES_IN_CHARGE']
 OR action='INVOICE_LINE' AND NOT roles&&ARRAY['OWNER_ADMIN','STORES_IN_CHARGE','PROCUREMENT']
 OR action IN('RECEIVE','ISSUE','RETURN') AND NOT roles&&ARRAY['OWNER_ADMIN','STORES_IN_CHARGE','STORES_OPERATOR']
 OR action='COUNT' AND NOT roles&&ARRAY['OWNER_ADMIN','STORES_IN_CHARGE','STORES_OPERATOR','STORES_CHECKER','INVENTORY_AUDITOR']
 THEN RAISE EXCEPTION 'HF133_ACTION_DENIED' USING ERRCODE='42501'; END IF;
 IF action='WAREHOUSE_TRANSFER' THEN
  cross_transfer:=true;dest_site:=p->>'destinationSiteId';dest_warehouse:=p->>'destinationWarehouseId';
  IF dest_site IS NULL OR dest_warehouse IS NULL OR dest_warehouse=hw THEN RAISE EXCEPTION 'HF136_DESTINATION_SCOPE_DENIED' USING ERRCODE='42501'; END IF;
  SELECT ARRAY(SELECT jsonb_array_elements_text(sc->'roles')) INTO dest_roles FROM jsonb_array_elements(scope_rows) sc
  WHERE sc->>'legalEntityId'=he AND sc->>'siteId'=dest_site AND sc->>'warehouseId'=dest_warehouse;
  IF dest_roles IS NULL OR NOT dest_roles&&ARRAY['OWNER_ADMIN','STORES_IN_CHARGE'] THEN RAISE EXCEPTION 'HF136_DESTINATION_SCOPE_DENIED' USING ERRCODE='42501'; END IF;
 END IF;
 IF action='CATALOG' THEN
  SELECT COALESCE(jsonb_agg(to_jsonb(x)),'[]'::jsonb) INTO rows FROM (
   SELECT i.item_code AS code,i.description,i.uom,i.control_type AS tracking,v.version_code AS "productVersion"
   FROM hft.item i JOIN hft.item_version_catalog v USING(legal_entity_id,item_code)
   WHERE i.legal_entity_id=he AND i.active AND v.state='ACTIVE' AND position(lower(COALESCE(p->>'query','')) IN lower(i.item_code||' '||COALESCE(i.description,'')))>0
   ORDER BY i.item_code,v.version_code LIMIT 101) x;
  RETURN jsonb_build_object('state','CATALOG_VERIFIED','items',rows,'locations',(SELECT COALESCE(jsonb_agg(to_jsonb(l) ORDER BY l."locationId"),'[]'::jsonb) FROM (
   SELECT location_id AS "locationId",parent_location_id AS "parentId" FROM hft.location ll WHERE ll.legal_entity_id=he AND ll.warehouse_id=hw AND ll.active
   AND NOT EXISTS(SELECT 1 FROM hft.location child WHERE child.legal_entity_id=he AND child.warehouse_id=hw AND child.parent_location_id=ll.location_id)
   ORDER BY location_id LIMIT 1001) l),'suppliers',(SELECT COALESCE(jsonb_agg(to_jsonb(su) ORDER BY su.code),'[]'::jsonb) FROM (SELECT supplier_id AS code,legal_name AS name FROM hft.supplier WHERE legal_entity_id=he AND active ORDER BY supplier_id LIMIT 1001) su),'recipients',CASE WHEN roles&&ARRAY['OWNER_ADMIN','STORES_IN_CHARGE','STORES_OPERATOR'] THEN (SELECT coalesce(jsonb_agg(to_jsonb(em) ORDER BY em.code),'[]'::jsonb) FROM (SELECT employee_id AS code,full_name AS name FROM hft.employee WHERE legal_entity_id=he AND site_id=hs AND active ORDER BY employee_id LIMIT 1001) em) ELSE '[]'::jsonb END);
 END IF;
 IF action='INVOICES' THEN
  SELECT COALESCE(jsonb_agg(to_jsonb(x) ORDER BY x."invoiceLineId"),'[]'::jsonb) INTO rows FROM (
   SELECT ln.id::text AS "invoiceLineId",iv.id::text AS "invoiceId",iv.supplier_id AS "supplierId",su.legal_name AS "supplierName",
   iv.invoice_key AS "invoiceNumber",iv.invoice_date::text AS "invoiceDate",iv.status,ln.line_no AS "lineNumber",ln.item_code AS code,
   io.payload->>'productVersion' AS "productVersion",io.payload->>'uom' AS uom,it.control_type AS tracking,
   ln.authorized_micro::text AS "orderedMicro",ln.received_micro::text AS "receivedMicro",(ln.authorized_micro-ln.received_micro)::text AS "remainingMicro"
   FROM hft.supplier_invoice_line ln JOIN hft.supplier_invoice iv ON iv.id=ln.invoice_id
   JOIN hft_phase1_inventory.operation io ON io.request_id=ln.phase1_request_id AND io.action='INVOICE_LINE'
   JOIN hft.supplier su ON (su.legal_entity_id,su.supplier_id)=(iv.legal_entity_id,iv.supplier_id)
   JOIN hft.item it ON (it.legal_entity_id,it.item_code)=(ln.legal_entity_id,ln.item_code)
   WHERE (io.host_entity,io.host_site,io.host_warehouse)=(he,hs,hw) AND iv.phase1_direct AND ln.legal_entity_id=he
   AND (COALESCE(p->>'after','')='' OR ln.id>(p->>'after')::uuid)
   AND (COALESCE(p->>'query','')='' OR position(lower(p->>'query') IN lower(iv.invoice_key||' '||iv.supplier_id||' '||ln.item_code))>0)
   ORDER BY ln.id LIMIT 101) x;
  RETURN jsonb_build_object('state','INVOICES_VERIFIED','rows',rows);
 END IF;
 IF action='CUSTODY' THEN
  SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x."issueCommandId"),'[]'::jsonb) INTO rows FROM (
   SELECT ic.command_id AS "issueCommandId",ec.employee_id AS "employeeId",ee.full_name AS "employeeName",ec.item_code AS code,ec.product_version_code AS "productVersion",it.uom,ec.location_id AS "locationId",ec.batch_no AS batch,ec.serial_no AS serial,
   ec.issued_micro::text AS "issuedMicro",ec.returned_micro::text AS "returnedMicro",(ec.issued_micro-ec.returned_micro)::text AS "outstandingMicro",ec.version::text AS "custodyVersion",sa.version::text AS "accountVersion",sa.id::text AS "accountId"
   FROM hft.employee_custody ec JOIN hft.stock_command ic ON ic.id=ec.issue_command_id AND ic.kind='ISSUE' AND ic.payload_contract_version='HFT_PHASE1_STOCK_V1'
   JOIN hft.stock_account sa ON sa.id=ic.phase1_destination_account_id
   JOIN hft.employee ee ON (ee.legal_entity_id,ee.employee_id)=(ec.legal_entity_id,ec.employee_id)
   JOIN hft.item it ON (it.legal_entity_id,it.item_code)=(ec.legal_entity_id,ec.item_code)
   WHERE (ic.legal_entity_id,ic.site_id,ic.warehouse_id)=(he,hs,hw) AND ec.issued_micro>ec.returned_micro
   AND (coalesce(p->>'after','')='' OR ic.command_id>p->>'after')
   AND (coalesce(p->>'query','')='' OR position(lower(p->>'query') IN lower(ec.employee_id||' '||ee.full_name||' '||ec.item_code))>0)
   ORDER BY ic.command_id LIMIT 101) x;
  RETURN jsonb_build_object('state','CUSTODY_VERIFIED','rows',rows);
 END IF;
 IF action='BALANCES' THEN
  SELECT COALESCE(jsonb_agg(to_jsonb(x) ORDER BY x."accountId"),'[]'::jsonb) INTO rows FROM (
   SELECT sa.id::text AS "accountId",sa.item_code AS code,sa.product_version_code AS "productVersion",i.description,i.uom,i.control_type AS tracking,sa.location_key AS "locationId",
    sa.batch_key AS batch,sa.serial_key AS serial,sa.account_kind AS bucket,sa.condition,sa.custodian_employee_id AS "custodianEmployeeId",
    sa.qty_micro::text AS "quantityMicro",sa.reserved_micro::text AS "reservedMicro",sa.version::text AS "accountVersion",
    sr.state AS "serialState",sr.warehouse_id AS "serialWarehouseId",sr.version::text AS "serialRegistryVersion"
   FROM hft.stock_account sa JOIN hft.item i USING(legal_entity_id,item_code)
   LEFT JOIN hft.serial_registry sr ON (sr.legal_entity_id,sr.item_code,sr.serial_no)=(sa.legal_entity_id,sa.item_code,sa.serial_key)
   WHERE (sa.legal_entity_id,sa.site_id,sa.warehouse_id)=(he,hs,hw) AND (COALESCE(p->>'query','')='' OR position(lower(p->>'query') IN lower(sa.item_code||' '||COALESCE(i.description,'')))>0)
   AND (COALESCE(p->>'locationId','')='' OR sa.location_key=p->>'locationId')
   AND (COALESCE(p->>'after','')='' OR sa.id>(p->>'after')::uuid)
   ORDER BY sa.id LIMIT 101) x;
  RETURN jsonb_build_object('state','BALANCES_VERIFIED','rows',rows);
 END IF;
 IF action='HISTORY' THEN
  SELECT COALESCE(jsonb_agg(to_jsonb(x) ORDER BY x."requestId"),'[]'::jsonb) INTO rows FROM (
   SELECT op.request_id::text AS "requestId",op.action,op.actor_subject AS actor,op.recorded_at AS "recordedAt",op.result
   FROM hft_phase1_inventory.operation op WHERE ((op.host_entity,op.host_site,op.host_warehouse)=(he,hs,hw)
   OR (op.host_entity=he AND op.action='WAREHOUSE_TRANSFER' AND op.payload->>'destinationSiteId'=hs AND op.payload->>'destinationWarehouseId'=hw))
   AND (COALESCE(p->>'after','')='' OR op.request_id>(p->>'after')::uuid)
   AND (COALESCE(p->>'query','')='' OR position(lower(p->>'query') IN lower(op.payload->>'code'))>0)
   ORDER BY op.request_id LIMIT 101) x;
  RETURN jsonb_build_object('state','HISTORY_VERIFIED','rows',rows);
 END IF;
 IF action='RECONCILE' THEN
  SELECT * INTO previous FROM hft_phase1_inventory.operation op WHERE op.request_id=(p->>'requestId')::uuid AND op.actor_subject=sub
  AND (op.host_entity,op.host_site,op.host_warehouse)=(he,hs,hw);
  IF NOT FOUND THEN RETURN jsonb_build_object('state','NOT_FOUND'); END IF;
  IF previous.command_uuid IS NOT NULL THEN PERFORM hft_phase1_inventory.assert_seal_v1(previous.command_uuid); END IF;
  RETURN previous.result;
 END IF;
 IF action NOT IN('OPENING','TRANSFER','WAREHOUSE_TRANSFER','COUNT','RECONCILE_COUNT','INVOICE_LINE','RECEIVE','ISSUE','RETURN') OR code IS NULL OR code!~'^[A-Za-z0-9][A-Za-z0-9._:-]{1,127}$'
 OR p->>'requestId' IS NULL THEN RAISE EXCEPTION 'HF133_INPUT_DENIED'; END IF;
 req:=(p->>'requestId')::uuid;payload_digest:=encode(sha256(convert_to(p::text,'UTF8')),'hex');
 SELECT * INTO previous FROM hft_phase1_inventory.operation WHERE request_id=req;
 IF FOUND THEN
  IF previous.actor_subject<>sub OR previous.payload_sha256<>payload_digest OR (previous.host_entity,previous.host_site,previous.host_warehouse)<>(he,hs,hw) THEN RAISE EXCEPTION 'HF133_REQUEST_CONFLICT' USING ERRCODE='23505'; END IF;
  IF previous.command_uuid IS NOT NULL THEN PERFORM hft_phase1_inventory.assert_seal_v1(previous.command_uuid); END IF;
  RETURN previous.result;
 END IF;
 -- The inherited exclusive global role fence serializes native inventory writes.
 PERFORM pg_advisory_xact_lock(hashtextextended('HFT:GATE:'||he||':'||hs||':'||hw,0));
 IF cross_transfer THEN PERFORM pg_advisory_xact_lock(hashtextextended('HFT:GATE:'||he||':'||dest_site||':'||dest_warehouse,0)); END IF;
 IF action='INVOICE_LINE' THEN
  IF p->>'quantityMicro' IS NULL OR p->>'quantityMicro'!~'^[1-9][0-9]{0,18}$' OR p->>'lineNumber' IS NULL OR p->>'lineNumber'!~'^[1-9][0-9]{0,3}$'
  OR p->>'invoiceDate' IS NULL OR p->>'invoiceDate'!~'^[0-9]{4}-[0-9]{2}-[0-9]{2}$'
  OR p->>'invoiceNumber' IS NULL OR length(p->>'invoiceNumber') NOT BETWEEN 1 AND 96 OR p->>'invoiceNumber'<>btrim(p->>'invoiceNumber') OR p->>'invoiceNumber'~'[[:cntrl:]]'
  OR NOT EXISTS(SELECT 1 FROM hft.supplier su WHERE su.legal_entity_id=he AND su.supplier_id=p->>'supplierId' AND su.active)
  THEN RAISE EXCEPTION 'HF134_INVOICE_INPUT_DENIED'; END IF;
  qty:=(p->>'quantityMicro')::bigint;receipt_line:=(p->>'lineNumber')::integer;invoice_date_value:=(p->>'invoiceDate')::date;
  selected_version:=p->>'productVersion';uom:=p->>'uom';
  SELECT * INTO im FROM hft.item WHERE legal_entity_id=he AND item_code=code AND active;
  IF NOT FOUND OR im.uom IS DISTINCT FROM uom OR NOT EXISTS(SELECT 1 FROM hft.item_version_catalog v WHERE v.legal_entity_id=he AND v.item_code=code AND v.version_code=selected_version AND v.state='ACTIVE')
  OR (im.control_type='SERIAL' AND qty%1000000<>0) THEN RAISE EXCEPTION 'HF133_ITEM_UOM_VERSION_TRACKING_DENIED'; END IF;
  SELECT * INTO inv FROM hft.supplier_invoice si WHERE si.legal_entity_id=he AND si.supplier_id=p->>'supplierId' AND si.invoice_key=p->>'invoiceNumber';
  IF FOUND THEN
   IF NOT inv.phase1_direct OR inv.invoice_date<>invoice_date_value OR inv.status<>'VERIFIED' THEN RAISE EXCEPTION 'HF134_INVOICE_CONFLICT' USING ERRCODE='23505'; END IF;
   invoice_id:=inv.id;
  ELSE
   INSERT INTO hft.supplier_invoice(legal_entity_id,supplier_id,invoice_key,invoice_date,status,phase1_direct) VALUES(he,p->>'supplierId',p->>'invoiceNumber',invoice_date_value,'VERIFIED',true) RETURNING id INTO invoice_id;
  END IF;
  INSERT INTO hft.supplier_invoice_line(invoice_id,legal_entity_id,line_no,item_code,authorized_micro,phase1_request_id)
  VALUES(invoice_id,he,receipt_line,code,qty,req) RETURNING id INTO invoice_line_id;
  result:=jsonb_build_object('state','COMMITTED','requestId',req::text,'action',action,'kind','INVENTORY','code',code,'productVersion',selected_version,'uom',uom,'quantityMicro',qty::text,'invoiceId',invoice_id::text,'invoiceLineId',invoice_line_id::text,'stockChanged',false,'authorizationMode','PHASE1_DIRECT');
  INSERT INTO hft_phase1_inventory.operation(request_id,action,host_entity,host_site,host_warehouse,home_entity,employee_id,person_id,actor_subject,session_id,payload,payload_sha256,result)
  VALUES(req,action,he,hs,hw,e,emp,person,sub,a->>'sessionId',p,payload_digest,result);
  PERFORM hft_phase1_inventory.assert_invoice_source_v1(invoice_line_id);
  SET CONSTRAINTS ALL IMMEDIATE;
  RETURN result;
 END IF;
 IF action='RECEIVE' THEN
  invoice_line_id:=(p->>'invoiceLineId')::uuid;
  SELECT * INTO il FROM hft.supplier_invoice_line WHERE id=invoice_line_id FOR UPDATE;
  IF NOT FOUND OR il.legal_entity_id<>he OR il.item_code<>code OR il.phase1_request_id IS NULL THEN RAISE EXCEPTION 'HF134_INVOICE_SCOPE_DENIED' USING ERRCODE='42501'; END IF;
  SELECT * INTO STRICT inv FROM hft.supplier_invoice WHERE id=il.invoice_id;
  SELECT * INTO STRICT invoice_op FROM hft_phase1_inventory.operation io WHERE io.request_id=il.phase1_request_id AND io.action='INVOICE_LINE';
  IF NOT inv.phase1_direct OR inv.status<>'VERIFIED' OR (invoice_op.host_entity,invoice_op.host_site,invoice_op.host_warehouse)<>(he,hs,hw)
  OR p->>'productVersion' IS DISTINCT FROM invoice_op.payload->>'productVersion' OR p->>'uom' IS DISTINCT FROM invoice_op.payload->>'uom'
  OR NOT EXISTS(SELECT 1 FROM hft.supplier su WHERE (su.legal_entity_id,su.supplier_id)=(he,inv.supplier_id) AND su.active)
  THEN RAISE EXCEPTION 'HF134_INVOICE_SCOPE_DENIED' USING ERRCODE='42501'; END IF;
  PERFORM hft_phase1_inventory.assert_invoice_source_v1(il.id);
  IF p->>'quantityMicro' IS NULL OR p->>'quantityMicro'!~'^(0|[1-9][0-9]{0,18})$' OR p->>'deliveredMicro' IS NULL OR p->>'deliveredMicro'!~'^[1-9][0-9]{0,18}$'
  OR p->>'physicalReceiptId' IS NULL OR p->>'physicalReceiptId'!~'^[A-Za-z0-9][A-Za-z0-9._:-]{1,127}$'
  OR p->>'qcNote' IS NULL OR length(btrim(p->>'qcNote')) NOT BETWEEN 1 AND 500 OR p->>'qcNote'~'[[:cntrl:]]'
  THEN RAISE EXCEPTION 'HF134_RECEIPT_INPUT_DENIED'; END IF;
  qty:=(p->>'quantityMicro')::bigint;delivered:=(p->>'deliveredMicro')::bigint;
  IF qty>delivered OR delivered>il.authorized_micro-il.received_micro THEN RAISE EXCEPTION 'HF134_RECEIPT_CEILING'; END IF;
  loc:=p->>'locationId';selected_version:=p->>'productVersion';lot:=p->>'batch';serial:=p->>'serial';uom:=p->>'uom';qc_note:=p->>'qcNote';receipt_line:=il.line_no;
 ELSIF action='RETURN' THEN
  SELECT * INTO orig FROM hft.stock_command ic WHERE ic.command_id=p->>'issueCommandId' AND ic.legal_entity_id=he AND ic.site_id=hs AND ic.warehouse_id=hw AND ic.kind='ISSUE' AND ic.payload_contract_version='HFT_PHASE1_STOCK_V1';
  IF NOT FOUND OR orig.item_code<>code THEN RAISE EXCEPTION 'HF135_ORIGINAL_ISSUE_DENIED' USING ERRCODE='42501'; END IF;
  SELECT * INTO STRICT cu FROM hft.employee_custody WHERE legal_entity_id=he AND issue_command_id=orig.id FOR UPDATE;
  IF cu.version::text IS DISTINCT FROM p->>'expectedCustodyVersion' THEN RAISE EXCEPTION 'HF135_CUSTODY_STALE' USING ERRCODE='23505'; END IF;
  source_id:=orig.phase1_destination_account_id;
  SELECT * INTO STRICT chosen FROM hft.stock_account WHERE id=source_id FOR UPDATE;
  IF chosen.version::text IS DISTINCT FROM p->>'expectedVersion' THEN RAISE EXCEPTION 'HF133_ACCOUNT_STALE' USING ERRCODE='23505'; END IF;
  IF (chosen.legal_entity_id,chosen.site_id,chosen.warehouse_id,chosen.item_code,chosen.product_version_code,chosen.location_key,chosen.batch_key,chosen.serial_key,chosen.account_kind,chosen.custodian_employee_id)
   IS DISTINCT FROM (he,hs,hw,code,orig.product_version_code,orig.location_id,orig.batch_no,orig.serial_no,'CUSTODY',cu.employee_id)
  THEN RAISE EXCEPTION 'HF135_ORIGINAL_ISSUE_DENIED' USING ERRCODE='42501'; END IF;
  IF p->>'quantityMicro' IS NULL OR p->>'quantityMicro'!~'^[1-9][0-9]{0,18}$' OR p->>'condition' IS NULL OR p->>'condition' NOT IN('GOOD','DAMAGED','QUARANTINE')
   OR p->>'inspectionNote' IS NULL OR length(btrim(p->>'inspectionNote')) NOT BETWEEN 1 AND 500 OR p->>'inspectionNote'~'[[:cntrl:]]'
  THEN RAISE EXCEPTION 'HF135_RETURN_INPUT_DENIED'; END IF;
  qty:=(p->>'quantityMicro')::bigint;
  IF qty>cu.issued_micro-cu.returned_micro THEN RAISE EXCEPTION 'HF135_RETURN_CEILING'; END IF;
  holder:=cu.employee_id;original_issue:=orig.command_id;return_condition:=p->>'condition';uom:=p->>'uom';loc:=chosen.location_key;selected_version:=chosen.product_version_code;lot:=chosen.batch_key;serial:=chosen.serial_key;
 ELSIF action='OPENING' THEN
  loc:=p->>'locationId';selected_version:=p->>'productVersion';lot:=p->>'batch';serial:=p->>'serial';uom:=p->>'uom';
  IF p->>'quantityMicro' IS NULL OR p->>'quantityMicro'!~'^[1-9][0-9]{0,18}$' THEN RAISE EXCEPTION 'HF133_QUANTITY_DENIED'; END IF;
  qty:=(p->>'quantityMicro')::bigint;
  IF EXISTS(SELECT 1 FROM hft.stock_command WHERE legal_entity_id=he AND site_id=hs AND warehouse_id=hw AND kind<>'OPENING') THEN RAISE EXCEPTION 'HF133_OPENING_CLOSED'; END IF;
 ELSE
  IF action='RECONCILE_COUNT' THEN
   count_id:=(p->>'countRequestId')::uuid;
   SELECT * INTO observation FROM hft_phase1_inventory.operation ob WHERE ob.request_id=count_id AND ob.action='COUNT' AND (ob.host_entity,ob.host_site,ob.host_warehouse)=(he,hs,hw);
   IF NOT FOUND OR observation.result->>'code'<>code OR EXISTS(SELECT 1 FROM hft_phase1_inventory.operation WHERE count_request_id=count_id) THEN RAISE EXCEPTION 'HF133_COUNT_REFERENCE_DENIED'; END IF;
   source_id:=(observation.result->>'accountId')::uuid;
  ELSE source_id:=(p->>'sourceAccountId')::uuid; END IF;
  SELECT * INTO chosen FROM hft.stock_account WHERE id=source_id FOR UPDATE;
  IF NOT FOUND OR (chosen.legal_entity_id,chosen.site_id,chosen.warehouse_id,chosen.item_code)<>(he,hs,hw,code) OR chosen.account_kind<>'AVAILABLE' OR chosen.condition<>'GOOD' OR chosen.custodian_employee_id<>''
  THEN RAISE EXCEPTION 'HF133_ACCOUNT_SCOPE_DENIED' USING ERRCODE='42501'; END IF;
  IF action='RECONCILE_COUNT' THEN
   IF chosen.version::text<>observation.result->>'accountVersion' OR chosen.qty_micro::text<>observation.result->>'referenceMicro' THEN RAISE EXCEPTION 'HF133_COUNT_STALE' USING ERRCODE='23505'; END IF;
   delta:=(observation.result->>'varianceMicro')::bigint;qty:=abs(delta::numeric)::bigint;uom:=observation.result->>'uom';
  ELSE
   IF chosen.version::text IS DISTINCT FROM p->>'expectedVersion' THEN RAISE EXCEPTION 'HF133_ACCOUNT_STALE' USING ERRCODE='23505'; END IF;
   uom:=p->>'uom';
   IF p->>'quantityMicro' IS NULL OR p->>'quantityMicro'!~'^(0|[1-9][0-9]{0,18})$' THEN RAISE EXCEPTION 'HF133_QUANTITY_DENIED'; END IF;
   qty:=(p->>'quantityMicro')::bigint;
  END IF;
  loc:=chosen.location_key;selected_version:=chosen.product_version_code;lot:=chosen.batch_key;serial:=chosen.serial_key;
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('HFT:STOCK:'||he||':'||hw||':'||code||':'||COALESCE(lot,'')||':'||COALESCE(serial,''),0));
 SELECT * INTO im FROM hft.item WHERE legal_entity_id=he AND item_code=code AND (active OR action='RETURN');
 IF NOT FOUND OR im.uom IS DISTINCT FROM uom OR NOT EXISTS(SELECT 1 FROM hft.item_version_catalog v WHERE v.legal_entity_id=he AND v.item_code=code AND v.version_code=selected_version AND (v.state='ACTIVE' OR action='RETURN' AND v.state='RETIRED'))
 OR lot IS NULL OR serial IS NULL OR (lot<>'' AND lot!~'^[A-Za-z0-9][A-Za-z0-9._:-]{0,127}$') OR (serial<>'' AND serial!~'^[A-Za-z0-9][A-Za-z0-9._:-]{0,127}$')
 OR NOT ((im.control_type='NONE' AND lot='' AND serial='') OR (im.control_type='BATCH' AND lot<>'' AND serial='') OR (im.control_type='SERIAL' AND lot='' AND serial<>''))
 OR (serial<>'' AND qty<>1000000 AND NOT(action IN('COUNT','RECONCILE_COUNT','RECEIVE') AND qty=0))
 OR (action='RECEIVE' AND serial<>'' AND delivered<>1000000)
 THEN RAISE EXCEPTION 'HF133_ITEM_UOM_VERSION_TRACKING_DENIED'; END IF;
 PERFORM hft_phase1_inventory.assert_leaf_v1(he,hw,loc);
 IF serial<>'' AND action IN('COUNT','RECONCILE_COUNT') THEN
  SELECT * INTO serial_record FROM hft.serial_registry WHERE (legal_entity_id,item_code,serial_no)=(he,code,serial) FOR UPDATE;
  IF NOT FOUND OR serial_record.product_version_code<>selected_version THEN RAISE EXCEPTION 'HF137_SERIAL_NOT_REGISTERED'; END IF;
  PERFORM hft_phase1_inventory.assert_serial_state_v1(he,code,serial);
  IF action='RECONCILE_COUNT' AND (observation.result->>'serialNumber' IS DISTINCT FROM serial OR observation.result->>'serialRegistryVersion' IS DISTINCT FROM serial_record.version::text
   OR observation.result->>'serialRegistryState' IS DISTINCT FROM serial_record.state OR observation.result->>'serialRegistryWarehouseId' IS DISTINCT FROM serial_record.warehouse_id)
  THEN RAISE EXCEPTION 'HF137_SERIAL_COUNT_STALE' USING ERRCODE='23505'; END IF;
 END IF;
 IF action='ISSUE' THEN
  holder:=p->>'employeeId';
  IF holder IS NULL OR NOT EXISTS(SELECT 1 FROM hft.employee WHERE legal_entity_id=he AND site_id=hs AND employee_id=holder AND active)
  THEN RAISE EXCEPTION 'HF135_RECIPIENT_DENIED' USING ERRCODE='42501'; END IF;
  IF p->>'purpose' IS NULL OR length(btrim(p->>'purpose')) NOT BETWEEN 1 AND 240 OR p->>'purpose'~'[[:cntrl:]]'
   OR p->>'workOrderId' IS NULL OR length(p->>'workOrderId')>128 OR p->>'workOrderId'~'[[:cntrl:]]'
  THEN RAISE EXCEPTION 'HF135_ISSUE_INPUT_DENIED'; END IF;
 END IF;
 IF action='RECEIVE' THEN
  SELECT * INTO gr FROM hft.grn g WHERE g.legal_entity_id=he AND g.supplier_id=inv.supplier_id AND g.physical_receipt_id=p->>'physicalReceiptId' FOR UPDATE;
  IF FOUND THEN
   IF NOT gr.phase1_direct OR (gr.invoice_id,gr.warehouse_id)<>(inv.id,hw) THEN RAISE EXCEPTION 'HF134_DELIVERY_CONFLICT' USING ERRCODE='23505'; END IF;
   doc_id:=gr.id;
  ELSE
   INSERT INTO hft.grn(legal_entity_id,supplier_id,invoice_key,invoice_date,warehouse_id,status,prepared_by,invoice_id,physical_receipt_id,phase1_direct)
   VALUES(he,inv.supplier_id,inv.invoice_key,inv.invoice_date,hw,'PREPARED',sub,inv.id,p->>'physicalReceiptId',true) RETURNING id INTO doc_id;
  END IF;
  INSERT INTO hft.grn_line(grn_id,line_no,legal_entity_id,item_code,ordered_micro,accepted_micro,invoice_line_id,invoice_id,phase1_request_id)
  VALUES(doc_id,receipt_line,he,code,delivered,0,il.id,inv.id,req);
  IF qty>0 THEN
   INSERT INTO hft.grn_partial_receipt(grn_id,receipt_key,line_no,accepted_micro,qc_state,evidence_reference,location_id,legal_entity_id,warehouse_id,batch_no,serial_no)
   VALUES(doc_id,p->>'physicalReceiptId',receipt_line,qty,'ACCEPTED',qc_note,loc,he,hw,lot,serial) RETURNING id INTO receipt_id;
  END IF;
 END IF;
 IF action='RECEIVE' AND qty=0 THEN
  UPDATE hft.grn SET status=CASE WHEN (SELECT sum(accepted_micro) FROM hft.grn_line WHERE grn_id=doc_id)>0 THEN 'PARTIALLY_RECEIVED' ELSE 'PREPARED' END WHERE id=doc_id;
  result:=jsonb_build_object('state','COMMITTED','requestId',req::text,'action',action,'kind','INVENTORY','code',code,'productVersion',selected_version,'uom',uom,'quantityMicro','0','stockChanged',false,'authorizationMode','PHASE1_DIRECT');
 ELSIF action='COUNT' THEN
  observed:=qty;delta:=observed-chosen.qty_micro;
  result:=jsonb_build_object('state','COMMITTED','requestId',req::text,'action',action,'kind','INVENTORY','code',code,'productVersion',selected_version,'uom',uom,'accountId',chosen.id::text,'accountVersion',chosen.version::text,'locationId',loc,'referenceMicro',chosen.qty_micro::text,'observedMicro',observed::text,'varianceMicro',delta::text,'stockChanged',false,'authorizationMode','PHASE1_DIRECT');
  IF serial<>'' THEN result:=result||jsonb_build_object('serialNumber',serial,'serialRegistryVersion',serial_record.version::text,'serialRegistryState',serial_record.state,'serialRegistryWarehouseId',serial_record.warehouse_id); END IF;
 ELSIF action='RECONCILE_COUNT' AND delta=0 THEN
  result:=jsonb_build_object('state','COMMITTED','requestId',req::text,'action',action,'kind','INVENTORY','code',code,'productVersion',selected_version,'uom',uom,'countRequestId',count_id::text,'quantityMicro','0','stockChanged',false,'authorizationMode','PHASE1_DIRECT');
 ELSE
  IF qty<=0 OR EXISTS(SELECT 1 FROM hft.stock_hold WHERE legal_entity_id=he AND ((site_id,warehouse_id)=(hs,hw) OR (cross_transfer AND (site_id,warehouse_id)=(dest_site,dest_warehouse))) AND active AND (item_code IS NULL OR item_code=code)) THEN RAISE EXCEPTION 'HF133_QUANTITY_OR_HOLD_DENIED'; END IF;
  IF action='RECEIVE' THEN
   source_id:=NULL;dest_loc:=loc;stock_kind:='RECEIVE';source_doc:=doc_id::text;source_action:=(p->>'physicalReceiptId')||':'||receipt_line::text;
   IF serial<>'' THEN INSERT INTO hft.serial_registry(legal_entity_id,item_code,serial_no,warehouse_id,state,product_version_code) VALUES(he,code,serial,hw,'AVAILABLE',selected_version); END IF;
  ELSIF action='OPENING' THEN
   source_id:=NULL;dest_loc:=loc;stock_kind:='OPENING';
   IF EXISTS(SELECT 1 FROM hft.stock_account WHERE (legal_entity_id,site_id,warehouse_id,item_code,product_version_code,location_key,batch_key,serial_key)=(he,hs,hw,code,selected_version,loc,lot,serial)) THEN RAISE EXCEPTION 'HF133_OPENING_DUPLICATE' USING ERRCODE='23505'; END IF;
   IF serial<>'' THEN INSERT INTO hft.serial_registry(legal_entity_id,item_code,serial_no,warehouse_id,state,product_version_code) VALUES(he,code,serial,hw,'AVAILABLE',selected_version); END IF;
   INSERT INTO hft.opening_count_session(legal_entity_id,warehouse_id,stock_epoch,status,counted_by) VALUES(he,hw,'PHASE1-'||req::text,'POSTED',sub) RETURNING id INTO doc_id;
   INSERT INTO hft.opening_count_line(session_id,line_no,item_code,inventory_state,location_key,serial_key,batch_key,counted_micro,variance_micro) VALUES(doc_id,1,code,'LOOSE',loc,serial,lot,qty,qty);
   source_doc:=doc_id::text;
  ELSIF action='ISSUE' THEN
   dest_loc:=loc;stock_kind:='ISSUE';target_bucket:='CUSTODY';target_holder:=holder;source_action:='ISSUE-1';
   INSERT INTO hft.material_issue(legal_entity_id,warehouse_id,employee_id,work_order_id,purpose,status,prepared_by,approved_by,phase1_request_id)
   VALUES(he,hw,holder,NULLIF(p->>'workOrderId',''),p->>'purpose','ISSUED',sub,NULL,req) RETURNING id INTO doc_id;
   INSERT INTO hft.material_issue_line(issue_id,legal_entity_id,warehouse_id,source_action_key,item_code,location_id,batch_no,serial_no,authorized_micro,issued_micro)
   VALUES(doc_id,he,hw,source_action,code,loc,lot,serial,qty,qty);source_doc:=doc_id::text;
  ELSIF action='RETURN' THEN
   dest_loc:=loc;stock_kind:='RETURN';source_action:='RETURN-1';target_condition:=return_condition;target_bucket:=CASE WHEN return_condition='GOOD' THEN 'AVAILABLE' ELSE return_condition END;
   SELECT * INTO STRICT issue_doc FROM hft.material_issue WHERE id::text=orig.source_document_id;
   INSERT INTO hft.material_return(issue_id,condition,accepted_by,status,evidence_reference,legal_entity_id,warehouse_id,phase1_request_id)
   VALUES(issue_doc.id,return_condition,sub,'RETURNED',p->>'inspectionNote',he,hw,req) RETURNING id INTO doc_id;
   INSERT INTO hft.material_return_line(return_id,legal_entity_id,warehouse_id,source_action_key,original_issue_command_id,item_code,location_id,batch_no,serial_no,authorized_micro,returned_micro)
   VALUES(doc_id,he,hw,source_action,original_issue,code,loc,lot,serial,qty,qty);source_doc:=doc_id::text;
  ELSIF action IN('TRANSFER','WAREHOUSE_TRANSFER') THEN
   dest_loc:=p->>'destinationLocation';stock_kind:='TRANSFER';source_doc:=req::text;
   IF dest_loc IS NULL OR (NOT cross_transfer AND dest_loc=loc) THEN RAISE EXCEPTION 'HF133_IDENTICAL_LOCATION_DENIED'; END IF;
   PERFORM hft_phase1_inventory.assert_leaf_v1(he,dest_warehouse,dest_loc);
   IF serial<>'' AND NOT EXISTS(SELECT 1 FROM hft.serial_registry WHERE (legal_entity_id,item_code,serial_no,warehouse_id,product_version_code,state)=(he,code,serial,hw,selected_version,'AVAILABLE') AND custodian_employee_id IS NULL) THEN RAISE EXCEPTION 'HF133_SERIAL_STATE_DENIED'; END IF;
  ELSE
   stock_kind:='COUNT_ADJUSTMENT';source_doc:=count_id::text;
   IF serial<>'' THEN
    IF qty<>1000000 OR serial_record.warehouse_id<>hw OR serial_record.custodian_employee_id IS NOT NULL THEN RAISE EXCEPTION 'HF137_SERIAL_COUNT_CONFLICT'; END IF;
    IF delta=-1000000 AND chosen.qty_micro=1000000 AND serial_record.state='AVAILABLE' THEN serial_disposition:='MISSING';
    ELSIF delta=1000000 AND chosen.qty_micro=0 AND serial_record.state='MISSING' THEN serial_disposition:='RESTORED';
    ELSE RAISE EXCEPTION 'HF137_SERIAL_COUNT_CONFLICT'; END IF;
   END IF;
   IF delta>0 THEN source_id:=NULL;dest_id:=chosen.id; ELSE dest_id:=NULL; END IF;
  END IF;
  IF action IN('OPENING','TRANSFER','WAREHOUSE_TRANSFER','RECEIVE','ISSUE','RETURN') THEN
   INSERT INTO hft.stock_account(legal_entity_id,site_id,warehouse_id,item_code,product_version_code,location_key,batch_key,serial_key,condition,account_kind,custodian_employee_id)
   VALUES(he,dest_site,dest_warehouse,code,selected_version,dest_loc,lot,serial,target_condition,target_bucket,target_holder)
   ON CONFLICT(legal_entity_id,site_id,warehouse_id,item_code,product_version_code,location_key,batch_key,serial_key,condition,account_kind,custodian_employee_id) DO NOTHING;
   SELECT id INTO STRICT dest_id FROM hft.stock_account WHERE (legal_entity_id,site_id,warehouse_id,item_code,product_version_code,location_key,batch_key,serial_key,condition,account_kind,custodian_employee_id)=(he,dest_site,dest_warehouse,code,selected_version,dest_loc,lot,serial,target_condition,target_bucket,target_holder);
  END IF;
  PERFORM 1 FROM hft.stock_account WHERE id=source_id OR id=dest_id ORDER BY id FOR UPDATE;
  IF source_id IS NOT NULL THEN
   SELECT * INTO STRICT source FROM hft.stock_account WHERE id=source_id;
   UPDATE hft.stock_account SET qty_micro=qty_micro-qty,version=version+1 WHERE id=source_id AND version=source.version AND qty_micro-qty>=reserved_micro;
   GET DIAGNOSTICS affected=ROW_COUNT;IF affected<>1 THEN RAISE EXCEPTION 'HF133_INSUFFICIENT_AVAILABLE'; END IF;
  END IF;
  IF dest_id IS NOT NULL THEN
   SELECT * INTO STRICT dest FROM hft.stock_account WHERE id=dest_id;
   UPDATE hft.stock_account SET qty_micro=qty_micro+qty,version=version+1 WHERE id=dest_id AND version=dest.version AND qty_micro::numeric+qty<=9223372036854775807;
   GET DIAGNOSTICS affected=ROW_COUNT;IF affected<>1 THEN RAISE EXCEPTION 'HF133_DESTINATION_CONFLICT'; END IF;
  END IF;
  IF serial_disposition IS NOT NULL THEN
   UPDATE hft.serial_registry SET state=CASE WHEN serial_disposition='MISSING' THEN 'MISSING' ELSE 'AVAILABLE' END,version=version+1
   WHERE (legal_entity_id,item_code,serial_no,warehouse_id,product_version_code,state,version)
   =(he,code,serial,hw,selected_version,serial_record.state,serial_record.version)
   AND custodian_employee_id IS NULL RETURNING version INTO serial_after_version;
   IF NOT FOUND THEN RAISE EXCEPTION 'HF137_SERIAL_COUNT_STALE' USING ERRCODE='23505'; END IF;
  ELSIF serial<>'' AND cross_transfer THEN
   UPDATE hft.serial_registry SET warehouse_id=dest_warehouse,version=version+1
   WHERE (legal_entity_id,item_code,serial_no,warehouse_id,product_version_code,state)=(he,code,serial,hw,selected_version,'AVAILABLE') AND custodian_employee_id IS NULL;
   IF NOT FOUND THEN RAISE EXCEPTION 'HF136_SERIAL_TRANSFER_DENIED'; END IF;
  ELSIF serial<>'' AND action='ISSUE' THEN
   UPDATE hft.serial_registry SET state='CUSTODY',custodian_employee_id=holder,version=version+1
   WHERE (legal_entity_id,item_code,serial_no,warehouse_id,product_version_code,state)=(he,code,serial,hw,selected_version,'AVAILABLE') AND custodian_employee_id IS NULL;
   IF NOT FOUND THEN RAISE EXCEPTION 'HF135_SERIAL_ISSUE_DENIED'; END IF;
  ELSIF serial<>'' AND action='RETURN' THEN
   UPDATE hft.serial_registry SET state=target_bucket,custodian_employee_id=NULL,version=version+1
   WHERE (legal_entity_id,item_code,serial_no,warehouse_id,product_version_code,state,custodian_employee_id)=(he,code,serial,hw,selected_version,'CUSTODY',holder);
   IF NOT FOUND THEN RAISE EXCEPTION 'HF135_SERIAL_RETURN_DENIED'; END IF;
  END IF;
  INSERT INTO hft.stock_command(legal_entity_id,command_id,idempotency_key,payload_sha256,kind,source_document_id,source_action_key,actor_subject,approval_id,approval_revision,payload_contract_version,warehouse_id,item_code,location_id,batch_no,serial_no,site_id,quantity_micro,product_version_code,phase1_request_id,phase1_source_account_id,phase1_destination_account_id,source_receipt_id,source_line_no,phase1_destination_site_id,phase1_destination_warehouse_id)
  VALUES(he,req::text,req::text,payload_digest,stock_kind,source_doc,source_action,sub,NULL,NULL,'HFT_PHASE1_STOCK_V1',hw,code,loc,lot,serial,hs,qty,selected_version,req,source_id,dest_id,receipt_id,CASE WHEN action='RECEIVE' THEN receipt_line ELSE NULL END,CASE WHEN cross_transfer THEN dest_site ELSE NULL END,CASE WHEN cross_transfer THEN dest_warehouse ELSE NULL END) RETURNING id INTO cmd_id;
  IF action='ISSUE' THEN
   INSERT INTO hft.employee_custody(legal_entity_id,employee_id,issue_command_id,item_code,warehouse_id,issued_micro,serial_no,batch_no,location_id,product_version_code)
   VALUES(he,holder,cmd_id,code,hw,qty,serial,lot,loc,selected_version);
  ELSIF action='RETURN' THEN
   UPDATE hft.employee_custody SET returned_micro=returned_micro+qty,version=version+1
   WHERE legal_entity_id=he AND issue_command_id=orig.id AND version=cu.version AND returned_micro+qty<=issued_micro;
   IF NOT FOUND THEN RAISE EXCEPTION 'HF135_RETURN_CEILING'; END IF;
  END IF;
  INSERT INTO hft.stock_entry(command_id,account_id,bucket,qty_delta_micro,employee_id,batch_no,serial_no,product_version_code,account_before_version,account_after_version)
  VALUES(cmd_id,source_id,CASE WHEN source_id IS NULL THEN 'EXTERNAL' ELSE source.account_kind END,-qty,NULLIF(holder,''),NULLIF(lot,''),NULLIF(serial,''),selected_version,source.version,source.version+1),
  (cmd_id,dest_id,CASE WHEN dest_id IS NULL THEN 'EXTERNAL' ELSE dest.account_kind END,qty,NULLIF(holder,''),NULLIF(lot,''),NULLIF(serial,''),selected_version,dest.version,dest.version+1);
  IF action='RECEIVE' THEN
   UPDATE hft.grn_line SET accepted_micro=qty WHERE grn_id=doc_id AND line_no=receipt_line AND accepted_micro=0 AND qty<=ordered_micro;
   IF NOT FOUND THEN RAISE EXCEPTION 'HF134_GRN_COUNTER_DENIED'; END IF;
   UPDATE hft.supplier_invoice_line SET received_micro=received_micro+qty WHERE id=il.id AND received_micro=il.received_micro AND received_micro+qty<=authorized_micro;
   IF NOT FOUND THEN RAISE EXCEPTION 'HF134_RECEIPT_CEILING'; END IF;
   UPDATE hft.grn SET status=CASE WHEN (SELECT sum(accepted_micro)=sum(ordered_micro) FROM hft.grn_line WHERE grn_id=doc_id) THEN 'RECEIVED' ELSE 'PARTIALLY_RECEIVED' END WHERE id=doc_id;
  END IF;
  SELECT jsonb_agg(jsonb_build_object('entryId',en.id::text,'accountId',en.account_id::text,'bucket',en.bucket,'location',sa.location_key,'deltaMicro',en.qty_delta_micro::text,
    'beforeVersion',en.account_before_version::text,'afterVersion',en.account_after_version::text,'beforeMicro',CASE WHEN sa.id IS NULL THEN NULL ELSE (sa.qty_micro-en.qty_delta_micro)::text END,
    'afterMicro',sa.qty_micro::text)||CASE WHEN cross_transfer THEN jsonb_build_object('siteId',sa.site_id,'warehouseId',sa.warehouse_id) ELSE '{}'::jsonb END ORDER BY en.id),
   encode(sha256(convert_to(string_agg(en.id::text||'/'||en.bucket||'/'||COALESCE(en.account_id::text,'-')||'/'||en.qty_delta_micro::text||'/'||COALESCE(en.employee_id,'')||'/'||COALESCE(en.batch_no,'')||'/'||COALESCE(en.serial_no,''),E'\n' ORDER BY en.id),'UTF8')),'hex')
  INTO movements,movement_digest FROM hft.stock_entry en LEFT JOIN hft.stock_account sa ON sa.id=en.account_id WHERE en.command_id=cmd_id;
  result:=jsonb_build_object('state','COMMITTED','requestId',req::text,'commandId',req::text,'action',action,'kind','INVENTORY','code',code,'stockKind',stock_kind,'productVersion',selected_version,'uom',uom,'quantityMicro',qty::text,'movements',movements,'stockChanged',true,'authorizationMode','PHASE1_DIRECT');
  IF action='RECEIVE' THEN result:=result||jsonb_build_object('invoiceLineId',il.id::text,'grnId',doc_id::text,'receiptId',receipt_id::text,'physicalReceiptId',p->>'physicalReceiptId','deliveredMicro',delivered::text,'rejectedMicro',(delivered-qty)::text,'qcNote',qc_note); END IF;
  IF serial_disposition IS NOT NULL THEN result:=result||jsonb_build_object('serialDisposition',serial_disposition,'serialNumber',serial,'serialRegistryBeforeVersion',serial_record.version::text,'serialRegistryAfterVersion',serial_after_version::text); END IF;
  IF cross_transfer THEN result:=result||jsonb_build_object('destinationSiteId',dest_site,'destinationWarehouseId',dest_warehouse,'destinationLocation',dest_loc); END IF;
  IF action IN('ISSUE','RETURN') THEN
   SELECT * INTO STRICT chosen FROM hft.stock_account WHERE id=CASE WHEN action='RETURN' THEN orig.phase1_source_account_id ELSE source_id END;
   result:=result||jsonb_build_object('employeeId',holder,'originalIssueId',NULLIF(original_issue,''),'condition',CASE WHEN action='RETURN' THEN return_condition ELSE NULL END,'availableAccountId',chosen.id::text,'availableAfterMicro',chosen.qty_micro::text,'availableAfterVersion',chosen.version::text);
  END IF;
  audit_event:=jsonb_build_object('schema','HFT_PHASE1_STOCK_EVENT_V1','actor',sub,'homeEntity',e,'employeeId',emp,'personId',person,'sessionId',a->>'sessionId','payloadSha256',payload_digest,'result',result);
  audit_text:=audit_event::text;
  INSERT INTO hft.audit_outbox(command_id,canonical_event,canonical_text,canonical_sha256) VALUES(cmd_id,audit_event,audit_text,encode(sha256(convert_to(audit_text,'UTF8')),'hex')) RETURNING id INTO outbox_id;
  INSERT INTO hft.audit_delivery(outbox_id,state) VALUES(outbox_id,'PENDING');
  INSERT INTO hft.stock_command_outcome(command_id,result,committed_by) VALUES(cmd_id,result,sub);
  SELECT * INTO STRICT chosen FROM hft.stock_account WHERE id=CASE WHEN action='RETURN' THEN orig.phase1_source_account_id ELSE COALESCE(source_id,dest_id) END;
  INSERT INTO hft.stock_command_seal(command_id,movement_sha256,audit_sha256,outcome_sha256,quantity_micro,available_account_id,available_after_micro,available_after_version,sealed_by,product_version_code,employee_id,original_issue_command_id)
  VALUES(cmd_id,movement_digest,encode(sha256(convert_to(audit_text,'UTF8')),'hex'),encode(sha256(convert_to(result::text,'UTF8')),'hex'),qty,chosen.id,chosen.qty_micro,chosen.version,sub,selected_version,holder,original_issue);
 END IF;
 IF action='RECEIVE' AND qty=0 THEN result:=result||jsonb_build_object('invoiceLineId',il.id::text,'grnId',doc_id::text,'receiptId',receipt_id::text,'physicalReceiptId',p->>'physicalReceiptId','deliveredMicro',delivered::text,'rejectedMicro',(delivered-qty)::text,'qcNote',qc_note); END IF;
 INSERT INTO hft_phase1_inventory.operation(request_id,action,host_entity,host_site,host_warehouse,home_entity,employee_id,person_id,actor_subject,session_id,payload,payload_sha256,command_uuid,count_request_id,result)
 VALUES(req,action,he,hs,hw,e,emp,person,sub,a->>'sessionId',p,payload_digest,cmd_id,count_id,result);
 IF action='RECEIVE' THEN PERFORM hft_phase1_inventory.assert_receipt_source_v1(doc_id,receipt_line); END IF;
 IF cmd_id IS NOT NULL THEN PERFORM hft_phase1_inventory.assert_seal_v1(cmd_id); END IF;
 SET CONSTRAINTS ALL IMMEDIATE;
 RETURN result;
END $dispatch$;

-- The restricted runtime has no new privileges. All existing serial write
-- permissions remain column-scoped to the same NOLOGIN native owner.
ALTER FUNCTION hft_phase1_inventory.assert_serial_state_v1(text,text,text) OWNER TO hft_r1_phase1_inventory_owner;

ALTER FUNCTION hft_phase1_inventory.serial_state_gate_v1() OWNER TO hft_r1_phase1_inventory_owner;

ALTER FUNCTION hft_phase1_inventory.freeze_serial_identity_v1() OWNER TO hft_r1_phase1_inventory_owner;

REVOKE ALL ON FUNCTION hft_phase1_inventory.assert_serial_state_v1(text,text,text),hft_phase1_inventory.serial_state_gate_v1(),hft_phase1_inventory.freeze_serial_identity_v1() FROM PUBLIC;

REVOKE EXECUTE ON FUNCTION hft_phase1_inventory.serial_state_gate_v1() FROM hft_engineering;

REVOKE EXECUTE ON FUNCTION hft_phase1_inventory.freeze_serial_identity_v1() FROM hft_engineering;

REVOKE USAGE ON SCHEMA hft_phase1_inventory FROM hft_engineering;

RESET ROLE;

REVOKE hft_engineering,hft_r1_phase1_inventory_owner FROM hft_r1_retained_masters_np077_owner GRANTED BY CURRENT_USER;

DO $provider_postflight$ BEGIN
 IF current_user<>session_user OR EXISTS(SELECT 1 FROM pg_roles r WHERE r.rolname IN('hft_engineering','hft_r1_phase1_inventory_owner','hft_r1_phase1_inventory_np_login') AND (pg_has_role(session_user,r.oid,'SET') OR pg_has_role(session_user,r.oid,'USAGE')))
 OR has_schema_privilege('hft_engineering','hft_phase1_inventory','USAGE,CREATE') OR EXISTS(SELECT 1 FROM pg_proc f JOIN pg_namespace z ON z.oid=f.pronamespace WHERE z.nspname='hft_phase1_inventory' AND has_function_privilege('hft_engineering',f.oid,'EXECUTE'))
 OR EXISTS(SELECT 1 FROM pg_attribute a JOIN pg_class c ON c.oid=a.attrelid JOIN pg_namespace z ON z.oid=c.relnamespace WHERE z.nspname='hft_phase1_inventory' AND c.relname='operation' AND a.attname='request_id' AND has_column_privilege('hft_engineering',c.oid,a.attnum,'REFERENCES'))
 OR (SELECT count(*) FROM pg_roles WHERE rolname='hft_r1_phase1_inventory_np_login' AND NOT(rolinherit OR rolsuper OR rolcreaterole OR rolcreatedb OR rolreplication OR rolbypassrls))<>1
 OR EXISTS(SELECT 1 FROM pg_class c JOIN pg_namespace z ON z.oid=c.relnamespace WHERE left(z.nspname,3)<>'pg_' AND z.nspname<>'information_schema' AND ((c.relkind IN('r','p','v','m','f') AND (has_table_privilege('hft_r1_phase1_inventory_np_login',c.oid,'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER,MAINTAIN') OR has_any_column_privilege('hft_r1_phase1_inventory_np_login',c.oid,'SELECT,INSERT,UPDATE,REFERENCES'))) OR (c.relkind='S' AND has_sequence_privilege('hft_r1_phase1_inventory_np_login',c.oid,'SELECT,USAGE,UPDATE'))))
 OR (SELECT count(*) FROM (VALUES ('hft_phase1_inventory','dispatch_v1','jsonb, jsonb','d42a27e38fda76847e0147efb9bc9d9d2213ee43a71c3499d96927b750f49cfe','hft_r1_phase1_inventory_owner',true,true),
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
('hft','enforce_original_issue_line_v3','','0d69419047112c1ee766abfdc7a816ec3ef24f3706b259f42c1f2051e2ed31c2','hft_engineering',false,false),
('hft_employee_login','employee_login_context_v1','text, text, text, text, bigint, bigint','60f09abd2701c1dda282ff648a0fe8cd7cf0a58d241a6c02022238bcdebf5d29','hft_r1_employee_login_owner',true,true)) ex(ns,name,args,sha,own,definer,scoped) JOIN pg_namespace z ON z.nspname=ex.ns JOIN pg_proc f ON f.pronamespace=z.oid AND f.proname=ex.name AND oidvectortypes(f.proargtypes)=ex.args WHERE encode(sha256(convert_to(f.prosrc,'UTF8')),'hex')=ex.sha AND pg_get_userbyid(f.proowner)=ex.own AND f.prosecdef=ex.definer AND f.provolatile='v' AND (NOT ex.scoped OR f.proconfig=ARRAY['search_path=pg_catalog, pg_temp']) AND has_function_privilege('hft_r1_phase1_inventory_np_login',f.oid,'EXECUTE')=(ex.ns='hft_phase1_inventory' AND ex.name='dispatch_v1') AND NOT has_function_privilege('hft_r1_phase1_inventory_np_login',f.oid,'EXECUTE WITH GRANT OPTION') AND NOT EXISTS(SELECT 1 FROM aclexplode(coalesce(f.proacl,acldefault('f',f.proowner))) a WHERE a.grantee=0))<>38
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
 THEN RAISE EXCEPTION 'HF137_NEON_PROVIDER_POSTFLIGHT_DENIED'; END IF; END $provider_postflight$;

COMMIT;
