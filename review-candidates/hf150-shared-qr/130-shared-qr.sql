-- Scoped QR resolution and routine label issuance/reprint. No media-publication or administrative delegation.
BEGIN;
DO $target$
BEGIN
 IF current_database()<>'hft_r1_retained_masters_np077' OR (SELECT oid::text FROM pg_database WHERE datname=current_database())<>'16397'
 OR current_setting('server_version_num')<>'180007' OR pg_is_in_recovery() OR session_user<>'hft_r1_retained_masters_np077_owner'
 THEN RAISE EXCEPTION 'HF150_TARGET_DENIED'; END IF;
END $target$;
SELECT pg_advisory_xact_lock(1212568624,77);
DO $preflight$
BEGIN
 IF NOT EXISTS(SELECT 1 FROM pg_proc WHERE oid=to_regprocedure('hft_qr_media.dispatch_v1(text,text,text,text,bigint,bigint,text,text,jsonb)') AND encode(sha256(convert_to(prosrc,'UTF8')),'hex')='1ba3561c66aa4afbc047d81057c7aada4b1a88f12f34ddaac29f488ffcf7341b' AND prosecdef AND pg_get_userbyid(proowner)='hft_r1_qr_media_owner')
 OR NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='hft_phase1.host_assignment'::regclass AND conname='hf149_canonical_ordinary_roles' AND convalidated)
 OR has_schema_privilege('hft_r1_qr_media_owner','hft_phase1','USAGE')
 OR has_schema_privilege('hft_r1_qr_media_np_login','hft_phase1','USAGE')
 THEN RAISE EXCEPTION 'HF150_BASELINE_DENIED'; END IF;
END $preflight$;
-- provider segment: hft_r1_phase1_owner
GRANT USAGE ON SCHEMA hft_phase1 TO hft_r1_qr_media_owner;
GRANT SELECT ON hft_phase1.host_assignment TO hft_r1_qr_media_owner;
-- provider segment: hft_engineering
GRANT SELECT ON hft.legal_entity,hft.site TO hft_r1_qr_media_owner;
-- provider segment: hft_r1_qr_media_owner
CREATE OR REPLACE FUNCTION hft_qr_media.dispatch_v1(e text,employee text,subject text,person text,login_version bigint,employee_version bigint,s text,w text,p jsonb)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER VOLATILE SET search_path=pg_catalog,pg_temp AS $hf150$
DECLARE ctx jsonb; owner_allowed boolean; read_allowed boolean; label_allowed boolean; home_entity_id text:=e; host_roles text[]; action text; k text; code_value text; labelrow hft_qr_media.label%ROWTYPE; identity_result jsonb; reason text; ev text;
 item text; ver text; angle text; previous_id uuid; head_id uuid; primary_id uuid; capture hft_qr_media.photo_capture%ROWTYPE; bytes bytea; mime text; width_value int; height_value int;
BEGIN
 ctx:=hft_employee_login.employee_login_context_v1(e,employee,subject,person,login_version,employee_version);
 IF ctx->>'siteId' IS DISTINCT FROM s OR jsonb_typeof(p) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'HF102_SCOPE_DENIED' USING ERRCODE='42501'; END IF;
 IF p ? 'hostEntity' OR p ? 'hostSite' THEN
  IF jsonb_typeof(p->'hostEntity') IS DISTINCT FROM 'string' OR jsonb_typeof(p->'hostSite') IS DISTINCT FROM 'string'
   OR p->>'hostEntity'!~'^[A-Za-z0-9][A-Za-z0-9._:-]{1,127}$' OR p->>'hostSite'!~'^[A-Za-z0-9][A-Za-z0-9._:-]{1,127}$'
   THEN RAISE EXCEPTION 'HF150_HOST_SCOPE_DENIED' USING ERRCODE='42501'; END IF;
  e:=p->>'hostEntity';s:=p->>'hostSite';p:=p-'hostEntity'-'hostSite';
 END IF;
 IF NOT EXISTS(SELECT 1 FROM hft_app_roles.scope_lock WHERE legal_entity_id=e AND site_id=s AND warehouse_id=w)
 OR NOT EXISTS(SELECT 1 FROM hft.warehouse wh JOIN hft.legal_entity le ON le.id=wh.legal_entity_id JOIN hft.site si ON (si.legal_entity_id,si.id)=(wh.legal_entity_id,wh.site_id) WHERE (wh.legal_entity_id,wh.site_id,wh.warehouse_id)=(e,s,w) AND wh.active AND le.active AND si.active)
 THEN RAISE EXCEPTION 'HF102_SCOPE_DENIED' USING ERRCODE='42501'; END IF;
 IF e=home_entity_id THEN
  IF ctx->>'siteId' IS DISTINCT FROM s THEN RAISE EXCEPTION 'HF102_SCOPE_DENIED' USING ERRCODE='42501'; END IF;
  SELECT COALESCE(bool_or(period->'roles' @> '["OWNER_ADMIN"]'::jsonb),false),
   COALESCE(bool_or(period->'roles' ?| ARRAY['OWNER_ADMIN','STORES_IN_CHARGE','STORES_OPERATOR','STORES_CHECKER','QC_INSPECTOR','PROCUREMENT','INVENTORY_AUDITOR','VIEWER'] OR period->'modulePermissions' ? 'module.ITEMS.read'),false),
   COALESCE(bool_or(period->'roles' ?| ARRAY['OWNER_ADMIN','STORES_IN_CHARGE']),false)
   INTO owner_allowed,read_allowed,label_allowed
   FROM jsonb_array_elements(ctx->'assignments') a CROSS JOIN LATERAL jsonb_array_elements(a->'periods') period
   WHERE a->'scope'->>'legalEntityId'=e AND a->'scope'->>'siteId'=s AND a->'scope'->>'warehouseId'=w
   AND (period->>'from')::timestamptz<=clock_timestamp() AND (period->>'to' IS NULL OR (period->>'to')::timestamptz>clock_timestamp());
 ELSE
  SELECT ha.ordinary_roles INTO host_roles FROM hft_phase1.host_assignment ha WHERE (ha.home_entity,ha.employee_id,ha.host_entity,ha.host_site,ha.host_warehouse)=(home_entity_id,employee,e,s,w) AND ha.active;
  owner_allowed:=false;
  read_allowed:=COALESCE(host_roles&&ARRAY['STORES_IN_CHARGE','STORES_OPERATOR','QC_INSPECTOR','PROCUREMENT','INVENTORY_AUDITOR','VIEWER'],false);
  label_allowed:=COALESCE('STORES_IN_CHARGE'=ANY(host_roles),false);
 END IF;
 IF NOT read_allowed OR jsonb_typeof(p) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'HF102_ACCESS_DENIED' USING ERRCODE='42501'; END IF;
 action:=p->>'action';
 IF action IN('ISSUE_LABEL','REPRINT','REVOKE','CAPTURE','PUBLISH_PRIMARY') THEN
  IF (CASE WHEN action IN('ISSUE_LABEL','REPRINT') THEN NOT label_allowed ELSE NOT owner_allowed END) OR current_setting('transaction_isolation')<>'serializable' THEN RAISE EXCEPTION 'HF102_WRITE_DENIED' USING ERRCODE='42501'; END IF;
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
  IF p->'confirm' IS DISTINCT FROM 'true'::jsonb OR p->>'expectedPrimaryId' IS NULL THEN RAISE EXCEPTION 'HF102_PUBLICATION_CONFIRMATION_REQUIRED'; END IF;
  item:=p->>'itemCode';ver:=p->>'productVersion';ev:=p->>'approvalEvidenceSha256';reason:=p->>'reason';
  IF ev IS NULL OR ev!~'^[0-9a-f]{64}$' OR ev=repeat('0',64) OR reason IS NULL OR length(btrim(reason)) NOT BETWEEN 8 AND 500 THEN RAISE EXCEPTION 'HF102_PUBLICATION_EVIDENCE_REQUIRED'; END IF;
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
  SELECT COALESCE(jsonb_agg(jsonb_build_object('productVersion',v.version_code,'versionState',v.state,'approvedPrimaryCount',cov.approved_primary_count,'approvedPrimaryMediaId',(SELECT cp.media_id FROM hft.item_version_current_primary cp WHERE cp.legal_entity_id=e AND cp.item_code=item AND cp.version_code=v.version_code),'pendingCaptures',COALESCE((SELECT jsonb_agg(jsonb_build_object('captureId',c.capture_id,'photoRole',c.photo_role,'sha256',c.content_sha256,'previousCaptureId',c.previous_capture_id,'published',EXISTS(SELECT 1 FROM hft_qr_media.photo_publication pp WHERE pp.capture_id=c.capture_id)) ORDER BY c.captured_at,c.capture_id) FROM hft_qr_media.photo_capture c WHERE c.legal_entity_id=e AND c.site_id=s AND c.warehouse_id=w AND c.item_code=item AND c.version_code=v.version_code),'[]'::jsonb)) ORDER BY v.version_code),'[]'::jsonb)
  INTO identity_result FROM hft.item_version_catalog v JOIN hft.item_version_photo_coverage_v1 cov USING(legal_entity_id,item_code,version_code) WHERE v.legal_entity_id=e AND v.item_code=item;
  RETURN jsonb_build_object('state','PHOTO_CENSUS','itemCode',item,'versions',identity_result,'stockChanged',false);
 ELSE RAISE EXCEPTION 'HF102_ACTION_DENIED';
 END IF;
 RETURN jsonb_build_object('state',CASE action WHEN 'ISSUE_LABEL' THEN 'LABEL_ISSUED' WHEN 'REPRINT' THEN 'LABEL_REPRINTED' WHEN 'REVOKE' THEN 'LABEL_REVOKED' ELSE 'LABEL_RESOLVED' END,'code',labelrow.code,'kind',labelrow.kind,'legalEntityId',e,'siteId',s,'warehouseId',w,'fields',identity_result,'stockChanged',false);
END $hf150$;
-- provider segment: reset role
DO $postflight$
BEGIN
 IF NOT EXISTS(SELECT 1 FROM pg_proc WHERE oid=to_regprocedure('hft_qr_media.dispatch_v1(text,text,text,text,bigint,bigint,text,text,jsonb)') AND encode(sha256(convert_to(prosrc,'UTF8')),'hex')='a8f0094703cfdf9a621430ea86d6127b15c80f35d8b4af8435046ba27cfb6a18' AND prosecdef AND pg_get_userbyid(proowner)='hft_r1_qr_media_owner' AND proconfig=ARRAY['search_path=pg_catalog, pg_temp'])
 OR NOT has_schema_privilege('hft_r1_qr_media_owner','hft_phase1','USAGE')
 OR NOT has_table_privilege('hft_r1_qr_media_owner','hft_phase1.host_assignment','SELECT')
 OR NOT has_table_privilege('hft_r1_qr_media_owner','hft.legal_entity','SELECT') OR NOT has_table_privilege('hft_r1_qr_media_owner','hft.site','SELECT')
 OR has_table_privilege('hft_r1_qr_media_owner','hft_phase1.host_assignment','INSERT,UPDATE,DELETE,TRUNCATE,SELECT WITH GRANT OPTION')
 OR has_schema_privilege('hft_r1_qr_media_np_login','hft_phase1','USAGE')
 OR has_any_column_privilege('hft_r1_qr_media_np_login','hft_phase1.host_assignment','SELECT,INSERT,UPDATE,REFERENCES')
 THEN RAISE EXCEPTION 'HF150_READBACK_DENIED'; END IF;
END $postflight$;
COMMIT;
