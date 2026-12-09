-- HF135 provider installation wrapper; exact accepted source ad9f8c3b5b40e0a57c0f2593e44ae7c4c6148801, SQL blob f369748a7bc330c5f121f1e2ecd320d9843e5d45.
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
 THEN RAISE EXCEPTION 'HF135_TARGET_DENIED'; END IF;
END $target$;

SELECT pg_advisory_xact_lock(1212568624,77);

DO $preflight$
BEGIN
 IF to_regclass('hft_phase1_inventory.operation') IS NULL
 OR EXISTS(SELECT 1 FROM pg_attribute WHERE attrelid='hft.material_issue'::regclass AND attname='phase1_request_id' AND NOT attisdropped)
 OR NOT EXISTS(SELECT 1 FROM pg_proc WHERE oid=to_regprocedure('hft_phase1_inventory.dispatch_v1(jsonb,jsonb)') AND prosecdef AND encode(sha256(convert_to(prosrc,'UTF8')),'hex')='47866ea7d5f0684a859e2f1922636f9726126cd1e0f77995307c6b03a4a30782')
 OR NOT EXISTS(SELECT 1 FROM pg_proc WHERE oid=to_regprocedure('hft_phase1_inventory.assert_seal_v1(uuid)') AND encode(sha256(convert_to(prosrc,'UTF8')),'hex')='f733ade4690f6917161396a1e21a703641faa09b44dfcc301d339cd951667112')
 OR NOT EXISTS(SELECT 1 FROM pg_proc WHERE oid=to_regprocedure('hft.enforce_stock_command_parent_v3()') AND encode(sha256(convert_to(prosrc,'UTF8')),'hex')='c6f3595a022770cefc35592e5ae047040a5f5ca42d4178244cffabab8d439d58')
 OR NOT EXISTS(SELECT 1 FROM pg_proc WHERE oid=to_regprocedure('hft.verify_stock_entry_account_v2()') AND encode(sha256(convert_to(prosrc,'UTF8')),'hex')='2b85532481260e5dce21acded350f723df86ce8f1c3166db5f2e4c942b6e92cb')
 OR NOT EXISTS(SELECT 1 FROM pg_proc WHERE oid=to_regprocedure('hft.enforce_original_issue_line_v3()') AND encode(sha256(convert_to(prosrc,'UTF8')),'hex')='0d69419047112c1ee766abfdc7a816ec3ef24f3706b259f42c1f2051e2ed31c2')
 OR EXISTS(SELECT 1 FROM hft.material_issue)
 OR EXISTS(SELECT 1 FROM hft.material_return)
 OR EXISTS(SELECT 1 FROM hft.employee_custody)
 THEN RAISE EXCEPTION 'HF135_PREREQUISITES_DENIED'; END IF;
END $preflight$;

DO $provider_preflight$ BEGIN
 IF current_user<>session_user OR (SELECT count(*) FROM pg_auth_members m JOIN pg_roles r ON r.oid=m.roleid JOIN pg_roles g ON g.oid=m.grantor JOIN pg_roles u ON u.oid=m.member WHERE r.rolname IN('hft_engineering','hft_r1_phase1_inventory_owner') AND u.rolname=session_user AND g.rolname='cloud_admin' AND g.rolsuper AND m.admin_option AND NOT m.inherit_option AND NOT m.set_option)<>2
 OR EXISTS(SELECT 1 FROM pg_roles r WHERE r.rolname IN('hft_engineering','hft_r1_phase1_inventory_owner') AND (r.rolcanlogin OR r.rolinherit OR r.rolsuper OR r.rolcreaterole OR r.rolcreatedb OR r.rolreplication OR r.rolbypassrls OR pg_has_role(session_user,r.oid,'SET') OR pg_has_role(session_user,r.oid,'USAGE')))
 OR has_schema_privilege('hft_engineering','hft_phase1_inventory','USAGE,CREATE')
 OR EXISTS(SELECT 1 FROM pg_attribute a JOIN pg_class c ON c.oid=a.attrelid JOIN pg_namespace z ON z.oid=c.relnamespace WHERE z.nspname='hft_phase1_inventory' AND c.relname='operation' AND a.attname='request_id' AND has_column_privilege('hft_engineering',c.oid,a.attnum,'REFERENCES'))
 THEN RAISE EXCEPTION 'HF135_NEON_PROVIDER_PREFLIGHT_DENIED'; END IF; END $provider_preflight$;

GRANT hft_engineering,hft_r1_phase1_inventory_owner TO hft_r1_retained_masters_np077_owner WITH ADMIN FALSE, INHERIT FALSE, SET TRUE GRANTED BY CURRENT_USER;

SET LOCAL ROLE hft_r1_phase1_inventory_owner;

GRANT USAGE ON SCHEMA hft_phase1_inventory TO hft_engineering;

GRANT REFERENCES(request_id) ON hft_phase1_inventory.operation TO hft_engineering;

RESET ROLE;

SET LOCAL ROLE hft_engineering;

ALTER TABLE hft.stock_command DROP CONSTRAINT phase1_direct_authorization_boundary;

ALTER TABLE hft.stock_command ADD CONSTRAINT phase1_direct_authorization_boundary CHECK(
 (payload_contract_version='HFT_STOCK_COMMAND_V2' AND approval_id IS NOT NULL AND approval_revision IS NOT NULL AND phase1_request_id IS NULL AND phase1_source_account_id IS NULL AND phase1_destination_account_id IS NULL)
 OR (payload_contract_version='HFT_PHASE1_STOCK_V1' AND kind IN('OPENING','TRANSFER','COUNT_ADJUSTMENT','RECEIVE','ISSUE','RETURN')
 AND approval_id IS NULL AND approval_revision IS NULL AND phase1_request_id IS NOT NULL AND command_id=phase1_request_id::text AND idempotency_key=command_id
 AND (phase1_source_account_id IS NOT NULL OR phase1_destination_account_id IS NOT NULL)
 AND phase1_source_account_id IS DISTINCT FROM phase1_destination_account_id
 AND (kind NOT IN('OPENING','RECEIVE') OR (phase1_source_account_id IS NULL AND phase1_destination_account_id IS NOT NULL))
 AND (kind NOT IN('TRANSFER','ISSUE','RETURN') OR (phase1_source_account_id IS NOT NULL AND phase1_destination_account_id IS NOT NULL))
 AND (kind<>'COUNT_ADJUSTMENT' OR ((phase1_source_account_id IS NULL)<>(phase1_destination_account_id IS NULL)))));

RESET ROLE;

SET LOCAL ROLE hft_r1_phase1_inventory_owner;

ALTER TABLE hft_phase1_inventory.operation DROP CONSTRAINT operation_action_check;

ALTER TABLE hft_phase1_inventory.operation ADD CONSTRAINT operation_action_check CHECK(action IN('OPENING','TRANSFER','COUNT','RECONCILE_COUNT','INVOICE_LINE','RECEIVE','ISSUE','RETURN'));

ALTER TABLE hft_phase1_inventory.operation DROP CONSTRAINT operation_check;

ALTER TABLE hft_phase1_inventory.operation ADD CONSTRAINT operation_check CHECK(
 (action IN('COUNT','INVOICE_LINE') AND command_uuid IS NULL AND count_request_id IS NULL)
 OR (action IN('OPENING','TRANSFER','ISSUE','RETURN') AND command_uuid IS NOT NULL AND count_request_id IS NULL)
 OR (action='RECONCILE_COUNT' AND count_request_id IS NOT NULL)
 OR (action='RECEIVE' AND count_request_id IS NULL AND ((command_uuid IS NOT NULL AND result->>'stockChanged'='true' AND (payload->>'quantityMicro')::bigint>0)
 OR (command_uuid IS NULL AND result->>'stockChanged'='false' AND payload->>'quantityMicro'='0'))));

RESET ROLE;

SET LOCAL ROLE hft_engineering;

ALTER TABLE hft.material_issue ADD COLUMN phase1_request_id uuid UNIQUE REFERENCES hft_phase1_inventory.operation(request_id) DEFERRABLE INITIALLY DEFERRED;

ALTER TABLE hft.material_return ADD COLUMN phase1_request_id uuid UNIQUE REFERENCES hft_phase1_inventory.operation(request_id) DEFERRABLE INITIALLY DEFERRED;

ALTER TABLE hft.material_issue ADD CONSTRAINT hf135_direct_issue_boundary CHECK(phase1_request_id IS NULL OR (status='ISSUED' AND approved_by IS NULL));

ALTER TABLE hft.material_return ADD CONSTRAINT hf135_direct_return_boundary CHECK(phase1_request_id IS NULL OR (status='RETURNED' AND accepted_by IS NOT NULL AND condition IN('GOOD','DAMAGED','QUARANTINE') AND evidence_reference IS NOT NULL));

RESET ROLE;

SET LOCAL ROLE hft_r1_phase1_inventory_owner;

CREATE FUNCTION hft_phase1_inventory.assert_custody_source_v1(p_id uuid) RETURNS void LANGUAGE plpgsql VOLATILE SET search_path=pg_catalog,pg_temp AS $custodycheck$
DECLARE c hft.stock_command%ROWTYPE; orig hft.stock_command%ROWTYPE; mi hft.material_issue%ROWTYPE; il hft.material_issue_line%ROWTYPE;
 mr hft.material_return%ROWTYPE; rl hft.material_return_line%ROWTYPE; cu hft.employee_custody%ROWTYPE;
 op hft_phase1_inventory.operation%ROWTYPE; issue_op hft_phase1_inventory.operation%ROWTYPE;
 s hft.stock_command_seal%ROWTYPE; holder_account hft.stock_account%ROWTYPE; physical hft.stock_account%ROWTYPE;
 sr hft.serial_registry%ROWTYPE; returned_total numeric; returned_count bigint; outstanding_total numeric; serial_total numeric; serial_positions bigint;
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
 IF c.serial_no<>'' THEN
  SELECT coalesce(sum(qty_micro),0),count(*) FILTER(WHERE qty_micro>0) INTO serial_total,serial_positions
  FROM hft.stock_account WHERE legal_entity_id=c.legal_entity_id AND item_code=c.item_code AND serial_key=c.serial_no;
  SELECT * INTO STRICT sr FROM hft.serial_registry WHERE legal_entity_id=c.legal_entity_id AND item_code=c.item_code AND serial_no=c.serial_no;
  SELECT * INTO STRICT physical FROM hft.stock_account WHERE legal_entity_id=c.legal_entity_id AND item_code=c.item_code AND serial_key=c.serial_no AND qty_micro>0;
  IF serial_total<>1000000 OR serial_positions<>1 OR sr.warehouse_id<>physical.warehouse_id OR sr.product_version_code<>physical.product_version_code
  OR sr.state<>physical.account_kind OR coalesce(sr.custodian_employee_id,'')<>physical.custodian_employee_id
  THEN RAISE EXCEPTION 'HF135_SERIAL_RECONSTRUCTION_DENIED'; END IF;
 END IF;
END $custodycheck$;

CREATE FUNCTION hft_phase1_inventory.freeze_custody_v1() RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $freeze$
DECLARE direct_source boolean;
BEGIN
 IF TG_TABLE_NAME='material_issue' OR TG_TABLE_NAME='material_return' THEN direct_source:=OLD.phase1_request_id IS NOT NULL;
 ELSIF TG_TABLE_NAME='material_issue_line' THEN direct_source:=EXISTS(SELECT 1 FROM hft.material_issue WHERE id=OLD.issue_id AND phase1_request_id IS NOT NULL);
 ELSIF TG_TABLE_NAME='material_return_line' THEN direct_source:=EXISTS(SELECT 1 FROM hft.material_return WHERE id=OLD.return_id AND phase1_request_id IS NOT NULL);
 ELSIF TG_TABLE_NAME='employee_custody' THEN direct_source:=EXISTS(SELECT 1 FROM hft.stock_command WHERE id=OLD.issue_command_id AND payload_contract_version='HFT_PHASE1_STOCK_V1');
 ELSE RAISE EXCEPTION 'HF135_SOURCE_TRIGGER_DENIED'; END IF;
 IF direct_source THEN
  IF TG_OP='DELETE' OR TG_TABLE_NAME<>'employee_custody' THEN RAISE EXCEPTION 'HF135_SOURCE_IMMUTABLE'; END IF;
  IF (to_jsonb(NEW)-ARRAY['returned_micro','version']) IS DISTINCT FROM (to_jsonb(OLD)-ARRAY['returned_micro','version'])
  OR NEW.version<>OLD.version+1 OR NEW.returned_micro<=OLD.returned_micro
  THEN RAISE EXCEPTION 'HF135_CUSTODY_MUTATION_DENIED'; END IF;
 END IF;
 IF TG_OP='DELETE' THEN RETURN OLD; END IF;
 RETURN NEW;
END $freeze$;

CREATE FUNCTION hft_phase1_inventory.require_custody_reconstruction_v1() RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $custodygate$
BEGIN
 IF EXISTS(SELECT 1 FROM hft.stock_command WHERE id=NEW.issue_command_id AND payload_contract_version='HFT_PHASE1_STOCK_V1') THEN
  PERFORM hft_phase1_inventory.assert_custody_source_v1(NEW.issue_command_id);
 END IF;
 RETURN NULL;
END $custodygate$;

GRANT EXECUTE ON FUNCTION hft_phase1_inventory.freeze_custody_v1() TO hft_engineering;

RESET ROLE;

SET LOCAL ROLE hft_engineering;

CREATE TRIGGER hf135_issue_immutable BEFORE UPDATE OR DELETE ON hft.material_issue FOR EACH ROW EXECUTE FUNCTION hft_phase1_inventory.freeze_custody_v1();

CREATE TRIGGER hf135_issue_line_immutable BEFORE UPDATE OR DELETE ON hft.material_issue_line FOR EACH ROW EXECUTE FUNCTION hft_phase1_inventory.freeze_custody_v1();

CREATE TRIGGER hf135_return_immutable BEFORE UPDATE OR DELETE ON hft.material_return FOR EACH ROW EXECUTE FUNCTION hft_phase1_inventory.freeze_custody_v1();

CREATE TRIGGER hf135_return_line_immutable BEFORE UPDATE OR DELETE ON hft.material_return_line FOR EACH ROW EXECUTE FUNCTION hft_phase1_inventory.freeze_custody_v1();

CREATE TRIGGER hf135_custody_identity BEFORE UPDATE OR DELETE ON hft.employee_custody FOR EACH ROW EXECUTE FUNCTION hft_phase1_inventory.freeze_custody_v1();

RESET ROLE;

SET LOCAL ROLE hft_r1_phase1_inventory_owner;

GRANT EXECUTE ON FUNCTION hft_phase1_inventory.require_custody_reconstruction_v1() TO hft_engineering;

RESET ROLE;

SET LOCAL ROLE hft_engineering;

CREATE CONSTRAINT TRIGGER hf135_custody_reconstruction AFTER INSERT OR UPDATE ON hft.employee_custody DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION hft_phase1_inventory.require_custody_reconstruction_v1();

ALTER TABLE hft.material_issue ENABLE ALWAYS TRIGGER hf135_issue_immutable;

ALTER TABLE hft.material_issue_line ENABLE ALWAYS TRIGGER hf135_issue_line_immutable;

ALTER TABLE hft.material_return ENABLE ALWAYS TRIGGER hf135_return_immutable;

ALTER TABLE hft.material_return_line ENABLE ALWAYS TRIGGER hf135_return_line_immutable;

ALTER TABLE hft.employee_custody ENABLE ALWAYS TRIGGER hf135_custody_identity;

CREATE OR REPLACE FUNCTION hft.enforce_stock_command_parent_v3()
RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
 IF NEW.payload_contract_version='HFT_PHASE1_STOCK_V1' THEN
  IF NEW.kind NOT IN('OPENING','TRANSFER','COUNT_ADJUSTMENT','RECEIVE','ISSUE','RETURN') OR NEW.phase1_request_id IS NULL
  OR NEW.approval_id IS NOT NULL OR NEW.approval_revision IS NOT NULL
  THEN RAISE EXCEPTION 'HF133_DIRECT_PARENT_DENIED'; END IF;
  IF NEW.kind NOT IN('RECEIVE','ISSUE','RETURN') THEN RETURN NEW; END IF;
 END IF;
 IF NEW.kind='RECEIVE' THEN
   PERFORM 1 FROM hft.grn_partial_receipt r
     JOIN hft.grn_line gl ON gl.grn_id=r.grn_id AND gl.line_no=r.line_no
     JOIN hft.grn g ON g.id=r.grn_id
     JOIN hft.supplier_invoice_line il ON il.id=gl.invoice_line_id
   WHERE r.id=NEW.source_receipt_id AND r.grn_id::text=NEW.source_document_id
     AND r.line_no=NEW.source_line_no
     AND r.receipt_key||':'||r.line_no::text=NEW.source_action_key
     AND r.legal_entity_id=NEW.legal_entity_id AND r.warehouse_id=NEW.warehouse_id
     AND r.location_id=NEW.location_id AND r.batch_no=NEW.batch_no AND r.serial_no=NEW.serial_no
     AND r.qc_state='ACCEPTED' AND length(trim(r.evidence_reference))>0
     AND g.legal_entity_id=NEW.legal_entity_id AND g.warehouse_id=NEW.warehouse_id
     AND g.invoice_id=gl.invoice_id AND gl.legal_entity_id=NEW.legal_entity_id
     AND il.invoice_id=g.invoice_id AND il.legal_entity_id=NEW.legal_entity_id
     AND gl.item_code=NEW.item_code AND il.item_code=NEW.item_code
   FOR SHARE OF r,gl,g,il;
   IF NOT FOUND THEN RAISE EXCEPTION 'STOCK_COMMAND_GRN_SCOPE_OR_LINE_MISMATCH'; END IF;
 ELSIF NEW.kind='ISSUE' THEN
   PERFORM 1 FROM hft.material_issue i
     JOIN hft.material_issue_line l ON l.issue_id=i.id
   WHERE i.id::text=NEW.source_document_id
     AND i.legal_entity_id=NEW.legal_entity_id AND i.warehouse_id=NEW.warehouse_id
     AND l.legal_entity_id=NEW.legal_entity_id AND l.warehouse_id=NEW.warehouse_id
     AND l.source_action_key=NEW.source_action_key
     AND l.item_code=NEW.item_code AND l.location_id=NEW.location_id
     AND l.batch_no=NEW.batch_no AND l.serial_no=NEW.serial_no
   FOR SHARE OF i,l;
   IF NOT FOUND THEN RAISE EXCEPTION 'STOCK_COMMAND_ISSUE_SCOPE_OR_LINE_MISMATCH'; END IF;
 ELSIF NEW.kind='RETURN' THEN
   PERFORM 1 FROM hft.material_return mr
     JOIN hft.material_issue i ON i.id=mr.issue_id
     JOIN hft.material_return_line l ON l.return_id=mr.id
   WHERE mr.id::text=NEW.source_document_id
     AND mr.legal_entity_id=NEW.legal_entity_id AND mr.warehouse_id=NEW.warehouse_id
     AND i.legal_entity_id=NEW.legal_entity_id AND i.warehouse_id=NEW.warehouse_id
     AND l.legal_entity_id=NEW.legal_entity_id AND l.warehouse_id=NEW.warehouse_id
     AND l.source_action_key=NEW.source_action_key
     AND l.item_code=NEW.item_code AND l.location_id=NEW.location_id
     AND l.batch_no=NEW.batch_no AND l.serial_no=NEW.serial_no
   FOR SHARE OF mr,i,l;
   IF NOT FOUND THEN RAISE EXCEPTION 'STOCK_COMMAND_RETURN_SCOPE_OR_LINE_MISMATCH'; END IF;
 ELSE
   -- OPENING/REVERSAL are not implemented in this isolated adapter and may not
   -- use a generic source string to bypass typed-document governance.
   RAISE EXCEPTION 'UNQUALIFIED_STOCK_COMMAND_KIND';
 END IF;
 RETURN NEW;
END $$;

CREATE OR REPLACE FUNCTION hft.verify_stock_entry_account_v2() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE a hft.stock_account%ROWTYPE; cmd hft.stock_command%ROWTYPE; holder text:=''; return_condition text:='GOOD'; expected_bucket text;
BEGIN
 SELECT * INTO cmd FROM hft.stock_command WHERE id=NEW.command_id;
 IF cmd.payload_contract_version='HFT_PHASE1_STOCK_V1' THEN
  IF cmd.kind='ISSUE' THEN
   SELECT employee_id INTO STRICT holder FROM hft.material_issue WHERE id::text=cmd.source_document_id;
  ELSIF cmd.kind='RETURN' THEN
   SELECT mi.employee_id,mr.condition INTO STRICT holder,return_condition FROM hft.material_return mr JOIN hft.material_issue mi ON mi.id=mr.issue_id WHERE mr.id::text=cmd.source_document_id;
  END IF;
  expected_bucket:=CASE WHEN NEW.account_id IS NULL THEN 'EXTERNAL'
   WHEN cmd.kind='ISSUE' AND NEW.qty_delta_micro>0 OR cmd.kind='RETURN' AND NEW.qty_delta_micro<0 THEN 'CUSTODY'
   WHEN cmd.kind='RETURN' AND NEW.qty_delta_micro>0 AND return_condition<>'GOOD' THEN return_condition ELSE 'AVAILABLE' END;
  IF NEW.product_version_code IS DISTINCT FROM cmd.product_version_code
   OR NEW.account_id IS DISTINCT FROM (CASE WHEN NEW.qty_delta_micro<0 THEN cmd.phase1_source_account_id ELSE cmd.phase1_destination_account_id END)
   OR abs(NEW.qty_delta_micro::numeric)<>cmd.quantity_micro
   OR COALESCE(NEW.employee_id,'')<>holder OR NEW.bucket<>expected_bucket OR COALESCE(NEW.batch_no,'')<>cmd.batch_no OR COALESCE(NEW.serial_no,'')<>cmd.serial_no
  THEN RAISE EXCEPTION 'HF133_DIRECT_ENTRY_IDENTITY_DENIED'; END IF;
  IF NEW.account_id IS NULL THEN
   IF NEW.bucket<>'EXTERNAL' THEN RAISE EXCEPTION 'HF133_EXTERNAL_ENTRY_DENIED'; END IF;
  ELSE
   SELECT * INTO a FROM hft.stock_account WHERE id=NEW.account_id;
   IF a.id IS NULL OR a.account_kind<>expected_bucket OR a.condition<>(CASE WHEN expected_bucket IN('DAMAGED','QUARANTINE') THEN expected_bucket ELSE 'GOOD' END) OR a.custodian_employee_id<>(CASE WHEN expected_bucket='CUSTODY' THEN holder ELSE '' END)
    OR (a.legal_entity_id,a.site_id,a.warehouse_id,a.item_code,a.product_version_code,a.batch_key,a.serial_key)
     IS DISTINCT FROM (cmd.legal_entity_id,cmd.site_id,cmd.warehouse_id,cmd.item_code,cmd.product_version_code,cmd.batch_no,cmd.serial_no)
   THEN RAISE EXCEPTION 'HF133_DIRECT_ACCOUNT_IDENTITY_DENIED'; END IF;
  END IF;
  RETURN NEW;
 END IF;
 IF NEW.bucket='EXTERNAL' THEN
   IF NEW.account_id IS NOT NULL THEN RAISE EXCEPTION 'EXTERNAL_MUST_NOT_OWN_STOCK'; END IF;
   RETURN NEW;
 END IF;
 SELECT * INTO a FROM hft.stock_account WHERE id=NEW.account_id;
 SELECT * INTO cmd FROM hft.stock_command WHERE id=NEW.command_id;
 IF cmd.id IS NULL OR a.id IS NULL OR a.account_kind<>NEW.bucket OR a.serial_key<>COALESCE(NEW.serial_no,'')
    OR a.batch_key<>COALESCE(NEW.batch_no,'') OR
    a.legal_entity_id<>cmd.legal_entity_id OR a.warehouse_id<>cmd.warehouse_id OR
    a.item_code<>cmd.item_code OR a.location_key<>cmd.location_id OR
    (NEW.bucket='CUSTODY' AND a.custodian_employee_id<>COALESCE(NEW.employee_id,'')) THEN
    RAISE EXCEPTION 'STOCK_ENTRY_ACCOUNT_IDENTITY_MISMATCH';
 END IF;
 RETURN NEW;
END $$;

RESET ROLE;

SET LOCAL ROLE hft_r1_phase1_inventory_owner;

CREATE OR REPLACE FUNCTION hft_phase1_inventory.assert_seal_v1(p_id uuid) RETURNS void LANGUAGE plpgsql VOLATILE SET search_path=pg_catalog,pg_temp AS $directseal$
DECLARE c hft.stock_command%ROWTYPE; s hft.stock_command_seal%ROWTYPE;
 o hft_phase1_inventory.operation%ROWTYPE; audit hft.audit_outbox%ROWTYPE; sealed_result jsonb;
 before_qty numeric; after_qty numeric; leg record; movement_digest text; expected_account uuid; expected_location text; expected_bucket text; holder text; available_historic numeric;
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
     IS DISTINCT FROM (c.legal_entity_id,c.site_id,c.warehouse_id,c.item_code,c.product_version_code,c.batch_no,c.serial_no)
    OR leg.account_before_version IS NULL OR leg.account_after_version IS DISTINCT FROM leg.account_before_version+1
   THEN RAISE EXCEPTION 'HF133_SEAL_ACCOUNT_DENIED'; END IF;
   SELECT COALESCE(sum(qty_delta_micro),0) INTO before_qty FROM hft.stock_entry WHERE account_id=leg.account_id AND account_after_version<=leg.account_before_version;
   after_qty:=before_qty+leg.qty_delta_micro;
   IF before_qty<0 OR after_qty<0 OR NOT EXISTS(SELECT 1 FROM jsonb_array_elements(sealed_result->'movements') mv WHERE
     mv->>'accountId'=leg.account_id::text AND mv->>'entryId'=leg.id::text AND mv->>'location'=leg.location_key AND mv->>'bucket'=leg.bucket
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
  IF o.action<>'TRANSFER' OR c.source_document_id<>o.request_id::text OR c.phase1_source_account_id IS NULL OR c.phase1_destination_account_id IS NULL
   OR o.payload->>'sourceAccountId' IS DISTINCT FROM c.phase1_source_account_id::text OR o.payload->>'destinationLocation' IS DISTINCT FROM expected_location
   OR c.location_id=expected_location OR NOT EXISTS(SELECT 1 FROM hft.stock_account WHERE id=c.phase1_source_account_id AND location_key=c.location_id)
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
 END IF;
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
 IF action IN('OPENING','TRANSFER','RECONCILE_COUNT') AND NOT roles&&ARRAY['OWNER_ADMIN','STORES_IN_CHARGE']
 OR action='INVOICE_LINE' AND NOT roles&&ARRAY['OWNER_ADMIN','STORES_IN_CHARGE','PROCUREMENT']
 OR action IN('RECEIVE','ISSUE','RETURN') AND NOT roles&&ARRAY['OWNER_ADMIN','STORES_IN_CHARGE','STORES_OPERATOR']
 OR action='COUNT' AND NOT roles&&ARRAY['OWNER_ADMIN','STORES_IN_CHARGE','STORES_OPERATOR','STORES_CHECKER','INVENTORY_AUDITOR']
 THEN RAISE EXCEPTION 'HF133_ACTION_DENIED' USING ERRCODE='42501'; END IF;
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
    sa.qty_micro::text AS "quantityMicro",sa.reserved_micro::text AS "reservedMicro",sa.version::text AS "accountVersion"
   FROM hft.stock_account sa JOIN hft.item i USING(legal_entity_id,item_code)
   WHERE (sa.legal_entity_id,sa.site_id,sa.warehouse_id)=(he,hs,hw) AND (COALESCE(p->>'query','')='' OR position(lower(p->>'query') IN lower(sa.item_code||' '||COALESCE(i.description,'')))>0)
   AND (COALESCE(p->>'locationId','')='' OR sa.location_key=p->>'locationId')
   AND (COALESCE(p->>'after','')='' OR sa.id>(p->>'after')::uuid)
   ORDER BY sa.id LIMIT 101) x;
  RETURN jsonb_build_object('state','BALANCES_VERIFIED','rows',rows);
 END IF;
 IF action='HISTORY' THEN
  SELECT COALESCE(jsonb_agg(to_jsonb(x) ORDER BY x."requestId"),'[]'::jsonb) INTO rows FROM (
   SELECT op.request_id::text AS "requestId",op.action,op.actor_subject AS actor,op.recorded_at AS "recordedAt",op.result
   FROM hft_phase1_inventory.operation op WHERE (op.host_entity,op.host_site,op.host_warehouse)=(he,hs,hw)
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
 IF action NOT IN('OPENING','TRANSFER','COUNT','RECONCILE_COUNT','INVOICE_LINE','RECEIVE','ISSUE','RETURN') OR code IS NULL OR code!~'^[A-Za-z0-9][A-Za-z0-9._:-]{1,127}$'
 OR p->>'requestId' IS NULL THEN RAISE EXCEPTION 'HF133_INPUT_DENIED'; END IF;
 req:=(p->>'requestId')::uuid;payload_digest:=encode(sha256(convert_to(p::text,'UTF8')),'hex');
 SELECT * INTO previous FROM hft_phase1_inventory.operation WHERE request_id=req;
 IF FOUND THEN
  IF previous.actor_subject<>sub OR previous.payload_sha256<>payload_digest OR (previous.host_entity,previous.host_site,previous.host_warehouse)<>(he,hs,hw) THEN RAISE EXCEPTION 'HF133_REQUEST_CONFLICT' USING ERRCODE='23505'; END IF;
  IF previous.command_uuid IS NOT NULL THEN PERFORM hft_phase1_inventory.assert_seal_v1(previous.command_uuid); END IF;
  RETURN previous.result;
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('HFT:GATE:'||he||':'||hs||':'||hw,0));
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
 ELSIF action='RECONCILE_COUNT' AND delta=0 THEN
  result:=jsonb_build_object('state','COMMITTED','requestId',req::text,'action',action,'kind','INVENTORY','code',code,'productVersion',selected_version,'uom',uom,'countRequestId',count_id::text,'quantityMicro','0','stockChanged',false,'authorizationMode','PHASE1_DIRECT');
 ELSE
  IF qty<=0 OR EXISTS(SELECT 1 FROM hft.stock_hold WHERE legal_entity_id=he AND site_id=hs AND warehouse_id=hw AND active AND (item_code IS NULL OR item_code=code)) THEN RAISE EXCEPTION 'HF133_QUANTITY_OR_HOLD_DENIED'; END IF;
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
  ELSIF action='TRANSFER' THEN
   dest_loc:=p->>'destinationLocation';stock_kind:='TRANSFER';source_doc:=req::text;
   IF dest_loc IS NULL OR dest_loc=loc THEN RAISE EXCEPTION 'HF133_IDENTICAL_LOCATION_DENIED'; END IF;
   PERFORM hft_phase1_inventory.assert_leaf_v1(he,hw,dest_loc);
   IF serial<>'' AND NOT EXISTS(SELECT 1 FROM hft.serial_registry WHERE (legal_entity_id,item_code,serial_no,warehouse_id,product_version_code,state)=(he,code,serial,hw,selected_version,'AVAILABLE') AND custodian_employee_id IS NULL) THEN RAISE EXCEPTION 'HF133_SERIAL_STATE_DENIED'; END IF;
  ELSE
   stock_kind:='COUNT_ADJUSTMENT';source_doc:=count_id::text;
   IF serial<>'' THEN RAISE EXCEPTION 'HF133_SERIAL_VARIANCE_REQUIRES_TRACE_RECONCILIATION'; END IF;
   IF delta>0 THEN source_id:=NULL;dest_id:=chosen.id; ELSE dest_id:=NULL; END IF;
  END IF;
  IF action IN('OPENING','TRANSFER','RECEIVE','ISSUE','RETURN') THEN
   INSERT INTO hft.stock_account(legal_entity_id,site_id,warehouse_id,item_code,product_version_code,location_key,batch_key,serial_key,condition,account_kind,custodian_employee_id)
   VALUES(he,hs,hw,code,selected_version,dest_loc,lot,serial,target_condition,target_bucket,target_holder)
   ON CONFLICT(legal_entity_id,site_id,warehouse_id,item_code,product_version_code,location_key,batch_key,serial_key,condition,account_kind,custodian_employee_id) DO NOTHING;
   SELECT id INTO STRICT dest_id FROM hft.stock_account WHERE (legal_entity_id,site_id,warehouse_id,item_code,product_version_code,location_key,batch_key,serial_key,condition,account_kind,custodian_employee_id)=(he,hs,hw,code,selected_version,dest_loc,lot,serial,target_condition,target_bucket,target_holder);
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
  IF serial<>'' AND action='ISSUE' THEN
   UPDATE hft.serial_registry SET state='CUSTODY',custodian_employee_id=holder,version=version+1
   WHERE (legal_entity_id,item_code,serial_no,warehouse_id,product_version_code,state)=(he,code,serial,hw,selected_version,'AVAILABLE') AND custodian_employee_id IS NULL;
   IF NOT FOUND THEN RAISE EXCEPTION 'HF135_SERIAL_ISSUE_DENIED'; END IF;
  ELSIF serial<>'' AND action='RETURN' THEN
   UPDATE hft.serial_registry SET state=target_bucket,custodian_employee_id=NULL,version=version+1
   WHERE (legal_entity_id,item_code,serial_no,warehouse_id,product_version_code,state,custodian_employee_id)=(he,code,serial,hw,selected_version,'CUSTODY',holder);
   IF NOT FOUND THEN RAISE EXCEPTION 'HF135_SERIAL_RETURN_DENIED'; END IF;
  END IF;
  INSERT INTO hft.stock_command(legal_entity_id,command_id,idempotency_key,payload_sha256,kind,source_document_id,source_action_key,actor_subject,approval_id,approval_revision,payload_contract_version,warehouse_id,item_code,location_id,batch_no,serial_no,site_id,quantity_micro,product_version_code,phase1_request_id,phase1_source_account_id,phase1_destination_account_id,source_receipt_id,source_line_no)
  VALUES(he,req::text,req::text,payload_digest,stock_kind,source_doc,source_action,sub,NULL,NULL,'HFT_PHASE1_STOCK_V1',hw,code,loc,lot,serial,hs,qty,selected_version,req,source_id,dest_id,receipt_id,CASE WHEN action='RECEIVE' THEN receipt_line ELSE NULL END) RETURNING id INTO cmd_id;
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
    'afterMicro',sa.qty_micro::text) ORDER BY en.id),
   encode(sha256(convert_to(string_agg(en.id::text||'/'||en.bucket||'/'||COALESCE(en.account_id::text,'-')||'/'||en.qty_delta_micro::text||'/'||COALESCE(en.employee_id,'')||'/'||COALESCE(en.batch_no,'')||'/'||COALESCE(en.serial_no,''),E'\n' ORDER BY en.id),'UTF8')),'hex')
  INTO movements,movement_digest FROM hft.stock_entry en LEFT JOIN hft.stock_account sa ON sa.id=en.account_id WHERE en.command_id=cmd_id;
  result:=jsonb_build_object('state','COMMITTED','requestId',req::text,'commandId',req::text,'action',action,'kind','INVENTORY','code',code,'stockKind',stock_kind,'productVersion',selected_version,'uom',uom,'quantityMicro',qty::text,'movements',movements,'stockChanged',true,'authorizationMode','PHASE1_DIRECT');
  IF action='RECEIVE' THEN result:=result||jsonb_build_object('invoiceLineId',il.id::text,'grnId',doc_id::text,'receiptId',receipt_id::text,'physicalReceiptId',p->>'physicalReceiptId','deliveredMicro',delivered::text,'rejectedMicro',(delivered-qty)::text,'qcNote',qc_note); END IF;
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

RESET ROLE;

SET LOCAL ROLE hft_engineering;

-- Existing isolated NOLOGIN writer owner; no new runtime DML.
GRANT SELECT,INSERT ON hft.material_issue,hft.material_issue_line,hft.material_return,hft.material_return_line,hft.employee_custody TO hft_r1_phase1_inventory_owner;

-- Exact row lock columns for inherited typed parent and original issue validators.
GRANT UPDATE(id) ON hft.material_issue,hft.material_return TO hft_r1_phase1_inventory_owner;

GRANT UPDATE(issue_id) ON hft.material_issue_line TO hft_r1_phase1_inventory_owner;

GRANT UPDATE(return_id) ON hft.material_return_line TO hft_r1_phase1_inventory_owner;

GRANT UPDATE(returned_micro,version) ON hft.employee_custody TO hft_r1_phase1_inventory_owner;

GRANT UPDATE(state,custodian_employee_id,version) ON hft.serial_registry TO hft_r1_phase1_inventory_owner;

RESET ROLE;

SET LOCAL ROLE hft_r1_phase1_inventory_owner;

ALTER FUNCTION hft_phase1_inventory.assert_custody_source_v1(uuid) OWNER TO hft_r1_phase1_inventory_owner;

ALTER FUNCTION hft_phase1_inventory.freeze_custody_v1() OWNER TO hft_r1_phase1_inventory_owner;

ALTER FUNCTION hft_phase1_inventory.require_custody_reconstruction_v1() OWNER TO hft_r1_phase1_inventory_owner;

REVOKE ALL ON FUNCTION hft_phase1_inventory.assert_custody_source_v1(uuid),hft_phase1_inventory.freeze_custody_v1(),hft_phase1_inventory.require_custody_reconstruction_v1() FROM PUBLIC;

REVOKE REFERENCES(request_id) ON hft_phase1_inventory.operation FROM hft_engineering;

REVOKE EXECUTE ON FUNCTION hft_phase1_inventory.freeze_custody_v1() FROM hft_engineering;

REVOKE EXECUTE ON FUNCTION hft_phase1_inventory.require_custody_reconstruction_v1() FROM hft_engineering;

REVOKE USAGE ON SCHEMA hft_phase1_inventory FROM hft_engineering;

RESET ROLE;

REVOKE hft_engineering,hft_r1_phase1_inventory_owner FROM hft_r1_retained_masters_np077_owner GRANTED BY CURRENT_USER;

DO $provider_postflight$ BEGIN
 IF current_user<>session_user OR EXISTS(SELECT 1 FROM pg_roles r WHERE r.rolname IN('hft_engineering','hft_r1_phase1_inventory_owner','hft_r1_phase1_inventory_np_login') AND (pg_has_role(session_user,r.oid,'SET') OR pg_has_role(session_user,r.oid,'USAGE')))
 OR has_schema_privilege('hft_engineering','hft_phase1_inventory','USAGE,CREATE') OR EXISTS(SELECT 1 FROM pg_proc f JOIN pg_namespace z ON z.oid=f.pronamespace WHERE z.nspname='hft_phase1_inventory' AND has_function_privilege('hft_engineering',f.oid,'EXECUTE'))
 OR EXISTS(SELECT 1 FROM pg_attribute a JOIN pg_class c ON c.oid=a.attrelid JOIN pg_namespace z ON z.oid=c.relnamespace WHERE z.nspname='hft_phase1_inventory' AND c.relname='operation' AND a.attname='request_id' AND has_column_privilege('hft_engineering',c.oid,a.attnum,'REFERENCES'))
 OR (SELECT count(*) FROM pg_roles WHERE rolname='hft_r1_phase1_inventory_np_login' AND NOT(rolinherit OR rolsuper OR rolcreaterole OR rolcreatedb OR rolreplication OR rolbypassrls))<>1
 OR EXISTS(SELECT 1 FROM pg_class c JOIN pg_namespace z ON z.oid=c.relnamespace WHERE left(z.nspname,3)<>'pg_' AND z.nspname<>'information_schema' AND ((c.relkind IN('r','p','v','m','f') AND (has_table_privilege('hft_r1_phase1_inventory_np_login',c.oid,'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER,MAINTAIN') OR has_any_column_privilege('hft_r1_phase1_inventory_np_login',c.oid,'SELECT,INSERT,UPDATE,REFERENCES'))) OR (c.relkind='S' AND has_sequence_privilege('hft_r1_phase1_inventory_np_login',c.oid,'SELECT,USAGE,UPDATE'))))
 OR (SELECT count(*) FROM (VALUES ('hft_phase1_inventory','dispatch_v1','jsonb, jsonb','4f8154eccc4a7bd54e28a685e72880a5408469df2861e306e9879d5ff64b58a6','hft_r1_phase1_inventory_owner',true,true),
('hft_phase1_inventory','assert_seal_v1','uuid','28d91eaa88e524edba2bbe03b779e09ca7f08c474c9a36784bf55ec06fe300d4','hft_r1_phase1_inventory_owner',false,true),
('hft_phase1_inventory','assert_account_version_v1','','3a21dce5e1bb9eebe272531e8a046443f268f397b289814b549dbb715fd0966a','hft_r1_phase1_inventory_owner',false,true),
('hft_phase1_inventory','assert_leaf_v1','text, text, text','e7cf38d128d298a29b6365be65a57d8e6fc0608975322a9bc819e46058beb117','hft_r1_phase1_inventory_owner',false,true),
('hft_phase1_inventory','freeze_opening_source_v1','','04538e48d5cceacb10868bdb709b2b224eb31a026689713dd081387ddbbd7bc8','hft_r1_phase1_inventory_owner',false,true),
('hft_phase1_inventory','assert_invoice_source_v1','uuid','9ce5cdc0a4a987ecccf10b120dcf0998cef855d4c493fc21a448876bab8cd14f','hft_r1_phase1_inventory_owner',false,true),
('hft_phase1_inventory','assert_receipt_source_v1','uuid, integer','8c65bd33c06b378d58330eb93acfc82fd6ff1ac66d0d8a7d554e518caa1432a0','hft_r1_phase1_inventory_owner',false,true),
('hft_phase1_inventory','freeze_receiving_v1','','c41302c388b241f5846fcc13f1427daad04bf34ff8b904e8e310a66fa7cd3c40','hft_r1_phase1_inventory_owner',false,true),
('hft_phase1_inventory','assert_custody_source_v1','uuid','6071968afdb4a04312e382859729c1b9663505aa8c6ff46176ec7a674d6b6a17','hft_r1_phase1_inventory_owner',false,true),
('hft_phase1_inventory','freeze_custody_v1','','bfef7d29e9f2a06e8530150740ce903f34a7c4fafe29b765e32f80d0c19d5dab','hft_r1_phase1_inventory_owner',false,true),
('hft_phase1_inventory','require_custody_reconstruction_v1','','ca1ed5eb97459fdd25288ca42147d7b89a2fa1869fa20294d1422f7440cbbc23','hft_r1_phase1_inventory_owner',false,true),
('hft','assert_grn_receipt_cumulative_v2','uuid','1e5ecc69b2d037b5e99a0856303e363afcd7ed1e686b979c90eccc218cd48479','hft_engineering',false,false),
('hft_phase1_inventory','deny_operation_change_v1','','602caae644ce9ea2c6df15e66f9fef011dd0d4e8aaf02bdb51bed5455146d75b','hft_r1_phase1_inventory_owner',false,true),
('hft','enforce_stock_command_parent_v3','','1785cb8b82a4b6b2c8fba851ab0e6a93380626d7e68d183f78d36d2d51bbd67a','hft_engineering',false,false),
('hft','verify_stock_entry_account_v2','','b9143e94930d36e3d2da0d1a8be2abd6464865241637d6ca548628c06daf2321','hft_engineering',false,false),
('hft','require_stock_command_seal_v1','','aeea9ff9429bb0960322c199ee34b6661971c2a35d16c6980c247939747d8570','hft_engineering',false,false),
('hft','ops_a_assert_immutable_versioned_entry_v1','','899f43bd4eca1407a8892128204379fde85d20662d1a46ac03aff53add1503b7','hft_engineering',false,true),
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
('hft_employee_login','employee_login_context_v1','text, text, text, text, bigint, bigint','60f09abd2701c1dda282ff648a0fe8cd7cf0a58d241a6c02022238bcdebf5d29','hft_r1_employee_login_owner',true,true)) ex(ns,name,args,sha,own,definer,scoped) JOIN pg_namespace z ON z.nspname=ex.ns JOIN pg_proc f ON f.pronamespace=z.oid AND f.proname=ex.name AND oidvectortypes(f.proargtypes)=ex.args WHERE encode(sha256(convert_to(f.prosrc,'UTF8')),'hex')=ex.sha AND pg_get_userbyid(f.proowner)=ex.own AND f.prosecdef=ex.definer AND f.provolatile='v' AND (NOT ex.scoped OR f.proconfig=ARRAY['search_path=pg_catalog, pg_temp']) AND has_function_privilege('hft_r1_phase1_inventory_np_login',f.oid,'EXECUTE')=(ex.ns='hft_phase1_inventory' AND ex.name='dispatch_v1') AND NOT has_function_privilege('hft_r1_phase1_inventory_np_login',f.oid,'EXECUTE WITH GRANT OPTION') AND NOT EXISTS(SELECT 1 FROM aclexplode(coalesce(f.proacl,acldefault('f',f.proowner))) a WHERE a.grantee=0))<>35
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
('hft.material_return_line','material_return_line_origin_v3','enforce_original_issue_line_v3',23,false)) ex(relation,name,fn,typ,always) JOIN pg_namespace z ON z.nspname=split_part(ex.relation,'.',1) JOIN pg_class c ON c.relnamespace=z.oid AND c.relname=split_part(ex.relation,'.',2) JOIN pg_trigger t ON t.tgrelid=c.oid AND t.tgname=ex.name JOIN pg_proc f ON f.oid=t.tgfoid WHERE NOT t.tgisinternal AND f.proname=ex.fn AND t.tgtype=ex.typ AND t.tgqual IS NULL AND t.tgnargs=0 AND t.tgenabled=CASE WHEN ex.always THEN 'A' ELSE 'O' END AND (ex.typ NOT IN(5,17,21,29) OR (t.tgdeferrable AND t.tginitdeferred)))<>46
 THEN RAISE EXCEPTION 'HF135_NEON_PROVIDER_POSTFLIGHT_DENIED'; END IF; END $provider_postflight$;

COMMIT;
