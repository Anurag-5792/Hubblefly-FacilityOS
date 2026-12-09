-- HF134 provider installation wrapper; exact accepted source d4e992794839fa225e2ca6556e41e390cd760924, SQL blob 6ad8dd29dc09c534e5269b04b6e9563dc24ded76.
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
 THEN RAISE EXCEPTION 'HF134_TARGET_DENIED'; END IF;
END $target$;

SELECT pg_advisory_xact_lock(1212568624,77);

DO $preflight$
BEGIN
 IF to_regclass('hft_phase1_inventory.operation') IS NULL
 OR EXISTS(SELECT 1 FROM pg_attribute WHERE attrelid='hft.supplier_invoice_line'::regclass AND attname='phase1_request_id' AND NOT attisdropped)
 OR NOT EXISTS(SELECT 1 FROM pg_proc WHERE oid=to_regprocedure('hft_phase1_inventory.dispatch_v1(jsonb,jsonb)') AND prosecdef AND encode(sha256(convert_to(prosrc,'UTF8')),'hex')='1065730caeeb9cc55caed47275c91f4b480f5ad65c988623a8c8e9870357a935')
 OR NOT EXISTS(SELECT 1 FROM pg_proc WHERE oid=to_regprocedure('hft_phase1_inventory.assert_seal_v1(uuid)') AND encode(sha256(convert_to(prosrc,'UTF8')),'hex')='3114ae665ce537f09025a4f974bacb10437cae2e509503d44f5c5096594ee9aa')
 OR NOT EXISTS(SELECT 1 FROM pg_proc WHERE oid=to_regprocedure('hft.enforce_stock_command_parent_v3()') AND encode(sha256(convert_to(prosrc,'UTF8')),'hex')='89bbc007395a52ccff9c8bb31fb23b6eac74e3dc79e2fe01f48b97a3ae8f908f')
 OR NOT EXISTS(SELECT 1 FROM pg_proc WHERE oid=to_regprocedure('hft.assert_grn_receipt_cumulative_v2(uuid)') AND encode(sha256(convert_to(prosrc,'UTF8')),'hex')='7e02cfe529859b37f7a35c7b54af0269866fac66349eeadabba7dd0677d9abbd')
 OR EXISTS(SELECT 1 FROM hft.stock_command WHERE payload_contract_version<>'HFT_PHASE1_STOCK_V1')
 OR EXISTS(SELECT 1 FROM hft.supplier_invoice)
 OR EXISTS(SELECT 1 FROM hft.grn)
 THEN RAISE EXCEPTION 'HF134_PREREQUISITES_DENIED'; END IF;
END $preflight$;

DO $provider_preflight$ BEGIN
 IF current_user<>session_user OR (SELECT count(*) FROM pg_auth_members m JOIN pg_roles r ON r.oid=m.roleid JOIN pg_roles g ON g.oid=m.grantor JOIN pg_roles u ON u.oid=m.member WHERE r.rolname IN('hft_engineering','hft_r1_phase1_inventory_owner') AND u.rolname=session_user AND g.rolname='cloud_admin' AND g.rolsuper AND m.admin_option AND NOT m.inherit_option AND NOT m.set_option)<>2
 OR EXISTS(SELECT 1 FROM pg_roles r WHERE r.rolname IN('hft_engineering','hft_r1_phase1_inventory_owner') AND (r.rolcanlogin OR r.rolinherit OR r.rolsuper OR r.rolcreaterole OR r.rolcreatedb OR r.rolreplication OR r.rolbypassrls OR pg_has_role(session_user,r.oid,'SET') OR pg_has_role(session_user,r.oid,'USAGE')))
 OR has_schema_privilege('hft_engineering','hft_phase1_inventory','USAGE,CREATE')
 OR EXISTS(SELECT 1 FROM pg_attribute a JOIN pg_class c ON c.oid=a.attrelid JOIN pg_namespace z ON z.oid=c.relnamespace WHERE z.nspname='hft_phase1_inventory' AND c.relname='operation' AND a.attname='request_id' AND has_column_privilege('hft_engineering',c.oid,a.attnum,'REFERENCES'))
 THEN RAISE EXCEPTION 'HF134_NEON_PROVIDER_PREFLIGHT_DENIED'; END IF; END $provider_preflight$;

GRANT hft_engineering,hft_r1_phase1_inventory_owner TO hft_r1_retained_masters_np077_owner WITH ADMIN FALSE, INHERIT FALSE, SET TRUE GRANTED BY CURRENT_USER;

SET LOCAL ROLE hft_r1_phase1_inventory_owner;

GRANT USAGE ON SCHEMA hft_phase1_inventory TO hft_engineering;

GRANT REFERENCES(request_id) ON hft_phase1_inventory.operation TO hft_engineering;

RESET ROLE;

SET LOCAL ROLE hft_engineering;

-- Preserve legacy contracts and all canonical balance, movement and seal rows.
ALTER TABLE hft.stock_command DROP CONSTRAINT phase1_direct_authorization_boundary;

ALTER TABLE hft.stock_command ADD CONSTRAINT phase1_direct_authorization_boundary CHECK(
 (payload_contract_version='HFT_STOCK_COMMAND_V2' AND approval_id IS NOT NULL AND approval_revision IS NOT NULL AND phase1_request_id IS NULL AND phase1_source_account_id IS NULL AND phase1_destination_account_id IS NULL)
 OR (payload_contract_version='HFT_PHASE1_STOCK_V1' AND kind IN('OPENING','TRANSFER','COUNT_ADJUSTMENT','RECEIVE')
 AND approval_id IS NULL AND approval_revision IS NULL AND phase1_request_id IS NOT NULL AND command_id=phase1_request_id::text AND idempotency_key=command_id
 AND (phase1_source_account_id IS NOT NULL OR phase1_destination_account_id IS NOT NULL)
 AND phase1_source_account_id IS DISTINCT FROM phase1_destination_account_id
 AND (kind NOT IN('OPENING','RECEIVE') OR (phase1_source_account_id IS NULL AND phase1_destination_account_id IS NOT NULL))
 AND (kind<>'TRANSFER' OR (phase1_source_account_id IS NOT NULL AND phase1_destination_account_id IS NOT NULL))
 AND (kind<>'COUNT_ADJUSTMENT' OR ((phase1_source_account_id IS NULL)<>(phase1_destination_account_id IS NULL)))));

RESET ROLE;

SET LOCAL ROLE hft_r1_phase1_inventory_owner;

ALTER TABLE hft_phase1_inventory.operation DROP CONSTRAINT operation_action_check;

ALTER TABLE hft_phase1_inventory.operation ADD CONSTRAINT operation_action_check CHECK(action IN('OPENING','TRANSFER','COUNT','RECONCILE_COUNT','INVOICE_LINE','RECEIVE'));

ALTER TABLE hft_phase1_inventory.operation DROP CONSTRAINT operation_check;

ALTER TABLE hft_phase1_inventory.operation ADD CONSTRAINT operation_check CHECK(
 (action IN('COUNT','INVOICE_LINE') AND command_uuid IS NULL AND count_request_id IS NULL)
 OR (action IN('OPENING','TRANSFER') AND command_uuid IS NOT NULL AND count_request_id IS NULL)
 OR (action='RECONCILE_COUNT' AND count_request_id IS NOT NULL)
 OR (action='RECEIVE' AND count_request_id IS NULL AND ((command_uuid IS NOT NULL AND result->>'stockChanged'='true' AND (payload->>'quantityMicro')::bigint>0)
 OR (command_uuid IS NULL AND result->>'stockChanged'='false' AND payload->>'quantityMicro'='0'))));

RESET ROLE;

SET LOCAL ROLE hft_engineering;

ALTER TABLE hft.supplier_invoice ADD COLUMN phase1_direct boolean NOT NULL DEFAULT false;

ALTER TABLE hft.supplier_invoice_line ADD COLUMN phase1_request_id uuid UNIQUE REFERENCES hft_phase1_inventory.operation(request_id) DEFERRABLE INITIALLY DEFERRED;

ALTER TABLE hft.grn ADD COLUMN phase1_direct boolean NOT NULL DEFAULT false;

ALTER TABLE hft.grn_line ADD COLUMN phase1_request_id uuid UNIQUE REFERENCES hft_phase1_inventory.operation(request_id) DEFERRABLE INITIALLY DEFERRED;

ALTER TABLE hft.grn ADD CONSTRAINT hf134_direct_grn_no_business_approval CHECK(NOT phase1_direct OR (prepared_by IS NOT NULL AND checked_by IS NULL AND authorized_by IS NULL));

RESET ROLE;

SET LOCAL ROLE hft_r1_phase1_inventory_owner;

CREATE FUNCTION hft_phase1_inventory.assert_invoice_source_v1(p_line uuid) RETURNS void LANGUAGE plpgsql VOLATILE SET search_path=pg_catalog,pg_temp AS $invoicecheck$
DECLARE il hft.supplier_invoice_line%ROWTYPE; inv hft.supplier_invoice%ROWTYPE; op hft_phase1_inventory.operation%ROWTYPE;
BEGIN
 SELECT * INTO STRICT il FROM hft.supplier_invoice_line WHERE id=p_line;
 IF il.phase1_request_id IS NULL THEN RAISE EXCEPTION 'HF134_INVOICE_SOURCE_DENIED'; END IF;
 SELECT * INTO STRICT inv FROM hft.supplier_invoice WHERE id=il.invoice_id;
 SELECT * INTO STRICT op FROM hft_phase1_inventory.operation WHERE request_id=il.phase1_request_id AND action='INVOICE_LINE';
 IF NOT inv.phase1_direct OR inv.legal_entity_id<>il.legal_entity_id OR op.host_entity<>il.legal_entity_id
 OR op.command_uuid IS NOT NULL OR op.count_request_id IS NOT NULL
 OR op.payload_sha256<>encode(sha256(convert_to(op.payload::text,'UTF8')),'hex')
 OR op.payload->>'supplierId' IS DISTINCT FROM inv.supplier_id OR op.payload->>'invoiceNumber' IS DISTINCT FROM inv.invoice_key
 OR op.payload->>'invoiceDate' IS DISTINCT FROM inv.invoice_date::text OR op.payload->>'lineNumber' IS DISTINCT FROM il.line_no::text
 OR op.payload->>'code' IS DISTINCT FROM il.item_code OR op.payload->>'quantityMicro' IS DISTINCT FROM il.authorized_micro::text
 OR op.result->>'invoiceLineId' IS DISTINCT FROM il.id::text OR op.result->>'invoiceId' IS DISTINCT FROM inv.id::text
 OR op.result->>'stockChanged' IS DISTINCT FROM 'false' OR op.result->>'authorizationMode' IS DISTINCT FROM 'PHASE1_DIRECT'
 OR NOT EXISTS(SELECT 1 FROM hft.item_version_catalog v WHERE v.legal_entity_id=il.legal_entity_id AND v.item_code=il.item_code AND v.version_code=op.payload->>'productVersion')
 THEN RAISE EXCEPTION 'HF134_INVOICE_SOURCE_DENIED'; END IF;
END $invoicecheck$;

CREATE FUNCTION hft_phase1_inventory.assert_receipt_source_v1(p_grn uuid,p_line integer) RETURNS void LANGUAGE plpgsql VOLATILE SET search_path=pg_catalog,pg_temp AS $receiptcheck$
DECLARE g hft.grn%ROWTYPE; gl hft.grn_line%ROWTYPE; il hft.supplier_invoice_line%ROWTYPE; inv hft.supplier_invoice%ROWTYPE;
 op hft_phase1_inventory.operation%ROWTYPE; invoice_op hft_phase1_inventory.operation%ROWTYPE; r hft.grn_partial_receipt%ROWTYPE; c hft.stock_command%ROWTYPE;
 accepted bigint;
BEGIN
 SELECT * INTO STRICT g FROM hft.grn WHERE id=p_grn;
 SELECT * INTO STRICT gl FROM hft.grn_line WHERE grn_id=p_grn AND line_no=p_line;
 IF NOT g.phase1_direct OR gl.phase1_request_id IS NULL OR g.authorized_by IS NOT NULL OR g.checked_by IS NOT NULL THEN RAISE EXCEPTION 'HF134_RECEIPT_SOURCE_DENIED'; END IF;
 SELECT * INTO STRICT op FROM hft_phase1_inventory.operation WHERE request_id=gl.phase1_request_id AND action='RECEIVE';
 SELECT * INTO STRICT il FROM hft.supplier_invoice_line WHERE id=gl.invoice_line_id;
 SELECT * INTO STRICT inv FROM hft.supplier_invoice WHERE id=il.invoice_id;
 SELECT * INTO STRICT invoice_op FROM hft_phase1_inventory.operation WHERE request_id=il.phase1_request_id AND action='INVOICE_LINE';
 PERFORM hft_phase1_inventory.assert_invoice_source_v1(il.id);
 accepted:=(op.payload->>'quantityMicro')::bigint;
 IF (g.legal_entity_id,g.warehouse_id,g.invoice_id,g.supplier_id,g.invoice_key,g.invoice_date)
 IS DISTINCT FROM (op.host_entity,op.host_warehouse,inv.id,inv.supplier_id,inv.invoice_key,inv.invoice_date)
 OR (op.host_entity,op.host_site,op.host_warehouse) IS DISTINCT FROM (invoice_op.host_entity,invoice_op.host_site,invoice_op.host_warehouse)
 OR gl.legal_entity_id<>g.legal_entity_id OR gl.item_code<>il.item_code OR gl.invoice_id<>inv.id OR gl.line_no<>il.line_no
 OR op.payload_sha256<>encode(sha256(convert_to(op.payload::text,'UTF8')),'hex')
 OR op.payload->>'invoiceLineId' IS DISTINCT FROM il.id::text OR op.payload->>'code' IS DISTINCT FROM il.item_code
 OR op.payload->>'productVersion' IS DISTINCT FROM invoice_op.payload->>'productVersion' OR op.payload->>'uom' IS DISTINCT FROM invoice_op.payload->>'uom'
 OR op.payload->>'physicalReceiptId' IS DISTINCT FROM g.physical_receipt_id OR op.payload->>'deliveredMicro' IS DISTINCT FROM gl.ordered_micro::text
 OR accepted<>gl.accepted_micro OR accepted<0 OR accepted>gl.ordered_micro
 OR op.result->>'grnId' IS DISTINCT FROM g.id::text OR op.result->>'invoiceLineId' IS DISTINCT FROM il.id::text
 OR op.result->>'deliveredMicro' IS DISTINCT FROM gl.ordered_micro::text OR op.result->>'quantityMicro' IS DISTINCT FROM accepted::text
 OR op.result->>'rejectedMicro' IS DISTINCT FROM (gl.ordered_micro-accepted)::text OR op.result->>'qcNote' IS DISTINCT FROM op.payload->>'qcNote'
 OR length(btrim(op.payload->>'qcNote')) NOT BETWEEN 1 AND 500
 OR op.result->>'authorizationMode' IS DISTINCT FROM 'PHASE1_DIRECT'
 THEN RAISE EXCEPTION 'HF134_RECEIPT_SOURCE_DENIED'; END IF;
 IF accepted=0 THEN
  IF op.command_uuid IS NOT NULL OR op.result->>'stockChanged' IS DISTINCT FROM 'false' OR EXISTS(SELECT 1 FROM hft.grn_partial_receipt WHERE grn_id=g.id AND line_no=gl.line_no)
  THEN RAISE EXCEPTION 'HF134_REJECTED_STOCK_DENIED'; END IF;
 ELSE
  SELECT * INTO STRICT r FROM hft.grn_partial_receipt WHERE grn_id=g.id AND line_no=gl.line_no;
  SELECT * INTO STRICT c FROM hft.stock_command WHERE id=op.command_uuid;
  IF r.accepted_micro<>accepted OR r.qc_state<>'ACCEPTED' OR r.evidence_reference IS DISTINCT FROM op.payload->>'qcNote'
   OR r.receipt_key<>g.physical_receipt_id OR r.location_id IS DISTINCT FROM op.payload->>'locationId'
   OR r.batch_no IS DISTINCT FROM op.payload->>'batch' OR r.serial_no IS DISTINCT FROM op.payload->>'serial'
   OR c.kind<>'RECEIVE' OR c.payload_contract_version<>'HFT_PHASE1_STOCK_V1' OR c.phase1_request_id<>op.request_id
   OR c.source_receipt_id IS DISTINCT FROM r.id OR c.source_line_no IS DISTINCT FROM gl.line_no
   OR c.source_document_id<>g.id::text OR c.source_action_key<>r.receipt_key||':'||r.line_no::text
   OR c.actor_subject<>op.actor_subject OR c.quantity_micro<>accepted OR c.product_version_code IS DISTINCT FROM op.payload->>'productVersion'
   OR c.location_id IS DISTINCT FROM r.location_id OR c.phase1_source_account_id IS NOT NULL OR c.phase1_destination_account_id IS NULL
   OR op.result->>'stockChanged' IS DISTINCT FROM 'true' OR op.result->>'receiptId' IS DISTINCT FROM r.id::text
  THEN RAISE EXCEPTION 'HF134_ACCEPTED_RECEIPT_DENIED'; END IF;
 END IF;
END $receiptcheck$;

-- Direct sources are immutable except actual counters/status advanced by the
-- same writer. Existing posted-source and cumulative reconstruction remain.
CREATE FUNCTION hft_phase1_inventory.freeze_receiving_v1() RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $freeze$
DECLARE direct_source boolean; allowed text[];
BEGIN
 IF TG_TABLE_NAME='supplier_invoice' THEN direct_source:=OLD.phase1_direct;allowed:=ARRAY['status'];
 ELSIF TG_TABLE_NAME='supplier_invoice_line' THEN direct_source:=OLD.phase1_request_id IS NOT NULL;allowed:=ARRAY['received_micro'];
 ELSIF TG_TABLE_NAME='grn' THEN direct_source:=OLD.phase1_direct;allowed:=ARRAY['status'];
 ELSIF TG_TABLE_NAME='grn_line' THEN direct_source:=OLD.phase1_request_id IS NOT NULL;allowed:=ARRAY['accepted_micro'];
 ELSE RAISE EXCEPTION 'HF134_SOURCE_TRIGGER_DENIED'; END IF;
 IF direct_source THEN
  IF TG_OP='DELETE' THEN RAISE EXCEPTION 'HF134_SOURCE_IMMUTABLE'; END IF;
  IF (to_jsonb(NEW)-allowed) IS DISTINCT FROM (to_jsonb(OLD)-allowed) THEN RAISE EXCEPTION 'HF134_SOURCE_IMMUTABLE'; END IF;
 END IF;
 IF TG_OP='DELETE' THEN RETURN OLD; END IF;
 RETURN NEW;
END $freeze$;

GRANT EXECUTE ON FUNCTION hft_phase1_inventory.freeze_receiving_v1() TO hft_engineering;

RESET ROLE;

SET LOCAL ROLE hft_engineering;

CREATE TRIGGER hf134_invoice_identity BEFORE UPDATE OR DELETE ON hft.supplier_invoice FOR EACH ROW EXECUTE FUNCTION hft_phase1_inventory.freeze_receiving_v1();

CREATE TRIGGER hf134_invoice_line_identity BEFORE UPDATE OR DELETE ON hft.supplier_invoice_line FOR EACH ROW EXECUTE FUNCTION hft_phase1_inventory.freeze_receiving_v1();

CREATE TRIGGER hf134_grn_identity BEFORE UPDATE OR DELETE ON hft.grn FOR EACH ROW EXECUTE FUNCTION hft_phase1_inventory.freeze_receiving_v1();

CREATE TRIGGER hf134_grn_line_identity BEFORE UPDATE OR DELETE ON hft.grn_line FOR EACH ROW EXECUTE FUNCTION hft_phase1_inventory.freeze_receiving_v1();

ALTER TABLE hft.supplier_invoice ENABLE ALWAYS TRIGGER hf134_invoice_identity;

ALTER TABLE hft.supplier_invoice_line ENABLE ALWAYS TRIGGER hf134_invoice_line_identity;

ALTER TABLE hft.grn ENABLE ALWAYS TRIGGER hf134_grn_identity;

ALTER TABLE hft.grn_line ENABLE ALWAYS TRIGGER hf134_grn_line_identity;

CREATE OR REPLACE FUNCTION hft.enforce_stock_command_parent_v3()
RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
 IF NEW.payload_contract_version='HFT_PHASE1_STOCK_V1' THEN
  IF NEW.kind NOT IN('OPENING','TRANSFER','COUNT_ADJUSTMENT','RECEIVE') OR NEW.phase1_request_id IS NULL
  OR NEW.approval_id IS NOT NULL OR NEW.approval_revision IS NOT NULL
  THEN RAISE EXCEPTION 'HF133_DIRECT_PARENT_DENIED'; END IF;
  IF NEW.kind<>'RECEIVE' THEN RETURN NEW; END IF;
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

CREATE OR REPLACE FUNCTION hft.assert_grn_receipt_cumulative_v2(p_grn uuid)
RETURNS void LANGUAGE plpgsql AS $$
DECLARE g hft.grn%ROWTYPE;
  li record;
  posted_total numeric := 0;
  ordered_total numeric := 0;
  line_total bigint := 0;
BEGIN
 SELECT * INTO g FROM hft.grn WHERE id=p_grn;
 IF g.id IS NULL THEN RETURN; END IF;
 FOR li IN
   SELECT gl.line_no,gl.accepted_micro,gl.ordered_micro,
     COALESCE(SUM(c.quantity_micro),0)::numeric AS posted_micro,
     COUNT(c.id) AS posted_count
   FROM hft.grn_line gl LEFT JOIN hft.grn_partial_receipt r
      ON r.grn_id=gl.grn_id AND r.line_no=gl.line_no
     LEFT JOIN hft.stock_command c ON c.source_receipt_id=r.id
   WHERE gl.grn_id=p_grn
   GROUP BY gl.grn_id,gl.line_no,gl.accepted_micro,gl.ordered_micro
 LOOP
   IF li.accepted_micro::numeric<>li.posted_micro OR
      li.posted_micro>li.ordered_micro THEN
      RAISE EXCEPTION 'GRN_ACCEPTED_QTY_NOT_BACKED_BY_POSTED_RECEIPTS';
   END IF;
   IF g.phase1_direct THEN PERFORM hft_phase1_inventory.assert_receipt_source_v1(g.id,li.line_no); END IF;
  line_total:=line_total+1;
   posted_total:=posted_total+li.posted_micro;
   ordered_total:=ordered_total+li.ordered_micro;
 END LOOP;
 -- Each posted physical receipt must still be authorized, identified,
 -- QC-accepted, supported by exact evidence and match its immutable quantity.
 IF EXISTS (
   SELECT 1 FROM hft.grn_partial_receipt r
     JOIN hft.stock_command c ON c.source_receipt_id=r.id
     WHERE r.grn_id=p_grn AND (
       c.kind<>'RECEIVE' OR c.source_document_id<>p_grn::text
       OR c.source_line_no<>r.line_no
       OR c.quantity_micro<>r.accepted_micro
       OR r.qc_state<>'ACCEPTED' OR length(trim(r.evidence_reference))=0
       OR (g.authorized_by IS NULL AND NOT (g.phase1_direct AND c.payload_contract_version='HFT_PHASE1_STOCK_V1'))
     )
 ) THEN RAISE EXCEPTION 'GRN_POSTED_RECEIPT_AUTHORIZATION_OR_QC_INVALID'; END IF;
 -- Only zero-receipt source documents may remain in pre-receipt states.
 IF (posted_total=0 AND g.status IN ('RECEIVED','PARTIALLY_RECEIVED')) OR
    (posted_total>0 AND (line_total=0 OR
      (posted_total=ordered_total AND g.status<>'RECEIVED') OR
      (posted_total<ordered_total AND g.status<>'PARTIALLY_RECEIVED'))) THEN
    RAISE EXCEPTION 'GRN_STATUS_NOT_BACKED_BY_CUMULATIVE_RECEIPTS';
 END IF;
END $$;

RESET ROLE;

SET LOCAL ROLE hft_r1_phase1_inventory_owner;

CREATE OR REPLACE FUNCTION hft_phase1_inventory.assert_seal_v1(p_id uuid) RETURNS void LANGUAGE plpgsql VOLATILE SET search_path=pg_catalog,pg_temp AS $directseal$
DECLARE c hft.stock_command%ROWTYPE; s hft.stock_command_seal%ROWTYPE;
 o hft_phase1_inventory.operation%ROWTYPE; audit hft.audit_outbox%ROWTYPE; sealed_result jsonb;
 before_qty numeric; after_qty numeric; leg record; movement_digest text; expected_account uuid; expected_location text;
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
 OR s.quantity_micro<>c.quantity_micro OR s.product_version_code<>c.product_version_code OR s.sealed_by<>c.actor_subject OR s.employee_id<>'' OR s.original_issue_command_id<>''
 OR audit.canonical_event IS DISTINCT FROM jsonb_build_object('schema','HFT_PHASE1_STOCK_EVENT_V1','actor',c.actor_subject,'homeEntity',o.home_entity,'employeeId',o.employee_id,'personId',o.person_id,'sessionId',o.session_id,'payloadSha256',o.payload_sha256,'result',sealed_result)
 OR audit.canonical_text::jsonb IS DISTINCT FROM audit.canonical_event
 OR audit.canonical_sha256<>encode(sha256(convert_to(audit.canonical_text,'UTF8')),'hex')
 OR s.audit_sha256<>audit.canonical_sha256 OR s.outcome_sha256<>encode(sha256(convert_to(sealed_result::text,'UTF8')),'hex')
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
 IF s.available_account_id<>expected_account OR NOT EXISTS(SELECT 1 FROM jsonb_array_elements(sealed_result->'movements') mv WHERE mv->>'accountId'=expected_account::text AND mv->>'afterMicro'=s.available_after_micro::text AND mv->>'afterVersion'=s.available_after_version::text)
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
 read_only:=action IN('CONTEXT','CATALOG','BALANCES','HISTORY','RECONCILE','INVOICES');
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
 OR action='RECEIVE' AND NOT roles&&ARRAY['OWNER_ADMIN','STORES_IN_CHARGE','STORES_OPERATOR']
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
   ORDER BY location_id LIMIT 1001) l),'suppliers',(SELECT COALESCE(jsonb_agg(to_jsonb(su) ORDER BY su.code),'[]'::jsonb) FROM (SELECT supplier_id AS code,legal_name AS name FROM hft.supplier WHERE legal_entity_id=he AND active ORDER BY supplier_id LIMIT 1001) su));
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
 IF action NOT IN('OPENING','TRANSFER','COUNT','RECONCILE_COUNT','INVOICE_LINE','RECEIVE') OR code IS NULL OR code!~'^[A-Za-z0-9][A-Za-z0-9._:-]{1,127}$'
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
 SELECT * INTO im FROM hft.item WHERE legal_entity_id=he AND item_code=code AND active;
 IF NOT FOUND OR im.uom IS DISTINCT FROM uom OR NOT EXISTS(SELECT 1 FROM hft.item_version_catalog v WHERE v.legal_entity_id=he AND v.item_code=code AND v.version_code=selected_version AND v.state='ACTIVE')
 OR lot IS NULL OR serial IS NULL OR (lot<>'' AND lot!~'^[A-Za-z0-9][A-Za-z0-9._:-]{0,127}$') OR (serial<>'' AND serial!~'^[A-Za-z0-9][A-Za-z0-9._:-]{0,127}$')
 OR NOT ((im.control_type='NONE' AND lot='' AND serial='') OR (im.control_type='BATCH' AND lot<>'' AND serial='') OR (im.control_type='SERIAL' AND lot='' AND serial<>''))
 OR (serial<>'' AND qty<>1000000 AND NOT(action IN('COUNT','RECONCILE_COUNT','RECEIVE') AND qty=0))
 OR (action='RECEIVE' AND serial<>'' AND delivered<>1000000)
 THEN RAISE EXCEPTION 'HF133_ITEM_UOM_VERSION_TRACKING_DENIED'; END IF;
 PERFORM hft_phase1_inventory.assert_leaf_v1(he,hw,loc);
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
  IF action IN('OPENING','TRANSFER','RECEIVE') THEN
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
  INSERT INTO hft.stock_command(legal_entity_id,command_id,idempotency_key,payload_sha256,kind,source_document_id,source_action_key,actor_subject,approval_id,approval_revision,payload_contract_version,warehouse_id,item_code,location_id,batch_no,serial_no,site_id,quantity_micro,product_version_code,phase1_request_id,phase1_source_account_id,phase1_destination_account_id,source_receipt_id,source_line_no)
  VALUES(he,req::text,req::text,payload_digest,stock_kind,source_doc,source_action,sub,NULL,NULL,'HFT_PHASE1_STOCK_V1',hw,code,loc,lot,serial,hs,qty,selected_version,req,source_id,dest_id,receipt_id,CASE WHEN action='RECEIVE' THEN receipt_line ELSE NULL END) RETURNING id INTO cmd_id;
  INSERT INTO hft.stock_entry(command_id,account_id,bucket,qty_delta_micro,batch_no,serial_no,product_version_code,account_before_version,account_after_version)
  VALUES(cmd_id,source_id,CASE WHEN source_id IS NULL THEN 'EXTERNAL' ELSE 'AVAILABLE' END,-qty,NULLIF(lot,''),NULLIF(serial,''),selected_version,source.version,source.version+1),
  (cmd_id,dest_id,CASE WHEN dest_id IS NULL THEN 'EXTERNAL' ELSE 'AVAILABLE' END,qty,NULLIF(lot,''),NULLIF(serial,''),selected_version,dest.version,dest.version+1);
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
  audit_event:=jsonb_build_object('schema','HFT_PHASE1_STOCK_EVENT_V1','actor',sub,'homeEntity',e,'employeeId',emp,'personId',person,'sessionId',a->>'sessionId','payloadSha256',payload_digest,'result',result);
  audit_text:=audit_event::text;
  INSERT INTO hft.audit_outbox(command_id,canonical_event,canonical_text,canonical_sha256) VALUES(cmd_id,audit_event,audit_text,encode(sha256(convert_to(audit_text,'UTF8')),'hex')) RETURNING id INTO outbox_id;
  INSERT INTO hft.audit_delivery(outbox_id,state) VALUES(outbox_id,'PENDING');
  INSERT INTO hft.stock_command_outcome(command_id,result,committed_by) VALUES(cmd_id,result,sub);
  SELECT * INTO STRICT chosen FROM hft.stock_account WHERE id=COALESCE(source_id,dest_id);
  INSERT INTO hft.stock_command_seal(command_id,movement_sha256,audit_sha256,outcome_sha256,quantity_micro,available_account_id,available_after_micro,available_after_version,sealed_by,product_version_code)
  VALUES(cmd_id,movement_digest,encode(sha256(convert_to(audit_text,'UTF8')),'hex'),encode(sha256(convert_to(result::text,'UTF8')),'hex'),qty,chosen.id,chosen.qty_micro,chosen.version,sub,selected_version);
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

-- Existing NOLOGIN owner only; the runtime continues to have just one EXECUTE.
GRANT SELECT ON hft.supplier,hft.supplier_invoice,hft.supplier_invoice_line,hft.grn,hft.grn_line,hft.grn_partial_receipt,hft.invoice_line_receipt_reconstruction_v2 TO hft_r1_phase1_inventory_owner;

GRANT INSERT ON hft.supplier_invoice,hft.supplier_invoice_line,hft.grn,hft.grn_line,hft.grn_partial_receipt TO hft_r1_phase1_inventory_owner;

GRANT UPDATE(received_micro) ON hft.supplier_invoice_line TO hft_r1_phase1_inventory_owner;

GRANT UPDATE(status) ON hft.grn TO hft_r1_phase1_inventory_owner;

GRANT UPDATE(accepted_micro) ON hft.grn_line TO hft_r1_phase1_inventory_owner;

-- Needed only for the inherited parent validator's row SHARE lock.
-- Existing posted receipt immutability rejects all changes after commit.
GRANT UPDATE(id) ON hft.grn_partial_receipt TO hft_r1_phase1_inventory_owner;

GRANT EXECUTE ON FUNCTION hft.assert_grn_receipt_cumulative_v2(uuid) TO hft_r1_phase1_inventory_owner;

RESET ROLE;

SET LOCAL ROLE hft_r1_phase1_inventory_owner;

ALTER FUNCTION hft_phase1_inventory.assert_invoice_source_v1(uuid) OWNER TO hft_r1_phase1_inventory_owner;

ALTER FUNCTION hft_phase1_inventory.assert_receipt_source_v1(uuid,integer) OWNER TO hft_r1_phase1_inventory_owner;

ALTER FUNCTION hft_phase1_inventory.freeze_receiving_v1() OWNER TO hft_r1_phase1_inventory_owner;

REVOKE ALL ON FUNCTION hft_phase1_inventory.assert_invoice_source_v1(uuid),hft_phase1_inventory.assert_receipt_source_v1(uuid,integer),hft_phase1_inventory.freeze_receiving_v1() FROM PUBLIC;

REVOKE REFERENCES(request_id) ON hft_phase1_inventory.operation FROM hft_engineering;

REVOKE EXECUTE ON FUNCTION hft_phase1_inventory.freeze_receiving_v1() FROM hft_engineering;

REVOKE USAGE ON SCHEMA hft_phase1_inventory FROM hft_engineering;

RESET ROLE;

REVOKE hft_engineering,hft_r1_phase1_inventory_owner FROM hft_r1_retained_masters_np077_owner GRANTED BY CURRENT_USER;

DO $provider_postflight$ BEGIN
 IF current_user<>session_user OR EXISTS(SELECT 1 FROM pg_roles r WHERE r.rolname IN('hft_engineering','hft_r1_phase1_inventory_owner','hft_r1_phase1_inventory_np_login') AND (pg_has_role(session_user,r.oid,'SET') OR pg_has_role(session_user,r.oid,'USAGE')))
 OR has_schema_privilege('hft_engineering','hft_phase1_inventory','USAGE,CREATE') OR EXISTS(SELECT 1 FROM pg_proc f JOIN pg_namespace z ON z.oid=f.pronamespace WHERE z.nspname='hft_phase1_inventory' AND has_function_privilege('hft_engineering',f.oid,'EXECUTE'))
 OR EXISTS(SELECT 1 FROM pg_attribute a JOIN pg_class c ON c.oid=a.attrelid JOIN pg_namespace z ON z.oid=c.relnamespace WHERE z.nspname='hft_phase1_inventory' AND c.relname='operation' AND a.attname='request_id' AND has_column_privilege('hft_engineering',c.oid,a.attnum,'REFERENCES'))
 OR (SELECT count(*) FROM pg_roles WHERE rolname='hft_r1_phase1_inventory_np_login' AND NOT(rolinherit OR rolsuper OR rolcreaterole OR rolcreatedb OR rolreplication OR rolbypassrls))<>1
 OR EXISTS(SELECT 1 FROM pg_class c JOIN pg_namespace z ON z.oid=c.relnamespace WHERE left(z.nspname,3)<>'pg_' AND z.nspname<>'information_schema' AND ((c.relkind IN('r','p','v','m','f') AND (has_table_privilege('hft_r1_phase1_inventory_np_login',c.oid,'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER,MAINTAIN') OR has_any_column_privilege('hft_r1_phase1_inventory_np_login',c.oid,'SELECT,INSERT,UPDATE,REFERENCES'))) OR (c.relkind='S' AND has_sequence_privilege('hft_r1_phase1_inventory_np_login',c.oid,'SELECT,USAGE,UPDATE'))))
 OR (SELECT count(*) FROM (VALUES ('hft_phase1_inventory','dispatch_v1','jsonb, jsonb','47866ea7d5f0684a859e2f1922636f9726126cd1e0f77995307c6b03a4a30782','hft_r1_phase1_inventory_owner',true,true),
('hft_phase1_inventory','assert_seal_v1','uuid','f733ade4690f6917161396a1e21a703641faa09b44dfcc301d339cd951667112','hft_r1_phase1_inventory_owner',false,true),
('hft_phase1_inventory','assert_account_version_v1','','3a21dce5e1bb9eebe272531e8a046443f268f397b289814b549dbb715fd0966a','hft_r1_phase1_inventory_owner',false,true),
('hft_phase1_inventory','assert_leaf_v1','text, text, text','e7cf38d128d298a29b6365be65a57d8e6fc0608975322a9bc819e46058beb117','hft_r1_phase1_inventory_owner',false,true),
('hft_phase1_inventory','freeze_opening_source_v1','','04538e48d5cceacb10868bdb709b2b224eb31a026689713dd081387ddbbd7bc8','hft_r1_phase1_inventory_owner',false,true),
('hft_phase1_inventory','assert_invoice_source_v1','uuid','9ce5cdc0a4a987ecccf10b120dcf0998cef855d4c493fc21a448876bab8cd14f','hft_r1_phase1_inventory_owner',false,true),
('hft_phase1_inventory','assert_receipt_source_v1','uuid, integer','8c65bd33c06b378d58330eb93acfc82fd6ff1ac66d0d8a7d554e518caa1432a0','hft_r1_phase1_inventory_owner',false,true),
('hft_phase1_inventory','freeze_receiving_v1','','c41302c388b241f5846fcc13f1427daad04bf34ff8b904e8e310a66fa7cd3c40','hft_r1_phase1_inventory_owner',false,true),
('hft','assert_grn_receipt_cumulative_v2','uuid','1e5ecc69b2d037b5e99a0856303e363afcd7ed1e686b979c90eccc218cd48479','hft_engineering',false,false),
('hft_phase1_inventory','deny_operation_change_v1','','602caae644ce9ea2c6df15e66f9fef011dd0d4e8aaf02bdb51bed5455146d75b','hft_r1_phase1_inventory_owner',false,true),
('hft','enforce_stock_command_parent_v3','','c6f3595a022770cefc35592e5ae047040a5f5ca42d4178244cffabab8d439d58','hft_engineering',false,false),
('hft','verify_stock_entry_account_v2','','2b85532481260e5dce21acded350f723df86ce8f1c3166db5f2e4c942b6e92cb','hft_engineering',false,false),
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
('hft_employee_login','employee_login_context_v1','text, text, text, text, bigint, bigint','60f09abd2701c1dda282ff648a0fe8cd7cf0a58d241a6c02022238bcdebf5d29','hft_r1_employee_login_owner',true,true)) ex(ns,name,args,sha,own,definer,scoped) JOIN pg_namespace z ON z.nspname=ex.ns JOIN pg_proc f ON f.pronamespace=z.oid AND f.proname=ex.name AND oidvectortypes(f.proargtypes)=ex.args WHERE encode(sha256(convert_to(f.prosrc,'UTF8')),'hex')=ex.sha AND pg_get_userbyid(f.proowner)=ex.own AND f.prosecdef=ex.definer AND f.provolatile='v' AND (NOT ex.scoped OR f.proconfig=ARRAY['search_path=pg_catalog, pg_temp']) AND has_function_privilege('hft_r1_phase1_inventory_np_login',f.oid,'EXECUTE')=(ex.ns='hft_phase1_inventory' AND ex.name='dispatch_v1') AND NOT has_function_privilege('hft_r1_phase1_inventory_np_login',f.oid,'EXECUTE WITH GRANT OPTION') AND NOT EXISTS(SELECT 1 FROM aclexplode(coalesce(f.proacl,acldefault('f',f.proowner))) a WHERE a.grantee=0))<>31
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
('hft.supplier_invoice','posted_invoice_header_immutable_v1','deny_posted_invoice_header_rewrite_v1',27,false)) ex(relation,name,fn,typ,always) JOIN pg_namespace z ON z.nspname=split_part(ex.relation,'.',1) JOIN pg_class c ON c.relnamespace=z.oid AND c.relname=split_part(ex.relation,'.',2) JOIN pg_trigger t ON t.tgrelid=c.oid AND t.tgname=ex.name JOIN pg_proc f ON f.oid=t.tgfoid WHERE NOT t.tgisinternal AND f.proname=ex.fn AND t.tgtype=ex.typ AND t.tgqual IS NULL AND t.tgnargs=0 AND t.tgenabled=CASE WHEN ex.always THEN 'A' ELSE 'O' END AND (ex.typ NOT IN(5,17,21,29) OR (t.tgdeferrable AND t.tginitdeferred)))<>39
 THEN RAISE EXCEPTION 'HF134_NEON_PROVIDER_POSTFLIGHT_DENIED'; END IF; END $provider_postflight$;

COMMIT;
