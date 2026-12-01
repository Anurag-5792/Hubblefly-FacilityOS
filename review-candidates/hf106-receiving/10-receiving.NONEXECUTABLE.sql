-- HF106: forward-only receiving evidence and invoice admission.
-- Do not install on retained targets without exact forward authority.
-- Existing P3 is the sole supplier master admission path. Existing GRN,
-- invoice, line and stock tables remain authoritative.
BEGIN;
DO $STOP_HF106$ BEGIN RAISE EXCEPTION 'HF106_RECEIVING_INSTALLATION_NOT_ADMITTED'; END $STOP_HF106$;
CREATE TABLE hft_grn_workflow.invoice_submission(
 invoice_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 legal_entity_id text NOT NULL,site_id text NOT NULL,warehouse_id text NOT NULL,
 supplier_id text NOT NULL,invoice_key text NOT NULL,invoice_date date NOT NULL,
 supplier_version bigint NOT NULL CHECK(supplier_version>0),
 proposed_lines jsonb NOT NULL CHECK(jsonb_typeof(proposed_lines)='array'),
 UNIQUE(legal_entity_id,supplier_id,invoice_key),
 maker_subject text NOT NULL,maker_employee text NOT NULL,maker_person text NOT NULL,
 evidence_sha256 text NOT NULL CHECK(evidence_sha256~'^[0-9a-f]{64}$' AND evidence_sha256<>repeat('0',64)),
 reason text NOT NULL,recorded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 FOREIGN KEY(legal_entity_id,site_id,warehouse_id) REFERENCES hft_app_roles.scope_lock
);
CREATE TABLE hft_grn_workflow.invoice_line_version(
 invoice_line_id uuid PRIMARY KEY REFERENCES hft.supplier_invoice_line(id),
 invoice_id uuid NOT NULL REFERENCES hft_grn_workflow.invoice_submission(invoice_id),
 legal_entity_id text NOT NULL,item_code text NOT NULL,version_code text NOT NULL,
 uom text NOT NULL,item_version bigint NOT NULL CHECK(item_version>0),
 authorized_micro bigint NOT NULL CHECK(authorized_micro>0),
 FOREIGN KEY(legal_entity_id,item_code,version_code) REFERENCES hft.item_version_catalog(legal_entity_id,item_code,version_code)
);
CREATE TABLE hft_grn_workflow.invoice_decision(
 invoice_id uuid PRIMARY KEY REFERENCES hft_grn_workflow.invoice_submission(invoice_id) REFERENCES hft.supplier_invoice(id),
 actor_subject text NOT NULL,actor_employee text NOT NULL,actor_person text NOT NULL,
 evidence_sha256 text NOT NULL CHECK(evidence_sha256~'^[0-9a-f]{64}$' AND evidence_sha256<>repeat('0',64)),
 reason text NOT NULL,recorded_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
CREATE TABLE hft_grn_workflow.inspection_fragment(
 fragment_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 grn_id uuid NOT NULL,line_no integer NOT NULL,fragment_key text NOT NULL,
 quantity_micro bigint NOT NULL CHECK(quantity_micro>0),batch_no text NOT NULL,serial_no text NOT NULL,
 UNIQUE(grn_id,fragment_key), UNIQUE(fragment_id,grn_id,line_no),
 FOREIGN KEY(grn_id,line_no) REFERENCES hft_grn_workflow.line_version(grn_id,line_no),
 CHECK(batch_no='' OR serial_no='')
);
CREATE TABLE hft_grn_workflow.inspection_revision(
 inspection_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 fragment_id uuid NOT NULL REFERENCES hft_grn_workflow.inspection_fragment(fragment_id),
 revision integer NOT NULL CHECK(revision BETWEEN 1 AND 100),prior_id uuid,
 result text NOT NULL CHECK(result IN('PASS','FAIL')),
 evidence_reference text NOT NULL,evidence_sha256 text NOT NULL CHECK(evidence_sha256~'^[0-9a-f]{64}$' AND evidence_sha256<>repeat('0',64)),
 reason text NOT NULL,actor_subject text NOT NULL,actor_employee text NOT NULL,actor_person text NOT NULL,
 recorded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 UNIQUE(fragment_id,revision),UNIQUE(fragment_id,inspection_id),UNIQUE(prior_id),
 UNIQUE(evidence_reference),
 FOREIGN KEY(fragment_id,prior_id) REFERENCES hft_grn_workflow.inspection_revision(fragment_id,inspection_id),
 CHECK((revision=1)=(prior_id IS NULL))
);
CREATE TABLE hft_grn_workflow.reinspection_authority(
 inspection_id uuid PRIMARY KEY REFERENCES hft_grn_workflow.inspection_revision(inspection_id),
 actor_subject text NOT NULL,actor_employee text NOT NULL,actor_person text NOT NULL,
 evidence_sha256 text NOT NULL CHECK(evidence_sha256~'^[0-9a-f]{64}$' AND evidence_sha256<>repeat('0',64)),
 reason text NOT NULL,recorded_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
CREATE TABLE hft_grn_workflow.fragment_check(
 fragment_id uuid PRIMARY KEY REFERENCES hft_grn_workflow.inspection_fragment(fragment_id),
 inspection_id uuid NOT NULL,actor_subject text NOT NULL,actor_employee text NOT NULL,actor_person text NOT NULL,
 evidence_sha256 text NOT NULL CHECK(evidence_sha256~'^[0-9a-f]{64}$' AND evidence_sha256<>repeat('0',64)),
 reason text NOT NULL,recorded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 FOREIGN KEY(fragment_id,inspection_id) REFERENCES hft_grn_workflow.inspection_revision(fragment_id,inspection_id)
);
CREATE TABLE hft_grn_workflow.fragment_release(
 fragment_id uuid PRIMARY KEY REFERENCES hft_grn_workflow.fragment_check(fragment_id),
 inspection_id uuid NOT NULL,actor_subject text NOT NULL,actor_employee text NOT NULL,actor_person text NOT NULL,
 evidence_sha256 text NOT NULL CHECK(evidence_sha256~'^[0-9a-f]{64}$' AND evidence_sha256<>repeat('0',64)),
 reason text NOT NULL,recorded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 FOREIGN KEY(fragment_id,inspection_id) REFERENCES hft_grn_workflow.inspection_revision(fragment_id,inspection_id)
);
-- Request history contains immutable source/evidence identifiers, not a stock
-- ledger. Replay can read only the original actor/scope/bytes.
CREATE TABLE hft_grn_workflow.receiving_event(
 request_id uuid PRIMARY KEY,legal_entity_id text NOT NULL,site_id text NOT NULL,warehouse_id text NOT NULL,
 actor_subject text NOT NULL,actor_employee text NOT NULL,actor_person text NOT NULL,
 action text NOT NULL,payload_sha256 text NOT NULL CHECK(payload_sha256~'^[0-9a-f]{64}$'),
 result jsonb NOT NULL,recorded_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
DO $immutable$ DECLARE t text; BEGIN
 FOREACH t IN ARRAY ARRAY['invoice_submission','invoice_line_version','invoice_decision','inspection_fragment','inspection_revision','reinspection_authority','fragment_check','fragment_release','receiving_event'] LOOP
  EXECUTE format('CREATE TRIGGER immutable_evidence BEFORE UPDATE OR DELETE OR TRUNCATE ON hft_grn_workflow.%I FOR EACH STATEMENT EXECUTE FUNCTION hft_grn_workflow.deny_change_v1()',t);
  EXECUTE format('ALTER TABLE hft_grn_workflow.%I ENABLE ALWAYS TRIGGER immutable_evidence',t);
 END LOOP;
END $immutable$;
-- Preserve HF105 full-line observations without silently converting them.
-- A line chooses legacy full-line OR fragment inspection, never both.
CREATE FUNCTION hft_grn_workflow.legacy_qc_fence_v1() RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $fn$
BEGIN
 PERFORM pg_advisory_xact_lock(1212568624,105);
 IF EXISTS(SELECT 1 FROM hft_grn_workflow.inspection_fragment f WHERE f.grn_id=NEW.grn_id AND f.line_no=NEW.line_no)
 THEN RAISE EXCEPTION 'HF106_FRAGMENT_INSPECTION_EXISTS'; END IF;
 RETURN NEW;
END $fn$;
CREATE TRIGGER legacy_qc_fence BEFORE INSERT ON hft_grn_workflow.qc_observation FOR EACH ROW EXECUTE FUNCTION hft_grn_workflow.legacy_qc_fence_v1();
ALTER TABLE hft_grn_workflow.qc_observation ENABLE ALWAYS TRIGGER legacy_qc_fence;
CREATE FUNCTION hft_grn_workflow.receiving_v2(e text,employee text,subject text,person text,login_version bigint,employee_version bigint,s text,w text,p jsonb)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER VOLATILE SET search_path=pg_catalog,pg_temp AS $fn$
DECLARE ctx jsonb; buyer boolean; qc boolean; checker boolean; owner boolean; reader boolean; act text;
 rid uuid; digest text; ev hft_grn_workflow.receiving_event%ROWTYPE;
 inv hft.supplier_invoice%ROWTYPE; iv hft_grn_workflow.invoice_submission%ROWTYPE;
 supplier hft.supplier%ROWTYPE; it hft.item%ROWTYPE; il hft.supplier_invoice_line%ROWTYPE;
 g hft.grn%ROWTYPE; gl hft.grn_line%ROWTYPE; de hft_grn_workflow.draft_evidence%ROWTYPE; lv hft_grn_workflow.line_version%ROWTYPE;
 frag hft_grn_workflow.inspection_fragment%ROWTYPE; inspection hft_grn_workflow.inspection_revision%ROWTYPE;
 chk hft_grn_workflow.fragment_check%ROWTYPE; permit hft_grn_workflow.reinspection_authority%ROWTYPE;
 result jsonb; rows_value jsonb; v jsonb; n int:=0; qty bigint; used numeric; previous uuid;
 evidence text; why text; ver text; batch text; serial text; grn_uuid uuid; line_number int; proposed jsonb:='[]'::jsonb;
BEGIN
 IF NOT EXISTS(SELECT 1 FROM pg_locks WHERE locktype='advisory' AND database=(SELECT oid FROM pg_database WHERE datname=current_database())
  AND pid=pg_backend_pid() AND classid=1212568624::oid AND objid=77::oid AND objsubid=2 AND granted AND mode IN('ShareLock','ExclusiveLock'))
 THEN RAISE EXCEPTION 'HF106_SESSION_FENCE_REQUIRED'; END IF;
 ctx:=hft_employee_login.employee_login_context_v1(e,employee,subject,person,login_version,employee_version);
 IF ctx->>'siteId' IS DISTINCT FROM s OR NOT EXISTS(SELECT 1 FROM hft.warehouse WHERE legal_entity_id=e AND site_id=s AND warehouse_id=w AND active)
 OR NOT EXISTS(SELECT 1 FROM hft_app_roles.scope_lock WHERE legal_entity_id=e AND site_id=s AND warehouse_id=w)
 THEN RAISE EXCEPTION 'HF106_SCOPE_DENIED' USING ERRCODE='42501'; END IF;
 SELECT COALESCE(bool_or(period->'roles' ? 'PROCUREMENT'),false),COALESCE(bool_or(period->'roles' ? 'QC_INSPECTOR'),false),
 COALESCE(bool_or(period->'roles' ? 'STORES_CHECKER'),false),COALESCE(bool_or(period->'roles' ? 'OWNER_ADMIN'),false),
 COALESCE(bool_or(period->'roles' ?| ARRAY['OWNER_ADMIN','PROCUREMENT','STORES_IN_CHARGE','STORES_OPERATOR','STORES_CHECKER','QC_INSPECTOR','INVENTORY_AUDITOR','VIEWER']),false)
 INTO buyer,qc,checker,owner,reader
 FROM jsonb_array_elements(ctx->'assignments') a CROSS JOIN LATERAL jsonb_array_elements(a->'periods') period
 WHERE (a->'scope'->>'legalEntityId',a->'scope'->>'siteId',a->'scope'->>'warehouseId')=(e,s,w)
 AND (period->>'from')::timestamptz<=clock_timestamp() AND (period->>'to' IS NULL OR (period->>'to')::timestamptz>clock_timestamp());
 IF NOT reader OR jsonb_typeof(p) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'HF106_ACCESS_DENIED' USING ERRCODE='42501'; END IF;
 act:=p->>'action';
 IF act IN('LOOKUP_INVOICE','READ_GRN','READ_REQUEST','RECORD_QC','CREATE_GRN') THEN
  -- New invoice evidence binds item version and literal UOM, not merely an
  -- item code. Legacy verified invoices retain the original HF105 contract.
  IF act='CREATE_GRN' AND EXISTS(SELECT 1 FROM hft_grn_workflow.invoice_submission x WHERE x.invoice_id::text=p->>'invoiceId') THEN
   IF NOT EXISTS(SELECT 1 FROM hft_grn_workflow.invoice_submission x JOIN hft_grn_workflow.invoice_decision d USING(invoice_id)
    WHERE x.invoice_id::text=p->>'invoiceId' AND (x.legal_entity_id,x.site_id,x.warehouse_id)=(e,s,w))
   THEN RAISE EXCEPTION 'HF106_VERIFIED_INVOICE_SCOPE_REQUIRED'; END IF;
   IF jsonb_typeof(p->'lines') IS DISTINCT FROM 'array' OR EXISTS(
    SELECT 1 FROM jsonb_array_elements(p->'lines') l WHERE NOT EXISTS(
     SELECT 1 FROM hft_grn_workflow.invoice_line_version b JOIN hft.item i USING(legal_entity_id,item_code)
     WHERE b.invoice_id::text=p->>'invoiceId' AND b.invoice_line_id::text=l->>'invoiceLineId'
       AND b.version_code=l->>'productVersion' AND i.uom=b.uom AND i.version=b.item_version AND i.active
       AND EXISTS(SELECT 1 FROM hft.supplier_invoice_line q WHERE q.id=b.invoice_line_id AND q.invoice_id=b.invoice_id AND q.legal_entity_id=b.legal_entity_id AND q.item_code=b.item_code AND q.authorized_micro=b.authorized_micro)))
   THEN RAISE EXCEPTION 'HF106_INVOICE_VERSION_OR_UOM_DRIFT'; END IF;
  END IF;
  IF act='LOOKUP_INVOICE' AND EXISTS(SELECT 1 FROM hft.supplier_invoice i JOIN hft_grn_workflow.invoice_submission x ON x.invoice_id=i.id
   WHERE i.legal_entity_id=e AND i.supplier_id=p->>'supplierId' AND i.invoice_key=p->>'invoiceNumber' AND (x.site_id,x.warehouse_id)<>(s,w))
   THEN RAISE EXCEPTION 'HF106_VERIFIED_INVOICE_SCOPE_REQUIRED'; END IF;
  IF act IN('CREATE_GRN','RECORD_QC') AND EXISTS(SELECT 1 FROM hft_grn_workflow.receiving_event x WHERE x.request_id::text=p->>'requestId')
  THEN RAISE EXCEPTION 'HF106_REQUEST_CONFLICT'; END IF;
  RETURN hft_grn_workflow.dispatch_v1(e,employee,subject,person,login_version,employee_version,s,w,p);
 END IF;
 IF act='LOOKUP_SUPPLIER' THEN
  IF NOT (buyer OR owner) OR p IS DISTINCT FROM jsonb_build_object('action',act,'supplierId',p->>'supplierId')
  THEN RAISE EXCEPTION 'HF106_SUPPLIER_READ_DENIED' USING ERRCODE='42501'; END IF;
  SELECT * INTO supplier FROM hft.supplier WHERE legal_entity_id=e AND supplier_id=p->>'supplierId' AND active;
  IF NOT FOUND THEN RAISE EXCEPTION 'HF106_P3_ACTIVE_SUPPLIER_REQUIRED'; END IF;
  RETURN jsonb_build_object('state','ACTIVE_SUPPLIER_READ','supplierId',supplier.supplier_id,'legalName',supplier.legal_name,'version',supplier.version::text,'stockChanged',false,'postingAuthorized',false);
 ELSIF act='READ_INVOICE_ADMISSION' THEN
  IF NOT(buyer OR owner) THEN RAISE EXCEPTION 'HF106_INVOICE_READ_DENIED' USING ERRCODE='42501'; END IF;
  SELECT x.* INTO iv FROM hft_grn_workflow.invoice_submission x WHERE x.invoice_id::text=p->>'invoiceId' AND (x.legal_entity_id,x.site_id,x.warehouse_id)=(e,s,w);
  IF NOT FOUND THEN RAISE EXCEPTION 'HF106_INVOICE_UNAVAILABLE'; END IF;
  SELECT * INTO inv FROM hft.supplier_invoice WHERE id=iv.invoice_id;
  IF NOT FOUND THEN
   RETURN jsonb_build_object('state','INVOICE_ADMISSION_READ','invoiceId',iv.invoice_id,'supplierId',iv.supplier_id,'invoiceNumber',iv.invoice_key,'invoiceDate',iv.invoice_date,'invoiceStatus','HOLD','lines',iv.proposed_lines,
    'evidenceSha256',iv.evidence_sha256,'verified',false,'durable',true,'stockChanged',false,'postingAuthorized',false);
  END IF;
  IF (inv.legal_entity_id,inv.supplier_id,inv.invoice_key,inv.invoice_date) IS DISTINCT FROM (iv.legal_entity_id,iv.supplier_id,iv.invoice_key,iv.invoice_date)
  OR NOT EXISTS(SELECT 1 FROM hft_grn_workflow.invoice_decision d WHERE d.invoice_id=inv.id) THEN RAISE EXCEPTION 'HF106_INVOICE_OR_SUPPLIER_DRIFT'; END IF;
  SELECT jsonb_agg(jsonb_build_object('invoiceLineId',l.id,'lineNo',l.line_no,'itemCode',l.item_code,'productVersion',b.version_code,'uom',b.uom,'quantityMicro',l.authorized_micro::text,'receivedMicro',l.received_micro::text) ORDER BY l.line_no)
  INTO rows_value FROM hft.supplier_invoice_line l JOIN hft_grn_workflow.invoice_line_version b ON b.invoice_line_id=l.id WHERE l.invoice_id=inv.id;
  IF rows_value IS NULL OR jsonb_array_length(rows_value)<>(SELECT count(*) FROM hft.supplier_invoice_line WHERE invoice_id=inv.id) THEN RAISE EXCEPTION 'HF106_INVOICE_READBACK_INCOMPLETE'; END IF;
  RETURN jsonb_build_object('state','INVOICE_ADMISSION_READ','invoiceId',inv.id,'supplierId',inv.supplier_id,'invoiceNumber',inv.invoice_key,'invoiceDate',inv.invoice_date,'invoiceStatus',inv.status,'lines',rows_value,
   'evidenceSha256',iv.evidence_sha256,'verified',EXISTS(SELECT 1 FROM hft_grn_workflow.invoice_decision d WHERE d.invoice_id=inv.id),'durable',true,'stockChanged',false,'postingAuthorized',false);
 ELSIF act='READ_FRAGMENTS' THEN
  SELECT * INTO de FROM hft_grn_workflow.draft_evidence x WHERE x.grn_id::text=p->>'grnId' AND (x.legal_entity_id,x.site_id,x.warehouse_id)=(e,s,w);
  IF NOT FOUND THEN RAISE EXCEPTION 'HF106_GRN_UNAVAILABLE'; END IF;
  IF (SELECT count(*) FROM hft_grn_workflow.inspection_fragment x WHERE x.grn_id=de.grn_id)>500 THEN RAISE EXCEPTION 'HF106_FRAGMENT_LIMIT'; END IF;
  SELECT COALESCE(jsonb_agg(jsonb_build_object('fragmentId',f.fragment_id,'lineNo',f.line_no,'fragmentKey',f.fragment_key,'quantityMicro',f.quantity_micro::text,'batchNo',f.batch_no,'serialNo',f.serial_no,
   'inspectionId',x.inspection_id,'revision',x.revision,'result',x.result,'evidenceReference',x.evidence_reference,
   'reinspectionAuthorized',EXISTS(SELECT 1 FROM hft_grn_workflow.reinspection_authority a WHERE a.inspection_id=x.inspection_id),
   'checked',EXISTS(SELECT 1 FROM hft_grn_workflow.fragment_check k WHERE k.fragment_id=f.fragment_id AND k.inspection_id=x.inspection_id),
   'released',EXISTS(SELECT 1 FROM hft_grn_workflow.fragment_release k WHERE k.fragment_id=f.fragment_id AND k.inspection_id=x.inspection_id)) ORDER BY f.line_no,f.fragment_key),'[]'::jsonb)
  INTO rows_value FROM hft_grn_workflow.inspection_fragment f CROSS JOIN LATERAL
   (SELECT * FROM hft_grn_workflow.inspection_revision j WHERE j.fragment_id=f.fragment_id ORDER BY revision DESC LIMIT 1) x WHERE f.grn_id=de.grn_id;
  RETURN jsonb_build_object('state','FRAGMENTS_READ','grnId',de.grn_id,'fragments',rows_value,'durable',true,'stockChanged',false,'postingAuthorized',false);
 ELSIF act='READ_RECEIVING_REQUEST' THEN
  SELECT * INTO ev FROM hft_grn_workflow.receiving_event x WHERE x.request_id::text=p->>'requestId' AND (x.legal_entity_id,x.site_id,x.warehouse_id,x.actor_subject,x.actor_employee,x.actor_person)=(e,s,w,subject,employee,person);
  IF NOT FOUND OR NOT(CASE ev.action WHEN 'SUBMIT_INVOICE' THEN buyer WHEN 'VERIFY_INVOICE' THEN owner WHEN 'INSPECT_FRAGMENT' THEN qc WHEN 'REINSPECT_FRAGMENT' THEN qc WHEN 'AUTHORIZE_REINSPECTION' THEN owner WHEN 'CHECK_FRAGMENT' THEN checker WHEN 'RELEASE_FRAGMENT' THEN owner ELSE false END)
  THEN RAISE EXCEPTION 'HF106_REQUEST_UNAVAILABLE'; END IF;
  RETURN ev.result;
 END IF;
 IF NOT(CASE act WHEN 'SUBMIT_INVOICE' THEN buyer WHEN 'VERIFY_INVOICE' THEN owner WHEN 'INSPECT_FRAGMENT' THEN qc WHEN 'REINSPECT_FRAGMENT' THEN qc WHEN 'AUTHORIZE_REINSPECTION' THEN owner WHEN 'CHECK_FRAGMENT' THEN checker WHEN 'RELEASE_FRAGMENT' THEN owner ELSE false END)
 THEN RAISE EXCEPTION 'HF106_ACTION_ROLE_DENIED' USING ERRCODE='42501'; END IF;
 IF current_setting('transaction_isolation')<>'serializable' OR NOT EXISTS(SELECT 1 FROM pg_locks WHERE locktype='advisory' AND database=(SELECT oid FROM pg_database WHERE datname=current_database())
  AND pid=pg_backend_pid() AND classid=1212568624::oid AND objid=77::oid AND objsubid=2 AND granted AND mode='ExclusiveLock')
 THEN RAISE EXCEPTION 'HF106_WRITE_FENCE_REQUIRED'; END IF;
 PERFORM pg_advisory_xact_lock(1212568624,105);
 -- Also coordinate with the existing warehouse posting fence. No writer call.
 PERFORM pg_advisory_xact_lock(hashtextextended('HFT:GATE:'||e||':'||s||':'||w,0));
 evidence:=p->>'evidenceSha256';why:=p->>'reason';
 IF p->>'requestId' IS NULL OR p->>'requestId'!~'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'
 OR evidence IS NULL OR evidence!~'^[0-9a-f]{64}$' OR evidence=repeat('0',64)
 OR why IS NULL OR why<>btrim(why) OR length(why) NOT BETWEEN 8 AND 500 OR why~'[[:cntrl:]]'
 THEN RAISE EXCEPTION 'HF106_EVIDENCE_REQUIRED'; END IF;
 rid:=(p->>'requestId')::uuid;digest:=encode(sha256(convert_to(p::text,'UTF8')),'hex');
 IF EXISTS(SELECT 1 FROM hft_grn_workflow.request_event WHERE request_id=rid) THEN RAISE EXCEPTION 'HF106_REQUEST_CONFLICT'; END IF;
 SELECT * INTO ev FROM hft_grn_workflow.receiving_event WHERE request_id=rid;
 IF FOUND THEN
  IF (ev.legal_entity_id,ev.site_id,ev.warehouse_id,ev.actor_subject,ev.actor_employee,ev.actor_person,ev.action,ev.payload_sha256) IS DISTINCT FROM (e,s,w,subject,employee,person,act,digest)
  THEN RAISE EXCEPTION 'HF106_REQUEST_CONFLICT'; END IF;
  RETURN ev.result;
 END IF;
 IF act='SUBMIT_INVOICE' THEN
  IF p IS DISTINCT FROM jsonb_build_object('action',act,'requestId',p->>'requestId','supplierId',p->>'supplierId','invoiceNumber',p->>'invoiceNumber','invoiceDate',p->>'invoiceDate','reason',why,'evidenceSha256',evidence,'lines',p->'lines')
   OR p->>'invoiceNumber' IS NULL OR p->>'invoiceNumber'!~'^[A-Z0-9][A-Z0-9 /._-]{0,95}$' OR p->>'invoiceNumber'<>btrim(p->>'invoiceNumber')
   OR p->>'invoiceDate' IS NULL OR p->>'invoiceDate'!~'^[0-9]{4}-[0-9]{2}-[0-9]{2}$' OR (p->>'invoiceDate')::date>current_date
   OR jsonb_typeof(p->'lines') IS DISTINCT FROM 'array' THEN RAISE EXCEPTION 'HF106_INVOICE_INPUT_DENIED'; END IF;
  IF jsonb_array_length(p->'lines') NOT BETWEEN 1 AND 50 THEN RAISE EXCEPTION 'HF106_INVOICE_LINE_COUNT'; END IF;
  SELECT * INTO supplier FROM hft.supplier WHERE legal_entity_id=e AND supplier_id=p->>'supplierId' AND active;
  IF NOT FOUND THEN RAISE EXCEPTION 'HF106_P3_ACTIVE_SUPPLIER_REQUIRED'; END IF;
  -- Preserve the canonical posted-invoice rewrite trigger. Staging is only
  -- immutable evidence; a canonical invoice is inserted once at verification.
  IF EXISTS(SELECT 1 FROM hft.supplier_invoice x WHERE (x.legal_entity_id,x.supplier_id,x.invoice_key)=(e,supplier.supplier_id,p->>'invoiceNumber'))
   THEN RAISE EXCEPTION 'HF106_INVOICE_ALREADY_EXISTS'; END IF;
  FOR v IN SELECT value FROM jsonb_array_elements(p->'lines') LOOP
   IF v IS DISTINCT FROM jsonb_build_object('itemCode',v->>'itemCode','productVersion',v->>'productVersion','uom',v->>'uom','quantity',v->>'quantity') THEN RAISE EXCEPTION 'HF106_INVOICE_LINE_DENIED'; END IF;
   SELECT i.* INTO it FROM hft.item i JOIN hft.item_version_catalog x USING(legal_entity_id,item_code)
    WHERE i.legal_entity_id=e AND i.item_code=v->>'itemCode' AND i.active AND x.version_code=v->>'productVersion' AND x.state='ACTIVE' AND i.uom=v->>'uom';
   IF NOT FOUND THEN RAISE EXCEPTION 'HF106_INVOICE_VERSION_OR_UOM_DRIFT'; END IF;
   qty:=hft_grn_workflow.quantity_micro_v1(v->>'quantity');IF qty<=0 OR (it.control_type='SERIAL' AND qty%1000000<>0) THEN RAISE EXCEPTION 'HF106_QUANTITY_DENIED'; END IF;
   n:=n+1;
   proposed:=proposed||jsonb_build_array(jsonb_build_object('invoiceLineId',gen_random_uuid(),'lineNo',n,'itemCode',it.item_code,'productVersion',v->>'productVersion','uom',it.uom,'itemVersion',it.version::text,'quantityMicro',qty::text,'receivedMicro','0'));
  END LOOP;
  INSERT INTO hft_grn_workflow.invoice_submission(legal_entity_id,site_id,warehouse_id,supplier_id,invoice_key,invoice_date,supplier_version,proposed_lines,maker_subject,maker_employee,maker_person,evidence_sha256,reason)
   VALUES(e,s,w,supplier.supplier_id,p->>'invoiceNumber',(p->>'invoiceDate')::date,supplier.version,proposed,subject,employee,person,evidence,why) RETURNING * INTO iv;
  result:=jsonb_build_object('invoiceId',iv.invoice_id,'invoiceStatus','HOLD');
 ELSIF act='VERIFY_INVOICE' THEN
  IF p IS DISTINCT FROM jsonb_build_object('action',act,'requestId',p->>'requestId','invoiceId',p->>'invoiceId','reason',why,'evidenceSha256',evidence,'confirm',true) THEN RAISE EXCEPTION 'HF106_CONFIRM_REQUIRED'; END IF;
  SELECT * INTO iv FROM hft_grn_workflow.invoice_submission x WHERE x.invoice_id::text=p->>'invoiceId' AND (x.legal_entity_id,x.site_id,x.warehouse_id)=(e,s,w);
  IF NOT FOUND THEN RAISE EXCEPTION 'HF106_INVOICE_UNAVAILABLE'; END IF;
  IF person=iv.maker_person OR subject=iv.maker_subject OR employee=iv.maker_employee THEN RAISE EXCEPTION 'HF106_SELF_VERIFICATION_DENIED' USING ERRCODE='42501'; END IF;
  SELECT * INTO supplier FROM hft.supplier x WHERE x.legal_entity_id=e AND x.supplier_id=iv.supplier_id AND x.active AND x.version=iv.supplier_version;
  IF NOT FOUND OR EXISTS(SELECT 1 FROM hft.supplier_invoice x WHERE x.id=iv.invoice_id OR (x.legal_entity_id,x.supplier_id,x.invoice_key)=(e,iv.supplier_id,iv.invoice_key))
  THEN RAISE EXCEPTION 'HF106_INVOICE_OR_SUPPLIER_DRIFT'; END IF;
  INSERT INTO hft.supplier_invoice(id,legal_entity_id,supplier_id,invoice_key,invoice_date,status)
   VALUES(iv.invoice_id,e,iv.supplier_id,iv.invoice_key,iv.invoice_date,'VERIFIED') RETURNING * INTO inv;
  FOR v IN SELECT value FROM jsonb_array_elements(iv.proposed_lines) LOOP
   SELECT i.* INTO it FROM hft.item i JOIN hft.item_version_catalog x USING(legal_entity_id,item_code)
   WHERE i.legal_entity_id=e AND i.item_code=v->>'itemCode' AND i.active AND x.version_code=v->>'productVersion' AND x.state='ACTIVE' AND i.uom=v->>'uom' AND i.version::text=v->>'itemVersion';
   IF NOT FOUND THEN RAISE EXCEPTION 'HF106_INVOICE_VERSION_OR_UOM_DRIFT'; END IF;
   qty:=(v->>'quantityMicro')::bigint;
   INSERT INTO hft.supplier_invoice_line(id,invoice_id,legal_entity_id,line_no,item_code,authorized_micro)
    VALUES((v->>'invoiceLineId')::uuid,inv.id,e,(v->>'lineNo')::int,it.item_code,qty) RETURNING * INTO il;
   INSERT INTO hft_grn_workflow.invoice_line_version VALUES(il.id,inv.id,e,it.item_code,v->>'productVersion',it.uom,it.version,qty);
  END LOOP;
  SET CONSTRAINTS hft.invoice_line_insert_reconstruction_v2 IMMEDIATE;
  INSERT INTO hft_grn_workflow.invoice_decision VALUES(inv.id,subject,employee,person,evidence,why,clock_timestamp());
  result:=jsonb_build_object('invoiceId',inv.id,'invoiceStatus','VERIFIED');
 ELSE
  -- Physical fragment evidence is scoped to the existing HF105 canonical GRN.
  IF act='INSPECT_FRAGMENT' THEN
   IF p IS DISTINCT FROM jsonb_build_object('action',act,'requestId',p->>'requestId','grnId',p->>'grnId','lineNo',p->'lineNo','fragmentKey',p->>'fragmentKey','quantity',p->>'quantity','batchNo',p->>'batchNo','serialNo',p->>'serialNo','result',p->>'result','evidenceReference',p->>'evidenceReference','reason',why,'evidenceSha256',evidence)
    OR jsonb_typeof(p->'lineNo') IS DISTINCT FROM 'number' OR p->>'lineNo'!~'^[1-9][0-9]?$'
    OR p->>'fragmentKey' IS NULL OR p->>'fragmentKey'!~'^[A-Z0-9][A-Z0-9._:-]{1,63}$'
    THEN RAISE EXCEPTION 'HF106_FRAGMENT_INPUT_DENIED'; END IF;
   SELECT x.* INTO de FROM hft_grn_workflow.draft_evidence x WHERE x.grn_id::text=p->>'grnId' AND (x.legal_entity_id,x.site_id,x.warehouse_id)=(e,s,w);
   IF NOT FOUND THEN RAISE EXCEPTION 'HF106_GRN_UNAVAILABLE'; END IF;
   grn_uuid:=de.grn_id;line_number:=(p->>'lineNo')::int;
  ELSE
   SELECT f.* INTO frag FROM hft_grn_workflow.inspection_fragment f JOIN hft_grn_workflow.draft_evidence x USING(grn_id)
    WHERE f.fragment_id::text=p->>'fragmentId' AND (x.legal_entity_id,x.site_id,x.warehouse_id)=(e,s,w);
   IF NOT FOUND THEN RAISE EXCEPTION 'HF106_FRAGMENT_UNAVAILABLE'; END IF;
   grn_uuid:=frag.grn_id;line_number:=frag.line_no;
   SELECT * INTO STRICT de FROM hft_grn_workflow.draft_evidence WHERE grn_id=grn_uuid;
   SELECT * INTO STRICT inspection FROM hft_grn_workflow.inspection_revision x WHERE x.fragment_id=frag.fragment_id ORDER BY revision DESC LIMIT 1;
   IF inspection.inspection_id::text IS DISTINCT FROM p->>'expectedInspectionId' THEN RAISE EXCEPTION 'HF106_INSPECTION_REVISION_CONFLICT'; END IF;
   IF EXISTS(SELECT 1 FROM hft_grn_workflow.fragment_release x WHERE x.fragment_id=frag.fragment_id) THEN RAISE EXCEPTION 'HF106_FRAGMENT_RELEASED'; END IF;
  END IF;
  IF person=de.actor_person_id OR employee=de.actor_employee_id OR subject=de.actor_subject THEN RAISE EXCEPTION 'HF106_MAKER_INDEPENDENCE_DENIED' USING ERRCODE='42501'; END IF;
  SELECT * INTO g FROM hft.grn WHERE id=grn_uuid AND legal_entity_id=e AND warehouse_id=w AND status='DRAFT';
  IF NOT FOUND THEN RAISE EXCEPTION 'HF106_DRAFT_REQUIRED'; END IF;
  SELECT * INTO STRICT gl FROM hft.grn_line WHERE grn_id=grn_uuid AND line_no=line_number AND legal_entity_id=e;
  SELECT * INTO STRICT lv FROM hft_grn_workflow.line_version WHERE grn_id=grn_uuid AND line_no=line_number AND legal_entity_id=e AND item_code=gl.item_code;
  SELECT i.* INTO it FROM hft.item i JOIN hft.item_version_catalog x USING(legal_entity_id,item_code)
   WHERE i.legal_entity_id=e AND i.item_code=gl.item_code AND i.active AND x.version_code=lv.version_code AND x.state='ACTIVE';
  IF NOT FOUND THEN RAISE EXCEPTION 'HF106_ACTIVE_VERSION_REQUIRED'; END IF;
  IF NOT EXISTS(SELECT 1 FROM hft.supplier_invoice i JOIN hft.supplier x USING(legal_entity_id,supplier_id) WHERE i.id=g.invoice_id AND i.legal_entity_id=e AND i.status='VERIFIED' AND x.active)
   THEN RAISE EXCEPTION 'HF106_VERIFIED_INVOICE_REQUIRED'; END IF;
  IF EXISTS(SELECT 1 FROM hft_grn_workflow.qc_observation x WHERE x.grn_id=grn_uuid AND x.line_no=line_number)
   THEN RAISE EXCEPTION 'HF106_LEGACY_QC_EXISTS'; END IF;
  IF act='INSPECT_FRAGMENT' THEN
   IF (SELECT count(*) FROM hft_grn_workflow.inspection_fragment WHERE grn_id=grn_uuid)>=500 THEN RAISE EXCEPTION 'HF106_FRAGMENT_LIMIT'; END IF;
   qty:=hft_grn_workflow.quantity_micro_v1(p->>'quantity');batch:=p->>'batchNo';serial:=p->>'serialNo';
   IF qty<=0 OR batch IS NULL OR serial IS NULL OR (batch<>'' AND batch!~'^[A-Z0-9][A-Z0-9._:-]{1,63}$') OR (serial<>'' AND serial!~'^[A-Z0-9][A-Z0-9._:-]{1,63}$')
    OR (it.control_type='NONE' AND (batch<>'' OR serial<>'')) OR (it.control_type='BATCH' AND (batch='' OR serial<>''))
    OR (it.control_type='SERIAL' AND (serial='' OR batch<>'' OR qty<>1000000)) THEN RAISE EXCEPTION 'HF106_TRACE_OR_QUANTITY_DENIED'; END IF;
   SELECT COALESCE(sum(quantity_micro),0) INTO used FROM hft_grn_workflow.inspection_fragment WHERE grn_id=grn_uuid AND line_no=line_number;
   IF qty+greatest(used,gl.accepted_micro)>gl.ordered_micro THEN RAISE EXCEPTION 'HF106_FRAGMENT_CEILING_DENIED'; END IF;
   IF serial<>'' AND EXISTS(SELECT 1 FROM hft_grn_workflow.inspection_fragment f JOIN hft.grn_line l USING(grn_id,line_no)
    JOIN hft.grn h ON h.id=f.grn_id WHERE l.legal_entity_id=e AND l.item_code=gl.item_code AND f.serial_no=serial AND h.status<>'CANCELLED')
   THEN RAISE EXCEPTION 'HF106_DUPLICATE_OBSERVED_SERIAL'; END IF;
   INSERT INTO hft_grn_workflow.inspection_fragment(grn_id,line_no,fragment_key,quantity_micro,batch_no,serial_no)
    VALUES(grn_uuid,line_number,p->>'fragmentKey',qty,batch,serial) RETURNING * INTO frag;
  END IF;
  IF act IN('INSPECT_FRAGMENT','REINSPECT_FRAGMENT') THEN
   IF act='REINSPECT_FRAGMENT' THEN
    IF p IS DISTINCT FROM jsonb_build_object('action',act,'requestId',p->>'requestId','fragmentId',p->>'fragmentId','expectedInspectionId',p->>'expectedInspectionId','result',p->>'result','evidenceReference',p->>'evidenceReference','reason',why,'evidenceSha256',evidence)
     OR inspection.result<>'FAIL' OR inspection.revision>=100 THEN RAISE EXCEPTION 'HF106_REINSPECTION_DENIED'; END IF;
    SELECT * INTO permit FROM hft_grn_workflow.reinspection_authority WHERE inspection_id=inspection.inspection_id;
    IF NOT FOUND OR permit.actor_person=person OR permit.actor_subject=subject OR permit.actor_employee=employee THEN RAISE EXCEPTION 'HF106_REINSPECTION_AUTHORITY_REQUIRED'; END IF;
    previous:=inspection.inspection_id;
   END IF;
   IF p->>'result' IS NULL OR p->>'result' NOT IN('PASS','FAIL') OR p->>'evidenceReference' IS NULL OR p->>'evidenceReference'!~'^[A-Z0-9][A-Z0-9._:-]{1,63}$'
    THEN RAISE EXCEPTION 'HF106_INSPECTION_INPUT_DENIED'; END IF;
   INSERT INTO hft_grn_workflow.inspection_revision(fragment_id,revision,prior_id,result,evidence_reference,evidence_sha256,reason,actor_subject,actor_employee,actor_person)
    VALUES(frag.fragment_id,COALESCE(inspection.revision,0)+1,previous,p->>'result',p->>'evidenceReference',evidence,why,subject,employee,person) RETURNING * INTO inspection;
  ELSE
   IF p IS DISTINCT FROM jsonb_build_object('action',act,'requestId',p->>'requestId','fragmentId',p->>'fragmentId','expectedInspectionId',p->>'expectedInspectionId','reason',why,'evidenceSha256',evidence,'confirm',true)
    THEN RAISE EXCEPTION 'HF106_CONFIRM_REQUIRED'; END IF;
   IF inspection.actor_person=person OR inspection.actor_employee=employee OR inspection.actor_subject=subject THEN RAISE EXCEPTION 'HF106_INSPECTOR_INDEPENDENCE_DENIED' USING ERRCODE='42501'; END IF;
   IF act='AUTHORIZE_REINSPECTION' THEN
    IF inspection.result<>'FAIL' THEN RAISE EXCEPTION 'HF106_REINSPECTION_DENIED'; END IF;
    INSERT INTO hft_grn_workflow.reinspection_authority VALUES(inspection.inspection_id,subject,employee,person,evidence,why,clock_timestamp());
   ELSIF act='CHECK_FRAGMENT' THEN
    IF inspection.result<>'PASS' THEN RAISE EXCEPTION 'HF106_PASS_REQUIRED'; END IF;
    INSERT INTO hft_grn_workflow.fragment_check VALUES(frag.fragment_id,inspection.inspection_id,subject,employee,person,evidence,why,clock_timestamp());
   ELSIF act='RELEASE_FRAGMENT' THEN
    SELECT * INTO chk FROM hft_grn_workflow.fragment_check WHERE fragment_id=frag.fragment_id AND inspection_id=inspection.inspection_id;
    IF NOT FOUND OR inspection.result<>'PASS' THEN RAISE EXCEPTION 'HF106_INDEPENDENT_CHECK_REQUIRED'; END IF;
    IF chk.actor_person=person OR chk.actor_employee=employee OR chk.actor_subject=subject THEN RAISE EXCEPTION 'HF106_CHECKER_INDEPENDENCE_DENIED' USING ERRCODE='42501'; END IF;
    INSERT INTO hft_grn_workflow.fragment_release VALUES(frag.fragment_id,inspection.inspection_id,subject,employee,person,evidence,why,clock_timestamp());
    -- This is release EVIDENCE, not a P2 source approval or canonical
    -- receipt. No receipt/stock counter DML or new posting privilege.
   ELSE RAISE EXCEPTION 'HF106_ACTION_DENIED'; END IF;
  END IF;
  result:=jsonb_build_object('grnId',grn_uuid,'fragmentId',frag.fragment_id,'inspectionId',inspection.inspection_id,'revision',inspection.revision,'result',inspection.result);
 END IF;
 result:=result||jsonb_build_object('state','RECEIVING_REQUEST_RECORDED','requestId',rid,'action',act,'durable',true,'stockChanged',false,'postingAuthorized',false);
 INSERT INTO hft_grn_workflow.receiving_event VALUES(rid,e,s,w,subject,employee,person,act,digest,result,clock_timestamp());
 RETURN result;
END $fn$;
REVOKE ALL ON ALL TABLES IN SCHEMA hft_grn_workflow FROM PUBLIC;
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA hft_grn_workflow FROM PUBLIC;
-- Successor runtime gets only receiving_v2 EXECUTE, not dispatch_v1.
-- Grant only invoice/header and invoice-line INSERT columns, no UPDATE; no supplier,
-- stock, receipt, accepted/received counters or P2 authority writes.
COMMIT;
