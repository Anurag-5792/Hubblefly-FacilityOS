-- HF105 canonical invoice-linked GRN drafts and immutable QC observations.
-- Forward candidate only. No posting/approval authority or receipt counter DML.
BEGIN;
DO $STOP_HF105$ BEGIN RAISE EXCEPTION 'HF105_GRN_QC_INSTALLATION_NOT_ADMITTED'; END $STOP_HF105$;
CREATE SCHEMA hft_grn_workflow;
REVOKE ALL ON SCHEMA hft_grn_workflow FROM PUBLIC;
-- Existing hft.grn / grn_line remain the sole GRN header and quantity source.
-- Extension records bind exact manufacturing versions and original evidence.
CREATE TABLE hft_grn_workflow.draft_evidence(
 grn_id uuid PRIMARY KEY REFERENCES hft.grn(id),
 legal_entity_id text NOT NULL,site_id text NOT NULL,warehouse_id text NOT NULL,
 actor_subject text NOT NULL,actor_employee_id text NOT NULL,actor_person_id text NOT NULL,
 evidence_sha256 text NOT NULL CHECK(evidence_sha256~'^[0-9a-f]{64}$' AND evidence_sha256<>repeat('0',64)),
 reason text NOT NULL CHECK(length(btrim(reason)) BETWEEN 8 AND 500),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 FOREIGN KEY(legal_entity_id,site_id,warehouse_id) REFERENCES hft_app_roles.scope_lock
);
CREATE TABLE hft_grn_workflow.line_version(
 grn_id uuid NOT NULL REFERENCES hft_grn_workflow.draft_evidence(grn_id),
 line_no integer NOT NULL,legal_entity_id text NOT NULL,item_code text NOT NULL,version_code text NOT NULL,
 PRIMARY KEY(grn_id,line_no),
 FOREIGN KEY(grn_id,line_no) REFERENCES hft.grn_line(grn_id,line_no),
 FOREIGN KEY(legal_entity_id,item_code,version_code) REFERENCES hft.item_version_catalog(legal_entity_id,item_code,version_code)
);
-- Observations are independent evidence, never a grn_partial_receipt or a
-- stock release approval. No update to accepted_micro or received_micro.
CREATE TABLE hft_grn_workflow.qc_observation(
 observation_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 grn_id uuid NOT NULL,line_no integer NOT NULL,
 observed_micro bigint NOT NULL CHECK(observed_micro>=0),
 result text NOT NULL CHECK(result IN('PASS','FAIL')),
 evidence_reference text NOT NULL CHECK(length(btrim(evidence_reference)) BETWEEN 2 AND 128),
 evidence_sha256 text NOT NULL CHECK(evidence_sha256~'^[0-9a-f]{64}$' AND evidence_sha256<>repeat('0',64)),
 actor_subject text NOT NULL,actor_employee_id text NOT NULL,actor_person_id text NOT NULL,
 recorded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 UNIQUE(grn_id,line_no),UNIQUE(grn_id,evidence_reference),
 FOREIGN KEY(grn_id,line_no) REFERENCES hft_grn_workflow.line_version(grn_id,line_no)
);
CREATE TABLE hft_grn_workflow.request_event(
 request_id uuid PRIMARY KEY,
 legal_entity_id text NOT NULL,site_id text NOT NULL,warehouse_id text NOT NULL,
 actor_subject text NOT NULL,actor_employee_id text NOT NULL,actor_person_id text NOT NULL,
 action text NOT NULL CHECK(action IN('CREATE_GRN','RECORD_QC')),
 payload_sha256 text NOT NULL CHECK(payload_sha256~'^[0-9a-f]{64}$'),
 grn_id uuid NOT NULL REFERENCES hft_grn_workflow.draft_evidence(grn_id),
 observation_id uuid REFERENCES hft_grn_workflow.qc_observation(observation_id),
 recorded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 CHECK((action='RECORD_QC')=(observation_id IS NOT NULL))
);
CREATE FUNCTION hft_grn_workflow.deny_change_v1() RETURNS trigger LANGUAGE plpgsql
 SET search_path=pg_catalog,pg_temp AS $fn$
BEGIN RAISE EXCEPTION 'HF105_IMMUTABLE_EVIDENCE'; END $fn$;
DO $triggers$ DECLARE t text; BEGIN
 FOREACH t IN ARRAY ARRAY['draft_evidence','line_version','qc_observation','request_event'] LOOP
  EXECUTE format('CREATE TRIGGER immutable_evidence BEFORE UPDATE OR DELETE OR TRUNCATE ON hft_grn_workflow.%I FOR EACH STATEMENT EXECUTE FUNCTION hft_grn_workflow.deny_change_v1()',t);
  EXECUTE format('ALTER TABLE hft_grn_workflow.%I ENABLE ALWAYS TRIGGER immutable_evidence',t);
 END LOOP;
END $triggers$;
CREATE FUNCTION hft_grn_workflow.quantity_micro_v1(v text) RETURNS bigint LANGUAGE plpgsql IMMUTABLE
 SET search_path=pg_catalog,pg_temp AS $fn$
DECLARE n numeric; BEGIN
 IF v IS NULL OR length(v)>26 OR v!~'^(0|[1-9][0-9]*)(\.[0-9]{1,6})?$' THEN RAISE EXCEPTION 'HF105_QUANTITY_DENIED'; END IF;
 n:=v::numeric*1000000;
 IF n>9223372036854775807 THEN RAISE EXCEPTION 'HF105_QUANTITY_DENIED'; END IF;
 RETURN n::bigint;
END $fn$;

CREATE FUNCTION hft_grn_workflow.dispatch_v1(e text,employee text,subject text,person text,login_version bigint,employee_version bigint,s text,w text,p jsonb)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER VOLATILE SET search_path=pg_catalog,pg_temp AS $fn$
DECLARE ctx jsonb; can_read boolean; can_prepare boolean; can_qc boolean; action text;
 inv hft.supplier_invoice%ROWTYPE; il hft.supplier_invoice_line%ROWTYPE;
 g hft.grn%ROWTYPE; gl hft.grn_line%ROWTYPE; evidence hft_grn_workflow.draft_evidence%ROWTYPE;
 req hft_grn_workflow.request_event%ROWTYPE; obs hft_grn_workflow.qc_observation%ROWTYPE;
 request_uuid uuid; digest text; grn_uuid uuid; row_value jsonb; rows_value jsonb;
 ver text; item_control text; amount bigint; used numeric; line_number integer:=0; seen uuid[]:=ARRAY[]::uuid[];
BEGIN
 -- Runtime takes the existing role/session fence before the transaction.
 IF NOT EXISTS(SELECT 1 FROM pg_locks WHERE locktype='advisory' AND database=(SELECT oid FROM pg_database WHERE datname=current_database())
  AND pid=pg_backend_pid() AND classid=1212568624::oid AND objid=77::oid AND objsubid=2 AND granted
  AND mode IN('ShareLock','ExclusiveLock')) THEN RAISE EXCEPTION 'HF105_SESSION_FENCE_REQUIRED'; END IF;
 ctx:=hft_employee_login.employee_login_context_v1(e,employee,subject,person,login_version,employee_version);
 IF ctx->>'siteId' IS DISTINCT FROM s OR NOT EXISTS(SELECT 1 FROM hft_app_roles.scope_lock WHERE legal_entity_id=e AND site_id=s AND warehouse_id=w)
 OR NOT EXISTS(SELECT 1 FROM hft.warehouse WHERE legal_entity_id=e AND site_id=s AND warehouse_id=w AND active)
 THEN RAISE EXCEPTION 'HF105_SCOPE_DENIED' USING ERRCODE='42501'; END IF;
 SELECT COALESCE(bool_or(period->'roles' ?| ARRAY['OWNER_ADMIN','PROCUREMENT','STORES_IN_CHARGE','STORES_OPERATOR','STORES_CHECKER','QC_INSPECTOR','INVENTORY_AUDITOR','VIEWER']),false),
 COALESCE(bool_or(period->'roles' ? 'PROCUREMENT'),false),
 COALESCE(bool_or(period->'roles' ? 'QC_INSPECTOR'),false)
 INTO can_read,can_prepare,can_qc
 FROM jsonb_array_elements(ctx->'assignments') a CROSS JOIN LATERAL jsonb_array_elements(a->'periods') period
 WHERE a->'scope'->>'legalEntityId'=e AND a->'scope'->>'siteId'=s AND a->'scope'->>'warehouseId'=w
 AND (period->>'from')::timestamptz<=clock_timestamp() AND (period->>'to' IS NULL OR (period->>'to')::timestamptz>clock_timestamp());
 IF NOT can_read OR jsonb_typeof(p) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'HF105_ACCESS_DENIED' USING ERRCODE='42501'; END IF;
 action:=p->>'action';
 IF action IN('CREATE_GRN','RECORD_QC') THEN
  IF (action='CREATE_GRN' AND NOT can_prepare) OR (action='RECORD_QC' AND NOT can_qc)
  THEN RAISE EXCEPTION 'HF105_WRITE_ROLE_DENIED' USING ERRCODE='42501'; END IF;
  IF current_setting('transaction_isolation')<>'serializable' OR NOT EXISTS(SELECT 1 FROM pg_locks WHERE locktype='advisory' AND database=(SELECT oid FROM pg_database WHERE datname=current_database())
   AND pid=pg_backend_pid() AND classid=1212568624::oid AND objid=77::oid AND objsubid=2 AND granted AND mode='ExclusiveLock')
  THEN RAISE EXCEPTION 'HF105_SERIALIZABLE_WRITE_FENCE_REQUIRED'; END IF;
  PERFORM pg_advisory_xact_lock(1212568624,105);
  IF p->>'requestId' IS NULL OR p->>'evidenceSha256' IS NULL OR p->>'evidenceSha256'!~'^[0-9a-f]{64}$' OR p->>'evidenceSha256'=repeat('0',64)
  THEN RAISE EXCEPTION 'HF105_EVIDENCE_REQUIRED'; END IF;
  request_uuid:=(p->>'requestId')::uuid;digest:=encode(sha256(convert_to(p::text,'UTF8')),'hex');
  SELECT * INTO req FROM hft_grn_workflow.request_event WHERE request_id=request_uuid;
  IF FOUND THEN
   IF (req.legal_entity_id,req.site_id,req.warehouse_id,req.actor_subject,req.actor_employee_id,req.actor_person_id,req.action,req.payload_sha256)
    IS DISTINCT FROM (e,s,w,subject,employee,person,action,digest) THEN RAISE EXCEPTION 'HF105_REQUEST_CONFLICT'; END IF;
   -- Exact idempotent readback, never a second write.
   RETURN jsonb_build_object('state','REQUEST_RECORDED','requestId',req.request_id,'grnId',req.grn_id,'observationId',req.observation_id,'action',req.action,'stockChanged',false,'postingAuthorized',false,'durable',true);
  END IF;
 END IF;
 IF action='LOOKUP_INVOICE' THEN
  IF NOT can_prepare THEN RAISE EXCEPTION 'HF105_INVOICE_LOOKUP_DENIED' USING ERRCODE='42501'; END IF;
  SELECT i.* INTO inv FROM hft.supplier_invoice i JOIN hft.supplier a USING(legal_entity_id,supplier_id)
   WHERE i.legal_entity_id=e AND i.supplier_id=p->>'supplierId' AND i.invoice_key=p->>'invoiceNumber' AND i.status='VERIFIED' AND a.active;
  IF NOT FOUND THEN RAISE EXCEPTION 'HF105_VERIFIED_INVOICE_REQUIRED'; END IF;
  IF (SELECT count(*) FROM hft.supplier_invoice_line WHERE invoice_id=inv.id)>50 THEN RAISE EXCEPTION 'HF105_INVOICE_TOO_MANY_LINES'; END IF;
  SELECT COALESCE(jsonb_agg(jsonb_build_object('invoiceLineId',l.id,'lineNo',l.line_no,'itemCode',l.item_code,'uom',i.uom,'controlType',i.control_type,
    'authorizedMicro',l.authorized_micro::text,'receivedMicro',l.received_micro::text,'active',i.active,
    'versions',COALESCE((SELECT jsonb_agg(v.version_code ORDER BY v.version_code) FROM hft.item_version_catalog v WHERE v.legal_entity_id=e AND v.item_code=l.item_code AND v.state='ACTIVE'),'[]'::jsonb)) ORDER BY l.line_no),'[]'::jsonb)
   INTO rows_value FROM hft.supplier_invoice_line l JOIN hft.item i USING(legal_entity_id,item_code)
   WHERE l.invoice_id=inv.id AND l.legal_entity_id=e;
  RETURN jsonb_build_object('state','VERIFIED_INVOICE_READ','invoiceId',inv.id,'supplierId',inv.supplier_id,'invoiceNumber',inv.invoice_key,'invoiceDate',inv.invoice_date,
    'lines',rows_value,'stockChanged',false,'postingAuthorized',false);
 ELSIF action='CREATE_GRN' THEN
  IF p IS DISTINCT FROM jsonb_build_object('action',action,'requestId',p->>'requestId','invoiceId',p->>'invoiceId','physicalReceiptId',p->>'physicalReceiptId','reason',p->>'reason','evidenceSha256',p->>'evidenceSha256','lines',p->'lines')
   OR p->>'physicalReceiptId' IS NULL OR length(btrim(p->>'physicalReceiptId')) NOT BETWEEN 2 AND 128 OR p->>'physicalReceiptId'<>btrim(p->>'physicalReceiptId')
   OR p->>'reason' IS NULL OR length(btrim(p->>'reason')) NOT BETWEEN 8 AND 500
   OR jsonb_typeof(p->'lines') IS DISTINCT FROM 'array' THEN RAISE EXCEPTION 'HF105_DRAFT_INPUT_DENIED'; END IF;
  IF jsonb_array_length(p->'lines') NOT BETWEEN 1 AND 50 THEN RAISE EXCEPTION 'HF105_LINE_COUNT_DENIED'; END IF;
  SELECT i.* INTO inv FROM hft.supplier_invoice i JOIN hft.supplier a USING(legal_entity_id,supplier_id)
   WHERE i.id::text=p->>'invoiceId' AND i.legal_entity_id=e AND i.status='VERIFIED' AND a.active;
  IF NOT FOUND THEN RAISE EXCEPTION 'HF105_VERIFIED_INVOICE_REQUIRED'; END IF;
  -- Physical receipt identity is operator-supplied evidence; unique canonical
  -- delivery indexes prevent a new request ID from duplicating the GRN.
  INSERT INTO hft.grn(legal_entity_id,supplier_id,invoice_key,invoice_date,warehouse_id,status,prepared_by,invoice_id,physical_receipt_id)
   VALUES(e,inv.supplier_id,inv.invoice_key,inv.invoice_date,w,'DRAFT',subject,inv.id,p->>'physicalReceiptId') RETURNING id INTO grn_uuid;
  INSERT INTO hft_grn_workflow.draft_evidence(grn_id,legal_entity_id,site_id,warehouse_id,actor_subject,actor_employee_id,actor_person_id,evidence_sha256,reason)
   VALUES(grn_uuid,e,s,w,subject,employee,person,p->>'evidenceSha256',btrim(p->>'reason'));
  FOR row_value IN SELECT value FROM jsonb_array_elements(p->'lines') LOOP
   IF row_value IS DISTINCT FROM jsonb_build_object('invoiceLineId',row_value->>'invoiceLineId','productVersion',row_value->>'productVersion','quantity',row_value->>'quantity')
    THEN RAISE EXCEPTION 'HF105_LINE_INPUT_DENIED'; END IF;
   SELECT * INTO il FROM hft.supplier_invoice_line l WHERE l.id::text=row_value->>'invoiceLineId' AND l.invoice_id=inv.id AND l.legal_entity_id=e;
   IF NOT FOUND OR il.id=ANY(seen) THEN RAISE EXCEPTION 'HF105_INVOICE_LINE_DENIED'; END IF;
   seen:=array_append(seen,il.id);ver:=row_value->>'productVersion';
   SELECT i.control_type INTO item_control FROM hft.item i JOIN hft.item_version_catalog v USING(legal_entity_id,item_code)
    WHERE i.legal_entity_id=e AND i.item_code=il.item_code AND i.active AND v.version_code=ver AND v.state='ACTIVE';
   IF NOT FOUND THEN RAISE EXCEPTION 'HF105_ACTIVE_VERSION_REQUIRED'; END IF;
   amount:=hft_grn_workflow.quantity_micro_v1(row_value->>'quantity');
   IF amount<=0 OR (item_control='SERIAL' AND amount%1000000<>0) THEN RAISE EXCEPTION 'HF105_QUANTITY_DENIED'; END IF;
   SELECT COALESCE(sum(l.ordered_micro),0) INTO used FROM hft.grn_line l JOIN hft.grn old ON old.id=l.grn_id
    WHERE l.invoice_line_id=il.id AND old.status<>'CANCELLED';
   IF amount+greatest(used,il.received_micro)>il.authorized_micro THEN RAISE EXCEPTION 'HF105_INVOICE_CEILING_DENIED'; END IF;
   line_number:=line_number+1;
   INSERT INTO hft.grn_line(grn_id,line_no,legal_entity_id,item_code,ordered_micro,invoice_line_id,invoice_id)
    VALUES(grn_uuid,line_number,e,il.item_code,amount,il.id,inv.id);
   INSERT INTO hft_grn_workflow.line_version VALUES(grn_uuid,line_number,e,il.item_code,ver);
  END LOOP;
 ELSIF action='RECORD_QC' THEN
  IF p IS DISTINCT FROM jsonb_build_object('action',action,'requestId',p->>'requestId','grnId',p->>'grnId','lineNo',p->'lineNo','observedQuantity',p->>'observedQuantity','result',p->>'result','evidenceReference',p->>'evidenceReference','evidenceSha256',p->>'evidenceSha256')
   OR jsonb_typeof(p->'lineNo') IS DISTINCT FROM 'number' OR p->>'lineNo'!~'^[1-9][0-9]{0,1}$'
   OR p->>'result' IS NULL OR p->>'result' NOT IN('PASS','FAIL') THEN RAISE EXCEPTION 'HF105_QC_INPUT_DENIED'; END IF;
  SELECT x.* INTO evidence FROM hft_grn_workflow.draft_evidence x WHERE x.grn_id::text=p->>'grnId' AND (x.legal_entity_id,x.site_id,x.warehouse_id)=(e,s,w);
  IF NOT FOUND THEN RAISE EXCEPTION 'HF105_GRN_UNAVAILABLE'; END IF;
  IF evidence.actor_person_id=person OR evidence.actor_employee_id=employee OR evidence.actor_subject=subject
   THEN RAISE EXCEPTION 'HF105_SELF_INSPECTION_DENIED' USING ERRCODE='42501'; END IF;
  grn_uuid:=evidence.grn_id;line_number:=(p->>'lineNo')::int;
  SELECT * INTO g FROM hft.grn WHERE id=grn_uuid AND legal_entity_id=e AND warehouse_id=w AND status='DRAFT';
  IF NOT FOUND THEN RAISE EXCEPTION 'HF105_DRAFT_REQUIRED'; END IF;
  SELECT l.* INTO gl FROM hft.grn_line l JOIN hft_grn_workflow.line_version v USING(grn_id,line_no)
   JOIN hft.item i ON (i.legal_entity_id,i.item_code)=(v.legal_entity_id,v.item_code)
   JOIN hft.item_version_catalog iv ON (iv.legal_entity_id,iv.item_code,iv.version_code)=(v.legal_entity_id,v.item_code,v.version_code)
   WHERE l.grn_id=grn_uuid AND l.line_no=line_number AND l.legal_entity_id=e AND l.item_code=v.item_code AND i.active AND iv.state='ACTIVE';
  IF NOT FOUND THEN RAISE EXCEPTION 'HF105_ACTIVE_DRAFT_LINE_REQUIRED'; END IF;
  amount:=hft_grn_workflow.quantity_micro_v1(p->>'observedQuantity');
  IF p->>'result'='PASS' AND amount<>gl.ordered_micro THEN RAISE EXCEPTION 'HF105_QC_QUANTITY_MISMATCH'; END IF;
  INSERT INTO hft_grn_workflow.qc_observation(grn_id,line_no,observed_micro,result,evidence_reference,evidence_sha256,actor_subject,actor_employee_id,actor_person_id)
   VALUES(grn_uuid,line_number,amount,p->>'result',p->>'evidenceReference',p->>'evidenceSha256',subject,employee,person) RETURNING * INTO obs;
 ELSIF action='READ_GRN' THEN
  SELECT x.* INTO evidence FROM hft_grn_workflow.draft_evidence x WHERE x.grn_id::text=p->>'grnId' AND (x.legal_entity_id,x.site_id,x.warehouse_id)=(e,s,w);
  IF NOT FOUND THEN RAISE EXCEPTION 'HF105_GRN_UNAVAILABLE'; END IF;
  SELECT * INTO g FROM hft.grn WHERE id=evidence.grn_id AND legal_entity_id=e AND warehouse_id=w;
  IF NOT FOUND THEN RAISE EXCEPTION 'HF105_GRN_UNAVAILABLE'; END IF;
  SELECT COALESCE(jsonb_agg(jsonb_build_object('lineNo',l.line_no,'itemCode',l.item_code,'productVersion',v.version_code,
    'orderedMicro',l.ordered_micro::text,'acceptedMicro',l.accepted_micro::text,'invoiceLineId',l.invoice_line_id,'uom',i.uom,
    'qc',CASE WHEN q.observation_id IS NULL THEN NULL ELSE jsonb_build_object('observationId',q.observation_id,'result',q.result,
      'observedMicro',q.observed_micro::text,'evidenceReference',q.evidence_reference,'evidenceSha256',q.evidence_sha256) END) ORDER BY l.line_no),'[]'::jsonb)
    INTO rows_value FROM hft.grn_line l JOIN hft_grn_workflow.line_version v USING(grn_id,line_no)
    JOIN hft.item i ON (i.legal_entity_id,i.item_code)=(l.legal_entity_id,l.item_code)
    LEFT JOIN hft_grn_workflow.qc_observation q USING(grn_id,line_no) WHERE l.grn_id=g.id AND l.legal_entity_id=e AND l.item_code=v.item_code;
  IF jsonb_array_length(rows_value)<>(SELECT count(*) FROM hft.grn_line WHERE grn_id=g.id) THEN RAISE EXCEPTION 'HF105_READBACK_INCOMPLETE'; END IF;
  RETURN jsonb_build_object('state','GRN_READ','grnId',g.id,'invoiceId',g.invoice_id,'supplierId',g.supplier_id,'invoiceNumber',g.invoice_key,'physicalReceiptId',g.physical_receipt_id,'documentStatus',g.status,
   'lines',rows_value,'stockChanged',false,'postingAuthorized',false,'durable',true);
 ELSIF action='READ_REQUEST' THEN
  SELECT * INTO req FROM hft_grn_workflow.request_event x WHERE x.request_id::text=p->>'requestId' AND (x.legal_entity_id,x.site_id,x.warehouse_id,x.actor_subject,x.actor_employee_id,x.actor_person_id)=(e,s,w,subject,employee,person);
  IF NOT FOUND OR (req.action='CREATE_GRN' AND NOT can_prepare) OR (req.action='RECORD_QC' AND NOT can_qc) THEN RAISE EXCEPTION 'HF105_REQUEST_UNAVAILABLE'; END IF;
  RETURN jsonb_build_object('state','REQUEST_RECORDED','requestId',req.request_id,'grnId',req.grn_id,'observationId',req.observation_id,'action',req.action,'stockChanged',false,'postingAuthorized',false,'durable',true);
 ELSE RAISE EXCEPTION 'HF105_ACTION_DENIED';
 END IF;
 -- Run the unchanged canonical deferred GRN consistency checks inside the
 -- restricted definer, not after returning to the EXECUTE-only gateway.
 -- Never bypass, disable or defer a consistency failure.
 IF action='CREATE_GRN' THEN
  SET CONSTRAINTS hft.grn_line_requires_posted_receipts_v2,hft.grn_header_requires_posted_receipts_v2 IMMEDIATE;
 END IF;
 INSERT INTO hft_grn_workflow.request_event(request_id,legal_entity_id,site_id,warehouse_id,actor_subject,actor_employee_id,actor_person_id,action,payload_sha256,grn_id,observation_id)
  VALUES(request_uuid,e,s,w,subject,employee,person,action,digest,grn_uuid,obs.observation_id);
 RETURN jsonb_build_object('state','REQUEST_RECORDED','requestId',request_uuid,'grnId',grn_uuid,'observationId',obs.observation_id,'action',action,'stockChanged',false,'postingAuthorized',false,'durable',true);
END $fn$;
REVOKE ALL ON ALL TABLES IN SCHEMA hft_grn_workflow FROM PUBLIC;
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA hft_grn_workflow FROM PUBLIC;
-- Separate exact forward admission and NOLOGIN grants required.
COMMIT;
