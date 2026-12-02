-- HF108 successive receipt batches and bounded unposted destination correction.
-- Guarded forward only, after exact HF107 and full approved P2 prerequisites.
BEGIN;
DO $STOP_HF108$ BEGIN RAISE EXCEPTION 'HF108_RECEIPT_EVOLUTION_NOT_ADMITTED'; END $STOP_HF108$;
DO $pins$ BEGIN
 IF (SELECT prosrc FROM pg_proc WHERE oid='hft.p2_bump_source_revision_v1()'::regprocedure) IS DISTINCT FROM $old0$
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
END $old0$ THEN RAISE EXCEPTION 'HF108_PREREQUISITE_BODY_DRIFT'; END IF;
 IF (SELECT prosrc FROM pg_proc WHERE oid='hft.p2_bump_unposted_receipt_revision_v1()'::regprocedure) IS DISTINCT FROM $old1$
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
END $old1$ THEN RAISE EXCEPTION 'HF108_PREREQUISITE_BODY_DRIFT'; END IF;
 IF (SELECT prosrc FROM pg_proc WHERE oid='hft.p2_bump_line_revision_v1()'::regprocedure) IS DISTINCT FROM $old2$
DECLARE parent_id uuid;
BEGIN
 IF TG_TABLE_NAME='grn_line' THEN
   IF TG_OP='UPDATE' AND (NEW.item_code,NEW.ordered_micro,NEW.invoice_id,NEW.invoice_line_id)
      IS NOT DISTINCT FROM (OLD.item_code,OLD.ordered_micro,OLD.invoice_id,OLD.invoice_line_id)
   THEN RETURN NULL; END IF;
   parent_id:=CASE WHEN TG_OP='DELETE' THEN OLD.grn_id ELSE NEW.grn_id END;
   UPDATE hft.grn SET authorization_revision=authorization_revision+1 WHERE id=parent_id;
 ELSIF TG_TABLE_NAME='material_issue_line' THEN
   IF TG_OP='UPDATE' AND
      (NEW.item_code,NEW.location_id,NEW.batch_no,NEW.serial_no,NEW.authorized_micro,NEW.source_action_key)
      IS NOT DISTINCT FROM
      (OLD.item_code,OLD.location_id,OLD.batch_no,OLD.serial_no,OLD.authorized_micro,OLD.source_action_key)
   THEN RETURN NULL; END IF;
   parent_id:=CASE WHEN TG_OP='DELETE' THEN OLD.issue_id ELSE NEW.issue_id END;
   UPDATE hft.material_issue SET authorization_revision=authorization_revision+1 WHERE id=parent_id;
 ELSIF TG_TABLE_NAME='material_return_line' THEN
   IF TG_OP='UPDATE' AND
      (NEW.item_code,NEW.location_id,NEW.batch_no,NEW.serial_no,NEW.authorized_micro,
       NEW.original_issue_command_id,NEW.source_action_key)
      IS NOT DISTINCT FROM
      (OLD.item_code,OLD.location_id,OLD.batch_no,OLD.serial_no,OLD.authorized_micro,
       OLD.original_issue_command_id,OLD.source_action_key)
   THEN RETURN NULL; END IF;
   parent_id:=CASE WHEN TG_OP='DELETE' THEN OLD.return_id ELSE NEW.return_id END;
   UPDATE hft.material_return SET authorization_revision=authorization_revision+1 WHERE id=parent_id;
 END IF;
 RETURN NULL;
END $old2$ THEN RAISE EXCEPTION 'HF108_PREREQUISITE_BODY_DRIFT'; END IF;
 IF (SELECT prosrc FROM pg_proc WHERE oid='hft.hf107_issue_receipt_source_v1(text,text,text,text,bigint,bigint,text,text,jsonb)'::regprocedure) IS DISTINCT FROM $old3$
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
END $old3$ THEN RAISE EXCEPTION 'HF108_PREREQUISITE_BODY_DRIFT'; END IF;
 IF (SELECT prosrc FROM pg_proc WHERE oid='hft_grn_workflow.receiving_v2(text,text,text,text,bigint,bigint,text,text,jsonb)'::regprocedure) IS DISTINCT FROM $old4$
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
END $old4$ THEN RAISE EXCEPTION 'HF108_PREREQUISITE_BODY_DRIFT'; END IF;
 IF (SELECT prosrc FROM pg_proc WHERE oid='hft_grn_workflow.receiving_v3(text,text,text,text,bigint,bigint,text,text,jsonb)'::regprocedure) IS DISTINCT FROM $old5$
BEGIN
 IF p->>'action' IN('ISSUE_RECEIPT_SOURCE','READ_RECEIPT_SOURCE') THEN
  RETURN hft.hf107_issue_receipt_source_v1(e,employee,subject,person,login_version,employee_version,s,w,p);
 END IF;
 IF p->>'requestId' IS NOT NULL AND EXISTS(SELECT 1 FROM hft_grn_workflow.receipt_issuance x WHERE x.request_id::text=p->>'requestId') THEN RAISE EXCEPTION 'HF107_REQUEST_CONFLICT'; END IF;
 RETURN hft_grn_workflow.receiving_v2(e,employee,subject,person,login_version,employee_version,s,w,p);
END $old5$ THEN RAISE EXCEPTION 'HF108_PREREQUISITE_BODY_DRIFT'; END IF;
END $pins$;
SET LOCAL ROLE hft_r1_grn_workflow_owner;
ALTER TABLE hft_grn_workflow.receipt_issuance DROP CONSTRAINT receipt_issuance_grn_id_key;
CREATE INDEX hf108_issuance_grn_revision ON hft_grn_workflow.receipt_issuance(grn_id,source_revision);
-- Existing receipt rows and earlier issuance evidence remain canonical.
-- Corrections only change destination of an unposted receipt. Quantity,
-- identity, QC evidence and the physical fragment cannot be rewritten.
CREATE TABLE hft_grn_workflow.receipt_correction_proposal(
 request_id uuid PRIMARY KEY,receipt_id uuid NOT NULL REFERENCES hft_grn_workflow.receipt_issuance_link(receipt_id),
 expected_revision bigint NOT NULL CHECK(expected_revision>0),
 before_sha256 text NOT NULL CHECK(before_sha256~'^[0-9a-f]{64}$'),
 before_leaf text NOT NULL,after_leaf text NOT NULL,
 actor_subject text NOT NULL,actor_employee text NOT NULL,actor_person text NOT NULL,
 evidence_sha256 text NOT NULL CHECK(evidence_sha256~'^[0-9a-f]{64}$'),
 reason text NOT NULL,payload_sha256 text NOT NULL,
 recorded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 CHECK(before_leaf<>after_leaf)
);
CREATE TABLE hft_grn_workflow.receipt_correction_decision(
 request_id uuid PRIMARY KEY,proposal_id uuid NOT NULL UNIQUE REFERENCES hft_grn_workflow.receipt_correction_proposal(request_id),
 receipt_id uuid NOT NULL REFERENCES hft_grn_workflow.receipt_issuance_link(receipt_id),
 source_revision bigint NOT NULL CHECK(source_revision>0),after_sha256 text NOT NULL CHECK(after_sha256~'^[0-9a-f]{64}$'),
 leaf_path text NOT NULL,actor_subject text NOT NULL,actor_employee text NOT NULL,actor_person text NOT NULL,
 evidence_sha256 text NOT NULL CHECK(evidence_sha256~'^[0-9a-f]{64}$'),reason text NOT NULL,payload_sha256 text NOT NULL,
 recorded_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
DO $immut$ DECLARE t text; BEGIN
 FOREACH t IN ARRAY ARRAY['receipt_correction_proposal','receipt_correction_decision'] LOOP
  EXECUTE format('CREATE TRIGGER immutable_evidence BEFORE UPDATE OR DELETE OR TRUNCATE ON hft_grn_workflow.%I FOR EACH STATEMENT EXECUTE FUNCTION hft_grn_workflow.deny_change_v1()',t);
  EXECUTE format('ALTER TABLE hft_grn_workflow.%I ENABLE ALWAYS TRIGGER immutable_evidence',t);
 END LOOP;
END $immut$;
REVOKE ALL ON hft_grn_workflow.receipt_correction_proposal,hft_grn_workflow.receipt_correction_decision FROM PUBLIC;
GRANT SELECT,INSERT ON hft_grn_workflow.receipt_correction_proposal,hft_grn_workflow.receipt_correction_decision TO hft_engineering;
RESET ROLE;
SET LOCAL ROLE hft_engineering;
CREATE OR REPLACE FUNCTION hft.p2_bump_source_revision_v1() RETURNS trigger
LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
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
END $$;
CREATE OR REPLACE FUNCTION hft.p2_bump_unposted_receipt_revision_v1()
RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
DECLARE source_grn uuid;
BEGIN
 IF TG_OP='UPDATE' THEN
  IF (NEW.id,NEW.grn_id,NEW.legal_entity_id,NEW.warehouse_id,NEW.line_no) IS DISTINCT FROM (OLD.id,OLD.grn_id,OLD.legal_entity_id,OLD.warehouse_id,OLD.line_no)
   THEN RAISE EXCEPTION 'HF108_RECEIPT_PARENT_OR_ID_IMMUTABLE'; END IF;
 END IF;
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
CREATE OR REPLACE FUNCTION hft.p2_bump_line_revision_v1() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE parent_id uuid;
BEGIN
 IF TG_TABLE_NAME='grn_line' THEN
   IF TG_OP='UPDATE' THEN
    IF NEW.grn_id IS DISTINCT FROM OLD.grn_id THEN RAISE EXCEPTION 'HF108_LINE_PARENT_IMMUTABLE'; END IF;
   END IF;
   IF TG_OP='UPDATE' AND (NEW.item_code,NEW.ordered_micro,NEW.invoice_id,NEW.invoice_line_id)
      IS NOT DISTINCT FROM (OLD.item_code,OLD.ordered_micro,OLD.invoice_id,OLD.invoice_line_id)
   THEN RETURN NULL; END IF;
   parent_id:=CASE WHEN TG_OP='DELETE' THEN OLD.grn_id ELSE NEW.grn_id END;
   UPDATE hft.grn SET authorization_revision=authorization_revision+1 WHERE id=parent_id;
 ELSIF TG_TABLE_NAME='material_issue_line' THEN
   IF TG_OP='UPDATE' THEN
    IF NEW.issue_id IS DISTINCT FROM OLD.issue_id THEN RAISE EXCEPTION 'HF108_LINE_PARENT_IMMUTABLE'; END IF;
   END IF;
   IF TG_OP='UPDATE' AND
      (NEW.item_code,NEW.location_id,NEW.batch_no,NEW.serial_no,NEW.authorized_micro,NEW.source_action_key,NEW.ops_a2_product_version_code)
      IS NOT DISTINCT FROM
      (OLD.item_code,OLD.location_id,OLD.batch_no,OLD.serial_no,OLD.authorized_micro,OLD.source_action_key,OLD.ops_a2_product_version_code)
   THEN RETURN NULL; END IF;
   parent_id:=CASE WHEN TG_OP='DELETE' THEN OLD.issue_id ELSE NEW.issue_id END;
   UPDATE hft.material_issue SET authorization_revision=authorization_revision+1 WHERE id=parent_id;
 ELSIF TG_TABLE_NAME='material_return_line' THEN
   IF TG_OP='UPDATE' THEN
    IF NEW.return_id IS DISTINCT FROM OLD.return_id THEN RAISE EXCEPTION 'HF108_LINE_PARENT_IMMUTABLE'; END IF;
   END IF;
   IF TG_OP='UPDATE' AND
      (NEW.item_code,NEW.location_id,NEW.batch_no,NEW.serial_no,NEW.authorized_micro,
       NEW.original_issue_command_id,NEW.source_action_key,NEW.ops_a2_product_version_code)
      IS NOT DISTINCT FROM
      (OLD.item_code,OLD.location_id,OLD.batch_no,OLD.serial_no,OLD.authorized_micro,
       OLD.original_issue_command_id,OLD.source_action_key,OLD.ops_a2_product_version_code)
   THEN RETURN NULL; END IF;
   parent_id:=CASE WHEN TG_OP='DELETE' THEN OLD.return_id ELSE NEW.return_id END;
   UPDATE hft.material_return SET authorization_revision=authorization_revision+1 WHERE id=parent_id;
 ELSE RAISE EXCEPTION 'HF108_UNKNOWN_LINE_TRIGGER'; END IF;
 RETURN NULL;
END $$;
REVOKE ALL ON FUNCTION hft.p2_bump_line_revision_v1() FROM PUBLIC;
CREATE FUNCTION hft.hf108_current_receipt_revision_v1(gid uuid) RETURNS bigint LANGUAGE sql STABLE SET search_path=pg_catalog,pg_temp AS $fn$
 SELECT max(revision) FROM (
  SELECT source_revision AS revision FROM hft_grn_workflow.receipt_issuance WHERE grn_id=gid
  UNION ALL SELECT d.source_revision FROM hft_grn_workflow.receipt_correction_decision d
   JOIN hft_grn_workflow.receipt_issuance_link l ON l.receipt_id=d.receipt_id
   JOIN hft_grn_workflow.receipt_issuance i ON i.request_id=l.request_id WHERE i.grn_id=gid
 ) x
$fn$;
REVOKE ALL ON FUNCTION hft.hf108_current_receipt_revision_v1(uuid) FROM PUBLIC;
CREATE OR REPLACE FUNCTION hft.hf107_issue_receipt_source_v1(e text,employee text,subject text,person text,login_version bigint,employee_version bigint,s text,w text,p jsonb)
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
  IF EXISTS(SELECT 1 FROM hft_grn_workflow.request_event WHERE request_id=rid) OR EXISTS(SELECT 1 FROM hft_grn_workflow.receiving_event WHERE request_id=rid) OR EXISTS(SELECT 1 FROM hft_grn_workflow.receipt_correction_proposal WHERE request_id=rid) OR EXISTS(SELECT 1 FROM hft_grn_workflow.receipt_correction_decision WHERE request_id=rid)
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
   SELECT * INTO g FROM hft.grn WHERE id=grn_uuid AND legal_entity_id=e AND warehouse_id=w AND prepared_by=de.actor_subject AND ((status='DRAFT' AND checked_by IS NULL AND authorized_by IS NULL) OR (status IN('AUTHORIZED','PARTIALLY_RECEIVED') AND checked_by IS NOT NULL AND authorized_by=subject)) FOR UPDATE;
   IF NOT FOUND OR EXISTS(SELECT 1 FROM hft.grn_partial_receipt x WHERE x.grn_id=grn_uuid AND NOT EXISTS(SELECT 1 FROM hft_grn_workflow.receipt_issuance_link l WHERE l.receipt_id=x.id))
   THEN RAISE EXCEPTION 'HF108_UNMANAGED_RECEIPT_SOURCE'; END IF;
   IF g.status='DRAFT' THEN
    IF EXISTS(SELECT 1 FROM hft_grn_workflow.receipt_issuance WHERE grn_id=grn_uuid) OR EXISTS(SELECT 1 FROM hft.protected_stock_approval a WHERE a.legal_entity_id=e AND a.document_id=grn_uuid::text)
     THEN RAISE EXCEPTION 'HF108_UNMANAGED_RECEIPT_SOURCE'; END IF;
   ELSE
    IF g.authorized_by IS DISTINCT FROM subject OR NOT EXISTS(SELECT 1 FROM hft_grn_workflow.receipt_issuance WHERE grn_id=grn_uuid) OR g.authorization_revision IS DISTINCT FROM hft.hf108_current_receipt_revision_v1(grn_uuid)
     THEN RAISE EXCEPTION 'HF108_SOURCE_REVISION_DRIFT'; END IF;
   END IF;
   SELECT i.* INTO inv FROM hft.supplier_invoice i JOIN hft.supplier a USING(legal_entity_id,supplier_id)
    WHERE i.id=g.invoice_id AND i.legal_entity_id=e AND i.status='VERIFIED' AND a.active AND i.supplier_id=g.supplier_id AND i.invoice_key=g.invoice_key AND i.invoice_date=g.invoice_date FOR SHARE OF i,a;
   IF NOT FOUND THEN RAISE EXCEPTION 'HF107_VERIFIED_INVOICE_REQUIRED'; END IF;
   -- All selected source fragments are validated and inserted atomically.
   -- A later failure rolls back earlier receipt rows AND header revision.
   FOR row_value IN SELECT value FROM jsonb_array_elements(p->'fragments') LOOP
    IF row_value IS DISTINCT FROM jsonb_build_object('fragmentId',row_value->>'fragmentId','expectedInspectionId',row_value->>'expectedInspectionId','leafLocationId',row_value->>'leafLocationId')
    THEN RAISE EXCEPTION 'HF107_FRAGMENT_INPUT_DENIED'; END IF;
    SELECT * INTO frag FROM hft_grn_workflow.inspection_fragment f WHERE f.fragment_id::text=row_value->>'fragmentId' AND f.grn_id=grn_uuid;
    IF NOT FOUND OR frag.fragment_id=ANY(ids) OR EXISTS(SELECT 1 FROM hft_grn_workflow.receipt_issuance_link l WHERE l.fragment_id=frag.fragment_id) THEN RAISE EXCEPTION 'HF107_FRAGMENT_SCOPE_OR_DUPLICATE'; END IF;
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
    IF g.status<>'DRAFT' AND g.checked_by IS DISTINCT FROM chk.actor_subject THEN RAISE EXCEPTION 'HF107_HEADER_CHECKER_MUST_MATCH'; END IF;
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
    IF gl.invoice_id IS DISTINCT FROM inv.id THEN RAISE EXCEPTION 'HF107_INVOICE_LINE_DRIFT'; END IF;
    SELECT COALESCE(sum(r.accepted_micro),0) INTO total FROM hft.grn_partial_receipt r WHERE r.grn_id=grn_uuid AND r.line_no=gl.line_no;
    IF greatest(total,gl.accepted_micro)+frag.quantity_micro>gl.ordered_micro THEN RAISE EXCEPTION 'HF107_GRN_RECEIPT_CEILING'; END IF;
    SELECT COALESCE(sum(r.accepted_micro),0) INTO total FROM hft.grn_partial_receipt r JOIN hft.grn_line l ON l.grn_id=r.grn_id AND l.line_no=r.line_no JOIN hft.grn h ON h.id=l.grn_id
     WHERE l.invoice_line_id=il.id AND (h.status<>'CANCELLED' OR EXISTS(SELECT 1 FROM hft.stock_command c WHERE c.source_receipt_id=r.id));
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
   -- A new batch changes the shared GRN source revision and invalidates
   -- older unposted approvals. Do not rewrite earlier issuance evidence.
   IF g.status='DRAFT' THEN
    UPDATE hft.grn SET status='AUTHORIZED',checked_by=checker_subject,authorized_by=subject WHERE id=grn_uuid AND status='DRAFT';
    IF NOT FOUND THEN RAISE EXCEPTION 'HF107_HEADER_REVISION_CONFLICT'; END IF;
   END IF;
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
 IF g.authorization_revision IS DISTINCT FROM hft.hf108_current_receipt_revision_v1(grn_uuid) OR g.authorization_revision<old.source_revision OR g.status NOT IN('AUTHORIZED','PARTIALLY_RECEIVED','RECEIVED') OR g.authorized_by IS DISTINCT FROM old.actor_subject
  THEN RAISE EXCEPTION 'HF107_RECEIPT_SOURCE_REVISION_DRIFT'; END IF;
 SELECT COALESCE(jsonb_agg(jsonb_build_object('receiptId',r.id,'fragmentId',x.fragment_id,'sourceActionKey',r.receipt_key||':'||r.line_no::text,'posted',EXISTS(SELECT 1 FROM hft.stock_command c WHERE c.source_receipt_id=r.id),
 'request',jsonb_build_object('contractVersion','HFT-R1-STORES-P0-PREPARE-V1','kind','IN','legalEntityId',e,'siteId',s,'warehouseId',w,'itemCode',r.ops_a2_item_code,'productVersion',r.ops_a2_product_version_code,'controlType',i.control_type,
 'quantity',trim_scale(r.accepted_micro::numeric/1000000)::text,'uom',i.uom,'serialNo',r.serial_no,'batchNo',r.batch_no,'leafLocationId',r.location_id,'grnId',upper(g.id::text),'receiptKey',r.receipt_key,'supplierId',g.supplier_id,'invoiceNumber',g.invoice_key,'qcState',r.qc_state,'qcEvidenceId',r.evidence_reference)) ORDER BY r.line_no,r.receipt_key),'[]'::jsonb)
 INTO links FROM hft_grn_workflow.receipt_issuance_link x JOIN hft.grn_partial_receipt r ON r.id=x.receipt_id
 JOIN hft.item i ON i.legal_entity_id=r.legal_entity_id AND i.item_code=r.ops_a2_item_code
 WHERE x.request_id=rid AND r.grn_id=grn_uuid AND r.legal_entity_id=e AND r.warehouse_id=w
 AND COALESCE((SELECT d.after_sha256 FROM hft_grn_workflow.receipt_correction_decision d WHERE d.receipt_id=r.id ORDER BY d.source_revision DESC LIMIT 1),x.receipt_sha256)=encode(sha256(convert_to(to_jsonb(r)::text,'UTF8')),'hex') AND i.version=x.item_version AND i.uom=x.uom AND i.active;
 IF jsonb_array_length(links)=0 OR jsonb_array_length(links)<>(SELECT count(*) FROM hft_grn_workflow.receipt_issuance_link WHERE request_id=rid)
 THEN RAISE EXCEPTION 'HF107_RECEIPT_READBACK_DENIED'; END IF;
 RETURN jsonb_build_object('state','CANONICAL_RECEIPT_SOURCE_RECORDED','requestId',rid,'grnId',grn_uuid,'sourceRevision',g.authorization_revision::text,'issuedSourceRevision',old.source_revision::text,'receipts',links,'durable',true,'stockChanged',false,'postingAuthorized',false);
END $fn$;
-- Only fixed canonical-owner helper may update a receipt; original posted
-- receipt immutability trigger and deferred reconstruction remain in force.
CREATE FUNCTION hft.hf108_correct_receipt_v1(e text,employee text,subject text,person text,login_version bigint,employee_version bigint,s text,w text,p jsonb)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER VOLATILE SET search_path=pg_catalog,pg_temp AS $fn$
DECLARE ctx jsonb; act text; rid uuid; digest text; evidence text; why text;
 g hft.grn%ROWTYPE; r hft.grn_partial_receipt%ROWTYPE; original hft_grn_workflow.receipt_issuance%ROWTYPE;
 link hft_grn_workflow.receipt_issuance_link%ROWTYPE; proposal hft_grn_workflow.receipt_correction_proposal%ROWTYPE;
 decision hft_grn_workflow.receipt_correction_decision%ROWTYPE; checkrow hft_grn_workflow.fragment_check%ROWTYPE;
 ins hft_grn_workflow.inspection_revision%ROWTYPE; draft hft_grn_workflow.draft_evidence%ROWTYPE;
 role_name text; before_hash text; target_id uuid; target_leaf text; new_hash text; new_path text; new_revision bigint;
BEGIN
 IF session_user<>'hft_r1_grn_workflow_np_login' OR current_setting('transaction_isolation')<>'serializable'
 OR NOT EXISTS(SELECT 1 FROM pg_locks WHERE locktype='advisory' AND database=(SELECT oid FROM pg_database WHERE datname=current_database())
 AND pid=pg_backend_pid() AND classid=1212568624::oid AND objid=77::oid AND objsubid=2 AND mode='ExclusiveLock' AND granted)
 THEN RAISE EXCEPTION 'HF108_SESSION_FENCE_REQUIRED' USING ERRCODE='42501'; END IF;
 ctx:=hft_employee_login.employee_login_context_v1(e,employee,subject,person,login_version,employee_version);
 act:=p->>'action';
 role_name:=CASE act WHEN 'PROPOSE_RECEIPT_CORRECTION' THEN 'STORES_CHECKER' WHEN 'APPROVE_RECEIPT_CORRECTION' THEN 'OWNER_ADMIN' ELSE '' END;
 IF ctx->>'siteId' IS DISTINCT FROM s OR role_name='' OR NOT EXISTS(SELECT 1 FROM hft.warehouse WHERE legal_entity_id=e AND site_id=s AND warehouse_id=w AND active)
 OR NOT EXISTS(SELECT 1 FROM jsonb_array_elements(ctx->'assignments') a CROSS JOIN LATERAL jsonb_array_elements(a->'periods') period
 WHERE (a->'scope'->>'legalEntityId',a->'scope'->>'siteId',a->'scope'->>'warehouseId')=(e,s,w)
 AND period->'roles' ? role_name AND (period->>'from')::timestamptz<=clock_timestamp() AND (period->>'to' IS NULL OR (period->>'to')::timestamptz>clock_timestamp()))
 THEN RAISE EXCEPTION 'HF108_CORRECTION_ROLE_DENIED' USING ERRCODE='42501'; END IF;
 PERFORM pg_advisory_xact_lock(1212568624,105);
 PERFORM pg_advisory_xact_lock(hashtextextended('HFT:GATE:'||e||':'||s||':'||w,0));
 evidence:=p->>'evidenceSha256';why:=p->>'reason';
 IF p->>'requestId' IS NULL OR p->>'requestId'!~'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'
 OR evidence IS NULL OR evidence!~'^[a-f0-9]{64}$' OR evidence=repeat('0',64)
 OR why IS NULL OR why<>btrim(why) OR length(why) NOT BETWEEN 8 AND 500 OR why~'[[:cntrl:]]'
 THEN RAISE EXCEPTION 'HF108_CORRECTION_EVIDENCE_REQUIRED'; END IF;
 rid:=(p->>'requestId')::uuid;digest:=encode(sha256(convert_to(p::text,'UTF8')),'hex');
 IF EXISTS(SELECT 1 FROM hft_grn_workflow.request_event WHERE request_id=rid) OR EXISTS(SELECT 1 FROM hft_grn_workflow.receiving_event WHERE request_id=rid)
 OR EXISTS(SELECT 1 FROM hft_grn_workflow.receipt_issuance WHERE request_id=rid) THEN RAISE EXCEPTION 'HF108_REQUEST_CONFLICT'; END IF;
 IF act='PROPOSE_RECEIPT_CORRECTION' THEN
  IF p IS DISTINCT FROM jsonb_build_object('action',act,'requestId',p->>'requestId','receiptId',p->>'receiptId','expectedSourceRevision',p->>'expectedSourceRevision','destinationLeafId',p->>'destinationLeafId','reason',why,'evidenceSha256',evidence)
   OR p->>'expectedSourceRevision' IS NULL OR p->>'expectedSourceRevision'!~'^[1-9][0-9]{0,17}$'
   OR p->>'destinationLeafId' IS NULL OR p->>'destinationLeafId'!~'^[A-Z0-9][A-Z0-9._:-]{1,63}$'
  THEN RAISE EXCEPTION 'HF108_CORRECTION_INPUT_DENIED'; END IF;
  target_id:=(p->>'receiptId')::uuid;target_leaf:=p->>'destinationLeafId';
  SELECT * INTO proposal FROM hft_grn_workflow.receipt_correction_proposal WHERE request_id=rid;
  IF FOUND AND (proposal.actor_subject,proposal.actor_employee,proposal.actor_person,proposal.payload_sha256) IS DISTINCT FROM (subject,employee,person,digest)
   THEN RAISE EXCEPTION 'HF108_REQUEST_CONFLICT'; END IF;
  IF EXISTS(SELECT 1 FROM hft_grn_workflow.receipt_correction_decision WHERE request_id=rid) THEN RAISE EXCEPTION 'HF108_REQUEST_CONFLICT'; END IF;
 ELSE
  IF p IS DISTINCT FROM jsonb_build_object('action',act,'requestId',p->>'requestId','proposalId',p->>'proposalId','reason',why,'evidenceSha256',evidence,'confirm',true)
   THEN RAISE EXCEPTION 'HF108_CORRECTION_CONFIRM_REQUIRED'; END IF;
  SELECT * INTO proposal FROM hft_grn_workflow.receipt_correction_proposal WHERE request_id::text=p->>'proposalId';
  IF NOT FOUND THEN RAISE EXCEPTION 'HF108_CORRECTION_PROPOSAL_UNAVAILABLE'; END IF;
  target_id:=proposal.receipt_id;target_leaf:=proposal.after_leaf;
  SELECT * INTO decision FROM hft_grn_workflow.receipt_correction_decision WHERE request_id=rid;
  IF FOUND AND (decision.actor_subject,decision.actor_employee,decision.actor_person,decision.payload_sha256) IS DISTINCT FROM (subject,employee,person,digest)
   THEN RAISE EXCEPTION 'HF108_REQUEST_CONFLICT'; END IF;
  IF EXISTS(SELECT 1 FROM hft_grn_workflow.receipt_correction_proposal WHERE request_id=rid) THEN RAISE EXCEPTION 'HF108_REQUEST_CONFLICT'; END IF;
 END IF;
 SELECT l.* INTO link FROM hft_grn_workflow.receipt_issuance_link l JOIN hft_grn_workflow.receipt_issuance i ON i.request_id=l.request_id
 WHERE l.receipt_id=target_id AND (i.legal_entity_id,i.site_id,i.warehouse_id)=(e,s,w);
 IF NOT FOUND THEN RAISE EXCEPTION 'HF108_CORRECTION_SCOPE_DENIED' USING ERRCODE='42501'; END IF;
 SELECT * INTO STRICT original FROM hft_grn_workflow.receipt_issuance WHERE request_id=link.request_id;
 SELECT * INTO STRICT g FROM hft.grn WHERE id=original.grn_id AND legal_entity_id=e AND warehouse_id=w FOR UPDATE;
 SELECT * INTO STRICT r FROM hft.grn_partial_receipt WHERE id=link.receipt_id AND grn_id=g.id AND legal_entity_id=e AND warehouse_id=w FOR UPDATE;
 SELECT * INTO STRICT checkrow FROM hft_grn_workflow.fragment_check WHERE fragment_id=link.fragment_id;
 SELECT * INTO STRICT ins FROM hft_grn_workflow.inspection_revision WHERE inspection_id=checkrow.inspection_id;
 SELECT * INTO STRICT draft FROM hft_grn_workflow.draft_evidence WHERE grn_id=g.id;
 IF person IN(ins.actor_person,draft.actor_person_id) OR employee IN(ins.actor_employee,draft.actor_employee_id) OR subject IN(ins.actor_subject,draft.actor_subject)
 THEN RAISE EXCEPTION 'HF108_CORRECTION_INDEPENDENCE_DENIED' USING ERRCODE='42501'; END IF;
 IF act='PROPOSE_RECEIPT_CORRECTION' AND (subject,employee,person) IS DISTINCT FROM (checkrow.actor_subject,checkrow.actor_employee,checkrow.actor_person)
 THEN RAISE EXCEPTION 'HF108_ORIGINAL_CHECKER_REQUIRED' USING ERRCODE='42501'; END IF;
 IF act='APPROVE_RECEIPT_CORRECTION' AND ((subject,employee,person) IS DISTINCT FROM (original.actor_subject,original.actor_employee,original.actor_person)
 OR subject=proposal.actor_subject OR employee=proposal.actor_employee OR person=proposal.actor_person OR g.authorized_by IS DISTINCT FROM subject)
 THEN RAISE EXCEPTION 'HF108_CORRECTION_INDEPENDENCE_DENIED' USING ERRCODE='42501'; END IF;
 -- Exact replay returns original immutable event even after subsequent batches.
 IF act='PROPOSE_RECEIPT_CORRECTION' AND proposal.request_id IS NOT NULL THEN
  RETURN jsonb_build_object('state','RECEIPT_CORRECTION_PROPOSED','requestId',rid,'receiptId',target_id,'proposalId',proposal.request_id,'sourceRevision',proposal.expected_revision::text,'durable',true,'stockChanged',false,'postingAuthorized',false);
 ELSIF act='APPROVE_RECEIPT_CORRECTION' AND decision.request_id IS NOT NULL THEN
  RETURN jsonb_build_object('state','RECEIPT_CORRECTION_APPLIED','requestId',rid,'receiptId',target_id,'proposalId',proposal.request_id,'sourceRevision',decision.source_revision::text,'durable',true,'stockChanged',false,'postingAuthorized',false);
 END IF;
 IF g.status NOT IN('AUTHORIZED','PARTIALLY_RECEIVED') OR r.qc_state<>'ACCEPTED' OR EXISTS(SELECT 1 FROM hft.stock_command c WHERE c.source_receipt_id=r.id)
 THEN RAISE EXCEPTION 'HF108_POSTED_OR_CLOSED_RECEIPT_DENIED'; END IF;
 IF g.authorization_revision IS DISTINCT FROM hft.hf108_current_receipt_revision_v1(g.id) THEN RAISE EXCEPTION 'HF108_SOURCE_REVISION_DRIFT'; END IF;
 before_hash:=encode(sha256(convert_to(to_jsonb(r)::text,'UTF8')),'hex');
 IF before_hash IS DISTINCT FROM COALESCE((SELECT d.after_sha256 FROM hft_grn_workflow.receipt_correction_decision d WHERE d.receipt_id=r.id ORDER BY d.source_revision DESC LIMIT 1),link.receipt_sha256)
 THEN RAISE EXCEPTION 'HF108_RECEIPT_DRIFT'; END IF;
 IF NOT EXISTS(SELECT 1 FROM hft.item i JOIN hft.item_version_catalog v USING(legal_entity_id,item_code) WHERE i.legal_entity_id=e AND i.item_code=r.ops_a2_item_code AND i.active AND i.version=link.item_version AND i.uom=link.uom AND v.version_code=r.ops_a2_product_version_code AND v.state='ACTIVE')
 THEN RAISE EXCEPTION 'HF108_ITEM_VERSION_DRIFT'; END IF;
 new_path:=hft.p0_resolve_count_leaf_v1(e,w,target_leaf);
 IF target_leaf=r.location_id THEN RAISE EXCEPTION 'HF108_CORRECTION_NO_CHANGE'; END IF;
 IF act='PROPOSE_RECEIPT_CORRECTION' THEN
  IF g.authorization_revision::text IS DISTINCT FROM p->>'expectedSourceRevision' THEN RAISE EXCEPTION 'HF108_SOURCE_REVISION_CONFLICT'; END IF;
  INSERT INTO hft_grn_workflow.receipt_correction_proposal(request_id,receipt_id,expected_revision,before_sha256,before_leaf,after_leaf,actor_subject,actor_employee,actor_person,evidence_sha256,reason,payload_sha256)
   VALUES(rid,r.id,g.authorization_revision,before_hash,r.location_id,target_leaf,subject,employee,person,evidence,why,digest);
  RETURN jsonb_build_object('state','RECEIPT_CORRECTION_PROPOSED','requestId',rid,'receiptId',r.id,'proposalId',rid,'sourceRevision',g.authorization_revision::text,'durable',true,'stockChanged',false,'postingAuthorized',false);
 END IF;
 IF proposal.expected_revision<>g.authorization_revision OR proposal.before_sha256<>before_hash OR proposal.before_leaf<>r.location_id
 OR EXISTS(SELECT 1 FROM hft_grn_workflow.receipt_correction_decision WHERE proposal_id=proposal.request_id)
 THEN RAISE EXCEPTION 'HF108_SOURCE_REVISION_CONFLICT'; END IF;
 UPDATE hft.grn_partial_receipt SET location_id=target_leaf WHERE id=r.id AND location_id=proposal.before_leaf RETURNING * INTO r;
 IF NOT FOUND THEN RAISE EXCEPTION 'HF108_RECEIPT_DRIFT'; END IF;
 SELECT authorization_revision INTO STRICT new_revision FROM hft.grn WHERE id=g.id;
 IF new_revision<>proposal.expected_revision+1 THEN RAISE EXCEPTION 'HF108_REVISION_INCREMENT_REQUIRED'; END IF;
 new_hash:=encode(sha256(convert_to(to_jsonb(r)::text,'UTF8')),'hex');
 SET CONSTRAINTS hft.physical_receipt_requires_posting_consistency_v2,hft.grn_header_requires_posted_receipts_v2 IMMEDIATE;
 INSERT INTO hft_grn_workflow.receipt_correction_decision(request_id,proposal_id,receipt_id,source_revision,after_sha256,leaf_path,actor_subject,actor_employee,actor_person,evidence_sha256,reason,payload_sha256)
 VALUES(rid,proposal.request_id,r.id,new_revision,new_hash,new_path,subject,employee,person,evidence,why,digest);
 RETURN jsonb_build_object('state','RECEIPT_CORRECTION_APPLIED','requestId',rid,'receiptId',r.id,'proposalId',proposal.request_id,'sourceRevision',new_revision::text,'durable',true,'stockChanged',false,'postingAuthorized',false);
END $fn$;
REVOKE ALL ON FUNCTION hft.hf108_correct_receipt_v1(text,text,text,text,bigint,bigint,text,text,jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION hft.hf108_correct_receipt_v1(text,text,text,text,bigint,bigint,text,text,jsonb) TO hft_r1_grn_workflow_owner;
RESET ROLE;
SET LOCAL ROLE hft_r1_grn_workflow_owner;
CREATE OR REPLACE FUNCTION hft_grn_workflow.receiving_v2(e text,employee text,subject text,person text,login_version bigint,employee_version bigint,s text,w text,p jsonb)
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
   'released',EXISTS(SELECT 1 FROM hft_grn_workflow.fragment_release k WHERE k.fragment_id=f.fragment_id AND k.inspection_id=x.inspection_id),'receiptIssued',EXISTS(SELECT 1 FROM hft_grn_workflow.receipt_issuance_link l WHERE l.fragment_id=f.fragment_id)) ORDER BY f.line_no,f.fragment_key),'[]'::jsonb)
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
  SELECT * INTO g FROM hft.grn WHERE id=grn_uuid AND legal_entity_id=e AND warehouse_id=w AND (status='DRAFT' OR (status IN('AUTHORIZED','PARTIALLY_RECEIVED') AND EXISTS(SELECT 1 FROM hft_grn_workflow.receipt_issuance a WHERE a.grn_id=grn_uuid)));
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
CREATE OR REPLACE FUNCTION hft_grn_workflow.receiving_v3(e text,employee text,subject text,person text,login_version bigint,employee_version bigint,s text,w text,p jsonb)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER VOLATILE SET search_path=pg_catalog,pg_temp AS $fn$
BEGIN
 IF p->>'action' IN('PROPOSE_RECEIPT_CORRECTION','APPROVE_RECEIPT_CORRECTION') THEN
  RETURN hft.hf108_correct_receipt_v1(e,employee,subject,person,login_version,employee_version,s,w,p);
 END IF;
 IF p->>'action' IN('ISSUE_RECEIPT_SOURCE','READ_RECEIPT_SOURCE') THEN
  RETURN hft.hf107_issue_receipt_source_v1(e,employee,subject,person,login_version,employee_version,s,w,p);
 END IF;
 IF p->>'requestId' IS NOT NULL AND (EXISTS(SELECT 1 FROM hft_grn_workflow.receipt_issuance x WHERE x.request_id::text=p->>'requestId') OR EXISTS(SELECT 1 FROM hft_grn_workflow.receipt_correction_proposal x WHERE x.request_id::text=p->>'requestId') OR EXISTS(SELECT 1 FROM hft_grn_workflow.receipt_correction_decision x WHERE x.request_id::text=p->>'requestId')) THEN RAISE EXCEPTION 'HF107_REQUEST_CONFLICT'; END IF;
 RETURN hft_grn_workflow.receiving_v2(e,employee,subject,person,login_version,employee_version,s,w,p);
END $fn$;
RESET ROLE;
COMMIT;
