-- HF116: strict independent duty provenance and newly exercised row-lock capabilities.
-- Source candidate, no retained authority. Existing HF115 ledger and P3 guard bodies preserved.
BEGIN;
DO $STOP_HF116$ BEGIN RAISE EXCEPTION 'HF116_STOCK_CYCLE_INSTALLATION_NOT_ADMITTED'; END $STOP_HF116$;
DO $pins$ BEGIN
 IF (SELECT prosrc FROM pg_proc WHERE oid='hft.p2_bump_source_revision_v1()'::regprocedure) IS DISTINCT FROM $old_header$
BEGIN
 IF TG_TABLE_NAME='grn' THEN
  IF (NEW.supplier_id,NEW.invoice_id,NEW.invoice_key,NEW.invoice_date,
      NEW.warehouse_id,NEW.authorized_by,NEW.physical_receipt_id,NEW.prepared_by,NEW.checked_by)
     IS DISTINCT FROM
     (OLD.supplier_id,OLD.invoice_id,OLD.invoice_key,OLD.invoice_date,
      OLD.warehouse_id,OLD.authorized_by,OLD.physical_receipt_id,OLD.prepared_by,OLD.checked_by)
  THEN NEW.authorization_revision:=OLD.authorization_revision+1; END IF;
 ELSIF TG_TABLE_NAME='material_issue' THEN
  IF (NEW.employee_id,NEW.warehouse_id,NEW.purpose,NEW.approved_by,NEW.prepared_by,NEW.work_order_id)
     IS DISTINCT FROM
     (OLD.employee_id,OLD.warehouse_id,OLD.purpose,OLD.approved_by,OLD.prepared_by,OLD.work_order_id)
  THEN NEW.authorization_revision:=OLD.authorization_revision+1; END IF;
 ELSIF TG_TABLE_NAME='material_return' THEN
  IF (NEW.issue_id,NEW.condition,NEW.accepted_by,NEW.evidence_reference)
     IS DISTINCT FROM
     (OLD.issue_id,OLD.condition,OLD.accepted_by,OLD.evidence_reference)
  THEN NEW.authorization_revision:=OLD.authorization_revision+1; END IF;
 END IF;
 RETURN NEW;
END $old_header$
 OR (SELECT prosrc FROM pg_proc WHERE oid='hft.p2_assert_governed_approval_v1()'::regprocedure) IS DISTINCT FROM $old_gov$
DECLARE
 d hft.protected_approval_decision%ROWTYPE;
 pol hft.posting_action_policy%ROWTYPE;
 v_rev bigint; v_maker text:='';v_checker text:='';v_approver text;v_evidence text:='';
 maker_person text;checker_person text;approver_person text;inspector_person text;actor_person text;
BEGIN
 SELECT * INTO d FROM hft.protected_approval_decision
 WHERE legal_entity_id=NEW.legal_entity_id AND approval_id=NEW.approval_id
 AND approval_revision=NEW.approval_revision FOR SHARE;
 IF d.approval_id IS NULL OR d.policy_revision<>NEW.policy_revision
 OR d.source_revision<>NEW.document_revision
 OR d.payload_sha256<>NEW.payload_sha256
 OR d.approver_subject<>NEW.approver_subject
 OR d.inspection_evidence_id<>NEW.inspection_evidence_id
 THEN RAISE EXCEPTION 'P2_GOVERNED_APPROVAL_DECISION_MISSING_OR_FORGED'; END IF;
 SELECT * INTO pol FROM hft.posting_action_policy AS x
 WHERE x.legal_entity_id=NEW.legal_entity_id AND x.site_id=NEW.site_id
 AND x.warehouse_id=NEW.warehouse_id AND x.action_kind=NEW.kind
 ORDER BY x.policy_revision DESC LIMIT 1 FOR SHARE;
 IF pol.policy_revision IS NULL OR pol.policy_revision<>NEW.policy_revision
 OR d.recorded_at<pol.valid_from OR d.recorded_at>=pol.valid_until
 OR d.recorded_at<NEW.valid_from OR d.recorded_at>=NEW.valid_until
 OR NEW.valid_until>pol.valid_until THEN
   RAISE EXCEPTION 'P2_ACTION_POLICY_MISSING_OR_EXPIRED'; END IF;
 IF NEW.kind='RECEIVE' THEN
   SELECT g.authorization_revision,g.prepared_by,g.checked_by,g.authorized_by
   INTO v_rev,v_maker,v_checker,v_approver
   FROM hft.grn AS g WHERE g.id::text=NEW.document_id
   AND g.legal_entity_id=NEW.legal_entity_id
   AND g.warehouse_id=NEW.warehouse_id
   AND g.status IN ('AUTHORIZED','PARTIALLY_RECEIVED') FOR SHARE;
 ELSIF NEW.kind='ISSUE' THEN
   SELECT i.authorization_revision,i.prepared_by,i.approved_by
   INTO v_rev,v_maker,v_approver
   FROM hft.material_issue AS i WHERE i.id::text=NEW.document_id
   AND i.legal_entity_id=NEW.legal_entity_id AND i.warehouse_id=NEW.warehouse_id
   AND i.status IN ('AUTHORIZED','ISSUED') FOR SHARE;
 ELSIF NEW.kind='RETURN' THEN
   SELECT mr.authorization_revision,mr.accepted_by,mr.evidence_reference
   INTO v_rev,v_approver,v_evidence
   FROM hft.material_return AS mr WHERE mr.id::text=NEW.document_id
   AND mr.legal_entity_id=NEW.legal_entity_id AND mr.warehouse_id=NEW.warehouse_id
   AND mr.status IN ('AUTHORIZED','RETURNED') FOR SHARE;
 ELSIF NEW.kind='TRANSFER' THEN
   SELECT t.revision,t.prepared_by,t.checked_by,t.approved_by
   INTO v_rev,v_maker,v_checker,v_approver
   FROM hft.ops_a2_transfer_document AS t
   WHERE t.id::text=NEW.document_id
   AND t.legal_entity_id=NEW.legal_entity_id
   AND t.site_id=NEW.site_id AND t.warehouse_id=NEW.warehouse_id
   AND t.status IN('AUTHORIZED','PARTIALLY_MOVED','MOVED')
   AND t.approval_evidence_sha256=d.decision_evidence_sha256
   FOR SHARE;
 ELSE RAISE EXCEPTION 'P2_UNKNOWN_APPROVAL_ACTION'; END IF;
 IF v_rev IS NULL OR v_rev<>NEW.document_revision
 OR v_approver IS DISTINCT FROM NEW.approver_subject
 OR COALESCE(v_maker,'')<>NEW.prepared_by
 OR COALESCE(v_checker,'')<>NEW.checked_by
 OR d.prepared_subject IS DISTINCT FROM NULLIF(NEW.prepared_by,'')
 OR d.checked_subject IS DISTINCT FROM NULLIF(NEW.checked_by,'')
 THEN RAISE EXCEPTION 'P2_APPROVAL_SOURCE_ROLE_OR_REVISION_MISMATCH'; END IF;
 IF (pol.require_preparer AND (d.prepared_subject IS NULL OR d.prepared_session_id IS NULL))
 OR (pol.require_checker AND (d.checked_subject IS NULL OR d.checked_session_id IS NULL))
 OR (pol.require_inspector AND (d.inspector_subject IS NULL OR d.inspector_session_id IS NULL))
 THEN RAISE EXCEPTION 'P2_MANDATORY_HUMAN_DUTY_ABSENT'; END IF;
 IF d.prepared_subject IS NOT NULL THEN
 maker_person:=hft.p2_qualified_human_v1(NEW.legal_entity_id,
 d.prepared_subject,d.prepared_session_id,NEW.kind,'PREPARER',d.recorded_at); END IF;
 IF d.checked_subject IS NOT NULL THEN
 checker_person:=hft.p2_qualified_human_v1(NEW.legal_entity_id,
 d.checked_subject,d.checked_session_id,NEW.kind,'CHECKER',d.recorded_at); END IF;
 approver_person:=hft.p2_qualified_human_v1(NEW.legal_entity_id,
 d.approver_subject,d.approver_session_id,NEW.kind,'APPROVER',d.recorded_at);
 IF d.inspector_subject IS NOT NULL THEN
 inspector_person:=hft.p2_qualified_human_v1(NEW.legal_entity_id,
 d.inspector_subject,d.inspector_session_id,NEW.kind,'INSPECTOR',d.recorded_at); END IF;
 SELECT login.person_id INTO actor_person FROM hft.approval_human_login AS login
 WHERE login.legal_entity_id=NEW.legal_entity_id
 AND login.actor_subject=NEW.actor_subject;
 IF actor_person IS NULL THEN RAISE EXCEPTION 'P2_ACTOR_HUMAN_NOT_REGISTERED'; END IF;
 IF pol.require_checker AND maker_person=checker_person THEN
   RAISE EXCEPTION 'P2_CHECKER_HUMAN_NOT_INDEPENDENT'; END IF;
 IF pol.require_independent_approver AND
 (approver_person=actor_person OR approver_person=maker_person
 OR approver_person=checker_person) THEN
   RAISE EXCEPTION 'P2_APPROVER_HUMAN_NOT_INDEPENDENT'; END IF;
 -- TRANSFER requires three independent qualified corporate people irrespective
 -- of a legacy policy row permitting weaker V1 role separation.
 IF NEW.kind='TRANSFER' AND (
   maker_person IS NULL OR checker_person IS NULL OR approver_person IS NULL
   OR actor_person IS NULL OR maker_person=checker_person
   OR maker_person=approver_person OR checker_person=approver_person
   OR approver_person=actor_person OR maker_person=actor_person
   OR checker_person=actor_person)
 THEN RAISE EXCEPTION 'OPS_A2_TRANSFER_HUMAN_PERSON_SEPARATION_DENIED'; END IF;
 IF pol.require_independent_inspector AND NEW.kind='RETURN' AND
 (inspector_person IS NULL OR inspector_person=approver_person OR
  inspector_person=actor_person OR inspector_person=maker_person OR
  inspector_person=checker_person)
 THEN RAISE EXCEPTION 'P2_INSPECTOR_HUMAN_NOT_INDEPENDENT'; END IF;
 IF NEW.kind='RETURN' AND (
 NEW.inspection_evidence_id='' OR v_evidence<>NEW.inspection_evidence_id
 OR d.inspection_evidence_id<>NEW.inspection_evidence_id OR
 inspector_person IS NULL OR NOT EXISTS (
 SELECT 1 FROM hft.return_inspection_attestation AS att
 JOIN hft.governance_evidence_manifest AS signed
 ON signed.manifest_id=att.manifest_id AND signed.purpose='RETURN_INSPECTION'
 WHERE att.legal_entity_id=NEW.legal_entity_id
 AND att.return_document_id=NEW.document_id
 AND att.approval_id=NEW.approval_id AND att.approval_revision=NEW.approval_revision
 AND att.evidence_id=NEW.inspection_evidence_id
 AND signed.payload->>'evidenceSha256'=att.evidence_sha256
 AND signed.payload->>'decisionSha256'=d.decision_evidence_sha256
 AND att.inspector_subject=d.inspector_subject
 AND att.inspector_session_id=d.inspector_session_id)
 ) THEN RAISE EXCEPTION 'P2_RETURN_INSPECTION_AUTHORITY_INVALID'; END IF;
 RETURN NULL;
END $old_gov$
 THEN RAISE EXCEPTION 'HF116_SOURCE_PREREQUISITE_DRIFT'; END IF;
END $pins$;
-- No backfill: old records without evidence remain old records. Strict new policy
-- cannot issue a decision until the independent duties are actually bound.
ALTER TABLE hft.material_issue ADD COLUMN checked_by text;
ALTER TABLE hft.material_return ADD COLUMN prepared_by text, ADD COLUMN checked_by text;
ALTER TABLE hft.material_issue ADD CONSTRAINT hf116_issue_duties_distinct CHECK(checked_by IS NULL OR (checked_by<>prepared_by AND (approved_by IS NULL OR checked_by<>approved_by)));
ALTER TABLE hft.material_return ADD CONSTRAINT hf116_return_duties_distinct CHECK((prepared_by IS NULL OR checked_by IS NULL OR prepared_by<>checked_by) AND (prepared_by IS NULL OR accepted_by IS NULL OR prepared_by<>accepted_by) AND (checked_by IS NULL OR accepted_by IS NULL OR checked_by<>accepted_by));
CREATE OR REPLACE FUNCTION hft.p2_bump_source_revision_v1() RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $hf116_header$
BEGIN
 IF TG_TABLE_NAME='grn' THEN
  IF (NEW.supplier_id,NEW.invoice_id,NEW.invoice_key,NEW.invoice_date,
      NEW.warehouse_id,NEW.authorized_by,NEW.physical_receipt_id,NEW.prepared_by,NEW.checked_by)
     IS DISTINCT FROM
     (OLD.supplier_id,OLD.invoice_id,OLD.invoice_key,OLD.invoice_date,
      OLD.warehouse_id,OLD.authorized_by,OLD.physical_receipt_id,OLD.prepared_by,OLD.checked_by)
  THEN NEW.authorization_revision:=OLD.authorization_revision+1; END IF;
 ELSIF TG_TABLE_NAME='material_issue' THEN
  IF (NEW.employee_id,NEW.warehouse_id,NEW.purpose,NEW.approved_by,NEW.prepared_by,NEW.work_order_id,NEW.checked_by)
     IS DISTINCT FROM
     (OLD.employee_id,OLD.warehouse_id,OLD.purpose,OLD.approved_by,OLD.prepared_by,OLD.work_order_id,OLD.checked_by)
  THEN NEW.authorization_revision:=OLD.authorization_revision+1; END IF;
 ELSIF TG_TABLE_NAME='material_return' THEN
  IF (NEW.issue_id,NEW.condition,NEW.accepted_by,NEW.evidence_reference,NEW.prepared_by,NEW.checked_by)
     IS DISTINCT FROM
     (OLD.issue_id,OLD.condition,OLD.accepted_by,OLD.evidence_reference,OLD.prepared_by,OLD.checked_by)
  THEN NEW.authorization_revision:=OLD.authorization_revision+1; END IF;
 END IF;
 RETURN NEW;
END $hf116_header$;
CREATE OR REPLACE FUNCTION hft.p2_assert_governed_approval_v1() RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $hf116_gov$
DECLARE
 d hft.protected_approval_decision%ROWTYPE;
 pol hft.posting_action_policy%ROWTYPE;
 v_rev bigint; v_maker text:='';v_checker text:='';v_approver text;v_evidence text:='';
 maker_person text;checker_person text;approver_person text;inspector_person text;actor_person text;
BEGIN
 SELECT * INTO d FROM hft.protected_approval_decision
 WHERE legal_entity_id=NEW.legal_entity_id AND approval_id=NEW.approval_id
 AND approval_revision=NEW.approval_revision FOR SHARE;
 IF d.approval_id IS NULL OR d.policy_revision<>NEW.policy_revision
 OR d.source_revision<>NEW.document_revision
 OR d.payload_sha256<>NEW.payload_sha256
 OR d.approver_subject<>NEW.approver_subject
 OR d.inspection_evidence_id<>NEW.inspection_evidence_id
 THEN RAISE EXCEPTION 'P2_GOVERNED_APPROVAL_DECISION_MISSING_OR_FORGED'; END IF;
 SELECT * INTO pol FROM hft.posting_action_policy AS x
 WHERE x.legal_entity_id=NEW.legal_entity_id AND x.site_id=NEW.site_id
 AND x.warehouse_id=NEW.warehouse_id AND x.action_kind=NEW.kind
 ORDER BY x.policy_revision DESC LIMIT 1 FOR SHARE;
 IF pol.policy_revision IS NULL OR pol.policy_revision<>NEW.policy_revision
 OR d.recorded_at<pol.valid_from OR d.recorded_at>=pol.valid_until
 OR d.recorded_at<NEW.valid_from OR d.recorded_at>=NEW.valid_until
 OR NEW.valid_until>pol.valid_until THEN
   RAISE EXCEPTION 'P2_ACTION_POLICY_MISSING_OR_EXPIRED'; END IF;
 IF NEW.kind='RECEIVE' THEN
   SELECT g.authorization_revision,g.prepared_by,g.checked_by,g.authorized_by
   INTO v_rev,v_maker,v_checker,v_approver
   FROM hft.grn AS g WHERE g.id::text=NEW.document_id
   AND g.legal_entity_id=NEW.legal_entity_id
   AND g.warehouse_id=NEW.warehouse_id
   AND g.status IN ('AUTHORIZED','PARTIALLY_RECEIVED') FOR SHARE;
 ELSIF NEW.kind='ISSUE' THEN
   SELECT i.authorization_revision,i.prepared_by,i.checked_by,i.approved_by
   INTO v_rev,v_maker,v_checker,v_approver
   FROM hft.material_issue AS i WHERE i.id::text=NEW.document_id
   AND i.legal_entity_id=NEW.legal_entity_id AND i.warehouse_id=NEW.warehouse_id
   AND i.status IN ('AUTHORIZED','ISSUED') FOR SHARE;
 ELSIF NEW.kind='RETURN' THEN
   SELECT mr.authorization_revision,mr.prepared_by,mr.checked_by,mr.accepted_by,mr.evidence_reference
   INTO v_rev,v_maker,v_checker,v_approver,v_evidence
   FROM hft.material_return AS mr WHERE mr.id::text=NEW.document_id
   AND mr.legal_entity_id=NEW.legal_entity_id AND mr.warehouse_id=NEW.warehouse_id
   AND mr.status IN ('AUTHORIZED','RETURNED') FOR SHARE;
 ELSIF NEW.kind='TRANSFER' THEN
   SELECT t.revision,t.prepared_by,t.checked_by,t.approved_by
   INTO v_rev,v_maker,v_checker,v_approver
   FROM hft.ops_a2_transfer_document AS t
   WHERE t.id::text=NEW.document_id
   AND t.legal_entity_id=NEW.legal_entity_id
   AND t.site_id=NEW.site_id AND t.warehouse_id=NEW.warehouse_id
   AND t.status IN('AUTHORIZED','PARTIALLY_MOVED','MOVED')
   AND t.approval_evidence_sha256=d.decision_evidence_sha256
   FOR SHARE;
 ELSE RAISE EXCEPTION 'P2_UNKNOWN_APPROVAL_ACTION'; END IF;
 IF v_rev IS NULL OR v_rev<>NEW.document_revision
 OR v_approver IS DISTINCT FROM NEW.approver_subject
 OR COALESCE(v_maker,'')<>NEW.prepared_by
 OR COALESCE(v_checker,'')<>NEW.checked_by
 OR d.prepared_subject IS DISTINCT FROM NULLIF(NEW.prepared_by,'')
 OR d.checked_subject IS DISTINCT FROM NULLIF(NEW.checked_by,'')
 THEN RAISE EXCEPTION 'P2_APPROVAL_SOURCE_ROLE_OR_REVISION_MISMATCH'; END IF;
 IF (pol.require_preparer AND (d.prepared_subject IS NULL OR d.prepared_session_id IS NULL))
 OR (pol.require_checker AND (d.checked_subject IS NULL OR d.checked_session_id IS NULL))
 OR (pol.require_inspector AND (d.inspector_subject IS NULL OR d.inspector_session_id IS NULL))
 THEN RAISE EXCEPTION 'P2_MANDATORY_HUMAN_DUTY_ABSENT'; END IF;
 IF d.prepared_subject IS NOT NULL THEN
 maker_person:=hft.p2_qualified_human_v1(NEW.legal_entity_id,
 d.prepared_subject,d.prepared_session_id,NEW.kind,'PREPARER',d.recorded_at); END IF;
 IF d.checked_subject IS NOT NULL THEN
 checker_person:=hft.p2_qualified_human_v1(NEW.legal_entity_id,
 d.checked_subject,d.checked_session_id,NEW.kind,'CHECKER',d.recorded_at); END IF;
 approver_person:=hft.p2_qualified_human_v1(NEW.legal_entity_id,
 d.approver_subject,d.approver_session_id,NEW.kind,'APPROVER',d.recorded_at);
 IF d.inspector_subject IS NOT NULL THEN
 inspector_person:=hft.p2_qualified_human_v1(NEW.legal_entity_id,
 d.inspector_subject,d.inspector_session_id,NEW.kind,'INSPECTOR',d.recorded_at); END IF;
 SELECT login.person_id INTO actor_person FROM hft.approval_human_login AS login
 WHERE login.legal_entity_id=NEW.legal_entity_id
 AND login.actor_subject=NEW.actor_subject;
 IF actor_person IS NULL THEN RAISE EXCEPTION 'P2_ACTOR_HUMAN_NOT_REGISTERED'; END IF;
 IF pol.require_checker AND maker_person=checker_person THEN
   RAISE EXCEPTION 'P2_CHECKER_HUMAN_NOT_INDEPENDENT'; END IF;
 IF pol.require_independent_approver AND
 (approver_person=actor_person OR approver_person=maker_person
 OR approver_person=checker_person) THEN
   RAISE EXCEPTION 'P2_APPROVER_HUMAN_NOT_INDEPENDENT'; END IF;
 -- TRANSFER requires three independent qualified corporate people irrespective
 -- of a legacy policy row permitting weaker V1 role separation.
 IF NEW.kind='TRANSFER' AND (
   maker_person IS NULL OR checker_person IS NULL OR approver_person IS NULL
   OR actor_person IS NULL OR maker_person=checker_person
   OR maker_person=approver_person OR checker_person=approver_person
   OR approver_person=actor_person OR maker_person=actor_person
   OR checker_person=actor_person)
 THEN RAISE EXCEPTION 'OPS_A2_TRANSFER_HUMAN_PERSON_SEPARATION_DENIED'; END IF;
 IF pol.require_independent_inspector AND NEW.kind='RETURN' AND
 (inspector_person IS NULL OR inspector_person=approver_person OR
  inspector_person=actor_person OR inspector_person=maker_person OR
  inspector_person=checker_person)
 THEN RAISE EXCEPTION 'P2_INSPECTOR_HUMAN_NOT_INDEPENDENT'; END IF;
 IF NEW.kind='RETURN' AND (
 NEW.inspection_evidence_id='' OR v_evidence<>NEW.inspection_evidence_id
 OR d.inspection_evidence_id<>NEW.inspection_evidence_id OR
 inspector_person IS NULL OR NOT EXISTS (
 SELECT 1 FROM hft.return_inspection_attestation AS att
 JOIN hft.governance_evidence_manifest AS signed
 ON signed.manifest_id=att.manifest_id AND signed.purpose='RETURN_INSPECTION'
 WHERE att.legal_entity_id=NEW.legal_entity_id
 AND att.return_document_id=NEW.document_id
 AND att.approval_id=NEW.approval_id AND att.approval_revision=NEW.approval_revision
 AND att.evidence_id=NEW.inspection_evidence_id
 AND signed.payload->>'evidenceSha256'=att.evidence_sha256
 AND signed.payload->>'decisionSha256'=d.decision_evidence_sha256
 AND att.inspector_subject=d.inspector_subject
 AND att.inspector_session_id=d.inspector_session_id)
 ) THEN RAISE EXCEPTION 'P2_RETURN_INSPECTION_AUTHORITY_INVALID'; END IF;
 RETURN NULL;
END $hf116_gov$;
CREATE FUNCTION hft.hf116_duty_mutation_guard_v1() RETURNS trigger LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog,pg_temp AS $guard$
BEGIN
 IF TG_RELID NOT IN('hft.material_issue'::regclass,'hft.material_return'::regclass) OR TG_OP<>'UPDATE' OR TG_WHEN<>'BEFORE' OR TG_LEVEL<>'STATEMENT' THEN RAISE EXCEPTION 'HF116_DUTY_TRIGGER_DENIED'; END IF;
 IF current_user='hft_r1_posting_owner' THEN RAISE EXCEPTION 'HF116_DUTY_MUTATION_DENIED' USING ERRCODE='42501'; END IF;
 RETURN NULL;
END $guard$;
REVOKE ALL ON FUNCTION hft.hf116_duty_mutation_guard_v1() FROM PUBLIC,hft_r1_app_runtime,hft_r1_posting_owner;
CREATE TRIGGER hf116_duty_mutation_guard BEFORE UPDATE OF checked_by ON hft.material_issue FOR EACH STATEMENT EXECUTE FUNCTION hft.hf116_duty_mutation_guard_v1();
CREATE TRIGGER hf116_duty_mutation_guard BEFORE UPDATE OF prepared_by,checked_by ON hft.material_return FOR EACH STATEMENT EXECUTE FUNCTION hft.hf116_duty_mutation_guard_v1();
ALTER TABLE hft.material_issue ENABLE ALWAYS TRIGGER hf116_duty_mutation_guard;
ALTER TABLE hft.material_return ENABLE ALWAYS TRIGGER hf116_duty_mutation_guard;
-- COUNT is evidence only; keep its two actual entrypoints under the existing NOLOGIN owner.
GRANT SELECT ON hft.p0_count_epoch,hft.p0_count_snapshot,hft.p0_count_counter_grant,hft.p0_count_observation,hft.p0_count_proof_nonce,hft.p0_count_audit TO hft_r1_posting_owner;
GRANT INSERT ON hft.p0_count_observation,hft.p0_count_proof_nonce,hft.p0_count_audit TO hft_r1_posting_owner;
GRANT CREATE ON SCHEMA hft TO hft_r1_posting_owner;
ALTER FUNCTION hft.p0_append_count_observation_v1(jsonb,jsonb) OWNER TO hft_r1_posting_owner;
ALTER FUNCTION hft.p0_reconcile_count_observation_v1(jsonb,jsonb) OWNER TO hft_r1_posting_owner;
REVOKE CREATE ON SCHEMA hft FROM hft_r1_posting_owner;
DO $lock_preflight$ DECLARE target record; owner_oid oid;
BEGIN
 SELECT oid INTO owner_oid FROM pg_roles WHERE rolname='hft_r1_posting_owner' AND NOT(rolcanlogin OR rolsuper OR rolbypassrls OR rolcreatedb OR rolcreaterole OR rolreplication);
 IF owner_oid IS NULL THEN RAISE EXCEPTION 'HF116_POSTING_OWNER_DENIED'; END IF;
 FOR target IN SELECT * FROM (VALUES ('hft.employee'::regclass,'employee_id'),('hft.governance_evidence_manifest'::regclass,'manifest_id'),('hft.ops_a2_account_provision_order'::regclass,'order_id'),('hft.ops_a2_independent_scope_v1'::regclass,'order_id'),('hft.approval_human_login'::regclass,'actor_subject'),('hft.approval_human'::regclass,'person_id'),('hft.p0_count_epoch'::regclass,'session_id'),('hft.p0_count_counter_grant'::regclass,'person_id')) v(relation,column_name)
 LOOP
  IF EXISTS(SELECT 1 FROM pg_class c WHERE c.oid=target.relation AND pg_has_role(owner_oid,c.relowner,'MEMBER'))
   OR NOT has_table_privilege(owner_oid,target.relation,'SELECT')
   OR has_any_column_privilege(owner_oid,target.relation,'UPDATE')
   OR NOT EXISTS(SELECT 1 FROM pg_attribute a WHERE a.attrelid=target.relation AND a.attname=target.column_name AND a.attnum>0 AND NOT a.attisdropped)
  THEN RAISE EXCEPTION 'HF116_LOCK_RELATION_OR_ACL_INVALID:%',target.relation; END IF;
 END LOOP;
END $lock_preflight$;
CREATE FUNCTION hft.hf116_lock_column_guard_v1() RETURNS trigger LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog,pg_temp AS $guard$
BEGIN
 IF TG_OP<>'UPDATE' OR TG_LEVEL<>'STATEMENT' OR TG_WHEN<>'BEFORE' OR TG_RELID NOT IN('hft.employee'::regclass,'hft.governance_evidence_manifest'::regclass,'hft.ops_a2_account_provision_order'::regclass,'hft.ops_a2_independent_scope_v1'::regclass,'hft.approval_human_login'::regclass,'hft.approval_human'::regclass,'hft.p0_count_epoch'::regclass,'hft.p0_count_counter_grant'::regclass) THEN RAISE EXCEPTION 'HF116_LOCK_TRIGGER_CONTEXT_DENIED'; END IF;
 IF current_user='hft_r1_posting_owner' THEN RAISE EXCEPTION 'HF116_LOCK_COLUMN_MUTATION_DENIED' USING ERRCODE='42501'; END IF;
 RETURN NULL;
END $guard$;
REVOKE ALL ON FUNCTION hft.hf116_lock_column_guard_v1() FROM PUBLIC,hft_r1_app_runtime,hft_r1_posting_owner;
CREATE TRIGGER hf116_lock_column_guard BEFORE UPDATE OF employee_id ON hft.employee FOR EACH STATEMENT EXECUTE FUNCTION hft.hf116_lock_column_guard_v1();
ALTER TABLE hft.employee ENABLE ALWAYS TRIGGER hf116_lock_column_guard;
GRANT UPDATE(employee_id) ON hft.employee TO hft_r1_posting_owner;
CREATE TRIGGER hf116_lock_column_guard BEFORE UPDATE OF manifest_id ON hft.governance_evidence_manifest FOR EACH STATEMENT EXECUTE FUNCTION hft.hf116_lock_column_guard_v1();
ALTER TABLE hft.governance_evidence_manifest ENABLE ALWAYS TRIGGER hf116_lock_column_guard;
GRANT UPDATE(manifest_id) ON hft.governance_evidence_manifest TO hft_r1_posting_owner;
CREATE TRIGGER hf116_lock_column_guard BEFORE UPDATE OF order_id ON hft.ops_a2_account_provision_order FOR EACH STATEMENT EXECUTE FUNCTION hft.hf116_lock_column_guard_v1();
ALTER TABLE hft.ops_a2_account_provision_order ENABLE ALWAYS TRIGGER hf116_lock_column_guard;
GRANT UPDATE(order_id) ON hft.ops_a2_account_provision_order TO hft_r1_posting_owner;
CREATE TRIGGER hf116_lock_column_guard BEFORE UPDATE OF order_id ON hft.ops_a2_independent_scope_v1 FOR EACH STATEMENT EXECUTE FUNCTION hft.hf116_lock_column_guard_v1();
ALTER TABLE hft.ops_a2_independent_scope_v1 ENABLE ALWAYS TRIGGER hf116_lock_column_guard;
GRANT UPDATE(order_id) ON hft.ops_a2_independent_scope_v1 TO hft_r1_posting_owner;
CREATE TRIGGER hf116_lock_column_guard BEFORE UPDATE OF actor_subject ON hft.approval_human_login FOR EACH STATEMENT EXECUTE FUNCTION hft.hf116_lock_column_guard_v1();
ALTER TABLE hft.approval_human_login ENABLE ALWAYS TRIGGER hf116_lock_column_guard;
GRANT UPDATE(actor_subject) ON hft.approval_human_login TO hft_r1_posting_owner;
CREATE TRIGGER hf116_lock_column_guard BEFORE UPDATE OF person_id ON hft.approval_human FOR EACH STATEMENT EXECUTE FUNCTION hft.hf116_lock_column_guard_v1();
ALTER TABLE hft.approval_human ENABLE ALWAYS TRIGGER hf116_lock_column_guard;
GRANT UPDATE(person_id) ON hft.approval_human TO hft_r1_posting_owner;
CREATE TRIGGER hf116_lock_column_guard BEFORE UPDATE OF session_id ON hft.p0_count_epoch FOR EACH STATEMENT EXECUTE FUNCTION hft.hf116_lock_column_guard_v1();
ALTER TABLE hft.p0_count_epoch ENABLE ALWAYS TRIGGER hf116_lock_column_guard;
GRANT UPDATE(session_id) ON hft.p0_count_epoch TO hft_r1_posting_owner;
CREATE TRIGGER hf116_lock_column_guard BEFORE UPDATE OF person_id ON hft.p0_count_counter_grant FOR EACH STATEMENT EXECUTE FUNCTION hft.hf116_lock_column_guard_v1();
ALTER TABLE hft.p0_count_counter_grant ENABLE ALWAYS TRIGGER hf116_lock_column_guard;
GRANT UPDATE(person_id) ON hft.p0_count_counter_grant TO hft_r1_posting_owner;
-- Actual protected TRANSFER exposed the inherited RECEIVE/ISSUE/RETURN-only
-- fragment CHECK. Preserve all original predicates; admit only versioned V2
-- TRANSFER with an exact nonempty fragment bound to its original source key.
CREATE TEMP TABLE hf116_expected_fragment_constraint(kind text,fragment_id text,CHECK((kind='RECEIVE' AND fragment_id='') OR (kind IN ('ISSUE','RETURN') AND fragment_id<>''))) ON COMMIT DROP;
DO $fragment_pin$ BEGIN
 IF NOT EXISTS(SELECT 1 FROM pg_constraint c WHERE c.conrelid='hft.stock_command'::regclass AND c.conname='p2_fragment_identity_check' AND c.contype='c' AND c.convalidated
 AND pg_get_expr(c.conbin,c.conrelid)=(SELECT pg_get_expr(x.conbin,x.conrelid) FROM pg_constraint x WHERE x.conrelid='pg_temp.hf116_expected_fragment_constraint'::regclass AND x.contype='c'))
 THEN RAISE EXCEPTION 'HF116_ORIGINAL_FRAGMENT_CHECK_DRIFT'; END IF;
END $fragment_pin$;
ALTER TABLE hft.stock_command DROP CONSTRAINT p2_fragment_identity_check;
ALTER TABLE hft.stock_command ADD CONSTRAINT p2_fragment_identity_check CHECK(
 (kind='RECEIVE' AND fragment_id='') OR (kind IN ('ISSUE','RETURN') AND fragment_id<>'')
 OR (kind='TRANSFER' AND payload_contract_version='HFT-R1-OPS-A-P2-VERSIONED-POST-V2-PROPOSED' AND fragment_id<>'' AND fragment_id=source_action_key));
-- Exact reader proof validator: fix alias/local variable collision only.
DO $read_alias_fix$ DECLARE fn text; BEGIN
 IF (SELECT prosrc FROM pg_proc WHERE oid='hft.ops_a2_verify_readproof_v2(jsonb,jsonb)'::regprocedure) IS DISTINCT FROM $old_read$
DECLARE names text[]:=ARRAY['proofVersion','actorSubject','sessionId',
 'payloadSha256','issuedAt','expiresAt','nonce','keyVersion','macSha256'];
 k hft_secret.p0_stores_proof_key%ROWTYPE;
 field text;digest text;mac_expected bytea;mac_claimed bytea;
 i integer;v integer;xor_bits integer:=0;issued bigint;expiry bigint;now_epoch bigint;
 fields text[];
BEGIN
 IF pg_catalog.current_setting('transaction_read_only')<>'on'
 OR pg_catalog.jsonb_typeof(q)<>'object' OR
 (SELECT count(*) FROM pg_catalog.jsonb_object_keys(q))<>11
 OR pg_catalog.jsonb_typeof(proof)<>'object' OR
 (SELECT count(*) FROM pg_catalog.jsonb_object_keys(proof))<>9
 THEN RAISE EXCEPTION 'OPS_A2_READ_PROOF_OR_QUERY_INVALID'; END IF;
 FOREACH field IN ARRAY names LOOP
  IF NOT(proof?field) OR pg_catalog.jsonb_typeof(proof->field)<>'string'
  THEN RAISE EXCEPTION 'OPS_A2_READ_PROOF_FIELDS_INVALID'; END IF;
 END LOOP;
 IF proof->>'proofVersion'<>'HFT-R1-P0-STORES-READ-HMAC-V1'
 OR proof->>'nonce' !~ '^[0-9a-f]{48}$'
 OR proof->>'macSha256' !~ '^[0-9a-f]{64}$'
 OR proof->>'keyVersion' !~ '^[1-9][0-9]{0,8}$'
 OR proof->>'issuedAt' !~ '^[1-9][0-9]{0,18}$'
 OR proof->>'expiresAt' !~ '^[1-9][0-9]{0,18}$'
 OR proof->>'actorSubject' !~ '^[A-Za-z0-9][A-Za-z0-9._:-]{1,127}$'
 OR proof->>'sessionId' !~ '^[A-Za-z0-9][A-Za-z0-9._:-]{1,127}$'
 THEN RAISE EXCEPTION 'OPS_A2_READ_PROOF_FORMAT_INVALID'; END IF;
 fields:=ARRAY[q->>'contractVersion',q->>'intent',
  q->>'legalEntityId',q->>'siteId',q->>'warehouseId',
  q->>'itemCode',q->>'productVersion',q->>'leafLocationId',
  q->>'employeeId',q->>'cursor',q->>'limit'];
 IF EXISTS(SELECT 1 FROM pg_catalog.unnest(fields) AS v WHERE v IS NULL)
 OR q->>'contractVersion'<>'HFT-R1-P0-READ-V1'
 OR q->>'intent' NOT IN('BALANCES','MOVEMENTS','CUSTODY')
 OR q->>'cursor'<>'' OR
 q->>'limit' !~ '^[1-9][0-9]{0,2}$' OR
 (q->>'limit')::integer>100 OR
 (q->>'intent')='CUSTODY' AND q->>'employeeId'=''
 THEN RAISE EXCEPTION 'OPS_A2_READ_SCOPE_OR_UNQUALIFIED_CURSOR'; END IF;
 digest:=pg_catalog.encode(hft_crypto.digest(
  hft.p2_length_prefixed_v1(fields),'sha256'),'hex');
 IF digest<>proof->>'payloadSha256'
 THEN RAISE EXCEPTION 'OPS_A2_READ_QUERY_DIGEST_MISMATCH'; END IF;
 issued:=(proof->>'issuedAt')::bigint;
 expiry:=(proof->>'expiresAt')::bigint;
 v:=(proof->>'keyVersion')::integer;
 now_epoch:=pg_catalog.floor(extract(epoch FROM pg_catalog.clock_timestamp()))::bigint;
 IF issued>now_epoch+30 OR expiry<=now_epoch OR expiry<=issued OR expiry-issued>40
 THEN RAISE EXCEPTION 'OPS_A2_READ_PROOF_EXPIRED_OR_FUTURE'; END IF;
 SELECT * INTO k FROM hft_secret.p0_stores_proof_key WHERE key_version=v;
 IF k.key_version IS NULL OR k.revoked_at IS NOT NULL OR
 pg_catalog.clock_timestamp()<k.not_before OR
 pg_catalog.clock_timestamp()>=k.not_after
 THEN RAISE EXCEPTION 'OPS_A2_READ_SIGNING_KEY_UNAVAILABLE'; END IF;
 mac_expected:=hft_crypto.hmac(hft.p2_length_prefixed_v1(
  ARRAY[proof->>'proofVersion',proof->>'actorSubject',proof->>'sessionId',
  digest,proof->>'issuedAt',proof->>'expiresAt',proof->>'nonce',
  proof->>'keyVersion']),k.key_bytes,'sha256');
 mac_claimed:=pg_catalog.decode(proof->>'macSha256','hex');
 FOR i IN 0..31 LOOP
  xor_bits:=xor_bits | (pg_catalog.get_byte(mac_expected,i) #
                        pg_catalog.get_byte(mac_claimed,i));
 END LOOP;
 IF xor_bits<>0 THEN RAISE EXCEPTION 'OPS_A2_READ_HMAC_INVALID'; END IF;
 PERFORM 1 FROM hft.posting_session sess
 WHERE sess.session_id=proof->>'sessionId'
 AND sess.actor_subject=proof->>'actorSubject'
 AND sess.revoked_at IS NULL AND sess.expires_at>pg_catalog.clock_timestamp();
 IF NOT FOUND THEN RAISE EXCEPTION 'OPS_A2_READ_SESSION_REVOKED'; END IF;
 PERFORM 1 FROM hft.actor_warehouse_grant g
 WHERE g.actor_subject=proof->>'actorSubject'
 AND g.legal_entity_id=q->>'legalEntityId'
 AND g.site_id=q->>'siteId' AND g.warehouse_id=q->>'warehouseId'
 AND g.active;
 IF NOT FOUND THEN RAISE EXCEPTION 'OPS_A2_READ_PERSISTED_SCOPE_DENIED'; END IF;
 RETURN proof->>'actorSubject';
END $old_read$
 THEN RAISE EXCEPTION 'HF116_READER_ORIGINAL_PIN_DRIFT'; END IF;
 fn:=pg_get_functiondef('hft.ops_a2_verify_readproof_v2(jsonb,jsonb)'::regprocedure);
 EXECUTE replace(fn,'FROM pg_catalog.unnest(fields) AS v WHERE v IS NULL','FROM pg_catalog.unnest(fields) AS field_row(value) WHERE field_row.value IS NULL');
 IF (SELECT prosrc FROM pg_proc WHERE oid='hft.ops_a2_verify_readproof_v2(jsonb,jsonb)'::regprocedure) IS DISTINCT FROM $fixed_read$
DECLARE names text[]:=ARRAY['proofVersion','actorSubject','sessionId',
 'payloadSha256','issuedAt','expiresAt','nonce','keyVersion','macSha256'];
 k hft_secret.p0_stores_proof_key%ROWTYPE;
 field text;digest text;mac_expected bytea;mac_claimed bytea;
 i integer;v integer;xor_bits integer:=0;issued bigint;expiry bigint;now_epoch bigint;
 fields text[];
BEGIN
 IF pg_catalog.current_setting('transaction_read_only')<>'on'
 OR pg_catalog.jsonb_typeof(q)<>'object' OR
 (SELECT count(*) FROM pg_catalog.jsonb_object_keys(q))<>11
 OR pg_catalog.jsonb_typeof(proof)<>'object' OR
 (SELECT count(*) FROM pg_catalog.jsonb_object_keys(proof))<>9
 THEN RAISE EXCEPTION 'OPS_A2_READ_PROOF_OR_QUERY_INVALID'; END IF;
 FOREACH field IN ARRAY names LOOP
  IF NOT(proof?field) OR pg_catalog.jsonb_typeof(proof->field)<>'string'
  THEN RAISE EXCEPTION 'OPS_A2_READ_PROOF_FIELDS_INVALID'; END IF;
 END LOOP;
 IF proof->>'proofVersion'<>'HFT-R1-P0-STORES-READ-HMAC-V1'
 OR proof->>'nonce' !~ '^[0-9a-f]{48}$'
 OR proof->>'macSha256' !~ '^[0-9a-f]{64}$'
 OR proof->>'keyVersion' !~ '^[1-9][0-9]{0,8}$'
 OR proof->>'issuedAt' !~ '^[1-9][0-9]{0,18}$'
 OR proof->>'expiresAt' !~ '^[1-9][0-9]{0,18}$'
 OR proof->>'actorSubject' !~ '^[A-Za-z0-9][A-Za-z0-9._:-]{1,127}$'
 OR proof->>'sessionId' !~ '^[A-Za-z0-9][A-Za-z0-9._:-]{1,127}$'
 THEN RAISE EXCEPTION 'OPS_A2_READ_PROOF_FORMAT_INVALID'; END IF;
 fields:=ARRAY[q->>'contractVersion',q->>'intent',
  q->>'legalEntityId',q->>'siteId',q->>'warehouseId',
  q->>'itemCode',q->>'productVersion',q->>'leafLocationId',
  q->>'employeeId',q->>'cursor',q->>'limit'];
 IF EXISTS(SELECT 1 FROM pg_catalog.unnest(fields) AS field_row(value) WHERE field_row.value IS NULL)
 OR q->>'contractVersion'<>'HFT-R1-P0-READ-V1'
 OR q->>'intent' NOT IN('BALANCES','MOVEMENTS','CUSTODY')
 OR q->>'cursor'<>'' OR
 q->>'limit' !~ '^[1-9][0-9]{0,2}$' OR
 (q->>'limit')::integer>100 OR
 (q->>'intent')='CUSTODY' AND q->>'employeeId'=''
 THEN RAISE EXCEPTION 'OPS_A2_READ_SCOPE_OR_UNQUALIFIED_CURSOR'; END IF;
 digest:=pg_catalog.encode(hft_crypto.digest(
  hft.p2_length_prefixed_v1(fields),'sha256'),'hex');
 IF digest<>proof->>'payloadSha256'
 THEN RAISE EXCEPTION 'OPS_A2_READ_QUERY_DIGEST_MISMATCH'; END IF;
 issued:=(proof->>'issuedAt')::bigint;
 expiry:=(proof->>'expiresAt')::bigint;
 v:=(proof->>'keyVersion')::integer;
 now_epoch:=pg_catalog.floor(extract(epoch FROM pg_catalog.clock_timestamp()))::bigint;
 IF issued>now_epoch+30 OR expiry<=now_epoch OR expiry<=issued OR expiry-issued>40
 THEN RAISE EXCEPTION 'OPS_A2_READ_PROOF_EXPIRED_OR_FUTURE'; END IF;
 SELECT * INTO k FROM hft_secret.p0_stores_proof_key WHERE key_version=v;
 IF k.key_version IS NULL OR k.revoked_at IS NOT NULL OR
 pg_catalog.clock_timestamp()<k.not_before OR
 pg_catalog.clock_timestamp()>=k.not_after
 THEN RAISE EXCEPTION 'OPS_A2_READ_SIGNING_KEY_UNAVAILABLE'; END IF;
 mac_expected:=hft_crypto.hmac(hft.p2_length_prefixed_v1(
  ARRAY[proof->>'proofVersion',proof->>'actorSubject',proof->>'sessionId',
  digest,proof->>'issuedAt',proof->>'expiresAt',proof->>'nonce',
  proof->>'keyVersion']),k.key_bytes,'sha256');
 mac_claimed:=pg_catalog.decode(proof->>'macSha256','hex');
 FOR i IN 0..31 LOOP
  xor_bits:=xor_bits | (pg_catalog.get_byte(mac_expected,i) #
                        pg_catalog.get_byte(mac_claimed,i));
 END LOOP;
 IF xor_bits<>0 THEN RAISE EXCEPTION 'OPS_A2_READ_HMAC_INVALID'; END IF;
 PERFORM 1 FROM hft.posting_session sess
 WHERE sess.session_id=proof->>'sessionId'
 AND sess.actor_subject=proof->>'actorSubject'
 AND sess.revoked_at IS NULL AND sess.expires_at>pg_catalog.clock_timestamp();
 IF NOT FOUND THEN RAISE EXCEPTION 'OPS_A2_READ_SESSION_REVOKED'; END IF;
 PERFORM 1 FROM hft.actor_warehouse_grant g
 WHERE g.actor_subject=proof->>'actorSubject'
 AND g.legal_entity_id=q->>'legalEntityId'
 AND g.site_id=q->>'siteId' AND g.warehouse_id=q->>'warehouseId'
 AND g.active;
 IF NOT FOUND THEN RAISE EXCEPTION 'OPS_A2_READ_PERSISTED_SCOPE_DENIED'; END IF;
 RETURN proof->>'actorSubject';
END $fixed_read$
 THEN RAISE EXCEPTION 'HF116_READER_CORRECTED_PIN_DRIFT'; END IF;
END $read_alias_fix$;
-- Exact protected read projection: rename local reconstruction record to
-- avoid collision with the stock-account SQL aliases. Preserve all queries.
DO $reader_record_fix$ DECLARE fn text; BEGIN
 IF (SELECT prosrc FROM pg_proc WHERE oid='hft.ops_a2_read_authoritative_v2(jsonb,jsonb)'::regprocedure) IS DISTINCT FROM $old_projection$
DECLARE actor text;scope_count bigint;reconstructed bigint;
 a record;c record;row jsonb;rows jsonb:='[]'::jsonb;
 latest_audit text;last_move text;ack text;source_epoch text;
 digest_input text;command_record record;scope_generation bigint;
BEGIN
 IF pg_catalog.current_setting('transaction_read_only')<>'on'
 THEN RAISE EXCEPTION 'OPS_A2_READ_ONLY_TRANSACTION_REQUIRED'; END IF;
 actor:=hft.ops_a2_verify_readproof_v2(q,proof);
 IF q->>'intent'='CUSTODY' THEN
  PERFORM hft.ops_a2_assert_outstanding_custody_census_v3(q);
 END IF;
 -- True original immutable account reconstruction precedes every response.
 FOR a IN SELECT id,qty_micro,version FROM hft.stock_account
  WHERE legal_entity_id=q->>'legalEntityId' AND site_id=q->>'siteId'
   AND warehouse_id=q->>'warehouseId'
 LOOP
  SELECT COALESCE(sum(qty_delta_micro),0),
    COALESCE(count(*),0)
  INTO reconstructed,scope_count FROM hft.stock_entry
  WHERE account_id=a.id;
  IF a.qty_micro<>reconstructed OR a.version<>scope_count
  THEN RAISE EXCEPTION 'OPS_A2_READ_ACCOUNT_RECONSTRUCTION_INVALID'; END IF;
 END LOOP;
 -- Every source command in the requested scope must have an authentic
 -- immutable seal, audit, original nonce and exactly two matching ledger legs.
 FOR command_record IN SELECT id,payload_contract_version
  FROM hft.stock_command
 WHERE legal_entity_id=q->>'legalEntityId'
  AND site_id=q->>'siteId'
  AND warehouse_id=q->>'warehouseId'
 LOOP
  IF command_record.payload_contract_version='HFT-R1-OPS-A-P2-VERSIONED-POST-V2-PROPOSED'
  THEN PERFORM hft.ops_a2_assert_command_seal_v2(command_record.id);
  ELSE PERFORM hft.assert_command_seal_v1(command_record.id);
  END IF;
 END LOOP;
 IF q->>'intent'='MOVEMENTS' THEN
  -- Scope via immutable COMMAND; LEFT JOIN preserves the legitimate EXTERNAL
  -- debit leg. Account history comes from the ENTRY, never current versions.
  FOR c IN
   SELECT e.id AS entry_id,e.command_id AS command_uuid,
    e.account_id,e.account_before_version,e.account_after_version,
    e.qty_delta_micro,e.bucket AS account_kind,
    cmd.legal_entity_id,cmd.site_id,cmd.warehouse_id,cmd.item_code,
    e.product_version_code,
    COALESCE(a.location_key,cmd.location_id) AS location_key,
    COALESCE(a.condition,'GOOD') AS condition,
    COALESCE(a.serial_key,COALESCE(e.serial_no,'')) AS serial_key,
    COALESCE(a.batch_key,COALESCE(e.batch_no,'')) AS batch_key,
    COALESCE(a.custodian_employee_id,COALESCE(e.employee_id,'')) AS custodian_employee_id,
    audit.canonical_sha256
   FROM hft.stock_entry AS e
   JOIN hft.stock_command AS cmd ON cmd.id=e.command_id
   LEFT JOIN hft.stock_account AS a ON a.id=e.account_id
   JOIN hft.audit_outbox AS audit ON audit.command_id=cmd.id
   WHERE cmd.legal_entity_id=q->>'legalEntityId'
    AND cmd.site_id=q->>'siteId' AND cmd.warehouse_id=q->>'warehouseId'
    AND (q->>'itemCode'='' OR cmd.item_code=q->>'itemCode')
    AND (q->>'productVersion'='' OR e.product_version_code=q->>'productVersion')
    AND (q->>'leafLocationId'='' OR
      COALESCE(a.location_key,cmd.location_id)=q->>'leafLocationId')
    AND (q->>'employeeId'='' OR
      COALESCE(a.custodian_employee_id,COALESCE(e.employee_id,''))=q->>'employeeId')
   ORDER BY e.id LIMIT (q->>'limit')::integer+1
  LOOP
   IF c.account_kind='EXTERNAL' AND
      (c.account_id IS NOT NULL OR c.account_before_version IS NOT NULL
       OR c.account_after_version IS NOT NULL)
   THEN RAISE EXCEPTION 'OPS_A2_EXTERNAL_LEDGER_OWNERSHIP_INVALID'; END IF;
   rows:=rows||pg_catalog.jsonb_build_array(pg_catalog.jsonb_build_object(
    'legalEntityId',c.legal_entity_id,'siteId',c.site_id,
    'warehouseId',c.warehouse_id,'itemCode',c.item_code,
    'productVersion',c.product_version_code,'leafLocationId',c.location_key,
    'accountKind',c.account_kind,'condition',c.condition,
    'serialNo',c.serial_key,'batchNo',c.batch_key,
    'employeeId',c.custodian_employee_id,
    'quantity',hft.format_signed_micro_v2(c.qty_delta_micro),
    'accountVersion',COALESCE(c.account_after_version,0),
    'accountBeforeVersion',c.account_before_version,
    'accountAfterVersion',c.account_after_version,
    'commandUuid',c.command_uuid::text,'entryId',c.entry_id::text,
    'movementId','ENTRY-'||c.entry_id::text,
    'auditSha256',c.canonical_sha256,
    'humanAcknowledgement','NOT_APPLICABLE'));
  END LOOP;
 ELSIF q->>'intent'='CUSTODY' THEN
  -- One row per ORIGINAL ISSUE, never a latest-ACK inference on an
  -- aggregate CUSTODY account. Separate issue/fragment provenance survives.
  FOR c IN
   SELECT cu.issue_command_id,cu.legal_entity_id,issue.site_id,
    cu.warehouse_id,cu.item_code,cu.product_version_code,
    cu.location_id,cu.employee_id,cu.serial_no,cu.batch_no,
    cu.issued_micro-cu.returned_micro AS outstanding_micro,
    a.version AS account_version,ack.state AS ack_state,
    ack.signed_evidence_sha256 AS ack_evidence_sha256,
    fragment.fragment_id AS original_fragment_id,
    audit.canonical_sha256 AS source_audit,issue.command_id AS original_issue_id
   FROM hft.employee_custody AS cu
   JOIN hft.stock_command AS issue ON issue.id=cu.issue_command_id
   JOIN hft.posting_fragment AS fragment ON
    fragment.command_uuid=issue.id AND fragment.kind='ISSUE'
    AND fragment.legal_entity_id=cu.legal_entity_id
    AND fragment.employee_id=cu.employee_id
   JOIN hft.custody_ack_status_v1 AS ack
    ON ack.issue_command_uuid=cu.issue_command_id
    AND ack.legal_entity_id=cu.legal_entity_id
    AND ack.employee_id=cu.employee_id
   JOIN hft.audit_outbox AS audit ON audit.command_id=cu.issue_command_id
   JOIN hft.stock_account AS a
    ON a.legal_entity_id=cu.legal_entity_id
    AND a.site_id=issue.site_id AND a.warehouse_id=cu.warehouse_id
    AND a.item_code=cu.item_code
    AND a.product_version_code=cu.product_version_code
    AND a.location_key=cu.location_id
    AND a.account_kind='CUSTODY'
    AND a.custodian_employee_id=cu.employee_id
    AND a.serial_key=cu.serial_no AND a.batch_key=cu.batch_no
   WHERE cu.legal_entity_id=q->>'legalEntityId'
    AND issue.site_id=q->>'siteId'
    AND cu.warehouse_id=q->>'warehouseId'
    AND cu.employee_id=q->>'employeeId'
    AND cu.issued_micro>cu.returned_micro
    AND (q->>'itemCode'='' OR cu.item_code=q->>'itemCode')
    AND (q->>'productVersion'='' OR cu.product_version_code=q->>'productVersion')
    AND (q->>'leafLocationId'='' OR cu.location_id=q->>'leafLocationId')
   ORDER BY cu.issue_command_id LIMIT (q->>'limit')::integer+1
  LOOP
   IF c.ack_state NOT IN('ACK_PENDING','ACKNOWLEDGED','DISPUTED')
   THEN RAISE EXCEPTION 'OPS_A2_CUSTODY_ACK_STATE_INVALID'; END IF;
   rows:=rows||pg_catalog.jsonb_build_array(pg_catalog.jsonb_build_object(
    'legalEntityId',c.legal_entity_id,'siteId',c.site_id,
    'warehouseId',c.warehouse_id,'itemCode',c.item_code,
    'productVersion',c.product_version_code,'leafLocationId',c.location_id,
    'accountKind','CUSTODY','condition','GOOD',
    'serialNo',c.serial_no,'batchNo',c.batch_no,'employeeId',c.employee_id,
    'quantity',hft.format_signed_micro_v2(c.outstanding_micro),
    'accountVersion',c.account_version,
    'movementId','ISSUE-'||c.issue_command_id::text,
    'originalIssueId',c.original_issue_id,
    'originalFragmentId',c.original_fragment_id,
    'ackEvidenceSha256',COALESCE(c.ack_evidence_sha256,''),
    'auditSha256',c.source_audit,'humanAcknowledgement',c.ack_state));
  END LOOP;
 ELSE
  FOR c IN
   SELECT a.*,COALESCE(
    (SELECT audit.canonical_sha256 FROM hft.stock_entry e
     JOIN hft.audit_outbox audit ON audit.command_id=e.command_id
     WHERE e.account_id=a.id ORDER BY e.id DESC LIMIT 1),
    (SELECT receipt.source_evidence_sha256
     FROM hft.ops_a2_account_provision_receipt AS receipt
     WHERE receipt.account_id=a.id),
    repeat('0',64)) AS source_audit
   FROM hft.stock_account a
   WHERE a.legal_entity_id=q->>'legalEntityId'
    AND a.site_id=q->>'siteId' AND a.warehouse_id=q->>'warehouseId'
    AND (q->>'itemCode'='' OR a.item_code=q->>'itemCode')
    AND (q->>'productVersion'='' OR a.product_version_code=q->>'productVersion')
    AND (q->>'leafLocationId'='' OR a.location_key=q->>'leafLocationId')
    AND (q->>'employeeId'='' OR a.custodian_employee_id=q->>'employeeId')
    AND (q->>'intent'<>'CUSTODY' OR
      a.account_kind='CUSTODY' AND a.custodian_employee_id=q->>'employeeId')
   ORDER BY a.item_code,a.product_version_code,a.location_key,a.id
   LIMIT (q->>'limit')::integer+1
  LOOP
   IF c.qty_micro=0 AND c.version=0 AND NOT EXISTS(
    SELECT 1 FROM hft.ops_a2_account_provision_receipt AS receipt
    JOIN hft.ops_a2_account_provision_order AS approved
     ON approved.order_id=receipt.order_id
    WHERE receipt.account_id=c.id
     AND approved.account_id=c.id
     AND approved.legal_entity_id=c.legal_entity_id
     AND approved.site_id=c.site_id
     AND approved.warehouse_id=c.warehouse_id
     AND approved.item_code=c.item_code
     AND approved.product_version_code=c.product_version_code
     AND approved.leaf_location_id=c.location_key
     AND approved.account_kind=c.account_kind
     AND approved.condition=c.condition
     AND approved.serial_no=c.serial_key AND approved.batch_no=c.batch_key
     AND approved.custodian_employee_id=c.custodian_employee_id)
   THEN RAISE EXCEPTION 'OPS_A2_UNATTESTED_ZERO_OPENING_ACCOUNT'; END IF;
   ack:='NOT_APPLICABLE';
   rows:=rows||pg_catalog.jsonb_build_array(pg_catalog.jsonb_build_object(
    'legalEntityId',c.legal_entity_id,'siteId',c.site_id,
    'warehouseId',c.warehouse_id,'itemCode',c.item_code,
    'productVersion',c.product_version_code,
    'leafLocationId',c.location_key,'accountKind',c.account_kind,
    'condition',c.condition,'serialNo',c.serial_key,'batchNo',c.batch_key,
    'employeeId',c.custodian_employee_id,
    'quantity',hft.format_signed_micro_v2(c.qty_micro),
    'accountVersion',c.version,'movementId','ACCOUNT-'||c.id::text,
    'auditSha256',c.source_audit,'humanAcknowledgement',ack));
  END LOOP;
 END IF;
 IF pg_catalog.jsonb_array_length(rows)>(q->>'limit')::integer
 THEN RAISE EXCEPTION 'OPS_A2_READ_UNQUALIFIED_MULTI_PAGE_SNAPSHOT'; END IF;
 SELECT generation INTO scope_generation FROM hft.posting_policy_epoch
 WHERE legal_entity_id=q->>'legalEntityId'
 AND site_id=q->>'siteId' AND warehouse_id=q->>'warehouseId';
 IF scope_generation IS NULL THEN RAISE EXCEPTION 'OPS_A2_READ_POLICY_EPOCH_MISSING'; END IF;
 RETURN pg_catalog.jsonb_build_object(
  'state','AUTHORITATIVE_VERSIONED_READ',
  'versionAuthority','OPS_A2_VERSION_AWARE_V2',
  'intent',q->>'intent','sourceEpoch','POLICY-'||scope_generation::text,
  'nextCursor','','durable',true,'synthetic',false,'auditVerified',true,
  'rows',rows);
END $old_projection$
 THEN RAISE EXCEPTION 'HF116_PROJECTION_ORIGINAL_PIN_DRIFT'; END IF;
 fn:=pg_get_functiondef('hft.ops_a2_read_authoritative_v2(jsonb,jsonb)'::regprocedure);
 EXECUTE replace(fn,$old_projection_body$
DECLARE actor text;scope_count bigint;reconstructed bigint;
 a record;c record;row jsonb;rows jsonb:='[]'::jsonb;
 latest_audit text;last_move text;ack text;source_epoch text;
 digest_input text;command_record record;scope_generation bigint;
BEGIN
 IF pg_catalog.current_setting('transaction_read_only')<>'on'
 THEN RAISE EXCEPTION 'OPS_A2_READ_ONLY_TRANSACTION_REQUIRED'; END IF;
 actor:=hft.ops_a2_verify_readproof_v2(q,proof);
 IF q->>'intent'='CUSTODY' THEN
  PERFORM hft.ops_a2_assert_outstanding_custody_census_v3(q);
 END IF;
 -- True original immutable account reconstruction precedes every response.
 FOR a IN SELECT id,qty_micro,version FROM hft.stock_account
  WHERE legal_entity_id=q->>'legalEntityId' AND site_id=q->>'siteId'
   AND warehouse_id=q->>'warehouseId'
 LOOP
  SELECT COALESCE(sum(qty_delta_micro),0),
    COALESCE(count(*),0)
  INTO reconstructed,scope_count FROM hft.stock_entry
  WHERE account_id=a.id;
  IF a.qty_micro<>reconstructed OR a.version<>scope_count
  THEN RAISE EXCEPTION 'OPS_A2_READ_ACCOUNT_RECONSTRUCTION_INVALID'; END IF;
 END LOOP;
 -- Every source command in the requested scope must have an authentic
 -- immutable seal, audit, original nonce and exactly two matching ledger legs.
 FOR command_record IN SELECT id,payload_contract_version
  FROM hft.stock_command
 WHERE legal_entity_id=q->>'legalEntityId'
  AND site_id=q->>'siteId'
  AND warehouse_id=q->>'warehouseId'
 LOOP
  IF command_record.payload_contract_version='HFT-R1-OPS-A-P2-VERSIONED-POST-V2-PROPOSED'
  THEN PERFORM hft.ops_a2_assert_command_seal_v2(command_record.id);
  ELSE PERFORM hft.assert_command_seal_v1(command_record.id);
  END IF;
 END LOOP;
 IF q->>'intent'='MOVEMENTS' THEN
  -- Scope via immutable COMMAND; LEFT JOIN preserves the legitimate EXTERNAL
  -- debit leg. Account history comes from the ENTRY, never current versions.
  FOR c IN
   SELECT e.id AS entry_id,e.command_id AS command_uuid,
    e.account_id,e.account_before_version,e.account_after_version,
    e.qty_delta_micro,e.bucket AS account_kind,
    cmd.legal_entity_id,cmd.site_id,cmd.warehouse_id,cmd.item_code,
    e.product_version_code,
    COALESCE(a.location_key,cmd.location_id) AS location_key,
    COALESCE(a.condition,'GOOD') AS condition,
    COALESCE(a.serial_key,COALESCE(e.serial_no,'')) AS serial_key,
    COALESCE(a.batch_key,COALESCE(e.batch_no,'')) AS batch_key,
    COALESCE(a.custodian_employee_id,COALESCE(e.employee_id,'')) AS custodian_employee_id,
    audit.canonical_sha256
   FROM hft.stock_entry AS e
   JOIN hft.stock_command AS cmd ON cmd.id=e.command_id
   LEFT JOIN hft.stock_account AS a ON a.id=e.account_id
   JOIN hft.audit_outbox AS audit ON audit.command_id=cmd.id
   WHERE cmd.legal_entity_id=q->>'legalEntityId'
    AND cmd.site_id=q->>'siteId' AND cmd.warehouse_id=q->>'warehouseId'
    AND (q->>'itemCode'='' OR cmd.item_code=q->>'itemCode')
    AND (q->>'productVersion'='' OR e.product_version_code=q->>'productVersion')
    AND (q->>'leafLocationId'='' OR
      COALESCE(a.location_key,cmd.location_id)=q->>'leafLocationId')
    AND (q->>'employeeId'='' OR
      COALESCE(a.custodian_employee_id,COALESCE(e.employee_id,''))=q->>'employeeId')
   ORDER BY e.id LIMIT (q->>'limit')::integer+1
  LOOP
   IF c.account_kind='EXTERNAL' AND
      (c.account_id IS NOT NULL OR c.account_before_version IS NOT NULL
       OR c.account_after_version IS NOT NULL)
   THEN RAISE EXCEPTION 'OPS_A2_EXTERNAL_LEDGER_OWNERSHIP_INVALID'; END IF;
   rows:=rows||pg_catalog.jsonb_build_array(pg_catalog.jsonb_build_object(
    'legalEntityId',c.legal_entity_id,'siteId',c.site_id,
    'warehouseId',c.warehouse_id,'itemCode',c.item_code,
    'productVersion',c.product_version_code,'leafLocationId',c.location_key,
    'accountKind',c.account_kind,'condition',c.condition,
    'serialNo',c.serial_key,'batchNo',c.batch_key,
    'employeeId',c.custodian_employee_id,
    'quantity',hft.format_signed_micro_v2(c.qty_delta_micro),
    'accountVersion',COALESCE(c.account_after_version,0),
    'accountBeforeVersion',c.account_before_version,
    'accountAfterVersion',c.account_after_version,
    'commandUuid',c.command_uuid::text,'entryId',c.entry_id::text,
    'movementId','ENTRY-'||c.entry_id::text,
    'auditSha256',c.canonical_sha256,
    'humanAcknowledgement','NOT_APPLICABLE'));
  END LOOP;
 ELSIF q->>'intent'='CUSTODY' THEN
  -- One row per ORIGINAL ISSUE, never a latest-ACK inference on an
  -- aggregate CUSTODY account. Separate issue/fragment provenance survives.
  FOR c IN
   SELECT cu.issue_command_id,cu.legal_entity_id,issue.site_id,
    cu.warehouse_id,cu.item_code,cu.product_version_code,
    cu.location_id,cu.employee_id,cu.serial_no,cu.batch_no,
    cu.issued_micro-cu.returned_micro AS outstanding_micro,
    a.version AS account_version,ack.state AS ack_state,
    ack.signed_evidence_sha256 AS ack_evidence_sha256,
    fragment.fragment_id AS original_fragment_id,
    audit.canonical_sha256 AS source_audit,issue.command_id AS original_issue_id
   FROM hft.employee_custody AS cu
   JOIN hft.stock_command AS issue ON issue.id=cu.issue_command_id
   JOIN hft.posting_fragment AS fragment ON
    fragment.command_uuid=issue.id AND fragment.kind='ISSUE'
    AND fragment.legal_entity_id=cu.legal_entity_id
    AND fragment.employee_id=cu.employee_id
   JOIN hft.custody_ack_status_v1 AS ack
    ON ack.issue_command_uuid=cu.issue_command_id
    AND ack.legal_entity_id=cu.legal_entity_id
    AND ack.employee_id=cu.employee_id
   JOIN hft.audit_outbox AS audit ON audit.command_id=cu.issue_command_id
   JOIN hft.stock_account AS a
    ON a.legal_entity_id=cu.legal_entity_id
    AND a.site_id=issue.site_id AND a.warehouse_id=cu.warehouse_id
    AND a.item_code=cu.item_code
    AND a.product_version_code=cu.product_version_code
    AND a.location_key=cu.location_id
    AND a.account_kind='CUSTODY'
    AND a.custodian_employee_id=cu.employee_id
    AND a.serial_key=cu.serial_no AND a.batch_key=cu.batch_no
   WHERE cu.legal_entity_id=q->>'legalEntityId'
    AND issue.site_id=q->>'siteId'
    AND cu.warehouse_id=q->>'warehouseId'
    AND cu.employee_id=q->>'employeeId'
    AND cu.issued_micro>cu.returned_micro
    AND (q->>'itemCode'='' OR cu.item_code=q->>'itemCode')
    AND (q->>'productVersion'='' OR cu.product_version_code=q->>'productVersion')
    AND (q->>'leafLocationId'='' OR cu.location_id=q->>'leafLocationId')
   ORDER BY cu.issue_command_id LIMIT (q->>'limit')::integer+1
  LOOP
   IF c.ack_state NOT IN('ACK_PENDING','ACKNOWLEDGED','DISPUTED')
   THEN RAISE EXCEPTION 'OPS_A2_CUSTODY_ACK_STATE_INVALID'; END IF;
   rows:=rows||pg_catalog.jsonb_build_array(pg_catalog.jsonb_build_object(
    'legalEntityId',c.legal_entity_id,'siteId',c.site_id,
    'warehouseId',c.warehouse_id,'itemCode',c.item_code,
    'productVersion',c.product_version_code,'leafLocationId',c.location_id,
    'accountKind','CUSTODY','condition','GOOD',
    'serialNo',c.serial_no,'batchNo',c.batch_no,'employeeId',c.employee_id,
    'quantity',hft.format_signed_micro_v2(c.outstanding_micro),
    'accountVersion',c.account_version,
    'movementId','ISSUE-'||c.issue_command_id::text,
    'originalIssueId',c.original_issue_id,
    'originalFragmentId',c.original_fragment_id,
    'ackEvidenceSha256',COALESCE(c.ack_evidence_sha256,''),
    'auditSha256',c.source_audit,'humanAcknowledgement',c.ack_state));
  END LOOP;
 ELSE
  FOR c IN
   SELECT a.*,COALESCE(
    (SELECT audit.canonical_sha256 FROM hft.stock_entry e
     JOIN hft.audit_outbox audit ON audit.command_id=e.command_id
     WHERE e.account_id=a.id ORDER BY e.id DESC LIMIT 1),
    (SELECT receipt.source_evidence_sha256
     FROM hft.ops_a2_account_provision_receipt AS receipt
     WHERE receipt.account_id=a.id),
    repeat('0',64)) AS source_audit
   FROM hft.stock_account a
   WHERE a.legal_entity_id=q->>'legalEntityId'
    AND a.site_id=q->>'siteId' AND a.warehouse_id=q->>'warehouseId'
    AND (q->>'itemCode'='' OR a.item_code=q->>'itemCode')
    AND (q->>'productVersion'='' OR a.product_version_code=q->>'productVersion')
    AND (q->>'leafLocationId'='' OR a.location_key=q->>'leafLocationId')
    AND (q->>'employeeId'='' OR a.custodian_employee_id=q->>'employeeId')
    AND (q->>'intent'<>'CUSTODY' OR
      a.account_kind='CUSTODY' AND a.custodian_employee_id=q->>'employeeId')
   ORDER BY a.item_code,a.product_version_code,a.location_key,a.id
   LIMIT (q->>'limit')::integer+1
  LOOP
   IF c.qty_micro=0 AND c.version=0 AND NOT EXISTS(
    SELECT 1 FROM hft.ops_a2_account_provision_receipt AS receipt
    JOIN hft.ops_a2_account_provision_order AS approved
     ON approved.order_id=receipt.order_id
    WHERE receipt.account_id=c.id
     AND approved.account_id=c.id
     AND approved.legal_entity_id=c.legal_entity_id
     AND approved.site_id=c.site_id
     AND approved.warehouse_id=c.warehouse_id
     AND approved.item_code=c.item_code
     AND approved.product_version_code=c.product_version_code
     AND approved.leaf_location_id=c.location_key
     AND approved.account_kind=c.account_kind
     AND approved.condition=c.condition
     AND approved.serial_no=c.serial_key AND approved.batch_no=c.batch_key
     AND approved.custodian_employee_id=c.custodian_employee_id)
   THEN RAISE EXCEPTION 'OPS_A2_UNATTESTED_ZERO_OPENING_ACCOUNT'; END IF;
   ack:='NOT_APPLICABLE';
   rows:=rows||pg_catalog.jsonb_build_array(pg_catalog.jsonb_build_object(
    'legalEntityId',c.legal_entity_id,'siteId',c.site_id,
    'warehouseId',c.warehouse_id,'itemCode',c.item_code,
    'productVersion',c.product_version_code,
    'leafLocationId',c.location_key,'accountKind',c.account_kind,
    'condition',c.condition,'serialNo',c.serial_key,'batchNo',c.batch_key,
    'employeeId',c.custodian_employee_id,
    'quantity',hft.format_signed_micro_v2(c.qty_micro),
    'accountVersion',c.version,'movementId','ACCOUNT-'||c.id::text,
    'auditSha256',c.source_audit,'humanAcknowledgement',ack));
  END LOOP;
 END IF;
 IF pg_catalog.jsonb_array_length(rows)>(q->>'limit')::integer
 THEN RAISE EXCEPTION 'OPS_A2_READ_UNQUALIFIED_MULTI_PAGE_SNAPSHOT'; END IF;
 SELECT generation INTO scope_generation FROM hft.posting_policy_epoch
 WHERE legal_entity_id=q->>'legalEntityId'
 AND site_id=q->>'siteId' AND warehouse_id=q->>'warehouseId';
 IF scope_generation IS NULL THEN RAISE EXCEPTION 'OPS_A2_READ_POLICY_EPOCH_MISSING'; END IF;
 RETURN pg_catalog.jsonb_build_object(
  'state','AUTHORITATIVE_VERSIONED_READ',
  'versionAuthority','OPS_A2_VERSION_AWARE_V2',
  'intent',q->>'intent','sourceEpoch','POLICY-'||scope_generation::text,
  'nextCursor','','durable',true,'synthetic',false,'auditVerified',true,
  'rows',rows);
END $old_projection_body$,$fixed_projection_body$
DECLARE actor text;scope_count bigint;reconstructed bigint;
 account_check record;c record;row jsonb;rows jsonb:='[]'::jsonb;
 latest_audit text;last_move text;ack text;source_epoch text;
 digest_input text;command_record record;scope_generation bigint;
BEGIN
 IF pg_catalog.current_setting('transaction_read_only')<>'on'
 THEN RAISE EXCEPTION 'OPS_A2_READ_ONLY_TRANSACTION_REQUIRED'; END IF;
 actor:=hft.ops_a2_verify_readproof_v2(q,proof);
 IF q->>'intent'='CUSTODY' THEN
  PERFORM hft.ops_a2_assert_outstanding_custody_census_v3(q);
 END IF;
 -- True original immutable account reconstruction precedes every response.
 FOR account_check IN SELECT id,qty_micro,version FROM hft.stock_account
  WHERE legal_entity_id=q->>'legalEntityId' AND site_id=q->>'siteId'
   AND warehouse_id=q->>'warehouseId'
 LOOP
  SELECT COALESCE(sum(qty_delta_micro),0),
    COALESCE(count(*),0)
  INTO reconstructed,scope_count FROM hft.stock_entry
  WHERE account_id=account_check.id;
  IF account_check.qty_micro<>reconstructed OR account_check.version<>scope_count
  THEN RAISE EXCEPTION 'OPS_A2_READ_ACCOUNT_RECONSTRUCTION_INVALID'; END IF;
 END LOOP;
 -- Every source command in the requested scope must have an authentic
 -- immutable seal, audit, original nonce and exactly two matching ledger legs.
 FOR command_record IN SELECT id,payload_contract_version
  FROM hft.stock_command
 WHERE legal_entity_id=q->>'legalEntityId'
  AND site_id=q->>'siteId'
  AND warehouse_id=q->>'warehouseId'
 LOOP
  IF command_record.payload_contract_version='HFT-R1-OPS-A-P2-VERSIONED-POST-V2-PROPOSED'
  THEN PERFORM hft.ops_a2_assert_command_seal_v2(command_record.id);
  ELSE PERFORM hft.assert_command_seal_v1(command_record.id);
  END IF;
 END LOOP;
 IF q->>'intent'='MOVEMENTS' THEN
  -- Scope via immutable COMMAND; LEFT JOIN preserves the legitimate EXTERNAL
  -- debit leg. Account history comes from the ENTRY, never current versions.
  FOR c IN
   SELECT e.id AS entry_id,e.command_id AS command_uuid,
    e.account_id,e.account_before_version,e.account_after_version,
    e.qty_delta_micro,e.bucket AS account_kind,
    cmd.legal_entity_id,cmd.site_id,cmd.warehouse_id,cmd.item_code,
    e.product_version_code,
    COALESCE(a.location_key,cmd.location_id) AS location_key,
    COALESCE(a.condition,'GOOD') AS condition,
    COALESCE(a.serial_key,COALESCE(e.serial_no,'')) AS serial_key,
    COALESCE(a.batch_key,COALESCE(e.batch_no,'')) AS batch_key,
    COALESCE(a.custodian_employee_id,COALESCE(e.employee_id,'')) AS custodian_employee_id,
    audit.canonical_sha256
   FROM hft.stock_entry AS e
   JOIN hft.stock_command AS cmd ON cmd.id=e.command_id
   LEFT JOIN hft.stock_account AS a ON a.id=e.account_id
   JOIN hft.audit_outbox AS audit ON audit.command_id=cmd.id
   WHERE cmd.legal_entity_id=q->>'legalEntityId'
    AND cmd.site_id=q->>'siteId' AND cmd.warehouse_id=q->>'warehouseId'
    AND (q->>'itemCode'='' OR cmd.item_code=q->>'itemCode')
    AND (q->>'productVersion'='' OR e.product_version_code=q->>'productVersion')
    AND (q->>'leafLocationId'='' OR
      COALESCE(a.location_key,cmd.location_id)=q->>'leafLocationId')
    AND (q->>'employeeId'='' OR
      COALESCE(a.custodian_employee_id,COALESCE(e.employee_id,''))=q->>'employeeId')
   ORDER BY e.id LIMIT (q->>'limit')::integer+1
  LOOP
   IF c.account_kind='EXTERNAL' AND
      (c.account_id IS NOT NULL OR c.account_before_version IS NOT NULL
       OR c.account_after_version IS NOT NULL)
   THEN RAISE EXCEPTION 'OPS_A2_EXTERNAL_LEDGER_OWNERSHIP_INVALID'; END IF;
   rows:=rows||pg_catalog.jsonb_build_array(pg_catalog.jsonb_build_object(
    'legalEntityId',c.legal_entity_id,'siteId',c.site_id,
    'warehouseId',c.warehouse_id,'itemCode',c.item_code,
    'productVersion',c.product_version_code,'leafLocationId',c.location_key,
    'accountKind',c.account_kind,'condition',c.condition,
    'serialNo',c.serial_key,'batchNo',c.batch_key,
    'employeeId',c.custodian_employee_id,
    'quantity',hft.format_signed_micro_v2(c.qty_delta_micro),
    'accountVersion',COALESCE(c.account_after_version,0),
    'accountBeforeVersion',c.account_before_version,
    'accountAfterVersion',c.account_after_version,
    'commandUuid',c.command_uuid::text,'entryId',c.entry_id::text,
    'movementId','ENTRY-'||c.entry_id::text,
    'auditSha256',c.canonical_sha256,
    'humanAcknowledgement','NOT_APPLICABLE'));
  END LOOP;
 ELSIF q->>'intent'='CUSTODY' THEN
  -- One row per ORIGINAL ISSUE, never a latest-ACK inference on an
  -- aggregate CUSTODY account. Separate issue/fragment provenance survives.
  FOR c IN
   SELECT cu.issue_command_id,cu.legal_entity_id,issue.site_id,
    cu.warehouse_id,cu.item_code,cu.product_version_code,
    cu.location_id,cu.employee_id,cu.serial_no,cu.batch_no,
    cu.issued_micro-cu.returned_micro AS outstanding_micro,
    a.version AS account_version,ack.state AS ack_state,
    ack.signed_evidence_sha256 AS ack_evidence_sha256,
    fragment.fragment_id AS original_fragment_id,
    audit.canonical_sha256 AS source_audit,issue.command_id AS original_issue_id
   FROM hft.employee_custody AS cu
   JOIN hft.stock_command AS issue ON issue.id=cu.issue_command_id
   JOIN hft.posting_fragment AS fragment ON
    fragment.command_uuid=issue.id AND fragment.kind='ISSUE'
    AND fragment.legal_entity_id=cu.legal_entity_id
    AND fragment.employee_id=cu.employee_id
   JOIN hft.custody_ack_status_v1 AS ack
    ON ack.issue_command_uuid=cu.issue_command_id
    AND ack.legal_entity_id=cu.legal_entity_id
    AND ack.employee_id=cu.employee_id
   JOIN hft.audit_outbox AS audit ON audit.command_id=cu.issue_command_id
   JOIN hft.stock_account AS a
    ON a.legal_entity_id=cu.legal_entity_id
    AND a.site_id=issue.site_id AND a.warehouse_id=cu.warehouse_id
    AND a.item_code=cu.item_code
    AND a.product_version_code=cu.product_version_code
    AND a.location_key=cu.location_id
    AND a.account_kind='CUSTODY'
    AND a.custodian_employee_id=cu.employee_id
    AND a.serial_key=cu.serial_no AND a.batch_key=cu.batch_no
   WHERE cu.legal_entity_id=q->>'legalEntityId'
    AND issue.site_id=q->>'siteId'
    AND cu.warehouse_id=q->>'warehouseId'
    AND cu.employee_id=q->>'employeeId'
    AND cu.issued_micro>cu.returned_micro
    AND (q->>'itemCode'='' OR cu.item_code=q->>'itemCode')
    AND (q->>'productVersion'='' OR cu.product_version_code=q->>'productVersion')
    AND (q->>'leafLocationId'='' OR cu.location_id=q->>'leafLocationId')
   ORDER BY cu.issue_command_id LIMIT (q->>'limit')::integer+1
  LOOP
   IF c.ack_state NOT IN('ACK_PENDING','ACKNOWLEDGED','DISPUTED')
   THEN RAISE EXCEPTION 'OPS_A2_CUSTODY_ACK_STATE_INVALID'; END IF;
   rows:=rows||pg_catalog.jsonb_build_array(pg_catalog.jsonb_build_object(
    'legalEntityId',c.legal_entity_id,'siteId',c.site_id,
    'warehouseId',c.warehouse_id,'itemCode',c.item_code,
    'productVersion',c.product_version_code,'leafLocationId',c.location_id,
    'accountKind','CUSTODY','condition','GOOD',
    'serialNo',c.serial_no,'batchNo',c.batch_no,'employeeId',c.employee_id,
    'quantity',hft.format_signed_micro_v2(c.outstanding_micro),
    'accountVersion',c.account_version,
    'movementId','ISSUE-'||c.issue_command_id::text,
    'originalIssueId',c.original_issue_id,
    'originalFragmentId',c.original_fragment_id,
    'ackEvidenceSha256',COALESCE(c.ack_evidence_sha256,''),
    'auditSha256',c.source_audit,'humanAcknowledgement',c.ack_state));
  END LOOP;
 ELSE
  FOR c IN
   SELECT a.*,COALESCE(
    (SELECT audit.canonical_sha256 FROM hft.stock_entry e
     JOIN hft.audit_outbox audit ON audit.command_id=e.command_id
     WHERE e.account_id=a.id ORDER BY e.id DESC LIMIT 1),
    (SELECT receipt.source_evidence_sha256
     FROM hft.ops_a2_account_provision_receipt AS receipt
     WHERE receipt.account_id=a.id),
    repeat('0',64)) AS source_audit
   FROM hft.stock_account a
   WHERE a.legal_entity_id=q->>'legalEntityId'
    AND a.site_id=q->>'siteId' AND a.warehouse_id=q->>'warehouseId'
    AND (q->>'itemCode'='' OR a.item_code=q->>'itemCode')
    AND (q->>'productVersion'='' OR a.product_version_code=q->>'productVersion')
    AND (q->>'leafLocationId'='' OR a.location_key=q->>'leafLocationId')
    AND (q->>'employeeId'='' OR a.custodian_employee_id=q->>'employeeId')
    AND (q->>'intent'<>'CUSTODY' OR
      a.account_kind='CUSTODY' AND a.custodian_employee_id=q->>'employeeId')
   ORDER BY a.item_code,a.product_version_code,a.location_key,a.id
   LIMIT (q->>'limit')::integer+1
  LOOP
   IF c.qty_micro=0 AND c.version=0 AND NOT EXISTS(
    SELECT 1 FROM hft.ops_a2_account_provision_receipt AS receipt
    JOIN hft.ops_a2_account_provision_order AS approved
     ON approved.order_id=receipt.order_id
    WHERE receipt.account_id=c.id
     AND approved.account_id=c.id
     AND approved.legal_entity_id=c.legal_entity_id
     AND approved.site_id=c.site_id
     AND approved.warehouse_id=c.warehouse_id
     AND approved.item_code=c.item_code
     AND approved.product_version_code=c.product_version_code
     AND approved.leaf_location_id=c.location_key
     AND approved.account_kind=c.account_kind
     AND approved.condition=c.condition
     AND approved.serial_no=c.serial_key AND approved.batch_no=c.batch_key
     AND approved.custodian_employee_id=c.custodian_employee_id)
   THEN RAISE EXCEPTION 'OPS_A2_UNATTESTED_ZERO_OPENING_ACCOUNT'; END IF;
   ack:='NOT_APPLICABLE';
   rows:=rows||pg_catalog.jsonb_build_array(pg_catalog.jsonb_build_object(
    'legalEntityId',c.legal_entity_id,'siteId',c.site_id,
    'warehouseId',c.warehouse_id,'itemCode',c.item_code,
    'productVersion',c.product_version_code,
    'leafLocationId',c.location_key,'accountKind',c.account_kind,
    'condition',c.condition,'serialNo',c.serial_key,'batchNo',c.batch_key,
    'employeeId',c.custodian_employee_id,
    'quantity',hft.format_signed_micro_v2(c.qty_micro),
    'accountVersion',c.version,'movementId','ACCOUNT-'||c.id::text,
    'auditSha256',c.source_audit,'humanAcknowledgement',ack));
  END LOOP;
 END IF;
 IF pg_catalog.jsonb_array_length(rows)>(q->>'limit')::integer
 THEN RAISE EXCEPTION 'OPS_A2_READ_UNQUALIFIED_MULTI_PAGE_SNAPSHOT'; END IF;
 SELECT generation INTO scope_generation FROM hft.posting_policy_epoch
 WHERE legal_entity_id=q->>'legalEntityId'
 AND site_id=q->>'siteId' AND warehouse_id=q->>'warehouseId';
 IF scope_generation IS NULL THEN RAISE EXCEPTION 'OPS_A2_READ_POLICY_EPOCH_MISSING'; END IF;
 RETURN pg_catalog.jsonb_build_object(
  'state','AUTHORITATIVE_VERSIONED_READ',
  'versionAuthority','OPS_A2_VERSION_AWARE_V2',
  'intent',q->>'intent','sourceEpoch','POLICY-'||scope_generation::text,
  'nextCursor','','durable',true,'synthetic',false,'auditVerified',true,
  'rows',rows);
END $fixed_projection_body$);
 IF (SELECT prosrc FROM pg_proc WHERE oid='hft.ops_a2_read_authoritative_v2(jsonb,jsonb)'::regprocedure) IS DISTINCT FROM $fixed_projection$
DECLARE actor text;scope_count bigint;reconstructed bigint;
 account_check record;c record;row jsonb;rows jsonb:='[]'::jsonb;
 latest_audit text;last_move text;ack text;source_epoch text;
 digest_input text;command_record record;scope_generation bigint;
BEGIN
 IF pg_catalog.current_setting('transaction_read_only')<>'on'
 THEN RAISE EXCEPTION 'OPS_A2_READ_ONLY_TRANSACTION_REQUIRED'; END IF;
 actor:=hft.ops_a2_verify_readproof_v2(q,proof);
 IF q->>'intent'='CUSTODY' THEN
  PERFORM hft.ops_a2_assert_outstanding_custody_census_v3(q);
 END IF;
 -- True original immutable account reconstruction precedes every response.
 FOR account_check IN SELECT id,qty_micro,version FROM hft.stock_account
  WHERE legal_entity_id=q->>'legalEntityId' AND site_id=q->>'siteId'
   AND warehouse_id=q->>'warehouseId'
 LOOP
  SELECT COALESCE(sum(qty_delta_micro),0),
    COALESCE(count(*),0)
  INTO reconstructed,scope_count FROM hft.stock_entry
  WHERE account_id=account_check.id;
  IF account_check.qty_micro<>reconstructed OR account_check.version<>scope_count
  THEN RAISE EXCEPTION 'OPS_A2_READ_ACCOUNT_RECONSTRUCTION_INVALID'; END IF;
 END LOOP;
 -- Every source command in the requested scope must have an authentic
 -- immutable seal, audit, original nonce and exactly two matching ledger legs.
 FOR command_record IN SELECT id,payload_contract_version
  FROM hft.stock_command
 WHERE legal_entity_id=q->>'legalEntityId'
  AND site_id=q->>'siteId'
  AND warehouse_id=q->>'warehouseId'
 LOOP
  IF command_record.payload_contract_version='HFT-R1-OPS-A-P2-VERSIONED-POST-V2-PROPOSED'
  THEN PERFORM hft.ops_a2_assert_command_seal_v2(command_record.id);
  ELSE PERFORM hft.assert_command_seal_v1(command_record.id);
  END IF;
 END LOOP;
 IF q->>'intent'='MOVEMENTS' THEN
  -- Scope via immutable COMMAND; LEFT JOIN preserves the legitimate EXTERNAL
  -- debit leg. Account history comes from the ENTRY, never current versions.
  FOR c IN
   SELECT e.id AS entry_id,e.command_id AS command_uuid,
    e.account_id,e.account_before_version,e.account_after_version,
    e.qty_delta_micro,e.bucket AS account_kind,
    cmd.legal_entity_id,cmd.site_id,cmd.warehouse_id,cmd.item_code,
    e.product_version_code,
    COALESCE(a.location_key,cmd.location_id) AS location_key,
    COALESCE(a.condition,'GOOD') AS condition,
    COALESCE(a.serial_key,COALESCE(e.serial_no,'')) AS serial_key,
    COALESCE(a.batch_key,COALESCE(e.batch_no,'')) AS batch_key,
    COALESCE(a.custodian_employee_id,COALESCE(e.employee_id,'')) AS custodian_employee_id,
    audit.canonical_sha256
   FROM hft.stock_entry AS e
   JOIN hft.stock_command AS cmd ON cmd.id=e.command_id
   LEFT JOIN hft.stock_account AS a ON a.id=e.account_id
   JOIN hft.audit_outbox AS audit ON audit.command_id=cmd.id
   WHERE cmd.legal_entity_id=q->>'legalEntityId'
    AND cmd.site_id=q->>'siteId' AND cmd.warehouse_id=q->>'warehouseId'
    AND (q->>'itemCode'='' OR cmd.item_code=q->>'itemCode')
    AND (q->>'productVersion'='' OR e.product_version_code=q->>'productVersion')
    AND (q->>'leafLocationId'='' OR
      COALESCE(a.location_key,cmd.location_id)=q->>'leafLocationId')
    AND (q->>'employeeId'='' OR
      COALESCE(a.custodian_employee_id,COALESCE(e.employee_id,''))=q->>'employeeId')
   ORDER BY e.id LIMIT (q->>'limit')::integer+1
  LOOP
   IF c.account_kind='EXTERNAL' AND
      (c.account_id IS NOT NULL OR c.account_before_version IS NOT NULL
       OR c.account_after_version IS NOT NULL)
   THEN RAISE EXCEPTION 'OPS_A2_EXTERNAL_LEDGER_OWNERSHIP_INVALID'; END IF;
   rows:=rows||pg_catalog.jsonb_build_array(pg_catalog.jsonb_build_object(
    'legalEntityId',c.legal_entity_id,'siteId',c.site_id,
    'warehouseId',c.warehouse_id,'itemCode',c.item_code,
    'productVersion',c.product_version_code,'leafLocationId',c.location_key,
    'accountKind',c.account_kind,'condition',c.condition,
    'serialNo',c.serial_key,'batchNo',c.batch_key,
    'employeeId',c.custodian_employee_id,
    'quantity',hft.format_signed_micro_v2(c.qty_delta_micro),
    'accountVersion',COALESCE(c.account_after_version,0),
    'accountBeforeVersion',c.account_before_version,
    'accountAfterVersion',c.account_after_version,
    'commandUuid',c.command_uuid::text,'entryId',c.entry_id::text,
    'movementId','ENTRY-'||c.entry_id::text,
    'auditSha256',c.canonical_sha256,
    'humanAcknowledgement','NOT_APPLICABLE'));
  END LOOP;
 ELSIF q->>'intent'='CUSTODY' THEN
  -- One row per ORIGINAL ISSUE, never a latest-ACK inference on an
  -- aggregate CUSTODY account. Separate issue/fragment provenance survives.
  FOR c IN
   SELECT cu.issue_command_id,cu.legal_entity_id,issue.site_id,
    cu.warehouse_id,cu.item_code,cu.product_version_code,
    cu.location_id,cu.employee_id,cu.serial_no,cu.batch_no,
    cu.issued_micro-cu.returned_micro AS outstanding_micro,
    a.version AS account_version,ack.state AS ack_state,
    ack.signed_evidence_sha256 AS ack_evidence_sha256,
    fragment.fragment_id AS original_fragment_id,
    audit.canonical_sha256 AS source_audit,issue.command_id AS original_issue_id
   FROM hft.employee_custody AS cu
   JOIN hft.stock_command AS issue ON issue.id=cu.issue_command_id
   JOIN hft.posting_fragment AS fragment ON
    fragment.command_uuid=issue.id AND fragment.kind='ISSUE'
    AND fragment.legal_entity_id=cu.legal_entity_id
    AND fragment.employee_id=cu.employee_id
   JOIN hft.custody_ack_status_v1 AS ack
    ON ack.issue_command_uuid=cu.issue_command_id
    AND ack.legal_entity_id=cu.legal_entity_id
    AND ack.employee_id=cu.employee_id
   JOIN hft.audit_outbox AS audit ON audit.command_id=cu.issue_command_id
   JOIN hft.stock_account AS a
    ON a.legal_entity_id=cu.legal_entity_id
    AND a.site_id=issue.site_id AND a.warehouse_id=cu.warehouse_id
    AND a.item_code=cu.item_code
    AND a.product_version_code=cu.product_version_code
    AND a.location_key=cu.location_id
    AND a.account_kind='CUSTODY'
    AND a.custodian_employee_id=cu.employee_id
    AND a.serial_key=cu.serial_no AND a.batch_key=cu.batch_no
   WHERE cu.legal_entity_id=q->>'legalEntityId'
    AND issue.site_id=q->>'siteId'
    AND cu.warehouse_id=q->>'warehouseId'
    AND cu.employee_id=q->>'employeeId'
    AND cu.issued_micro>cu.returned_micro
    AND (q->>'itemCode'='' OR cu.item_code=q->>'itemCode')
    AND (q->>'productVersion'='' OR cu.product_version_code=q->>'productVersion')
    AND (q->>'leafLocationId'='' OR cu.location_id=q->>'leafLocationId')
   ORDER BY cu.issue_command_id LIMIT (q->>'limit')::integer+1
  LOOP
   IF c.ack_state NOT IN('ACK_PENDING','ACKNOWLEDGED','DISPUTED')
   THEN RAISE EXCEPTION 'OPS_A2_CUSTODY_ACK_STATE_INVALID'; END IF;
   rows:=rows||pg_catalog.jsonb_build_array(pg_catalog.jsonb_build_object(
    'legalEntityId',c.legal_entity_id,'siteId',c.site_id,
    'warehouseId',c.warehouse_id,'itemCode',c.item_code,
    'productVersion',c.product_version_code,'leafLocationId',c.location_id,
    'accountKind','CUSTODY','condition','GOOD',
    'serialNo',c.serial_no,'batchNo',c.batch_no,'employeeId',c.employee_id,
    'quantity',hft.format_signed_micro_v2(c.outstanding_micro),
    'accountVersion',c.account_version,
    'movementId','ISSUE-'||c.issue_command_id::text,
    'originalIssueId',c.original_issue_id,
    'originalFragmentId',c.original_fragment_id,
    'ackEvidenceSha256',COALESCE(c.ack_evidence_sha256,''),
    'auditSha256',c.source_audit,'humanAcknowledgement',c.ack_state));
  END LOOP;
 ELSE
  FOR c IN
   SELECT a.*,COALESCE(
    (SELECT audit.canonical_sha256 FROM hft.stock_entry e
     JOIN hft.audit_outbox audit ON audit.command_id=e.command_id
     WHERE e.account_id=a.id ORDER BY e.id DESC LIMIT 1),
    (SELECT receipt.source_evidence_sha256
     FROM hft.ops_a2_account_provision_receipt AS receipt
     WHERE receipt.account_id=a.id),
    repeat('0',64)) AS source_audit
   FROM hft.stock_account a
   WHERE a.legal_entity_id=q->>'legalEntityId'
    AND a.site_id=q->>'siteId' AND a.warehouse_id=q->>'warehouseId'
    AND (q->>'itemCode'='' OR a.item_code=q->>'itemCode')
    AND (q->>'productVersion'='' OR a.product_version_code=q->>'productVersion')
    AND (q->>'leafLocationId'='' OR a.location_key=q->>'leafLocationId')
    AND (q->>'employeeId'='' OR a.custodian_employee_id=q->>'employeeId')
    AND (q->>'intent'<>'CUSTODY' OR
      a.account_kind='CUSTODY' AND a.custodian_employee_id=q->>'employeeId')
   ORDER BY a.item_code,a.product_version_code,a.location_key,a.id
   LIMIT (q->>'limit')::integer+1
  LOOP
   IF c.qty_micro=0 AND c.version=0 AND NOT EXISTS(
    SELECT 1 FROM hft.ops_a2_account_provision_receipt AS receipt
    JOIN hft.ops_a2_account_provision_order AS approved
     ON approved.order_id=receipt.order_id
    WHERE receipt.account_id=c.id
     AND approved.account_id=c.id
     AND approved.legal_entity_id=c.legal_entity_id
     AND approved.site_id=c.site_id
     AND approved.warehouse_id=c.warehouse_id
     AND approved.item_code=c.item_code
     AND approved.product_version_code=c.product_version_code
     AND approved.leaf_location_id=c.location_key
     AND approved.account_kind=c.account_kind
     AND approved.condition=c.condition
     AND approved.serial_no=c.serial_key AND approved.batch_no=c.batch_key
     AND approved.custodian_employee_id=c.custodian_employee_id)
   THEN RAISE EXCEPTION 'OPS_A2_UNATTESTED_ZERO_OPENING_ACCOUNT'; END IF;
   ack:='NOT_APPLICABLE';
   rows:=rows||pg_catalog.jsonb_build_array(pg_catalog.jsonb_build_object(
    'legalEntityId',c.legal_entity_id,'siteId',c.site_id,
    'warehouseId',c.warehouse_id,'itemCode',c.item_code,
    'productVersion',c.product_version_code,
    'leafLocationId',c.location_key,'accountKind',c.account_kind,
    'condition',c.condition,'serialNo',c.serial_key,'batchNo',c.batch_key,
    'employeeId',c.custodian_employee_id,
    'quantity',hft.format_signed_micro_v2(c.qty_micro),
    'accountVersion',c.version,'movementId','ACCOUNT-'||c.id::text,
    'auditSha256',c.source_audit,'humanAcknowledgement',ack));
  END LOOP;
 END IF;
 IF pg_catalog.jsonb_array_length(rows)>(q->>'limit')::integer
 THEN RAISE EXCEPTION 'OPS_A2_READ_UNQUALIFIED_MULTI_PAGE_SNAPSHOT'; END IF;
 SELECT generation INTO scope_generation FROM hft.posting_policy_epoch
 WHERE legal_entity_id=q->>'legalEntityId'
 AND site_id=q->>'siteId' AND warehouse_id=q->>'warehouseId';
 IF scope_generation IS NULL THEN RAISE EXCEPTION 'OPS_A2_READ_POLICY_EPOCH_MISSING'; END IF;
 RETURN pg_catalog.jsonb_build_object(
  'state','AUTHORITATIVE_VERSIONED_READ',
  'versionAuthority','OPS_A2_VERSION_AWARE_V2',
  'intent',q->>'intent','sourceEpoch','POLICY-'||scope_generation::text,
  'nextCursor','','durable',true,'synthetic',false,'auditVerified',true,
  'rows',rows);
END $fixed_projection$
 THEN RAISE EXCEPTION 'HF116_PROJECTION_CORRECTED_PIN_DRIFT'; END IF;
END $reader_record_fix$;
COMMIT;
