-- HF162: transactional supplier contacts and scoped operational MIS.
BEGIN;
DO $target$
BEGIN
 IF current_database()<>'hft_r1_retained_masters_np077' OR (SELECT oid::text FROM pg_database WHERE datname=current_database())<>'16397' OR current_setting('server_version_num')<>'180007' OR pg_is_in_recovery() OR session_user<>'hft_r1_retained_masters_np077_owner' THEN RAISE EXCEPTION 'HF162_TARGET_DENIED'; END IF;
END $target$;
SELECT pg_advisory_xact_lock(1212568624,77);
DO $preflight$
BEGIN
 IF NOT EXISTS(SELECT 1 FROM pg_proc WHERE oid=to_regprocedure('hft_phase1.dispatch_v1(jsonb,jsonb)') AND encode(sha256(convert_to(prosrc,'UTF8')),'hex')='e08c5aa79c84180df792df7f956312ed489e266ed697c6249a61c8ee9e5f3c7d' AND prosecdef AND pg_get_userbyid(proowner)='hft_r1_phase1_owner') THEN RAISE EXCEPTION 'HF162_BASELINE_DENIED'; END IF;
END $preflight$;
GRANT SELECT (legal_entity_id,site_id,warehouse_id,kind,committed_at,phase1_destination_site_id,phase1_destination_warehouse_id) ON hft.stock_command TO hft_r1_phase1_owner;
CREATE TABLE hft_phase1.supplier_contact_revision(
 legal_entity_id text NOT NULL,supplier_id text NOT NULL,supplier_version bigint NOT NULL CHECK(supplier_version>=1),
 request_id uuid NOT NULL UNIQUE REFERENCES hft_phase1.operation(request_id),
 contact_person text NOT NULL CHECK(length(contact_person)<=160),mobile text NOT NULL CHECK(length(mobile)<=32),email text NOT NULL CHECK(length(email)<=254),address text NOT NULL CHECK(length(address)<=500),gst_number text NOT NULL CHECK(length(gst_number)<=15),
 recorded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 PRIMARY KEY(legal_entity_id,supplier_id,supplier_version)
);
ALTER TABLE hft_phase1.supplier_contact_revision OWNER TO hft_r1_phase1_owner;
REVOKE ALL ON hft_phase1.supplier_contact_revision FROM PUBLIC,hft_r1_phase1_np_login;
CREATE TRIGGER hf162_supplier_contact_immutable BEFORE UPDATE OR DELETE OR TRUNCATE ON hft_phase1.supplier_contact_revision FOR EACH STATEMENT EXECUTE FUNCTION hft_phase1.deny_audit_change_v1();
ALTER TABLE hft_phase1.supplier_contact_revision ENABLE ALWAYS TRIGGER hf162_supplier_contact_immutable;
INSERT INTO hft_phase1.supplier_contact_revision(legal_entity_id,supplier_id,supplier_version,request_id,contact_person,mobile,email,address,gst_number,recorded_at)
 SELECT o.host_entity,o.result->>'code',(o.result->'after'->>'version')::bigint,o.request_id,coalesce(o.result->'after'->'contact'->>'contactPerson',''),coalesce(o.result->'after'->'contact'->>'mobile',''),coalesce(o.result->'after'->'contact'->>'email',''),coalesce(o.result->'after'->'contact'->>'address',''),coalesce(o.result->'after'->'contact'->>'gstNumber',''),o.recorded_at
 FROM hft_phase1.operation o JOIN hft.supplier s ON (s.legal_entity_id,s.supplier_id)=(o.host_entity,o.result->>'code')
 WHERE o.result->>'kind'='SUPPLIER' AND o.result->>'action' IN('CREATE','EDIT') AND jsonb_typeof(o.result->'after'->'contact')='object' AND (o.result->'after'->>'version')::bigint<=s.version;
CREATE OR REPLACE FUNCTION hft_phase1.dispatch_v1(a jsonb,p jsonb) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER VOLATILE SET search_path=pg_catalog,pg_temp AS $hf162$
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
   SELECT d.code,d.record FROM (SELECT DISTINCT ON (o.result->>'code') o.result->>'code' AS code,o.result->'after' AS record
   FROM hft_phase1.operation o WHERE (o.host_entity,o.host_site,o.host_warehouse)=(he,hs,hw) AND o.result->>'kind'='DISPATCH_DOCUMENT' AND o.result->>'action'='DISPATCH_DRAFT_SAVE'
   ORDER BY o.result->>'code',(o.result->'after'->>'revision')::bigint DESC) d
   WHERE position(lower(p->>'query') IN lower(d.code||' '||coalesce(d.record->'document'->>'documentNumber','')||' '||coalesce(d.record->'document'->>'consigneeName','')||' '||coalesce(d.record->'document'->>'ewayBillNo','')))>0
   ORDER BY d.code COLLATE "C" OFFSET (p->>'offset')::int LIMIT 101) x;
  RETURN jsonb_build_object('state','DISPATCH_DRAFTS_VERIFIED','rows',rows);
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
  RETURN jsonb_build_object('state','SFG_DIRECTORY_VERIFIED','items',sfg_items,'canEditDefinitions',owner_access,'sourceRevision',source_revision,'sourceSha256',source_digest,'source',source_document);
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
   WITH matched AS MATERIALIZED (
    SELECT r.value,c.document->'headers' AS headers,(r.value->>'row')::int AS row_no
    FROM hft_phase1.inventory_traceability_chunk c
    CROSS JOIN LATERAL jsonb_array_elements(c.document->'rows') r(value)
    WHERE (c.host_entity,c.host_site,c.host_warehouse,c.source_revision,c.record_type)=(he,hs,hw,trace_revision,p->>'recordType')
     AND (p->>'itemCode'='' OR r.value->>'code'=p->>'itemCode')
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
END $hf162$;
DO $postflight$
BEGIN
 IF NOT EXISTS(SELECT 1 FROM pg_proc WHERE oid=to_regprocedure('hft_phase1.dispatch_v1(jsonb,jsonb)') AND encode(sha256(convert_to(prosrc,'UTF8')),'hex')='f9f6f8ff0f501dae5eb293f597f26a3c69966c63c35621d38e543af986164ec8' AND prosecdef AND pg_get_userbyid(proowner)='hft_r1_phase1_owner' AND proconfig=ARRAY['search_path=pg_catalog, pg_temp'] AND has_function_privilege('hft_r1_phase1_np_login',oid,'EXECUTE') AND NOT has_function_privilege('hft_r1_phase1_np_login',oid,'EXECUTE WITH GRANT OPTION')) THEN RAISE EXCEPTION 'HF162_READBACK_DENIED'; END IF;
END $postflight$;
COMMIT;
