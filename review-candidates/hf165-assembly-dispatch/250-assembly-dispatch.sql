-- HF165 - atomic SFG completion and dispatch in the Singapore test database.
BEGIN;
SET LOCAL lock_timeout='5s';
SET LOCAL statement_timeout='20s';
DO $target$
BEGIN
 IF current_database()<>'hft_r1_retained_masters_np077' OR (SELECT oid::text FROM pg_database WHERE datname=current_database())<>'16397' OR current_setting('server_version_num')<>'180007' OR pg_is_in_recovery() OR session_user<>'hft_r1_retained_masters_np077_owner' THEN RAISE EXCEPTION 'HF165_TARGET_DENIED'; END IF;
END $target$;
SELECT pg_advisory_xact_lock(1212568624,77);
DO $check$ BEGIN IF NOT EXISTS(SELECT FROM pg_proc WHERE oid=to_regprocedure('hft_phase1_inventory.dispatch_v1(jsonb,jsonb)') AND encode(sha256(convert_to(prosrc,'UTF8')),'hex')='542020e0be2535258eb1f86d7794b772002151704f3b415271d9e17a1b465807' AND pg_get_userbyid(proowner)='hft_r1_phase1_inventory_owner' AND prosecdef=true)
 OR NOT EXISTS(SELECT FROM pg_proc WHERE oid=to_regprocedure('hft.enforce_stock_command_parent_v3()') AND encode(sha256(convert_to(prosrc,'UTF8')),'hex')='1785cb8b82a4b6b2c8fba851ab0e6a93380626d7e68d183f78d36d2d51bbd67a' AND pg_get_userbyid(proowner)='hft_engineering' AND prosecdef=false)
 OR NOT EXISTS(SELECT FROM pg_proc WHERE oid=to_regprocedure('hft_phase1_inventory.assert_seal_v1(uuid)') AND encode(sha256(convert_to(prosrc,'UTF8')),'hex')='06dc7f46d96e096756294a667b8eac4ef207806be083d211bcbd5281d8c2da87' AND pg_get_userbyid(proowner)='hft_r1_phase1_inventory_owner' AND prosecdef=false)
 OR NOT EXISTS(SELECT FROM pg_proc WHERE oid=to_regprocedure('hft_phase1_inventory.assert_serial_state_v1(text,text,text)') AND encode(sha256(convert_to(prosrc,'UTF8')),'hex')='dd3108076b3d57c8dbe9dd85859a9c7c71fa0c36bd8d4a73911d7e5ffddafe57' AND pg_get_userbyid(proowner)='hft_r1_phase1_inventory_owner' AND prosecdef=false)
 OR NOT EXISTS(SELECT FROM pg_proc WHERE oid=to_regprocedure('hft_phase1.dispatch_v1(jsonb,jsonb)') AND encode(sha256(convert_to(prosrc,'UTF8')),'hex')='4d3f732bc594d7cc44d5c809bd7727b4a6d99357b6ff11151b8d78ba672ce1b3' AND pg_get_userbyid(proowner)='hft_r1_phase1_owner' AND prosecdef=true) THEN RAISE EXCEPTION 'HF165_BASELINE_DENIED'; END IF; END $check$;
-- These assignments exist only inside this transaction. Preserve the pre-existing administrator memberships.
DO $permissions$ BEGIN
 IF session_user='hft_r1_retained_masters_np077_owner' THEN
  IF EXISTS(SELECT FROM pg_auth_members WHERE member=session_user::regrole AND grantor=session_user::regrole AND roleid IN('hft_engineering'::regrole,'hft_r1_phase1_owner'::regrole,'hft_r1_phase1_inventory_owner'::regrole)) THEN RAISE EXCEPTION 'HF165_ROLE_BASELINE'; END IF;
  GRANT hft_engineering,hft_r1_phase1_owner,hft_r1_phase1_inventory_owner TO hft_r1_retained_masters_np077_owner WITH SET TRUE, INHERIT FALSE, ADMIN FALSE;
 END IF;
END $permissions$;

RESET ROLE;
SET LOCAL ROLE hft_engineering;
ALTER TABLE hft.stock_command DROP CONSTRAINT stock_command_kind_check, ADD CONSTRAINT stock_command_kind_check CHECK ((kind IN ('RECEIVE','ISSUE','RETURN','OPENING','REVERSAL','TRANSFER','COUNT_ADJUSTMENT')) OR (kind IN ('CONSUME','ASSEMBLE','DISPATCH') AND payload_contract_version='HFT_PHASE1_STOCK_V1'));
ALTER TABLE hft.stock_command DROP CONSTRAINT phase1_direct_authorization_boundary, ADD CONSTRAINT phase1_direct_authorization_boundary CHECK ((((payload_contract_version = 'HFT_STOCK_COMMAND_V2'::text) AND (approval_id IS NOT NULL) AND (approval_revision IS NOT NULL) AND (phase1_request_id IS NULL) AND (phase1_source_account_id IS NULL) AND (phase1_destination_account_id IS NULL)) OR ((payload_contract_version = 'HFT_PHASE1_STOCK_V1'::text) AND (kind = ANY (ARRAY['OPENING'::text, 'TRANSFER'::text, 'COUNT_ADJUSTMENT'::text, 'RECEIVE'::text, 'ISSUE'::text, 'RETURN'::text])) AND (approval_id IS NULL) AND (approval_revision IS NULL) AND (phase1_request_id IS NOT NULL) AND (command_id = (phase1_request_id)::text) AND (idempotency_key = command_id) AND ((phase1_source_account_id IS NOT NULL) OR (phase1_destination_account_id IS NOT NULL)) AND (phase1_source_account_id IS DISTINCT FROM phase1_destination_account_id) AND ((kind <> ALL (ARRAY['OPENING'::text, 'RECEIVE'::text])) OR ((phase1_source_account_id IS NULL) AND (phase1_destination_account_id IS NOT NULL))) AND ((kind <> ALL (ARRAY['TRANSFER'::text, 'ISSUE'::text, 'RETURN'::text])) OR ((phase1_source_account_id IS NOT NULL) AND (phase1_destination_account_id IS NOT NULL))) AND ((kind <> 'COUNT_ADJUSTMENT'::text) OR ((phase1_source_account_id IS NULL) <> (phase1_destination_account_id IS NULL))))) OR (payload_contract_version='HFT_PHASE1_STOCK_V1' AND kind IN('CONSUME','ASSEMBLE','DISPATCH')
 AND approval_id IS NULL AND approval_revision IS NULL AND phase1_request_id IS NOT NULL AND command_id=phase1_request_id::text AND idempotency_key=command_id
 AND ((kind='ASSEMBLE' AND phase1_source_account_id IS NULL AND phase1_destination_account_id IS NOT NULL)
   OR (kind IN('CONSUME','DISPATCH') AND phase1_source_account_id IS NOT NULL AND phase1_destination_account_id IS NULL))));
ALTER TABLE hft.serial_registry DROP CONSTRAINT serial_registry_state_check, ADD CONSTRAINT serial_registry_state_check CHECK (state IN ('AVAILABLE','CUSTODY','QUARANTINE','DAMAGED','MISSING','CONSUMED','DISPATCHED'));
CREATE OR REPLACE FUNCTION hft.enforce_stock_command_parent_v3()
 RETURNS trigger
 LANGUAGE plpgsql
AS $hf165$
BEGIN
 IF NEW.payload_contract_version='HFT_PHASE1_STOCK_V1' THEN
  IF NEW.kind NOT IN('CONSUME','ASSEMBLE','DISPATCH','OPENING','TRANSFER','COUNT_ADJUSTMENT','RECEIVE','ISSUE','RETURN') OR NEW.phase1_request_id IS NULL
  OR NEW.approval_id IS NOT NULL OR NEW.approval_revision IS NOT NULL
  THEN RAISE EXCEPTION 'HF133_DIRECT_PARENT_DENIED'; END IF;
  IF NEW.kind IN('CONSUME','ASSEMBLE','DISPATCH') THEN
   IF NOT EXISTS(SELECT FROM hft_phase1_inventory.operation g, jsonb_array_elements(g.result->'lines') part
     WHERE g.request_id=NEW.source_document_id::uuid AND g.action=CASE WHEN NEW.kind='DISPATCH' THEN 'SHIP' ELSE 'BUILD' END
      AND (g.host_entity,g.host_site,g.host_warehouse,g.actor_subject)=(NEW.legal_entity_id,NEW.site_id,NEW.warehouse_id,NEW.actor_subject)
      AND (part->>'requestId',part->>'stockKind',part->>'ordinal',part->>'code',part->>'productVersion',part->>'quantityMicro',part->>'locationId',part->>'batch',part->>'serial')
        =(NEW.phase1_request_id::text,NEW.kind,NEW.source_action_key,NEW.item_code,NEW.product_version_code,NEW.quantity_micro::text,NEW.location_id,NEW.batch_no,NEW.serial_no)
      AND part->>'accountId' IS NOT DISTINCT FROM NEW.phase1_source_account_id::text AND NEW.payload_sha256=encode(sha256(convert_to(part::text,'UTF8')),'hex'))
   THEN RAISE EXCEPTION 'HF165_PARENT'; END IF;
   RETURN NEW;
  END IF;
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
END $hf165$;
GRANT SELECT ON hft.planning_bom_subject,hft.planning_bom_revision,hft.planning_bom_activation,hft.planning_bom_line TO hft_r1_phase1_inventory_owner;

RESET ROLE;
SET LOCAL ROLE hft_r1_phase1_owner;
CREATE VIEW hft_phase1.dispatch_source_v1 WITH (security_barrier=true) AS
 SELECT host_entity,host_site,host_warehouse,result->>'code' code,result->'after' record FROM hft_phase1.operation
 WHERE result->>'kind'='DISPATCH_DOCUMENT' AND result->>'action'='DISPATCH_DRAFT_SAVE';
REVOKE ALL ON hft_phase1.dispatch_source_v1 FROM PUBLIC;
GRANT SELECT ON hft_phase1.dispatch_source_v1 TO hft_r1_phase1_inventory_owner;
CREATE OR REPLACE FUNCTION hft_phase1.dispatch_v1(a jsonb, p jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'pg_temp'
AS $hf165$
DECLARE
 ctx jsonb; e text:=a->>'legalEntityId'; emp text:=a->>'employeeId'; sub text:=a->>'subject'; person text:=a->>'personId';
 site text:=a->>'siteId'; he text:=p->>'hostEntity'; hs text:=p->>'hostSite'; hw text:=p->>'hostWarehouse';
 action text:=p->>'action'; kind text:=p->>'kind'; code text:=p->>'code'; home text:=p->>'homeEntity'; hsite text:=p->>'homeSite';
 rid uuid; digest text; previous hft_phase1.operation%ROWTYPE; target hft.employee%ROWTYPE;
 before_row jsonb; after_row jsonb; result jsonb; rows jsonb; now_at timestamptz:=clock_timestamp();
 expected bigint; binding text; person_key text; owner_access boolean; shared_access boolean; stores_master_access boolean; planning_access boolean; f text; requested_roles text[]; role_json jsonb;
 source_document jsonb; source_columns jsonb; register_count bigint; trace_manifest jsonb; trace_revision timestamptz; trace_digest text; group_options jsonb; supplier_contact jsonb; prior_contact jsonb; source_revision timestamptz; source_digest text; sfg_access boolean; sfg_items jsonb; dispatch_access boolean; draft_doc jsonb; draft_line jsonb; draft_lines jsonb; draft_item_name text; draft_tracking text; selected_version text; identity_kind_input text; version_state_input text; parent_location text; name_input text;
BEGIN
 IF session_user<>'hft_r1_phase1_np_login' OR current_setting('session_replication_role')<>'origin'
 OR NOT EXISTS(SELECT 1 FROM pg_locks WHERE locktype='advisory' AND pid=pg_backend_pid() AND database=(SELECT oid FROM pg_database WHERE datname=current_database()) AND classid=1212568624::oid AND objid=77::oid AND objsubid=2 AND granted AND mode=CASE WHEN action IN('CONTEXT','LIST','RECONCILE','PLAN_DIRECTORY','PLAN_DETAIL','PLAN_SOURCE','SOURCE_RECONCILIATION','INVENTORY_REGISTER','SFG_DIRECTORY','DISPATCH_DRAFT_LIST','OPERATIONAL_MIS') THEN 'ShareLock' ELSE 'ExclusiveLock' END)
 OR jsonb_typeof(a) IS DISTINCT FROM 'object' OR jsonb_typeof(p) IS DISTINCT FROM 'object'
 OR (SELECT count(*) FROM jsonb_object_keys(a))<>9
 THEN RAISE EXCEPTION 'HF132_TRANSPORT_DENIED' USING ERRCODE='42501'; END IF;
 FOREACH f IN ARRAY ARRAY['legalEntityId','employeeId','subject','personId','siteId','employeeVersion','loginVersion','sessionId','expiresAt'] LOOP
  IF jsonb_typeof(a->f) IS DISTINCT FROM 'string' THEN RAISE EXCEPTION 'HF132_TRANSPORT_DENIED'; END IF;
 END LOOP;
 IF a->>'expiresAt'!~'^[0-9]{1,12}$' OR (a->>'expiresAt')::bigint<=extract(epoch FROM clock_timestamp())
 OR (a->>'expiresAt')::bigint>extract(epoch FROM clock_timestamp())+630
 OR a->>'employeeVersion'!~'^[1-9][0-9]{0,15}$' OR a->>'loginVersion'!~'^[1-9][0-9]{0,15}$'
 THEN RAISE EXCEPTION 'HF132_SESSION_EXPIRED' USING ERRCODE='42501'; END IF;
 IF action IN('CONTEXT','LIST','RECONCILE','PLAN_DIRECTORY','PLAN_DETAIL','PLAN_SOURCE','SOURCE_RECONCILIATION','INVENTORY_REGISTER','SFG_DIRECTORY','DISPATCH_DRAFT_LIST','OPERATIONAL_MIS') THEN
  IF current_setting('transaction_read_only')<>'on' OR current_setting('transaction_isolation')<>'repeatable read' THEN RAISE EXCEPTION 'HF132_READ_TRANSACTION_DENIED'; END IF;
  PERFORM pg_advisory_xact_lock_shared(1212568624,77);
 ELSE
  IF current_setting('transaction_read_only')<>'off' OR current_setting('transaction_isolation')<>'serializable' THEN RAISE EXCEPTION 'HF132_WRITE_TRANSACTION_DENIED'; END IF;
  PERFORM pg_advisory_xact_lock(1212568624,77);
 END IF;
 ctx:=hft_employee_login.employee_login_context_v1(e,emp,sub,person,(a->>'loginVersion')::bigint,(a->>'employeeVersion')::bigint);
 IF ctx->>'siteId' IS DISTINCT FROM site THEN RAISE EXCEPTION 'HF132_IDENTITY_DENIED' USING ERRCODE='42501'; END IF;
 IF action='CONTEXT' THEN
  IF (SELECT count(*) FROM jsonb_object_keys(p))<>1 THEN RAISE EXCEPTION 'HF132_INPUT_DENIED'; END IF;
  SELECT COALESCE(jsonb_agg(jsonb_build_object('legalEntityId',x.host_entity,'siteId',x.host_site,'warehouseId',x.host_warehouse,'role',x.ordinary_role,'roles',x.ordinary_roles) ORDER BY x.host_entity,x.host_site,x.host_warehouse),'[]'::jsonb)
  INTO rows FROM hft_phase1.host_assignment x JOIN hft.warehouse w ON (w.legal_entity_id,w.site_id,w.warehouse_id)=(x.host_entity,x.host_site,x.host_warehouse)
   JOIN hft.legal_entity le ON le.id=x.host_entity JOIN hft.site st ON (st.legal_entity_id,st.id)=(x.host_entity,x.host_site)
  WHERE x.home_entity=e AND x.employee_id=emp AND x.active AND w.active AND le.active AND st.active;
  RETURN jsonb_build_object('state','CONTEXT_VERIFIED','sharedScopes',rows);
 END IF;
 IF he IS NULL OR hs IS NULL OR hw IS NULL OR NOT EXISTS(SELECT 1 FROM hft_app_roles.scope_lock l
 JOIN hft.warehouse w ON (w.legal_entity_id,w.site_id,w.warehouse_id)=(l.legal_entity_id,l.site_id,l.warehouse_id)
 JOIN hft.site s ON (s.legal_entity_id,s.id)=(l.legal_entity_id,l.site_id) JOIN hft.legal_entity le ON le.id=l.legal_entity_id
 WHERE (l.legal_entity_id,l.site_id,l.warehouse_id)=(he,hs,hw) AND w.active AND s.active AND le.active)
 THEN RAISE EXCEPTION 'HF132_SCOPE_DENIED' USING ERRCODE='42501'; END IF;
 owner_access:=e=he AND site=hs AND EXISTS(
  SELECT 1 FROM jsonb_array_elements(ctx->'assignments') ass CROSS JOIN LATERAL jsonb_array_elements(ass->'periods') period
  WHERE ass->'scope'->>'legalEntityId'=he AND ass->'scope'->>'siteId'=hs AND ass->'scope'->>'warehouseId'=hw
  AND (period->>'from')::timestamptz<=now_at AND (period->>'to' IS NULL OR (period->>'to')::timestamptz>now_at)
  AND period->'roles' @> '["OWNER_ADMIN"]'::jsonb);
 shared_access:=EXISTS(SELECT 1 FROM hft_phase1.host_assignment x WHERE (x.home_entity,x.employee_id,x.host_entity,x.host_site,x.host_warehouse)=(e,emp,he,hs,hw) AND x.active);
 stores_master_access:=EXISTS(SELECT 1 FROM hft_phase1.host_assignment x WHERE (x.home_entity,x.employee_id,x.host_entity,x.host_site,x.host_warehouse)=(e,emp,he,hs,hw) AND x.active AND 'STORES_IN_CHARGE'=ANY(x.ordinary_roles));
 planning_access:= (e=he AND site=hs AND EXISTS(
  SELECT 1 FROM jsonb_array_elements(ctx->'assignments') ass CROSS JOIN LATERAL jsonb_array_elements(ass->'periods') period
  WHERE (ass->'scope'->>'legalEntityId',ass->'scope'->>'siteId',ass->'scope'->>'warehouseId')=(he,hs,hw)
  AND (period->>'from')::timestamptz<=now_at AND (period->>'to' IS NULL OR (period->>'to')::timestamptz>now_at)
  AND period->'roles' @> '["PLANNING_VIEWER"]'::jsonb))
 OR EXISTS(SELECT 1 FROM hft_phase1.host_assignment sh WHERE (sh.home_entity,sh.employee_id,sh.host_entity,sh.host_site,sh.host_warehouse)=(e,emp,he,hs,hw) AND sh.active AND 'PLANNING_VIEWER'=ANY(sh.ordinary_roles));
 sfg_access:=owner_access OR planning_access OR
  (e=he AND site=hs AND EXISTS(SELECT 1 FROM jsonb_array_elements(ctx->'assignments') ass CROSS JOIN LATERAL jsonb_array_elements(ass->'periods') period WHERE (ass->'scope'->>'legalEntityId',ass->'scope'->>'siteId',ass->'scope'->>'warehouseId')=(he,hs,hw) AND (period->>'from')::timestamptz<=now_at AND (period->>'to' IS NULL OR (period->>'to')::timestamptz>now_at) AND period->'roles' ?| ARRAY['STORES_IN_CHARGE','STORES_OPERATOR','STORES_CHECKER','INVENTORY_AUDITOR','VIEWER','PROCUREMENT','QC_INSPECTOR']))
  OR EXISTS(SELECT 1 FROM hft_phase1.host_assignment x WHERE (x.home_entity,x.employee_id,x.host_entity,x.host_site,x.host_warehouse)=(e,emp,he,hs,hw) AND x.active AND x.ordinary_roles&&ARRAY['STORES_IN_CHARGE','STORES_OPERATOR','INVENTORY_AUDITOR','VIEWER','PROCUREMENT','QC_INSPECTOR']);
 dispatch_access:=owner_access OR stores_master_access OR
 (e=he AND site=hs AND EXISTS(SELECT 1 FROM jsonb_array_elements(ctx->'assignments') ass CROSS JOIN LATERAL jsonb_array_elements(ass->'periods') period WHERE (ass->'scope'->>'legalEntityId',ass->'scope'->>'siteId',ass->'scope'->>'warehouseId')=(he,hs,hw) AND (period->>'from')::timestamptz<=now_at AND (period->>'to' IS NULL OR (period->>'to')::timestamptz>now_at) AND period->'roles' ? 'STORES_IN_CHARGE'));
 IF NOT owner_access AND NOT (dispatch_access AND action IN('DISPATCH_DRAFT_LIST','DISPATCH_DRAFT_SAVE','RECONCILE','SOURCE_RECONCILIATION','INVENTORY_REGISTER')) AND NOT (sfg_access AND action='SFG_DIRECTORY') AND NOT ((shared_access OR dispatch_access) AND action='LIST' AND kind IN('ITEM','SUPPLIER','LOCATION')) AND NOT (dispatch_access AND ((kind IN('ITEM','SUPPLIER') AND action IN('CREATE','EDIT')) OR (kind='ITEM' AND action IN('CREATE_VERSION','ACTIVATE_VERSION')) OR action IN('RECONCILE','SOURCE_RECONCILIATION'))) AND NOT (planning_access AND action IN('PLAN_DIRECTORY','PLAN_DETAIL','PLAN_SOURCE')) AND NOT ((dispatch_access OR planning_access) AND action='OPERATIONAL_MIS') THEN RAISE EXCEPTION 'HF132_ACCESS_DENIED' USING ERRCODE='42501'; END IF;
 IF action='OPERATIONAL_MIS' THEN
  IF (SELECT count(*) FROM jsonb_object_keys(p))<>4 THEN RAISE EXCEPTION 'HF132_INPUT_DENIED'; END IF;
  SELECT v.document,v.source_revision,v.snapshot_sha256 INTO source_document,source_revision,source_digest FROM hft_phase1.inventory_source_snapshot v WHERE (v.host_entity,v.host_site,v.host_warehouse)=(he,hs,hw) ORDER BY v.source_revision DESC LIMIT 1;
  trace_revision:=source_revision;
  SELECT c.document INTO trace_manifest FROM hft_phase1.inventory_traceability_chunk c WHERE (c.host_entity,c.host_site,c.host_warehouse)=(he,hs,hw) AND c.record_type='MANIFEST' AND c.chunk_no=0 AND c.source_revision=trace_revision;
  WITH actual AS MATERIALIZED (
   SELECT a.item_code,i.uom,a.account_kind,a.condition,a.qty_micro::numeric AS qty,a.reserved_micro::numeric AS reserved,
    (i.active AND v.state='ACTIVE' AND a.account_kind='AVAILABLE' AND a.condition='GOOD' AND a.custodian_employee_id='' AND NOT EXISTS(SELECT 1 FROM hft.stock_hold sh WHERE (sh.legal_entity_id,sh.site_id,sh.warehouse_id)=(he,hs,hw) AND sh.active AND (sh.item_code IS NULL OR sh.item_code=a.item_code))) AS eligible
   FROM hft.stock_account a JOIN hft.item i ON (i.legal_entity_id,i.item_code)=(a.legal_entity_id,a.item_code) JOIN hft.item_version_catalog v ON (v.legal_entity_id,v.item_code,v.version_code)=(a.legal_entity_id,a.item_code,a.product_version_code)
   WHERE (a.legal_entity_id,a.site_id,a.warehouse_id)=(he,hs,hw) AND a.account_kind IN('AVAILABLE','CUSTODY','DAMAGED','QUARANTINE')
  ), moves AS MATERIALIZED (
   SELECT c.kind,c.committed_at FROM hft.stock_command c WHERE (c.legal_entity_id,c.site_id,c.warehouse_id)=(he,hs,hw)
   UNION ALL
   SELECT 'WAREHOUSE_TRANSFER_IN',c.committed_at FROM hft.stock_command c WHERE c.legal_entity_id=he AND (c.phase1_destination_site_id,c.phase1_destination_warehouse_id)=(hs,hw) AND (c.site_id,c.warehouse_id) IS DISTINCT FROM (hs,hw)
  ), grouped AS (
   SELECT uom,coalesce(sum(greatest(qty-reserved,0)) FILTER(WHERE eligible),0)::text AS "availableMicro",coalesce(sum(qty) FILTER(WHERE account_kind='CUSTODY'),0)::text AS "custodyMicro",coalesce(sum(qty) FILTER(WHERE account_kind IN('DAMAGED','QUARANTINE')),0)::text AS "exceptionMicro" FROM actual GROUP BY uom
  ), movement_groups AS (
   SELECT m.kind,count(*) AS total,count(*) FILTER(WHERE m.committed_at>=now_at-interval '30 days') AS recent FROM moves m GROUP BY m.kind
  )
  SELECT jsonb_build_object('state','OPERATIONAL_MIS_VERIFIED','asOf',now_at,'scope',jsonb_build_object('legalEntityId',he,'siteId',hs,'warehouseId',hw),
   'metrics',jsonb_build_object(
    'activeItems',(SELECT count(*) FROM hft.item i WHERE i.legal_entity_id=he AND i.active),
    'activeIdentities',(SELECT count(*) FROM hft.item_version_catalog v JOIN hft.item i USING(legal_entity_id,item_code) WHERE v.legal_entity_id=he AND i.active AND v.state='ACTIVE'),
    'suppliers',(SELECT count(*) FROM hft.supplier s WHERE s.legal_entity_id=he AND s.active),
    'employees',(SELECT count(*) FROM hft.employee ee WHERE (ee.legal_entity_id,ee.site_id)=(he,hs) AND ee.active),
    'availableItems',(SELECT count(DISTINCT item_code) FROM actual WHERE eligible AND qty>reserved),
    'positiveAccounts',(SELECT count(*) FROM actual WHERE qty>0),
    'serials',(SELECT count(*) FROM hft.serial_registry sr WHERE (sr.legal_entity_id,sr.warehouse_id)=(he,hw)),
    'movements',(SELECT count(*) FROM moves),'recentMovements',(SELECT count(*) FROM moves WHERE committed_at>=now_at-interval '30 days'),
    'models',(SELECT count(*) FROM hft.planning_drone_model m WHERE (m.legal_entity_id,m.site_id,m.warehouse_id)=(he,hs,hw)),
    'bomRevisions',(SELECT count(*) FROM hft.planning_bom_revision b WHERE (b.legal_entity_id,b.site_id,b.warehouse_id)=(he,hs,hw)),
    'bomActivations',(SELECT count(*) FROM hft.planning_bom_activation b WHERE (b.legal_entity_id,b.site_id,b.warehouse_id)=(he,hs,hw))),
   'stockByUom',coalesce((SELECT jsonb_agg(to_jsonb(g) ORDER BY g.uom) FROM grouped g),'[]'::jsonb),
   'movementCounts',coalesce((SELECT jsonb_agg(to_jsonb(g) ORDER BY g.kind) FROM movement_groups g),'[]'::jsonb),
   'sourceRevision',source_revision,'sourceBaselineVerified',coalesce(trace_manifest->'coreVerified','false'::jsonb),
   'sourceCounts',coalesce(source_document->'summary'->'counts','{}'::jsonb)||coalesce(trace_manifest->'counts','{}'::jsonb),
   'unresolvedCandidates',CASE WHEN source_document IS NULL THEN NULL ELSE (SELECT count(DISTINCT r.value->>'code') FROM jsonb_array_elements(source_document->'rows') r(value) WHERE r.value->>'sheet'='Candidates' AND NOT EXISTS(SELECT 1 FROM hft.item i WHERE i.legal_entity_id=he AND i.item_code=r.value->>'code' AND i.active)) END)
  INTO result;
  RETURN result;
 END IF;
 IF action='DISPATCH_DRAFT_LIST' THEN
  IF (SELECT count(*) FROM jsonb_object_keys(p))<>6 OR p->>'query' IS NULL OR length(p->>'query')>80 OR p->>'offset' IS NULL OR p->>'offset'!~'^(0|[1-9][0-9]{0,3})$' THEN RAISE EXCEPTION 'HF132_INPUT_DENIED'; END IF;
  SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.code COLLATE "C"),'[]'::jsonb) INTO rows FROM (
   SELECT d.code,d.record||coalesce((SELECT jsonb_build_object('state','DISPATCHED','stockChanged',true,'releaseId',v.request_id,'releasedAt',v.recorded_at,'picks',v.lines)
    FROM hft_phase1_inventory.dispatch_receipt_v1 v WHERE (v.host_entity,v.host_site,v.host_warehouse,v.code)=(he,hs,hw,d.code)),'{}'::jsonb) AS record FROM (SELECT DISTINCT ON (o.result->>'code') o.result->>'code' AS code,o.result->'after' AS record
   FROM hft_phase1.operation o WHERE (o.host_entity,o.host_site,o.host_warehouse)=(he,hs,hw) AND o.result->>'kind'='DISPATCH_DOCUMENT' AND o.result->>'action'='DISPATCH_DRAFT_SAVE'
   ORDER BY o.result->>'code',(o.result->'after'->>'revision')::bigint DESC) d
   WHERE position(lower(p->>'query') IN lower(d.code||' '||coalesce(d.record->'document'->>'documentNumber','')||' '||coalesce(d.record->'document'->>'consigneeName','')||' '||coalesce(d.record->'document'->>'ewayBillNo','')))>0
   ORDER BY d.code COLLATE "C" OFFSET (p->>'offset')::int LIMIT 101) x;
  RETURN jsonb_build_object('state','DISPATCH_DRAFTS_VERIFIED','canPost',(owner_access OR stores_master_access OR (e=he AND site=hs AND EXISTS(
  SELECT 1 FROM jsonb_array_elements(ctx->'assignments') ass CROSS JOIN LATERAL jsonb_array_elements(ass->'periods') period
  WHERE (ass->'scope'->>'legalEntityId',ass->'scope'->>'siteId',ass->'scope'->>'warehouseId')=(he,hs,hw)
  AND (period->>'from')::timestamptz<=now_at AND (period->>'to' IS NULL OR (period->>'to')::timestamptz>now_at)
  AND period->'roles' @> '["STORES_IN_CHARGE"]'::jsonb))),'rows',rows);
 END IF;
 IF action='SFG_DIRECTORY' THEN
  IF (SELECT count(*) FROM jsonb_object_keys(p))<>6 OR p->>'query' IS NULL OR length(p->>'query')>80 OR p->>'offset' IS NULL OR p->>'offset'!~'^(0|[1-9][0-9]{0,3})$' THEN RAISE EXCEPTION 'HF132_INPUT_DENIED'; END IF;
  SELECT v.document,v.source_revision,v.snapshot_sha256 INTO source_document,source_revision,source_digest FROM hft_phase1.sfg_source_snapshot v WHERE (v.host_entity,v.host_site,v.host_warehouse)=(he,hs,hw) ORDER BY v.source_revision DESC LIMIT 1;
  SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.code,x."productVersion"),'[]'::jsonb) INTO sfg_items FROM (
   SELECT i.item_code AS code,i.description,i.uom,i.control_type AS tracking,v.version_code AS "productVersion",
    coalesce((SELECT sum(sa.qty_micro::numeric)::text FROM hft.stock_account sa WHERE (sa.legal_entity_id,sa.site_id,sa.warehouse_id,sa.item_code,sa.product_version_code)=(he,hs,hw,i.item_code,v.version_code) AND sa.account_kind='AVAILABLE' AND sa.condition='GOOD'),'0') AS "goodMicro",
    CASE WHEN EXISTS(SELECT 1 FROM hft.stock_hold sh WHERE (sh.legal_entity_id,sh.site_id,sh.warehouse_id)=(he,hs,hw) AND sh.active AND (sh.item_code IS NULL OR sh.item_code=i.item_code)) THEN '0' ELSE coalesce((SELECT sum(sa.qty_micro::numeric-sa.reserved_micro)::text FROM hft.stock_account sa WHERE (sa.legal_entity_id,sa.site_id,sa.warehouse_id,sa.item_code,sa.product_version_code)=(he,hs,hw,i.item_code,v.version_code) AND sa.account_kind='AVAILABLE' AND sa.condition='GOOD'),'0') END AS "availableMicro",
    coalesce((SELECT sum(sa.qty_micro::numeric)::text FROM hft.stock_account sa WHERE (sa.legal_entity_id,sa.site_id,sa.warehouse_id,sa.item_code,sa.product_version_code)=(he,hs,hw,i.item_code,v.version_code) AND sa.account_kind='CUSTODY'),'0') AS "custodyMicro",
    coalesce((SELECT jsonb_agg(jsonb_build_object('revisionId',r.revision_id,'revision',r.revision_no,'activated',a.revision_id IS NOT NULL,'latest',NOT EXISTS(SELECT 1 FROM hft.planning_bom_revision r2 WHERE (r2.legal_entity_id,r2.site_id,r2.warehouse_id,r2.bom_id)=(he,hs,hw,r.bom_id) AND r2.revision_no>r.revision_no)) ORDER BY r.revision_no DESC) FROM hft.planning_bom_subject b JOIN hft.planning_bom_revision r USING(legal_entity_id,site_id,warehouse_id,bom_id) LEFT JOIN hft.planning_bom_activation a USING(legal_entity_id,site_id,warehouse_id,revision_id) WHERE (b.legal_entity_id,b.site_id,b.warehouse_id,b.item_code,b.version_code)=(he,hs,hw,i.item_code,v.version_code) AND b.subject_kind='SFG'),'[]'::jsonb) AS revisions
   FROM hft.item i JOIN hft.item_version_catalog v USING(legal_entity_id,item_code)
   WHERE i.legal_entity_id=he AND i.active AND v.state='ACTIVE'
    AND (i.item_code LIKE 'SFG-%' OR EXISTS(SELECT 1 FROM hft.planning_bom_subject b WHERE (b.legal_entity_id,b.site_id,b.warehouse_id,b.item_code,b.version_code)=(he,hs,hw,i.item_code,v.version_code) AND b.subject_kind='SFG'))
    AND position(lower(p->>'query') IN lower(i.item_code||' '||coalesce(i.description,'')))>0
   ORDER BY i.item_code COLLATE "C",v.version_code COLLATE "C" OFFSET (p->>'offset')::int LIMIT 101) x;
  RETURN jsonb_build_object('state','SFG_DIRECTORY_VERIFIED','canPost',(owner_access OR stores_master_access OR (e=he AND site=hs AND EXISTS(
  SELECT 1 FROM jsonb_array_elements(ctx->'assignments') ass CROSS JOIN LATERAL jsonb_array_elements(ass->'periods') period
  WHERE (ass->'scope'->>'legalEntityId',ass->'scope'->>'siteId',ass->'scope'->>'warehouseId')=(he,hs,hw)
  AND (period->>'from')::timestamptz<=now_at AND (period->>'to' IS NULL OR (period->>'to')::timestamptz>now_at)
  AND period->'roles' @> '["STORES_IN_CHARGE"]'::jsonb))),'items',sfg_items,'canEditDefinitions',owner_access,'sourceRevision',source_revision,'sourceSha256',source_digest,'source',source_document);
 END IF;
 IF action='INVENTORY_REGISTER' THEN
  IF (SELECT count(*) FROM jsonb_object_keys(p))<>8 OR p->>'recordType' NOT IN('ALL','ITEM','OPENING','BALANCE','RECEIPT','ISSUE','INTERNAL_ISSUE','SERIAL_REFERENCE','BATCH_REFERENCE','LEGACY_STICKER')
    OR p->>'query' IS NULL OR length(p->>'query')>80 OR p->>'itemCode' IS NULL OR length(p->>'itemCode')>128
    OR p->>'offset' IS NULL OR p->>'offset'!~'^(0|[1-9][0-9]{0,5})$'
  THEN RAISE EXCEPTION 'HF132_INPUT_DENIED'; END IF;
  SELECT v.document,v.source_revision,v.snapshot_sha256 INTO source_document,source_revision,source_digest
  FROM hft_phase1.inventory_source_snapshot v WHERE (v.host_entity,v.host_site,v.host_warehouse)=(he,hs,hw)
  ORDER BY v.source_revision DESC LIMIT 1;
  IF NOT FOUND THEN RETURN jsonb_build_object('state','REGISTER_EMPTY','rows','[]'::jsonb,'matchedRows',0); END IF;
  trace_revision:=source_revision;
  SELECT c.document,c.document_sha256 INTO trace_manifest,trace_digest
  FROM hft_phase1.inventory_traceability_chunk c WHERE (c.host_entity,c.host_site,c.host_warehouse)=(he,hs,hw) AND c.record_type='MANIFEST' AND c.chunk_no=0 AND c.source_revision=trace_revision;
  IF p->>'recordType' IN('SERIAL_REFERENCE','BATCH_REFERENCE','LEGACY_STICKER') THEN
   IF trace_manifest IS NULL THEN RETURN jsonb_build_object('state','REGISTER_EMPTY','rows','[]'::jsonb,'matchedRows',0); END IF;
   WITH trace_rows AS MATERIALIZED (
    SELECT c.record_type,r.value,c.document->'headers' AS headers,(r.value->>'row')::int AS row_no
    FROM hft_phase1.inventory_traceability_chunk c
    CROSS JOIN LATERAL jsonb_array_elements(c.document->'rows') r(value)
    WHERE (c.host_entity,c.host_site,c.host_warehouse,c.source_revision)=(he,hs,hw,trace_revision)
     AND (c.record_type=p->>'recordType' OR (p->>'recordType'='LEGACY_STICKER' AND c.record_type IN('SERIAL_REFERENCE','BATCH_REFERENCE')))
   ), batch_ids AS MATERIALIZED (
    SELECT r.row_no,min(v.cell) legacy
    FROM trace_rows r CROSS JOIN LATERAL jsonb_array_elements_text(r.value->'raw') v(cell)
    WHERE r.record_type='BATCH_REFERENCE' AND v.cell~'^HFT-B3-I[0-9]{6}$'
    GROUP BY r.row_no HAVING count(DISTINCT v.cell)=1
   ), ref_links AS (
    SELECT value->>'legacy' legacy,value->>'code' code FROM trace_rows WHERE record_type='SERIAL_REFERENCE'
    UNION ALL
    SELECT b.legacy,r.value->>'code' FROM trace_rows r JOIN batch_ids b USING(row_no) WHERE r.record_type='BATCH_REFERENCE'
   ), unique_ref AS MATERIALIZED (
    SELECT rl.legacy,CASE WHEN count(DISTINCT rl.code)=1 THEN min(rl.code) END AS code FROM ref_links AS rl WHERE coalesce(rl.legacy,'')<>'' AND coalesce(rl.code,'')<>''
    GROUP BY rl.legacy
   ), resolved AS (
    SELECT r.row_no,r.headers,
      CASE WHEN r.record_type='BATCH_REFERENCE' AND b.legacy IS NOT NULL THEN r.value||jsonb_build_object('legacy',b.legacy)
       WHEN r.record_type='LEGACY_STICKER' AND u.code IS NOT NULL AND coalesce(r.value->>'code','')='' THEN r.value||jsonb_build_object('code',u.code,'detail',concat_ws(' · ',r.value->>'detail','Linked by exact legacy ID to retained item reference; not a stock posting.'))
       WHEN r.record_type='LEGACY_STICKER' AND u.legacy IS NOT NULL AND (u.code IS NULL OR r.value->>'code'<>u.code) THEN r.value||jsonb_build_object('code','','detail',concat_ws(' · ',r.value->>'detail','Conflicting source identity links; inspect original attributes.'))
       ELSE r.value END AS value
    FROM trace_rows r LEFT JOIN batch_ids b ON r.record_type='BATCH_REFERENCE' AND b.row_no=r.row_no
    LEFT JOIN unique_ref u ON r.record_type='LEGACY_STICKER' AND u.legacy=r.value->>'legacy'
    WHERE r.record_type=p->>'recordType'
   ), matched AS MATERIALIZED (
    SELECT r.value,r.headers,r.row_no FROM resolved r
    WHERE (p->>'itemCode'='' OR r.value->>'code'=p->>'itemCode')
     AND position(lower(p->>'query') IN lower(concat_ws(' ',r.value->>'name',r.value->>'code',r.value->>'batch',r.value->>'serial',r.value->>'legacy',r.value->>'status',(r.value->'raw')::text)))>0
   ), page AS (SELECT * FROM matched ORDER BY row_no OFFSET (p->>'offset')::int LIMIT 101),
   projected AS (
    SELECT m.row_no,(m.value-'raw'-'row')||jsonb_build_object('recordKey',(p->>'recordType')||':'||m.row_no::text,'recordType',p->>'recordType','masterPresent',i.item_code IS NOT NULL,'masterUom',i.uom,'masterTracking',i.control_type,
      'activeStockIdentity',EXISTS(SELECT 1 FROM hft.item_version_catalog v WHERE v.legal_entity_id=he AND v.item_code=i.item_code AND v.state='ACTIVE'),
      'attributes',COALESCE((SELECT jsonb_agg(jsonb_build_object('position',a.idx+1,'label',m.headers->a.idx,'value',m.value->'raw'->a.idx) ORDER BY a.idx)
       FROM generate_series(0,greatest(jsonb_array_length(m.headers),jsonb_array_length(m.value->'raw'))-1) a(idx)),'[]'::jsonb)) AS value
    FROM page m LEFT JOIN hft.item i ON i.legal_entity_id=he AND i.item_code=m.value->>'code' AND i.active
   )
   SELECT (SELECT count(*) FROM matched),coalesce((SELECT jsonb_agg(value ORDER BY row_no) FROM projected),'[]'::jsonb) INTO register_count,rows;
   RETURN jsonb_build_object('state','REGISTER_VERIFIED','capturedAt',trace_revision,'revision',trace_digest,'counts',(source_document->'summary'->'counts')||(trace_manifest->'counts'),'matchedRows',register_count,'rows',rows,'referenceOnly',true,'sourceBaselineVerified',coalesce(trace_manifest->'coreVerified','false'::jsonb));
  END IF;
  WITH mapped AS MATERIALIZED (
   SELECT r.value,r.ord,CASE r.value->>'sheet' WHEN 'Candidates' THEN 'ITEM' WHEN 'Opening' THEN 'OPENING' WHEN 'Current Stock' THEN 'BALANCE' WHEN 'IN' THEN 'RECEIPT' WHEN 'Out' THEN 'ISSUE' WHEN 'HFT' THEN 'INTERNAL_ISSUE' END AS record_type
   FROM jsonb_array_elements(source_document->'rows') WITH ORDINALITY r(value,ord)
  ), matched AS MATERIALIZED (
   SELECT * FROM mapped m WHERE m.record_type IS NOT NULL AND (p->>'recordType'='ALL' OR m.record_type=p->>'recordType')
    AND (p->>'itemCode'='' OR m.value->>'code'=p->>'itemCode')
    AND position(lower(p->>'query') IN lower(concat_ws(' ',m.value->>'name',m.value->>'code',m.value->>'dimensions',m.value->>'tracking',m.value->>'quantity',m.value->>'location',m.value->>'date',m.value->>'status',m.value->>'detail',CASE WHEN m.record_type<>'ITEM' THEN (m.value->'raw')::text ELSE NULL END)))>0
  ), page AS (
   SELECT * FROM matched ORDER BY ord OFFSET (p->>'offset')::int LIMIT 101
  ), shaped AS (
   SELECT m.*,CASE WHEN m.record_type='ITEM' THEN '[]'::jsonb WHEN m.record_type='BALANCE' THEN source_document->'sourceHeaders'->'Current Stock'->5 ELSE source_document->'sourceHeaders'->(m.value->>'sheet') END AS headers,
     CASE WHEN m.record_type<>'ITEM' AND jsonb_typeof(m.value->'raw')='array' THEN m.value->'raw' ELSE '[]'::jsonb END AS vals
   FROM page m
  ), projected AS (
   SELECT m.ord,(m.value-'raw'-'sheet'-'row')||jsonb_build_object('recordKey',m.ord::text,'recordType',m.record_type,'masterPresent',i.item_code IS NOT NULL,'masterUom',i.uom,'masterTracking',i.control_type,
    'activeStockIdentity',EXISTS(SELECT 1 FROM hft.item_version_catalog v WHERE v.legal_entity_id=he AND v.item_code=i.item_code AND v.state='ACTIVE'),
    'attributes',COALESCE((SELECT jsonb_agg(jsonb_build_object('position',a.idx+1,'label',m.headers->a.idx,'value',m.vals->a.idx) ORDER BY a.idx)
     FROM generate_series(0,greatest(CASE WHEN jsonb_typeof(m.headers)='array' THEN jsonb_array_length(m.headers) ELSE 0 END,jsonb_array_length(m.vals))-1) a(idx)),'[]'::jsonb)) AS value
   FROM shaped m LEFT JOIN hft.item i ON i.legal_entity_id=he AND i.item_code=m.value->>'code' AND i.active
  )
  SELECT (SELECT count(*) FROM matched),coalesce((SELECT jsonb_agg(value ORDER BY ord) FROM projected),'[]'::jsonb) INTO register_count,rows;
  RETURN jsonb_build_object('state','REGISTER_VERIFIED','capturedAt',source_revision,'revision',source_digest,'counts',(source_document->'summary'->'counts')||coalesce(trace_manifest->'counts','{}'::jsonb),'matchedRows',register_count,'rows',rows,'sourceBaselineVerified',coalesce(trace_manifest->'coreVerified','false'::jsonb));
 END IF;
 IF action='SOURCE_RECONCILIATION' THEN
  IF (SELECT count(*) FROM jsonb_object_keys(p))<>7 OR p->>'sheet' NOT IN('Candidates','Opening','IN','Out','Current Stock','HFT')
   OR p->>'query' IS NULL OR length(p->>'query')>80 OR p->>'offset' IS NULL OR p->>'offset'!~'^(0|[1-9][0-9]{0,3})$'
  THEN RAISE EXCEPTION 'HF132_INPUT_DENIED'; END IF;
  SELECT v.document,v.source_revision,v.snapshot_sha256 INTO source_document,source_revision,source_digest
  FROM hft_phase1.inventory_source_snapshot v WHERE (v.host_entity,v.host_site,v.host_warehouse)=(he,hs,hw)
  ORDER BY v.source_revision DESC LIMIT 1;
  IF NOT FOUND THEN RETURN jsonb_build_object('state','SOURCE_EMPTY','rows','[]'::jsonb,'sourceColumns','[]'::jsonb); END IF;
  source_columns:=CASE WHEN p->>'sheet'='Candidates' THEN '[]'::jsonb WHEN p->>'sheet'='Current Stock' THEN source_document->'sourceHeaders'->'Current Stock'->5 ELSE source_document->'sourceHeaders'->(p->>'sheet') END;
  IF jsonb_typeof(source_columns) IS DISTINCT FROM 'array' THEN source_columns:='[]'::jsonb; END IF;
  IF jsonb_array_length(source_columns)>100 THEN RAISE EXCEPTION 'HF155_SOURCE_COLUMN_LIMIT'; END IF;
  SELECT coalesce(jsonb_agg(x.value ORDER BY x.ord),'[]'::jsonb) INTO rows FROM (
   SELECT (r.value-'raw')||jsonb_build_object('masterPresent',i.item_code IS NOT NULL,'masterUom',i.uom,'masterTracking',i.control_type,'sourceValues',CASE WHEN p->>'sheet'<>'Candidates' AND jsonb_typeof(r.value->'raw')='array' THEN r.value->'raw' ELSE '[]'::jsonb END) AS value,r.ord
   FROM jsonb_array_elements(source_document->'rows') WITH ORDINALITY r(value,ord)
   LEFT JOIN hft.item i ON i.legal_entity_id=he AND i.item_code=r.value->>'code' AND i.active
   WHERE r.value->>'sheet'=p->>'sheet'
    AND position(lower(p->>'query') IN lower(coalesce(r.value->>'name','')||' '||coalesce(r.value->>'code','')||' '||coalesce(r.value->>'status','')))>0
   ORDER BY r.ord OFFSET (p->>'offset')::int LIMIT 101) x;
  RETURN jsonb_build_object('state','SOURCE_VERIFIED','sourceTitle',source_document->>'sourceTitle','sourceRevision',source_revision,
   'snapshotSha256',source_digest,'summary',source_document->'summary','sourceColumns',source_columns,'rows',rows);
 END IF;
 IF action IN('PLAN_DIRECTORY','PLAN_DETAIL','PLAN_SOURCE') THEN RETURN hft_phase1.plan_read_v1(p,he,hs,hw,sub,emp,person); END IF;
 IF action='LIST' THEN
  IF (SELECT count(*) FROM jsonb_object_keys(p))<>(CASE WHEN kind='ITEM' AND p ? 'itemGroup' THEN 8 ELSE 7 END) OR p->>'query' IS NULL OR length(p->>'query')>80 OR p->>'after' IS NULL OR length(p->>'after')>128 OR (p ? 'itemGroup' AND (kind<>'ITEM' OR jsonb_typeof(p->'itemGroup')<>'string' OR length(p->>'itemGroup')>128)) THEN RAISE EXCEPTION 'HF132_INPUT_DENIED'; END IF;
  IF kind='EMPLOYEE' THEN
   SELECT COALESCE(jsonb_agg(to_jsonb(x) ORDER BY x."code"),'[]'::jsonb) INTO rows FROM (
    SELECT ee.employee_id AS code,ee.legal_entity_id AS "homeEntity",ee.site_id AS "homeSite",ee.full_name AS "fullName",ee.department,ee.designation,ee.active,ee.version::text AS version,r.email,
     COALESCE(r.google_subject IS NOT NULL,false) AS bound,sh.ordinary_role AS "sharedRole",sh.ordinary_roles AS "sharedRoles",sh.revision::text AS "sharedRevision",sh.active AS "sharedActive"
    FROM hft.employee ee LEFT JOIN hft_employee_login.employee_login_registration r USING(legal_entity_id,employee_id)
    LEFT JOIN hft_phase1.host_assignment sh ON (sh.home_entity,sh.employee_id,sh.host_entity,sh.host_site,sh.host_warehouse)=(ee.legal_entity_id,ee.employee_id,he,hs,hw)
    WHERE ((ee.legal_entity_id=he AND ee.site_id=hs) OR sh.employee_id IS NOT NULL)
    AND (ee.employee_id COLLATE "C")>p->>'after' AND (position(lower(p->>'query') IN lower(ee.employee_id))>0 OR position(lower(p->>'query') IN lower(ee.full_name))>0)
    ORDER BY ee.employee_id COLLATE "C" LIMIT 101) x;
  ELSIF kind='ITEM' THEN
   SELECT v.document INTO source_document FROM hft_phase1.inventory_source_snapshot v WHERE (v.host_entity,v.host_site,v.host_warehouse)=(he,hs,hw) ORDER BY v.source_revision DESC LIMIT 1;
   WITH source_groups AS MATERIALIZED (
    SELECT x->>'code' code,array_agg(DISTINCT btrim(x->'raw'->>((h.ord-1)::int)) ORDER BY btrim(x->'raw'->>((h.ord-1)::int))) item_groups
    FROM jsonb_array_elements(coalesce(source_document->'rows','[]'::jsonb)) x
    CROSS JOIN LATERAL jsonb_array_elements(coalesce(source_document->'sourceHeaders'->'Opening','[]'::jsonb)) WITH ORDINALITY h(header,ord)
    WHERE x->>'sheet'='Opening' AND h.header=to_jsonb('Item Group'::text) AND coalesce(x->>'code','')<>'' AND coalesce(btrim(x->'raw'->>((h.ord-1)::int)),'')<>'' AND length(btrim(x->'raw'->>((h.ord-1)::int)))<=128
    GROUP BY x->>'code'
   ), directory AS MATERIALIZED (
    SELECT i.*,coalesce(g.item_groups,ARRAY[]::text[]) item_groups FROM hft.item i LEFT JOIN source_groups g ON g.code=i.item_code WHERE i.legal_entity_id=he
   ), page AS (
    SELECT * FROM directory i WHERE i.item_code COLLATE "C">p->>'after' AND (position(lower(p->>'query') IN lower(i.item_code))>0 OR position(lower(p->>'query') IN lower(coalesce(i.description,'')))>0)
    AND (coalesce(p->>'itemGroup','')='' OR p->>'itemGroup'=ANY(i.item_groups)) ORDER BY i.item_code COLLATE "C" LIMIT 101
   )
   SELECT coalesce((SELECT jsonb_agg(g ORDER BY g COLLATE "C") FROM (SELECT DISTINCT unnest(item_groups) g FROM directory) options),'[]'::jsonb),
    coalesce((SELECT jsonb_agg(to_jsonb(x) ORDER BY x.code COLLATE "C") FROM (
     SELECT i.item_code AS code,i.description,i.uom,i.control_type AS tracking,i.active,i.version::text AS version,i.item_groups AS "itemGroups",
      (SELECT coalesce(jsonb_agg(to_jsonb(v) ORDER BY v.version_code),'[]'::jsonb) FROM hft.item_version_catalog v WHERE (v.legal_entity_id,v.item_code)=(i.legal_entity_id,i.item_code)) AS versions,
      CASE WHEN NOT i.active OR EXISTS(SELECT 1 FROM hft.stock_hold h WHERE (h.legal_entity_id,h.site_id,h.warehouse_id)=(he,hs,hw) AND h.active AND (h.item_code IS NULL OR h.item_code=i.item_code)) THEN '0' ELSE
       (SELECT coalesce(sum(greatest(sa.qty_micro::numeric-sa.reserved_micro::numeric,0)),0)::text FROM hft.stock_account sa JOIN hft.item_version_catalog v ON (v.legal_entity_id,v.item_code,v.version_code)=(sa.legal_entity_id,sa.item_code,sa.product_version_code) AND v.state='ACTIVE'
        WHERE (sa.legal_entity_id,sa.site_id,sa.warehouse_id,sa.item_code)=(he,hs,hw,i.item_code) AND sa.account_kind='AVAILABLE' AND sa.condition='GOOD' AND sa.custodian_employee_id='') END AS "availableMicro"
     FROM page i) x),'[]'::jsonb) INTO group_options,rows;
  ELSIF kind='LOCATION' THEN
   SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.code COLLATE "C"),'[]'::jsonb) INTO rows FROM (
    SELECT l.location_id AS code,coalesce(l.display_name,l.location_id) AS "displayName",coalesce(l.parent_location_id,'') AS "parentLocation",l.active,l.version::text AS version,
    NOT EXISTS(SELECT 1 FROM hft.location c WHERE (c.legal_entity_id,c.warehouse_id,c.parent_location_id)=(l.legal_entity_id,l.warehouse_id,l.location_id)) AS leaf
    FROM hft.location l WHERE (l.legal_entity_id,l.warehouse_id)=(he,hw) AND l.location_id COLLATE "C">p->>'after'
    AND (position(lower(p->>'query') IN lower(l.location_id||' '||coalesce(l.display_name,'')))>0)
    ORDER BY l.location_id COLLATE "C" LIMIT 101) x;
  ELSIF kind='WAREHOUSE' THEN
   SELECT coalesce(jsonb_agg(to_jsonb(x)),'[]'::jsonb) INTO rows FROM (
    SELECT w.warehouse_id AS code,w.name AS "displayName",w.active,w.version::text AS version
    FROM hft.warehouse w WHERE (w.legal_entity_id,w.site_id,w.warehouse_id)=(he,hs,hw) AND w.warehouse_id COLLATE "C">p->>'after'
    AND position(lower(p->>'query') IN lower(w.warehouse_id||' '||w.name))>0) x;
  ELSIF kind='SUPPLIER' THEN
   SELECT COALESCE(jsonb_agg(to_jsonb(x) ORDER BY x.code COLLATE "C"),'[]'::jsonb) INTO rows FROM (
    SELECT s.supplier_id AS code,s.legal_name AS "legalName",s.active,s.version::text AS version,CASE WHEN dispatch_access THEN coalesce((SELECT jsonb_build_object('contactPerson',c.contact_person,'mobile',c.mobile,'email',c.email,'address',c.address,'gstNumber',c.gst_number) FROM hft_phase1.supplier_contact_revision c WHERE (c.legal_entity_id,c.supplier_id)=(s.legal_entity_id,s.supplier_id) AND c.supplier_version<=s.version ORDER BY c.supplier_version DESC LIMIT 1),'{}'::jsonb) ELSE NULL END AS contact FROM hft.supplier s WHERE s.legal_entity_id=he
    AND s.supplier_id COLLATE "C">p->>'after' AND (position(lower(p->>'query') IN lower(s.supplier_id))>0 OR position(lower(p->>'query') IN lower(s.legal_name))>0)
    ORDER BY s.supplier_id COLLATE "C" LIMIT 101) x;
  ELSE RAISE EXCEPTION 'HF132_KIND_DENIED'; END IF;
  RETURN jsonb_build_object('state','LIST_VERIFIED','kind',kind,'rows',rows)||CASE WHEN kind='ITEM' THEN jsonb_build_object('groupOptions',coalesce(group_options,'[]'::jsonb)) ELSE '{}'::jsonb END;
 END IF;
 IF action='RECONCILE' THEN
  IF (SELECT count(*) FROM jsonb_object_keys(p))<>5 THEN RAISE EXCEPTION 'HF132_INPUT_DENIED'; END IF;
  SELECT * INTO previous FROM hft_phase1.operation o WHERE o.request_id=(p->>'requestId')::uuid AND o.actor_subject=sub AND (o.host_entity,o.host_site,o.host_warehouse)=(he,hs,hw);
  IF NOT FOUND THEN RETURN jsonb_build_object('state','NOT_FOUND'); END IF;
  IF previous.result->>'kind'='SUPPLIER' AND jsonb_typeof(previous.result->'after'->'contact')='object' AND NOT EXISTS(SELECT 1 FROM hft_phase1.supplier_contact_revision c WHERE c.request_id=previous.request_id AND c.legal_entity_id=previous.host_entity AND c.supplier_id=previous.result->>'code' AND c.supplier_version=(previous.result->'after'->>'version')::bigint AND jsonb_build_object('contactPerson',c.contact_person,'mobile',c.mobile,'email',c.email,'address',c.address,'gstNumber',c.gst_number)=previous.result->'after'->'contact') THEN RAISE EXCEPTION 'HF162_CONTACT_READBACK_DENIED'; END IF;
  RETURN previous.result;
 END IF;
 IF action NOT IN('CREATE','EDIT','DEACTIVATE','CREATE_SHARED','SHARE_ROLE','REVOKE_SHARED','CREATE_VERSION','ACTIVATE_VERSION','RETIRE_VERSION','LOCATION_MOVE','LOCATION_DEACTIVATE','LOCATION_REACTIVATE','DRONE_CREATE','DRONE_EDIT','BOM_CREATE','BOM_REVISE','BOM_ACTIVATE','DISPATCH_DRAFT_SAVE') OR p->>'requestId' IS NULL
 OR p->>'expectedVersion' IS NULL OR p->>'expectedVersion'!~'^(0|[1-9][0-9]{0,15})$'
 OR code IS NULL OR code!~'^[A-Za-z0-9][A-Za-z0-9._:-]{1,127}$'
 THEN RAISE EXCEPTION 'HF132_INPUT_DENIED'; END IF;
 rid:=(p->>'requestId')::uuid;expected:=(p->>'expectedVersion')::bigint;
 digest:=encode(sha256(convert_to(p::text,'UTF8')),'hex');
 SELECT * INTO previous FROM hft_phase1.operation o WHERE o.request_id=rid;
 IF FOUND THEN
  IF previous.actor_subject<>sub OR previous.payload_sha256<>digest OR (previous.host_entity,previous.host_site,previous.host_warehouse)<>(he,hs,hw) THEN RAISE EXCEPTION 'HF132_REQUEST_CONFLICT' USING ERRCODE='23505'; END IF;
  RETURN previous.result;
 END IF;
 IF kind='EMPLOYEE' THEN
  IF action IN('CREATE_SHARED','SHARE_ROLE') THEN
   -- Keep the accepted singleton request shape; the new array is a canonical, nonempty ordinary role set.
   IF p ? 'ordinaryRoles' THEN
    IF p ? 'ordinaryRole' OR jsonb_typeof(p->'ordinaryRoles') IS DISTINCT FROM 'string' OR length(p->>'ordinaryRoles')>512 THEN RAISE EXCEPTION 'HF149_ROLE_SET_DENIED' USING ERRCODE='42501'; END IF;
    BEGIN role_json:=(p->>'ordinaryRoles')::jsonb;
    EXCEPTION WHEN invalid_text_representation THEN RAISE EXCEPTION 'HF149_ROLE_SET_DENIED' USING ERRCODE='42501'; END;
    IF jsonb_typeof(role_json) IS DISTINCT FROM 'array' OR jsonb_array_length(role_json) NOT BETWEEN 1 AND 7 THEN RAISE EXCEPTION 'HF149_ROLE_SET_DENIED' USING ERRCODE='42501'; END IF;
    IF EXISTS(SELECT 1 FROM jsonb_array_elements(role_json) r WHERE jsonb_typeof(r)<>'string') THEN RAISE EXCEPTION 'HF149_ROLE_SET_DENIED' USING ERRCODE='42501'; END IF;
    SELECT array_agg(r ORDER BY r COLLATE "C") INTO requested_roles FROM jsonb_array_elements_text(role_json) r;
   ELSE
    IF jsonb_typeof(p->'ordinaryRole') IS DISTINCT FROM 'string' THEN RAISE EXCEPTION 'HF149_ROLE_SET_DENIED' USING ERRCODE='42501'; END IF;
    requested_roles:=ARRAY[p->>'ordinaryRole'];
   END IF;
   IF NOT (requested_roles IS NOT NULL AND array_ndims(requested_roles)=1 AND array_lower(requested_roles,1)=1 AND cardinality(requested_roles) BETWEEN 1 AND 7 AND array_position(requested_roles,NULL) IS NULL AND requested_roles=array_remove(ARRAY[CASE WHEN 'INVENTORY_AUDITOR'=ANY(requested_roles) THEN 'INVENTORY_AUDITOR'::text END,CASE WHEN 'PLANNING_VIEWER'=ANY(requested_roles) THEN 'PLANNING_VIEWER'::text END,CASE WHEN 'PROCUREMENT'=ANY(requested_roles) THEN 'PROCUREMENT'::text END,CASE WHEN 'QC_INSPECTOR'=ANY(requested_roles) THEN 'QC_INSPECTOR'::text END,CASE WHEN 'STORES_IN_CHARGE'=ANY(requested_roles) THEN 'STORES_IN_CHARGE'::text END,CASE WHEN 'STORES_OPERATOR'=ANY(requested_roles) THEN 'STORES_OPERATOR'::text END,CASE WHEN 'VIEWER'=ANY(requested_roles) THEN 'VIEWER'::text END],NULL) AND NOT (requested_roles&&ARRAY['STORES_IN_CHARGE','STORES_OPERATOR'] AND 'QC_INSPECTOR'=ANY(requested_roles))) THEN RAISE EXCEPTION 'HF149_ROLE_SET_DENIED' USING ERRCODE='42501'; END IF;
  END IF;
  IF action IN('CREATE','CREATE_SHARED') THEN
   IF expected<>0 OR code=emp OR EXISTS(SELECT 1 FROM hft.employee ee WHERE ee.employee_id=code) THEN RAISE EXCEPTION 'HF132_EMPLOYEE_DUPLICATE' USING ERRCODE='23505'; END IF;
   FOREACH f IN ARRAY ARRAY['fullName','department','designation','email'] LOOP
    IF jsonb_typeof(p->f) IS DISTINCT FROM 'string' OR length(btrim(p->>f)) NOT BETWEEN 1 AND 254 OR p->>f~'[[:cntrl:]]' THEN RAISE EXCEPTION 'HF132_INPUT_DENIED'; END IF;
   END LOOP;
   IF p->>'email'<>lower(btrim(p->>'email')) OR p->>'email'!~'^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$' THEN RAISE EXCEPTION 'HF132_EMAIL_DENIED'; END IF;
   IF action='CREATE' THEN home:=he;hsite:=hs;
   ELSE
    IF home IS NULL OR hsite IS NULL OR home=he OR requested_roles IS NULL THEN RAISE EXCEPTION 'HF132_SHARED_ROLE_DENIED' USING ERRCODE='42501'; END IF;
    -- The administrative site is explicitly not a physical worksite.
    IF home!~'^[A-Z0-9][A-Z0-9._-]{1,63}$' OR jsonb_typeof(p->'homeLegalName') IS DISTINCT FROM 'string' OR length(btrim(p->>'homeLegalName')) NOT BETWEEN 1 AND 254 OR p->>'homeLegalName'~'[[:cntrl:]]' THEN RAISE EXCEPTION 'HF132_INPUT_DENIED'; END IF;
    IF NOT EXISTS(SELECT 1 FROM hft.legal_entity le WHERE le.id=home) THEN
     IF hsite<>'EMPLOYMENT-ADMIN' THEN RAISE EXCEPTION 'HF132_HOME_EMPLOYER_SITE_REQUIRED'; END IF;
     INSERT INTO hft.legal_entity(id,name) VALUES(home,btrim(p->>'homeLegalName'));
    END IF;
    IF NOT EXISTS(SELECT 1 FROM hft.legal_entity le WHERE le.id=home AND le.active AND le.name=btrim(p->>'homeLegalName')) THEN RAISE EXCEPTION 'HF132_HOME_EMPLOYER_SITE_REQUIRED'; END IF;
    IF NOT EXISTS(SELECT 1 FROM hft.site st WHERE st.legal_entity_id=home AND st.id=hsite) THEN
     IF hsite<>'EMPLOYMENT-ADMIN' OR EXISTS(SELECT 1 FROM hft.site st WHERE st.legal_entity_id=home) THEN RAISE EXCEPTION 'HF132_HOME_EMPLOYER_SITE_REQUIRED'; END IF;
     INSERT INTO hft.site(legal_entity_id,id,name,active) VALUES(home,hsite,'Employment administration (no physical worksite assigned)',true);
    END IF;
    IF NOT EXISTS(SELECT 1 FROM hft.site st WHERE st.legal_entity_id=home AND st.id=hsite AND st.active) THEN RAISE EXCEPTION 'HF132_HOME_EMPLOYER_SITE_REQUIRED'; END IF;
   END IF;
   IF EXISTS(SELECT 1 FROM hft_employee_login.employee_login_registration r WHERE r.email=p->>'email') THEN RAISE EXCEPTION 'HF132_EMAIL_DUPLICATE' USING ERRCODE='23505'; END IF;
   binding:='EMP-'||gen_random_uuid()::text;person_key:='PERSON-'||gen_random_uuid()::text;
   INSERT INTO hft.employee(legal_entity_id,employee_id,site_id,full_name,department,designation,active) VALUES(home,code,hsite,btrim(p->>'fullName'),btrim(p->>'department'),btrim(p->>'designation'),true) RETURNING * INTO target;
   INSERT INTO hft_app_roles.identity_binding(subject,legal_entity_id,employee_id,person_id,active) VALUES(binding,home,code,person_key,true);
   INSERT INTO hft_employee_login.employee_login_registration(legal_entity_id,employee_id,subject,person_id,email) VALUES(home,code,binding,person_key,p->>'email');
   INSERT INTO hft_employee_login.employee_login_event(legal_entity_id,employee_id,version,action,actor_subject,reason,new_email) VALUES(home,code,1,'REGISTER',sub,'Owner Admin employee creation',p->>'email');
   IF action='CREATE_SHARED' THEN
    INSERT INTO hft_phase1.host_assignment(home_entity,employee_id,host_entity,host_site,host_warehouse,ordinary_role,revision,active,ordinary_roles) VALUES(home,code,he,hs,hw,requested_roles[1],1,true,requested_roles);
   END IF;
  ELSIF action IN('SHARE_ROLE','REVOKE_SHARED') THEN
   IF home IS NULL OR home=he OR code=emp THEN RAISE EXCEPTION 'HF132_SHARED_ROLE_DENIED' USING ERRCODE='42501'; END IF;
   SELECT to_jsonb(sh) INTO before_row FROM hft_phase1.host_assignment sh WHERE (sh.home_entity,sh.employee_id,sh.host_entity,sh.host_site,sh.host_warehouse)=(home,code,he,hs,hw);
   IF (before_row IS NULL AND (expected<>0 OR action<>'SHARE_ROLE')) OR (before_row IS NOT NULL AND (before_row->>'revision')::bigint<>expected) THEN RAISE EXCEPTION 'HF132_REVISION_CONFLICT' USING ERRCODE='23505'; END IF;
   IF action='SHARE_ROLE' THEN
    IF requested_roles IS NULL OR NOT EXISTS(SELECT 1 FROM hft.employee ee WHERE ee.legal_entity_id=home AND ee.employee_id=code AND ee.active) THEN RAISE EXCEPTION 'HF132_SHARED_ROLE_DENIED' USING ERRCODE='42501'; END IF;
    IF before_row IS NULL THEN
     IF NOT EXISTS(SELECT 1 FROM hft_employee_login.employee_login_registration r WHERE r.legal_entity_id=home AND r.employee_id=code) THEN RAISE EXCEPTION 'HF132_SHARED_IDENTITY_REQUIRED' USING ERRCODE='42501'; END IF;
     INSERT INTO hft_phase1.host_assignment(home_entity,employee_id,host_entity,host_site,host_warehouse,ordinary_role,revision,active,ordinary_roles) VALUES(home,code,he,hs,hw,requested_roles[1],1,true,requested_roles) RETURNING to_jsonb(host_assignment) INTO after_row;
    ELSE
     UPDATE hft_phase1.host_assignment sh SET ordinary_role=requested_roles[1],ordinary_roles=requested_roles,active=true,revision=revision+1 WHERE (sh.home_entity,sh.employee_id,sh.host_entity,sh.host_site,sh.host_warehouse)=(home,code,he,hs,hw) RETURNING to_jsonb(sh) INTO after_row;
    END IF;
   ELSE
    UPDATE hft_phase1.host_assignment sh SET active=false,revision=revision+1 WHERE (sh.home_entity,sh.employee_id,sh.host_entity,sh.host_site,sh.host_warehouse)=(home,code,he,hs,hw) AND active RETURNING to_jsonb(sh) INTO after_row;
    IF after_row IS NULL THEN RAISE EXCEPTION 'HF132_REVISION_CONFLICT' USING ERRCODE='23505'; END IF;
   END IF;
  ELSE
   -- Host admin cannot edit another company's employment, or their own/admin account.
   IF code=emp OR action NOT IN('EDIT','DEACTIVATE') THEN RAISE EXCEPTION 'HF132_EMPLOYEE_ACCESS_DENIED' USING ERRCODE='42501'; END IF;
   SELECT * INTO target FROM hft.employee ee WHERE ee.legal_entity_id=he AND ee.employee_id=code AND ee.site_id=hs AND ee.active AND ee.version=expected;
   IF NOT FOUND THEN RAISE EXCEPTION 'HF132_REVISION_CONFLICT' USING ERRCODE='23505'; END IF;
   IF EXISTS(SELECT 1 FROM hft_app_roles.assignment x CROSS JOIN LATERAL jsonb_array_elements(x.snapshot->'periods') per WHERE x.legal_entity_id=he AND x.employee_id=code AND (per->>'to' IS NULL OR (per->>'to')::timestamptz>now_at) AND per->'roles' ?| ARRAY['OWNER_ADMIN','ROLE_ADMINISTRATOR']) THEN RAISE EXCEPTION 'HF132_PRIVILEGED_EMPLOYEE_DENIED' USING ERRCODE='42501'; END IF;
   before_row:=to_jsonb(target);
   IF action='EDIT' THEN
    FOREACH f IN ARRAY ARRAY['fullName','department','designation'] LOOP
     IF jsonb_typeof(p->f) IS DISTINCT FROM 'string' OR length(btrim(p->>f)) NOT BETWEEN 1 AND 254 OR p->>f~'[[:cntrl:]]' THEN RAISE EXCEPTION 'HF132_INPUT_DENIED'; END IF;
    END LOOP;
    UPDATE hft.employee SET full_name=btrim(p->>'fullName'),department=btrim(p->>'department'),designation=btrim(p->>'designation'),version=version+1,updated_at=clock_timestamp()
    WHERE legal_entity_id=he AND employee_id=code AND version=expected RETURNING * INTO target;
   ELSE
    IF EXISTS(SELECT 1 FROM hft.employee_custody c WHERE c.custody_employee_entity_id=he AND c.employee_id=code AND c.issued_micro>c.returned_micro) THEN RAISE EXCEPTION 'HF132_OPEN_CUSTODY_DENIED'; END IF;
    UPDATE hft.employee SET active=false,version=version+1,updated_at=clock_timestamp() WHERE legal_entity_id=he AND employee_id=code AND version=expected RETURNING * INTO target;
   END IF;
  END IF;
  IF action NOT IN('SHARE_ROLE','REVOKE_SHARED') THEN
   after_row:=jsonb_build_object('legalEntityId',target.legal_entity_id,'employeeId',target.employee_id,'siteId',target.site_id,'fullName',target.full_name,'department',target.department,'designation',target.designation,'active',target.active,'version',target.version::text);
   INSERT INTO hft.employee_revision(legal_entity_id,employee_id,version,snapshot,actor_subject) VALUES(target.legal_entity_id,target.employee_id,target.version,after_row,sub);
  END IF;
 ELSIF kind='DISPATCH_DOCUMENT' AND action='DISPATCH_DRAFT_SAVE' THEN
  IF EXISTS(SELECT FROM hft_phase1_inventory.dispatch_receipt_v1 v WHERE (v.host_entity,v.host_site,v.host_warehouse,v.code)=(he,hs,hw,p->>'code'))
  THEN RAISE EXCEPTION 'HF165_ALREADY_POSTED' USING ERRCODE='23505'; END IF;
  IF (SELECT count(*) FROM jsonb_object_keys(p))<>9 OR jsonb_typeof(p->'payload') IS DISTINCT FROM 'string' OR length(p->>'payload')>6500 OR expected>1000000 THEN RAISE EXCEPTION 'HF132_INPUT_DENIED'; END IF;
  BEGIN draft_doc:=(p->>'payload')::jsonb; EXCEPTION WHEN invalid_text_representation THEN RAISE EXCEPTION 'HF132_INPUT_DENIED'; END;
  IF jsonb_typeof(draft_doc) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'HF132_INPUT_DENIED'; END IF;
  IF (SELECT count(*) FROM jsonb_object_keys(draft_doc))<>23
   OR jsonb_typeof(draft_doc->'documentType') IS DISTINCT FROM 'string' OR length(draft_doc->>'documentType')>24 OR draft_doc->>'documentType'~'[[:cntrl:]]' OR length(btrim(draft_doc->>'documentType'))=0
 OR jsonb_typeof(draft_doc->'documentNumber') IS DISTINCT FROM 'string' OR length(draft_doc->>'documentNumber')>32 OR draft_doc->>'documentNumber'~'[[:cntrl:]]'
 OR jsonb_typeof(draft_doc->'documentDate') IS DISTINCT FROM 'string' OR length(draft_doc->>'documentDate')>10 OR draft_doc->>'documentDate'~'[[:cntrl:]]'
 OR jsonb_typeof(draft_doc->'consignorName') IS DISTINCT FROM 'string' OR length(draft_doc->>'consignorName')>160 OR draft_doc->>'consignorName'~'[[:cntrl:]]' OR length(btrim(draft_doc->>'consignorName'))=0
 OR jsonb_typeof(draft_doc->'consignorAddress') IS DISTINCT FROM 'string' OR length(draft_doc->>'consignorAddress')>300 OR draft_doc->>'consignorAddress'~'[[:cntrl:]]' OR length(btrim(draft_doc->>'consignorAddress'))=0
 OR jsonb_typeof(draft_doc->'consignorGstin') IS DISTINCT FROM 'string' OR length(draft_doc->>'consignorGstin')>15 OR draft_doc->>'consignorGstin'~'[[:cntrl:]]'
 OR jsonb_typeof(draft_doc->'consigneeName') IS DISTINCT FROM 'string' OR length(draft_doc->>'consigneeName')>160 OR draft_doc->>'consigneeName'~'[[:cntrl:]]' OR length(btrim(draft_doc->>'consigneeName'))=0
 OR jsonb_typeof(draft_doc->'consigneeAddress') IS DISTINCT FROM 'string' OR length(draft_doc->>'consigneeAddress')>300 OR draft_doc->>'consigneeAddress'~'[[:cntrl:]]' OR length(btrim(draft_doc->>'consigneeAddress'))=0
 OR jsonb_typeof(draft_doc->'consigneeGstin') IS DISTINCT FROM 'string' OR length(draft_doc->>'consigneeGstin')>15 OR draft_doc->>'consigneeGstin'~'[[:cntrl:]]'
 OR jsonb_typeof(draft_doc->'placeOfSupply') IS DISTINCT FROM 'string' OR length(draft_doc->>'placeOfSupply')>100 OR draft_doc->>'placeOfSupply'~'[[:cntrl:]]'
 OR jsonb_typeof(draft_doc->'movementReason') IS DISTINCT FROM 'string' OR length(draft_doc->>'movementReason')>160 OR draft_doc->>'movementReason'~'[[:cntrl:]]' OR length(btrim(draft_doc->>'movementReason'))=0
 OR jsonb_typeof(draft_doc->'transportMode') IS DISTINCT FROM 'string' OR length(draft_doc->>'transportMode')>20 OR draft_doc->>'transportMode'~'[[:cntrl:]]' OR length(btrim(draft_doc->>'transportMode'))=0
 OR jsonb_typeof(draft_doc->'transporterName') IS DISTINCT FROM 'string' OR length(draft_doc->>'transporterName')>120 OR draft_doc->>'transporterName'~'[[:cntrl:]]'
 OR jsonb_typeof(draft_doc->'transporterId') IS DISTINCT FROM 'string' OR length(draft_doc->>'transporterId')>32 OR draft_doc->>'transporterId'~'[[:cntrl:]]'
 OR jsonb_typeof(draft_doc->'vehicleNo') IS DISTINCT FROM 'string' OR length(draft_doc->>'vehicleNo')>32 OR draft_doc->>'vehicleNo'~'[[:cntrl:]]'
 OR jsonb_typeof(draft_doc->'transportDocumentNo') IS DISTINCT FROM 'string' OR length(draft_doc->>'transportDocumentNo')>48 OR draft_doc->>'transportDocumentNo'~'[[:cntrl:]]'
 OR jsonb_typeof(draft_doc->'transportDocumentDate') IS DISTINCT FROM 'string' OR length(draft_doc->>'transportDocumentDate')>10 OR draft_doc->>'transportDocumentDate'~'[[:cntrl:]]'
 OR jsonb_typeof(draft_doc->'ewayBillNo') IS DISTINCT FROM 'string' OR length(draft_doc->>'ewayBillNo')>12 OR draft_doc->>'ewayBillNo'~'[[:cntrl:]]'
 OR jsonb_typeof(draft_doc->'ewayBillDate') IS DISTINCT FROM 'string' OR length(draft_doc->>'ewayBillDate')>10 OR draft_doc->>'ewayBillDate'~'[[:cntrl:]]'
 OR jsonb_typeof(draft_doc->'ewayBillValidUntil') IS DISTINCT FROM 'string' OR length(draft_doc->>'ewayBillValidUntil')>10 OR draft_doc->>'ewayBillValidUntil'~'[[:cntrl:]]'
 OR jsonb_typeof(draft_doc->'movementReference') IS DISTINCT FROM 'string' OR length(draft_doc->>'movementReference')>128 OR draft_doc->>'movementReference'~'[[:cntrl:]]'
 OR jsonb_typeof(draft_doc->'remarks') IS DISTINCT FROM 'string' OR length(draft_doc->>'remarks')>240 OR draft_doc->>'remarks'~'[[:cntrl:]]'
   OR draft_doc->>'documentType' NOT IN('DELIVERY_CHALLAN','TAX_INVOICE','OTHER')
   OR draft_doc->>'transportMode' NOT IN('ROAD','RAIL','AIR','SHIP','NOT_DECIDED')
   OR (draft_doc->>'documentType'='DELIVERY_CHALLAN' AND length(draft_doc->>'documentNumber')>16)
   OR (draft_doc->>'consignorGstin'<>'' AND draft_doc->>'consignorGstin'!~'^[0-9A-Z]{15}$')
   OR (draft_doc->>'consigneeGstin'<>'' AND draft_doc->>'consigneeGstin'!~'^[0-9A-Z]{15}$')
   OR (draft_doc->>'ewayBillNo'<>'' AND (draft_doc->>'ewayBillNo'!~'^[0-9]{12}$' OR draft_doc->>'ewayBillDate'=''))
   OR jsonb_typeof(draft_doc->'lines') IS DISTINCT FROM 'array'
  THEN RAISE EXCEPTION 'HF132_INPUT_DENIED'; END IF;
  IF jsonb_array_length(draft_doc->'lines') NOT BETWEEN 1 AND 12 THEN RAISE EXCEPTION 'HF132_INPUT_DENIED'; END IF;
  FOREACH f IN ARRAY ARRAY['documentDate','transportDocumentDate','ewayBillDate','ewayBillValidUntil'] LOOP
   IF draft_doc->>f<>'' THEN
    BEGIN
     IF draft_doc->>f!~'^[0-9]{4}-[0-9]{2}-[0-9]{2}$' OR to_char((draft_doc->>f)::date,'YYYY-MM-DD')<>draft_doc->>f THEN RAISE EXCEPTION 'HF132_INPUT_DENIED'; END IF;
    EXCEPTION WHEN datetime_field_overflow OR invalid_datetime_format THEN RAISE EXCEPTION 'HF132_INPUT_DENIED'; END;
   END IF;
  END LOOP;
  IF draft_doc->>'ewayBillValidUntil'<>'' AND (draft_doc->>'ewayBillDate'='' OR draft_doc->>'ewayBillValidUntil'<draft_doc->>'ewayBillDate') THEN RAISE EXCEPTION 'HF132_INPUT_DENIED'; END IF;
  draft_lines:='[]'::jsonb;
  FOR draft_line IN SELECT value FROM jsonb_array_elements(draft_doc->'lines') LOOP
   IF jsonb_typeof(draft_line) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'HF132_INPUT_DENIED'; END IF;
   IF (SELECT count(*) FROM jsonb_object_keys(draft_line))<>9
    OR jsonb_typeof(draft_line->'itemCode') IS DISTINCT FROM 'string' OR length(draft_line->>'itemCode')>128 OR draft_line->>'itemCode'~'[[:cntrl:]]'
 OR jsonb_typeof(draft_line->'productVersion') IS DISTINCT FROM 'string' OR length(draft_line->>'productVersion')>64 OR draft_line->>'productVersion'~'[[:cntrl:]]'
 OR jsonb_typeof(draft_line->'uom') IS DISTINCT FROM 'string' OR length(draft_line->>'uom')>40 OR draft_line->>'uom'~'[[:cntrl:]]'
 OR jsonb_typeof(draft_line->'quantity') IS DISTINCT FROM 'string' OR length(draft_line->>'quantity')>32 OR draft_line->>'quantity'~'[[:cntrl:]]'
 OR jsonb_typeof(draft_line->'hsn') IS DISTINCT FROM 'string' OR length(draft_line->>'hsn')>8 OR draft_line->>'hsn'~'[[:cntrl:]]'
 OR jsonb_typeof(draft_line->'taxableValue') IS DISTINCT FROM 'string' OR length(draft_line->>'taxableValue')>24 OR draft_line->>'taxableValue'~'[[:cntrl:]]'
 OR jsonb_typeof(draft_line->'taxDetails') IS DISTINCT FROM 'string' OR length(draft_line->>'taxDetails')>100 OR draft_line->>'taxDetails'~'[[:cntrl:]]'
 OR jsonb_typeof(draft_line->'batch') IS DISTINCT FROM 'string' OR length(draft_line->>'batch')>128 OR draft_line->>'batch'~'[[:cntrl:]]'
 OR jsonb_typeof(draft_line->'serial') IS DISTINCT FROM 'string' OR length(draft_line->>'serial')>128 OR draft_line->>'serial'~'[[:cntrl:]]'
    OR draft_line->>'quantity'!~'^(0|[1-9][0-9]{0,12})(\.[0-9]{1,6})?$'
    OR (draft_line->>'hsn'<>'' AND draft_line->>'hsn'!~'^[0-9]{4,8}$')
    OR (draft_line->>'taxableValue'<>'' AND draft_line->>'taxableValue'!~'^(0|[1-9][0-9]{0,14})(\.[0-9]{1,2})?$')
   THEN RAISE EXCEPTION 'HF132_INPUT_DENIED'; END IF;
   IF (draft_line->>'quantity')::numeric<=0 OR (draft_line->>'quantity')::numeric*1000000>9223372036854775807 THEN RAISE EXCEPTION 'HF132_INPUT_DENIED'; END IF;
   SELECT i.description,i.control_type INTO draft_item_name,draft_tracking FROM hft.item i JOIN hft.item_version_catalog v USING(legal_entity_id,item_code)
   WHERE i.legal_entity_id=he AND i.item_code=draft_line->>'itemCode' AND i.active AND v.state='ACTIVE' AND v.version_code=draft_line->>'productVersion' AND i.uom=draft_line->>'uom';
   IF NOT FOUND OR draft_item_name IS NULL OR length(btrim(draft_item_name))=0 THEN RAISE EXCEPTION 'HF132_INPUT_DENIED'; END IF;
   IF (draft_line->>'batch'<>'' AND draft_tracking NOT IN('BATCH','BATCH_SERIAL')) OR (draft_line->>'serial'<>'' AND (draft_tracking NOT IN('SERIAL','BATCH_SERIAL') OR (draft_line->>'quantity')::numeric<>1)) THEN RAISE EXCEPTION 'HF132_INPUT_DENIED'; END IF;
   draft_lines:=draft_lines||jsonb_build_array(draft_line||jsonb_build_object('itemName',draft_item_name,'tracking',draft_tracking));
  END LOOP;
  SELECT o.result->'after' INTO before_row FROM hft_phase1.operation o WHERE (o.host_entity,o.host_site,o.host_warehouse)=(he,hs,hw) AND o.result->>'kind'='DISPATCH_DOCUMENT' AND o.result->>'action'='DISPATCH_DRAFT_SAVE' AND o.result->>'code'=code ORDER BY (o.result->'after'->>'revision')::bigint DESC LIMIT 1;
  IF coalesce((before_row->>'revision')::bigint,0)<>expected THEN RAISE EXCEPTION 'HF132_REVISION_CONFLICT' USING ERRCODE='23505'; END IF;
  after_row:=jsonb_build_object('revision',expected+1,'state','DRAFT','stockChanged',false,'externalEwayBillStatus',CASE WHEN draft_doc->>'ewayBillNo'='' THEN 'NOT_RECORDED' ELSE 'REFERENCE_ONLY_UNVERIFIED' END,'updatedAt',now_at,'document',jsonb_set(draft_doc,'{lines}',draft_lines));
 ELSIF kind='PLANNING' AND action IN('DRONE_CREATE','DRONE_EDIT','BOM_CREATE','BOM_REVISE','BOM_ACTIVATE') THEN
  after_row:=hft_phase1.plan_write_v1(p,he,hs,hw,sub,emp,person,rid);
 ELSIF kind='ITEM' AND action IN('CREATE_VERSION','ACTIVATE_VERSION','RETIRE_VERSION') THEN
  selected_version:=p->>'productVersion';
  IF selected_version IS NULL OR selected_version!~'^[A-Z0-9][A-Z0-9._-]{0,63}$'
  OR NOT EXISTS(SELECT 1 FROM hft.item i WHERE (i.legal_entity_id,i.item_code)=(he,code) AND i.active AND i.version=expected)
  THEN RAISE EXCEPTION 'HF138_ITEM_VERSION_DENIED' USING ERRCODE='23505'; END IF;
  IF action='CREATE_VERSION' THEN
   identity_kind_input:=p->>'identityKind';version_state_input:=p->>'versionState';
   IF identity_kind_input IS NULL OR identity_kind_input NOT IN('STOCK','STOCK_REVISION')
    OR (identity_kind_input='STOCK') IS DISTINCT FROM (selected_version='STOCK')
    OR version_state_input IS NULL OR version_state_input NOT IN('DRAFT','ACTIVE')
   THEN RAISE EXCEPTION 'HF132_INPUT_DENIED'; END IF;
   IF (SELECT count(*) FROM hft.item_version_catalog WHERE legal_entity_id=he AND item_code=code)>=100 THEN RAISE EXCEPTION 'HF138_VERSION_LIMIT'; END IF;
   INSERT INTO hft.item_version_catalog(legal_entity_id,item_code,version_code,state,created_by,identity_kind,phase1_creation_request_id,phase1_state_request_id)
   VALUES(he,code,selected_version,version_state_input,sub,identity_kind_input,rid,rid) RETURNING to_jsonb(item_version_catalog) INTO after_row;
  ELSE
   SELECT to_jsonb(v) INTO before_row FROM hft.item_version_catalog v WHERE (v.legal_entity_id,v.item_code,v.version_code)=(he,code,selected_version) AND v.identity_kind IN('STOCK','STOCK_REVISION') AND v.state=(CASE WHEN action='RETIRE_VERSION' THEN 'ACTIVE' ELSE 'DRAFT' END);
   IF NOT FOUND THEN RAISE EXCEPTION 'HF138_ITEM_VERSION_DENIED' USING ERRCODE='23505'; END IF;
   UPDATE hft.item_version_catalog SET state=CASE WHEN action='RETIRE_VERSION' THEN 'RETIRED' ELSE 'ACTIVE' END,phase1_state_request_id=rid WHERE (legal_entity_id,item_code,version_code)=(he,code,selected_version) AND state=(CASE WHEN action='RETIRE_VERSION' THEN 'ACTIVE' ELSE 'DRAFT' END)
   RETURNING to_jsonb(item_version_catalog) INTO after_row;
  END IF;
 ELSIF kind='LOCATION' AND action IN('LOCATION_MOVE','LOCATION_DEACTIVATE','LOCATION_REACTIVATE') THEN
  SELECT to_jsonb(l) INTO before_row FROM hft.location l WHERE (l.legal_entity_id,l.warehouse_id,l.location_id)=(he,hw,code) AND l.version=expected;
  IF NOT FOUND OR (action='LOCATION_REACTIVATE') IS DISTINCT FROM (before_row->>'active'='false') THEN RAISE EXCEPTION 'HF132_REVISION_CONFLICT' USING ERRCODE='23505'; END IF;
  IF action='LOCATION_MOVE' THEN
   IF p->>'parentLocation' IS NULL THEN RAISE EXCEPTION 'HF132_INPUT_DENIED'; END IF;
   parent_location:=nullif(p->>'parentLocation','');
   IF parent_location IS NOT DISTINCT FROM before_row->>'parent_location_id' THEN RAISE EXCEPTION 'HF141_LOCATION_PARENT_DENIED'; END IF;
   PERFORM hft_phase1.assert_location_unused_v1(he,hw,code);
   PERFORM hft_phase1.assert_location_parent_v1(he,hw,code,parent_location);
   UPDATE hft.location SET parent_location_id=parent_location,version=version+1 WHERE (legal_entity_id,warehouse_id,location_id)=(he,hw,code) AND version=expected RETURNING to_jsonb(location) INTO after_row;
  ELSIF action='LOCATION_DEACTIVATE' THEN
   PERFORM hft_phase1.assert_location_unused_v1(he,hw,code);
   IF EXISTS(SELECT 1 FROM hft.location l WHERE (l.legal_entity_id,l.warehouse_id,l.parent_location_id)=(he,hw,code) AND l.active) THEN RAISE EXCEPTION 'HF141_LOCATION_CHILDREN_DENIED'; END IF;
   UPDATE hft.location SET active=false,version=version+1 WHERE (legal_entity_id,warehouse_id,location_id)=(he,hw,code) AND version=expected RETURNING to_jsonb(location) INTO after_row;
  ELSE
   PERFORM hft_phase1.assert_location_parent_v1(he,hw,code,before_row->>'parent_location_id');
   UPDATE hft.location SET active=true,version=version+1 WHERE (legal_entity_id,warehouse_id,location_id)=(he,hw,code) AND version=expected RETURNING to_jsonb(location) INTO after_row;
  END IF;
 ELSIF kind='LOCATION' AND action IN('CREATE','EDIT') THEN
  name_input:=p->>'displayName';
  IF name_input IS NULL OR length(btrim(name_input)) NOT BETWEEN 1 AND 240 OR name_input~'[[:cntrl:]]' THEN RAISE EXCEPTION 'HF132_INPUT_DENIED'; END IF;
  IF action='CREATE' THEN
   parent_location:=nullif(p->>'parentLocation','');
   IF expected<>0 OR p->>'parentLocation' IS NULL OR parent_location=code OR (parent_location IS NOT NULL AND (
    NOT EXISTS(SELECT 1 FROM hft.location WHERE (legal_entity_id,warehouse_id,location_id)=(he,hw,parent_location) AND active)
    OR EXISTS(SELECT 1 FROM hft.stock_account WHERE (legal_entity_id,warehouse_id,location_key)=(he,hw,parent_location))
   )) THEN RAISE EXCEPTION 'HF138_LOCATION_PARENT_DENIED'; END IF;
   PERFORM hft_phase1.assert_location_parent_v1(he,hw,code,parent_location);
   INSERT INTO hft.location(legal_entity_id,warehouse_id,location_id,parent_location_id,display_name)
    VALUES(he,hw,code,parent_location,btrim(name_input)) RETURNING to_jsonb(location) INTO after_row;
  ELSE
   SELECT to_jsonb(l) INTO before_row FROM hft.location l WHERE (l.legal_entity_id,l.warehouse_id,l.location_id)=(he,hw,code) AND l.version=expected AND l.active;
   IF NOT FOUND THEN RAISE EXCEPTION 'HF132_REVISION_CONFLICT' USING ERRCODE='23505'; END IF;
   UPDATE hft.location SET display_name=btrim(name_input),version=version+1 WHERE (legal_entity_id,warehouse_id,location_id)=(he,hw,code) AND version=expected
   RETURNING to_jsonb(location) INTO after_row;
  END IF;
 ELSIF kind='WAREHOUSE' AND action='CREATE' THEN
  after_row:=hft_phase1.create_warehouse_v1(a,p,rid);
 ELSIF kind='WAREHOUSE' AND action='EDIT' THEN
  name_input:=p->>'displayName';
  IF code<>hw OR name_input IS NULL OR length(btrim(name_input)) NOT BETWEEN 1 AND 240 OR name_input~'[[:cntrl:]]' THEN RAISE EXCEPTION 'HF132_INPUT_DENIED'; END IF;
  SELECT to_jsonb(w) INTO before_row FROM hft.warehouse w WHERE (w.legal_entity_id,w.site_id,w.warehouse_id)=(he,hs,hw) AND w.version=expected AND w.active;
  IF NOT FOUND THEN RAISE EXCEPTION 'HF132_REVISION_CONFLICT' USING ERRCODE='23505'; END IF;
  UPDATE hft.warehouse SET name=btrim(name_input),version=version+1 WHERE (legal_entity_id,site_id,warehouse_id)=(he,hs,hw) AND version=expected RETURNING to_jsonb(warehouse) INTO after_row;
 ELSIF kind='ITEM' AND action IN('CREATE','EDIT') THEN
  IF jsonb_typeof(p->'description') IS DISTINCT FROM 'string' OR length(btrim(p->>'description')) NOT BETWEEN 1 AND 500 OR p->>'description'~'[[:cntrl:]]' THEN RAISE EXCEPTION 'HF132_INPUT_DENIED'; END IF;
  IF action='CREATE' THEN
   IF expected<>0 OR jsonb_typeof(p->'uom') IS DISTINCT FROM 'string' OR length(p->>'uom') NOT BETWEEN 1 AND 40 OR p->>'uom'<>btrim(p->>'uom') OR p->>'uom'~'[[:cntrl:]]' OR p->>'tracking' IS NULL OR p->>'tracking' NOT IN('NONE','BATCH','SERIAL','BATCH_SERIAL') THEN RAISE EXCEPTION 'HF132_INPUT_DENIED'; END IF;
   INSERT INTO hft.item(legal_entity_id,item_code,description,uom,control_type) VALUES(he,code,btrim(p->>'description'),p->>'uom',p->>'tracking') RETURNING to_jsonb(item) INTO after_row;
  ELSE
   SELECT to_jsonb(i) INTO before_row FROM hft.item i WHERE i.legal_entity_id=he AND i.item_code=code AND i.version=expected AND i.active;
   IF NOT FOUND THEN RAISE EXCEPTION 'HF132_REVISION_CONFLICT' USING ERRCODE='23505'; END IF;
   UPDATE hft.item SET description=btrim(p->>'description'),version=version+1 WHERE legal_entity_id=he AND item_code=code AND version=expected RETURNING to_jsonb(item) INTO after_row;
  END IF;
 ELSIF kind='SUPPLIER' AND action IN('CREATE','EDIT') THEN
  SELECT (SELECT jsonb_build_object('contactPerson',c.contact_person,'mobile',c.mobile,'email',c.email,'address',c.address,'gstNumber',c.gst_number) FROM hft_phase1.supplier_contact_revision c WHERE (c.legal_entity_id,c.supplier_id)=(s.legal_entity_id,s.supplier_id) AND c.supplier_version<=s.version ORDER BY c.supplier_version DESC LIMIT 1) INTO prior_contact FROM hft.supplier s WHERE (s.legal_entity_id,s.supplier_id)=(he,code);
  prior_contact:=coalesce(prior_contact,jsonb_build_object('contactPerson','','mobile','','email','','address','','gstNumber',''));
  supplier_contact:=prior_contact;
  IF p ? 'supplierContact' THEN
   IF jsonb_typeof(p->'supplierContact') IS DISTINCT FROM 'string' OR length(p->>'supplierContact')>2000 THEN RAISE EXCEPTION 'HF158_CONTACT_DENIED'; END IF;
   supplier_contact:=(p->>'supplierContact')::jsonb;
   IF jsonb_typeof(supplier_contact) IS DISTINCT FROM 'object' OR (SELECT count(*) FROM jsonb_object_keys(supplier_contact))<>5 OR NOT(supplier_contact ?& ARRAY['contactPerson','mobile','email','address','gstNumber']) OR EXISTS(SELECT 1 FROM jsonb_each(supplier_contact) j(k,v) WHERE jsonb_typeof(v)<>'string' OR (CASE WHEN k='address' THEN replace(v#>>'{}',chr(10),'') ELSE v#>>'{}' END)~'[[:cntrl:]]') OR length(supplier_contact->>'contactPerson')>160 OR length(supplier_contact->>'mobile')>32 OR length(supplier_contact->>'email')>254 OR length(supplier_contact->>'address')>500 OR length(supplier_contact->>'gstNumber')>15 OR ((supplier_contact->>'email')<>'' AND (supplier_contact->>'email')!~'^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$') OR ((supplier_contact->>'mobile')<>'' AND (supplier_contact->>'mobile')!~'^[+0-9() .-]{7,32}$') OR ((supplier_contact->>'gstNumber')<>'' AND (supplier_contact->>'gstNumber')!~'^[0-9]{2}[A-Z]{5}[0-9]{4}[A-Z][1-9A-Z]Z[0-9A-Z]$') THEN RAISE EXCEPTION 'HF158_CONTACT_DENIED'; END IF;
  END IF;
  IF EXISTS(SELECT 1 FROM hft.supplier s WHERE s.legal_entity_id=he AND s.supplier_id<>code AND (
    ((supplier_contact->>'gstNumber')<>'' AND coalesce((SELECT jsonb_build_object('contactPerson',c.contact_person,'mobile',c.mobile,'email',c.email,'address',c.address,'gstNumber',c.gst_number) FROM hft_phase1.supplier_contact_revision c WHERE (c.legal_entity_id,c.supplier_id)=(s.legal_entity_id,s.supplier_id) AND c.supplier_version<=s.version ORDER BY c.supplier_version DESC LIMIT 1)->>'gstNumber','')=supplier_contact->>'gstNumber')
    OR (action='CREATE' AND lower(btrim(s.legal_name))=lower(btrim(p->>'legalName')) AND ((supplier_contact->>'gstNumber')='' OR coalesce((SELECT jsonb_build_object('contactPerson',c.contact_person,'mobile',c.mobile,'email',c.email,'address',c.address,'gstNumber',c.gst_number) FROM hft_phase1.supplier_contact_revision c WHERE (c.legal_entity_id,c.supplier_id)=(s.legal_entity_id,s.supplier_id) AND c.supplier_version<=s.version ORDER BY c.supplier_version DESC LIMIT 1)->>'gstNumber','')='')))) THEN RAISE EXCEPTION 'HF158_SUPPLIER_DUPLICATE' USING ERRCODE='23505'; END IF;
  IF jsonb_typeof(p->'legalName') IS DISTINCT FROM 'string' OR length(btrim(p->>'legalName')) NOT BETWEEN 1 AND 500 OR p->>'legalName'~'[[:cntrl:]]' THEN RAISE EXCEPTION 'HF132_INPUT_DENIED'; END IF;
  IF action='CREATE' THEN
   IF expected<>0 THEN RAISE EXCEPTION 'HF132_REVISION_CONFLICT' USING ERRCODE='23505'; END IF;
   INSERT INTO hft.supplier(legal_entity_id,supplier_id,legal_name) VALUES(he,code,btrim(p->>'legalName')) RETURNING to_jsonb(supplier) INTO after_row;
  ELSE
   SELECT to_jsonb(s) INTO before_row FROM hft.supplier s WHERE s.legal_entity_id=he AND s.supplier_id=code AND s.version=expected AND s.active;
   IF NOT FOUND THEN RAISE EXCEPTION 'HF132_REVISION_CONFLICT' USING ERRCODE='23505'; END IF;
   UPDATE hft.supplier SET legal_name=btrim(p->>'legalName'),version=version+1 WHERE legal_entity_id=he AND supplier_id=code AND version=expected RETURNING to_jsonb(supplier) INTO after_row;
   before_row:=before_row||jsonb_build_object('contact',prior_contact);
  END IF;
  after_row:=after_row||jsonb_build_object('contact',supplier_contact);
 ELSE RAISE EXCEPTION 'HF132_ACTION_DENIED' USING ERRCODE='42501'; END IF;
 IF after_row IS NULL THEN RAISE EXCEPTION 'HF132_WRITE_NOT_APPLIED'; END IF;
 result:=jsonb_build_object('state','COMMITTED','requestId',rid::text,'kind',kind,'action',action,'code',code,'before',before_row,'after',after_row);
 IF action='CREATE_SHARED' THEN result:=result||jsonb_build_object('sharedAssignment',(SELECT to_jsonb(sh) FROM hft_phase1.host_assignment sh WHERE (sh.home_entity,sh.employee_id,sh.host_entity,sh.host_site,sh.host_warehouse)=(home,code,he,hs,hw))); END IF;
 INSERT INTO hft_phase1.operation(request_id,actor_subject,host_entity,host_site,host_warehouse,payload_sha256,result) VALUES(rid,sub,he,hs,hw,digest,result);
 IF kind='SUPPLIER' AND action IN('CREATE','EDIT') THEN
  INSERT INTO hft_phase1.supplier_contact_revision(legal_entity_id,supplier_id,supplier_version,request_id,contact_person,mobile,email,address,gst_number) VALUES(he,code,(after_row->>'version')::bigint,rid,supplier_contact->>'contactPerson',supplier_contact->>'mobile',supplier_contact->>'email',supplier_contact->>'address',supplier_contact->>'gstNumber');
 END IF;
 SET CONSTRAINTS ALL IMMEDIATE;
 RETURN result;
END $hf165$;

RESET ROLE;
SET LOCAL ROLE hft_r1_phase1_inventory_owner;
ALTER TABLE hft_phase1_inventory.operation DROP CONSTRAINT operation_action_check, ADD CONSTRAINT operation_action_check CHECK (action IN ('OPENING','TRANSFER','WAREHOUSE_TRANSFER','COUNT','RECONCILE_COUNT','INVOICE_LINE','RECEIVE','ISSUE','RETURN','BUILD','SHIP','CONSUME','ASSEMBLE','DISPATCH'));
ALTER TABLE hft_phase1_inventory.operation DROP CONSTRAINT operation_check, ADD CONSTRAINT operation_check CHECK ((((action = ANY (ARRAY['BUILD'::text,'SHIP'::text,'COUNT'::text, 'INVOICE_LINE'::text])) AND (command_uuid IS NULL) AND (count_request_id IS NULL)) OR ((action = ANY (ARRAY['CONSUME'::text,'ASSEMBLE'::text,'DISPATCH'::text,'OPENING'::text, 'TRANSFER'::text, 'WAREHOUSE_TRANSFER'::text, 'ISSUE'::text, 'RETURN'::text])) AND (command_uuid IS NOT NULL) AND (count_request_id IS NULL)) OR ((action = 'RECONCILE_COUNT'::text) AND (count_request_id IS NOT NULL)) OR ((action = 'RECEIVE'::text) AND (count_request_id IS NULL) AND (((command_uuid IS NOT NULL) AND ((result ->> 'stockChanged'::text) = 'true'::text) AND (((payload ->> 'quantityMicro'::text))::bigint > 0)) OR ((command_uuid IS NULL) AND ((result ->> 'stockChanged'::text) = 'false'::text) AND ((payload ->> 'quantityMicro'::text) = '0'::text))))));
CREATE UNIQUE INDEX hf165_unique_reference ON hft_phase1_inventory.operation(host_entity,action,(result->>'reference')) WHERE action IN('BUILD','SHIP');
CREATE UNIQUE INDEX hf165_shipped_once ON hft_phase1_inventory.operation(host_entity,host_site,host_warehouse,(payload->>'code')) WHERE action='SHIP';
CREATE INDEX hf165_group_idx ON hft_phase1_inventory.operation((payload->>'groupRequestId')) WHERE action IN('CONSUME','ASSEMBLE','DISPATCH');
CREATE VIEW hft_phase1_inventory.dispatch_receipt_v1 WITH (security_barrier=true) AS
 SELECT request_id,host_entity,host_site,host_warehouse,payload->>'code' code,recorded_at,result->'lines' lines FROM hft_phase1_inventory.operation WHERE action='SHIP';
REVOKE ALL ON hft_phase1_inventory.dispatch_receipt_v1 FROM PUBLIC;
GRANT USAGE ON SCHEMA hft_phase1_inventory TO hft_r1_phase1_owner;
GRANT SELECT ON hft_phase1_inventory.dispatch_receipt_v1 TO hft_r1_phase1_owner;
CREATE FUNCTION hft_phase1_inventory.post_part_v1(a jsonb,g jsonb,p jsonb) RETURNS void LANGUAGE plpgsql SECURITY INVOKER VOLATILE SET search_path=pg_catalog,pg_temp AS $hf165$
DECLARE
 e text:=a->>'legalEntityId'; emp text:=a->>'employeeId'; sub text:=a->>'subject'; person text:=a->>'personId';
 he text:=g->>'hostEntity'; hs text:=g->>'hostSite'; hw text:=g->>'hostWarehouse';
 req uuid:=(p->>'requestId')::uuid; payload_digest text:=encode(sha256(convert_to(p::text,'UTF8')),'hex');
 cmd_id uuid; outbox_id uuid; source_id uuid:=(p->>'accountId')::uuid; dest_id uuid; count_id uuid;
 source hft.stock_account%ROWTYPE; dest hft.stock_account%ROWTYPE; chosen hft.stock_account%ROWTYPE;
 code text:=p->>'code'; selected_version text:=p->>'productVersion'; lot text:=p->>'batch'; serial text:=p->>'serial'; loc text:=p->>'locationId';
 dest_loc text:=loc; uom text:=p->>'uom'; qty bigint:=(p->>'quantityMicro')::bigint;
 stock_kind text:=p->>'stockKind'; action text:=stock_kind; source_doc text:=p->>'groupRequestId'; source_action text:=p->>'ordinal';
 result jsonb; movements jsonb; audit_event jsonb; audit_text text; movement_digest text; affected integer;
 holder text:=''; holder_home text; original_issue text:=''; target_bucket text:='AVAILABLE'; target_condition text:='GOOD'; target_holder text:='';
 dest_site text:=hs; dest_warehouse text:=hw; serial_after_version bigint; serial_disposition text;
BEGIN
 IF stock_kind='ASSEMBLE' THEN
   IF serial<>'' THEN INSERT INTO hft.serial_registry(legal_entity_id,item_code,serial_no,warehouse_id,state,product_version_code,batch_no) VALUES(he,code,serial,hw,'AVAILABLE',selected_version,lot); END IF;
   INSERT INTO hft.stock_account(legal_entity_id,site_id,warehouse_id,item_code,product_version_code,location_key,batch_key,serial_key,condition,account_kind,custodian_employee_id,recipient_home_entity_id)
   VALUES(he,dest_site,dest_warehouse,code,selected_version,dest_loc,lot,serial,target_condition,target_bucket,target_holder,CASE WHEN target_bucket='CUSTODY' THEN NULLIF(holder_home,he) END)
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
   IF dest.recipient_home_entity_id IS DISTINCT FROM (CASE WHEN target_bucket='CUSTODY' THEN NULLIF(holder_home,he) END) THEN RAISE EXCEPTION 'HF142_CUSTODY_IDENTITY_COLLISION'; END IF;
   UPDATE hft.stock_account SET qty_micro=qty_micro+qty,version=version+1 WHERE id=dest_id AND version=dest.version AND qty_micro::numeric+qty<=9223372036854775807;
   GET DIAGNOSTICS affected=ROW_COUNT;IF affected<>1 THEN RAISE EXCEPTION 'HF133_DESTINATION_CONFLICT'; END IF;
  END IF;

 IF serial<>'' AND stock_kind<>'ASSEMBLE' THEN
  serial_disposition:=CASE WHEN stock_kind='CONSUME' THEN 'CONSUMED' ELSE 'DISPATCHED' END;
  UPDATE hft.serial_registry SET state=serial_disposition,version=version+1
   WHERE (legal_entity_id,item_code,serial_no,warehouse_id,product_version_code,batch_no,state)=(he,code,serial,hw,selected_version,lot,'AVAILABLE')
     AND custodian_employee_id IS NULL RETURNING version INTO serial_after_version;
  IF NOT FOUND THEN RAISE EXCEPTION 'HF165_SERIAL'; END IF;
 END IF;
  INSERT INTO hft.stock_command(legal_entity_id,command_id,idempotency_key,payload_sha256,kind,source_document_id,source_action_key,actor_subject,approval_id,approval_revision,payload_contract_version,warehouse_id,item_code,location_id,batch_no,serial_no,site_id,quantity_micro,product_version_code,phase1_request_id,phase1_source_account_id,phase1_destination_account_id,source_receipt_id,source_line_no,phase1_destination_site_id,phase1_destination_warehouse_id)
  VALUES(he,req::text,req::text,payload_digest,stock_kind,source_doc,source_action,sub,NULL,NULL,'HFT_PHASE1_STOCK_V1',hw,code,loc,lot,serial,hs,qty,selected_version,req,source_id,dest_id,NULL,NULL,NULL,NULL) RETURNING id INTO cmd_id;
  INSERT INTO hft.stock_entry(command_id,account_id,bucket,qty_delta_micro,employee_id,batch_no,serial_no,product_version_code,account_before_version,account_after_version)
  VALUES(cmd_id,source_id,CASE WHEN source_id IS NULL THEN 'EXTERNAL' ELSE source.account_kind END,-qty,NULLIF(holder,''),NULLIF(lot,''),NULLIF(serial,''),selected_version,source.version,source.version+1),
  (cmd_id,dest_id,CASE WHEN dest_id IS NULL THEN 'EXTERNAL' ELSE dest.account_kind END,qty,NULLIF(holder,''),NULLIF(lot,''),NULLIF(serial,''),selected_version,dest.version,dest.version+1);
  SELECT jsonb_agg(jsonb_build_object('entryId',en.id::text,'accountId',en.account_id::text,'bucket',en.bucket,'location',sa.location_key,'deltaMicro',en.qty_delta_micro::text,
    'beforeVersion',en.account_before_version::text,'afterVersion',en.account_after_version::text,'beforeMicro',CASE WHEN sa.id IS NULL THEN NULL ELSE (sa.qty_micro-en.qty_delta_micro)::text END,
    'afterMicro',sa.qty_micro::text) ORDER BY en.id),
   encode(sha256(convert_to(string_agg(en.id::text||'/'||en.bucket||'/'||COALESCE(en.account_id::text,'-')||'/'||en.qty_delta_micro::text||'/'||COALESCE(en.employee_id,'')||'/'||COALESCE(en.batch_no,'')||'/'||COALESCE(en.serial_no,''),E'\n' ORDER BY en.id),'UTF8')),'hex')
  INTO movements,movement_digest FROM hft.stock_entry en LEFT JOIN hft.stock_account sa ON sa.id=en.account_id WHERE en.command_id=cmd_id;
  result:=jsonb_build_object('state','COMMITTED','requestId',req::text,'commandId',req::text,'action',action,'kind','INVENTORY','code',code,'stockKind',stock_kind,'productVersion',selected_version,'uom',uom,'quantityMicro',qty::text,'movements',movements,'stockChanged',true,'authorizationMode','PHASE1_DIRECT');

  result:=result||jsonb_build_object('reference',p->>'reference','groupRequestId',source_doc,'revision',p->>'revision','locationId',loc,'batch',lot,'serial',serial,'movementDate',(clock_timestamp() AT TIME ZONE 'Asia/Kolkata')::date);
  IF serial_disposition IS NOT NULL THEN result:=result||jsonb_build_object('serialDisposition',serial_disposition,'serialNumber',serial,'serialRegistryAfterVersion',serial_after_version::text); END IF;
  audit_event:=jsonb_build_object('schema','HFT_PHASE1_STOCK_EVENT_V1','actor',sub,'homeEntity',e,'employeeId',emp,'personId',person,'sessionId',a->>'sessionId','payloadSha256',payload_digest,'result',result);
  audit_text:=audit_event::text;
  INSERT INTO hft.audit_outbox(command_id,canonical_event,canonical_text,canonical_sha256) VALUES(cmd_id,audit_event,audit_text,encode(sha256(convert_to(audit_text,'UTF8')),'hex')) RETURNING id INTO outbox_id;
  INSERT INTO hft.audit_delivery(outbox_id,state) VALUES(outbox_id,'PENDING');
  INSERT INTO hft.stock_command_outcome(command_id,result,committed_by) VALUES(cmd_id,result,sub);
  SELECT * INTO STRICT chosen FROM hft.stock_account WHERE id=COALESCE(source_id,dest_id);
  INSERT INTO hft.stock_command_seal(command_id,movement_sha256,audit_sha256,outcome_sha256,quantity_micro,available_account_id,available_after_micro,available_after_version,sealed_by,product_version_code,employee_id,original_issue_command_id)
  VALUES(cmd_id,movement_digest,encode(sha256(convert_to(audit_text,'UTF8')),'hex'),encode(sha256(convert_to(result::text,'UTF8')),'hex'),qty,chosen.id,chosen.qty_micro,chosen.version,sub,selected_version,holder,original_issue);
 INSERT INTO hft_phase1_inventory.operation(request_id,action,host_entity,host_site,host_warehouse,home_entity,employee_id,person_id,actor_subject,session_id,payload,payload_sha256,command_uuid,count_request_id,result)
 VALUES(req,action,he,hs,hw,e,emp,person,sub,a->>'sessionId',p,payload_digest,cmd_id,count_id,result);
  PERFORM hft_phase1_inventory.assert_seal_v1(cmd_id);
END $hf165$;
REVOKE ALL ON FUNCTION hft_phase1_inventory.post_part_v1(jsonb,jsonb,jsonb) FROM PUBLIC;
CREATE FUNCTION hft_phase1_inventory.fulfil_v1(a jsonb,p jsonb) RETURNS jsonb LANGUAGE plpgsql SECURITY INVOKER VOLATILE SET search_path=pg_catalog,pg_temp AS $hf165$
DECLARE
 he text:=p->>'hostEntity'; hs text:=p->>'hostSite'; hw text:=p->>'hostWarehouse'; sub text:=a->>'subject';
 action_name text:=p->>'action'; building boolean:=action_name IN ('BUILD_PLAN','BUILD'); preview boolean:=action_name IN ('SHIP_PLAN','BUILD_PLAN');
 doc_code text:=p->>'code'; rev text:=p->>'revision'; today date:=(clock_timestamp() AT TIME ZONE 'Asia/Kolkata')::date;
 parent_id uuid; ref text; units integer; output jsonb; receipt jsonb; draft jsonb; picks jsonb;
 needs jsonb; need jsonb; options jsonb; parts jsonb:='[]'; part jsonb; pick jsonb;
 resolved jsonb:='[]'; plan jsonb:='[]'; final_result jsonb; label text;
 i integer:=0; j integer:=0; pick_count integer:=0; used numeric; held boolean;
 acct hft.stock_account%ROWTYPE; item hft.item%ROWTYPE; stock hft.serial_registry%ROWTYPE;
BEGIN
 IF NOT (action_name IN ('BUILD_PLAN','BUILD','SHIP_PLAN','SHIP')) OR doc_code IS NULL OR doc_code!~'^[A-Za-z0-9][A-Za-z0-9._:-]{1,127}$'
 OR rev IS NULL OR EXISTS(SELECT FROM jsonb_each(p) x WHERE jsonb_typeof(x.value)<>'string') THEN RAISE EXCEPTION 'HF165_INPUT'; END IF;
 IF NOT preview THEN
  parent_id:=(p->>'requestId')::uuid;
  IF parent_id IS NULL OR p->>'kind' IS DISTINCT FROM 'INVENTORY' OR p->>'requestId'!~'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$' THEN RAISE EXCEPTION 'HF165_INPUT'; END IF;
  picks:=(p->>'picks')::jsonb;
  IF jsonb_typeof(picks) IS DISTINCT FROM 'array' OR jsonb_array_length(picks) NOT BETWEEN 1 AND 512 OR
     EXISTS(SELECT FROM jsonb_array_elements(picks) x WHERE jsonb_typeof(x)<>'object' OR NOT (x ?& ARRAY['line','accountId','version','quantityMicro'])
       OR x->>'line' IS NULL OR x->>'accountId' IS NULL OR x->>'version' IS NULL OR x->>'quantityMicro' IS NULL OR x->>'quantityMicro' !~ '^[1-9][0-9]{0,18}$'
       OR x->>'line' !~ '^[1-9][0-9]{0,2}$' OR x->>'version' !~ '^(0|[1-9][0-9]{0,18})$')
  THEN RAISE EXCEPTION 'HF165_PICKS'; END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('HFT:GATE:'||he||':'||hs||':'||hw,0));
 END IF;
 IF building THEN
  IF coalesce(p->>'units','')!~'^[1-9][0-9]{0,6}$' THEN RAISE EXCEPTION 'HF165_UNITS'; END IF;
  units:=(p->>'units')::int;
  SELECT jsonb_build_object('code',b.item_code,'productVersion',b.version_code,'name',im.description,'uom',im.uom,'tracking',im.control_type,
    'quantityMicro',(units::bigint*1000000)::text,'revisionNo',r.revision_no,'revision',rev)
  INTO output FROM hft.planning_bom_subject b
  JOIN hft.planning_bom_revision r USING(legal_entity_id,site_id,warehouse_id,bom_id)
  JOIN hft.planning_bom_activation ac USING(legal_entity_id,site_id,warehouse_id,revision_id)
  JOIN hft.item im ON (im.legal_entity_id,im.item_code)=(he,b.item_code) AND im.active
  JOIN hft.item_version_catalog v ON (v.legal_entity_id,v.item_code,v.version_code)=(he,b.item_code,b.version_code) AND v.state='ACTIVE'
  WHERE (b.legal_entity_id,b.site_id,b.warehouse_id,b.item_code,b.subject_kind,r.revision_id::text)=(he,hs,hw,doc_code,'SFG',rev)
   AND NOT EXISTS (SELECT FROM hft.planning_bom_revision n JOIN hft.planning_bom_activation ca USING(legal_entity_id,site_id,warehouse_id,revision_id)
     WHERE (n.legal_entity_id,n.site_id,n.warehouse_id,n.bom_id)=(he,hs,hw,r.bom_id) AND n.revision_no>r.revision_no);
  IF output IS NULL THEN RAISE EXCEPTION 'HF165_BOM'; END IF;
  IF output->>'tracking' IN('SERIAL','BATCH_SERIAL') AND units<>1 THEN RAISE EXCEPTION 'HF165_UNITS'; END IF;
  IF EXISTS(SELECT FROM hft.stock_hold h WHERE (h.legal_entity_id,h.site_id,h.warehouse_id)=(he,hs,hw) AND h.active AND (h.item_code IS NULL OR h.item_code=doc_code)) THEN RAISE EXCEPTION 'HF133_QUANTITY_OR_HOLD_DENIED'; END IF;
  SELECT jsonb_agg(jsonb_build_object('code',l.item_code,'productVersion',l.version_code,'uom',l.uom,'batch','','serial','',
   'quantityMicro',(units::numeric*l.quantity_micro)::text,'childRevision',l.child_revision_id) ORDER BY l.item_code,l.version_code,l.uom)
  INTO needs FROM hft.planning_bom_line l WHERE (l.legal_entity_id,l.site_id,l.warehouse_id,l.revision_id::text)=(he,hs,hw,rev);
  IF NOT preview THEN
   ref:=upper(btrim(p->>'reference'));
   IF ref IS NULL OR ref!~'^[A-Z0-9][A-Z0-9._:/-]{1,63}$' OR NOT(p ?& ARRAY['locationId','batch','serial'])
    OR (p->>'batch'<>'' AND p->>'batch'!~'^[A-Za-z0-9][A-Za-z0-9._:-]{0,127}$') OR (p->>'serial'<>'' AND p->>'serial'!~'^[A-Za-z0-9][A-Za-z0-9._:-]{0,127}$')
    OR (p->>'batch'<>'') IS DISTINCT FROM (output->>'tracking' IN('BATCH','BATCH_SERIAL'))
    OR (p->>'serial'<>'') IS DISTINCT FROM (output->>'tracking' IN('SERIAL','BATCH_SERIAL')) THEN RAISE EXCEPTION 'HF165_OUTPUT'; END IF;
   PERFORM hft_phase1_inventory.assert_leaf_v1(he,hw,p->>'locationId');
   IF p->>'serial'<>'' AND EXISTS(SELECT FROM hft.serial_registry r WHERE (r.legal_entity_id,r.item_code,r.serial_no)=(he,doc_code,p->>'serial')) THEN RAISE EXCEPTION 'HF165_SERIAL'; END IF;
   IF p->>'batch'<>'' AND EXISTS(SELECT FROM hft.stock_command c JOIN hft_phase1_inventory.operation o ON o.command_uuid=c.id
    WHERE (c.legal_entity_id,c.item_code,c.product_version_code,c.batch_no)=(he,doc_code,output->>'productVersion',p->>'batch')
     AND (c.kind IN('OPENING','RECEIVE','ASSEMBLE') OR c.kind='COUNT_ADJUSTMENT' AND c.phase1_source_account_id IS NULL)
     AND (c.kind<>'ASSEMBLE' OR o.payload->>'revision' IS DISTINCT FROM rev)) THEN RAISE EXCEPTION 'HF165_MIXED_LOT'; END IF;
   output:=output||jsonb_build_object('locationId',p->>'locationId','batch',p->>'batch','serial',p->>'serial','stockKind','ASSEMBLE');
  END IF;
 ELSE
  SELECT v.record INTO receipt FROM hft_phase1.dispatch_source_v1 v
    WHERE (v.host_entity,v.host_site,v.host_warehouse,v.code)=(he,hs,hw,doc_code) ORDER BY (v.record->>'revision')::bigint DESC LIMIT 1;
  IF receipt IS NULL OR receipt->>'revision' IS DISTINCT FROM rev THEN RAISE EXCEPTION 'HF165_DRAFT'; END IF;
  draft:=receipt->'document'; ref:=upper(btrim(draft->>'documentNumber'));
  IF coalesce(ref,'')='' OR coalesce(draft->>'documentDate','')='' OR (draft->>'documentDate')::date>today OR draft->>'transportMode'='NOT_DECIDED'
    OR nullif(draft->>'ewayBillValidUntil','')::date<today OR nullif(draft->>'ewayBillDate','')::date>today THEN RAISE EXCEPTION 'HF165_DOCUMENT'; END IF;
  SELECT jsonb_agg(jsonb_build_object('code',x->>'itemCode','productVersion',x->>'productVersion','uom',x->>'uom','batch',x->>'batch','serial',x->>'serial',
   'quantityMicro',((x->>'quantity')::numeric*1000000)::bigint::text) ORDER BY k) INTO needs FROM jsonb_array_elements(draft->'lines') WITH ORDINALITY t(x,k);
 END IF;
 IF ref IS NOT NULL AND EXISTS(SELECT FROM hft_phase1_inventory.operation o WHERE o.host_entity=he AND o.action=CASE WHEN building THEN 'BUILD' ELSE 'SHIP' END
   AND (o.result->>'reference'=ref OR NOT building AND (o.host_site,o.host_warehouse,o.payload->>'code')=(hs,hw,doc_code))) THEN RAISE EXCEPTION 'HF165_ALREADY_POSTED'; END IF;
 IF needs IS NULL OR jsonb_array_length(needs) NOT BETWEEN 1 AND 512 THEN RAISE EXCEPTION 'HF165_NO_LINES'; END IF;
 FOR need IN SELECT value FROM jsonb_array_elements(needs) LOOP
  i:=i+1;
  SELECT im.* INTO item FROM hft.item im JOIN hft.item_version_catalog v USING(legal_entity_id,item_code)
   WHERE (im.legal_entity_id,im.item_code,v.version_code,im.uom)=(he,need->>'code',need->>'productVersion',need->>'uom') AND im.active AND v.state='ACTIVE';
  IF NOT FOUND OR (need->>'quantityMicro')::numeric NOT BETWEEN 1 AND 9223372036854775807
   OR building AND item.item_code=doc_code OR item.control_type IN('SERIAL','BATCH_SERIAL') AND (need->>'quantityMicro')::bigint%1000000<>0 THEN RAISE EXCEPTION 'HF165_COMPONENT'; END IF;
  held:=EXISTS(SELECT FROM hft.stock_hold h WHERE (h.legal_entity_id,h.site_id,h.warehouse_id)=(he,hs,hw) AND h.active AND (h.item_code IS NULL OR h.item_code=item.item_code));
  SELECT coalesce(jsonb_agg(jsonb_build_object('accountId',sa.id,'version',sa.version::text,'locationId',sa.location_key,'batch',sa.batch_key,'serial',sa.serial_key,
    'freeMicro',(sa.qty_micro-sa.reserved_micro)::text) ORDER BY sa.location_key,sa.batch_key,sa.serial_key,sa.id),'[]') INTO options
   FROM hft.stock_account sa JOIN hft.location loc ON (loc.legal_entity_id,loc.warehouse_id,loc.location_id)=(he,hw,sa.location_key) AND loc.active
   WHERE (sa.legal_entity_id,sa.site_id,sa.warehouse_id,sa.item_code,sa.product_version_code,sa.condition,sa.account_kind)=(he,hs,hw,item.item_code,need->>'productVersion','GOOD','AVAILABLE')
    AND NOT held AND sa.qty_micro>sa.reserved_micro AND (need->>'batch'='' OR sa.batch_key=need->>'batch') AND (need->>'serial'='' OR sa.serial_key=need->>'serial')
    AND NOT EXISTS(SELECT FROM hft.location cl WHERE (cl.legal_entity_id,cl.warehouse_id,cl.parent_location_id)=(he,hw,sa.location_key))
    AND (need->>'childRevision' IS NULL OR
       (EXISTS(SELECT FROM hft_phase1_inventory.operation b WHERE b.action='ASSEMBLE' AND b.host_entity=he AND b.payload->>'code'=item.item_code AND b.payload->>'revision'=need->>'childRevision'
         AND b.payload->>'productVersion'=sa.product_version_code AND b.payload->>'batch'=sa.batch_key AND b.payload->>'serial'=sa.serial_key)
       AND NOT EXISTS(SELECT FROM hft.stock_command c LEFT JOIN hft_phase1_inventory.operation b ON b.command_uuid=c.id
         WHERE (c.legal_entity_id,c.item_code,c.product_version_code,c.batch_no,c.serial_no)=(he,item.item_code,sa.product_version_code,sa.batch_key,sa.serial_key)
          AND (c.kind IN('OPENING','RECEIVE','ASSEMBLE') OR c.kind='COUNT_ADJUSTMENT' AND c.phase1_source_account_id IS NULL)
          AND (c.kind<>'ASSEMBLE' OR b.payload->>'revision' IS DISTINCT FROM need->>'childRevision'))));
  need:=need||jsonb_build_object('line',i,'name',item.description,'tracking',item.control_type,'held',held);
  IF preview THEN
   plan:=plan||jsonb_build_array(need||jsonb_build_object('options',options));
  ELSE
   used:=0;
   FOR pick IN SELECT value FROM jsonb_array_elements(picks) WHERE value->>'line'=i::text LOOP
    pick_count:=pick_count+1;
    IF NOT EXISTS(SELECT FROM jsonb_array_elements(options) o WHERE o->>'accountId'=pick->>'accountId' AND o->>'version'=pick->>'version')
     OR (pick->>'quantityMicro')::numeric>9223372036854775807 OR item.control_type IN('SERIAL','BATCH_SERIAL') AND pick->>'quantityMicro'<>'1000000' THEN RAISE EXCEPTION 'HF165_STALE'; END IF;
    SELECT * INTO STRICT acct FROM hft.stock_account sa WHERE sa.id=(pick->>'accountId')::uuid FOR UPDATE;
    PERFORM hft_phase1_inventory.assert_leaf_v1(he,hw,acct.location_key);
    IF (SELECT sum((x->>'quantityMicro')::numeric) FROM jsonb_array_elements(picks) x WHERE x->>'accountId'=pick->>'accountId')>acct.qty_micro-acct.reserved_micro THEN RAISE EXCEPTION 'HF133_INSUFFICIENT_AVAILABLE'; END IF;
    used:=used+(pick->>'quantityMicro')::numeric;
    parts:=parts||jsonb_build_array(need||jsonb_build_object('stockKind',CASE WHEN building THEN 'CONSUME' ELSE 'DISPATCH' END,'accountId',acct.id,
      'locationId',acct.location_key,'batch',acct.batch_key,'serial',acct.serial_key,'quantityMicro',pick->>'quantityMicro'));
   END LOOP;
   IF used<>(need->>'quantityMicro')::numeric THEN RAISE EXCEPTION 'HF165_PICKS'; END IF;
  END IF;
 END LOOP;
 IF preview THEN
  RETURN jsonb_build_object('state','PLAN_VERIFIED','code',doc_code,'revision',rev,'scope',jsonb_build_array(he,hs,hw),'output',output,
    'reference',ref,'consignee',draft->>'consigneeName','lines',plan,'locations',CASE WHEN building THEN
      (SELECT coalesce(jsonb_agg(l.location_id ORDER BY l.location_id),'[]') FROM hft.location l WHERE l.legal_entity_id=he AND l.warehouse_id=hw AND l.active
       AND NOT EXISTS(SELECT FROM hft.location c WHERE c.legal_entity_id=he AND c.warehouse_id=hw AND c.parent_location_id=l.location_id)) ELSE '[]'::jsonb END);
 END IF;
 IF pick_count<>jsonb_array_length(picks) THEN RAISE EXCEPTION 'HF165_PICKS'; END IF;
 IF building THEN parts:=parts||jsonb_build_array(output); END IF;
 FOR part IN SELECT value FROM jsonb_array_elements(parts) LOOP
  j:=j+1;
  resolved:=resolved||jsonb_build_array(part||jsonb_build_object('requestId',gen_random_uuid(),'ordinal',j,'groupRequestId',parent_id,'revision',rev,'reference',ref));
 END LOOP;
 final_result:=jsonb_build_object('state','COMMITTED','requestId',parent_id,'action',action_name,'kind','INVENTORY','code',doc_code,'revision',rev,'reference',ref,
  'movementDate',today,'stockChanged',true,'authorizationMode','PHASE1_DIRECT','lines',resolved,'consignee',draft->>'consigneeName');
 INSERT INTO hft_phase1_inventory.operation(request_id,action,host_entity,host_site,host_warehouse,home_entity,employee_id,person_id,actor_subject,session_id,payload,payload_sha256,result)
 VALUES(parent_id,action_name,he,hs,hw,a->>'legalEntityId',a->>'employeeId',a->>'personId',sub,a->>'sessionId',p,encode(sha256(convert_to(p::text,'UTF8')),'hex'),final_result);
 FOR part IN SELECT value FROM jsonb_array_elements(resolved) LOOP
  PERFORM hft_phase1_inventory.post_part_v1(a,p,part);
 END LOOP;
 SET CONSTRAINTS ALL IMMEDIATE;
 RETURN final_result;
END $hf165$;
REVOKE ALL ON FUNCTION hft_phase1_inventory.fulfil_v1(jsonb,jsonb) FROM PUBLIC;
CREATE OR REPLACE FUNCTION hft_phase1_inventory.assert_serial_state_v1(p_entity text, p_code text, p_serial text)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO 'pg_catalog', 'pg_temp'
AS $hf165$
DECLARE sr hft.serial_registry%ROWTYPE; physical hft.stock_account%ROWTYPE; total_qty numeric; positions bigint; outstanding numeric;
BEGIN
 IF p_serial IS NULL OR p_serial='' THEN RAISE EXCEPTION 'HF137_SERIAL_IDENTITY_DENIED'; END IF;
 SELECT * INTO sr FROM hft.serial_registry WHERE (legal_entity_id,item_code,serial_no)=(p_entity,p_code,p_serial);
 IF NOT FOUND THEN RAISE EXCEPTION 'HF137_SERIAL_NOT_REGISTERED'; END IF;
 IF NOT EXISTS(SELECT 1 FROM hft.item i WHERE (i.legal_entity_id,i.item_code)=(p_entity,p_code) AND ((i.control_type='SERIAL' AND sr.batch_no='') OR (i.control_type='BATCH_SERIAL' AND sr.batch_no<>'')))
 THEN RAISE EXCEPTION 'HF145_SERIAL_TRACKING_DENIED'; END IF;
 IF EXISTS(SELECT 1 FROM hft.stock_account WHERE (legal_entity_id,item_code,serial_key)=(p_entity,p_code,p_serial) AND (product_version_code<>sr.product_version_code OR batch_key<>sr.batch_no))
 OR EXISTS(SELECT 1 FROM hft.stock_command WHERE (legal_entity_id,item_code,serial_no)=(p_entity,p_code,p_serial) AND (product_version_code<>sr.product_version_code OR batch_no<>sr.batch_no))
 OR EXISTS(SELECT 1 FROM hft.employee_custody WHERE (legal_entity_id,item_code,serial_no)=(p_entity,p_code,p_serial) AND (product_version_code<>sr.product_version_code OR batch_no<>sr.batch_no))
 THEN RAISE EXCEPTION 'HF137_SERIAL_VERSION_DENIED'; END IF;
 SELECT coalesce(sum(qty_micro),0),count(*) FILTER(WHERE qty_micro>0) INTO total_qty,positions FROM hft.stock_account
 WHERE (legal_entity_id,item_code,serial_key)=(p_entity,p_code,p_serial);
 SELECT coalesce(sum(issued_micro::numeric-returned_micro),0) INTO outstanding FROM hft.employee_custody
 WHERE (legal_entity_id,item_code,serial_no)=(p_entity,p_code,p_serial);
 IF sr.state IN('CONSUMED','DISPATCHED') THEN
  IF total_qty<>0 OR positions<>0 OR outstanding<>0 OR sr.custodian_employee_id IS NOT NULL OR NOT EXISTS(
   SELECT FROM hft.stock_command c JOIN hft_phase1_inventory.operation o ON o.command_uuid=c.id AND o.request_id=c.phase1_request_id
   JOIN hft.stock_command_seal s ON s.command_id=c.id
   WHERE (c.legal_entity_id,c.item_code,c.serial_no,c.product_version_code,c.warehouse_id,c.batch_no)=(p_entity,p_code,p_serial,sr.product_version_code,sr.warehouse_id,sr.batch_no)
    AND c.kind=CASE WHEN sr.state='CONSUMED' THEN 'CONSUME' ELSE 'DISPATCH' END AND o.action=c.kind AND c.payload_contract_version='HFT_PHASE1_STOCK_V1'
    AND o.result->>'serialDisposition'=sr.state AND o.result->>'serialRegistryAfterVersion'=sr.version::text
    AND c.phase1_source_account_id IS NOT NULL AND c.phase1_destination_account_id IS NULL AND c.quantity_micro=1000000)
  THEN RAISE EXCEPTION 'HF165_SERIAL_TRACE'; END IF;
  RETURN;
 END IF;
 IF sr.state='MISSING' THEN
  IF total_qty<>0 OR positions<>0 OR outstanding<>0 OR sr.custodian_employee_id IS NOT NULL OR NOT EXISTS(
   SELECT 1 FROM hft.stock_command c JOIN hft_phase1_inventory.operation o ON o.command_uuid=c.id AND o.request_id=c.phase1_request_id
   JOIN hft.stock_command_seal s ON s.command_id=c.id
   WHERE (c.legal_entity_id,c.item_code,c.serial_no,c.product_version_code,c.warehouse_id,c.batch_no)=(p_entity,p_code,p_serial,sr.product_version_code,sr.warehouse_id,sr.batch_no)
   AND c.kind='COUNT_ADJUSTMENT' AND c.payload_contract_version='HFT_PHASE1_STOCK_V1' AND o.action='RECONCILE_COUNT'
   AND o.result->>'serialDisposition'='MISSING' AND o.result->>'serialRegistryAfterVersion'=sr.version::text
   AND c.phase1_source_account_id IS NOT NULL AND c.phase1_destination_account_id IS NULL AND c.quantity_micro=1000000)
  THEN RAISE EXCEPTION 'HF137_MISSING_STATE_DENIED'; END IF;
  RETURN;
 END IF;
 IF total_qty<>1000000 OR positions<>1 THEN RAISE EXCEPTION 'HF137_SERIAL_POSITION_DENIED'; END IF;
 SELECT * INTO STRICT physical FROM hft.stock_account WHERE (legal_entity_id,item_code,serial_key)=(p_entity,p_code,p_serial) AND qty_micro>0;
 IF (sr.warehouse_id,sr.product_version_code,sr.state,coalesce(sr.custodian_employee_id,''),sr.recipient_home_entity_id) IS DISTINCT FROM
 (physical.warehouse_id,physical.product_version_code,physical.account_kind,physical.custodian_employee_id,physical.recipient_home_entity_id)
 OR outstanding IS DISTINCT FROM (CASE WHEN sr.state='CUSTODY' THEN 1000000::numeric ELSE 0::numeric END)
 THEN RAISE EXCEPTION 'HF137_SERIAL_REGISTRY_RECONSTRUCTION_DENIED'; END IF;
END $hf165$;
CREATE OR REPLACE FUNCTION hft_phase1_inventory.assert_seal_v1(p_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO 'pg_catalog', 'pg_temp'
AS $hf165$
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
 IF c.kind IN('CONSUME','ASSEMBLE','DISPATCH') THEN
  IF o.action<>c.kind OR o.payload->>'stockKind' IS DISTINCT FROM c.kind OR o.payload->>'quantityMicro' IS DISTINCT FROM c.quantity_micro::text
   OR o.payload->>'groupRequestId' IS DISTINCT FROM c.source_document_id OR o.result->>'groupRequestId' IS DISTINCT FROM c.source_document_id
   OR o.payload->>'accountId' IS DISTINCT FROM c.phase1_source_account_id::text OR o.payload->>'ordinal' IS DISTINCT FROM c.source_action_key
   OR NOT EXISTS(SELECT FROM hft_phase1_inventory.operation g
     WHERE g.request_id=c.source_document_id::uuid AND g.action=CASE WHEN c.kind='DISPATCH' THEN 'SHIP' ELSE 'BUILD' END
       AND (g.host_entity,g.host_site,g.host_warehouse,g.actor_subject,g.session_id)=(o.host_entity,o.host_site,o.host_warehouse,o.actor_subject,o.session_id)
       AND g.payload_sha256=encode(sha256(convert_to(g.payload::text,'UTF8')),'hex')
       AND (g.result->'lines')->(c.source_action_key::int-1)=o.payload
       AND g.payload->>'revision'=o.payload->>'revision' AND g.result->>'reference'=o.result->>'reference')
   OR NOT EXISTS(SELECT FROM hft.stock_account a WHERE a.id=expected_account AND a.location_key=c.location_id)
  THEN RAISE EXCEPTION 'HF165_SEAL'; END IF;
 ELSIF c.kind='OPENING' THEN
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
END $hf165$;
CREATE OR REPLACE FUNCTION hft_phase1_inventory.dispatch_v1(a jsonb, p jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'pg_temp'
AS $hf165$
DECLARE
 e text:=a->>'legalEntityId'; emp text:=a->>'employeeId'; sub text:=a->>'subject'; person text:=a->>'personId'; site text:=a->>'siteId';
 he text:=p->>'hostEntity'; hs text:=p->>'hostSite'; hw text:=p->>'hostWarehouse'; action text:=p->>'action'; code text:=p->>'code';
 ctx jsonb; roles text[]; scope_rows jsonb; rows jsonb; now_at timestamptz:=clock_timestamp();
 req uuid; payload_digest text; previous hft_phase1_inventory.operation%ROWTYPE; observation hft_phase1_inventory.operation%ROWTYPE;
 count_id uuid; cmd_id uuid; doc_id uuid; outbox_id uuid; source_id uuid; dest_id uuid;
 source hft.stock_account%ROWTYPE; dest hft.stock_account%ROWTYPE; chosen hft.stock_account%ROWTYPE;
 im hft.item%ROWTYPE; selected_version text; lot text; serial text; loc text; dest_loc text; uom text; qty bigint; delta bigint; observed bigint;
 stock_kind text; source_doc text; source_action text:='1'; result jsonb; movements jsonb; audit_event jsonb; audit_text text;
 movement_digest text; read_only boolean; f text; affected integer; movement_details jsonb; movement_evidence jsonb; photo_bytes bytea; qr_identity jsonb;
 inv hft.supplier_invoice%ROWTYPE; il hft.supplier_invoice_line%ROWTYPE; gr hft.grn%ROWTYPE; invoice_op hft_phase1_inventory.operation%ROWTYPE;
 invoice_id uuid; invoice_line_id uuid; receipt_id uuid; receipt_line integer; invoice_date_value date; delivered bigint; qc_note text;
 orig hft.stock_command%ROWTYPE; cu hft.employee_custody%ROWTYPE; issue_doc hft.material_issue%ROWTYPE;
 holder text:=''; holder_home text; original_issue text:=''; return_condition text:='GOOD'; target_bucket text:='AVAILABLE'; target_condition text:='GOOD'; target_holder text:='';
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
 read_only:=action IN('CONTEXT','CATALOG','BALANCES','HISTORY','RECONCILE','INVOICES','CUSTODY','MOVEMENT_PHOTO','BUILD_PLAN','SHIP_PLAN');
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
 SELECT ha.host_entity,ha.host_site,ha.host_warehouse,r.role FROM hft_phase1.host_assignment ha CROSS JOIN LATERAL unnest(ha.ordinary_roles) r(role) WHERE ha.home_entity=e AND ha.employee_id=emp AND ha.active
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
 IF action IN('BUILD_PLAN','SHIP_PLAN','BUILD','SHIP','OPENING','TRANSFER','WAREHOUSE_TRANSFER','RECONCILE_COUNT') AND NOT roles&&ARRAY['OWNER_ADMIN','STORES_IN_CHARGE']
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
 IF action IN('BUILD_PLAN','SHIP_PLAN') THEN RETURN hft_phase1_inventory.fulfil_v1(a,p); END IF;
 IF action='CATALOG' THEN
  SELECT COALESCE(jsonb_agg(to_jsonb(x)),'[]'::jsonb) INTO rows FROM (
   SELECT i.item_code AS code,i.description,i.uom,i.control_type AS tracking,v.version_code AS "productVersion"
   FROM hft.item i JOIN hft.item_version_catalog v USING(legal_entity_id,item_code)
   WHERE i.legal_entity_id=he AND i.active AND v.state='ACTIVE' AND position(lower(COALESCE(p->>'query','')) IN lower(i.item_code||' '||COALESCE(i.description,'')))>0
   ORDER BY i.item_code,v.version_code LIMIT 101) x;
  RETURN jsonb_build_object('state','CATALOG_VERIFIED','items',rows,'locations',(SELECT COALESCE(jsonb_agg(to_jsonb(l) ORDER BY l."locationId"),'[]'::jsonb) FROM (
   SELECT location_id AS "locationId",parent_location_id AS "parentId" FROM hft.location ll WHERE ll.legal_entity_id=he AND ll.warehouse_id=hw AND ll.active
   AND NOT EXISTS(SELECT 1 FROM hft.location child WHERE child.legal_entity_id=he AND child.warehouse_id=hw AND child.parent_location_id=ll.location_id)
   ORDER BY location_id LIMIT 1001) l),'suppliers',(SELECT COALESCE(jsonb_agg(to_jsonb(su) ORDER BY su.code),'[]'::jsonb) FROM (SELECT supplier_id AS code,legal_name AS name FROM hft.supplier WHERE legal_entity_id=he AND active ORDER BY supplier_id LIMIT 1001) su),'recipients',CASE WHEN roles&&ARRAY['OWNER_ADMIN','STORES_IN_CHARGE','STORES_OPERATOR'] THEN (SELECT coalesce(jsonb_agg(to_jsonb(em) ORDER BY em.code),'[]'::jsonb) FROM (SELECT em.employee_id AS code,em.full_name AS name,em.legal_entity_id AS "homeEntity" FROM hft.employee em WHERE em.active AND EXISTS(SELECT 1 FROM hft.legal_entity le WHERE le.id=em.legal_entity_id AND le.active) AND EXISTS(SELECT 1 FROM hft.site si WHERE si.legal_entity_id=em.legal_entity_id AND si.id=em.site_id AND si.active) AND ((em.legal_entity_id=he AND em.site_id=hs) OR (em.legal_entity_id<>he AND EXISTS(SELECT 1 FROM hft_phase1.host_assignment ha WHERE (ha.home_entity,ha.employee_id,ha.host_entity,ha.host_site,ha.host_warehouse)=(em.legal_entity_id,em.employee_id,he,hs,hw) AND ha.active AND ha.ordinary_roles&&ARRAY['STORES_OPERATOR','STORES_IN_CHARGE','PROCUREMENT','QC_INSPECTOR']) AND (SELECT count(*) FROM hft.employee other WHERE other.employee_id=em.employee_id)=1)) ORDER BY em.employee_id,em.legal_entity_id LIMIT 1001) em) ELSE '[]'::jsonb END);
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
   SELECT ic.command_id AS "issueCommandId",ec.employee_id AS "employeeId",ec.custody_employee_entity_id AS "employeeHomeEntity",ee.full_name AS "employeeName",ee.department AS "department",ee.designation AS "designation",ec.item_code AS code,ec.product_version_code AS "productVersion",it.uom,ec.location_id AS "locationId",ec.batch_no AS batch,ec.serial_no AS serial,
   ec.issued_micro::text AS "issuedMicro",ec.returned_micro::text AS "returnedMicro",(ec.issued_micro-ec.returned_micro)::text AS "outstandingMicro",ec.version::text AS "custodyVersion",sa.version::text AS "accountVersion",sa.id::text AS "accountId"
   FROM hft.employee_custody ec JOIN hft.stock_command ic ON ic.id=ec.issue_command_id AND ic.kind='ISSUE' AND ic.payload_contract_version='HFT_PHASE1_STOCK_V1'
   JOIN hft.stock_account sa ON sa.id=ic.phase1_destination_account_id
   JOIN hft.employee ee ON (ee.legal_entity_id,ee.employee_id)=(ec.custody_employee_entity_id,ec.employee_id)
   JOIN hft.item it ON (it.legal_entity_id,it.item_code)=(ec.legal_entity_id,ec.item_code)
   WHERE (ic.legal_entity_id,ic.site_id,ic.warehouse_id)=(he,hs,hw) AND ec.issued_micro>ec.returned_micro
   AND (coalesce(p->>'after','')='' OR ic.command_id>p->>'after')
   AND (coalesce(p->>'query','')='' OR position(lower(p->>'query') IN lower(concat_ws(' ',ec.employee_id,ee.full_name,ee.department,ee.designation,ec.item_code,ec.location_id)))>0)
   ORDER BY ic.command_id LIMIT 101) x;
  RETURN jsonb_build_object('state','CUSTODY_VERIFIED','rows',rows);
 END IF;
 IF action='BALANCES' THEN
  SELECT COALESCE(jsonb_agg(to_jsonb(x) ORDER BY x."accountId"),'[]'::jsonb) INTO rows FROM (
   SELECT sa.id::text AS "accountId",sa.item_code AS code,sa.product_version_code AS "productVersion",i.description,i.uom,i.control_type AS tracking,sa.location_key AS "locationId",
    sa.batch_key AS batch,sa.serial_key AS serial,sa.account_kind AS bucket,sa.condition,sa.custodian_employee_id AS "custodianEmployeeId",CASE WHEN sa.custodian_employee_id<>'' THEN sa.custody_employee_entity_id ELSE NULL END AS "custodianHomeEntity",
    sa.qty_micro::text AS "quantityMicro",sa.reserved_micro::text AS "reservedMicro",sa.version::text AS "accountVersion",
    sr.state AS "serialState",sr.warehouse_id AS "serialWarehouseId",sr.version::text AS "serialRegistryVersion",sr.batch_no AS "serialBatchNo"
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
   SELECT op.request_id::text AS "requestId",op.action,op.actor_subject AS actor,op.employee_id AS "operatorId",op.recorded_at AS "recordedAt",op.result
   FROM hft_phase1_inventory.operation op WHERE op.action NOT IN('BUILD','SHIP') AND ((op.host_entity,op.host_site,op.host_warehouse)=(he,hs,hw)
   OR (op.host_entity=he AND op.action='WAREHOUSE_TRANSFER' AND op.payload->>'destinationSiteId'=hs AND op.payload->>'destinationWarehouseId'=hw))
   AND (COALESCE(p->>'after','')='' OR op.request_id>(p->>'after')::uuid)
   AND (COALESCE(p->>'query','')='' OR position(lower(p->>'query') IN lower(concat_ws(' ',op.payload->>'code',op.employee_id,op.action,op.result->>'reference',op.result->>'entryMethod',op.result->>'movementDate')))>0)
   ORDER BY op.request_id LIMIT 101) x;
  RETURN jsonb_build_object('state','HISTORY_VERIFIED','rows',rows);
 END IF;
 IF action='MOVEMENT_PHOTO' THEN
  IF (SELECT count(*) FROM jsonb_object_keys(p))<>5 OR p->>'requestId' IS NULL THEN RAISE EXCEPTION 'HF159_MOVEMENT_EVIDENCE_DENIED'; END IF;
  SELECT * INTO previous FROM hft_phase1_inventory.operation o WHERE o.request_id=(p->>'requestId')::uuid AND (o.host_entity,o.host_site,o.host_warehouse)=(he,hs,hw) AND o.action IN('ISSUE','RECEIVE');
  IF NOT FOUND OR coalesce(previous.result->>'photoSha256','')='' THEN RETURN jsonb_build_object('state','PHOTO_NOT_FOUND'); END IF;
  movement_details:=(previous.payload->>'movementDetails')::jsonb;
  photo_bytes:=decode(movement_details->>'photoBase64','base64');
  IF encode(sha256(photo_bytes),'hex') IS DISTINCT FROM previous.result->>'photoSha256' THEN RAISE EXCEPTION 'HF159_PHOTO_INTEGRITY_DENIED'; END IF;
  RETURN jsonb_build_object('state','MOVEMENT_PHOTO_VERIFIED','requestId',previous.request_id::text,'mimeType','image/jpeg','imageBase64',movement_details->>'photoBase64','sha256',previous.result->>'photoSha256');
 END IF;
 IF action='RECONCILE' THEN
  SELECT * INTO previous FROM hft_phase1_inventory.operation op WHERE op.request_id=(p->>'requestId')::uuid AND op.actor_subject=sub
  AND (op.host_entity,op.host_site,op.host_warehouse)=(he,hs,hw);
  IF NOT FOUND THEN RETURN jsonb_build_object('state','NOT_FOUND'); END IF;
  IF previous.command_uuid IS NOT NULL THEN PERFORM hft_phase1_inventory.assert_seal_v1(previous.command_uuid); END IF;
  IF previous.action IN('BUILD','SHIP') THEN
   IF (SELECT count(*) FROM hft_phase1_inventory.operation child WHERE child.action IN('CONSUME','ASSEMBLE','DISPATCH') AND child.payload->>'groupRequestId'=previous.request_id::text)
     IS DISTINCT FROM jsonb_array_length(previous.result->'lines') THEN RAISE EXCEPTION 'HF165_RECEIPT'; END IF;
   FOR cmd_id IN SELECT child.command_uuid FROM hft_phase1_inventory.operation child
      WHERE child.action IN('CONSUME','ASSEMBLE','DISPATCH') AND child.payload->>'groupRequestId'=previous.request_id::text LOOP
     PERFORM hft_phase1_inventory.assert_seal_v1(cmd_id);
   END LOOP;
  END IF;
  RETURN previous.result;
 END IF;
 IF action NOT IN('BUILD','SHIP','OPENING','TRANSFER','WAREHOUSE_TRANSFER','COUNT','RECONCILE_COUNT','INVOICE_LINE','RECEIVE','ISSUE','RETURN') OR code IS NULL OR code!~'^[A-Za-z0-9][A-Za-z0-9._:-]{1,127}$'
 OR p->>'requestId' IS NULL THEN RAISE EXCEPTION 'HF133_INPUT_DENIED'; END IF;
 req:=(p->>'requestId')::uuid;payload_digest:=encode(sha256(convert_to(p::text,'UTF8')),'hex');
 SELECT * INTO previous FROM hft_phase1_inventory.operation WHERE request_id=req;
 IF FOUND THEN
  IF previous.actor_subject<>sub OR previous.payload_sha256<>payload_digest OR (previous.host_entity,previous.host_site,previous.host_warehouse)<>(he,hs,hw) THEN RAISE EXCEPTION 'HF133_REQUEST_CONFLICT' USING ERRCODE='23505'; END IF;
  IF previous.command_uuid IS NOT NULL THEN PERFORM hft_phase1_inventory.assert_seal_v1(previous.command_uuid); END IF;
  IF previous.action IN('BUILD','SHIP') THEN
   IF (SELECT count(*) FROM hft_phase1_inventory.operation child WHERE child.action IN('CONSUME','ASSEMBLE','DISPATCH') AND child.payload->>'groupRequestId'=previous.request_id::text)
     IS DISTINCT FROM jsonb_array_length(previous.result->'lines') THEN RAISE EXCEPTION 'HF165_RECEIPT'; END IF;
   FOR cmd_id IN SELECT child.command_uuid FROM hft_phase1_inventory.operation child
      WHERE child.action IN('CONSUME','ASSEMBLE','DISPATCH') AND child.payload->>'groupRequestId'=previous.request_id::text LOOP
     PERFORM hft_phase1_inventory.assert_seal_v1(cmd_id);
   END LOOP;
  END IF;
  RETURN previous.result;
 END IF;
 IF action IN('BUILD','SHIP') THEN RETURN hft_phase1_inventory.fulfil_v1(a,p); END IF;
 IF p ? 'movementDetails' THEN
  IF action NOT IN('RECEIVE','ISSUE') OR jsonb_typeof(p->'movementDetails') IS DISTINCT FROM 'string' OR length(p->>'movementDetails')>183000 THEN RAISE EXCEPTION 'HF159_MOVEMENT_EVIDENCE_DENIED'; END IF;
  movement_details:=(p->>'movementDetails')::jsonb;
  IF jsonb_typeof(movement_details) IS DISTINCT FROM 'object' OR (SELECT count(*) FROM jsonb_object_keys(movement_details))<>5
   OR NOT(movement_details ?& ARRAY['date','reference','remarks','qrCode','photoBase64'])
   OR EXISTS(SELECT 1 FROM jsonb_each(movement_details) j(k,v) WHERE jsonb_typeof(v)<>'string' OR (v#>>'{}')~'[[:cntrl:]]')
   OR (movement_details->>'date')!~'^[0-9]{4}-[0-9]{2}-[0-9]{2}$' OR length(movement_details->>'reference')>128 OR length(movement_details->>'remarks')>500
   OR ((movement_details->>'qrCode')<>'' AND (movement_details->>'qrCode')!~'^HFTQ2-[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$')
   OR length(movement_details->>'photoBase64')>180000 THEN RAISE EXCEPTION 'HF159_MOVEMENT_EVIDENCE_DENIED'; END IF;
  IF (movement_details->>'date')::date::text<>movement_details->>'date' OR (movement_details->>'date')::date>(clock_timestamp() AT TIME ZONE 'Asia/Kolkata')::date THEN RAISE EXCEPTION 'HF159_MOVEMENT_EVIDENCE_DENIED'; END IF;
  movement_evidence:=jsonb_build_object('entryMethod','MANUAL','movementDate',movement_details->>'date','reference',movement_details->>'reference','remarks',movement_details->>'remarks');
  IF movement_details->>'photoBase64'<>'' THEN
   IF (movement_details->>'photoBase64')!~'^[A-Za-z0-9+/]+={0,2}$' OR length(movement_details->>'photoBase64')%4<>0 THEN RAISE EXCEPTION 'HF159_PHOTO_DENIED'; END IF;
   photo_bytes:=decode(movement_details->>'photoBase64','base64');
   IF octet_length(photo_bytes) NOT BETWEEN 16 AND 135000 OR substring(photo_bytes from 1 for 3)<>decode('ffd8ff','hex') OR substring(photo_bytes from octet_length(photo_bytes)-1 for 2)<>decode('ffd9','hex') THEN RAISE EXCEPTION 'HF159_PHOTO_DENIED'; END IF;
   movement_evidence:=movement_evidence||jsonb_build_object('photoSha256',encode(sha256(photo_bytes),'hex'));
  END IF;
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
  OR (im.control_type IN('SERIAL','BATCH_SERIAL') AND qty%1000000<>0) THEN RAISE EXCEPTION 'HF133_ITEM_UOM_VERSION_TRACKING_DENIED'; END IF;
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
   OR chosen.custody_employee_entity_id IS DISTINCT FROM cu.custody_employee_entity_id
  THEN RAISE EXCEPTION 'HF135_ORIGINAL_ISSUE_DENIED' USING ERRCODE='42501'; END IF;
  IF p->>'quantityMicro' IS NULL OR p->>'quantityMicro'!~'^[1-9][0-9]{0,18}$' OR p->>'condition' IS NULL OR p->>'condition' NOT IN('GOOD','DAMAGED','QUARANTINE')
   OR p->>'inspectionNote' IS NULL OR length(btrim(p->>'inspectionNote')) NOT BETWEEN 1 AND 500 OR p->>'inspectionNote'~'[[:cntrl:]]'
  THEN RAISE EXCEPTION 'HF135_RETURN_INPUT_DENIED'; END IF;
  qty:=(p->>'quantityMicro')::bigint;
  IF qty>cu.issued_micro-cu.returned_micro THEN RAISE EXCEPTION 'HF135_RETURN_CEILING'; END IF;
  holder:=cu.employee_id;holder_home:=cu.custody_employee_entity_id;original_issue:=orig.command_id;return_condition:=p->>'condition';uom:=p->>'uom';loc:=chosen.location_key;selected_version:=chosen.product_version_code;lot:=chosen.batch_key;serial:=chosen.serial_key;
 ELSIF action='OPENING' THEN
  loc:=p->>'locationId';selected_version:=p->>'productVersion';lot:=p->>'batch';serial:=p->>'serial';uom:=p->>'uom';
  IF p->>'quantityMicro' IS NULL OR p->>'quantityMicro'!~'^[1-9][0-9]{0,18}$' THEN RAISE EXCEPTION 'HF133_QUANTITY_DENIED'; END IF;
  qty:=(p->>'quantityMicro')::bigint;
  -- A different item's legitimate daily movement must not close migration for untouched items.
  -- Unknown historical item identities and inbound transfers remain conservative blockers.
  IF EXISTS(SELECT 1 FROM hft.stock_command c WHERE c.legal_entity_id=he AND (c.item_code=code OR c.item_code IS NULL) AND c.kind<>'OPENING'
   AND ((c.warehouse_id=hw AND (c.site_id=hs OR c.site_id IS NULL)) OR (c.phase1_destination_warehouse_id=hw AND (c.phase1_destination_site_id=hs OR c.phase1_destination_site_id IS NULL)))) THEN RAISE EXCEPTION 'HF133_OPENING_CLOSED'; END IF;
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
 OR NOT ((im.control_type='NONE' AND lot='' AND serial='') OR (im.control_type='BATCH' AND lot<>'' AND serial='') OR (im.control_type='SERIAL' AND lot='' AND serial<>'') OR (im.control_type='BATCH_SERIAL' AND lot<>'' AND serial<>''))
 OR (serial<>'' AND qty<>1000000 AND NOT(action IN('COUNT','RECONCILE_COUNT','RECEIVE') AND qty=0))
 OR (action='RECEIVE' AND serial<>'' AND delivered<>1000000)
 THEN RAISE EXCEPTION 'HF133_ITEM_UOM_VERSION_TRACKING_DENIED'; END IF;
 PERFORM hft_phase1_inventory.assert_leaf_v1(he,hw,loc);
 IF movement_details IS NOT NULL AND movement_details->>'qrCode'<>'' THEN
  SELECT jsonb_build_object('kind',l.kind,'identity',l.identity) INTO qr_identity FROM hft_qr_media.label l
  WHERE l.code=movement_details->>'qrCode' AND (l.legal_entity_id,l.site_id,l.warehouse_id)=(he,hs,hw) AND l.kind IN('ITEM','BATCH','SERIAL')
   AND NOT EXISTS(SELECT 1 FROM hft_qr_media.label_event ev WHERE ev.code=l.code AND ev.action='REVOKE');
  IF NOT FOUND OR qr_identity->'identity'->>'itemCode' IS DISTINCT FROM code OR qr_identity->'identity'->>'productVersion' IS DISTINCT FROM selected_version
   OR (qr_identity->>'kind'='BATCH' AND qr_identity->'identity'->>'batchNo' IS DISTINCT FROM lot)
   OR (qr_identity->>'kind'='SERIAL' AND qr_identity->'identity'->>'serialNo' IS DISTINCT FROM serial)
   THEN RAISE EXCEPTION 'HF159_QR_MOVEMENT_MISMATCH'; END IF;
  movement_evidence:=movement_evidence||jsonb_build_object('entryMethod','REGISTERED_QR','qrCode',movement_details->>'qrCode','qrKind',qr_identity->>'kind');
 END IF;
 IF serial<>'' AND action IN('COUNT','RECONCILE_COUNT') THEN
  SELECT * INTO serial_record FROM hft.serial_registry WHERE (legal_entity_id,item_code,serial_no)=(he,code,serial) FOR UPDATE;
  IF NOT FOUND OR serial_record.product_version_code<>selected_version OR serial_record.batch_no<>lot THEN RAISE EXCEPTION 'HF137_SERIAL_NOT_REGISTERED'; END IF;
  PERFORM hft_phase1_inventory.assert_serial_state_v1(he,code,serial);
  IF action='RECONCILE_COUNT' AND (observation.result->>'serialNumber' IS DISTINCT FROM serial OR observation.result->>'serialRegistryVersion' IS DISTINCT FROM serial_record.version::text
   OR observation.result->>'serialRegistryState' IS DISTINCT FROM serial_record.state OR observation.result->>'serialRegistryWarehouseId' IS DISTINCT FROM serial_record.warehouse_id)
  THEN RAISE EXCEPTION 'HF137_SERIAL_COUNT_STALE' USING ERRCODE='23505'; END IF;
 END IF;
 IF action='ISSUE' THEN
  holder:=p->>'employeeId';holder_home:=coalesce(p->>'recipientHomeEntity',he);
  IF holder IS NULL OR NOT EXISTS(SELECT 1 FROM hft.employee em WHERE em.legal_entity_id=holder_home AND em.employee_id=holder AND em.active AND EXISTS(SELECT 1 FROM hft.legal_entity le WHERE le.id=em.legal_entity_id AND le.active) AND EXISTS(SELECT 1 FROM hft.site si WHERE si.legal_entity_id=em.legal_entity_id AND si.id=em.site_id AND si.active) AND ((em.legal_entity_id=he AND em.site_id=hs) OR (em.legal_entity_id<>he AND EXISTS(SELECT 1 FROM hft_phase1.host_assignment ha WHERE (ha.home_entity,ha.employee_id,ha.host_entity,ha.host_site,ha.host_warehouse)=(em.legal_entity_id,em.employee_id,he,hs,hw) AND ha.active AND ha.ordinary_roles&&ARRAY['STORES_OPERATOR','STORES_IN_CHARGE','PROCUREMENT','QC_INSPECTOR']) AND (SELECT count(*) FROM hft.employee other WHERE other.employee_id=em.employee_id)=1)))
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
   IF serial<>'' THEN INSERT INTO hft.serial_registry(legal_entity_id,item_code,serial_no,warehouse_id,state,product_version_code,batch_no) VALUES(he,code,serial,hw,'AVAILABLE',selected_version,lot); END IF;
  ELSIF action='OPENING' THEN
   source_id:=NULL;dest_loc:=loc;stock_kind:='OPENING';
   IF EXISTS(SELECT 1 FROM hft.stock_account WHERE (legal_entity_id,site_id,warehouse_id,item_code,product_version_code,location_key,batch_key,serial_key)=(he,hs,hw,code,selected_version,loc,lot,serial)) THEN RAISE EXCEPTION 'HF133_OPENING_DUPLICATE' USING ERRCODE='23505'; END IF;
   IF serial<>'' THEN INSERT INTO hft.serial_registry(legal_entity_id,item_code,serial_no,warehouse_id,state,product_version_code,batch_no) VALUES(he,code,serial,hw,'AVAILABLE',selected_version,lot); END IF;
   INSERT INTO hft.opening_count_session(legal_entity_id,warehouse_id,stock_epoch,status,counted_by) VALUES(he,hw,'PHASE1-'||req::text,'POSTED',sub) RETURNING id INTO doc_id;
   INSERT INTO hft.opening_count_line(session_id,line_no,item_code,inventory_state,location_key,serial_key,batch_key,counted_micro,variance_micro) VALUES(doc_id,1,code,'LOOSE',loc,serial,lot,qty,qty);
   source_doc:=doc_id::text;
  ELSIF action='ISSUE' THEN
   dest_loc:=loc;stock_kind:='ISSUE';target_bucket:='CUSTODY';target_holder:=holder;source_action:='ISSUE-1';
   INSERT INTO hft.material_issue(legal_entity_id,warehouse_id,employee_id,work_order_id,purpose,status,prepared_by,approved_by,phase1_request_id,recipient_home_entity_id)
   VALUES(he,hw,holder,NULLIF(p->>'workOrderId',''),p->>'purpose','ISSUED',sub,NULL,req,NULLIF(holder_home,he)) RETURNING id INTO doc_id;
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
   INSERT INTO hft.stock_account(legal_entity_id,site_id,warehouse_id,item_code,product_version_code,location_key,batch_key,serial_key,condition,account_kind,custodian_employee_id,recipient_home_entity_id)
   VALUES(he,dest_site,dest_warehouse,code,selected_version,dest_loc,lot,serial,target_condition,target_bucket,target_holder,CASE WHEN target_bucket='CUSTODY' THEN NULLIF(holder_home,he) END)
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
   IF dest.recipient_home_entity_id IS DISTINCT FROM (CASE WHEN target_bucket='CUSTODY' THEN NULLIF(holder_home,he) END) THEN RAISE EXCEPTION 'HF142_CUSTODY_IDENTITY_COLLISION'; END IF;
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
   UPDATE hft.serial_registry SET state='CUSTODY',custodian_employee_id=holder,recipient_home_entity_id=NULLIF(holder_home,he),version=version+1
   WHERE (legal_entity_id,item_code,serial_no,warehouse_id,product_version_code,state)=(he,code,serial,hw,selected_version,'AVAILABLE') AND custodian_employee_id IS NULL;
   IF NOT FOUND THEN RAISE EXCEPTION 'HF135_SERIAL_ISSUE_DENIED'; END IF;
  ELSIF serial<>'' AND action='RETURN' THEN
   UPDATE hft.serial_registry SET state=target_bucket,custodian_employee_id=NULL,recipient_home_entity_id=NULL,version=version+1
   WHERE (legal_entity_id,item_code,serial_no,warehouse_id,product_version_code,state,custodian_employee_id)=(he,code,serial,hw,selected_version,'CUSTODY',holder) AND custody_employee_entity_id=holder_home;
   IF NOT FOUND THEN RAISE EXCEPTION 'HF135_SERIAL_RETURN_DENIED'; END IF;
  END IF;
  INSERT INTO hft.stock_command(legal_entity_id,command_id,idempotency_key,payload_sha256,kind,source_document_id,source_action_key,actor_subject,approval_id,approval_revision,payload_contract_version,warehouse_id,item_code,location_id,batch_no,serial_no,site_id,quantity_micro,product_version_code,phase1_request_id,phase1_source_account_id,phase1_destination_account_id,source_receipt_id,source_line_no,phase1_destination_site_id,phase1_destination_warehouse_id)
  VALUES(he,req::text,req::text,payload_digest,stock_kind,source_doc,source_action,sub,NULL,NULL,'HFT_PHASE1_STOCK_V1',hw,code,loc,lot,serial,hs,qty,selected_version,req,source_id,dest_id,receipt_id,CASE WHEN action='RECEIVE' THEN receipt_line ELSE NULL END,CASE WHEN cross_transfer THEN dest_site ELSE NULL END,CASE WHEN cross_transfer THEN dest_warehouse ELSE NULL END) RETURNING id INTO cmd_id;
  IF action='ISSUE' THEN
   INSERT INTO hft.employee_custody(legal_entity_id,employee_id,issue_command_id,item_code,warehouse_id,issued_micro,serial_no,batch_no,location_id,product_version_code,recipient_home_entity_id)
   VALUES(he,holder,cmd_id,code,hw,qty,serial,lot,loc,selected_version,NULLIF(holder_home,he));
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
   result:=result||jsonb_build_object('employeeHomeEntity',holder_home,'employeeId',holder,'originalIssueId',NULLIF(original_issue,''),'condition',CASE WHEN action='RETURN' THEN return_condition ELSE NULL END,'availableAccountId',chosen.id::text,'availableAfterMicro',chosen.qty_micro::text,'availableAfterVersion',chosen.version::text);
  END IF;
  IF movement_evidence IS NOT NULL THEN result:=result||movement_evidence; END IF;
  audit_event:=jsonb_build_object('schema','HFT_PHASE1_STOCK_EVENT_V1','actor',sub,'homeEntity',e,'employeeId',emp,'personId',person,'sessionId',a->>'sessionId','payloadSha256',payload_digest,'result',result);
  audit_text:=audit_event::text;
  INSERT INTO hft.audit_outbox(command_id,canonical_event,canonical_text,canonical_sha256) VALUES(cmd_id,audit_event,audit_text,encode(sha256(convert_to(audit_text,'UTF8')),'hex')) RETURNING id INTO outbox_id;
  INSERT INTO hft.audit_delivery(outbox_id,state) VALUES(outbox_id,'PENDING');
  INSERT INTO hft.stock_command_outcome(command_id,result,committed_by) VALUES(cmd_id,result,sub);
  SELECT * INTO STRICT chosen FROM hft.stock_account WHERE id=CASE WHEN action='RETURN' THEN orig.phase1_source_account_id ELSE COALESCE(source_id,dest_id) END;
  INSERT INTO hft.stock_command_seal(command_id,movement_sha256,audit_sha256,outcome_sha256,quantity_micro,available_account_id,available_after_micro,available_after_version,sealed_by,product_version_code,employee_id,original_issue_command_id)
  VALUES(cmd_id,movement_digest,encode(sha256(convert_to(audit_text,'UTF8')),'hex'),encode(sha256(convert_to(result::text,'UTF8')),'hex'),qty,chosen.id,chosen.qty_micro,chosen.version,sub,selected_version,holder,original_issue);
 END IF;
 IF action='RECEIVE' AND qty=0 THEN result:=result||jsonb_build_object('invoiceLineId',il.id::text,'grnId',doc_id::text,'receiptId',receipt_id::text,'physicalReceiptId',p->>'physicalReceiptId','deliveredMicro',delivered::text,'rejectedMicro',(delivered-qty)::text,'qcNote',qc_note)||coalesce(movement_evidence,'{}'::jsonb); END IF;
 INSERT INTO hft_phase1_inventory.operation(request_id,action,host_entity,host_site,host_warehouse,home_entity,employee_id,person_id,actor_subject,session_id,payload,payload_sha256,command_uuid,count_request_id,result)
 VALUES(req,action,he,hs,hw,e,emp,person,sub,a->>'sessionId',p,payload_digest,cmd_id,count_id,result);
 IF action='RECEIVE' THEN PERFORM hft_phase1_inventory.assert_receipt_source_v1(doc_id,receipt_line); END IF;
 IF cmd_id IS NOT NULL THEN PERFORM hft_phase1_inventory.assert_seal_v1(cmd_id); END IF;
 SET CONSTRAINTS ALL IMMEDIATE;
 RETURN result;
END $hf165$;
RESET ROLE;
DO $cleanup$ BEGIN
 IF session_user='hft_r1_retained_masters_np077_owner' THEN
  REVOKE hft_engineering,hft_r1_phase1_owner,hft_r1_phase1_inventory_owner FROM hft_r1_retained_masters_np077_owner GRANTED BY CURRENT_USER;
  IF pg_has_role(session_user,'hft_engineering','SET') OR pg_has_role(session_user,'hft_r1_phase1_owner','SET') OR pg_has_role(session_user,'hft_r1_phase1_inventory_owner','SET') THEN RAISE EXCEPTION 'HF165_ROLE_RESTORE'; END IF;
 END IF;
END $cleanup$;
DO $check$ BEGIN IF NOT EXISTS(SELECT FROM pg_proc WHERE oid=to_regprocedure('hft_phase1_inventory.dispatch_v1(jsonb,jsonb)') AND encode(sha256(convert_to(prosrc,'UTF8')),'hex')='de63f425d158455a39aa162c925251eeccf9a97f65b79705054def3d1514f925' AND pg_get_userbyid(proowner)='hft_r1_phase1_inventory_owner' AND prosecdef=true)
 OR NOT EXISTS(SELECT FROM pg_proc WHERE oid=to_regprocedure('hft.enforce_stock_command_parent_v3()') AND encode(sha256(convert_to(prosrc,'UTF8')),'hex')='f38e28ee3a37198d49bb88754cf2532293cbc63f179a9862e48b511837022e62' AND pg_get_userbyid(proowner)='hft_engineering' AND prosecdef=false)
 OR NOT EXISTS(SELECT FROM pg_proc WHERE oid=to_regprocedure('hft_phase1_inventory.assert_seal_v1(uuid)') AND encode(sha256(convert_to(prosrc,'UTF8')),'hex')='af4ff3b00d742384c0514f0c0ce7e5755a863545dc362659224f1f81c95ab8d0' AND pg_get_userbyid(proowner)='hft_r1_phase1_inventory_owner' AND prosecdef=false)
 OR NOT EXISTS(SELECT FROM pg_proc WHERE oid=to_regprocedure('hft_phase1_inventory.assert_serial_state_v1(text,text,text)') AND encode(sha256(convert_to(prosrc,'UTF8')),'hex')='5fe0675be863a769a49c422dc95d8a6b0ff01f096af81173fa9e3fb2c15d83cf' AND pg_get_userbyid(proowner)='hft_r1_phase1_inventory_owner' AND prosecdef=false)
 OR NOT EXISTS(SELECT FROM pg_proc WHERE oid=to_regprocedure('hft_phase1.dispatch_v1(jsonb,jsonb)') AND encode(sha256(convert_to(prosrc,'UTF8')),'hex')='2ebf928c096c298894f7daa4690cd3777fb734b10254427c7beb9cd4445ae1fe' AND pg_get_userbyid(proowner)='hft_r1_phase1_owner' AND prosecdef=true)
 OR NOT EXISTS(SELECT FROM pg_proc WHERE oid=to_regprocedure('hft_phase1_inventory.post_part_v1(jsonb,jsonb,jsonb)') AND encode(sha256(convert_to(prosrc,'UTF8')),'hex')='d037bcc5639e5bd582084baa63bd88bd28dc55d3147a1c2d65448b3fad783002' AND pg_get_userbyid(proowner)='hft_r1_phase1_inventory_owner' AND prosecdef=false)
 OR NOT EXISTS(SELECT FROM pg_proc WHERE oid=to_regprocedure('hft_phase1_inventory.fulfil_v1(jsonb,jsonb)') AND encode(sha256(convert_to(prosrc,'UTF8')),'hex')='3bb4f5375b41a3869bfe31e0f42bb6d5d6073e6956b90e42ff7039bbb927e108' AND pg_get_userbyid(proowner)='hft_r1_phase1_inventory_owner' AND prosecdef=false) THEN RAISE EXCEPTION 'HF165_READBACK_DENIED'; END IF; END $check$;
COMMIT;
