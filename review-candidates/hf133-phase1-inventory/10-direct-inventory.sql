-- HF133: versioned Phase 1 inventory, additive empty-ledger cutover.
-- Exact existing native account version DDL and legacy trigger bodies are preserved.
-- No stock records, keys, employee records or opening balances are created by installation.
BEGIN;
DO $target$
BEGIN
 IF current_database()<>'hft_r1_retained_masters_np077'
 OR (SELECT oid::text FROM pg_database WHERE datname=current_database())<>'16397'
 OR current_setting('server_version_num')<>'180007' OR pg_is_in_recovery()
 OR session_user<>'hft_r1_retained_masters_np077_owner'
 THEN RAISE EXCEPTION 'HF133_TARGET_DENIED'; END IF;
END $target$;
SELECT pg_advisory_xact_lock(1212568624,77);
DO $preflight$
BEGIN
 IF to_regnamespace('hft_phase1_inventory') IS NOT NULL
 OR EXISTS(SELECT 1 FROM pg_roles WHERE rolname IN('hft_r1_phase1_inventory_owner','hft_r1_phase1_inventory_np_login'))
 OR to_regclass('hft_phase1.host_assignment') IS NULL
 OR to_regclass('hft.item_version_catalog') IS NULL
 OR to_regprocedure('hft.ops_a2_post_stock_command_v2(jsonb,jsonb)') IS NOT NULL
 OR (SELECT count(*) FROM hft.stock_command)<>0 OR EXISTS(SELECT 1 FROM hft.stock_entry)
 OR EXISTS(SELECT 1 FROM hft.stock_account) OR EXISTS(SELECT 1 FROM hft.serial_registry)
 OR EXISTS(SELECT 1 FROM hft.employee_custody) OR EXISTS(SELECT 1 FROM hft.stock_command_seal)
 OR EXISTS(SELECT 1 FROM hft.audit_outbox) OR EXISTS(SELECT 1 FROM hft.stock_command_outcome)
 OR EXISTS(SELECT 1 FROM hft.opening_count_session) OR EXISTS(SELECT 1 FROM hft.grn_partial_receipt)
 OR EXISTS(SELECT 1 FROM hft.stock_approval)
 OR EXISTS(SELECT 1 FROM pg_attribute WHERE attrelid='hft.stock_account'::regclass AND attname='product_version_code' AND NOT attisdropped)
 OR (SELECT prosrc FROM pg_proc WHERE oid='hft.enforce_stock_command_parent_v3()'::regprocedure) IS DISTINCT FROM $parent_pin$
BEGIN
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
END $parent_pin$
 OR (SELECT prosrc FROM pg_proc WHERE oid='hft.verify_stock_entry_account_v2()'::regprocedure) IS DISTINCT FROM $entry_pin$
DECLARE a hft.stock_account%ROWTYPE; cmd hft.stock_command%ROWTYPE;
BEGIN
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
END $entry_pin$
 OR (SELECT prosrc FROM pg_proc WHERE oid='hft.require_stock_command_seal_v1()'::regprocedure) IS DISTINCT FROM $seal_pin$
BEGIN
  PERFORM hft.lock_seal_posting_dependencies_v2(NEW.id);
  PERFORM hft.assert_command_seal_v1(NEW.id);
  RETURN NULL;
END $seal_pin$
 THEN RAISE EXCEPTION 'HF133_CUTOVER_PRECONDITIONS_DENIED'; END IF;
END $preflight$;
CREATE ROLE hft_r1_phase1_inventory_owner NOLOGIN NOINHERIT NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS;
CREATE ROLE hft_r1_phase1_inventory_np_login NOLOGIN NOINHERIT NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS;
CREATE SCHEMA hft_phase1_inventory;
REVOKE ALL ON SCHEMA hft_phase1_inventory FROM PUBLIC;
ALTER TABLE hft.stock_account
 ADD COLUMN site_id text NOT NULL,
 ADD COLUMN product_version_code text NOT NULL;
ALTER TABLE hft.stock_account ADD CONSTRAINT ops_a_stock_scope_v1
 FOREIGN KEY(legal_entity_id,warehouse_id,site_id)
 REFERENCES hft.warehouse(legal_entity_id,warehouse_id,site_id);
ALTER TABLE hft.stock_account ADD CONSTRAINT ops_a_stock_version_fk_v1
 FOREIGN KEY(legal_entity_id,item_code,product_version_code)
 REFERENCES hft.item_version_catalog(legal_entity_id,item_code,version_code);
DROP INDEX hft.stock_account_full_identity_v2;
CREATE UNIQUE INDEX ops_a_versioned_stock_account_identity_v1
 ON hft.stock_account(legal_entity_id,site_id,warehouse_id,item_code,
   product_version_code,location_key,batch_key,serial_key,condition,
   account_kind,custodian_employee_id);
-- Serial uniqueness remains global per entity/item/serial across product
-- versions and warehouses; NEVER include version in serial registry PK.
ALTER TABLE hft.serial_registry ADD COLUMN product_version_code text NOT NULL;
ALTER TABLE hft.serial_registry ADD CONSTRAINT ops_a_serial_version_fk_v1
 FOREIGN KEY(legal_entity_id,item_code,product_version_code)
 REFERENCES hft.item_version_catalog(legal_entity_id,item_code,version_code);

ALTER TABLE hft.stock_command ADD COLUMN product_version_code text NOT NULL;
ALTER TABLE hft.stock_command ADD CONSTRAINT ops_a_command_version_fk_v1
 FOREIGN KEY(legal_entity_id,item_code,product_version_code)
 REFERENCES hft.item_version_catalog(legal_entity_id,item_code,version_code);
-- Existing unique command/idempotency/source-action constraints are preserved.
ALTER TABLE hft.stock_entry
 ADD COLUMN product_version_code text NOT NULL,
 ADD COLUMN account_before_version bigint,
 ADD COLUMN account_after_version bigint,
 ADD CONSTRAINT ops_a_entry_version_boundary_v1 CHECK(
  (account_id IS NULL AND bucket='EXTERNAL' AND
   account_before_version IS NULL AND account_after_version IS NULL)
  OR
  (account_id IS NOT NULL AND bucket<>'EXTERNAL' AND
   account_before_version IS NOT NULL AND account_after_version IS NOT NULL
   AND account_after_version=account_before_version+1
   AND account_before_version>=0));
CREATE UNIQUE INDEX ops_a_account_sequential_version_v1
 ON hft.stock_entry(account_id,account_after_version)
 WHERE account_id IS NOT NULL;

ALTER TABLE hft.employee_custody
 ADD COLUMN product_version_code text NOT NULL;
ALTER TABLE hft.employee_custody ADD CONSTRAINT ops_a_custody_version_fk_v1
 FOREIGN KEY(legal_entity_id,item_code,product_version_code)
 REFERENCES hft.item_version_catalog(legal_entity_id,item_code,version_code);
ALTER TABLE hft.stock_command_seal ADD COLUMN product_version_code text NOT NULL;

-- Exact version identity and existing site/location/traceability must agree
-- on every immutable entry, not just on the mutable current stock account.
CREATE OR REPLACE FUNCTION hft.ops_a_assert_immutable_versioned_entry_v1()
RETURNS trigger LANGUAGE plpgsql VOLATILE
 SET search_path=pg_catalog,pg_temp AS $entry$
DECLARE c hft.stock_command%ROWTYPE;a hft.stock_account%ROWTYPE;
BEGIN
 SELECT * INTO c FROM hft.stock_command WHERE id=NEW.command_id;
 IF c.id IS NULL OR NEW.product_version_code<>c.product_version_code THEN
  RAISE EXCEPTION 'OPS_A_COMMAND_ENTRY_VERSION_MISMATCH';
 END IF;
 IF NEW.account_id IS NOT NULL THEN
  SELECT * INTO a FROM hft.stock_account WHERE id=NEW.account_id;
  IF a.id IS NULL
   OR a.legal_entity_id<>c.legal_entity_id
   OR a.site_id<>c.site_id OR a.warehouse_id<>c.warehouse_id
   OR a.item_code<>c.item_code
   OR a.product_version_code<>NEW.product_version_code
   OR a.batch_key<>c.batch_no OR a.serial_key<>c.serial_no
   OR a.account_kind<>NEW.bucket
  THEN RAISE EXCEPTION 'OPS_A_LEDGER_ACCOUNT_VERSION_SCOPE_MISMATCH'; END IF;
 END IF;
 RETURN NULL;
END $entry$;
CREATE CONSTRAINT TRIGGER ops_a_entry_version_commit_gate_v1
 AFTER INSERT ON hft.stock_entry DEFERRABLE INITIALLY DEFERRED
 FOR EACH ROW EXECUTE FUNCTION hft.ops_a_assert_immutable_versioned_entry_v1();

-- Version/site become immutable parts of an account UUID's original identity.
-- Existing canonical immutability trigger remains in place as defense in depth.
CREATE OR REPLACE FUNCTION hft.ops_a_deny_versioned_account_identity_change_v1()
RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $ident$
BEGIN
 IF TG_OP='DELETE' THEN RAISE EXCEPTION 'OPS_A_ACCOUNT_DELETE_DENIED'; END IF;
 IF (NEW.site_id,NEW.product_version_code) IS DISTINCT FROM
    (OLD.site_id,OLD.product_version_code)
 THEN RAISE EXCEPTION 'OPS_A_ACCOUNT_VERSION_OR_SITE_IMMUTABLE'; END IF;
 RETURN NEW;
END $ident$;
CREATE TRIGGER ops_a_account_identity_version_immutable_v1
 BEFORE UPDATE OR DELETE ON hft.stock_account FOR EACH ROW
 EXECUTE FUNCTION hft.ops_a_deny_versioned_account_identity_change_v1();


REVOKE ALL ON FUNCTION hft.ops_a_assert_immutable_versioned_entry_v1(),hft.ops_a_deny_versioned_account_identity_change_v1() FROM PUBLIC;
-- Explicit direct authorization: do not represent ordinary access as a business approval.
ALTER TABLE hft.stock_command ALTER COLUMN approval_id DROP NOT NULL, ALTER COLUMN approval_revision DROP NOT NULL;
ALTER TABLE hft.stock_command DROP CONSTRAINT stock_command_kind_check;
ALTER TABLE hft.stock_command ADD CONSTRAINT stock_command_kind_check CHECK(kind IN('RECEIVE','ISSUE','RETURN','OPENING','REVERSAL','TRANSFER','COUNT_ADJUSTMENT'));
ALTER TABLE hft.stock_command DROP CONSTRAINT stock_command_payload_contract_version_check;
ALTER TABLE hft.stock_command ADD CONSTRAINT stock_command_payload_contract_version_check CHECK(payload_contract_version IN('HFT_STOCK_COMMAND_V2','HFT_PHASE1_STOCK_V1'));
ALTER TABLE hft.stock_command ADD COLUMN phase1_request_id uuid UNIQUE,
 ADD COLUMN phase1_source_account_id uuid REFERENCES hft.stock_account(id),
 ADD COLUMN phase1_destination_account_id uuid REFERENCES hft.stock_account(id);
ALTER TABLE hft.stock_command ADD CONSTRAINT phase1_direct_authorization_boundary CHECK(
 (payload_contract_version='HFT_STOCK_COMMAND_V2' AND approval_id IS NOT NULL AND approval_revision IS NOT NULL AND phase1_request_id IS NULL AND phase1_source_account_id IS NULL AND phase1_destination_account_id IS NULL)
 OR (payload_contract_version='HFT_PHASE1_STOCK_V1' AND kind IN('OPENING','TRANSFER','COUNT_ADJUSTMENT')
 AND approval_id IS NULL AND approval_revision IS NULL AND phase1_request_id IS NOT NULL AND command_id=phase1_request_id::text AND idempotency_key=command_id
 AND (phase1_source_account_id IS NOT NULL OR phase1_destination_account_id IS NOT NULL)
 AND phase1_source_account_id IS DISTINCT FROM phase1_destination_account_id
 AND (kind<>'OPENING' OR (phase1_source_account_id IS NULL AND phase1_destination_account_id IS NOT NULL))
 AND (kind<>'TRANSFER' OR (phase1_source_account_id IS NOT NULL AND phase1_destination_account_id IS NOT NULL))
 AND (kind<>'COUNT_ADJUSTMENT' OR ((phase1_source_account_id IS NULL)<>(phase1_destination_account_id IS NULL)))));
CREATE TABLE hft_phase1_inventory.operation(
 request_id uuid PRIMARY KEY,
 action text NOT NULL CHECK(action IN('OPENING','TRANSFER','COUNT','RECONCILE_COUNT')),
 host_entity text NOT NULL,host_site text NOT NULL,host_warehouse text NOT NULL,
 home_entity text NOT NULL,employee_id text NOT NULL,person_id text NOT NULL,
 actor_subject text NOT NULL,session_id text NOT NULL,
 payload jsonb NOT NULL,payload_sha256 text NOT NULL CHECK(payload_sha256~'^[0-9a-f]{64}$'),
 command_uuid uuid UNIQUE REFERENCES hft.stock_command(id) DEFERRABLE INITIALLY DEFERRED,
 count_request_id uuid UNIQUE REFERENCES hft_phase1_inventory.operation(request_id),
 result jsonb NOT NULL,recorded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 FOREIGN KEY(host_entity,host_site,host_warehouse) REFERENCES hft_app_roles.scope_lock(legal_entity_id,site_id,warehouse_id),
 FOREIGN KEY(home_entity,employee_id) REFERENCES hft.employee(legal_entity_id,employee_id),
 CHECK((action='COUNT' AND command_uuid IS NULL AND count_request_id IS NULL) OR
 (action IN('OPENING','TRANSFER') AND command_uuid IS NOT NULL AND count_request_id IS NULL) OR
 (action='RECONCILE_COUNT' AND count_request_id IS NOT NULL))
);
ALTER TABLE hft.stock_command ADD CONSTRAINT phase1_request_fk FOREIGN KEY(phase1_request_id) REFERENCES hft_phase1_inventory.operation(request_id) DEFERRABLE INITIALLY DEFERRED;
CREATE FUNCTION hft_phase1_inventory.deny_operation_change_v1() RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $immutable$
BEGIN RAISE EXCEPTION 'HF133_OPERATION_IMMUTABLE'; END $immutable$;
CREATE TRIGGER phase1_inventory_immutable BEFORE UPDATE OR DELETE OR TRUNCATE ON hft_phase1_inventory.operation FOR EACH STATEMENT EXECUTE FUNCTION hft_phase1_inventory.deny_operation_change_v1();
ALTER TABLE hft_phase1_inventory.operation ENABLE ALWAYS TRIGGER phase1_inventory_immutable;
CREATE FUNCTION hft_phase1_inventory.assert_seal_v1(p_id uuid) RETURNS void LANGUAGE plpgsql VOLATILE SET search_path=pg_catalog,pg_temp AS $directseal$
DECLARE c hft.stock_command%ROWTYPE; s hft.stock_command_seal%ROWTYPE;
 o hft_phase1_inventory.operation%ROWTYPE; audit hft.audit_outbox%ROWTYPE; result jsonb;
 before_qty numeric; after_qty numeric; leg record; movement_digest text; expected_account uuid; expected_location text;
BEGIN
 SELECT * INTO STRICT c FROM hft.stock_command WHERE id=p_id;
 IF c.payload_contract_version<>'HFT_PHASE1_STOCK_V1' THEN RAISE EXCEPTION 'HF133_SEAL_CONTRACT_DENIED'; END IF;
 SELECT * INTO STRICT o FROM hft_phase1_inventory.operation WHERE request_id=c.phase1_request_id AND command_uuid=p_id;
 SELECT * INTO STRICT s FROM hft.stock_command_seal WHERE command_id=p_id;
 SELECT * INTO STRICT audit FROM hft.audit_outbox WHERE command_id=p_id;
 SELECT x.result INTO STRICT result FROM hft.stock_command_outcome x WHERE command_id=p_id AND committed_by=c.actor_subject;
 IF o.actor_subject<>c.actor_subject OR (o.host_entity,o.host_site,o.host_warehouse)<>(c.legal_entity_id,c.site_id,c.warehouse_id)
 OR o.payload_sha256<>c.payload_sha256 OR o.payload_sha256<>encode(sha256(convert_to(o.payload::text,'UTF8')),'hex')
 OR o.payload->>'requestId' IS DISTINCT FROM c.command_id OR o.payload->>'code' IS DISTINCT FROM c.item_code
 OR result IS DISTINCT FROM o.result OR result->>'commandId' IS DISTINCT FROM c.command_id
 OR result->>'requestId' IS DISTINCT FROM c.phase1_request_id::text OR result->>'authorizationMode' IS DISTINCT FROM 'PHASE1_DIRECT'
 OR result->>'productVersion' IS DISTINCT FROM c.product_version_code OR result->>'quantityMicro' IS DISTINCT FROM c.quantity_micro::text
 OR s.quantity_micro<>c.quantity_micro OR s.product_version_code<>c.product_version_code OR s.sealed_by<>c.actor_subject OR s.employee_id<>'' OR s.original_issue_command_id<>''
 OR audit.canonical_event IS DISTINCT FROM jsonb_build_object('schema','HFT_PHASE1_STOCK_EVENT_V1','actor',c.actor_subject,'homeEntity',o.home_entity,'employeeId',o.employee_id,'personId',o.person_id,'sessionId',o.session_id,'payloadSha256',o.payload_sha256,'result',result)
 OR audit.canonical_text::jsonb IS DISTINCT FROM audit.canonical_event
 OR audit.canonical_sha256<>encode(sha256(convert_to(audit.canonical_text,'UTF8')),'hex')
 OR s.audit_sha256<>audit.canonical_sha256 OR s.outcome_sha256<>encode(sha256(convert_to(result::text,'UTF8')),'hex')
 THEN RAISE EXCEPTION 'HF133_SEAL_PROVENANCE_DENIED'; END IF;
 IF (SELECT count(*) FROM hft.stock_entry WHERE command_id=p_id)<>2 OR
 (SELECT count(*) FROM hft.stock_entry WHERE command_id=p_id AND qty_delta_micro=-c.quantity_micro AND account_id IS NOT DISTINCT FROM c.phase1_source_account_id)<>1 OR
 (SELECT count(*) FROM hft.stock_entry WHERE command_id=p_id AND qty_delta_micro=c.quantity_micro AND account_id IS NOT DISTINCT FROM c.phase1_destination_account_id)<>1
 THEN RAISE EXCEPTION 'HF133_SEAL_MOVEMENT_SHAPE_DENIED'; END IF;
 FOR leg IN SELECT en.*,acct.location_key,acct.account_kind,acct.condition,acct.custodian_employee_id,acct.legal_entity_id,acct.site_id,acct.warehouse_id,acct.item_code,acct.batch_key,acct.serial_key,acct.product_version_code AS account_product_version
 FROM hft.stock_entry en LEFT JOIN hft.stock_account acct ON acct.id=en.account_id WHERE en.command_id=p_id ORDER BY en.id LOOP
  IF leg.product_version_code<>c.product_version_code OR COALESCE(leg.batch_no,'')<>c.batch_no OR COALESCE(leg.serial_no,'')<>c.serial_no OR COALESCE(leg.employee_id,'')<>'' THEN RAISE EXCEPTION 'HF133_SEAL_ENTRY_DENIED'; END IF;
  IF leg.account_id IS NULL THEN
   IF leg.bucket<>'EXTERNAL' OR leg.account_before_version IS NOT NULL OR leg.account_after_version IS NOT NULL THEN RAISE EXCEPTION 'HF133_SEAL_EXTERNAL_DENIED'; END IF;
  ELSE
   IF leg.bucket<>'AVAILABLE' OR leg.account_kind<>'AVAILABLE' OR leg.condition<>'GOOD' OR leg.custodian_employee_id<>''
    OR (leg.legal_entity_id,leg.site_id,leg.warehouse_id,leg.item_code,leg.account_product_version,leg.batch_key,leg.serial_key)
     IS DISTINCT FROM (c.legal_entity_id,c.site_id,c.warehouse_id,c.item_code,c.product_version_code,c.batch_no,c.serial_no)
    OR leg.account_before_version IS NULL OR leg.account_after_version IS DISTINCT FROM leg.account_before_version+1
   THEN RAISE EXCEPTION 'HF133_SEAL_ACCOUNT_DENIED'; END IF;
   SELECT COALESCE(sum(qty_delta_micro),0) INTO before_qty FROM hft.stock_entry WHERE account_id=leg.account_id AND account_after_version<=leg.account_before_version;
   after_qty:=before_qty+leg.qty_delta_micro;
   IF before_qty<0 OR after_qty<0 OR NOT EXISTS(SELECT 1 FROM jsonb_array_elements(result->'movements') mv WHERE
     mv->>'accountId'=leg.account_id::text AND mv->>'entryId'=leg.id::text AND mv->>'location'=leg.location_key AND mv->>'bucket'=leg.bucket
     AND mv->>'deltaMicro'=leg.qty_delta_micro::text AND mv->>'beforeVersion'=leg.account_before_version::text
     AND mv->>'afterVersion'=leg.account_after_version::text AND mv->>'beforeMicro'=before_qty::text AND mv->>'afterMicro'=after_qty::text)
   THEN RAISE EXCEPTION 'HF133_SEAL_HISTORIC_BALANCE_DENIED'; END IF;
  END IF;
 END LOOP;
 IF jsonb_typeof(result->'movements') IS DISTINCT FROM 'array' OR jsonb_array_length(result->'movements')<>2
 OR EXISTS(SELECT 1 FROM hft.stock_entry en WHERE en.command_id=p_id AND en.account_id IS NULL AND NOT EXISTS(
 SELECT 1 FROM jsonb_array_elements(result->'movements') mv WHERE mv->>'entryId'=en.id::text AND mv->>'bucket'='EXTERNAL' AND mv->>'deltaMicro'=en.qty_delta_micro::text AND mv->>'accountId' IS NULL))
 THEN RAISE EXCEPTION 'HF133_SEAL_RESULT_DENIED'; END IF;
 expected_account:=COALESCE(c.phase1_source_account_id,c.phase1_destination_account_id);
 IF s.available_account_id<>expected_account OR NOT EXISTS(SELECT 1 FROM jsonb_array_elements(result->'movements') mv WHERE mv->>'accountId'=expected_account::text AND mv->>'afterMicro'=s.available_after_micro::text AND mv->>'afterVersion'=s.available_after_version::text)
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
 ELSE
  IF c.kind<>'COUNT_ADJUSTMENT' OR o.action<>'RECONCILE_COUNT' OR c.source_document_id IS DISTINCT FROM o.count_request_id::text OR NOT EXISTS(
   SELECT 1 FROM hft_phase1_inventory.operation obs WHERE obs.request_id=o.count_request_id AND obs.action='COUNT'
   AND (obs.host_entity,obs.host_site,obs.host_warehouse)=(o.host_entity,o.host_site,o.host_warehouse)
   AND obs.result->>'code'=c.item_code AND obs.result->>'productVersion'=c.product_version_code
   AND obs.result->>'accountId'=expected_account::text AND abs((obs.result->>'varianceMicro')::numeric)=c.quantity_micro
   AND ((obs.result->>'varianceMicro')::numeric>0)=(c.phase1_source_account_id IS NULL)
   AND EXISTS(SELECT 1 FROM jsonb_array_elements(result->'movements') mv WHERE mv->>'accountId'=expected_account::text
    AND mv->>'beforeVersion'=obs.result->>'accountVersion' AND mv->>'beforeMicro'=obs.result->>'referenceMicro'))
  THEN RAISE EXCEPTION 'HF133_COUNT_SOURCE_DENIED'; END IF;
 END IF;
 SELECT encode(sha256(convert_to(COALESCE(string_agg(en.id::text||'/'||en.bucket||'/'||COALESCE(en.account_id::text,'-')||'/'||en.qty_delta_micro::text||'/'||COALESCE(en.employee_id,'')||'/'||COALESCE(en.batch_no,'')||'/'||COALESCE(en.serial_no,''),E'\n' ORDER BY en.id),''),'UTF8')),'hex')
 INTO movement_digest FROM hft.stock_entry en WHERE en.command_id=p_id;
 IF movement_digest<>s.movement_sha256 THEN RAISE EXCEPTION 'HF133_MOVEMENT_DIGEST_DENIED'; END IF;
END $directseal$;
CREATE FUNCTION hft_phase1_inventory.freeze_opening_source_v1() RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $freeze$
BEGIN
 IF TG_TABLE_NAME='opening_count_session' THEN
  IF OLD.stock_epoch LIKE 'PHASE1-%' THEN RAISE EXCEPTION 'HF133_OPENING_SOURCE_IMMUTABLE'; END IF;
 ELSE
  IF EXISTS(SELECT 1 FROM hft.opening_count_session os WHERE os.id=OLD.session_id AND os.stock_epoch LIKE 'PHASE1-%') THEN RAISE EXCEPTION 'HF133_OPENING_SOURCE_IMMUTABLE'; END IF;
 END IF;
 IF TG_OP='DELETE' THEN RETURN OLD; END IF;
 RETURN NEW;
END $freeze$;
CREATE TRIGGER hf133_opening_session_immutable BEFORE UPDATE OR DELETE ON hft.opening_count_session FOR EACH ROW EXECUTE FUNCTION hft_phase1_inventory.freeze_opening_source_v1();
CREATE TRIGGER hf133_opening_line_immutable BEFORE UPDATE OR DELETE ON hft.opening_count_line FOR EACH ROW EXECUTE FUNCTION hft_phase1_inventory.freeze_opening_source_v1();
ALTER TABLE hft.opening_count_session ENABLE ALWAYS TRIGGER hf133_opening_session_immutable;
ALTER TABLE hft.opening_count_line ENABLE ALWAYS TRIGGER hf133_opening_line_immutable;
CREATE FUNCTION hft_phase1_inventory.assert_account_version_v1() RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $accountcheck$
DECLARE key_id uuid; av bigint; n bigint; maxv bigint;
BEGIN
 IF TG_TABLE_NAME='stock_entry' THEN key_id:=NEW.account_id; ELSE key_id:=NEW.id; END IF;
 IF key_id IS NULL THEN RETURN NULL; END IF;
 SELECT version INTO av FROM hft.stock_account WHERE id=key_id;
 SELECT count(*),COALESCE(max(account_after_version),0) INTO n,maxv FROM hft.stock_entry WHERE account_id=key_id;
 IF av IS NULL OR av<>n OR av<>maxv THEN RAISE EXCEPTION 'HF133_ACCOUNT_VERSION_RECONSTRUCTION_DENIED'; END IF;
 RETURN NULL;
END $accountcheck$;
CREATE CONSTRAINT TRIGGER hf133_account_version_gate AFTER INSERT OR UPDATE ON hft.stock_account DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION hft_phase1_inventory.assert_account_version_v1();
CREATE CONSTRAINT TRIGGER hf133_entry_version_gate AFTER INSERT ON hft.stock_entry DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION hft_phase1_inventory.assert_account_version_v1();
CREATE FUNCTION hft_phase1_inventory.assert_leaf_v1(e text,w text,l text) RETURNS void LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $leaf$
DECLARE current_location text:=l; parent text; visited text[]:=ARRAY[]::text[];
BEGIN
 IF l IS NULL OR EXISTS(SELECT 1 FROM hft.location WHERE legal_entity_id=e AND warehouse_id=w AND parent_location_id=l) THEN RAISE EXCEPTION 'HF133_LEAF_REQUIRED'; END IF;
 LOOP
  IF current_location=ANY(visited) OR cardinality(visited)>=32 THEN RAISE EXCEPTION 'HF133_LOCATION_CHAIN_DENIED'; END IF;
  visited:=array_append(visited,current_location);
  SELECT parent_location_id INTO parent FROM hft.location WHERE legal_entity_id=e AND warehouse_id=w AND location_id=current_location AND active;
  IF NOT FOUND THEN RAISE EXCEPTION 'HF133_LOCATION_DENIED'; END IF;
  IF parent IS NULL THEN EXIT; END IF; current_location:=parent;
 END LOOP;
END $leaf$;

CREATE OR REPLACE FUNCTION hft.enforce_stock_command_parent_v3()
RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
 IF NEW.payload_contract_version='HFT_PHASE1_STOCK_V1' THEN
  IF NEW.kind NOT IN('OPENING','TRANSFER','COUNT_ADJUSTMENT') OR NEW.phase1_request_id IS NULL
  OR NEW.approval_id IS NOT NULL OR NEW.approval_revision IS NOT NULL
  THEN RAISE EXCEPTION 'HF133_DIRECT_PARENT_DENIED'; END IF;
  RETURN NEW;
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
DECLARE a hft.stock_account%ROWTYPE; cmd hft.stock_command%ROWTYPE;
BEGIN
 SELECT * INTO cmd FROM hft.stock_command WHERE id=NEW.command_id;
 IF cmd.payload_contract_version='HFT_PHASE1_STOCK_V1' THEN
  IF NEW.product_version_code IS DISTINCT FROM cmd.product_version_code
   OR NEW.account_id IS DISTINCT FROM (CASE WHEN NEW.qty_delta_micro<0 THEN cmd.phase1_source_account_id ELSE cmd.phase1_destination_account_id END)
   OR abs(NEW.qty_delta_micro::numeric)<>cmd.quantity_micro
   OR COALESCE(NEW.employee_id,'')<>'' OR COALESCE(NEW.batch_no,'')<>cmd.batch_no OR COALESCE(NEW.serial_no,'')<>cmd.serial_no
  THEN RAISE EXCEPTION 'HF133_DIRECT_ENTRY_IDENTITY_DENIED'; END IF;
  IF NEW.account_id IS NULL THEN
   IF NEW.bucket<>'EXTERNAL' THEN RAISE EXCEPTION 'HF133_EXTERNAL_ENTRY_DENIED'; END IF;
  ELSE
   SELECT * INTO a FROM hft.stock_account WHERE id=NEW.account_id;
   IF a.id IS NULL OR NEW.bucket<>'AVAILABLE' OR a.account_kind<>'AVAILABLE' OR a.condition<>'GOOD' OR a.custodian_employee_id<>''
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
CREATE OR REPLACE FUNCTION hft.require_stock_command_seal_v1()
RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF NEW.payload_contract_version='HFT_PHASE1_STOCK_V1' THEN
   PERFORM hft_phase1_inventory.assert_seal_v1(NEW.id);
   RETURN NULL;
  END IF;
  PERFORM hft.lock_seal_posting_dependencies_v2(NEW.id);
  PERFORM hft.assert_command_seal_v1(NEW.id);
  RETURN NULL;
END $$;
CREATE FUNCTION hft_phase1_inventory.dispatch_v1(a jsonb,p jsonb) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER VOLATILE SET search_path=pg_catalog,pg_temp AS $dispatch$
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
BEGIN
 IF session_user<>'hft_r1_phase1_inventory_np_login' OR current_setting('session_replication_role')<>'origin'
 OR jsonb_typeof(a) IS DISTINCT FROM 'object' OR jsonb_typeof(p) IS DISTINCT FROM 'object'
 OR (SELECT count(*) FROM jsonb_object_keys(a))<>9 OR action IS NULL
 THEN RAISE EXCEPTION 'HF133_TRANSPORT_DENIED' USING ERRCODE='42501'; END IF;
 FOREACH f IN ARRAY ARRAY['legalEntityId','employeeId','subject','personId','siteId','employeeVersion','loginVersion','sessionId','expiresAt'] LOOP
  IF jsonb_typeof(a->f) IS DISTINCT FROM 'string' THEN RAISE EXCEPTION 'HF133_TRANSPORT_DENIED'; END IF;
 END LOOP;
 IF a->>'expiresAt'!~'^[0-9]{1,12}$dispatch$;

-- Internal writer owns no canonical tables. Only the definer can mutate the
-- named columns; the runtime has no relation or sequence privileges.
GRANT USAGE ON SCHEMA hft,hft_app_roles,hft_employee_login,hft_phase1 TO hft_r1_phase1_inventory_owner;
GRANT SELECT ON hft.employee,hft.legal_entity,hft.site,hft.warehouse,hft.item,hft.item_version_catalog,hft.location,hft.stock_hold,
 hft.stock_account,hft.stock_command,hft.stock_entry,hft.stock_command_seal,hft.stock_command_outcome,hft.audit_outbox,hft.audit_delivery,
 hft.serial_registry,hft.opening_count_session,hft.opening_count_line,hft_app_roles.scope_lock,hft_phase1.host_assignment TO hft_r1_phase1_inventory_owner;
GRANT INSERT ON hft.stock_command,hft.stock_entry,hft.stock_command_seal,hft.stock_command_outcome,hft.audit_outbox,hft.audit_delivery,hft.serial_registry,hft.opening_count_session,hft.opening_count_line TO hft_r1_phase1_inventory_owner;
GRANT INSERT(legal_entity_id,site_id,warehouse_id,item_code,product_version_code,location_key,batch_key,serial_key,condition,account_kind,custodian_employee_id),UPDATE(qty_micro,version) ON hft.stock_account TO hft_r1_phase1_inventory_owner;
-- Required by the existing post-seal entry guard's FOR UPDATE; the immutable
-- stock_command trigger still rejects all UPDATEs.
GRANT UPDATE(id) ON hft.stock_command TO hft_r1_phase1_inventory_owner;
GRANT USAGE ON SEQUENCE hft.stock_entry_id_seq TO hft_r1_phase1_inventory_owner;
GRANT EXECUTE ON FUNCTION hft_employee_login.employee_login_context_v1(text,text,text,text,bigint,bigint) TO hft_r1_phase1_inventory_owner;
GRANT CREATE ON SCHEMA hft_phase1_inventory TO hft_r1_phase1_inventory_owner;
ALTER TABLE hft_phase1_inventory.operation OWNER TO hft_r1_phase1_inventory_owner;
ALTER FUNCTION hft_phase1_inventory.deny_operation_change_v1() OWNER TO hft_r1_phase1_inventory_owner;
ALTER FUNCTION hft_phase1_inventory.assert_seal_v1(uuid) OWNER TO hft_r1_phase1_inventory_owner;
ALTER FUNCTION hft_phase1_inventory.freeze_opening_source_v1() OWNER TO hft_r1_phase1_inventory_owner;
ALTER FUNCTION hft_phase1_inventory.assert_account_version_v1() OWNER TO hft_r1_phase1_inventory_owner;
ALTER FUNCTION hft_phase1_inventory.assert_leaf_v1(text,text,text) OWNER TO hft_r1_phase1_inventory_owner;
ALTER FUNCTION hft_phase1_inventory.dispatch_v1(jsonb,jsonb) OWNER TO hft_r1_phase1_inventory_owner;
ALTER SCHEMA hft_phase1_inventory OWNER TO hft_r1_phase1_inventory_owner;
SET LOCAL ROLE hft_r1_phase1_inventory_owner;
REVOKE ALL ON ALL TABLES IN SCHEMA hft_phase1_inventory FROM PUBLIC;
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA hft_phase1_inventory FROM PUBLIC;
GRANT USAGE ON SCHEMA hft_phase1_inventory TO hft_r1_phase1_inventory_np_login;
GRANT EXECUTE ON FUNCTION hft_phase1_inventory.dispatch_v1(jsonb,jsonb) TO hft_r1_phase1_inventory_np_login;
RESET ROLE;
COMMIT;
 OR (a->>'expiresAt')::bigint<=extract(epoch FROM clock_timestamp()) OR (a->>'expiresAt')::bigint>extract(epoch FROM clock_timestamp())+630
 OR a->>'employeeVersion'!~'^[1-9][0-9]{0,15}$dispatch$;

-- Internal writer owns no canonical tables. Only the definer can mutate the
-- named columns; the runtime has no relation or sequence privileges.
GRANT USAGE ON SCHEMA hft,hft_app_roles,hft_employee_login,hft_phase1 TO hft_r1_phase1_inventory_owner;
GRANT SELECT ON hft.employee,hft.legal_entity,hft.site,hft.warehouse,hft.item,hft.item_version_catalog,hft.location,hft.stock_hold,
 hft.stock_account,hft.stock_command,hft.stock_entry,hft.stock_command_seal,hft.stock_command_outcome,hft.audit_outbox,hft.audit_delivery,
 hft.serial_registry,hft.opening_count_session,hft.opening_count_line,hft_app_roles.scope_lock,hft_phase1.host_assignment TO hft_r1_phase1_inventory_owner;
GRANT INSERT ON hft.stock_command,hft.stock_entry,hft.stock_command_seal,hft.stock_command_outcome,hft.audit_outbox,hft.audit_delivery,hft.serial_registry,hft.opening_count_session,hft.opening_count_line TO hft_r1_phase1_inventory_owner;
GRANT INSERT(legal_entity_id,site_id,warehouse_id,item_code,product_version_code,location_key,batch_key,serial_key,condition,account_kind,custodian_employee_id),UPDATE(qty_micro,version) ON hft.stock_account TO hft_r1_phase1_inventory_owner;
-- Required by the existing post-seal entry guard's FOR UPDATE; the immutable
-- stock_command trigger still rejects all UPDATEs.
GRANT UPDATE(id) ON hft.stock_command TO hft_r1_phase1_inventory_owner;
GRANT USAGE ON SEQUENCE hft.stock_entry_id_seq TO hft_r1_phase1_inventory_owner;
GRANT EXECUTE ON FUNCTION hft_employee_login.employee_login_context_v1(text,text,text,text,bigint,bigint) TO hft_r1_phase1_inventory_owner;
GRANT CREATE ON SCHEMA hft_phase1_inventory TO hft_r1_phase1_inventory_owner;
ALTER TABLE hft_phase1_inventory.operation OWNER TO hft_r1_phase1_inventory_owner;
ALTER FUNCTION hft_phase1_inventory.deny_operation_change_v1() OWNER TO hft_r1_phase1_inventory_owner;
ALTER FUNCTION hft_phase1_inventory.assert_seal_v1(uuid) OWNER TO hft_r1_phase1_inventory_owner;
ALTER FUNCTION hft_phase1_inventory.freeze_opening_source_v1() OWNER TO hft_r1_phase1_inventory_owner;
ALTER FUNCTION hft_phase1_inventory.assert_account_version_v1() OWNER TO hft_r1_phase1_inventory_owner;
ALTER FUNCTION hft_phase1_inventory.assert_leaf_v1(text,text,text) OWNER TO hft_r1_phase1_inventory_owner;
ALTER FUNCTION hft_phase1_inventory.dispatch_v1(jsonb,jsonb) OWNER TO hft_r1_phase1_inventory_owner;
ALTER SCHEMA hft_phase1_inventory OWNER TO hft_r1_phase1_inventory_owner;
SET LOCAL ROLE hft_r1_phase1_inventory_owner;
REVOKE ALL ON ALL TABLES IN SCHEMA hft_phase1_inventory FROM PUBLIC;
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA hft_phase1_inventory FROM PUBLIC;
GRANT USAGE ON SCHEMA hft_phase1_inventory TO hft_r1_phase1_inventory_np_login;
GRANT EXECUTE ON FUNCTION hft_phase1_inventory.dispatch_v1(jsonb,jsonb) TO hft_r1_phase1_inventory_np_login;
RESET ROLE;
COMMIT;
 OR a->>'loginVersion'!~'^[1-9][0-9]{0,15}$dispatch$;

-- Internal writer owns no canonical tables. Only the definer can mutate the
-- named columns; the runtime has no relation or sequence privileges.
GRANT USAGE ON SCHEMA hft,hft_app_roles,hft_employee_login,hft_phase1 TO hft_r1_phase1_inventory_owner;
GRANT SELECT ON hft.employee,hft.legal_entity,hft.site,hft.warehouse,hft.item,hft.item_version_catalog,hft.location,hft.stock_hold,
 hft.stock_account,hft.stock_command,hft.stock_entry,hft.stock_command_seal,hft.stock_command_outcome,hft.audit_outbox,hft.audit_delivery,
 hft.serial_registry,hft.opening_count_session,hft.opening_count_line,hft_app_roles.scope_lock,hft_phase1.host_assignment TO hft_r1_phase1_inventory_owner;
GRANT INSERT ON hft.stock_command,hft.stock_entry,hft.stock_command_seal,hft.stock_command_outcome,hft.audit_outbox,hft.audit_delivery,hft.serial_registry,hft.opening_count_session,hft.opening_count_line TO hft_r1_phase1_inventory_owner;
GRANT INSERT(legal_entity_id,site_id,warehouse_id,item_code,product_version_code,location_key,batch_key,serial_key,condition,account_kind,custodian_employee_id),UPDATE(qty_micro,version) ON hft.stock_account TO hft_r1_phase1_inventory_owner;
-- Required by the existing post-seal entry guard's FOR UPDATE; the immutable
-- stock_command trigger still rejects all UPDATEs.
GRANT UPDATE(id) ON hft.stock_command TO hft_r1_phase1_inventory_owner;
GRANT USAGE ON SEQUENCE hft.stock_entry_id_seq TO hft_r1_phase1_inventory_owner;
GRANT EXECUTE ON FUNCTION hft_employee_login.employee_login_context_v1(text,text,text,text,bigint,bigint) TO hft_r1_phase1_inventory_owner;
GRANT CREATE ON SCHEMA hft_phase1_inventory TO hft_r1_phase1_inventory_owner;
ALTER TABLE hft_phase1_inventory.operation OWNER TO hft_r1_phase1_inventory_owner;
ALTER FUNCTION hft_phase1_inventory.deny_operation_change_v1() OWNER TO hft_r1_phase1_inventory_owner;
ALTER FUNCTION hft_phase1_inventory.assert_seal_v1(uuid) OWNER TO hft_r1_phase1_inventory_owner;
ALTER FUNCTION hft_phase1_inventory.freeze_opening_source_v1() OWNER TO hft_r1_phase1_inventory_owner;
ALTER FUNCTION hft_phase1_inventory.assert_account_version_v1() OWNER TO hft_r1_phase1_inventory_owner;
ALTER FUNCTION hft_phase1_inventory.assert_leaf_v1(text,text,text) OWNER TO hft_r1_phase1_inventory_owner;
ALTER FUNCTION hft_phase1_inventory.dispatch_v1(jsonb,jsonb) OWNER TO hft_r1_phase1_inventory_owner;
ALTER SCHEMA hft_phase1_inventory OWNER TO hft_r1_phase1_inventory_owner;
SET LOCAL ROLE hft_r1_phase1_inventory_owner;
REVOKE ALL ON ALL TABLES IN SCHEMA hft_phase1_inventory FROM PUBLIC;
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA hft_phase1_inventory FROM PUBLIC;
GRANT USAGE ON SCHEMA hft_phase1_inventory TO hft_r1_phase1_inventory_np_login;
GRANT EXECUTE ON FUNCTION hft_phase1_inventory.dispatch_v1(jsonb,jsonb) TO hft_r1_phase1_inventory_np_login;
RESET ROLE;
COMMIT;

 THEN RAISE EXCEPTION 'HF133_SESSION_DENIED' USING ERRCODE='42501'; END IF;
 read_only:=action IN('CONTEXT','CATALOG','BALANCES','HISTORY','RECONCILE');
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
   ORDER BY location_id LIMIT 1001) l));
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
 IF action NOT IN('OPENING','TRANSFER','COUNT','RECONCILE_COUNT') OR code IS NULL OR code!~'^[A-Za-z0-9][A-Za-z0-9._:-]{1,127}$dispatch$;

-- Internal writer owns no canonical tables. Only the definer can mutate the
-- named columns; the runtime has no relation or sequence privileges.
GRANT USAGE ON SCHEMA hft,hft_app_roles,hft_employee_login,hft_phase1 TO hft_r1_phase1_inventory_owner;
GRANT SELECT ON hft.employee,hft.legal_entity,hft.site,hft.warehouse,hft.item,hft.item_version_catalog,hft.location,hft.stock_hold,
 hft.stock_account,hft.stock_command,hft.stock_entry,hft.stock_command_seal,hft.stock_command_outcome,hft.audit_outbox,hft.audit_delivery,
 hft.serial_registry,hft.opening_count_session,hft.opening_count_line,hft_app_roles.scope_lock,hft_phase1.host_assignment TO hft_r1_phase1_inventory_owner;
GRANT INSERT ON hft.stock_command,hft.stock_entry,hft.stock_command_seal,hft.stock_command_outcome,hft.audit_outbox,hft.audit_delivery,hft.serial_registry,hft.opening_count_session,hft.opening_count_line TO hft_r1_phase1_inventory_owner;
GRANT INSERT(legal_entity_id,site_id,warehouse_id,item_code,product_version_code,location_key,batch_key,serial_key,condition,account_kind,custodian_employee_id),UPDATE(qty_micro,version) ON hft.stock_account TO hft_r1_phase1_inventory_owner;
-- Required by the existing post-seal entry guard's FOR UPDATE; the immutable
-- stock_command trigger still rejects all UPDATEs.
GRANT UPDATE(id) ON hft.stock_command TO hft_r1_phase1_inventory_owner;
GRANT USAGE ON SEQUENCE hft.stock_entry_id_seq TO hft_r1_phase1_inventory_owner;
GRANT EXECUTE ON FUNCTION hft_employee_login.employee_login_context_v1(text,text,text,text,bigint,bigint) TO hft_r1_phase1_inventory_owner;
GRANT CREATE ON SCHEMA hft_phase1_inventory TO hft_r1_phase1_inventory_owner;
ALTER TABLE hft_phase1_inventory.operation OWNER TO hft_r1_phase1_inventory_owner;
ALTER FUNCTION hft_phase1_inventory.deny_operation_change_v1() OWNER TO hft_r1_phase1_inventory_owner;
ALTER FUNCTION hft_phase1_inventory.assert_seal_v1(uuid) OWNER TO hft_r1_phase1_inventory_owner;
ALTER FUNCTION hft_phase1_inventory.freeze_opening_source_v1() OWNER TO hft_r1_phase1_inventory_owner;
ALTER FUNCTION hft_phase1_inventory.assert_account_version_v1() OWNER TO hft_r1_phase1_inventory_owner;
ALTER FUNCTION hft_phase1_inventory.assert_leaf_v1(text,text,text) OWNER TO hft_r1_phase1_inventory_owner;
ALTER FUNCTION hft_phase1_inventory.dispatch_v1(jsonb,jsonb) OWNER TO hft_r1_phase1_inventory_owner;
ALTER SCHEMA hft_phase1_inventory OWNER TO hft_r1_phase1_inventory_owner;
SET LOCAL ROLE hft_r1_phase1_inventory_owner;
REVOKE ALL ON ALL TABLES IN SCHEMA hft_phase1_inventory FROM PUBLIC;
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA hft_phase1_inventory FROM PUBLIC;
GRANT USAGE ON SCHEMA hft_phase1_inventory TO hft_r1_phase1_inventory_np_login;
GRANT EXECUTE ON FUNCTION hft_phase1_inventory.dispatch_v1(jsonb,jsonb) TO hft_r1_phase1_inventory_np_login;
RESET ROLE;
COMMIT;

 OR p->>'requestId' IS NULL THEN RAISE EXCEPTION 'HF133_INPUT_DENIED'; END IF;
 req:=(p->>'requestId')::uuid;payload_digest:=encode(sha256(convert_to(p::text,'UTF8')),'hex');
 SELECT * INTO previous FROM hft_phase1_inventory.operation WHERE request_id=req;
 IF FOUND THEN
  IF previous.actor_subject<>sub OR previous.payload_sha256<>payload_digest OR (previous.host_entity,previous.host_site,previous.host_warehouse)<>(he,hs,hw) THEN RAISE EXCEPTION 'HF133_REQUEST_CONFLICT' USING ERRCODE='23505'; END IF;
  IF previous.command_uuid IS NOT NULL THEN PERFORM hft_phase1_inventory.assert_seal_v1(previous.command_uuid); END IF;
  RETURN previous.result;
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('HFT:GATE:'||he||':'||hs||':'||hw,0));
 IF action='OPENING' THEN
  loc:=p->>'locationId';selected_version:=p->>'productVersion';lot:=p->>'batch';serial:=p->>'serial';uom:=p->>'uom';
  IF p->>'quantityMicro' IS NULL OR p->>'quantityMicro'!~'^[1-9][0-9]{0,18}$dispatch$;

-- Internal writer owns no canonical tables. Only the definer can mutate the
-- named columns; the runtime has no relation or sequence privileges.
GRANT USAGE ON SCHEMA hft,hft_app_roles,hft_employee_login,hft_phase1 TO hft_r1_phase1_inventory_owner;
GRANT SELECT ON hft.employee,hft.legal_entity,hft.site,hft.warehouse,hft.item,hft.item_version_catalog,hft.location,hft.stock_hold,
 hft.stock_account,hft.stock_command,hft.stock_entry,hft.stock_command_seal,hft.stock_command_outcome,hft.audit_outbox,hft.audit_delivery,
 hft.serial_registry,hft.opening_count_session,hft.opening_count_line,hft_app_roles.scope_lock,hft_phase1.host_assignment TO hft_r1_phase1_inventory_owner;
GRANT INSERT ON hft.stock_command,hft.stock_entry,hft.stock_command_seal,hft.stock_command_outcome,hft.audit_outbox,hft.audit_delivery,hft.serial_registry,hft.opening_count_session,hft.opening_count_line TO hft_r1_phase1_inventory_owner;
GRANT INSERT(legal_entity_id,site_id,warehouse_id,item_code,product_version_code,location_key,batch_key,serial_key,condition,account_kind,custodian_employee_id),UPDATE(qty_micro,version) ON hft.stock_account TO hft_r1_phase1_inventory_owner;
-- Required by the existing post-seal entry guard's FOR UPDATE; the immutable
-- stock_command trigger still rejects all UPDATEs.
GRANT UPDATE(id) ON hft.stock_command TO hft_r1_phase1_inventory_owner;
GRANT USAGE ON SEQUENCE hft.stock_entry_id_seq TO hft_r1_phase1_inventory_owner;
GRANT EXECUTE ON FUNCTION hft_employee_login.employee_login_context_v1(text,text,text,text,bigint,bigint) TO hft_r1_phase1_inventory_owner;
GRANT CREATE ON SCHEMA hft_phase1_inventory TO hft_r1_phase1_inventory_owner;
ALTER TABLE hft_phase1_inventory.operation OWNER TO hft_r1_phase1_inventory_owner;
ALTER FUNCTION hft_phase1_inventory.deny_operation_change_v1() OWNER TO hft_r1_phase1_inventory_owner;
ALTER FUNCTION hft_phase1_inventory.assert_seal_v1(uuid) OWNER TO hft_r1_phase1_inventory_owner;
ALTER FUNCTION hft_phase1_inventory.freeze_opening_source_v1() OWNER TO hft_r1_phase1_inventory_owner;
ALTER FUNCTION hft_phase1_inventory.assert_account_version_v1() OWNER TO hft_r1_phase1_inventory_owner;
ALTER FUNCTION hft_phase1_inventory.assert_leaf_v1(text,text,text) OWNER TO hft_r1_phase1_inventory_owner;
ALTER FUNCTION hft_phase1_inventory.dispatch_v1(jsonb,jsonb) OWNER TO hft_r1_phase1_inventory_owner;
ALTER SCHEMA hft_phase1_inventory OWNER TO hft_r1_phase1_inventory_owner;
SET LOCAL ROLE hft_r1_phase1_inventory_owner;
REVOKE ALL ON ALL TABLES IN SCHEMA hft_phase1_inventory FROM PUBLIC;
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA hft_phase1_inventory FROM PUBLIC;
GRANT USAGE ON SCHEMA hft_phase1_inventory TO hft_r1_phase1_inventory_np_login;
GRANT EXECUTE ON FUNCTION hft_phase1_inventory.dispatch_v1(jsonb,jsonb) TO hft_r1_phase1_inventory_np_login;
RESET ROLE;
COMMIT;
 THEN RAISE EXCEPTION 'HF133_QUANTITY_DENIED'; END IF;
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
   IF p->>'quantityMicro' IS NULL OR p->>'quantityMicro'!~'^(0|[1-9][0-9]{0,18})$dispatch$;

-- Internal writer owns no canonical tables. Only the definer can mutate the
-- named columns; the runtime has no relation or sequence privileges.
GRANT USAGE ON SCHEMA hft,hft_app_roles,hft_employee_login,hft_phase1 TO hft_r1_phase1_inventory_owner;
GRANT SELECT ON hft.employee,hft.legal_entity,hft.site,hft.warehouse,hft.item,hft.item_version_catalog,hft.location,hft.stock_hold,
 hft.stock_account,hft.stock_command,hft.stock_entry,hft.stock_command_seal,hft.stock_command_outcome,hft.audit_outbox,hft.audit_delivery,
 hft.serial_registry,hft.opening_count_session,hft.opening_count_line,hft_app_roles.scope_lock,hft_phase1.host_assignment TO hft_r1_phase1_inventory_owner;
GRANT INSERT ON hft.stock_command,hft.stock_entry,hft.stock_command_seal,hft.stock_command_outcome,hft.audit_outbox,hft.audit_delivery,hft.serial_registry,hft.opening_count_session,hft.opening_count_line TO hft_r1_phase1_inventory_owner;
GRANT INSERT(legal_entity_id,site_id,warehouse_id,item_code,product_version_code,location_key,batch_key,serial_key,condition,account_kind,custodian_employee_id),UPDATE(qty_micro,version) ON hft.stock_account TO hft_r1_phase1_inventory_owner;
-- Required by the existing post-seal entry guard's FOR UPDATE; the immutable
-- stock_command trigger still rejects all UPDATEs.
GRANT UPDATE(id) ON hft.stock_command TO hft_r1_phase1_inventory_owner;
GRANT USAGE ON SEQUENCE hft.stock_entry_id_seq TO hft_r1_phase1_inventory_owner;
GRANT EXECUTE ON FUNCTION hft_employee_login.employee_login_context_v1(text,text,text,text,bigint,bigint) TO hft_r1_phase1_inventory_owner;
GRANT CREATE ON SCHEMA hft_phase1_inventory TO hft_r1_phase1_inventory_owner;
ALTER TABLE hft_phase1_inventory.operation OWNER TO hft_r1_phase1_inventory_owner;
ALTER FUNCTION hft_phase1_inventory.deny_operation_change_v1() OWNER TO hft_r1_phase1_inventory_owner;
ALTER FUNCTION hft_phase1_inventory.assert_seal_v1(uuid) OWNER TO hft_r1_phase1_inventory_owner;
ALTER FUNCTION hft_phase1_inventory.freeze_opening_source_v1() OWNER TO hft_r1_phase1_inventory_owner;
ALTER FUNCTION hft_phase1_inventory.assert_account_version_v1() OWNER TO hft_r1_phase1_inventory_owner;
ALTER FUNCTION hft_phase1_inventory.assert_leaf_v1(text,text,text) OWNER TO hft_r1_phase1_inventory_owner;
ALTER FUNCTION hft_phase1_inventory.dispatch_v1(jsonb,jsonb) OWNER TO hft_r1_phase1_inventory_owner;
ALTER SCHEMA hft_phase1_inventory OWNER TO hft_r1_phase1_inventory_owner;
SET LOCAL ROLE hft_r1_phase1_inventory_owner;
REVOKE ALL ON ALL TABLES IN SCHEMA hft_phase1_inventory FROM PUBLIC;
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA hft_phase1_inventory FROM PUBLIC;
GRANT USAGE ON SCHEMA hft_phase1_inventory TO hft_r1_phase1_inventory_np_login;
GRANT EXECUTE ON FUNCTION hft_phase1_inventory.dispatch_v1(jsonb,jsonb) TO hft_r1_phase1_inventory_np_login;
RESET ROLE;
COMMIT;
 THEN RAISE EXCEPTION 'HF133_QUANTITY_DENIED'; END IF;
   qty:=(p->>'quantityMicro')::bigint;
  END IF;
  loc:=chosen.location_key;selected_version:=chosen.product_version_code;lot:=chosen.batch_key;serial:=chosen.serial_key;
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('HFT:STOCK:'||he||':'||hw||':'||code||':'||COALESCE(lot,'')||':'||COALESCE(serial,''),0));
 SELECT * INTO im FROM hft.item WHERE legal_entity_id=he AND item_code=code AND active;
 IF NOT FOUND OR im.uom IS DISTINCT FROM uom OR NOT EXISTS(SELECT 1 FROM hft.item_version_catalog v WHERE v.legal_entity_id=he AND v.item_code=code AND v.version_code=selected_version AND v.state='ACTIVE')
 OR lot IS NULL OR serial IS NULL OR (lot<>'' AND lot!~'^[A-Za-z0-9][A-Za-z0-9._:-]{0,127}$dispatch$;

-- Internal writer owns no canonical tables. Only the definer can mutate the
-- named columns; the runtime has no relation or sequence privileges.
GRANT USAGE ON SCHEMA hft,hft_app_roles,hft_employee_login,hft_phase1 TO hft_r1_phase1_inventory_owner;
GRANT SELECT ON hft.employee,hft.legal_entity,hft.site,hft.warehouse,hft.item,hft.item_version_catalog,hft.location,hft.stock_hold,
 hft.stock_account,hft.stock_command,hft.stock_entry,hft.stock_command_seal,hft.stock_command_outcome,hft.audit_outbox,hft.audit_delivery,
 hft.serial_registry,hft.opening_count_session,hft.opening_count_line,hft_app_roles.scope_lock,hft_phase1.host_assignment TO hft_r1_phase1_inventory_owner;
GRANT INSERT ON hft.stock_command,hft.stock_entry,hft.stock_command_seal,hft.stock_command_outcome,hft.audit_outbox,hft.audit_delivery,hft.serial_registry,hft.opening_count_session,hft.opening_count_line TO hft_r1_phase1_inventory_owner;
GRANT INSERT(legal_entity_id,site_id,warehouse_id,item_code,product_version_code,location_key,batch_key,serial_key,condition,account_kind,custodian_employee_id),UPDATE(qty_micro,version) ON hft.stock_account TO hft_r1_phase1_inventory_owner;
-- Required by the existing post-seal entry guard's FOR UPDATE; the immutable
-- stock_command trigger still rejects all UPDATEs.
GRANT UPDATE(id) ON hft.stock_command TO hft_r1_phase1_inventory_owner;
GRANT USAGE ON SEQUENCE hft.stock_entry_id_seq TO hft_r1_phase1_inventory_owner;
GRANT EXECUTE ON FUNCTION hft_employee_login.employee_login_context_v1(text,text,text,text,bigint,bigint) TO hft_r1_phase1_inventory_owner;
GRANT CREATE ON SCHEMA hft_phase1_inventory TO hft_r1_phase1_inventory_owner;
ALTER TABLE hft_phase1_inventory.operation OWNER TO hft_r1_phase1_inventory_owner;
ALTER FUNCTION hft_phase1_inventory.deny_operation_change_v1() OWNER TO hft_r1_phase1_inventory_owner;
ALTER FUNCTION hft_phase1_inventory.assert_seal_v1(uuid) OWNER TO hft_r1_phase1_inventory_owner;
ALTER FUNCTION hft_phase1_inventory.freeze_opening_source_v1() OWNER TO hft_r1_phase1_inventory_owner;
ALTER FUNCTION hft_phase1_inventory.assert_account_version_v1() OWNER TO hft_r1_phase1_inventory_owner;
ALTER FUNCTION hft_phase1_inventory.assert_leaf_v1(text,text,text) OWNER TO hft_r1_phase1_inventory_owner;
ALTER FUNCTION hft_phase1_inventory.dispatch_v1(jsonb,jsonb) OWNER TO hft_r1_phase1_inventory_owner;
ALTER SCHEMA hft_phase1_inventory OWNER TO hft_r1_phase1_inventory_owner;
SET LOCAL ROLE hft_r1_phase1_inventory_owner;
REVOKE ALL ON ALL TABLES IN SCHEMA hft_phase1_inventory FROM PUBLIC;
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA hft_phase1_inventory FROM PUBLIC;
GRANT USAGE ON SCHEMA hft_phase1_inventory TO hft_r1_phase1_inventory_np_login;
GRANT EXECUTE ON FUNCTION hft_phase1_inventory.dispatch_v1(jsonb,jsonb) TO hft_r1_phase1_inventory_np_login;
RESET ROLE;
COMMIT;
) OR (serial<>'' AND serial!~'^[A-Za-z0-9][A-Za-z0-9._:-]{0,127}$dispatch$;

-- Internal writer owns no canonical tables. Only the definer can mutate the
-- named columns; the runtime has no relation or sequence privileges.
GRANT USAGE ON SCHEMA hft,hft_app_roles,hft_employee_login,hft_phase1 TO hft_r1_phase1_inventory_owner;
GRANT SELECT ON hft.employee,hft.legal_entity,hft.site,hft.warehouse,hft.item,hft.item_version_catalog,hft.location,hft.stock_hold,
 hft.stock_account,hft.stock_command,hft.stock_entry,hft.stock_command_seal,hft.stock_command_outcome,hft.audit_outbox,hft.audit_delivery,
 hft.serial_registry,hft.opening_count_session,hft.opening_count_line,hft_app_roles.scope_lock,hft_phase1.host_assignment TO hft_r1_phase1_inventory_owner;
GRANT INSERT ON hft.stock_command,hft.stock_entry,hft.stock_command_seal,hft.stock_command_outcome,hft.audit_outbox,hft.audit_delivery,hft.serial_registry,hft.opening_count_session,hft.opening_count_line TO hft_r1_phase1_inventory_owner;
GRANT INSERT(legal_entity_id,site_id,warehouse_id,item_code,product_version_code,location_key,batch_key,serial_key,condition,account_kind,custodian_employee_id),UPDATE(qty_micro,version) ON hft.stock_account TO hft_r1_phase1_inventory_owner;
-- Required by the existing post-seal entry guard's FOR UPDATE; the immutable
-- stock_command trigger still rejects all UPDATEs.
GRANT UPDATE(id) ON hft.stock_command TO hft_r1_phase1_inventory_owner;
GRANT USAGE ON SEQUENCE hft.stock_entry_id_seq TO hft_r1_phase1_inventory_owner;
GRANT EXECUTE ON FUNCTION hft_employee_login.employee_login_context_v1(text,text,text,text,bigint,bigint) TO hft_r1_phase1_inventory_owner;
GRANT CREATE ON SCHEMA hft_phase1_inventory TO hft_r1_phase1_inventory_owner;
ALTER TABLE hft_phase1_inventory.operation OWNER TO hft_r1_phase1_inventory_owner;
ALTER FUNCTION hft_phase1_inventory.deny_operation_change_v1() OWNER TO hft_r1_phase1_inventory_owner;
ALTER FUNCTION hft_phase1_inventory.assert_seal_v1(uuid) OWNER TO hft_r1_phase1_inventory_owner;
ALTER FUNCTION hft_phase1_inventory.freeze_opening_source_v1() OWNER TO hft_r1_phase1_inventory_owner;
ALTER FUNCTION hft_phase1_inventory.assert_account_version_v1() OWNER TO hft_r1_phase1_inventory_owner;
ALTER FUNCTION hft_phase1_inventory.assert_leaf_v1(text,text,text) OWNER TO hft_r1_phase1_inventory_owner;
ALTER FUNCTION hft_phase1_inventory.dispatch_v1(jsonb,jsonb) OWNER TO hft_r1_phase1_inventory_owner;
ALTER SCHEMA hft_phase1_inventory OWNER TO hft_r1_phase1_inventory_owner;
SET LOCAL ROLE hft_r1_phase1_inventory_owner;
REVOKE ALL ON ALL TABLES IN SCHEMA hft_phase1_inventory FROM PUBLIC;
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA hft_phase1_inventory FROM PUBLIC;
GRANT USAGE ON SCHEMA hft_phase1_inventory TO hft_r1_phase1_inventory_np_login;
GRANT EXECUTE ON FUNCTION hft_phase1_inventory.dispatch_v1(jsonb,jsonb) TO hft_r1_phase1_inventory_np_login;
RESET ROLE;
COMMIT;
)
 OR NOT ((im.control_type='NONE' AND lot='' AND serial='') OR (im.control_type='BATCH' AND lot<>'' AND serial='') OR (im.control_type='SERIAL' AND lot='' AND serial<>''))
 OR (serial<>'' AND qty<>1000000 AND NOT(action IN('COUNT','RECONCILE_COUNT') AND qty=0))
 THEN RAISE EXCEPTION 'HF133_ITEM_UOM_VERSION_TRACKING_DENIED'; END IF;
 PERFORM hft_phase1_inventory.assert_leaf_v1(he,hw,loc);
 IF action='COUNT' THEN
  observed:=qty;delta:=observed-chosen.qty_micro;
  result:=jsonb_build_object('state','COMMITTED','requestId',req::text,'action',action,'kind','INVENTORY','code',code,'productVersion',selected_version,'uom',uom,'accountId',chosen.id::text,'accountVersion',chosen.version::text,'locationId',loc,'referenceMicro',chosen.qty_micro::text,'observedMicro',observed::text,'varianceMicro',delta::text,'stockChanged',false,'authorizationMode','PHASE1_DIRECT');
 ELSIF action='RECONCILE_COUNT' AND delta=0 THEN
  result:=jsonb_build_object('state','COMMITTED','requestId',req::text,'action',action,'kind','INVENTORY','code',code,'productVersion',selected_version,'uom',uom,'countRequestId',count_id::text,'quantityMicro','0','stockChanged',false,'authorizationMode','PHASE1_DIRECT');
 ELSE
  IF qty<=0 OR EXISTS(SELECT 1 FROM hft.stock_hold WHERE legal_entity_id=he AND site_id=hs AND warehouse_id=hw AND active AND (item_code IS NULL OR item_code=code)) THEN RAISE EXCEPTION 'HF133_QUANTITY_OR_HOLD_DENIED'; END IF;
  IF action='OPENING' THEN
   source_id:=NULL;dest_loc:=loc;stock_kind:='OPENING';
   IF EXISTS(SELECT 1 FROM hft.stock_account WHERE (legal_entity_id,site_id,warehouse_id,item_code,product_version_code,location_key,batch_key,serial_key)=(he,hs,hw,code,selected_version,loc,lot,serial)) THEN RAISE EXCEPTION 'HF133_OPENING_DUPLICATE' USING ERRCODE='23505'; END IF;
   IF serial<>'' THEN INSERT INTO hft.serial_registry(legal_entity_id,item_code,serial_no,warehouse_id,state,product_version_code) VALUES(he,code,serial,hw,'AVAILABLE',selected_version); END IF;
   INSERT INTO hft.opening_count_session(legal_entity_id,warehouse_id,stock_epoch,status,counted_by) VALUES(he,hw,'PHASE1-'||req::text,'POSTED',sub) RETURNING id INTO doc_id;
   INSERT INTO hft.opening_count_line(session_id,line_no,item_code,inventory_state,location_key,serial_key,batch_key,counted_micro,variance_micro) VALUES(doc_id,1,code,'LOOSE',loc,serial,lot,qty,qty);
   source_doc:=doc_id::text;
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
  IF action IN('OPENING','TRANSFER') THEN
   INSERT INTO hft.stock_account(legal_entity_id,site_id,warehouse_id,item_code,product_version_code,location_key,batch_key,serial_key,condition,account_kind,custodian_employee_id)
   VALUES(he,hs,hw,code,selected_version,dest_loc,lot,serial,'GOOD','AVAILABLE','')
   ON CONFLICT(legal_entity_id,site_id,warehouse_id,item_code,product_version_code,location_key,batch_key,serial_key,condition,account_kind,custodian_employee_id) DO NOTHING;
   SELECT id INTO STRICT dest_id FROM hft.stock_account WHERE (legal_entity_id,site_id,warehouse_id,item_code,product_version_code,location_key,batch_key,serial_key,condition,account_kind,custodian_employee_id)=(he,hs,hw,code,selected_version,dest_loc,lot,serial,'GOOD','AVAILABLE','');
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
  INSERT INTO hft.stock_command(legal_entity_id,command_id,idempotency_key,payload_sha256,kind,source_document_id,source_action_key,actor_subject,approval_id,approval_revision,payload_contract_version,warehouse_id,item_code,location_id,batch_no,serial_no,site_id,quantity_micro,product_version_code,phase1_request_id,phase1_source_account_id,phase1_destination_account_id)
  VALUES(he,req::text,req::text,payload_digest,stock_kind,source_doc,source_action,sub,NULL,NULL,'HFT_PHASE1_STOCK_V1',hw,code,loc,lot,serial,hs,qty,selected_version,req,source_id,dest_id) RETURNING id INTO cmd_id;
  INSERT INTO hft.stock_entry(command_id,account_id,bucket,qty_delta_micro,batch_no,serial_no,product_version_code,account_before_version,account_after_version)
  VALUES(cmd_id,source_id,CASE WHEN source_id IS NULL THEN 'EXTERNAL' ELSE 'AVAILABLE' END,-qty,NULLIF(lot,''),NULLIF(serial,''),selected_version,source.version,source.version+1),
  (cmd_id,dest_id,CASE WHEN dest_id IS NULL THEN 'EXTERNAL' ELSE 'AVAILABLE' END,qty,NULLIF(lot,''),NULLIF(serial,''),selected_version,dest.version,dest.version+1);
  SELECT jsonb_agg(jsonb_build_object('entryId',en.id::text,'accountId',en.account_id::text,'bucket',en.bucket,'location',sa.location_key,'deltaMicro',en.qty_delta_micro::text,
    'beforeVersion',en.account_before_version::text,'afterVersion',en.account_after_version::text,'beforeMicro',CASE WHEN sa.id IS NULL THEN NULL ELSE (sa.qty_micro-en.qty_delta_micro)::text END,
    'afterMicro',sa.qty_micro::text) ORDER BY en.id),
   encode(sha256(convert_to(string_agg(en.id::text||'/'||en.bucket||'/'||COALESCE(en.account_id::text,'-')||'/'||en.qty_delta_micro::text||'/'||COALESCE(en.employee_id,'')||'/'||COALESCE(en.batch_no,'')||'/'||COALESCE(en.serial_no,''),E'\n' ORDER BY en.id),'UTF8')),'hex')
  INTO movements,movement_digest FROM hft.stock_entry en LEFT JOIN hft.stock_account sa ON sa.id=en.account_id WHERE en.command_id=cmd_id;
  result:=jsonb_build_object('state','COMMITTED','requestId',req::text,'commandId',req::text,'action',action,'kind','INVENTORY','code',code,'stockKind',stock_kind,'productVersion',selected_version,'uom',uom,'quantityMicro',qty::text,'movements',movements,'stockChanged',true,'authorizationMode','PHASE1_DIRECT');
  audit_event:=jsonb_build_object('schema','HFT_PHASE1_STOCK_EVENT_V1','actor',sub,'homeEntity',e,'employeeId',emp,'personId',person,'sessionId',a->>'sessionId','payloadSha256',payload_digest,'result',result);
  audit_text:=audit_event::text;
  INSERT INTO hft.audit_outbox(command_id,canonical_event,canonical_text,canonical_sha256) VALUES(cmd_id,audit_event,audit_text,encode(sha256(convert_to(audit_text,'UTF8')),'hex')) RETURNING id INTO outbox_id;
  INSERT INTO hft.audit_delivery(outbox_id,state) VALUES(outbox_id,'PENDING');
  INSERT INTO hft.stock_command_outcome(command_id,result,committed_by) VALUES(cmd_id,result,sub);
  SELECT * INTO STRICT chosen FROM hft.stock_account WHERE id=COALESCE(source_id,dest_id);
  INSERT INTO hft.stock_command_seal(command_id,movement_sha256,audit_sha256,outcome_sha256,quantity_micro,available_account_id,available_after_micro,available_after_version,sealed_by,product_version_code)
  VALUES(cmd_id,movement_digest,encode(sha256(convert_to(audit_text,'UTF8')),'hex'),encode(sha256(convert_to(result::text,'UTF8')),'hex'),qty,chosen.id,chosen.qty_micro,chosen.version,sub,selected_version);
 END IF;
 INSERT INTO hft_phase1_inventory.operation(request_id,action,host_entity,host_site,host_warehouse,home_entity,employee_id,person_id,actor_subject,session_id,payload,payload_sha256,command_uuid,count_request_id,result)
 VALUES(req,action,he,hs,hw,e,emp,person,sub,a->>'sessionId',p,payload_digest,cmd_id,count_id,result);
 IF cmd_id IS NOT NULL THEN PERFORM hft_phase1_inventory.assert_seal_v1(cmd_id); END IF;
 SET CONSTRAINTS ALL IMMEDIATE;
 RETURN result;
END $dispatch$;

-- Internal writer owns no canonical tables. Only the definer can mutate the
-- named columns; the runtime has no relation or sequence privileges.
GRANT USAGE ON SCHEMA hft,hft_app_roles,hft_employee_login,hft_phase1 TO hft_r1_phase1_inventory_owner;
GRANT SELECT ON hft.employee,hft.legal_entity,hft.site,hft.warehouse,hft.item,hft.item_version_catalog,hft.location,hft.stock_hold,
 hft.stock_account,hft.stock_command,hft.stock_entry,hft.stock_command_seal,hft.stock_command_outcome,hft.audit_outbox,hft.audit_delivery,
 hft.serial_registry,hft.opening_count_session,hft.opening_count_line,hft_app_roles.scope_lock,hft_phase1.host_assignment TO hft_r1_phase1_inventory_owner;
GRANT INSERT ON hft.stock_command,hft.stock_entry,hft.stock_command_seal,hft.stock_command_outcome,hft.audit_outbox,hft.audit_delivery,hft.serial_registry,hft.opening_count_session,hft.opening_count_line TO hft_r1_phase1_inventory_owner;
GRANT INSERT(legal_entity_id,site_id,warehouse_id,item_code,product_version_code,location_key,batch_key,serial_key,condition,account_kind,custodian_employee_id),UPDATE(qty_micro,version) ON hft.stock_account TO hft_r1_phase1_inventory_owner;
-- Required by the existing post-seal entry guard's FOR UPDATE; the immutable
-- stock_command trigger still rejects all UPDATEs.
GRANT UPDATE(id) ON hft.stock_command TO hft_r1_phase1_inventory_owner;
GRANT USAGE ON SEQUENCE hft.stock_entry_id_seq TO hft_r1_phase1_inventory_owner;
GRANT EXECUTE ON FUNCTION hft_employee_login.employee_login_context_v1(text,text,text,text,bigint,bigint) TO hft_r1_phase1_inventory_owner;
GRANT CREATE ON SCHEMA hft_phase1_inventory TO hft_r1_phase1_inventory_owner;
ALTER TABLE hft_phase1_inventory.operation OWNER TO hft_r1_phase1_inventory_owner;
ALTER FUNCTION hft_phase1_inventory.deny_operation_change_v1() OWNER TO hft_r1_phase1_inventory_owner;
ALTER FUNCTION hft_phase1_inventory.assert_seal_v1(uuid) OWNER TO hft_r1_phase1_inventory_owner;
ALTER FUNCTION hft_phase1_inventory.freeze_opening_source_v1() OWNER TO hft_r1_phase1_inventory_owner;
ALTER FUNCTION hft_phase1_inventory.assert_account_version_v1() OWNER TO hft_r1_phase1_inventory_owner;
ALTER FUNCTION hft_phase1_inventory.assert_leaf_v1(text,text,text) OWNER TO hft_r1_phase1_inventory_owner;
ALTER FUNCTION hft_phase1_inventory.dispatch_v1(jsonb,jsonb) OWNER TO hft_r1_phase1_inventory_owner;
ALTER SCHEMA hft_phase1_inventory OWNER TO hft_r1_phase1_inventory_owner;
SET LOCAL ROLE hft_r1_phase1_inventory_owner;
REVOKE ALL ON ALL TABLES IN SCHEMA hft_phase1_inventory FROM PUBLIC;
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA hft_phase1_inventory FROM PUBLIC;
GRANT USAGE ON SCHEMA hft_phase1_inventory TO hft_r1_phase1_inventory_np_login;
GRANT EXECUTE ON FUNCTION hft_phase1_inventory.dispatch_v1(jsonb,jsonb) TO hft_r1_phase1_inventory_np_login;
RESET ROLE;
COMMIT;
