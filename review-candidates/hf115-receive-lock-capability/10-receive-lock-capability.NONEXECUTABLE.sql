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
COMMIT;
