-- HF102 governed labels and persistent version-specific photo captures.
-- Forward candidate ONLY. No live activation, stock writer, runtime grant or master import.
BEGIN;
DO $STOP_HF102$ BEGIN RAISE EXCEPTION 'HF102_QR_MEDIA_INSTALLATION_NOT_ADMITTED'; END $STOP_HF102$;
-- Requires canonical HF100, admitted HF101 and existing item-version/photo catalog.
-- All new objects belong to a dedicated NOLOGIN owner. Existing canonical rows
-- are read only. Runtime may receive only the explicit dispatch EXECUTE after admission.
CREATE SCHEMA hft_qr_media;
REVOKE ALL ON SCHEMA hft_qr_media FROM PUBLIC;
CREATE TABLE hft_qr_media.label(
 code text PRIMARY KEY DEFAULT ('HFTQ2-'||gen_random_uuid()::text),
 alias text UNIQUE CHECK(alias IS NULL OR (length(alias) BETWEEN 1 AND 128 AND alias=btrim(alias) AND alias!~'[[:cntrl:]]' AND alias NOT LIKE 'HFTQ2-%')),
 legal_entity_id text NOT NULL,site_id text NOT NULL,warehouse_id text NOT NULL,
 kind text NOT NULL CHECK(kind IN('ITEM','LOCATION','BATCH','SERIAL','SUPPLIER','INVOICE','GRN','QC','EMPLOYEE','ISSUE','RETURN','COUNT','TRANSFER')),
 identity jsonb NOT NULL CHECK(jsonb_typeof(identity)='object'),
 issued_by text NOT NULL, evidence_sha256 text NOT NULL CHECK(evidence_sha256~'^[0-9a-f]{64}$' AND evidence_sha256<>repeat('0',64)),
 issued_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 UNIQUE(legal_entity_id,site_id,warehouse_id,kind,identity),
 FOREIGN KEY(legal_entity_id,site_id,warehouse_id) REFERENCES hft_app_roles.scope_lock
);
CREATE TABLE hft_qr_media.label_event(
 event_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),code text NOT NULL REFERENCES hft_qr_media.label(code),
 action text NOT NULL CHECK(action IN('ISSUE','REPRINT','REVOKE')),
 actor_subject text NOT NULL,reason text NOT NULL CHECK(length(btrim(reason)) BETWEEN 8 AND 500),
 occurred_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
CREATE UNIQUE INDEX qr_label_one_revocation ON hft_qr_media.label_event(code) WHERE action='REVOKE';
CREATE TABLE hft_qr_media.photo_capture(
 capture_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 legal_entity_id text NOT NULL,site_id text NOT NULL,warehouse_id text NOT NULL,
 item_code text NOT NULL,version_code text NOT NULL,
 photo_role text NOT NULL CHECK(photo_role IN('PRIMARY','FRONT','SIDE','BACK','LABEL','DETAIL')),
 previous_capture_id uuid UNIQUE REFERENCES hft_qr_media.photo_capture(capture_id),
 content_sha256 text NOT NULL CHECK(content_sha256~'^[0-9a-f]{64}$'),
 mime_type text NOT NULL CHECK(mime_type IN('image/jpeg','image/png','image/webp')),
 width integer NOT NULL CHECK(width BETWEEN 128 AND 4096),
 height integer NOT NULL CHECK(height BETWEEN 128 AND 4096),
 image_bytes bytea NOT NULL CHECK(octet_length(image_bytes) BETWEEN 1 AND 1048576),
 rights_evidence_sha256 text NOT NULL CHECK(rights_evidence_sha256~'^[0-9a-f]{64}$' AND rights_evidence_sha256<>repeat('0',64)),
 captured_by text NOT NULL,captured_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 CHECK(content_sha256=encode(sha256(image_bytes),'hex')),
 FOREIGN KEY(legal_entity_id,site_id,warehouse_id) REFERENCES hft_app_roles.scope_lock,
 FOREIGN KEY(legal_entity_id,item_code,version_code) REFERENCES hft.item_version_catalog(legal_entity_id,item_code,version_code)
);
CREATE UNIQUE INDEX photo_capture_initial_scope ON hft_qr_media.photo_capture
 (legal_entity_id,site_id,warehouse_id,item_code,version_code,photo_role) WHERE previous_capture_id IS NULL;
CREATE TABLE hft_qr_media.photo_publication(
 capture_id uuid PRIMARY KEY REFERENCES hft_qr_media.photo_capture(capture_id),
 previous_primary_id uuid,
 approved_by text NOT NULL,approval_evidence_sha256 text NOT NULL CHECK(approval_evidence_sha256~'^[0-9a-f]{64}
CREATE FUNCTION hft_qr_media.deny_change_v1() RETURNS trigger LANGUAGE plpgsql
 SET search_path=pg_catalog,pg_temp AS $fn$
BEGIN RAISE EXCEPTION 'HF102_IMMUTABLE_EVIDENCE'; END $fn$;
DO $triggers$ DECLARE t text; BEGIN
 FOREACH t IN ARRAY ARRAY['label','label_event','photo_capture','photo_publication'] LOOP
  EXECUTE format('CREATE TRIGGER immutable_evidence BEFORE UPDATE OR DELETE OR TRUNCATE ON hft_qr_media.%I FOR EACH STATEMENT EXECUTE FUNCTION hft_qr_media.deny_change_v1()',t);
  EXECUTE format('ALTER TABLE hft_qr_media.%I ENABLE ALWAYS TRIGGER immutable_evidence',t);
 END LOOP;
END $triggers$;

-- Re-resolve from the actual canonical record at issuance AND use. Never
-- resolve a browser-supplied identity as an authorized label, or derive quantity.
CREATE FUNCTION hft_qr_media.canonical_identity_v1(e text,s text,w text,k text,v jsonb)
 RETURNS jsonb LANGUAGE plpgsql STABLE SET search_path=pg_catalog,pg_temp AS $fn$
DECLARE result jsonb; item text; ver text; obj text; tr text;
BEGIN
 IF jsonb_typeof(v) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'HF102_IDENTITY_DENIED'; END IF;
 IF k IN('ITEM','SERIAL','BATCH') THEN
  item:=v->>'itemCode';ver:=v->>'productVersion';
  IF v IS DISTINCT FROM (CASE k WHEN 'ITEM' THEN jsonb_build_object('itemCode',item,'productVersion',ver)
    WHEN 'SERIAL' THEN jsonb_build_object('itemCode',item,'productVersion',ver,'serialNo',v->>'serialNo')
    ELSE jsonb_build_object('itemCode',item,'productVersion',ver,'batchNo',v->>'batchNo') END)
    OR item IS NULL OR ver IS NULL THEN RAISE EXCEPTION 'HF102_IDENTITY_DENIED'; END IF;
  SELECT jsonb_build_object('itemCode',i.item_code,'productVersion',p.version_code,'uom',i.uom,'controlType',i.control_type)
   INTO result FROM hft.item i JOIN hft.item_version_catalog p USING(legal_entity_id,item_code)
   WHERE i.legal_entity_id=e AND i.item_code=item AND i.active AND p.version_code=ver AND p.state='ACTIVE';
  IF result IS NULL THEN RAISE EXCEPTION 'HF102_CANONICAL_IDENTITY_UNAVAILABLE'; END IF;
  IF k='SERIAL' THEN
   tr:=v->>'serialNo';
   IF result->>'controlType'<>'SERIAL' OR tr IS NULL OR tr='' OR NOT EXISTS(SELECT 1 FROM pg_attribute WHERE attrelid='hft.serial_registry'::regclass AND attname='product_version_code' AND NOT attisdropped) THEN RAISE EXCEPTION 'HF102_VERSIONED_TRACEABILITY_NOT_ADMITTED'; END IF;
   IF NOT EXISTS(SELECT 1 FROM hft.serial_registry x WHERE x.legal_entity_id=e AND x.warehouse_id=w AND x.item_code=item AND x.product_version_code=ver AND x.serial_no=tr) THEN RAISE EXCEPTION 'HF102_CANONICAL_IDENTITY_UNAVAILABLE'; END IF;
   result:=result||jsonb_build_object('serialNo',tr);
  ELSIF k='BATCH' THEN
   tr:=v->>'batchNo';
   IF result->>'controlType'<>'BATCH' OR tr IS NULL OR tr='' OR NOT EXISTS(SELECT 1 FROM pg_attribute WHERE attrelid='hft.stock_account'::regclass AND attname='product_version_code' AND NOT attisdropped) THEN RAISE EXCEPTION 'HF102_VERSIONED_TRACEABILITY_NOT_ADMITTED'; END IF;
   IF NOT EXISTS(SELECT 1 FROM hft.stock_account x WHERE x.legal_entity_id=e AND x.warehouse_id=w AND x.site_id=s AND x.item_code=item AND x.product_version_code=ver AND x.batch_key=tr) THEN RAISE EXCEPTION 'HF102_CANONICAL_IDENTITY_UNAVAILABLE'; END IF;
   result:=result||jsonb_build_object('batchNo',tr);
  END IF;
 ELSE
  obj:=v->>'id';
  IF obj IS NULL OR obj='' OR v IS DISTINCT FROM jsonb_build_object('id',obj) THEN RAISE EXCEPTION 'HF102_IDENTITY_DENIED'; END IF;
  CASE k
   WHEN 'LOCATION' THEN
    SELECT jsonb_build_object('locationId',l.location_id,'leaf',NOT EXISTS(SELECT 1 FROM hft.location c WHERE c.legal_entity_id=e AND c.warehouse_id=w AND c.parent_location_id=l.location_id))
     INTO result FROM hft.location l WHERE l.legal_entity_id=e AND l.warehouse_id=w AND l.location_id=obj AND l.active;
   WHEN 'SUPPLIER' THEN SELECT jsonb_build_object('supplierId',x.supplier_id) INTO result FROM hft.supplier x WHERE x.legal_entity_id=e AND x.supplier_id=obj AND x.active;
   WHEN 'EMPLOYEE' THEN SELECT jsonb_build_object('employeeId',x.employee_id) INTO result FROM hft.employee x WHERE x.legal_entity_id=e AND x.site_id=s AND x.employee_id=obj AND x.active;
   WHEN 'INVOICE' THEN SELECT jsonb_build_object('supplierId',x.supplier_id,'invoiceNumber',x.invoice_key) INTO result FROM hft.supplier_invoice x JOIN hft.supplier p USING(legal_entity_id,supplier_id) WHERE x.legal_entity_id=e AND x.id::text=obj AND x.status='VERIFIED' AND p.active;
   WHEN 'GRN' THEN SELECT jsonb_build_object('grnId',x.id::text,'supplierId',x.supplier_id,'invoiceNumber',x.invoice_key) INTO result FROM hft.grn x JOIN hft.supplier p USING(legal_entity_id,supplier_id) WHERE x.legal_entity_id=e AND x.warehouse_id=w AND x.id::text=obj AND x.status<>'CANCELLED' AND p.active;
   WHEN 'QC' THEN SELECT jsonb_build_object('grnId',g.id::text,'receiptKey',x.receipt_key) INTO result FROM hft.grn_partial_receipt x JOIN hft.grn g ON g.id=x.grn_id WHERE g.legal_entity_id=e AND g.warehouse_id=w AND x.id::text=obj AND g.status<>'CANCELLED';
   WHEN 'ISSUE' THEN SELECT jsonb_build_object('issueDocumentId',x.id::text,'employeeId',x.employee_id) INTO result FROM hft.material_issue x WHERE x.legal_entity_id=e AND x.warehouse_id=w AND x.id::text=obj AND x.status<>'CANCELLED';
   WHEN 'RETURN' THEN SELECT jsonb_build_object('returnDocumentId',x.id::text,'employeeId',g.employee_id) INTO result FROM hft.material_return x JOIN hft.material_issue g ON g.id=x.issue_id WHERE g.legal_entity_id=e AND g.warehouse_id=w AND x.id::text=obj AND x.status<>'REJECTED' AND g.status<>'CANCELLED';
   WHEN 'COUNT' THEN SELECT jsonb_build_object('sessionId',x.id::text,'stockEpoch',x.stock_epoch) INTO result FROM hft.opening_count_session x WHERE x.legal_entity_id=e AND x.warehouse_id=w AND x.id::text=obj AND x.status NOT IN('REJECTED','POSTED');
   WHEN 'TRANSFER' THEN
    IF to_regclass('hft.ops_a2_transfer_document') IS NULL THEN RAISE EXCEPTION 'HF102_TRANSFER_SOURCE_NOT_ADMITTED'; END IF;
    SELECT jsonb_build_object('transferDocumentId',x.id::text,'itemCode',x.item_code,'productVersion',x.product_version_code,'sourceLeafId',x.source_leaf,'destinationLeafId',x.destination_leaf)
     INTO result FROM hft.ops_a2_transfer_document x WHERE x.legal_entity_id=e AND x.site_id=s AND x.warehouse_id=w AND x.id::text=obj AND x.status NOT IN('CANCELLED','MOVED');
   ELSE RAISE EXCEPTION 'HF102_KIND_NOT_SUPPORTED';
  END CASE;
 END IF;
 IF result IS NULL THEN RAISE EXCEPTION 'HF102_CANONICAL_IDENTITY_UNAVAILABLE'; END IF;
 RETURN result;
END $fn$;

CREATE FUNCTION hft_qr_media.dispatch_v1(e text,employee text,subject text,person text,login_version bigint,employee_version bigint,s text,w text,p jsonb)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER VOLATILE SET search_path=pg_catalog,pg_temp AS $fn$
DECLARE ctx jsonb; owner_allowed boolean; read_allowed boolean; action text; k text; code_value text; labelrow hft_qr_media.label%ROWTYPE; identity_result jsonb; reason text; ev text;
 item text; ver text; angle text; previous_id uuid; head_id uuid; primary_id uuid; capture hft_qr_media.photo_capture%ROWTYPE; bytes bytea; mime text; width_value int; height_value int;
BEGIN
 ctx:=hft_employee_login.employee_login_context_v1(e,employee,subject,person,login_version,employee_version);
 IF ctx->>'siteId' IS DISTINCT FROM s OR NOT EXISTS(SELECT 1 FROM hft_app_roles.scope_lock WHERE legal_entity_id=e AND site_id=s AND warehouse_id=w)
 OR NOT EXISTS(SELECT 1 FROM hft.warehouse WHERE legal_entity_id=e AND warehouse_id=w AND site_id=s AND active) THEN RAISE EXCEPTION 'HF102_SCOPE_DENIED' USING ERRCODE='42501'; END IF;
 SELECT COALESCE(bool_or(period->'roles' @> '["OWNER_ADMIN"]'::jsonb),false),
 COALESCE(bool_or(period->'roles' ?| ARRAY['OWNER_ADMIN','STORES_IN_CHARGE','STORES_OPERATOR','STORES_CHECKER','QC_INSPECTOR','PROCUREMENT','INVENTORY_AUDITOR','VIEWER'] OR period->'modulePermissions' ? 'module.ITEMS.read'),false)
 INTO owner_allowed,read_allowed
 FROM jsonb_array_elements(ctx->'assignments') a CROSS JOIN LATERAL jsonb_array_elements(a->'periods') period
 WHERE a->'scope'->>'legalEntityId'=e AND a->'scope'->>'siteId'=s AND a->'scope'->>'warehouseId'=w
 AND (period->>'from')::timestamptz<=clock_timestamp() AND (period->>'to' IS NULL OR (period->>'to')::timestamptz>clock_timestamp());
 IF NOT read_allowed OR jsonb_typeof(p) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'HF102_ACCESS_DENIED' USING ERRCODE='42501'; END IF;
 action:=p->>'action';
 IF action IN('ISSUE_LABEL','REPRINT','REVOKE','CAPTURE','PUBLISH_PRIMARY') THEN
  IF NOT owner_allowed OR current_setting('transaction_isolation')<>'serializable' THEN RAISE EXCEPTION 'HF102_WRITE_DENIED' USING ERRCODE='42501'; END IF;
  PERFORM pg_advisory_xact_lock(1212568624,102);
 END IF;
 IF action='ISSUE_LABEL' THEN
  k:=p->>'kind';reason:=p->>'reason';ev:=p->>'evidenceSha256';
  IF reason IS NULL OR ev IS NULL OR length(btrim(reason)) NOT BETWEEN 8 AND 500 THEN RAISE EXCEPTION 'HF102_EVIDENCE_REQUIRED'; END IF;
  identity_result:=hft_qr_media.canonical_identity_v1(e,s,w,k,p->'identity');
  INSERT INTO hft_qr_media.label(alias,legal_entity_id,site_id,warehouse_id,kind,identity,issued_by,evidence_sha256)
   VALUES(NULLIF(p->>'alias',''),e,s,w,k,p->'identity',subject,ev) RETURNING * INTO labelrow;
  INSERT INTO hft_qr_media.label_event(code,action,actor_subject,reason) VALUES(labelrow.code,'ISSUE',subject,btrim(reason));
 ELSIF action IN('RESOLVE','REPRINT','REVOKE') THEN
  code_value:=p->>'code';
  IF code_value IS NULL OR length(code_value) NOT BETWEEN 1 AND 128 THEN RAISE EXCEPTION 'HF102_CODE_DENIED'; END IF;
  SELECT * INTO labelrow FROM hft_qr_media.label l WHERE (l.code=code_value OR l.alias=code_value)
    AND l.legal_entity_id=e AND l.site_id=s AND l.warehouse_id=w;
  IF NOT FOUND OR EXISTS(SELECT 1 FROM hft_qr_media.label_event x WHERE x.code=labelrow.code AND x.action='REVOKE') THEN RAISE EXCEPTION 'HF102_LABEL_UNKNOWN_OR_REVOKED'; END IF;
  IF action<>'REVOKE' THEN identity_result:=hft_qr_media.canonical_identity_v1(e,s,w,labelrow.kind,labelrow.identity); END IF;
  IF action<>'RESOLVE' THEN
   reason:=p->>'reason';IF reason IS NULL OR length(btrim(reason)) NOT BETWEEN 8 AND 500 THEN RAISE EXCEPTION 'HF102_REASON_REQUIRED'; END IF;
   INSERT INTO hft_qr_media.label_event(code,action,actor_subject,reason) VALUES(labelrow.code,action,subject,btrim(reason));
  END IF;
 ELSIF action='CAPTURE' THEN
  item:=p->>'itemCode';ver:=p->>'productVersion';angle:=p->>'photoRole';ev:=p->>'rightsEvidenceSha256';
  IF NOT EXISTS(SELECT 1 FROM hft.item_version_catalog WHERE legal_entity_id=e AND item_code=item AND version_code=ver) THEN RAISE EXCEPTION 'HF102_VERSION_UNAVAILABLE'; END IF;
  IF p->>'expectedPreviousId' IS NULL THEN RAISE EXCEPTION 'HF102_EXPECTED_CAPTURE_REQUIRED'; END IF;
  previous_id:=NULLIF(p->>'expectedPreviousId','')::uuid;
  SELECT c.capture_id INTO head_id FROM hft_qr_media.photo_capture c WHERE c.legal_entity_id=e AND c.site_id=s AND c.warehouse_id=w AND c.item_code=item AND c.version_code=ver AND c.photo_role=angle
   AND NOT EXISTS(SELECT 1 FROM hft_qr_media.photo_capture next WHERE next.previous_capture_id=c.capture_id);
  IF head_id IS DISTINCT FROM previous_id THEN RAISE EXCEPTION 'HF102_CAPTURE_REVISION_CONFLICT'; END IF;
  IF p->>'imageBase64' IS NULL OR length(p->>'imageBase64')>1398104 THEN RAISE EXCEPTION 'HF102_PHOTO_SIZE_DENIED'; END IF;
  bytes:=decode(p->>'imageBase64','base64');mime:=p->>'mimeType';width_value:=(p->>'width')::int;height_value:=(p->>'height')::int;
  -- Byte integrity is enforced in the table; the server also validates actual
  -- encoded dimensions. These are PENDING captures, not approved photos.
  IF mime IS NULL OR NOT (CASE mime WHEN 'image/png' THEN substring(bytes from 1 for 8)=decode('89504e470d0a1a0a','hex') WHEN 'image/jpeg' THEN substring(bytes from 1 for 2)=decode('ffd8','hex') WHEN 'image/webp' THEN substring(bytes from 1 for 4)=convert_to('RIFF','UTF8') AND substring(bytes from 9 for 4)=convert_to('WEBP','UTF8') ELSE false END) THEN RAISE EXCEPTION 'HF102_PHOTO_MAGIC_DENIED'; END IF;
  INSERT INTO hft_qr_media.photo_capture(legal_entity_id,site_id,warehouse_id,item_code,version_code,photo_role,previous_capture_id,content_sha256,mime_type,width,height,image_bytes,rights_evidence_sha256,captured_by)
   VALUES(e,s,w,item,ver,angle,previous_id,p->>'sha256',mime,width_value,height_value,bytes,ev,subject) RETURNING * INTO capture;
  RETURN jsonb_build_object('state','PENDING_CAPTURE_SAVED','captureId',capture.capture_id,'itemCode',item,'productVersion',ver,'photoRole',angle,'sha256',capture.content_sha256,'previousCaptureId',capture.previous_capture_id,'stockChanged',false);
 ELSIF action='PUBLISH_PRIMARY' THEN
  -- No automatic approval. Require explicit current owner decision, rights
  -- evidence on the original capture, and an exact current-primary CAS.
  IF p->'confirm' IS DISTINCT FROM 'true'::jsonb OR p->>'expectedPrimaryId' IS NULL THEN RAISE EXCEPTION 'HF102_PUBLICATION_CONFIRMATION_REQUIRED'; END IF;
  item:=p->>'itemCode';ver:=p->>'productVersion';ev:=p->>'approvalEvidenceSha256';reason:=p->>'reason';
  IF ev IS NULL OR ev!~'^[0-9a-f]{64}
  IF NOT owner_allowed THEN RAISE EXCEPTION 'HF102_CAPTURE_READ_DENIED' USING ERRCODE='42501'; END IF;
  SELECT * INTO capture FROM hft_qr_media.photo_capture c WHERE c.capture_id::text=p->>'captureId' AND c.legal_entity_id=e AND c.site_id=s AND c.warehouse_id=w AND c.item_code=p->>'itemCode' AND c.version_code=p->>'productVersion';
  IF NOT FOUND THEN RAISE EXCEPTION 'HF102_CAPTURE_UNAVAILABLE'; END IF;
  RETURN jsonb_build_object('state','PENDING_CAPTURE_READ','captureId',capture.capture_id,'itemCode',capture.item_code,'productVersion',capture.version_code,'photoRole',capture.photo_role,'sha256',capture.content_sha256,'mimeType',capture.mime_type,'width',capture.width,'height',capture.height,'imageBase64',replace(encode(capture.image_bytes,'base64'),E'\n',''),'previousCaptureId',capture.previous_capture_id,'stockChanged',false);
 ELSIF action='PHOTO_CENSUS' THEN
  IF NOT owner_allowed THEN RAISE EXCEPTION 'HF102_CAPTURE_READ_DENIED' USING ERRCODE='42501'; END IF;
  item:=p->>'itemCode';
  SELECT COALESCE(jsonb_agg(jsonb_build_object('productVersion',v.version_code,'versionState',v.state,'approvedPrimaryCount',cov.approved_primary_count,'approvedPrimaryMediaId',(SELECT cp.media_id FROM hft.item_version_current_primary cp WHERE cp.legal_entity_id=e AND cp.item_code=item AND cp.version_code=v.version_code),'pendingCaptures',COALESCE((SELECT jsonb_agg(jsonb_build_object('captureId',c.capture_id,'photoRole',c.photo_role,'sha256',c.content_sha256,'previousCaptureId',c.previous_capture_id,'published',EXISTS(SELECT 1 FROM hft_qr_media.photo_publication pp WHERE pp.capture_id=c.capture_id)) ORDER BY c.captured_at,c.capture_id) FROM hft_qr_media.photo_capture c WHERE c.legal_entity_id=e AND c.site_id=s AND c.warehouse_id=w AND c.item_code=item AND c.version_code=v.version_code),'[]'::jsonb)) ORDER BY v.version_code),'[]'::jsonb)
  INTO identity_result FROM hft.item_version_catalog v JOIN hft.item_version_photo_coverage_v1 cov USING(legal_entity_id,item_code,version_code) WHERE v.legal_entity_id=e AND v.item_code=item;
  RETURN jsonb_build_object('state','PHOTO_CENSUS','itemCode',item,'versions',identity_result,'stockChanged',false);
 ELSE RAISE EXCEPTION 'HF102_ACTION_DENIED';
 END IF;
 RETURN jsonb_build_object('state',CASE action WHEN 'ISSUE_LABEL' THEN 'LABEL_ISSUED' WHEN 'REPRINT' THEN 'LABEL_REPRINTED' WHEN 'REVOKE' THEN 'LABEL_REVOKED' ELSE 'LABEL_RESOLVED' END,'code',labelrow.code,'kind',labelrow.kind,'legalEntityId',e,'siteId',s,'warehouseId',w,'fields',identity_result,'stockChanged',false);
END $fn$;
REVOKE ALL ON ALL TABLES IN SCHEMA hft_qr_media FROM PUBLIC;
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA hft_qr_media FROM PUBLIC;
-- No runtime grants here. Approval is explicit and independent of capture.
-- Install the guarded effective-primary projection first. No stock grants.
COMMIT;
 AND approval_evidence_sha256<>repeat('0',64)),
 reason text NOT NULL CHECK(length(btrim(reason)) BETWEEN 8 AND 500),
 approved_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
CREATE FUNCTION hft_qr_media.deny_change_v1() RETURNS trigger LANGUAGE plpgsql
 SET search_path=pg_catalog,pg_temp AS $fn$
BEGIN RAISE EXCEPTION 'HF102_IMMUTABLE_EVIDENCE'; END $fn$;
DO $triggers$ DECLARE t text; BEGIN
 FOREACH t IN ARRAY ARRAY['label','label_event','photo_capture'] LOOP
  EXECUTE format('CREATE TRIGGER immutable_evidence BEFORE UPDATE OR DELETE OR TRUNCATE ON hft_qr_media.%I FOR EACH STATEMENT EXECUTE FUNCTION hft_qr_media.deny_change_v1()',t);
  EXECUTE format('ALTER TABLE hft_qr_media.%I ENABLE ALWAYS TRIGGER immutable_evidence',t);
 END LOOP;
END $triggers$;

-- Re-resolve from the actual canonical record at issuance AND use. Never
-- resolve a browser-supplied identity as an authorized label, or derive quantity.
CREATE FUNCTION hft_qr_media.canonical_identity_v1(e text,s text,w text,k text,v jsonb)
 RETURNS jsonb LANGUAGE plpgsql STABLE SET search_path=pg_catalog,pg_temp AS $fn$
DECLARE result jsonb; item text; ver text; obj text; tr text;
BEGIN
 IF jsonb_typeof(v) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'HF102_IDENTITY_DENIED'; END IF;
 IF k IN('ITEM','SERIAL','BATCH') THEN
  item:=v->>'itemCode';ver:=v->>'productVersion';
  IF v IS DISTINCT FROM (CASE k WHEN 'ITEM' THEN jsonb_build_object('itemCode',item,'productVersion',ver)
    WHEN 'SERIAL' THEN jsonb_build_object('itemCode',item,'productVersion',ver,'serialNo',v->>'serialNo')
    ELSE jsonb_build_object('itemCode',item,'productVersion',ver,'batchNo',v->>'batchNo') END)
    OR item IS NULL OR ver IS NULL THEN RAISE EXCEPTION 'HF102_IDENTITY_DENIED'; END IF;
  SELECT jsonb_build_object('itemCode',i.item_code,'productVersion',p.version_code,'uom',i.uom,'controlType',i.control_type)
   INTO result FROM hft.item i JOIN hft.item_version_catalog p USING(legal_entity_id,item_code)
   WHERE i.legal_entity_id=e AND i.item_code=item AND i.active AND p.version_code=ver AND p.state='ACTIVE';
  IF result IS NULL THEN RAISE EXCEPTION 'HF102_CANONICAL_IDENTITY_UNAVAILABLE'; END IF;
  IF k='SERIAL' THEN
   tr:=v->>'serialNo';
   IF result->>'controlType'<>'SERIAL' OR tr IS NULL OR tr='' OR NOT EXISTS(SELECT 1 FROM pg_attribute WHERE attrelid='hft.serial_registry'::regclass AND attname='product_version_code' AND NOT attisdropped) THEN RAISE EXCEPTION 'HF102_VERSIONED_TRACEABILITY_NOT_ADMITTED'; END IF;
   IF NOT EXISTS(SELECT 1 FROM hft.serial_registry x WHERE x.legal_entity_id=e AND x.warehouse_id=w AND x.item_code=item AND x.product_version_code=ver AND x.serial_no=tr) THEN RAISE EXCEPTION 'HF102_CANONICAL_IDENTITY_UNAVAILABLE'; END IF;
   result:=result||jsonb_build_object('serialNo',tr);
  ELSIF k='BATCH' THEN
   tr:=v->>'batchNo';
   IF result->>'controlType'<>'BATCH' OR tr IS NULL OR tr='' OR NOT EXISTS(SELECT 1 FROM pg_attribute WHERE attrelid='hft.stock_account'::regclass AND attname='product_version_code' AND NOT attisdropped) THEN RAISE EXCEPTION 'HF102_VERSIONED_TRACEABILITY_NOT_ADMITTED'; END IF;
   IF NOT EXISTS(SELECT 1 FROM hft.stock_account x WHERE x.legal_entity_id=e AND x.warehouse_id=w AND x.site_id=s AND x.item_code=item AND x.product_version_code=ver AND x.batch_key=tr) THEN RAISE EXCEPTION 'HF102_CANONICAL_IDENTITY_UNAVAILABLE'; END IF;
   result:=result||jsonb_build_object('batchNo',tr);
  END IF;
 ELSE
  obj:=v->>'id';
  IF obj IS NULL OR obj='' OR v IS DISTINCT FROM jsonb_build_object('id',obj) THEN RAISE EXCEPTION 'HF102_IDENTITY_DENIED'; END IF;
  CASE k
   WHEN 'LOCATION' THEN
    SELECT jsonb_build_object('locationId',l.location_id,'leaf',NOT EXISTS(SELECT 1 FROM hft.location c WHERE c.legal_entity_id=e AND c.warehouse_id=w AND c.parent_location_id=l.location_id))
     INTO result FROM hft.location l WHERE l.legal_entity_id=e AND l.warehouse_id=w AND l.location_id=obj AND l.active;
   WHEN 'SUPPLIER' THEN SELECT jsonb_build_object('supplierId',x.supplier_id) INTO result FROM hft.supplier x WHERE x.legal_entity_id=e AND x.supplier_id=obj AND x.active;
   WHEN 'EMPLOYEE' THEN SELECT jsonb_build_object('employeeId',x.employee_id) INTO result FROM hft.employee x WHERE x.legal_entity_id=e AND x.site_id=s AND x.employee_id=obj AND x.active;
   WHEN 'INVOICE' THEN SELECT jsonb_build_object('supplierId',x.supplier_id,'invoiceNumber',x.invoice_key) INTO result FROM hft.supplier_invoice x JOIN hft.supplier p USING(legal_entity_id,supplier_id) WHERE x.legal_entity_id=e AND x.id::text=obj AND x.status='VERIFIED' AND p.active;
   WHEN 'GRN' THEN SELECT jsonb_build_object('grnId',x.id::text,'supplierId',x.supplier_id,'invoiceNumber',x.invoice_key) INTO result FROM hft.grn x JOIN hft.supplier p USING(legal_entity_id,supplier_id) WHERE x.legal_entity_id=e AND x.warehouse_id=w AND x.id::text=obj AND x.status<>'CANCELLED' AND p.active;
   WHEN 'QC' THEN SELECT jsonb_build_object('grnId',g.id::text,'receiptKey',x.receipt_key) INTO result FROM hft.grn_partial_receipt x JOIN hft.grn g ON g.id=x.grn_id WHERE g.legal_entity_id=e AND g.warehouse_id=w AND x.id::text=obj AND g.status<>'CANCELLED';
   WHEN 'ISSUE' THEN SELECT jsonb_build_object('issueDocumentId',x.id::text,'employeeId',x.employee_id) INTO result FROM hft.material_issue x WHERE x.legal_entity_id=e AND x.warehouse_id=w AND x.id::text=obj AND x.status<>'CANCELLED';
   WHEN 'RETURN' THEN SELECT jsonb_build_object('returnDocumentId',x.id::text,'employeeId',g.employee_id) INTO result FROM hft.material_return x JOIN hft.material_issue g ON g.id=x.issue_id WHERE g.legal_entity_id=e AND g.warehouse_id=w AND x.id::text=obj AND x.status<>'REJECTED' AND g.status<>'CANCELLED';
   WHEN 'COUNT' THEN SELECT jsonb_build_object('sessionId',x.id::text,'stockEpoch',x.stock_epoch) INTO result FROM hft.opening_count_session x WHERE x.legal_entity_id=e AND x.warehouse_id=w AND x.id::text=obj AND x.status NOT IN('REJECTED','POSTED');
   WHEN 'TRANSFER' THEN
    IF to_regclass('hft.ops_a2_transfer_document') IS NULL THEN RAISE EXCEPTION 'HF102_TRANSFER_SOURCE_NOT_ADMITTED'; END IF;
    SELECT jsonb_build_object('transferDocumentId',x.id::text,'itemCode',x.item_code,'productVersion',x.product_version_code,'sourceLeafId',x.source_leaf,'destinationLeafId',x.destination_leaf)
     INTO result FROM hft.ops_a2_transfer_document x WHERE x.legal_entity_id=e AND x.site_id=s AND x.warehouse_id=w AND x.id::text=obj AND x.status NOT IN('CANCELLED','MOVED');
   ELSE RAISE EXCEPTION 'HF102_KIND_NOT_SUPPORTED';
  END CASE;
 END IF;
 IF result IS NULL THEN RAISE EXCEPTION 'HF102_CANONICAL_IDENTITY_UNAVAILABLE'; END IF;
 RETURN result;
END $fn$;

CREATE FUNCTION hft_qr_media.dispatch_v1(e text,employee text,subject text,person text,login_version bigint,employee_version bigint,s text,w text,p jsonb)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER VOLATILE SET search_path=pg_catalog,pg_temp AS $fn$
DECLARE ctx jsonb; owner_allowed boolean; read_allowed boolean; action text; k text; code_value text; labelrow hft_qr_media.label%ROWTYPE; identity_result jsonb; reason text; ev text;
 item text; ver text; angle text; previous_id uuid; head_id uuid; capture hft_qr_media.photo_capture%ROWTYPE; bytes bytea; mime text; width_value int; height_value int;
BEGIN
 ctx:=hft_employee_login.employee_login_context_v1(e,employee,subject,person,login_version,employee_version);
 IF ctx->>'siteId' IS DISTINCT FROM s OR NOT EXISTS(SELECT 1 FROM hft_app_roles.scope_lock WHERE legal_entity_id=e AND site_id=s AND warehouse_id=w)
 OR NOT EXISTS(SELECT 1 FROM hft.warehouse WHERE legal_entity_id=e AND warehouse_id=w AND site_id=s AND active) THEN RAISE EXCEPTION 'HF102_SCOPE_DENIED' USING ERRCODE='42501'; END IF;
 SELECT COALESCE(bool_or(period->'roles' @> '["OWNER_ADMIN"]'::jsonb),false),
 COALESCE(bool_or(period->'roles' ?| ARRAY['OWNER_ADMIN','STORES_IN_CHARGE','STORES_OPERATOR','STORES_CHECKER','QC_INSPECTOR','PROCUREMENT','INVENTORY_AUDITOR','VIEWER'] OR period->'modulePermissions' ? 'module.ITEMS.read'),false)
 INTO owner_allowed,read_allowed
 FROM jsonb_array_elements(ctx->'assignments') a CROSS JOIN LATERAL jsonb_array_elements(a->'periods') period
 WHERE a->'scope'->>'legalEntityId'=e AND a->'scope'->>'siteId'=s AND a->'scope'->>'warehouseId'=w
 AND (period->>'from')::timestamptz<=clock_timestamp() AND (period->>'to' IS NULL OR (period->>'to')::timestamptz>clock_timestamp());
 IF NOT read_allowed OR jsonb_typeof(p) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'HF102_ACCESS_DENIED' USING ERRCODE='42501'; END IF;
 action:=p->>'action';
 IF action IN('ISSUE_LABEL','REPRINT','REVOKE','CAPTURE') THEN
  IF NOT owner_allowed OR current_setting('transaction_isolation')<>'serializable' THEN RAISE EXCEPTION 'HF102_WRITE_DENIED' USING ERRCODE='42501'; END IF;
  PERFORM pg_advisory_xact_lock(1212568624,102);
 END IF;
 IF action='ISSUE_LABEL' THEN
  k:=p->>'kind';reason:=p->>'reason';ev:=p->>'evidenceSha256';
  IF reason IS NULL OR ev IS NULL OR length(btrim(reason)) NOT BETWEEN 8 AND 500 THEN RAISE EXCEPTION 'HF102_EVIDENCE_REQUIRED'; END IF;
  identity_result:=hft_qr_media.canonical_identity_v1(e,s,w,k,p->'identity');
  INSERT INTO hft_qr_media.label(alias,legal_entity_id,site_id,warehouse_id,kind,identity,issued_by,evidence_sha256)
   VALUES(NULLIF(p->>'alias',''),e,s,w,k,p->'identity',subject,ev) RETURNING * INTO labelrow;
  INSERT INTO hft_qr_media.label_event(code,action,actor_subject,reason) VALUES(labelrow.code,'ISSUE',subject,btrim(reason));
 ELSIF action IN('RESOLVE','REPRINT','REVOKE') THEN
  code_value:=p->>'code';
  IF code_value IS NULL OR length(code_value) NOT BETWEEN 1 AND 128 THEN RAISE EXCEPTION 'HF102_CODE_DENIED'; END IF;
  SELECT * INTO labelrow FROM hft_qr_media.label l WHERE (l.code=code_value OR l.alias=code_value)
    AND l.legal_entity_id=e AND l.site_id=s AND l.warehouse_id=w;
  IF NOT FOUND OR EXISTS(SELECT 1 FROM hft_qr_media.label_event x WHERE x.code=labelrow.code AND x.action='REVOKE') THEN RAISE EXCEPTION 'HF102_LABEL_UNKNOWN_OR_REVOKED'; END IF;
  IF action<>'REVOKE' THEN identity_result:=hft_qr_media.canonical_identity_v1(e,s,w,labelrow.kind,labelrow.identity); END IF;
  IF action<>'RESOLVE' THEN
   reason:=p->>'reason';IF reason IS NULL OR length(btrim(reason)) NOT BETWEEN 8 AND 500 THEN RAISE EXCEPTION 'HF102_REASON_REQUIRED'; END IF;
   INSERT INTO hft_qr_media.label_event(code,action,actor_subject,reason) VALUES(labelrow.code,action,subject,btrim(reason));
  END IF;
 ELSIF action='CAPTURE' THEN
  item:=p->>'itemCode';ver:=p->>'productVersion';angle:=p->>'photoRole';ev:=p->>'rightsEvidenceSha256';
  IF NOT EXISTS(SELECT 1 FROM hft.item_version_catalog WHERE legal_entity_id=e AND item_code=item AND version_code=ver) THEN RAISE EXCEPTION 'HF102_VERSION_UNAVAILABLE'; END IF;
  IF p->>'expectedPreviousId' IS NULL THEN RAISE EXCEPTION 'HF102_EXPECTED_CAPTURE_REQUIRED'; END IF;
  previous_id:=NULLIF(p->>'expectedPreviousId','')::uuid;
  SELECT c.capture_id INTO head_id FROM hft_qr_media.photo_capture c WHERE c.legal_entity_id=e AND c.site_id=s AND c.warehouse_id=w AND c.item_code=item AND c.version_code=ver AND c.photo_role=angle
   AND NOT EXISTS(SELECT 1 FROM hft_qr_media.photo_capture next WHERE next.previous_capture_id=c.capture_id);
  IF head_id IS DISTINCT FROM previous_id THEN RAISE EXCEPTION 'HF102_CAPTURE_REVISION_CONFLICT'; END IF;
  IF p->>'imageBase64' IS NULL OR length(p->>'imageBase64')>1398104 THEN RAISE EXCEPTION 'HF102_PHOTO_SIZE_DENIED'; END IF;
  bytes:=decode(p->>'imageBase64','base64');mime:=p->>'mimeType';width_value:=(p->>'width')::int;height_value:=(p->>'height')::int;
  -- Byte integrity is enforced in the table; the server also validates actual
  -- encoded dimensions. These are PENDING captures, not approved photos.
  IF mime IS NULL OR NOT (CASE mime WHEN 'image/png' THEN substring(bytes from 1 for 8)=decode('89504e470d0a1a0a','hex') WHEN 'image/jpeg' THEN substring(bytes from 1 for 2)=decode('ffd8','hex') WHEN 'image/webp' THEN substring(bytes from 1 for 4)=convert_to('RIFF','UTF8') AND substring(bytes from 9 for 4)=convert_to('WEBP','UTF8') ELSE false END) THEN RAISE EXCEPTION 'HF102_PHOTO_MAGIC_DENIED'; END IF;
  INSERT INTO hft_qr_media.photo_capture(legal_entity_id,site_id,warehouse_id,item_code,version_code,photo_role,previous_capture_id,content_sha256,mime_type,width,height,image_bytes,rights_evidence_sha256,captured_by)
   VALUES(e,s,w,item,ver,angle,previous_id,p->>'sha256',mime,width_value,height_value,bytes,ev,subject) RETURNING * INTO capture;
  RETURN jsonb_build_object('state','PENDING_CAPTURE_SAVED','captureId',capture.capture_id,'itemCode',item,'productVersion',ver,'photoRole',angle,'sha256',capture.content_sha256,'previousCaptureId',capture.previous_capture_id,'stockChanged',false);
 ELSIF action='PHOTO_READ' THEN
  IF NOT owner_allowed THEN RAISE EXCEPTION 'HF102_CAPTURE_READ_DENIED' USING ERRCODE='42501'; END IF;
  SELECT * INTO capture FROM hft_qr_media.photo_capture c WHERE c.capture_id::text=p->>'captureId' AND c.legal_entity_id=e AND c.site_id=s AND c.warehouse_id=w AND c.item_code=p->>'itemCode' AND c.version_code=p->>'productVersion';
  IF NOT FOUND THEN RAISE EXCEPTION 'HF102_CAPTURE_UNAVAILABLE'; END IF;
  RETURN jsonb_build_object('state','PENDING_CAPTURE_READ','captureId',capture.capture_id,'itemCode',capture.item_code,'productVersion',capture.version_code,'photoRole',capture.photo_role,'sha256',capture.content_sha256,'mimeType',capture.mime_type,'width',capture.width,'height',capture.height,'imageBase64',replace(encode(capture.image_bytes,'base64'),E'\n',''),'previousCaptureId',capture.previous_capture_id,'stockChanged',false);
 ELSIF action='PHOTO_CENSUS' THEN
  IF NOT owner_allowed THEN RAISE EXCEPTION 'HF102_CAPTURE_READ_DENIED' USING ERRCODE='42501'; END IF;
  item:=p->>'itemCode';
  SELECT COALESCE(jsonb_agg(jsonb_build_object('productVersion',v.version_code,'versionState',v.state,'approvedPrimaryCount',cov.approved_primary_count,'pendingCaptures',COALESCE((SELECT jsonb_agg(jsonb_build_object('captureId',c.capture_id,'photoRole',c.photo_role,'sha256',c.content_sha256,'previousCaptureId',c.previous_capture_id) ORDER BY c.captured_at,c.capture_id) FROM hft_qr_media.photo_capture c WHERE c.legal_entity_id=e AND c.site_id=s AND c.warehouse_id=w AND c.item_code=item AND c.version_code=v.version_code),'[]'::jsonb)) ORDER BY v.version_code),'[]'::jsonb)
  INTO identity_result FROM hft.item_version_catalog v JOIN hft.item_version_photo_coverage_v1 cov USING(legal_entity_id,item_code,version_code) WHERE v.legal_entity_id=e AND v.item_code=item;
  RETURN jsonb_build_object('state','PHOTO_CENSUS','itemCode',item,'versions',identity_result,'stockChanged',false);
 ELSE RAISE EXCEPTION 'HF102_ACTION_DENIED';
 END IF;
 RETURN jsonb_build_object('state',CASE action WHEN 'ISSUE_LABEL' THEN 'LABEL_ISSUED' WHEN 'REPRINT' THEN 'LABEL_REPRINTED' WHEN 'REVOKE' THEN 'LABEL_REVOKED' ELSE 'LABEL_RESOLVED' END,'code',labelrow.code,'kind',labelrow.kind,'legalEntityId',e,'siteId',s,'warehouseId',w,'fields',identity_result,'stockChanged',false);
END $fn$;
REVOKE ALL ON ALL TABLES IN SCHEMA hft_qr_media FROM PUBLIC;
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA hft_qr_media FROM PUBLIC;
-- No runtime grants here. Approved photo publication/replacement remains a
-- separate explicit decision: a capture is not a verified primary asset.
COMMIT;
 OR ev=repeat('0',64) OR reason IS NULL OR length(btrim(reason)) NOT BETWEEN 8 AND 500 THEN RAISE EXCEPTION 'HF102_PUBLICATION_EVIDENCE_REQUIRED'; END IF;
  SELECT * INTO capture FROM hft_qr_media.photo_capture c WHERE c.capture_id::text=p->>'captureId' AND c.legal_entity_id=e AND c.site_id=s AND c.warehouse_id=w AND c.item_code=item AND c.version_code=ver AND c.photo_role='PRIMARY';
  IF NOT FOUND OR EXISTS(SELECT 1 FROM hft_qr_media.photo_capture next WHERE next.previous_capture_id=capture.capture_id)
   OR EXISTS(SELECT 1 FROM hft_qr_media.photo_publication x WHERE x.capture_id=capture.capture_id)
   THEN RAISE EXCEPTION 'HF102_CURRENT_UNPUBLISHED_CAPTURE_REQUIRED'; END IF;
  SELECT media_id INTO primary_id FROM hft.item_version_current_primary WHERE legal_entity_id=e AND item_code=item AND version_code=ver;
  IF primary_id IS DISTINCT FROM NULLIF(p->>'expectedPrimaryId','')::uuid THEN RAISE EXCEPTION 'HF102_PRIMARY_REVISION_CONFLICT'; END IF;
  IF primary_id IS NOT NULL THEN
   INSERT INTO hft.item_version_photo_link_revocation(legal_entity_id,item_code,version_code,media_id,revoked_by,reason,decision_evidence_sha256)
   VALUES(e,item,ver,primary_id,subject,btrim(reason),ev);
  END IF;
  INSERT INTO hft.item_photo_asset(legal_entity_id,item_code,captured_version_code,media_id,sha256,mime_type,byte_size,width,height,storage_key,source,rights_evidence_sha256,review_state,verified_by,verified_at)
   VALUES(e,item,ver,capture.capture_id,capture.content_sha256,capture.mime_type,octet_length(capture.image_bytes),capture.width,capture.height,'hft-item-media/'||capture.capture_id::text,'HFT_CAPTURE',capture.rights_evidence_sha256,'APPROVED',subject,clock_timestamp());
  INSERT INTO hft.item_version_photo_link(legal_entity_id,item_code,version_code,media_id,photo_role,linked_by)
   VALUES(e,item,ver,capture.capture_id,'PRIMARY',subject);
  INSERT INTO hft_qr_media.photo_publication(capture_id,previous_primary_id,approved_by,approval_evidence_sha256,reason)
   VALUES(capture.capture_id,primary_id,subject,ev,btrim(reason));
  IF NOT EXISTS(SELECT 1 FROM hft.item_version_current_primary WHERE legal_entity_id=e AND item_code=item AND version_code=ver AND media_id=capture.capture_id)
   OR NOT EXISTS(SELECT 1 FROM hft.item_version_photo_coverage_v1 WHERE legal_entity_id=e AND item_code=item AND version_code=ver AND approved_primary_count=1)
   THEN RAISE EXCEPTION 'HF102_PUBLICATION_READBACK_DENIED'; END IF;
  RETURN jsonb_build_object('state','PRIMARY_PUBLISHED','mediaId',capture.capture_id,'itemCode',item,'productVersion',ver,'sha256',capture.content_sha256,'previousPrimaryId',primary_id,'stockChanged',false);
 ELSIF action='PHOTO_APPROVED' THEN
  SELECT c.* INTO capture FROM hft_qr_media.photo_capture c
   JOIN hft_qr_media.photo_publication p1 USING(capture_id)
   JOIN hft.item_version_current_primary cp ON (cp.legal_entity_id,cp.item_code,cp.version_code,cp.media_id)=(c.legal_entity_id,c.item_code,c.version_code,c.capture_id)
   JOIN hft.item_photo_asset a ON (a.legal_entity_id,a.item_code,a.captured_version_code,a.media_id)=(cp.legal_entity_id,cp.item_code,cp.version_code,cp.media_id)
   WHERE c.legal_entity_id=e AND c.item_code=p->>'itemCode' AND c.version_code=p->>'productVersion'
   AND c.capture_id::text=p->>'mediaId' AND a.review_state='APPROVED' AND a.sha256=c.content_sha256 AND a.mime_type=c.mime_type AND a.byte_size=octet_length(c.image_bytes) AND a.width=c.width AND a.height=c.height;
  IF NOT FOUND THEN RAISE EXCEPTION 'HF102_APPROVED_PHOTO_UNAVAILABLE'; END IF;
  RETURN jsonb_build_object('state','APPROVED_PHOTO_READ','mediaId',capture.capture_id,'itemCode',capture.item_code,'productVersion',capture.version_code,'sha256',capture.content_sha256,'mimeType',capture.mime_type,'width',capture.width,'height',capture.height,'imageBase64',replace(encode(capture.image_bytes,'base64'),E'\n',''),'stockChanged',false);
 ELSIF action='PHOTO_READ' THEN
  IF NOT owner_allowed THEN RAISE EXCEPTION 'HF102_CAPTURE_READ_DENIED' USING ERRCODE='42501'; END IF;
  SELECT * INTO capture FROM hft_qr_media.photo_capture c WHERE c.capture_id::text=p->>'captureId' AND c.legal_entity_id=e AND c.site_id=s AND c.warehouse_id=w AND c.item_code=p->>'itemCode' AND c.version_code=p->>'productVersion';
  IF NOT FOUND THEN RAISE EXCEPTION 'HF102_CAPTURE_UNAVAILABLE'; END IF;
  RETURN jsonb_build_object('state','PENDING_CAPTURE_READ','captureId',capture.capture_id,'itemCode',capture.item_code,'productVersion',capture.version_code,'photoRole',capture.photo_role,'sha256',capture.content_sha256,'mimeType',capture.mime_type,'width',capture.width,'height',capture.height,'imageBase64',replace(encode(capture.image_bytes,'base64'),E'\n',''),'previousCaptureId',capture.previous_capture_id,'stockChanged',false);
 ELSIF action='PHOTO_CENSUS' THEN
  IF NOT owner_allowed THEN RAISE EXCEPTION 'HF102_CAPTURE_READ_DENIED' USING ERRCODE='42501'; END IF;
  item:=p->>'itemCode';
  SELECT COALESCE(jsonb_agg(jsonb_build_object('productVersion',v.version_code,'versionState',v.state,'approvedPrimaryCount',cov.approved_primary_count,'pendingCaptures',COALESCE((SELECT jsonb_agg(jsonb_build_object('captureId',c.capture_id,'photoRole',c.photo_role,'sha256',c.content_sha256,'previousCaptureId',c.previous_capture_id) ORDER BY c.captured_at,c.capture_id) FROM hft_qr_media.photo_capture c WHERE c.legal_entity_id=e AND c.site_id=s AND c.warehouse_id=w AND c.item_code=item AND c.version_code=v.version_code),'[]'::jsonb)) ORDER BY v.version_code),'[]'::jsonb)
  INTO identity_result FROM hft.item_version_catalog v JOIN hft.item_version_photo_coverage_v1 cov USING(legal_entity_id,item_code,version_code) WHERE v.legal_entity_id=e AND v.item_code=item;
  RETURN jsonb_build_object('state','PHOTO_CENSUS','itemCode',item,'versions',identity_result,'stockChanged',false);
 ELSE RAISE EXCEPTION 'HF102_ACTION_DENIED';
 END IF;
 RETURN jsonb_build_object('state',CASE action WHEN 'ISSUE_LABEL' THEN 'LABEL_ISSUED' WHEN 'REPRINT' THEN 'LABEL_REPRINTED' WHEN 'REVOKE' THEN 'LABEL_REVOKED' ELSE 'LABEL_RESOLVED' END,'code',labelrow.code,'kind',labelrow.kind,'legalEntityId',e,'siteId',s,'warehouseId',w,'fields',identity_result,'stockChanged',false);
END $fn$;
REVOKE ALL ON ALL TABLES IN SCHEMA hft_qr_media FROM PUBLIC;
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA hft_qr_media FROM PUBLIC;
-- No runtime grants here. Approved photo publication/replacement remains a
-- separate explicit decision: a capture is not a verified primary asset.
COMMIT;
 AND approval_evidence_sha256<>repeat('0',64)),
 reason text NOT NULL CHECK(length(btrim(reason)) BETWEEN 8 AND 500),
 approved_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
CREATE FUNCTION hft_qr_media.deny_change_v1() RETURNS trigger LANGUAGE plpgsql
 SET search_path=pg_catalog,pg_temp AS $fn$
BEGIN RAISE EXCEPTION 'HF102_IMMUTABLE_EVIDENCE'; END $fn$;
DO $triggers$ DECLARE t text; BEGIN
 FOREACH t IN ARRAY ARRAY['label','label_event','photo_capture'] LOOP
  EXECUTE format('CREATE TRIGGER immutable_evidence BEFORE UPDATE OR DELETE OR TRUNCATE ON hft_qr_media.%I FOR EACH STATEMENT EXECUTE FUNCTION hft_qr_media.deny_change_v1()',t);
  EXECUTE format('ALTER TABLE hft_qr_media.%I ENABLE ALWAYS TRIGGER immutable_evidence',t);
 END LOOP;
END $triggers$;

-- Re-resolve from the actual canonical record at issuance AND use. Never
-- resolve a browser-supplied identity as an authorized label, or derive quantity.
CREATE FUNCTION hft_qr_media.canonical_identity_v1(e text,s text,w text,k text,v jsonb)
 RETURNS jsonb LANGUAGE plpgsql STABLE SET search_path=pg_catalog,pg_temp AS $fn$
DECLARE result jsonb; item text; ver text; obj text; tr text;
BEGIN
 IF jsonb_typeof(v) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'HF102_IDENTITY_DENIED'; END IF;
 IF k IN('ITEM','SERIAL','BATCH') THEN
  item:=v->>'itemCode';ver:=v->>'productVersion';
  IF v IS DISTINCT FROM (CASE k WHEN 'ITEM' THEN jsonb_build_object('itemCode',item,'productVersion',ver)
    WHEN 'SERIAL' THEN jsonb_build_object('itemCode',item,'productVersion',ver,'serialNo',v->>'serialNo')
    ELSE jsonb_build_object('itemCode',item,'productVersion',ver,'batchNo',v->>'batchNo') END)
    OR item IS NULL OR ver IS NULL THEN RAISE EXCEPTION 'HF102_IDENTITY_DENIED'; END IF;
  SELECT jsonb_build_object('itemCode',i.item_code,'productVersion',p.version_code,'uom',i.uom,'controlType',i.control_type)
   INTO result FROM hft.item i JOIN hft.item_version_catalog p USING(legal_entity_id,item_code)
   WHERE i.legal_entity_id=e AND i.item_code=item AND i.active AND p.version_code=ver AND p.state='ACTIVE';
  IF result IS NULL THEN RAISE EXCEPTION 'HF102_CANONICAL_IDENTITY_UNAVAILABLE'; END IF;
  IF k='SERIAL' THEN
   tr:=v->>'serialNo';
   IF result->>'controlType'<>'SERIAL' OR tr IS NULL OR tr='' OR NOT EXISTS(SELECT 1 FROM pg_attribute WHERE attrelid='hft.serial_registry'::regclass AND attname='product_version_code' AND NOT attisdropped) THEN RAISE EXCEPTION 'HF102_VERSIONED_TRACEABILITY_NOT_ADMITTED'; END IF;
   IF NOT EXISTS(SELECT 1 FROM hft.serial_registry x WHERE x.legal_entity_id=e AND x.warehouse_id=w AND x.item_code=item AND x.product_version_code=ver AND x.serial_no=tr) THEN RAISE EXCEPTION 'HF102_CANONICAL_IDENTITY_UNAVAILABLE'; END IF;
   result:=result||jsonb_build_object('serialNo',tr);
  ELSIF k='BATCH' THEN
   tr:=v->>'batchNo';
   IF result->>'controlType'<>'BATCH' OR tr IS NULL OR tr='' OR NOT EXISTS(SELECT 1 FROM pg_attribute WHERE attrelid='hft.stock_account'::regclass AND attname='product_version_code' AND NOT attisdropped) THEN RAISE EXCEPTION 'HF102_VERSIONED_TRACEABILITY_NOT_ADMITTED'; END IF;
   IF NOT EXISTS(SELECT 1 FROM hft.stock_account x WHERE x.legal_entity_id=e AND x.warehouse_id=w AND x.site_id=s AND x.item_code=item AND x.product_version_code=ver AND x.batch_key=tr) THEN RAISE EXCEPTION 'HF102_CANONICAL_IDENTITY_UNAVAILABLE'; END IF;
   result:=result||jsonb_build_object('batchNo',tr);
  END IF;
 ELSE
  obj:=v->>'id';
  IF obj IS NULL OR obj='' OR v IS DISTINCT FROM jsonb_build_object('id',obj) THEN RAISE EXCEPTION 'HF102_IDENTITY_DENIED'; END IF;
  CASE k
   WHEN 'LOCATION' THEN
    SELECT jsonb_build_object('locationId',l.location_id,'leaf',NOT EXISTS(SELECT 1 FROM hft.location c WHERE c.legal_entity_id=e AND c.warehouse_id=w AND c.parent_location_id=l.location_id))
     INTO result FROM hft.location l WHERE l.legal_entity_id=e AND l.warehouse_id=w AND l.location_id=obj AND l.active;
   WHEN 'SUPPLIER' THEN SELECT jsonb_build_object('supplierId',x.supplier_id) INTO result FROM hft.supplier x WHERE x.legal_entity_id=e AND x.supplier_id=obj AND x.active;
   WHEN 'EMPLOYEE' THEN SELECT jsonb_build_object('employeeId',x.employee_id) INTO result FROM hft.employee x WHERE x.legal_entity_id=e AND x.site_id=s AND x.employee_id=obj AND x.active;
   WHEN 'INVOICE' THEN SELECT jsonb_build_object('supplierId',x.supplier_id,'invoiceNumber',x.invoice_key) INTO result FROM hft.supplier_invoice x JOIN hft.supplier p USING(legal_entity_id,supplier_id) WHERE x.legal_entity_id=e AND x.id::text=obj AND x.status='VERIFIED' AND p.active;
   WHEN 'GRN' THEN SELECT jsonb_build_object('grnId',x.id::text,'supplierId',x.supplier_id,'invoiceNumber',x.invoice_key) INTO result FROM hft.grn x JOIN hft.supplier p USING(legal_entity_id,supplier_id) WHERE x.legal_entity_id=e AND x.warehouse_id=w AND x.id::text=obj AND x.status<>'CANCELLED' AND p.active;
   WHEN 'QC' THEN SELECT jsonb_build_object('grnId',g.id::text,'receiptKey',x.receipt_key) INTO result FROM hft.grn_partial_receipt x JOIN hft.grn g ON g.id=x.grn_id WHERE g.legal_entity_id=e AND g.warehouse_id=w AND x.id::text=obj AND g.status<>'CANCELLED';
   WHEN 'ISSUE' THEN SELECT jsonb_build_object('issueDocumentId',x.id::text,'employeeId',x.employee_id) INTO result FROM hft.material_issue x WHERE x.legal_entity_id=e AND x.warehouse_id=w AND x.id::text=obj AND x.status<>'CANCELLED';
   WHEN 'RETURN' THEN SELECT jsonb_build_object('returnDocumentId',x.id::text,'employeeId',g.employee_id) INTO result FROM hft.material_return x JOIN hft.material_issue g ON g.id=x.issue_id WHERE g.legal_entity_id=e AND g.warehouse_id=w AND x.id::text=obj AND x.status<>'REJECTED' AND g.status<>'CANCELLED';
   WHEN 'COUNT' THEN SELECT jsonb_build_object('sessionId',x.id::text,'stockEpoch',x.stock_epoch) INTO result FROM hft.opening_count_session x WHERE x.legal_entity_id=e AND x.warehouse_id=w AND x.id::text=obj AND x.status NOT IN('REJECTED','POSTED');
   WHEN 'TRANSFER' THEN
    IF to_regclass('hft.ops_a2_transfer_document') IS NULL THEN RAISE EXCEPTION 'HF102_TRANSFER_SOURCE_NOT_ADMITTED'; END IF;
    SELECT jsonb_build_object('transferDocumentId',x.id::text,'itemCode',x.item_code,'productVersion',x.product_version_code,'sourceLeafId',x.source_leaf,'destinationLeafId',x.destination_leaf)
     INTO result FROM hft.ops_a2_transfer_document x WHERE x.legal_entity_id=e AND x.site_id=s AND x.warehouse_id=w AND x.id::text=obj AND x.status NOT IN('CANCELLED','MOVED');
   ELSE RAISE EXCEPTION 'HF102_KIND_NOT_SUPPORTED';
  END CASE;
 END IF;
 IF result IS NULL THEN RAISE EXCEPTION 'HF102_CANONICAL_IDENTITY_UNAVAILABLE'; END IF;
 RETURN result;
END $fn$;

CREATE FUNCTION hft_qr_media.dispatch_v1(e text,employee text,subject text,person text,login_version bigint,employee_version bigint,s text,w text,p jsonb)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER VOLATILE SET search_path=pg_catalog,pg_temp AS $fn$
DECLARE ctx jsonb; owner_allowed boolean; read_allowed boolean; action text; k text; code_value text; labelrow hft_qr_media.label%ROWTYPE; identity_result jsonb; reason text; ev text;
 item text; ver text; angle text; previous_id uuid; head_id uuid; capture hft_qr_media.photo_capture%ROWTYPE; bytes bytea; mime text; width_value int; height_value int;
BEGIN
 ctx:=hft_employee_login.employee_login_context_v1(e,employee,subject,person,login_version,employee_version);
 IF ctx->>'siteId' IS DISTINCT FROM s OR NOT EXISTS(SELECT 1 FROM hft_app_roles.scope_lock WHERE legal_entity_id=e AND site_id=s AND warehouse_id=w)
 OR NOT EXISTS(SELECT 1 FROM hft.warehouse WHERE legal_entity_id=e AND warehouse_id=w AND site_id=s AND active) THEN RAISE EXCEPTION 'HF102_SCOPE_DENIED' USING ERRCODE='42501'; END IF;
 SELECT COALESCE(bool_or(period->'roles' @> '["OWNER_ADMIN"]'::jsonb),false),
 COALESCE(bool_or(period->'roles' ?| ARRAY['OWNER_ADMIN','STORES_IN_CHARGE','STORES_OPERATOR','STORES_CHECKER','QC_INSPECTOR','PROCUREMENT','INVENTORY_AUDITOR','VIEWER'] OR period->'modulePermissions' ? 'module.ITEMS.read'),false)
 INTO owner_allowed,read_allowed
 FROM jsonb_array_elements(ctx->'assignments') a CROSS JOIN LATERAL jsonb_array_elements(a->'periods') period
 WHERE a->'scope'->>'legalEntityId'=e AND a->'scope'->>'siteId'=s AND a->'scope'->>'warehouseId'=w
 AND (period->>'from')::timestamptz<=clock_timestamp() AND (period->>'to' IS NULL OR (period->>'to')::timestamptz>clock_timestamp());
 IF NOT read_allowed OR jsonb_typeof(p) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'HF102_ACCESS_DENIED' USING ERRCODE='42501'; END IF;
 action:=p->>'action';
 IF action IN('ISSUE_LABEL','REPRINT','REVOKE','CAPTURE') THEN
  IF NOT owner_allowed OR current_setting('transaction_isolation')<>'serializable' THEN RAISE EXCEPTION 'HF102_WRITE_DENIED' USING ERRCODE='42501'; END IF;
  PERFORM pg_advisory_xact_lock(1212568624,102);
 END IF;
 IF action='ISSUE_LABEL' THEN
  k:=p->>'kind';reason:=p->>'reason';ev:=p->>'evidenceSha256';
  IF reason IS NULL OR ev IS NULL OR length(btrim(reason)) NOT BETWEEN 8 AND 500 THEN RAISE EXCEPTION 'HF102_EVIDENCE_REQUIRED'; END IF;
  identity_result:=hft_qr_media.canonical_identity_v1(e,s,w,k,p->'identity');
  INSERT INTO hft_qr_media.label(alias,legal_entity_id,site_id,warehouse_id,kind,identity,issued_by,evidence_sha256)
   VALUES(NULLIF(p->>'alias',''),e,s,w,k,p->'identity',subject,ev) RETURNING * INTO labelrow;
  INSERT INTO hft_qr_media.label_event(code,action,actor_subject,reason) VALUES(labelrow.code,'ISSUE',subject,btrim(reason));
 ELSIF action IN('RESOLVE','REPRINT','REVOKE') THEN
  code_value:=p->>'code';
  IF code_value IS NULL OR length(code_value) NOT BETWEEN 1 AND 128 THEN RAISE EXCEPTION 'HF102_CODE_DENIED'; END IF;
  SELECT * INTO labelrow FROM hft_qr_media.label l WHERE (l.code=code_value OR l.alias=code_value)
    AND l.legal_entity_id=e AND l.site_id=s AND l.warehouse_id=w;
  IF NOT FOUND OR EXISTS(SELECT 1 FROM hft_qr_media.label_event x WHERE x.code=labelrow.code AND x.action='REVOKE') THEN RAISE EXCEPTION 'HF102_LABEL_UNKNOWN_OR_REVOKED'; END IF;
  IF action<>'REVOKE' THEN identity_result:=hft_qr_media.canonical_identity_v1(e,s,w,labelrow.kind,labelrow.identity); END IF;
  IF action<>'RESOLVE' THEN
   reason:=p->>'reason';IF reason IS NULL OR length(btrim(reason)) NOT BETWEEN 8 AND 500 THEN RAISE EXCEPTION 'HF102_REASON_REQUIRED'; END IF;
   INSERT INTO hft_qr_media.label_event(code,action,actor_subject,reason) VALUES(labelrow.code,action,subject,btrim(reason));
  END IF;
 ELSIF action='CAPTURE' THEN
  item:=p->>'itemCode';ver:=p->>'productVersion';angle:=p->>'photoRole';ev:=p->>'rightsEvidenceSha256';
  IF NOT EXISTS(SELECT 1 FROM hft.item_version_catalog WHERE legal_entity_id=e AND item_code=item AND version_code=ver) THEN RAISE EXCEPTION 'HF102_VERSION_UNAVAILABLE'; END IF;
  IF p->>'expectedPreviousId' IS NULL THEN RAISE EXCEPTION 'HF102_EXPECTED_CAPTURE_REQUIRED'; END IF;
  previous_id:=NULLIF(p->>'expectedPreviousId','')::uuid;
  SELECT c.capture_id INTO head_id FROM hft_qr_media.photo_capture c WHERE c.legal_entity_id=e AND c.site_id=s AND c.warehouse_id=w AND c.item_code=item AND c.version_code=ver AND c.photo_role=angle
   AND NOT EXISTS(SELECT 1 FROM hft_qr_media.photo_capture next WHERE next.previous_capture_id=c.capture_id);
  IF head_id IS DISTINCT FROM previous_id THEN RAISE EXCEPTION 'HF102_CAPTURE_REVISION_CONFLICT'; END IF;
  IF p->>'imageBase64' IS NULL OR length(p->>'imageBase64')>1398104 THEN RAISE EXCEPTION 'HF102_PHOTO_SIZE_DENIED'; END IF;
  bytes:=decode(p->>'imageBase64','base64');mime:=p->>'mimeType';width_value:=(p->>'width')::int;height_value:=(p->>'height')::int;
  -- Byte integrity is enforced in the table; the server also validates actual
  -- encoded dimensions. These are PENDING captures, not approved photos.
  IF mime IS NULL OR NOT (CASE mime WHEN 'image/png' THEN substring(bytes from 1 for 8)=decode('89504e470d0a1a0a','hex') WHEN 'image/jpeg' THEN substring(bytes from 1 for 2)=decode('ffd8','hex') WHEN 'image/webp' THEN substring(bytes from 1 for 4)=convert_to('RIFF','UTF8') AND substring(bytes from 9 for 4)=convert_to('WEBP','UTF8') ELSE false END) THEN RAISE EXCEPTION 'HF102_PHOTO_MAGIC_DENIED'; END IF;
  INSERT INTO hft_qr_media.photo_capture(legal_entity_id,site_id,warehouse_id,item_code,version_code,photo_role,previous_capture_id,content_sha256,mime_type,width,height,image_bytes,rights_evidence_sha256,captured_by)
   VALUES(e,s,w,item,ver,angle,previous_id,p->>'sha256',mime,width_value,height_value,bytes,ev,subject) RETURNING * INTO capture;
  RETURN jsonb_build_object('state','PENDING_CAPTURE_SAVED','captureId',capture.capture_id,'itemCode',item,'productVersion',ver,'photoRole',angle,'sha256',capture.content_sha256,'previousCaptureId',capture.previous_capture_id,'stockChanged',false);
 ELSIF action='PHOTO_READ' THEN
  IF NOT owner_allowed THEN RAISE EXCEPTION 'HF102_CAPTURE_READ_DENIED' USING ERRCODE='42501'; END IF;
  SELECT * INTO capture FROM hft_qr_media.photo_capture c WHERE c.capture_id::text=p->>'captureId' AND c.legal_entity_id=e AND c.site_id=s AND c.warehouse_id=w AND c.item_code=p->>'itemCode' AND c.version_code=p->>'productVersion';
  IF NOT FOUND THEN RAISE EXCEPTION 'HF102_CAPTURE_UNAVAILABLE'; END IF;
  RETURN jsonb_build_object('state','PENDING_CAPTURE_READ','captureId',capture.capture_id,'itemCode',capture.item_code,'productVersion',capture.version_code,'photoRole',capture.photo_role,'sha256',capture.content_sha256,'mimeType',capture.mime_type,'width',capture.width,'height',capture.height,'imageBase64',replace(encode(capture.image_bytes,'base64'),E'\n',''),'previousCaptureId',capture.previous_capture_id,'stockChanged',false);
 ELSIF action='PHOTO_CENSUS' THEN
  IF NOT owner_allowed THEN RAISE EXCEPTION 'HF102_CAPTURE_READ_DENIED' USING ERRCODE='42501'; END IF;
  item:=p->>'itemCode';
  SELECT COALESCE(jsonb_agg(jsonb_build_object('productVersion',v.version_code,'versionState',v.state,'approvedPrimaryCount',cov.approved_primary_count,'pendingCaptures',COALESCE((SELECT jsonb_agg(jsonb_build_object('captureId',c.capture_id,'photoRole',c.photo_role,'sha256',c.content_sha256,'previousCaptureId',c.previous_capture_id) ORDER BY c.captured_at,c.capture_id) FROM hft_qr_media.photo_capture c WHERE c.legal_entity_id=e AND c.site_id=s AND c.warehouse_id=w AND c.item_code=item AND c.version_code=v.version_code),'[]'::jsonb)) ORDER BY v.version_code),'[]'::jsonb)
  INTO identity_result FROM hft.item_version_catalog v JOIN hft.item_version_photo_coverage_v1 cov USING(legal_entity_id,item_code,version_code) WHERE v.legal_entity_id=e AND v.item_code=item;
  RETURN jsonb_build_object('state','PHOTO_CENSUS','itemCode',item,'versions',identity_result,'stockChanged',false);
 ELSE RAISE EXCEPTION 'HF102_ACTION_DENIED';
 END IF;
 RETURN jsonb_build_object('state',CASE action WHEN 'ISSUE_LABEL' THEN 'LABEL_ISSUED' WHEN 'REPRINT' THEN 'LABEL_REPRINTED' WHEN 'REVOKE' THEN 'LABEL_REVOKED' ELSE 'LABEL_RESOLVED' END,'code',labelrow.code,'kind',labelrow.kind,'legalEntityId',e,'siteId',s,'warehouseId',w,'fields',identity_result,'stockChanged',false);
END $fn$;
REVOKE ALL ON ALL TABLES IN SCHEMA hft_qr_media FROM PUBLIC;
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA hft_qr_media FROM PUBLIC;
-- No runtime grants here. Approved photo publication/replacement remains a
-- separate explicit decision: a capture is not a verified primary asset.
COMMIT;
