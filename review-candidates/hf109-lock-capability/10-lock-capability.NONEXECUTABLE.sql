-- HF109 prospective row-lock-only column capability. STOP; no retained authority.
-- FOR SHARE requires SELECT and at least one UPDATE column. These capabilities
-- are not inherently read-only. Exact lock columns are guarded against mutation
-- by each NOLOGIN posting/P3 owner and cannot be inherited by ordinary runtime.
BEGIN;
DO $STOP_HF109_LOCKS$ BEGIN
 RAISE EXCEPTION 'HF109_LOCK_CAPABILITY_INSTALLATION_NOT_ADMITTED';
END $STOP_HF109_LOCKS$;
DO $lock_preflight$ DECLARE target record; role_name text; owner_oid oid;
BEGIN
 FOREACH role_name IN ARRAY ARRAY['hft_r1_posting_owner','hft_r1_p3_master_owner'] LOOP
  SELECT oid INTO owner_oid FROM pg_catalog.pg_roles WHERE rolname=role_name
   AND NOT(rolcanlogin OR rolsuper OR rolbypassrls OR rolcreatedb OR rolcreaterole OR rolreplication);
  IF owner_oid IS NULL THEN RAISE EXCEPTION 'HF109_LOCK_ROLE_NOT_RESTRICTED'; END IF;
  FOR target IN SELECT relid::regclass AS relation FROM unnest(ARRAY['hft_secret.p0_stores_proof_key'::regclass,'hft.posting_session'::regclass,'hft.item'::regclass,'hft.actor_warehouse_grant'::regclass,'hft.p3_master_change_request'::regclass,'hft.p3_master_action_policy'::regclass,'hft.warehouse'::regclass,'hft.site'::regclass,'hft.legal_entity'::regclass,'hft_secret.p3_master_decision_key'::regclass]) relid LOOP
   IF EXISTS(SELECT 1 FROM pg_catalog.pg_class c WHERE c.oid=target.relation
       AND pg_catalog.pg_has_role(owner_oid,c.relowner,'MEMBER'))
   THEN RAISE EXCEPTION 'HF109_LOCK_ROLE_CAN_ALTER_RELATION'; END IF;
  END LOOP;
 END LOOP;
END $lock_preflight$;
CREATE FUNCTION hft.hf109_lock_column_guard_v1() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog,pg_temp AS $lock_guard$
BEGIN
 IF TG_OP<>'UPDATE' OR TG_LEVEL<>'STATEMENT' OR TG_WHEN<>'BEFORE'
 OR TG_RELID NOT IN('hft_secret.p0_stores_proof_key'::regclass,'hft.posting_session'::regclass,'hft.item'::regclass,'hft.actor_warehouse_grant'::regclass,'hft.p3_master_change_request'::regclass,'hft.p3_master_action_policy'::regclass,'hft.warehouse'::regclass,'hft.site'::regclass,'hft.legal_entity'::regclass,'hft_secret.p3_master_decision_key'::regclass)
 THEN RAISE EXCEPTION 'HF109_LOCK_TRIGGER_CONTEXT_DENIED'; END IF;
 IF current_user IN('hft_r1_posting_owner','hft_r1_p3_master_owner')
 THEN RAISE EXCEPTION 'HF109_LOCK_COLUMN_MUTATION_DENIED' USING ERRCODE='42501'; END IF;
 RETURN NULL;
END $lock_guard$;
REVOKE ALL ON FUNCTION hft.hf109_lock_column_guard_v1() FROM PUBLIC,hft_r1_app_runtime,hft_r1_p3_master_runtime,hft_r1_posting_owner,hft_r1_p3_master_owner;
CREATE TRIGGER hf109_lock_column_guard BEFORE UPDATE OF key_version ON hft_secret.p0_stores_proof_key
 FOR EACH STATEMENT EXECUTE FUNCTION hft.hf109_lock_column_guard_v1();
ALTER TABLE hft_secret.p0_stores_proof_key ENABLE ALWAYS TRIGGER hf109_lock_column_guard;
GRANT UPDATE(key_version) ON hft_secret.p0_stores_proof_key TO hft_r1_posting_owner;
CREATE TRIGGER hf109_lock_column_guard BEFORE UPDATE OF session_id ON hft.posting_session
 FOR EACH STATEMENT EXECUTE FUNCTION hft.hf109_lock_column_guard_v1();
ALTER TABLE hft.posting_session ENABLE ALWAYS TRIGGER hf109_lock_column_guard;
GRANT UPDATE(session_id) ON hft.posting_session TO hft_r1_posting_owner,hft_r1_p3_master_owner;
CREATE TRIGGER hf109_lock_column_guard BEFORE UPDATE OF item_code ON hft.item
 FOR EACH STATEMENT EXECUTE FUNCTION hft.hf109_lock_column_guard_v1();
ALTER TABLE hft.item ENABLE ALWAYS TRIGGER hf109_lock_column_guard;
GRANT UPDATE(item_code) ON hft.item TO hft_r1_posting_owner;
CREATE TRIGGER hf109_lock_column_guard BEFORE UPDATE OF actor_subject ON hft.actor_warehouse_grant
 FOR EACH STATEMENT EXECUTE FUNCTION hft.hf109_lock_column_guard_v1();
ALTER TABLE hft.actor_warehouse_grant ENABLE ALWAYS TRIGGER hf109_lock_column_guard;
GRANT UPDATE(actor_subject) ON hft.actor_warehouse_grant TO hft_r1_posting_owner;
CREATE TRIGGER hf109_lock_column_guard BEFORE UPDATE OF request_id ON hft.p3_master_change_request
 FOR EACH STATEMENT EXECUTE FUNCTION hft.hf109_lock_column_guard_v1();
ALTER TABLE hft.p3_master_change_request ENABLE ALWAYS TRIGGER hf109_lock_column_guard;
GRANT UPDATE(request_id) ON hft.p3_master_change_request TO hft_r1_p3_master_owner;
CREATE TRIGGER hf109_lock_column_guard BEFORE UPDATE OF policy_revision ON hft.p3_master_action_policy
 FOR EACH STATEMENT EXECUTE FUNCTION hft.hf109_lock_column_guard_v1();
ALTER TABLE hft.p3_master_action_policy ENABLE ALWAYS TRIGGER hf109_lock_column_guard;
GRANT UPDATE(policy_revision) ON hft.p3_master_action_policy TO hft_r1_p3_master_owner;
CREATE TRIGGER hf109_lock_column_guard BEFORE UPDATE OF warehouse_id ON hft.warehouse
 FOR EACH STATEMENT EXECUTE FUNCTION hft.hf109_lock_column_guard_v1();
ALTER TABLE hft.warehouse ENABLE ALWAYS TRIGGER hf109_lock_column_guard;
GRANT UPDATE(warehouse_id) ON hft.warehouse TO hft_r1_p3_master_owner;
CREATE TRIGGER hf109_lock_column_guard BEFORE UPDATE OF id ON hft.site
 FOR EACH STATEMENT EXECUTE FUNCTION hft.hf109_lock_column_guard_v1();
ALTER TABLE hft.site ENABLE ALWAYS TRIGGER hf109_lock_column_guard;
GRANT UPDATE(id) ON hft.site TO hft_r1_p3_master_owner;
CREATE TRIGGER hf109_lock_column_guard BEFORE UPDATE OF id ON hft.legal_entity
 FOR EACH STATEMENT EXECUTE FUNCTION hft.hf109_lock_column_guard_v1();
ALTER TABLE hft.legal_entity ENABLE ALWAYS TRIGGER hf109_lock_column_guard;
GRANT UPDATE(id) ON hft.legal_entity TO hft_r1_p3_master_owner;
CREATE TRIGGER hf109_lock_column_guard BEFORE UPDATE OF key_version ON hft_secret.p3_master_decision_key
 FOR EACH STATEMENT EXECUTE FUNCTION hft.hf109_lock_column_guard_v1();
ALTER TABLE hft_secret.p3_master_decision_key ENABLE ALWAYS TRIGGER hf109_lock_column_guard;
GRANT UPDATE(key_version) ON hft_secret.p3_master_decision_key TO hft_r1_p3_master_owner;
COMMIT;
