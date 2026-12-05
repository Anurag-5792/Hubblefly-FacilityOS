-- HF115 prospective lock-only capability for original RECEIVE binding/writer.
-- Never grant ordinary runtime UPDATE or posting entrypoint EXECUTE.
BEGIN;
DO $STOP_HF115_LOCKS$ BEGIN
 RAISE EXCEPTION 'HF115_LOCK_CAPABILITY_INSTALLATION_NOT_ADMITTED';
END $STOP_HF115_LOCKS$;
DO $preflight$ DECLARE rel record; owner_oid oid;
BEGIN
 SELECT oid INTO owner_oid FROM pg_roles WHERE rolname='hft_r1_posting_owner'
 AND NOT(rolcanlogin OR rolsuper OR rolbypassrls OR rolcreatedb OR rolcreaterole OR rolreplication);
 IF owner_oid IS NULL THEN RAISE EXCEPTION 'HF115_POSTING_OWNER_NOT_RESTRICTED'; END IF;
 FOR rel IN SELECT * FROM (VALUES ('hft.protected_stock_approval'::regclass,'approval_id'),('hft.protected_approval_decision'::regclass,'approval_id'),('hft.ops_a2_source_binding'::regclass,'request_id'),('hft.posting_policy_epoch'::regclass,'warehouse_id'),('hft.posting_action_policy'::regclass,'policy_revision'),('hft.item_version_catalog'::regclass,'version_code'),('hft.posting_parent_hold'::regclass,'hold_id'),('hft.stock_hold'::regclass,'legal_entity_id'),('hft.grn_partial_receipt'::regclass,'id'),('hft.supplier'::regclass,'supplier_id'),('hft.supplier_invoice'::regclass,'id'),('hft.stock_command'::regclass,'id'),('hft.location'::regclass,'location_id'),('hft.p0_location_kind'::regclass,'location_id'),('hft.warehouse'::regclass,'warehouse_id'),('hft.site'::regclass,'id'),('hft.legal_entity'::regclass,'id')) v(relation,column_name)
 LOOP
  IF EXISTS(SELECT 1 FROM pg_class c WHERE c.oid=rel.relation AND pg_has_role(owner_oid,c.relowner,'MEMBER'))
   OR NOT has_table_privilege(owner_oid,rel.relation,'SELECT')
   OR NOT EXISTS(SELECT 1 FROM pg_attribute a WHERE a.attrelid=rel.relation AND a.attname=rel.column_name AND a.attnum>0 AND NOT a.attisdropped)
  THEN RAISE EXCEPTION 'HF115_LOCK_RELATION_OR_ACL_INVALID:%',rel.relation; END IF;
  IF has_any_column_privilege(owner_oid,rel.relation,'UPDATE') THEN RAISE EXCEPTION 'HF115_LOCK_UPDATE_ALREADY_PRESENT:%',rel.relation; END IF;
 END LOOP;
END $preflight$;
CREATE FUNCTION hft.hf115_receive_lock_column_guard_v1() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog,pg_temp AS $guard$
BEGIN
 IF TG_OP<>'UPDATE' OR TG_LEVEL<>'STATEMENT' OR TG_WHEN<>'BEFORE'
 OR TG_RELID NOT IN('hft.protected_stock_approval'::regclass,'hft.protected_approval_decision'::regclass,'hft.ops_a2_source_binding'::regclass,'hft.posting_policy_epoch'::regclass,'hft.posting_action_policy'::regclass,'hft.item_version_catalog'::regclass,'hft.posting_parent_hold'::regclass,'hft.stock_hold'::regclass,'hft.grn_partial_receipt'::regclass,'hft.supplier'::regclass,'hft.supplier_invoice'::regclass,'hft.stock_command'::regclass,'hft.location'::regclass,'hft.p0_location_kind'::regclass)
 THEN RAISE EXCEPTION 'HF115_LOCK_TRIGGER_CONTEXT_DENIED'; END IF;
 IF current_user='hft_r1_posting_owner'
 THEN RAISE EXCEPTION 'HF115_LOCK_COLUMN_MUTATION_DENIED' USING ERRCODE='42501'; END IF;
 RETURN NULL;
END $guard$;
REVOKE ALL ON FUNCTION hft.hf115_receive_lock_column_guard_v1() FROM PUBLIC,hft_r1_app_runtime,hft_r1_posting_owner;
CREATE TRIGGER hf115_receive_lock_column_guard BEFORE UPDATE OF approval_id ON hft.protected_stock_approval
 FOR EACH STATEMENT EXECUTE FUNCTION hft.hf115_receive_lock_column_guard_v1();
ALTER TABLE hft.protected_stock_approval ENABLE ALWAYS TRIGGER hf115_receive_lock_column_guard;
GRANT UPDATE(approval_id) ON hft.protected_stock_approval TO hft_r1_posting_owner;
CREATE TRIGGER hf115_receive_lock_column_guard BEFORE UPDATE OF approval_id ON hft.protected_approval_decision
 FOR EACH STATEMENT EXECUTE FUNCTION hft.hf115_receive_lock_column_guard_v1();
ALTER TABLE hft.protected_approval_decision ENABLE ALWAYS TRIGGER hf115_receive_lock_column_guard;
GRANT UPDATE(approval_id) ON hft.protected_approval_decision TO hft_r1_posting_owner;
CREATE TRIGGER hf115_receive_lock_column_guard BEFORE UPDATE OF request_id ON hft.ops_a2_source_binding
 FOR EACH STATEMENT EXECUTE FUNCTION hft.hf115_receive_lock_column_guard_v1();
ALTER TABLE hft.ops_a2_source_binding ENABLE ALWAYS TRIGGER hf115_receive_lock_column_guard;
GRANT UPDATE(request_id) ON hft.ops_a2_source_binding TO hft_r1_posting_owner;
CREATE TRIGGER hf115_receive_lock_column_guard BEFORE UPDATE OF warehouse_id ON hft.posting_policy_epoch
 FOR EACH STATEMENT EXECUTE FUNCTION hft.hf115_receive_lock_column_guard_v1();
ALTER TABLE hft.posting_policy_epoch ENABLE ALWAYS TRIGGER hf115_receive_lock_column_guard;
GRANT UPDATE(warehouse_id) ON hft.posting_policy_epoch TO hft_r1_posting_owner;
CREATE TRIGGER hf115_receive_lock_column_guard BEFORE UPDATE OF policy_revision ON hft.posting_action_policy
 FOR EACH STATEMENT EXECUTE FUNCTION hft.hf115_receive_lock_column_guard_v1();
ALTER TABLE hft.posting_action_policy ENABLE ALWAYS TRIGGER hf115_receive_lock_column_guard;
GRANT UPDATE(policy_revision) ON hft.posting_action_policy TO hft_r1_posting_owner;
CREATE TRIGGER hf115_receive_lock_column_guard BEFORE UPDATE OF version_code ON hft.item_version_catalog
 FOR EACH STATEMENT EXECUTE FUNCTION hft.hf115_receive_lock_column_guard_v1();
ALTER TABLE hft.item_version_catalog ENABLE ALWAYS TRIGGER hf115_receive_lock_column_guard;
GRANT UPDATE(version_code) ON hft.item_version_catalog TO hft_r1_posting_owner;
CREATE TRIGGER hf115_receive_lock_column_guard BEFORE UPDATE OF hold_id ON hft.posting_parent_hold
 FOR EACH STATEMENT EXECUTE FUNCTION hft.hf115_receive_lock_column_guard_v1();
ALTER TABLE hft.posting_parent_hold ENABLE ALWAYS TRIGGER hf115_receive_lock_column_guard;
GRANT UPDATE(hold_id) ON hft.posting_parent_hold TO hft_r1_posting_owner;
CREATE TRIGGER hf115_receive_lock_column_guard BEFORE UPDATE OF legal_entity_id ON hft.stock_hold
 FOR EACH STATEMENT EXECUTE FUNCTION hft.hf115_receive_lock_column_guard_v1();
ALTER TABLE hft.stock_hold ENABLE ALWAYS TRIGGER hf115_receive_lock_column_guard;
GRANT UPDATE(legal_entity_id) ON hft.stock_hold TO hft_r1_posting_owner;
CREATE TRIGGER hf115_receive_lock_column_guard BEFORE UPDATE OF id ON hft.grn_partial_receipt
 FOR EACH STATEMENT EXECUTE FUNCTION hft.hf115_receive_lock_column_guard_v1();
ALTER TABLE hft.grn_partial_receipt ENABLE ALWAYS TRIGGER hf115_receive_lock_column_guard;
GRANT UPDATE(id) ON hft.grn_partial_receipt TO hft_r1_posting_owner;
CREATE TRIGGER hf115_receive_lock_column_guard BEFORE UPDATE OF supplier_id ON hft.supplier
 FOR EACH STATEMENT EXECUTE FUNCTION hft.hf115_receive_lock_column_guard_v1();
ALTER TABLE hft.supplier ENABLE ALWAYS TRIGGER hf115_receive_lock_column_guard;
GRANT UPDATE(supplier_id) ON hft.supplier TO hft_r1_posting_owner;
CREATE TRIGGER hf115_receive_lock_column_guard BEFORE UPDATE OF id ON hft.supplier_invoice
 FOR EACH STATEMENT EXECUTE FUNCTION hft.hf115_receive_lock_column_guard_v1();
ALTER TABLE hft.supplier_invoice ENABLE ALWAYS TRIGGER hf115_receive_lock_column_guard;
GRANT UPDATE(id) ON hft.supplier_invoice TO hft_r1_posting_owner;
CREATE TRIGGER hf115_receive_lock_column_guard BEFORE UPDATE OF id ON hft.stock_command
 FOR EACH STATEMENT EXECUTE FUNCTION hft.hf115_receive_lock_column_guard_v1();
ALTER TABLE hft.stock_command ENABLE ALWAYS TRIGGER hf115_receive_lock_column_guard;
GRANT UPDATE(id) ON hft.stock_command TO hft_r1_posting_owner;
CREATE TRIGGER hf115_receive_lock_column_guard BEFORE UPDATE OF location_id ON hft.location
 FOR EACH STATEMENT EXECUTE FUNCTION hft.hf115_receive_lock_column_guard_v1();
ALTER TABLE hft.location ENABLE ALWAYS TRIGGER hf115_receive_lock_column_guard;
GRANT UPDATE(location_id) ON hft.location TO hft_r1_posting_owner;
CREATE TRIGGER hf115_receive_lock_column_guard BEFORE UPDATE OF location_id ON hft.p0_location_kind
 FOR EACH STATEMENT EXECUTE FUNCTION hft.hf115_receive_lock_column_guard_v1();
ALTER TABLE hft.p0_location_kind ENABLE ALWAYS TRIGGER hf115_receive_lock_column_guard;
GRANT UPDATE(location_id) ON hft.p0_location_kind TO hft_r1_posting_owner;
-- Reuse the accepted HF109 guard for existing identity-column triggers.
DO $existing_guard$ BEGIN
 IF (SELECT count(*) FROM pg_trigger t JOIN pg_proc p ON p.oid=t.tgfoid
 WHERE (t.tgrelid,t.tgattr::text) IN (('hft.warehouse'::regclass,(SELECT attnum::text FROM pg_attribute WHERE attrelid='hft.warehouse'::regclass AND attname='warehouse_id')),('hft.site'::regclass,(SELECT attnum::text FROM pg_attribute WHERE attrelid='hft.site'::regclass AND attname='id')),('hft.legal_entity'::regclass,(SELECT attnum::text FROM pg_attribute WHERE attrelid='hft.legal_entity'::regclass AND attname='id')))
 AND t.tgname='hf109_lock_column_guard' AND t.tgenabled='A' AND t.tgtype=18
 AND p.oid='hft.hf109_lock_column_guard_v1()'::regprocedure AND NOT p.prosecdef AND pg_get_userbyid(p.proowner)='hft_engineering')<>3
 THEN RAISE EXCEPTION 'HF115_HF109_GUARD_REQUIRED'; END IF;
END $existing_guard$;
GRANT UPDATE(warehouse_id) ON hft.warehouse TO hft_r1_posting_owner;
GRANT UPDATE(id) ON hft.site TO hft_r1_posting_owner;
GRANT UPDATE(id) ON hft.legal_entity TO hft_r1_posting_owner;
-- The protected writer invokes this exact existing cumulative receipt validator.
GRANT EXECUTE ON FUNCTION hft.assert_grn_receipt_cumulative_v2(uuid) TO hft_r1_posting_owner;
DO $helper_acl$ BEGIN
 IF has_function_privilege('hft_r1_app_runtime','hft.assert_grn_receipt_cumulative_v2(uuid)','EXECUTE')
 OR NOT has_function_privilege('hft_r1_posting_owner','hft.assert_grn_receipt_cumulative_v2(uuid)','EXECUTE')
 THEN RAISE EXCEPTION 'HF115_RECEIVE_VALIDATOR_ACL_INVALID'; END IF;
END $helper_acl$;
-- Only the existing formatter used by the immutable fact builder.
GRANT EXECUTE ON FUNCTION hft.format_signed_micro_v2(bigint) TO hft_r1_posting_owner;
DO $formatter_acl$ BEGIN
 IF has_function_privilege('hft_r1_app_runtime','hft.format_signed_micro_v2(bigint)','EXECUTE')
 OR NOT has_function_privilege('hft_r1_posting_owner','hft.format_signed_micro_v2(bigint)','EXECUTE')
 THEN RAISE EXCEPTION 'HF115_RECEIVE_FORMATTER_ACL_INVALID'; END IF;
END $formatter_acl$;
-- Commit-time source-counter reconstruction requires this existing read-only view.
GRANT SELECT ON hft.invoice_line_receipt_reconstruction_v2 TO hft_r1_posting_owner;
DO $reconstruction_acl$ BEGIN
 IF has_table_privilege('hft_r1_app_runtime','hft.invoice_line_receipt_reconstruction_v2','SELECT')
 OR NOT has_table_privilege('hft_r1_posting_owner','hft.invoice_line_receipt_reconstruction_v2','SELECT')
 THEN RAISE EXCEPTION 'HF115_RECONSTRUCTION_VIEW_ACL_INVALID'; END IF;
END $reconstruction_acl$;
-- Writer reached actual ledger fact reconstruction in PG18.7; the original
-- untyped empty array fails at runtime. Preserve every fact field and digest.
DO $fact_type_fix$ DECLARE fn text; BEGIN
 IF (SELECT prosrc FROM pg_proc WHERE oid='hft.ops_a2_fact_v2(uuid,jsonb)'::regprocedure)
 IS DISTINCT FROM $old_fact$
DECLARE
 c hft.stock_command%ROWTYPE;
 envelope hft.ops_a2_command_envelope%ROWTYPE;
 p jsonb;entry record;
 fields text[];delta_fields text[];
 movements jsonb:='[]'::jsonb; ids jsonb:='[]'::jsonb;
 acc jsonb;acc_key text; leg jsonb; leg_fields text[];
 debit text;source_quantity text;command_fact jsonb;
 movement_sha text;audit_text text;audit_sha text;
 one text;
BEGIN
 SELECT * INTO c FROM hft.stock_command WHERE id=p_command_uuid;
 IF p_payload IS NULL THEN
  SELECT * INTO envelope FROM hft.ops_a2_command_envelope
   WHERE command_uuid=p_command_uuid;
  IF envelope.command_uuid IS NULL THEN
   RAISE EXCEPTION 'OPS_A2_FACT_ENVELOPE_MISSING'; END IF;
  p:=envelope.exact_payload;
 ELSE
  p:=p_payload;
 END IF;
 IF c.id IS NULL THEN
  RAISE EXCEPTION 'OPS_A2_FACT_COMMAND_MISSING'; END IF;
 PERFORM hft.ops_a_payload_fields_v2(p);
 fields:=ARRAY['HFT-R1-OPS-A-VERSION-LEDGER-EVIDENCE-V1',c.command_id];
 delta_fields:=ARRAY[];
 FOR entry IN
  SELECT e.id,e.bucket,e.qty_delta_micro,e.account_id,e.employee_id,
   e.batch_no,e.serial_no,e.account_before_version,e.account_after_version,
   a.legal_entity_id,a.site_id,a.warehouse_id,a.item_code,
   a.product_version_code,a.location_key,a.condition,a.account_kind,
   a.custodian_employee_id
  FROM hft.stock_entry AS e
  LEFT JOIN hft.stock_account AS a ON a.id=e.account_id
  WHERE e.command_id=p_command_uuid ORDER BY e.id
 LOOP
  IF entry.account_id IS NULL THEN
   IF entry.bucket<>'EXTERNAL' OR entry.account_before_version IS NOT NULL
   OR entry.account_after_version IS NOT NULL
   THEN RAISE EXCEPTION 'OPS_A2_UNOWNED_ENTRY_IDENTITY_INVALID'; END IF;
   acc:=NULL;acc_key:='';
  ELSE
   IF entry.legal_entity_id IS NULL OR
     entry.product_version_code<>c.product_version_code OR
     entry.legal_entity_id<>c.legal_entity_id OR
     entry.site_id<>c.site_id OR
     entry.warehouse_id<>c.warehouse_id OR
     entry.item_code<>c.item_code OR
     entry.account_kind<>entry.bucket
   THEN RAISE EXCEPTION 'OPS_A2_FACT_ACCOUNT_SCOPE_INVALID'; END IF;
   acc:=pg_catalog.jsonb_build_object(
     'legalEntityId',entry.legal_entity_id,'siteId',entry.site_id,
     'warehouseId',entry.warehouse_id,'itemCode',entry.item_code,
     'productVersion',entry.product_version_code,
     'controlType',p->>'controlType','serialNo',COALESCE(entry.serial_no,''),
     'batchNo',COALESCE(entry.batch_no,''),
     'leafLocationId',entry.location_key,'kind',entry.account_kind,
     'condition',entry.condition,'custodianEmployeeId',entry.custodian_employee_id);
   acc_key:=pg_catalog.encode(hft_crypto.digest(hft.p2_length_prefixed_v1(
     ARRAY['HFT-R1-OPS-A-VERSION-LEDGER-EVIDENCE-V1',
       entry.legal_entity_id,entry.site_id,entry.warehouse_id,
       entry.item_code,entry.product_version_code,p->>'controlType',
       COALESCE(entry.serial_no,''),
       COALESCE(entry.batch_no,''),
       entry.location_key,entry.account_kind,entry.condition,
       entry.custodian_employee_id]),'sha256'),'hex');
  END IF;
  debit:=hft.format_signed_micro_v2(entry.qty_delta_micro);
  leg:=pg_catalog.jsonb_build_object(
   'entryId','ENTRY-'||entry.id::text,'commandId',c.command_id,
   'accountId',entry.account_id,'account',acc,'bucket',entry.bucket,
   'signedQuantity',debit,
   'accountBeforeVersion',entry.account_before_version,
   'accountAfterVersion',entry.account_after_version);
  movements:=movements||pg_catalog.jsonb_build_array(leg);
  ids:=ids||pg_catalog.jsonb_build_array('ENTRY-'||entry.id::text);
  leg_fields:=ARRAY['ENTRY-'||entry.id::text,c.command_id,entry.bucket,
    COALESCE(entry.account_id::text,''),acc_key,
    COALESCE(entry.account_before_version::text,''),
    COALESCE(entry.account_after_version::text,''),debit];
  delta_fields:=delta_fields||leg_fields;
 END LOOP;
 IF pg_catalog.jsonb_array_length(movements)<>2
 THEN RAISE EXCEPTION 'OPS_A2_FACT_TWO_IMMUTABLE_LEGS_REQUIRED'; END IF;
 movement_sha:=pg_catalog.encode(hft_crypto.digest(
  hft.p2_length_prefixed_v1(fields||delta_fields),'sha256'),'hex');
 source_quantity:=hft.format_signed_micro_v2(c.quantity_micro);
 command_fact:=pg_catalog.jsonb_build_object(
  'commandId',c.command_id,'idempotencyKey',c.idempotency_key,
  'kind',c.kind,'legalEntityId',c.legal_entity_id,
  'siteId',c.site_id,'warehouseId',c.warehouse_id,
  'itemCode',c.item_code,'productVersion',c.product_version_code,
  'controlType',p->>'controlType','serialNo',p->>'serialNo',
  'batchNo',p->>'batchNo','requestQuantity',source_quantity,
  'sourceLeafId',p->>'sourceLeafId',
  'destinationLeafId',p->>'destinationLeafId',
  'expectedSourceAccountVersion',
   CASE WHEN p->>'sourceAccountBeforeVersion'='' THEN NULL
    ELSE (p->>'sourceAccountBeforeVersion')::bigint END,
  'expectedDestinationAccountVersion',(p->>'destinationAccountBeforeVersion')::bigint,
  'employeeId',p->>'employeeId',
  'originalIssueId',p->>'originalIssueId',
  'sourceDocumentId',p->>'sourceDocumentId',
  'sourceActionKey',p->>'sourceActionKey',
  'fragmentId',p->>'fragmentId',
  'sourceRevision',(p->>'sourceRevision')::bigint,
  'approvalId',p->>'approvalId',
  'approvalRevision',(p->>'approvalRevision')::bigint,
  'policyGeneration',(p->>'policyGeneration')::bigint,
  'approvedBy',p->>'approvedBy','actorSubject',p->>'actorSubject',
  'inspectedCondition',p->>'inspectedCondition',
  'inspectionEvidenceId',p->>'inspectionEvidenceId');
 -- JavaScript canonical factFields in the separate OPS-A evidence verifier.
 fields:=ARRAY[
  'HFT-R1-OPS-A-VERSION-LEDGER-EVIDENCE-V1',c.command_id,c.idempotency_key,
  c.kind,c.legal_entity_id,c.site_id,c.warehouse_id,c.item_code,
  c.product_version_code,p->>'controlType',p->>'serialNo',p->>'batchNo',
  p->>'sourceDocumentId',p->>'sourceActionKey',p->>'fragmentId',source_quantity,
  p->>'sourceLeafId',p->>'destinationLeafId',
  p->>'sourceAccountBeforeVersion',p->>'destinationAccountBeforeVersion',
  p->>'employeeId',p->>'originalIssueId',
  p->>'sourceRevision',p->>'approvalId',p->>'approvalRevision',
  p->>'policyGeneration',p->>'approvedBy',p->>'actorSubject',
  p->>'inspectedCondition',p->>'inspectionEvidenceId'];
 fields:=ARRAY['OPS_A_AUDIT_V1']||fields||delta_fields;
 SELECT pg_catalog.string_agg(pg_catalog.to_jsonb(f)::text,'|' ORDER BY ord)
 INTO audit_text FROM pg_catalog.unnest(fields) WITH ORDINALITY AS x(f,ord);
 audit_sha:=pg_catalog.encode(hft_crypto.digest(
  pg_catalog.convert_to(audit_text,'UTF8'),'sha256'),'hex');
 RETURN pg_catalog.jsonb_build_object(
  'schema','HFT-R1-OPS-A-VERSION-LEDGER-EVIDENCE-V1',
  'command',command_fact,'ledgerEntryIds',ids,'movements',movements,
  'movementSha256',movement_sha,'auditCanonicalText',audit_text,
  'auditSha256',audit_sha);
END $old_fact$
 THEN RAISE EXCEPTION 'HF115_FACT_ORIGINAL_PIN_MISMATCH'; END IF;
 fn:=pg_get_functiondef('hft.ops_a2_fact_v2(uuid,jsonb)'::regprocedure);
 EXECUTE replace(fn,'delta_fields:=ARRAY[];','delta_fields:=ARRAY[]::text[];');
 IF (SELECT prosrc FROM pg_proc WHERE oid='hft.ops_a2_fact_v2(uuid,jsonb)'::regprocedure)
 IS DISTINCT FROM $fixed_fact$
DECLARE
 c hft.stock_command%ROWTYPE;
 envelope hft.ops_a2_command_envelope%ROWTYPE;
 p jsonb;entry record;
 fields text[];delta_fields text[];
 movements jsonb:='[]'::jsonb; ids jsonb:='[]'::jsonb;
 acc jsonb;acc_key text; leg jsonb; leg_fields text[];
 debit text;source_quantity text;command_fact jsonb;
 movement_sha text;audit_text text;audit_sha text;
 one text;
BEGIN
 SELECT * INTO c FROM hft.stock_command WHERE id=p_command_uuid;
 IF p_payload IS NULL THEN
  SELECT * INTO envelope FROM hft.ops_a2_command_envelope
   WHERE command_uuid=p_command_uuid;
  IF envelope.command_uuid IS NULL THEN
   RAISE EXCEPTION 'OPS_A2_FACT_ENVELOPE_MISSING'; END IF;
  p:=envelope.exact_payload;
 ELSE
  p:=p_payload;
 END IF;
 IF c.id IS NULL THEN
  RAISE EXCEPTION 'OPS_A2_FACT_COMMAND_MISSING'; END IF;
 PERFORM hft.ops_a_payload_fields_v2(p);
 fields:=ARRAY['HFT-R1-OPS-A-VERSION-LEDGER-EVIDENCE-V1',c.command_id];
 delta_fields:=ARRAY[]::text[];
 FOR entry IN
  SELECT e.id,e.bucket,e.qty_delta_micro,e.account_id,e.employee_id,
   e.batch_no,e.serial_no,e.account_before_version,e.account_after_version,
   a.legal_entity_id,a.site_id,a.warehouse_id,a.item_code,
   a.product_version_code,a.location_key,a.condition,a.account_kind,
   a.custodian_employee_id
  FROM hft.stock_entry AS e
  LEFT JOIN hft.stock_account AS a ON a.id=e.account_id
  WHERE e.command_id=p_command_uuid ORDER BY e.id
 LOOP
  IF entry.account_id IS NULL THEN
   IF entry.bucket<>'EXTERNAL' OR entry.account_before_version IS NOT NULL
   OR entry.account_after_version IS NOT NULL
   THEN RAISE EXCEPTION 'OPS_A2_UNOWNED_ENTRY_IDENTITY_INVALID'; END IF;
   acc:=NULL;acc_key:='';
  ELSE
   IF entry.legal_entity_id IS NULL OR
     entry.product_version_code<>c.product_version_code OR
     entry.legal_entity_id<>c.legal_entity_id OR
     entry.site_id<>c.site_id OR
     entry.warehouse_id<>c.warehouse_id OR
     entry.item_code<>c.item_code OR
     entry.account_kind<>entry.bucket
   THEN RAISE EXCEPTION 'OPS_A2_FACT_ACCOUNT_SCOPE_INVALID'; END IF;
   acc:=pg_catalog.jsonb_build_object(
     'legalEntityId',entry.legal_entity_id,'siteId',entry.site_id,
     'warehouseId',entry.warehouse_id,'itemCode',entry.item_code,
     'productVersion',entry.product_version_code,
     'controlType',p->>'controlType','serialNo',COALESCE(entry.serial_no,''),
     'batchNo',COALESCE(entry.batch_no,''),
     'leafLocationId',entry.location_key,'kind',entry.account_kind,
     'condition',entry.condition,'custodianEmployeeId',entry.custodian_employee_id);
   acc_key:=pg_catalog.encode(hft_crypto.digest(hft.p2_length_prefixed_v1(
     ARRAY['HFT-R1-OPS-A-VERSION-LEDGER-EVIDENCE-V1',
       entry.legal_entity_id,entry.site_id,entry.warehouse_id,
       entry.item_code,entry.product_version_code,p->>'controlType',
       COALESCE(entry.serial_no,''),
       COALESCE(entry.batch_no,''),
       entry.location_key,entry.account_kind,entry.condition,
       entry.custodian_employee_id]),'sha256'),'hex');
  END IF;
  debit:=hft.format_signed_micro_v2(entry.qty_delta_micro);
  leg:=pg_catalog.jsonb_build_object(
   'entryId','ENTRY-'||entry.id::text,'commandId',c.command_id,
   'accountId',entry.account_id,'account',acc,'bucket',entry.bucket,
   'signedQuantity',debit,
   'accountBeforeVersion',entry.account_before_version,
   'accountAfterVersion',entry.account_after_version);
  movements:=movements||pg_catalog.jsonb_build_array(leg);
  ids:=ids||pg_catalog.jsonb_build_array('ENTRY-'||entry.id::text);
  leg_fields:=ARRAY['ENTRY-'||entry.id::text,c.command_id,entry.bucket,
    COALESCE(entry.account_id::text,''),acc_key,
    COALESCE(entry.account_before_version::text,''),
    COALESCE(entry.account_after_version::text,''),debit];
  delta_fields:=delta_fields||leg_fields;
 END LOOP;
 IF pg_catalog.jsonb_array_length(movements)<>2
 THEN RAISE EXCEPTION 'OPS_A2_FACT_TWO_IMMUTABLE_LEGS_REQUIRED'; END IF;
 movement_sha:=pg_catalog.encode(hft_crypto.digest(
  hft.p2_length_prefixed_v1(fields||delta_fields),'sha256'),'hex');
 source_quantity:=hft.format_signed_micro_v2(c.quantity_micro);
 command_fact:=pg_catalog.jsonb_build_object(
  'commandId',c.command_id,'idempotencyKey',c.idempotency_key,
  'kind',c.kind,'legalEntityId',c.legal_entity_id,
  'siteId',c.site_id,'warehouseId',c.warehouse_id,
  'itemCode',c.item_code,'productVersion',c.product_version_code,
  'controlType',p->>'controlType','serialNo',p->>'serialNo',
  'batchNo',p->>'batchNo','requestQuantity',source_quantity,
  'sourceLeafId',p->>'sourceLeafId',
  'destinationLeafId',p->>'destinationLeafId',
  'expectedSourceAccountVersion',
   CASE WHEN p->>'sourceAccountBeforeVersion'='' THEN NULL
    ELSE (p->>'sourceAccountBeforeVersion')::bigint END,
  'expectedDestinationAccountVersion',(p->>'destinationAccountBeforeVersion')::bigint,
  'employeeId',p->>'employeeId',
  'originalIssueId',p->>'originalIssueId',
  'sourceDocumentId',p->>'sourceDocumentId',
  'sourceActionKey',p->>'sourceActionKey',
  'fragmentId',p->>'fragmentId',
  'sourceRevision',(p->>'sourceRevision')::bigint,
  'approvalId',p->>'approvalId',
  'approvalRevision',(p->>'approvalRevision')::bigint,
  'policyGeneration',(p->>'policyGeneration')::bigint,
  'approvedBy',p->>'approvedBy','actorSubject',p->>'actorSubject',
  'inspectedCondition',p->>'inspectedCondition',
  'inspectionEvidenceId',p->>'inspectionEvidenceId');
 -- JavaScript canonical factFields in the separate OPS-A evidence verifier.
 fields:=ARRAY[
  'HFT-R1-OPS-A-VERSION-LEDGER-EVIDENCE-V1',c.command_id,c.idempotency_key,
  c.kind,c.legal_entity_id,c.site_id,c.warehouse_id,c.item_code,
  c.product_version_code,p->>'controlType',p->>'serialNo',p->>'batchNo',
  p->>'sourceDocumentId',p->>'sourceActionKey',p->>'fragmentId',source_quantity,
  p->>'sourceLeafId',p->>'destinationLeafId',
  p->>'sourceAccountBeforeVersion',p->>'destinationAccountBeforeVersion',
  p->>'employeeId',p->>'originalIssueId',
  p->>'sourceRevision',p->>'approvalId',p->>'approvalRevision',
  p->>'policyGeneration',p->>'approvedBy',p->>'actorSubject',
  p->>'inspectedCondition',p->>'inspectionEvidenceId'];
 fields:=ARRAY['OPS_A_AUDIT_V1']||fields||delta_fields;
 SELECT pg_catalog.string_agg(pg_catalog.to_jsonb(f)::text,'|' ORDER BY ord)
 INTO audit_text FROM pg_catalog.unnest(fields) WITH ORDINALITY AS x(f,ord);
 audit_sha:=pg_catalog.encode(hft_crypto.digest(
  pg_catalog.convert_to(audit_text,'UTF8'),'sha256'),'hex');
 RETURN pg_catalog.jsonb_build_object(
  'schema','HFT-R1-OPS-A-VERSION-LEDGER-EVIDENCE-V1',
  'command',command_fact,'ledgerEntryIds',ids,'movements',movements,
  'movementSha256',movement_sha,'auditCanonicalText',audit_text,
  'auditSha256',audit_sha);
END $fixed_fact$
 THEN RAISE EXCEPTION 'HF115_FACT_CORRECTED_PIN_MISMATCH'; END IF;
END $fact_type_fix$;
COMMIT;
