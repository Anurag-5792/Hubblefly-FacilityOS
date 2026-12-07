-- HF107 bounded canonical receipt source issuance.
-- Forward candidate only. Requires independently admitted full P0/P2/OPS-A2
-- typed source chain and exact HF106. No protected approval or ledger writes.
BEGIN;
DO $STOP_HF107$ BEGIN RAISE EXCEPTION 'HF107_RECEIPT_SOURCE_INSTALLATION_NOT_ADMITTED'; END $STOP_HF107$;
DO $prerequisites$ BEGIN
 IF to_regprocedure('hft.ops_a2_resolve_signed_grn_line_v3(jsonb,jsonb)') IS NULL
 OR to_regprocedure('hft.p0_resolve_count_leaf_v1(text,text,text)') IS NULL
 OR to_regclass('hft.protected_stock_approval') IS NULL
 OR NOT EXISTS(SELECT 1 FROM pg_attribute WHERE attrelid='hft.grn'::regclass AND attname='authorization_revision' AND NOT attisdropped)
 OR NOT EXISTS(SELECT 1 FROM pg_attribute WHERE attrelid='hft.grn_partial_receipt'::regclass AND attname='ops_a2_product_version_code' AND NOT attisdropped)
 OR NOT EXISTS(SELECT 1 FROM pg_trigger WHERE tgrelid='hft.grn_partial_receipt'::regclass AND tgname='p2_grn_receipt_revision' AND tgenabled IN('O','A'))
 THEN RAISE EXCEPTION 'HF107_TYPED_RECEIPT_CHAIN_REQUIRED'; END IF;
END $prerequisites$;
-- No new quantity or stock tables. These rows are immutable linkage/evidence
-- for the single canonical receipt row and its original source authorization.
SET LOCAL ROLE hft_r1_grn_workflow_owner;
CREATE TABLE hft_grn_workflow.receipt_issuance(
 request_id uuid PRIMARY KEY,grn_id uuid NOT NULL UNIQUE REFERENCES hft_grn_workflow.draft_evidence(grn_id),
 legal_entity_id text NOT NULL,site_id text NOT NULL,warehouse_id text NOT NULL,
 actor_subject text NOT NULL,actor_employee text NOT NULL,actor_person text NOT NULL,
 payload_sha256 text NOT NULL CHECK(payload_sha256~'^[0-9a-f]{64}$'),
 evidence_sha256 text NOT NULL CHECK(evidence_sha256~'^[0-9a-f]{64}$' AND evidence_sha256<>repeat('0',64)),
 reason text NOT NULL,source_revision bigint NOT NULL CHECK(source_revision>0),
 recorded_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
CREATE TABLE hft_grn_workflow.receipt_issuance_link(
 request_id uuid NOT NULL REFERENCES hft_grn_workflow.receipt_issuance(request_id),
 fragment_id uuid PRIMARY KEY REFERENCES hft_grn_workflow.fragment_release(fragment_id),
 receipt_id uuid NOT NULL UNIQUE REFERENCES hft.grn_partial_receipt(id),
 leaf_path text NOT NULL,receipt_sha256 text NOT NULL CHECK(receipt_sha256~'^[0-9a-f]{64}$'),item_version bigint NOT NULL,uom text NOT NULL
);
DO $immutable$ DECLARE t text; BEGIN
 FOREACH t IN ARRAY ARRAY['receipt_issuance','receipt_issuance_link'] LOOP
  EXECUTE format('CREATE TRIGGER immutable_evidence BEFORE UPDATE OR DELETE OR TRUNCATE ON hft_grn_workflow.%I FOR EACH STATEMENT EXECUTE FUNCTION hft_grn_workflow.deny_change_v1()',t);
  EXECUTE format('ALTER TABLE hft_grn_workflow.%I ENABLE ALWAYS TRIGGER immutable_evidence',t);
 END LOOP;
END $immutable$;
REVOKE ALL ON hft_grn_workflow.receipt_issuance,hft_grn_workflow.receipt_issuance_link FROM PUBLIC;
RESET ROLE;
-- Canonical schema owner already owns the original GRN/receipt tables and
-- their locked integrity triggers. Do not grant stock UPDATE to the low
-- privilege receiving owner just to satisfy FOR SHARE in those triggers.
-- This fixed helper is never executable by the app login or PUBLIC.
SET LOCAL ROLE hft_engineering;
-- HF107 demonstrated P2 source-revision trigger compatibility correction.
-- Preserve the original comparisons and exact revision semantics. Separate
-- table branches before accessing NEW/OLD fields; PL/pgSQL evaluates the
-- previous combined predicates against records of different table shapes.
DO $hf107_p2_pins$ BEGIN
 IF (SELECT prosrc FROM pg_proc WHERE oid='hft.p2_bump_source_revision_v1()'::regprocedure) IS DISTINCT FROM $original_header$
BEGIN
 IF TG_TABLE_NAME='grn' AND
   (NEW.supplier_id,NEW.invoice_id,NEW.invoice_key,NEW.invoice_date,
    NEW.warehouse_id,NEW.authorized_by,NEW.physical_receipt_id)
   IS DISTINCT FROM
   (OLD.supplier_id,OLD.invoice_id,OLD.invoice_key,OLD.invoice_date,
    OLD.warehouse_id,OLD.authorized_by,OLD.physical_receipt_id)
 THEN NEW.authorization_revision:=OLD.authorization_revision+1;
 ELSIF TG_TABLE_NAME='material_issue' AND
   (NEW.employee_id,NEW.warehouse_id,NEW.purpose,NEW.approved_by)
   IS DISTINCT FROM
   (OLD.employee_id,OLD.warehouse_id,OLD.purpose,OLD.approved_by)
 THEN NEW.authorization_revision:=OLD.authorization_revision+1;
 ELSIF TG_TABLE_NAME='material_return' AND
   (NEW.issue_id,NEW.condition,NEW.accepted_by,NEW.evidence_reference)
   IS DISTINCT FROM
   (OLD.issue_id,OLD.condition,OLD.accepted_by,OLD.evidence_reference)
 THEN NEW.authorization_revision:=OLD.authorization_revision+1;
 END IF;
 RETURN NEW;
END $original_header$
 OR (SELECT prosrc FROM pg_proc WHERE oid='hft.p2_bump_unposted_receipt_revision_v1()'::regprocedure) IS DISTINCT FROM $original_receipt$
DECLARE source_grn uuid;
BEGIN
 IF TG_OP='UPDATE' AND
   (NEW.receipt_key,NEW.line_no,NEW.accepted_micro,NEW.qc_state,
    NEW.evidence_reference,NEW.location_id,NEW.batch_no,NEW.serial_no)
   IS NOT DISTINCT FROM
   (OLD.receipt_key,OLD.line_no,OLD.accepted_micro,OLD.qc_state,
    OLD.evidence_reference,OLD.location_id,OLD.batch_no,OLD.serial_no)
 THEN RETURN NULL; END IF;
 source_grn:=CASE WHEN TG_OP='DELETE' THEN OLD.grn_id ELSE NEW.grn_id END;
 UPDATE hft.grn SET authorization_revision=authorization_revision+1
 WHERE id=source_grn;
 RETURN NULL;
END $original_receipt$
 THEN RAISE EXCEPTION 'HF107_P2_REVISION_SOURCE_DRIFT'; END IF;
END $hf107_p2_pins$;
CREATE OR REPLACE FUNCTION hft.p2_bump_source_revision_v1() RETURNS trigger
LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
BEGIN
 IF TG_TABLE_NAME='grn' THEN
  IF (NEW.supplier_id,NEW.invoice_id,NEW.invoice_key,NEW.invoice_date,
      NEW.warehouse_id,NEW.authorized_by,NEW.physical_receipt_id)
     IS DISTINCT FROM
     (OLD.supplier_id,OLD.invoice_id,OLD.invoice_key,OLD.invoice_date,
      OLD.warehouse_id,OLD.authorized_by,OLD.physical_receipt_id)
  THEN NEW.authorization_revision:=OLD.authorization_revision+1; END IF;
 ELSIF TG_TABLE_NAME='material_issue' THEN
  IF (NEW.employee_id,NEW.warehouse_id,NEW.purpose,NEW.approved_by)
     IS DISTINCT FROM
     (OLD.employee_id,OLD.warehouse_id,OLD.purpose,OLD.approved_by)
  THEN NEW.authorization_revision:=OLD.authorization_revision+1; END IF;
 ELSIF TG_TABLE_NAME='material_return' THEN
  IF (NEW.issue_id,NEW.condition,NEW.accepted_by,NEW.evidence_reference)
     IS DISTINCT FROM
     (OLD.issue_id,OLD.condition,OLD.accepted_by,OLD.evidence_reference)
  THEN NEW.authorization_revision:=OLD.authorization_revision+1; END IF;
 END IF;
 RETURN NEW;
END $$;
-- Typed source changes must also invalidate an earlier revision. Keep all
-- existing revision and posted-source immutability controls in force.
CREATE OR REPLACE FUNCTION hft.p2_bump_unposted_receipt_revision_v1()
RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
DECLARE source_grn uuid;
BEGIN
 IF TG_OP='UPDATE' AND
   (NEW.receipt_key,NEW.line_no,NEW.accepted_micro,NEW.qc_state,
    NEW.evidence_reference,NEW.location_id,NEW.batch_no,NEW.serial_no,
    NEW.ops_a2_item_code,NEW.ops_a2_product_version_code)
   IS NOT DISTINCT FROM
   (OLD.receipt_key,OLD.line_no,OLD.accepted_micro,OLD.qc_state,
    OLD.evidence_reference,OLD.location_id,OLD.batch_no,OLD.serial_no,
    OLD.ops_a2_item_code,OLD.ops_a2_product_version_code)
 THEN RETURN NULL; END IF;
 source_grn:=CASE WHEN TG_OP='DELETE' THEN OLD.grn_id ELSE NEW.grn_id END;
 UPDATE hft.grn SET authorization_revision=authorization_revision+1
 WHERE id=source_grn;
 RETURN NULL;
END $$;
CREATE FUNCTION hft.hf107_issue_receipt_source_v1(e text,employee text,subject text,person text,login_version bigint,employee_version bigint,s text,w text,p jsonb)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER VOLATILE SET search_path=pg_catalog,pg_temp AS $fn$
DECLARE ctx jsonb; g hft.grn%ROWTYPE; gl hft.grn_line%ROWTYPE; inv hft.supplier_invoice%ROWTYPE;
 il hft.supplier_invoice_line%ROWTYPE; de hft_grn_workflow.draft_evidence%ROWTYPE;
 old hft_grn_workflow.receipt_issuance%ROWTYPE; frag hft_grn_workflow.inspection_fragment%ROWTYPE;
 ins hft_grn_workflow.inspection_revision%ROWTYPE; chk hft_grn_workflow.fragment_check%ROWTYPE;
 rel hft_grn_workflow.fragment_release%ROWTYPE; v hft_grn_workflow.line_version%ROWTYPE; it hft.item%ROWTYPE;
 row_value jsonb; rid uuid; digest text; reason_value text; evidence text; action text; grn_uuid uuid;
 checker_subject text; checker_person text; checker_employee text; receipt_uuid uuid; leaf text; leaf_path text;
 ids uuid[]:=ARRAY[]::uuid[]; links jsonb:='[]'::jsonb; current_revision bigint; total numeric; receipt_digest text;
BEGIN
 IF session_user<>'hft_r1_grn_workflow_np_login' OR current_setting('transaction_isolation')<>'serializable'
 OR NOT EXISTS(SELECT 1 FROM pg_locks WHERE locktype='advisory' AND database=(SELECT oid FROM pg_database WHERE datname=current_database())
 AND pid=pg_backend_pid() AND classid=1212568624::oid AND objid=77::oid AND objsubid=2 AND granted AND mode='ExclusiveLock')
 THEN RAISE EXCEPTION 'HF107_RESTRICTED_SESSION_FENCE_REQUIRED' USING ERRCODE='42501'; END IF;
 ctx:=hft_employee_login.employee_login_context_v1(e,employee,subject,person,login_version,employee_version);
 IF ctx->>'siteId' IS DISTINCT FROM s OR NOT EXISTS(SELECT 1 FROM hft.warehouse WHERE legal_entity_id=e AND site_id=s AND warehouse_id=w AND active)
 OR NOT EXISTS(SELECT 1 FROM jsonb_array_elements(ctx->'assignments') a CROSS JOIN LATERAL jsonb_array_elements(a->'periods') period
 WHERE (a->'scope'->>'legalEntityId',a->'scope'->>'siteId',a->'scope'->>'warehouseId')=(e,s,w)
 AND period->'roles' ? 'OWNER_ADMIN' AND (period->>'from')::timestamptz<=clock_timestamp() AND (period->>'to' IS NULL OR (period->>'to')::timestamptz>clock_timestamp()))
 THEN RAISE EXCEPTION 'HF107_CURRENT_OWNER_SCOPE_REQUIRED' USING ERRCODE='42501'; END IF;
 PERFORM pg_advisory_xact_lock(1212568624,105);
 PERFORM pg_advisory_xact_lock(hashtextextended('HFT:GATE:'||e||':'||s||':'||w,0));
 action:=p->>'action';
 IF action='READ_RECEIPT_SOURCE' THEN
  IF p IS DISTINCT FROM jsonb_build_object('action',action,'requestId',p->>'requestId') THEN RAISE EXCEPTION 'HF107_INPUT_DENIED'; END IF;
  SELECT * INTO old FROM hft_grn_workflow.receipt_issuance x WHERE x.request_id::text=p->>'requestId'
   AND (x.legal_entity_id,x.site_id,x.warehouse_id,x.actor_subject,x.actor_employee,x.actor_person)=(e,s,w,subject,employee,person);
  IF NOT FOUND THEN RAISE EXCEPTION 'HF107_RECEIPT_REQUEST_UNAVAILABLE'; END IF;
  rid:=old.request_id;grn_uuid:=old.grn_id;
 ELSIF action='ISSUE_RECEIPT_SOURCE' THEN
  reason_value:=p->>'reason';evidence:=p->>'evidenceSha256';
  IF p IS DISTINCT FROM jsonb_build_object('action',action,'requestId',p->>'requestId','grnId',p->>'grnId','reason',reason_value,'evidenceSha256',evidence,'confirm',true,'fragments',p->'fragments')
  OR p->>'requestId' IS NULL OR p->>'requestId'!~'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'
  OR evidence IS NULL OR evidence!~'^[0-9a-f]{64}$' OR evidence=repeat('0',64)
  OR reason_value IS NULL OR reason_value<>btrim(reason_value) OR length(reason_value) NOT BETWEEN 8 AND 500
  OR jsonb_typeof(p->'fragments') IS DISTINCT FROM 'array' THEN RAISE EXCEPTION 'HF107_INPUT_DENIED'; END IF;
  IF jsonb_array_length(p->'fragments') NOT BETWEEN 1 AND 50 THEN RAISE EXCEPTION 'HF107_FRAGMENT_LIMIT'; END IF;
  rid:=(p->>'requestId')::uuid;digest:=encode(sha256(convert_to(p::text,'UTF8')),'hex');
  IF EXISTS(SELECT 1 FROM hft_grn_workflow.request_event WHERE request_id=rid) OR EXISTS(SELECT 1 FROM hft_grn_workflow.receiving_event WHERE request_id=rid)
   THEN RAISE EXCEPTION 'HF107_REQUEST_CONFLICT'; END IF;
  SELECT * INTO old FROM hft_grn_workflow.receipt_issuance WHERE request_id=rid;
  IF FOUND THEN
   IF (old.legal_entity_id,old.site_id,old.warehouse_id,old.actor_subject,old.actor_employee,old.actor_person,old.payload_sha256)
     IS DISTINCT FROM (e,s,w,subject,employee,person,digest) THEN RAISE EXCEPTION 'HF107_REQUEST_CONFLICT'; END IF;
   grn_uuid:=old.grn_id;
  ELSE
   SELECT * INTO de FROM hft_grn_workflow.draft_evidence x WHERE x.grn_id::text=p->>'grnId' AND (x.legal_entity_id,x.site_id,x.warehouse_id)=(e,s,w);
   IF NOT FOUND OR de.actor_person_id=person OR de.actor_subject=subject OR de.actor_employee_id=employee THEN RAISE EXCEPTION 'HF107_INDEPENDENT_OWNER_REQUIRED' USING ERRCODE='42501'; END IF;
   grn_uuid:=de.grn_id;
   SELECT * INTO g FROM hft.grn WHERE id=grn_uuid AND legal_entity_id=e AND warehouse_id=w AND status='DRAFT' AND prepared_by=de.actor_subject AND checked_by IS NULL AND authorized_by IS NULL FOR UPDATE;
   IF NOT FOUND OR EXISTS(SELECT 1 FROM hft.grn_partial_receipt WHERE grn_id=grn_uuid)
    OR EXISTS(SELECT 1 FROM hft.protected_stock_approval a WHERE a.legal_entity_id=e AND a.document_id=grn_uuid::text)
    OR EXISTS(SELECT 1 FROM hft_grn_workflow.receipt_issuance x WHERE x.grn_id=grn_uuid)
   THEN RAISE EXCEPTION 'HF107_UNISSUED_DRAFT_REQUIRED'; END IF;
   SELECT i.* INTO inv FROM hft.supplier_invoice i JOIN hft.supplier a USING(legal_entity_id,supplier_id)
    WHERE i.id=g.invoice_id AND i.legal_entity_id=e AND i.status='VERIFIED' AND a.active AND i.supplier_id=g.supplier_id AND i.invoice_key=g.invoice_key AND i.invoice_date=g.invoice_date FOR SHARE OF i,a;
   IF NOT FOUND THEN RAISE EXCEPTION 'HF107_VERIFIED_INVOICE_REQUIRED'; END IF;
   -- All selected source fragments are validated and inserted atomically.
   -- A later failure rolls back earlier receipt rows AND header revision.
   FOR row_value IN SELECT value FROM jsonb_array_elements(p->'fragments') LOOP
    IF row_value IS DISTINCT FROM jsonb_build_object('fragmentId',row_value->>'fragmentId','expectedInspectionId',row_value->>'expectedInspectionId','leafLocationId',row_value->>'leafLocationId')
    THEN RAISE EXCEPTION 'HF107_FRAGMENT_INPUT_DENIED'; END IF;
    SELECT * INTO frag FROM hft_grn_workflow.inspection_fragment f WHERE f.fragment_id::text=row_value->>'fragmentId' AND f.grn_id=grn_uuid;
    IF NOT FOUND OR frag.fragment_id=ANY(ids) THEN RAISE EXCEPTION 'HF107_FRAGMENT_SCOPE_OR_DUPLICATE'; END IF;
    ids:=array_append(ids,frag.fragment_id);
    SELECT * INTO STRICT ins FROM hft_grn_workflow.inspection_revision x WHERE x.fragment_id=frag.fragment_id ORDER BY revision DESC LIMIT 1;
    SELECT * INTO chk FROM hft_grn_workflow.fragment_check x WHERE x.fragment_id=frag.fragment_id AND x.inspection_id=ins.inspection_id;
    IF NOT FOUND THEN RAISE EXCEPTION 'HF107_INDEPENDENT_CHECK_REQUIRED'; END IF;
    SELECT * INTO rel FROM hft_grn_workflow.fragment_release x WHERE x.fragment_id=frag.fragment_id AND x.inspection_id=ins.inspection_id;
    IF NOT FOUND OR ins.result<>'PASS' OR ins.inspection_id::text IS DISTINCT FROM row_value->>'expectedInspectionId'
    OR (rel.actor_subject,rel.actor_employee,rel.actor_person) IS DISTINCT FROM (subject,employee,person)
    OR chk.actor_person IN(person,ins.actor_person,de.actor_person_id) OR chk.actor_employee IN(employee,ins.actor_employee,de.actor_employee_id)
    OR ins.actor_person IN(person,de.actor_person_id) OR ins.actor_employee IN(employee,de.actor_employee_id)
    THEN RAISE EXCEPTION 'HF107_RELEASE_OR_INDEPENDENCE_REQUIRED'; END IF;
    IF checker_subject IS NULL THEN checker_subject:=chk.actor_subject;checker_person:=chk.actor_person;checker_employee:=chk.actor_employee;
    ELSIF (checker_subject,checker_person,checker_employee) IS DISTINCT FROM (chk.actor_subject,chk.actor_person,chk.actor_employee)
    THEN RAISE EXCEPTION 'HF107_HEADER_CHECKER_MUST_MATCH'; END IF;
    SELECT * INTO STRICT gl FROM hft.grn_line WHERE grn_id=grn_uuid AND line_no=frag.line_no AND legal_entity_id=e FOR SHARE;
    SELECT * INTO STRICT v FROM hft_grn_workflow.line_version WHERE grn_id=grn_uuid AND line_no=frag.line_no AND legal_entity_id=e AND item_code=gl.item_code;
    SELECT i.* INTO it FROM hft.item i JOIN hft.item_version_catalog m USING(legal_entity_id,item_code)
     WHERE i.legal_entity_id=e AND i.item_code=gl.item_code AND i.active AND m.version_code=v.version_code AND m.state='ACTIVE' FOR SHARE OF i,m;
    IF NOT FOUND OR (it.control_type='NONE' AND (frag.batch_no<>'' OR frag.serial_no<>''))
    OR (it.control_type='BATCH' AND (frag.batch_no='' OR frag.serial_no<>''))
    OR (it.control_type='SERIAL' AND (frag.serial_no='' OR frag.batch_no<>'' OR frag.quantity_micro<>1000000))
    THEN RAISE EXCEPTION 'HF107_CURRENT_ITEM_VERSION_OR_TRACE_DENIED'; END IF;
    IF frag.serial_no<>'' AND (EXISTS(SELECT 1 FROM hft.serial_registry x WHERE x.legal_entity_id=e AND x.item_code=it.item_code AND x.serial_no=frag.serial_no)
    OR EXISTS(SELECT 1 FROM hft.grn_partial_receipt x WHERE x.legal_entity_id=e AND x.ops_a2_item_code=it.item_code AND x.serial_no=frag.serial_no))
    THEN RAISE EXCEPTION 'HF107_SERIAL_ALREADY_REFERENCED'; END IF;
    SELECT * INTO STRICT il FROM hft.supplier_invoice_line WHERE id=gl.invoice_line_id AND invoice_id=inv.id AND legal_entity_id=e AND item_code=it.item_code FOR SHARE;
    IF gl.invoice_id IS DISTINCT FROM inv.id OR gl.accepted_micro<>0 THEN RAISE EXCEPTION 'HF107_INVOICE_LINE_DRIFT'; END IF;
    SELECT COALESCE(sum(r.accepted_micro),0) INTO total FROM hft.grn_partial_receipt r WHERE r.grn_id=grn_uuid AND r.line_no=gl.line_no;
    IF total+frag.quantity_micro>gl.ordered_micro THEN RAISE EXCEPTION 'HF107_GRN_RECEIPT_CEILING'; END IF;
    SELECT COALESCE(sum(r.accepted_micro),0) INTO total FROM hft.grn_partial_receipt r JOIN hft.grn_line l ON l.grn_id=r.grn_id AND l.line_no=r.line_no JOIN hft.grn h ON h.id=l.grn_id
     WHERE l.invoice_line_id=il.id AND h.status<>'CANCELLED';
    IF greatest(total,il.received_micro)+frag.quantity_micro>il.authorized_micro THEN RAISE EXCEPTION 'HF107_INVOICE_RECEIPT_CEILING'; END IF;
    leaf:=row_value->>'leafLocationId';
    IF leaf IS NULL OR leaf!~'^[A-Z0-9][A-Z0-9._:-]{1,63}$' THEN RAISE EXCEPTION 'HF107_LEAF_DENIED'; END IF;
    -- Existing locked P0 certification, not merely a terminal QR node.
    leaf_path:=hft.p0_resolve_count_leaf_v1(e,w,leaf);
    INSERT INTO hft.grn_partial_receipt(grn_id,receipt_key,line_no,accepted_micro,qc_state,evidence_reference,location_id,legal_entity_id,warehouse_id,batch_no,serial_no,ops_a2_item_code,ops_a2_product_version_code)
     VALUES(grn_uuid,frag.fragment_key,gl.line_no,frag.quantity_micro,'ACCEPTED',ins.evidence_reference,leaf,e,w,frag.batch_no,frag.serial_no,it.item_code,v.version_code) RETURNING id INTO receipt_uuid;
    SELECT encode(sha256(convert_to(to_jsonb(r)::text,'UTF8')),'hex') INTO STRICT receipt_digest FROM hft.grn_partial_receipt r WHERE r.id=receipt_uuid;
    links:=links||jsonb_build_array(jsonb_build_object('fragmentId',frag.fragment_id,'receiptId',receipt_uuid,'leafPath',leaf_path,'receiptSha256',receipt_digest,'itemVersion',it.version,'uom',it.uom));
   END LOOP;
   -- One source sealing batch per GRN: include every already released
   -- fragment, never strand a previously released fragment in a hidden queue.
   IF EXISTS(SELECT 1 FROM hft_grn_workflow.fragment_release x JOIN hft_grn_workflow.inspection_fragment f USING(fragment_id) WHERE f.grn_id=grn_uuid AND NOT f.fragment_id=ANY(ids))
   THEN RAISE EXCEPTION 'HF107_ALL_RELEASED_FRAGMENTS_REQUIRED'; END IF;
   UPDATE hft.grn SET status='AUTHORIZED',checked_by=checker_subject,authorized_by=subject WHERE id=grn_uuid AND status='DRAFT';
   IF NOT FOUND THEN RAISE EXCEPTION 'HF107_HEADER_REVISION_CONFLICT'; END IF;
   SELECT authorization_revision INTO STRICT current_revision FROM hft.grn WHERE id=grn_uuid;
   SET CONSTRAINTS hft.physical_receipt_requires_posting_consistency_v2,hft.grn_header_requires_posted_receipts_v2 IMMEDIATE;
   INSERT INTO hft_grn_workflow.receipt_issuance(request_id,grn_id,legal_entity_id,site_id,warehouse_id,actor_subject,actor_employee,actor_person,payload_sha256,evidence_sha256,reason,source_revision)
    VALUES(rid,grn_uuid,e,s,w,subject,employee,person,digest,evidence,reason_value,current_revision);
   INSERT INTO hft_grn_workflow.receipt_issuance_link(request_id,fragment_id,receipt_id,leaf_path,receipt_sha256,item_version,uom)
    SELECT rid,(j->>'fragmentId')::uuid,(j->>'receiptId')::uuid,j->>'leafPath',j->>'receiptSha256',(j->>'itemVersion')::bigint,j->>'uom' FROM jsonb_array_elements(links) j;
  END IF;
 ELSE RAISE EXCEPTION 'HF107_ACTION_DENIED'; END IF;
 SELECT * INTO STRICT old FROM hft_grn_workflow.receipt_issuance WHERE request_id=rid;
 SELECT * INTO STRICT g FROM hft.grn WHERE id=grn_uuid AND legal_entity_id=e AND warehouse_id=w;
 IF g.authorization_revision<>old.source_revision OR g.status NOT IN('AUTHORIZED','PARTIALLY_RECEIVED','RECEIVED') OR g.authorized_by IS DISTINCT FROM old.actor_subject
  THEN RAISE EXCEPTION 'HF107_RECEIPT_SOURCE_REVISION_DRIFT'; END IF;
 SELECT COALESCE(jsonb_agg(jsonb_build_object('receiptId',r.id,'fragmentId',x.fragment_id,'sourceActionKey',r.receipt_key||':'||r.line_no::text,'posted',EXISTS(SELECT 1 FROM hft.stock_command c WHERE c.source_receipt_id=r.id),
 'request',jsonb_build_object('contractVersion','HFT-R1-STORES-P0-PREPARE-V1','kind','IN','legalEntityId',e,'siteId',s,'warehouseId',w,'itemCode',r.ops_a2_item_code,'productVersion',r.ops_a2_product_version_code,'controlType',i.control_type,
 'quantity',trim_scale(r.accepted_micro::numeric/1000000)::text,'uom',i.uom,'serialNo',r.serial_no,'batchNo',r.batch_no,'leafLocationId',r.location_id,'grnId',upper(g.id::text),'receiptKey',r.receipt_key,'supplierId',g.supplier_id,'invoiceNumber',g.invoice_key,'qcState',r.qc_state,'qcEvidenceId',r.evidence_reference)) ORDER BY r.line_no,r.receipt_key),'[]'::jsonb)
 INTO links FROM hft_grn_workflow.receipt_issuance_link x JOIN hft.grn_partial_receipt r ON r.id=x.receipt_id
 JOIN hft.item i ON i.legal_entity_id=r.legal_entity_id AND i.item_code=r.ops_a2_item_code
 WHERE x.request_id=rid AND r.grn_id=grn_uuid AND r.legal_entity_id=e AND r.warehouse_id=w
 AND x.receipt_sha256=encode(sha256(convert_to(to_jsonb(r)::text,'UTF8')),'hex') AND i.version=x.item_version AND i.uom=x.uom AND i.active;
 IF jsonb_array_length(links)=0 OR jsonb_array_length(links)<>(SELECT count(*) FROM hft_grn_workflow.receipt_issuance_link WHERE request_id=rid)
 THEN RAISE EXCEPTION 'HF107_RECEIPT_READBACK_DENIED'; END IF;
 RETURN jsonb_build_object('state','CANONICAL_RECEIPT_SOURCE_RECORDED','requestId',rid,'grnId',grn_uuid,'sourceRevision',old.source_revision::text,'receipts',links,'durable',true,'stockChanged',false,'postingAuthorized',false);
END $fn$;
REVOKE ALL ON FUNCTION hft.hf107_issue_receipt_source_v1(text,text,text,text,bigint,bigint,text,text,jsonb) FROM PUBLIC;
RESET ROLE;
SET LOCAL ROLE hft_r1_grn_workflow_owner;
CREATE FUNCTION hft_grn_workflow.receiving_v3(e text,employee text,subject text,person text,login_version bigint,employee_version bigint,s text,w text,p jsonb)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER VOLATILE SET search_path=pg_catalog,pg_temp AS $fn$
BEGIN
 IF p->>'action' IN('ISSUE_RECEIPT_SOURCE','READ_RECEIPT_SOURCE') THEN
  RETURN hft.hf107_issue_receipt_source_v1(e,employee,subject,person,login_version,employee_version,s,w,p);
 END IF;
 IF p->>'requestId' IS NOT NULL AND EXISTS(SELECT 1 FROM hft_grn_workflow.receipt_issuance x WHERE x.request_id::text=p->>'requestId') THEN RAISE EXCEPTION 'HF107_REQUEST_CONFLICT'; END IF;
 RETURN hft_grn_workflow.receiving_v2(e,employee,subject,person,login_version,employee_version,s,w,p);
END $fn$;
REVOKE ALL ON FUNCTION hft_grn_workflow.receiving_v3(text,text,text,text,bigint,bigint,text,text,jsonb) FROM PUBLIC;
RESET ROLE;
-- Admission must supply exact restricted cross-schema privileges and verify
-- this function's owner/body; no runtime execute or stock grant in this file.
COMMIT;
