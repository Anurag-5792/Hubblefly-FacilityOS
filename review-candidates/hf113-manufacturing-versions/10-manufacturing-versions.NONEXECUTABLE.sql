-- HF113 typed manufacturing version lifecycle; canonical table remains authoritative.
-- Independent P3 policy/qualification for ITEM_VERSION required. No stock or retained authority.
BEGIN;
DO $STOP_HF113$ BEGIN RAISE EXCEPTION 'HF113_INSTALLATION_NOT_ADMITTED'; END $STOP_HF113$;
DO $hf113_preflight$ BEGIN
 IF NOT EXISTS(SELECT 1 FROM pg_proc p WHERE p.oid='hft.p3_master_fields_v1(jsonb)'::regprocedure AND p.prosrc=$hf113_old_0$
DECLARE names text[]:=ARRAY['contractVersion','requestId','kind','operation',
 'legalEntityId','siteId','warehouseId','recordId','expectedVersion','reason','values'];
 extra text[];k text;result text[];v text;
BEGIN
 IF pg_catalog.jsonb_typeof(p)<>'object'
  OR (SELECT count(*) FROM pg_catalog.jsonb_object_keys(p))<>11
 THEN RAISE EXCEPTION 'P3_PAYLOAD_SHAPE_INVALID'; END IF;
 FOREACH k IN ARRAY names LOOP
  IF NOT (p?k) THEN RAISE EXCEPTION 'P3_FIELD_MISSING:%',k; END IF;
 END LOOP;
 IF (p->>'contractVersion' NOT IN ('HFT-R1-P3-MASTER-V1','HFT-R1-P3-ITEM-DESCRIPTION-V2'))
 OR (p->>'contractVersion'='HFT-R1-P3-ITEM-DESCRIPTION-V2' AND
    (p->>'kind'<>'ITEM' OR p->>'operation' NOT IN ('CREATE','EDIT')))
  OR p->>'kind' NOT IN ('EMPLOYEE','ITEM','SUPPLIER','WAREHOUSE','LOCATION')
  OR p->>'operation' NOT IN ('CREATE','EDIT','ACTIVATE','DEACTIVATE')
  OR (p->>'requestId') !~ '^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'
 THEN RAISE EXCEPTION 'P3_PAYLOAD_ACTION_INVALID'; END IF;
 FOREACH k IN ARRAY ARRAY['legalEntityId','siteId','warehouseId','recordId'] LOOP
  IF pg_catalog.jsonb_typeof(p->k)<>'string' OR
   (p->>k) !~ '^[A-Z0-9][A-Z0-9._-]{1,63}$'
  THEN RAISE EXCEPTION 'P3_SCOPE_IDENTIFIER_INVALID:%',k; END IF;
 END LOOP;
 IF pg_catalog.jsonb_typeof(p->'expectedVersion')<>'string'
 OR (p->>'expectedVersion') !~ '^(0|[1-9][0-9]*)$'
 OR pg_catalog.length(p->>'expectedVersion')>19
 OR (p->>'expectedVersion')::numeric>9223372036854775807
 OR ((p->>'operation'='CREATE')<>(p->>'expectedVersion'='0'))
 THEN RAISE EXCEPTION 'P3_EXPECTED_VERSION_INVALID'; END IF;
 IF pg_catalog.jsonb_typeof(p->'reason')<>'string'
 OR pg_catalog.length(p->>'reason') NOT BETWEEN 8 AND 300
 OR pg_catalog.btrim(p->>'reason')<>p->>'reason'
 THEN RAISE EXCEPTION 'P3_REASON_INVALID'; END IF;
 IF pg_catalog.jsonb_typeof(p->'values')<>'object'
 THEN RAISE EXCEPTION 'P3_VALUES_SHAPE_INVALID'; END IF;
 extra:=CASE WHEN p->>'operation' IN ('ACTIVATE','DEACTIVATE') THEN ARRAY[]::text[]
 WHEN p->>'kind'='EMPLOYEE' THEN ARRAY['fullName','department','designation','siteId']
 WHEN p->>'kind'='ITEM' AND p->>'contractVersion'='HFT-R1-P3-ITEM-DESCRIPTION-V2' THEN ARRAY['uom','controlType','description']
 WHEN p->>'kind'='ITEM' THEN ARRAY['uom','controlType']
 WHEN p->>'kind'='SUPPLIER' THEN ARRAY['legalName']
 WHEN p->>'kind'='WAREHOUSE' THEN ARRAY['name','siteId']
 ELSE ARRAY['parentLocationId'] END;
 IF (SELECT count(*) FROM pg_catalog.jsonb_object_keys(p->'values'))<>
    pg_catalog.cardinality(extra) THEN RAISE EXCEPTION 'P3_VALUES_COUNT_INVALID'; END IF;
 FOREACH k IN ARRAY extra LOOP
  IF NOT (p->'values'?k) OR pg_catalog.jsonb_typeof(p->'values'->k)<>'string'
  THEN RAISE EXCEPTION 'P3_VALUE_MISSING_OR_NOT_STRING:%',k; END IF;
  v:=p->'values'->>k;
  IF k='description' AND v ~ '[[:cntrl:]]'
  THEN RAISE EXCEPTION 'P3_ITEM_DESCRIPTION_INVALID'; END IF;
  IF NOT (k='parentLocationId' AND v='') AND
    (v='' OR pg_catalog.length(v)>160 OR v<>pg_catalog.btrim(v))
  THEN RAISE EXCEPTION 'P3_VALUE_INVALID:%',k; END IF;
  IF k='uom' AND v COLLATE "C" !~ '^[A-Za-z0-9][A-Za-z0-9._-]{1,63}$'
  THEN RAISE EXCEPTION 'P3_VALUE_REFERENCE_INVALID:%',k; END IF;
  IF k IN ('siteId','parentLocationId') AND v<>'' AND
    v !~ '^[A-Z0-9][A-Z0-9._-]{1,63}$'
  THEN RAISE EXCEPTION 'P3_VALUE_REFERENCE_INVALID:%',k; END IF;
 END LOOP;
 IF p->>'kind'='ITEM' AND p->>'operation' IN ('CREATE','EDIT')
 AND p->'values'->>'controlType' NOT IN ('NONE','BATCH','SERIAL')
 THEN RAISE EXCEPTION 'P3_CONTROL_TYPE_INVALID'; END IF;
 IF p->>'kind'='WAREHOUSE' AND p->>'recordId'<>p->>'warehouseId'
 OR p->>'kind' IN ('EMPLOYEE','WAREHOUSE') AND p->>'operation' IN ('CREATE','EDIT')
   AND p->'values'->>'siteId'<>p->>'siteId'
 OR p->>'kind'='LOCATION' AND p->'values'->>'parentLocationId'=p->>'recordId'
 THEN RAISE EXCEPTION 'P3_SCOPE_FIELD_MISMATCH'; END IF;
 result:=ARRAY[p->>'contractVersion',p->>'requestId',p->>'kind',p->>'operation',
 p->>'legalEntityId',p->>'siteId',p->>'warehouseId',p->>'recordId',
 p->>'expectedVersion',p->>'reason'];
 RETURN result||ARRAY(SELECT p->'values'->>x.key
  FROM pg_catalog.unnest(extra) WITH ORDINALITY AS x(key,ordinality)
  ORDER BY x.ordinality);
END $hf113_old_0$) THEN RAISE EXCEPTION 'HF113_NATIVE_BASELINE_0_DENIED'; END IF;
 IF NOT EXISTS(SELECT 1 FROM pg_proc p WHERE p.oid='hft.p3_master_read_fields_v1(jsonb)'::regprocedure AND p.prosrc=$hf113_old_1$
DECLARE field text;expected text[]:=ARRAY['intent','kind','legalEntityId',
 'siteId','warehouseId','search'];v text;
BEGIN
 IF pg_catalog.jsonb_typeof(q)<>'object' THEN
  RAISE EXCEPTION 'P3_READ_SHAPE_INVALID'; END IF;
 IF q->>'intent' NOT IN ('LIST','GET','REQUESTS','REVIEW_QUEUE','ITEM_GALLERY')
  OR q->>'kind' NOT IN ('EMPLOYEE','ITEM','SUPPLIER','WAREHOUSE','LOCATION')
 THEN RAISE EXCEPTION 'P3_READ_KIND_INVALID'; END IF;
 IF q->>'intent'='REVIEW_QUEUE' AND q->>'kind' NOT IN('EMPLOYEE','SUPPLIER','ITEM')
 THEN RAISE EXCEPTION 'P3_EMPLOYEE_ONLY_REVIEW_QUEUE'; END IF;
 IF q->>'intent'='ITEM_GALLERY' AND q->>'kind'<>'ITEM'
 THEN RAISE EXCEPTION 'P3_ITEM_GALLERY_KIND_REQUIRED'; END IF;
 IF q->>'intent' IN ('GET','ITEM_GALLERY') THEN expected:=expected||ARRAY['recordId']; END IF;
 IF (SELECT count(*) FROM pg_catalog.jsonb_object_keys(q))<>pg_catalog.cardinality(expected)
 THEN RAISE EXCEPTION 'P3_READ_FIELD_COUNT_INVALID'; END IF;
 FOREACH field IN ARRAY expected LOOP
  IF NOT (q?field) OR pg_catalog.jsonb_typeof(q->field)<>'string'
  THEN RAISE EXCEPTION 'P3_READ_FIELD_MISSING:%',field; END IF;
 END LOOP;
 FOREACH field IN ARRAY ARRAY['legalEntityId','siteId','warehouseId'] LOOP
  IF (q->>field) !~ '^[A-Z0-9][A-Z0-9._-]{1,63}$'
  THEN RAISE EXCEPTION 'P3_READ_SCOPE_INVALID:%',field; END IF;
 END LOOP;
 v:=q->>'search';
 IF pg_catalog.length(v)>80 OR v !~ '^[A-Za-z0-9 ._-]*$'
 THEN RAISE EXCEPTION 'P3_READ_SEARCH_INVALID'; END IF;
 IF q->>'intent' IN ('GET','ITEM_GALLERY') AND (q->>'recordId') !~ '^[A-Z0-9][A-Z0-9._-]{1,63}$'
 THEN RAISE EXCEPTION 'P3_READ_RECORD_INVALID'; END IF;
 IF q->>'intent'='GET' AND q->>'kind'='WAREHOUSE' AND
 q->>'recordId'<>q->>'warehouseId'
 THEN RAISE EXCEPTION 'P3_READ_WAREHOUSE_CROSS_SCOPE'; END IF;
 RETURN ARRAY['HFT-R1-P3-MASTER-READ-V1',q->>'intent',q->>'kind',
 q->>'legalEntityId',q->>'siteId',q->>'warehouseId',q->>'search',
 coalesce(q->>'recordId','')];
END $hf113_old_1$) THEN RAISE EXCEPTION 'HF113_NATIVE_BASELINE_1_DENIED'; END IF;
 IF NOT EXISTS(SELECT 1 FROM pg_proc p WHERE p.oid='hft.p3_read_masters_v1(jsonb,jsonb)'::regprocedure AND p.prosrc=$hf113_old_2$
DECLARE
 e text:=q->>'legalEntityId';s text:=q->>'siteId';w text:=q->>'warehouseId';
 actor text; digest text;given bytea;expected bytea;difference integer:=0; idx integer;
 issued bigint;expires bigint;ver integer;now_epoch bigint;
 secret hft_secret.p3_master_invocation_key%ROWTYPE;
 rows_json jsonb:='[]'::jsonb; who text; decision_person text;
 version_count bigint; version_rows jsonb;
BEGIN
 IF pg_catalog.current_setting('transaction_read_only')<>'on'
 OR NOT pg_catalog.pg_has_role(session_user,'hft_r1_p3_master_runtime','MEMBER')
 OR pg_catalog.pg_has_role(session_user,'hft_r1_p3_master_owner','MEMBER')
 OR pg_catalog.pg_has_role(session_user,'hft_engineering','MEMBER')
 THEN RAISE EXCEPTION 'P3_RESTRICTED_READ_ONLY_LOGIN_REQUIRED'; END IF;
 PERFORM hft.p3_master_read_fields_v1(q);
 digest:=hft.p3_master_read_digest_v1(q);
 IF pg_catalog.jsonb_typeof(proof)<>'object'
 OR (SELECT count(*) FROM pg_catalog.jsonb_object_keys(proof))<>9
 OR proof->>'proofVersion'<>'HFT-R1-P3-MASTER-READ-HMAC-V1'
 OR proof->>'payloadSha256' IS DISTINCT FROM digest
 OR (proof->>'actorSubject') !~ '^[A-Za-z0-9][A-Za-z0-9._:-]{1,127}$'
 OR (proof->>'sessionId') !~ '^[A-Za-z0-9][A-Za-z0-9._:-]{1,127}$'
 OR (proof->>'nonce') !~ '^[0-9a-f]{48}$'
 OR (proof->>'macSha256') !~ '^[0-9a-f]{64}$'
 OR (proof->>'issuedAt') !~ '^[1-9][0-9]{0,18}$'
 OR (proof->>'expiresAt') !~ '^[1-9][0-9]{0,18}$'
 OR (proof->>'keyVersion') !~ '^[1-9][0-9]{0,9}$'
 THEN RAISE EXCEPTION 'P3_READ_PROOF_FORMAT_INVALID'; END IF;
 FOR who IN SELECT x.name FROM pg_catalog.unnest(ARRAY['proofVersion',
 'actorSubject','sessionId','payloadSha256','issuedAt','expiresAt',
 'nonce','keyVersion','macSha256']) AS x(name) LOOP
 IF pg_catalog.jsonb_typeof(proof->who)<>'string'
 THEN RAISE EXCEPTION 'P3_READ_PROOF_NOT_STRING'; END IF; END LOOP;
 IF (proof->>'issuedAt')::numeric>9223372036854775807
 OR (proof->>'expiresAt')::numeric>9223372036854775807
 OR (proof->>'keyVersion')::numeric>2147483647
 THEN RAISE EXCEPTION 'P3_READ_PROOF_NUMBER_RANGE'; END IF;
 actor:=proof->>'actorSubject';
 issued:=(proof->>'issuedAt')::bigint;expires:=(proof->>'expiresAt')::bigint;
 ver:=(proof->>'keyVersion')::integer;
 now_epoch:=pg_catalog.floor(extract(epoch FROM pg_catalog.clock_timestamp()))::bigint;
 IF issued>now_epoch+30 OR expires<=now_epoch OR expires<=issued OR expires-issued>60
 THEN RAISE EXCEPTION 'P3_READ_PROOF_EXPIRED'; END IF;
 SELECT * INTO secret FROM hft_secret.p3_master_invocation_key key
 WHERE key.key_version=ver;
 IF secret.key_version IS NULL OR secret.revoked_at IS NOT NULL
 OR pg_catalog.clock_timestamp()<secret.not_before OR
 pg_catalog.clock_timestamp()>=secret.not_after
 THEN RAISE EXCEPTION 'P3_READ_SIGNING_KEY_INACTIVE'; END IF;
 expected:=hft_crypto.hmac(hft.p2_length_prefixed_v1(ARRAY[
 'HFT-R1-P3-MASTER-READ-HMAC-V1',actor,proof->>'sessionId',digest,
 proof->>'issuedAt',proof->>'expiresAt',proof->>'nonce',proof->>'keyVersion']),
 secret.key_bytes,'sha256');
 given:=pg_catalog.decode(proof->>'macSha256','hex');
 IF pg_catalog.octet_length(expected)<>32 OR pg_catalog.octet_length(given)<>32
 THEN RAISE EXCEPTION 'P3_READ_MAC_LENGTH_INVALID'; END IF;
 FOR idx IN 0..31 LOOP difference:=difference |
  (pg_catalog.get_byte(expected,idx) # pg_catalog.get_byte(given,idx)); END LOOP;
 IF difference<>0 THEN RAISE EXCEPTION 'P3_READ_MAC_INVALID'; END IF;
 PERFORM 1 FROM hft.posting_session sess
 WHERE sess.session_id=proof->>'sessionId' AND sess.actor_subject=actor
 AND sess.revoked_at IS NULL AND sess.expires_at>pg_catalog.clock_timestamp();
 IF NOT FOUND THEN RAISE EXCEPTION 'P3_READ_SESSION_NOT_ACTIVE'; END IF;
 PERFORM 1 FROM hft.p3_master_actor_grant grant_row
 WHERE grant_row.legal_entity_id=e AND grant_row.site_id=s
 AND grant_row.warehouse_id=w AND grant_row.actor_subject=actor
 AND grant_row.active AND grant_row.may_read
 AND NOT EXISTS (SELECT 1 FROM hft.p3_master_actor_grant_revocation rev
  WHERE rev.legal_entity_id=e AND rev.site_id=s AND rev.warehouse_id=w
   AND rev.actor_subject=actor);
 IF NOT FOUND THEN RAISE EXCEPTION 'P3_READ_PERSISTED_SCOPE_DENIED'; END IF;
 PERFORM 1 FROM hft.warehouse wh JOIN hft.site site
  ON site.legal_entity_id=wh.legal_entity_id AND site.id=wh.site_id
 JOIN hft.legal_entity le ON le.id=wh.legal_entity_id
 WHERE wh.legal_entity_id=e AND wh.site_id=s AND wh.warehouse_id=w
 AND wh.active AND site.active AND le.active;
 IF NOT FOUND THEN RAISE EXCEPTION 'P3_READ_SCOPE_INACTIVE'; END IF;
 IF q->>'intent' IN ('LIST','GET') THEN
  SELECT coalesce(pg_catalog.jsonb_agg(pg_catalog.to_jsonb(t)
   ORDER BY t.record_id),'[]'::jsonb) INTO rows_json
  FROM (SELECT record_id,kind,legal_entity_id,site_id,warehouse_id,
   version,active,master_values AS "values"
   FROM hft.p3_master_read_v1
   WHERE legal_entity_id=e AND kind=q->>'kind'
   AND site_id IN ('',s) AND warehouse_id IN ('',w)
   AND (q->>'intent'<>'GET' OR record_id=q->>'recordId')
   AND (q->>'intent'<>'LIST' OR
     (pg_catalog.strpos(pg_catalog.lower(record_id),pg_catalog.lower(q->>'search'))>0
     OR (q->>'kind' IN('SUPPLIER','ITEM') AND pg_catalog.strpos(pg_catalog.lower(coalesce(master_values->>'legalName',master_values->>'description','')),pg_catalog.lower(q->>'search'))>0)))
   ORDER BY record_id LIMIT 50) t;
 ELSIF q->>'intent'='ITEM_GALLERY' THEN
  -- This separate HFT media schema is governed and deliberately optional
  -- during Employee P3 qualification. It must exist before Item gallery use.
  IF pg_catalog.to_regclass('hft.item_version_photo_coverage_v1') IS NULL
  OR pg_catalog.to_regclass('hft.item_photo_asset') IS NULL
  OR pg_catalog.to_regclass('hft.item_version_photo_link_revocation') IS NULL
  THEN RAISE EXCEPTION 'P3_ITEM_GALLERY_CATALOG_NOT_QUALIFIED'; END IF;
  PERFORM 1 FROM hft.item AS i
  WHERE i.legal_entity_id=e AND i.item_code=q->>'recordId';
  IF NOT FOUND THEN RAISE EXCEPTION 'P3_ITEM_GALLERY_ITEM_NOT_FOUND'; END IF;
  SELECT pg_catalog.count(*) INTO version_count
  FROM hft.item_version_photo_coverage_v1 AS v
  WHERE v.legal_entity_id=e AND v.item_code=q->>'recordId';
  IF version_count=0 THEN RAISE EXCEPTION 'P3_ITEM_VERSION_CENSUS_NOT_VERIFIED'; END IF;
  IF version_count>500 THEN RAISE EXCEPTION 'P3_ITEM_VERSION_CENSUS_TOO_LARGE'; END IF;
  -- Exactly one response record, with ALL product versions (including retired).
  -- Do not truncate a version list and call partial coverage complete.
  SELECT coalesce(pg_catalog.jsonb_agg(
    pg_catalog.jsonb_build_object(
     'versionCode',v.version_code,'state',v.state,
     'linkedCount',v.linked_count,'primaryLinkedCount',v.primary_link_count,
     'approvedCount',v.approved_count,
     'approvedPrimaryCount',v.approved_primary_count,
     'photos',coalesce((
       SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object(
        'mediaId',p.media_id::text,'versionCode',l.version_code,
        'role',l.photo_role,'sha256',p.sha256,'mimeType',p.mime_type,
        'byteSize',p.byte_size,'width',p.width,'height',p.height,
        'storageKey',p.storage_key,'source',p.source,
        'rightsEvidenceSha256',p.rights_evidence_sha256,
        'verification',p.review_state)
        ORDER BY l.photo_role,p.media_id)
       FROM hft.item_version_photo_link AS l
       JOIN hft.item_photo_asset AS p
        ON p.legal_entity_id=l.legal_entity_id AND p.item_code=l.item_code
        AND p.captured_version_code=l.version_code AND p.media_id=l.media_id
       WHERE l.legal_entity_id=v.legal_entity_id AND l.item_code=v.item_code
        AND l.version_code=v.version_code AND l.active
        AND p.review_state='APPROVED'
        AND p.rights_evidence_sha256 IS NOT NULL
        AND p.verified_by IS NOT NULL AND p.verified_at IS NOT NULL
        AND NOT EXISTS(SELECT 1 FROM hft.item_version_photo_link_revocation AS rev
         WHERE rev.legal_entity_id=l.legal_entity_id AND rev.item_code=l.item_code
           AND rev.version_code=l.version_code AND rev.media_id=l.media_id)
      ),'[]'::jsonb))
    ORDER BY v.version_code),'[]'::jsonb)
    INTO version_rows
  FROM hft.item_version_photo_coverage_v1 AS v
  WHERE v.legal_entity_id=e AND v.item_code=q->>'recordId';
  rows_json:=pg_catalog.jsonb_build_array(pg_catalog.jsonb_build_object(
   'legal_entity_id',e,'site_id','','warehouse_id','',
   'kind','ITEM','record_id',q->>'recordId','versions',version_rows));
 ELSIF q->>'intent'='REQUESTS' THEN
  SELECT coalesce(pg_catalog.jsonb_agg(pg_catalog.to_jsonb(t)
   ORDER BY t.requested_at DESC,t.request_id DESC),'[]'::jsonb) INTO rows_json
  FROM (SELECT request_id::text AS request_id,kind,operation,record_id,
   expected_version,state,reason,requested_at,requester_subject,
   legal_entity_id,site_id,warehouse_id,payload_sha256
   FROM hft.p3_master_request_status_v1
   WHERE legal_entity_id=e AND site_id=s AND warehouse_id=w
     AND kind=q->>'kind' AND requester_subject=actor
   ORDER BY requested_at DESC,request_id DESC LIMIT 50) t;
 ELSIF q->>'intent'='REVIEW_QUEUE' THEN
  -- P2 human IDs prevent two login aliases being counted as two people.
  -- A reviewer sees only pending Employee requests they are eligible to
  -- decide, under a currently effective action-specific policy.
  SELECT l.person_id INTO decision_person FROM hft.approval_human_login l
  JOIN hft.approval_human h ON h.legal_entity_id=l.legal_entity_id
  AND h.person_id=l.person_id
  WHERE l.legal_entity_id=e AND l.actor_subject=actor
  AND h.revoked_at IS NULL AND h.valid_from<=pg_catalog.clock_timestamp()
  AND h.valid_until>pg_catalog.clock_timestamp()
  AND NOT EXISTS(SELECT 1 FROM hft.approval_human_revocation hr
    WHERE hr.legal_entity_id=e AND hr.person_id=h.person_id);
  IF decision_person IS NULL THEN RAISE EXCEPTION 'P3_REVIEWER_IDENTITY_NOT_VERIFIED'; END IF;
  SELECT coalesce(pg_catalog.jsonb_agg(pg_catalog.to_jsonb(t)
   ORDER BY t.requested_at DESC,t.request_id DESC),'[]'::jsonb) INTO rows_json
  FROM (
  SELECT r.request_id::text AS request_id,r.legal_entity_id,r.site_id,
   r.warehouse_id,r.kind,r.operation,r.record_id,r.expected_version,
   r.reason,r.requested_at,r.requester_subject,r.payload_sha256,
   r.proposed_values,pol.policy_revision::text AS policy_revision,
   'PENDING_APPROVAL'::text AS state
  FROM hft.p3_master_change_request r
  JOIN hft.approval_human_login maker ON maker.legal_entity_id=r.legal_entity_id
   AND maker.actor_subject=r.requester_subject
  JOIN hft.p3_master_action_policy pol ON pol.legal_entity_id=r.legal_entity_id
   AND pol.site_id=r.site_id AND pol.warehouse_id=r.warehouse_id
   AND pol.kind=r.kind AND pol.operation=r.operation
   AND pol.policy_revision=(SELECT pg_catalog.max(p2.policy_revision)
     FROM hft.p3_master_action_policy p2
     WHERE p2.legal_entity_id=pol.legal_entity_id AND p2.site_id=pol.site_id
     AND p2.warehouse_id=pol.warehouse_id AND p2.kind=pol.kind
     AND p2.operation=pol.operation)
  JOIN hft.p3_master_approver_qualification qual ON
   qual.legal_entity_id=r.legal_entity_id AND qual.site_id=r.site_id
   AND qual.warehouse_id=r.warehouse_id AND qual.kind=r.kind
   AND qual.operation=r.operation AND qual.person_id=decision_person
  WHERE r.legal_entity_id=e AND r.site_id=s AND r.warehouse_id=w
   AND r.kind=q->>'kind' AND maker.person_id<>decision_person
   AND (r.kind='EMPLOYEE' OR (r.kind='SUPPLIER' AND r.operation IN('CREATE','EDIT','ACTIVATE'))
    OR (r.kind='ITEM' AND r.operation IN('CREATE','EDIT') AND r.proposed_values?'description'))
   AND pol.allow_action AND pol.require_independent_person
   AND NOT pol.require_checker
   AND pol.valid_from<=pg_catalog.clock_timestamp()
   AND pol.valid_until>pg_catalog.clock_timestamp()
   AND qual.valid_from<=pg_catalog.clock_timestamp()
   AND qual.valid_until>pg_catalog.clock_timestamp()
   AND NOT EXISTS(SELECT 1 FROM hft.p3_master_qualification_revocation rev
     WHERE rev.legal_entity_id=e AND rev.site_id=s AND rev.warehouse_id=w
       AND rev.person_id=decision_person AND rev.kind=r.kind
       AND rev.operation=r.operation)
   AND NOT EXISTS(SELECT 1 FROM hft.p3_master_decision d
      WHERE d.request_id=r.request_id)
  ORDER BY r.requested_at DESC,r.request_id DESC LIMIT 50
  ) t;
 ELSE RAISE EXCEPTION 'P3_READ_INTENT_DENIED'; END IF;
 RETURN pg_catalog.jsonb_build_object('state','AVAILABLE','records',rows_json);
END $hf113_old_2$) THEN RAISE EXCEPTION 'HF113_NATIVE_BASELINE_2_DENIED'; END IF;
 IF NOT EXISTS(SELECT 1 FROM pg_proc p WHERE p.oid='hft.p3_nonemployee_decision_fields_v1(jsonb)'::regprocedure AND p.prosrc=$hf113_old_3$
DECLARE keys text[]:=ARRAY['decisionVersion','kind','requestId',
 'requestPayloadSha256','recordId','expectedVersion','policyRevision',
 'decision','evidenceSha256','reason','legalEntityId','siteId','warehouseId'];
 k text;
BEGIN
 IF pg_catalog.jsonb_typeof(d)<>'object' OR
    (SELECT count(*) FROM pg_catalog.jsonb_object_keys(d))<>13
 THEN RAISE EXCEPTION 'P3_R77_NONEMPLOYEE_EXACT_DECISION_FIELDS'; END IF;
 FOREACH k IN ARRAY keys LOOP
  IF NOT(d?k) OR pg_catalog.jsonb_typeof(d->k)<>'string'
  THEN RAISE EXCEPTION 'P3_R77_NONEMPLOYEE_DECISION_FIELD_INVALID:%',k; END IF;
 END LOOP;
 IF d->>'decisionVersion'<>'HFT-R1-P3-NONEMPLOYEE-DECISION-V1'
 OR d->>'kind' NOT IN('ITEM','SUPPLIER','WAREHOUSE','LOCATION')
 OR d->>'decision' NOT IN('APPROVED','DENIED')
 OR d->>'requestId' !~ '^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'
 OR d->>'requestPayloadSha256' !~ '^[0-9a-f]{64}$'
 OR d->>'evidenceSha256' !~ '^[0-9a-f]{64}$'
 OR d->>'expectedVersion' !~ '^(0|[1-9][0-9]{0,17})$'
 OR d->>'policyRevision' !~ '^[1-9][0-9]{0,17}$'
 OR pg_catalog.length(d->>'reason') NOT BETWEEN 8 AND 300
 OR pg_catalog.btrim(d->>'reason')<>d->>'reason'
 THEN RAISE EXCEPTION 'P3_R77_NONEMPLOYEE_DECISION_INVALID'; END IF;
 FOREACH k IN ARRAY ARRAY['recordId','legalEntityId','siteId','warehouseId'] LOOP
  IF d->>k !~ '^[A-Z0-9][A-Z0-9._-]{1,63}$'
  THEN RAISE EXCEPTION 'P3_R77_NONEMPLOYEE_SCOPE_ID_INVALID:%',k; END IF;
 END LOOP;
 RETURN ARRAY(SELECT d->>v.field FROM
   pg_catalog.unnest(keys) WITH ORDINALITY v(field,ord) ORDER BY v.ord);
END $hf113_old_3$) THEN RAISE EXCEPTION 'HF113_NATIVE_BASELINE_3_DENIED'; END IF;
 IF NOT EXISTS(SELECT 1 FROM pg_proc p WHERE p.oid='hft.p3_decide_apply_nonemployee_v1(jsonb,jsonb)'::regprocedure AND p.prosrc=$hf113_old_4$
DECLARE
 e text:=d->>'legalEntityId'; s text:=d->>'siteId';
 w text:=d->>'warehouseId'; actor text;
 req hft.p3_master_change_request%ROWTYPE;
 policy hft.p3_master_action_policy%ROWTYPE;
 k hft_secret.p3_master_decision_key%ROWTYPE;
 prior jsonb;after_value jsonb; applied_version bigint;
 prior_version bigint; prior_active boolean;
 maker_person text;reviewer_person text;updated_count integer;
 digest text;mac_expected bytea;mac_given bytea;diff integer:=0;
 i integer;v integer;issued bigint;expires bigint;now_epoch bigint;
 result_id text; parent text;
BEGIN
 IF pg_catalog.current_setting('transaction_isolation')<>'serializable'
 OR NOT pg_catalog.pg_has_role(session_user,'hft_r1_p3_master_runtime','MEMBER')
 OR pg_catalog.pg_has_role(session_user,'hft_r1_p3_master_owner','MEMBER')
 OR pg_catalog.pg_has_role(session_user,'hft_engineering','MEMBER')
 OR pg_catalog.pg_has_role(session_user,'hft_r1_posting_owner','MEMBER')
 OR pg_catalog.pg_has_role(session_user,'hft_r1_governance_issuer','MEMBER')
 THEN RAISE EXCEPTION 'P3_R77_RESTRICTED_RUNTIME_REQUIRED'; END IF;
 PERFORM hft.p3_nonemployee_decision_fields_v1(d);
 digest:=hft.p3_nonemployee_decision_digest_v1(d);
 PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(
  'HFT:GATE:'||e||':'||s||':'||w,0));
 PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(
  'HFT:P3:MASTER:'||e||':'||(d->>'kind')||':'||(d->>'recordId'),0));
 SELECT * INTO req FROM hft.p3_master_change_request r
 WHERE r.request_id=(d->>'requestId')::uuid AND r.legal_entity_id=e
 AND r.site_id=s AND r.warehouse_id=w AND r.kind=d->>'kind'
 AND r.record_id=d->>'recordId'
 AND r.expected_version=(d->>'expectedVersion')::bigint
 AND r.payload_sha256=d->>'requestPayloadSha256' FOR UPDATE;
 IF req.request_id IS NULL OR
 EXISTS(SELECT 1 FROM hft.p3_master_decision dec WHERE dec.request_id=req.request_id)
 OR EXISTS(SELECT 1 FROM hft.p3_master_revision rev WHERE rev.request_id=req.request_id)
 THEN RAISE EXCEPTION 'P3_R77_SOURCE_ALREADY_DECIDED_OR_UNVERIFIED'; END IF;
 SELECT * INTO policy FROM hft.p3_master_action_policy pol
 WHERE pol.legal_entity_id=e AND pol.site_id=s AND pol.warehouse_id=w
 AND pol.kind=req.kind AND pol.operation=req.operation
 ORDER BY pol.policy_revision DESC LIMIT 1 FOR SHARE;
 IF policy.policy_revision IS NULL OR NOT policy.allow_action
 OR NOT policy.require_independent_person OR policy.require_checker
 OR policy.policy_revision::text<>d->>'policyRevision'
 OR pg_catalog.clock_timestamp()<policy.valid_from
 OR pg_catalog.clock_timestamp()>=policy.valid_until
 THEN RAISE EXCEPTION 'P3_R77_INDEPENDENT_POLICY_REQUIRED'; END IF;
 -- A checker-required policy remains DENIED until a separately qualified
 -- signed checker attestation and immutable chain exist. Never waive it.
 PERFORM 1 FROM hft.warehouse anchor
 JOIN hft.site site ON site.legal_entity_id=anchor.legal_entity_id
  AND site.id=anchor.site_id
 JOIN hft.legal_entity legal ON legal.id=anchor.legal_entity_id
 WHERE anchor.legal_entity_id=e AND anchor.site_id=s AND anchor.warehouse_id=w
 AND anchor.active AND site.active AND legal.active FOR SHARE OF anchor,site,legal;
 IF NOT FOUND THEN RAISE EXCEPTION 'P3_R77_ACTIVE_ANCHOR_REQUIRED'; END IF;
 IF pg_catalog.jsonb_typeof(proof)<>'object' OR
  (SELECT count(*) FROM pg_catalog.jsonb_object_keys(proof))<>9
 OR proof->>'proofVersion'<>'HFT-R1-P3-NONEMPLOYEE-DECISION-HMAC-V1'
 OR proof->>'actorSubject' !~ '^[A-Za-z0-9][A-Za-z0-9._:-]{1,127}$'
 OR proof->>'sessionId' !~ '^[A-Za-z0-9][A-Za-z0-9._:-]{1,127}$'
 OR proof->>'nonce' !~ '^[0-9a-f]{48}$'
 OR proof->>'macSha256' !~ '^[0-9a-f]{64}$'
 OR proof->>'payloadSha256' IS DISTINCT FROM digest
 OR proof->>'issuedAt' !~ '^[1-9][0-9]{0,18}$'
 OR proof->>'expiresAt' !~ '^[1-9][0-9]{0,18}$'
 OR proof->>'keyVersion' !~ '^[1-9][0-9]{0,8}$'
 THEN RAISE EXCEPTION 'P3_R77_SIGNED_PROOF_FORMAT_INVALID'; END IF;
 actor:=proof->>'actorSubject';
 issued:=(proof->>'issuedAt')::bigint;expires:=(proof->>'expiresAt')::bigint;
 v:=(proof->>'keyVersion')::integer;
 now_epoch:=pg_catalog.floor(extract(epoch FROM pg_catalog.clock_timestamp()))::bigint;
 IF issued>now_epoch+30 OR expires<=now_epoch OR expires<=issued OR
 expires-issued>40 THEN RAISE EXCEPTION 'P3_R77_SIGNED_PROOF_EXPIRED'; END IF;
 SELECT * INTO k FROM hft_secret.p3_master_decision_key
 WHERE key_version=v FOR SHARE;
 IF k.key_version IS NULL OR k.revoked_at IS NOT NULL OR
 pg_catalog.clock_timestamp()<k.not_before OR
 pg_catalog.clock_timestamp()>=k.not_after
 THEN RAISE EXCEPTION 'P3_R77_SIGNING_KEY_NOT_AUTHORIZED'; END IF;
 mac_expected:=hft_crypto.hmac(hft.p2_length_prefixed_v1(ARRAY[
  proof->>'proofVersion',actor,proof->>'sessionId',digest,
  proof->>'issuedAt',proof->>'expiresAt',proof->>'nonce',
  proof->>'keyVersion']),k.key_bytes,'sha256');
 mac_given:=pg_catalog.decode(proof->>'macSha256','hex');
 IF pg_catalog.octet_length(mac_expected)<>32 OR
  pg_catalog.octet_length(mac_given)<>32
 THEN RAISE EXCEPTION 'P3_R77_HMAC_SIZE_DENIED'; END IF;
 FOR i IN 0..31 LOOP
  diff:=diff | (pg_catalog.get_byte(mac_expected,i) #
                pg_catalog.get_byte(mac_given,i));
 END LOOP;
 IF diff<>0 THEN RAISE EXCEPTION 'P3_R77_HMAC_MISMATCH'; END IF;
 PERFORM 1 FROM hft.posting_session ss
 WHERE ss.session_id=proof->>'sessionId' AND ss.actor_subject=actor
 AND ss.revoked_at IS NULL AND ss.expires_at>pg_catalog.clock_timestamp()
 FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'P3_R77_REVIEWER_SESSION_REVOKED'; END IF;
 SELECT hm.person_id INTO maker_person FROM hft.approval_human_login hm
 JOIN hft.approval_human human
 ON human.legal_entity_id=hm.legal_entity_id AND human.person_id=hm.person_id
 WHERE hm.legal_entity_id=e AND hm.actor_subject=req.requester_subject
 AND human.revoked_at IS NULL AND human.valid_from<=pg_catalog.clock_timestamp()
 AND human.valid_until>pg_catalog.clock_timestamp();
 SELECT hm.person_id INTO reviewer_person FROM hft.approval_human_login hm
 JOIN hft.approval_human human
 ON human.legal_entity_id=hm.legal_entity_id AND human.person_id=hm.person_id
 JOIN hft.p3_master_approver_qualification qual
 ON qual.legal_entity_id=hm.legal_entity_id AND qual.person_id=hm.person_id
 AND qual.site_id=s AND qual.warehouse_id=w AND qual.kind=req.kind
 AND qual.operation=req.operation
 WHERE hm.legal_entity_id=e AND hm.actor_subject=actor
 AND human.revoked_at IS NULL
 AND human.valid_from<=pg_catalog.clock_timestamp()
 AND human.valid_until>pg_catalog.clock_timestamp()
 AND qual.valid_from<=pg_catalog.clock_timestamp()
 AND qual.valid_until>pg_catalog.clock_timestamp()
 AND NOT EXISTS(SELECT 1 FROM hft.p3_master_qualification_revocation rev
 WHERE rev.legal_entity_id=e AND rev.site_id=s AND rev.warehouse_id=w
 AND rev.person_id=hm.person_id AND rev.kind=req.kind
 AND rev.operation=req.operation);
 IF maker_person IS NULL OR reviewer_person IS NULL OR
 maker_person=reviewer_person OR req.requester_subject=actor OR
 EXISTS(SELECT 1 FROM hft.approval_human_revocation rr
 WHERE rr.legal_entity_id=e AND rr.person_id IN(maker_person,reviewer_person))
 THEN RAISE EXCEPTION 'P3_R77_INDEPENDENT_HUMAN_REVIEW_REQUIRED'; END IF;
 PERFORM 1 FROM hft.p3_master_actor_grant g
 WHERE g.legal_entity_id=e AND g.site_id=s AND g.warehouse_id=w
 AND g.actor_subject=actor AND g.active AND g.may_read AND
 NOT EXISTS(SELECT 1 FROM hft.p3_master_actor_grant_revocation rev
 WHERE rev.legal_entity_id=e AND rev.site_id=s
 AND rev.warehouse_id=w AND rev.actor_subject=actor);
 IF NOT FOUND THEN RAISE EXCEPTION 'P3_R77_REVIEWER_SCOPE_NOT_GRANTED'; END IF;
 -- Identity state is loaded under the same advisory lock as P3 submission.
 SELECT master_row.version,master_row.active,pg_catalog.to_jsonb(master_row)
 INTO prior_version,prior_active,prior FROM hft.p3_master_read_v1 master_row
 WHERE master_row.legal_entity_id=e AND master_row.kind=req.kind AND master_row.record_id=req.record_id
 AND master_row.site_id IN('',s) AND master_row.warehouse_id IN('',w);
 IF req.operation='CREATE' THEN
  IF prior_version IS NOT NULL OR req.expected_version<>0
  THEN RAISE EXCEPTION 'P3_R77_DUPLICATE_MASTER_IDENTITY'; END IF;
 ELSE
  IF prior_version IS NULL OR prior_version<>req.expected_version OR
   (req.operation='ACTIVATE' AND prior_active) OR
   (req.operation='DEACTIVATE' AND NOT prior_active)
  THEN RAISE EXCEPTION 'P3_R77_STALE_MASTER_REVISION_OR_STATE'; END IF;
 END IF;
 IF req.kind='WAREHOUSE' AND req.operation='CREATE'
 THEN RAISE EXCEPTION 'P3_R77_FIRST_OR_NEW_WAREHOUSE_REQUIRES_SEPARATE_BOOTSTRAP'; END IF;
 IF req.kind='LOCATION' AND req.operation IN('EDIT','DEACTIVATE')
  AND EXISTS(SELECT 1 FROM hft.stock_account stock
   WHERE stock.legal_entity_id=e AND stock.warehouse_id=w
   AND stock.location_key=req.record_id)
 THEN RAISE EXCEPTION 'P3_R77_LOCATION_HAS_PROTECTED_STOCK_HISTORY'; END IF;
 IF req.kind='ITEM' AND req.operation IN('EDIT','DEACTIVATE')
 AND (EXISTS(SELECT 1 FROM hft.stock_command sc
   WHERE sc.legal_entity_id=e AND sc.item_code=req.record_id)
 OR EXISTS(SELECT 1 FROM hft.stock_account a
   WHERE a.legal_entity_id=e AND a.item_code=req.record_id)
 OR EXISTS(SELECT 1 FROM hft.serial_registry serial
   WHERE serial.legal_entity_id=e AND serial.item_code=req.record_id)
 OR EXISTS(SELECT 1 FROM hft.grn_line grn
   WHERE grn.legal_entity_id=e AND grn.item_code=req.record_id))
 THEN RAISE EXCEPTION 'P3_R77_ITEM_HAS_PROTECTED_STOCK_HISTORY'; END IF;
 IF req.kind='ITEM' AND req.operation='ACTIVATE' AND
  (pg_catalog.to_regclass('hft.item_version_photo_coverage_v1') IS NULL
   OR NOT EXISTS(SELECT 1 FROM hft.item_version_photo_coverage_v1 photo
    WHERE photo.legal_entity_id=e AND photo.item_code=req.record_id
    AND photo.state='ACTIVE' AND photo.approved_primary_count=1))
 THEN RAISE EXCEPTION 'P3_R77_ITEM_VERSION_PRIMARY_PHOTO_REQUIRED'; END IF;
 IF req.kind='WAREHOUSE' AND req.operation='DEACTIVATE'
 AND (EXISTS(SELECT 1 FROM hft.stock_account acct
   WHERE acct.legal_entity_id=e AND acct.warehouse_id=w)
 OR EXISTS(SELECT 1 FROM hft.location loc
   WHERE loc.legal_entity_id=e AND loc.warehouse_id=w AND loc.active)
 OR EXISTS(SELECT 1 FROM hft.grn doc
   WHERE doc.legal_entity_id=e AND doc.warehouse_id=w))
 THEN RAISE EXCEPTION 'P3_R77_WAREHOUSE_OPERATIONAL_HISTORY_HOLD'; END IF;
 IF req.kind='LOCATION' AND req.operation='ACTIVATE'
 THEN RAISE EXCEPTION 'P3_R77_LOCATION_P0_CERTIFICATION_APPLY_NOT_QUALIFIED'; END IF;
 IF req.kind='LOCATION' THEN
  parent:=COALESCE(req.proposed_values->>'parentLocationId','');
  IF req.operation IN('CREATE','EDIT') THEN
   IF parent=req.record_id THEN
    RAISE EXCEPTION 'P3_R77_LOCATION_SELF_PARENT_DENIED'; END IF;
   IF parent<>'' AND NOT EXISTS(
    SELECT 1 FROM hft.location loc
    WHERE loc.legal_entity_id=e AND loc.warehouse_id=w
    AND loc.location_id=parent AND loc.active)
   THEN RAISE EXCEPTION 'P3_R77_LOCATION_PARENT_NOT_ACTIVE'; END IF;
   -- Recursive walk of the proposed parent chain. A direct/self/indirect
   -- cycle is denied before the UPDATE, not repaired after posting.
   IF parent<>'' AND req.operation='EDIT' AND EXISTS(
    WITH RECURSIVE ancestor AS (
      SELECT l.location_id,l.parent_location_id,
       ARRAY[l.location_id]::text[] AS visited
      FROM hft.location l WHERE l.legal_entity_id=e
       AND l.warehouse_id=w AND l.location_id=parent
      UNION ALL
      SELECT l.location_id,l.parent_location_id,
       a.visited||l.location_id
      FROM ancestor a JOIN hft.location l
       ON l.legal_entity_id=e AND l.warehouse_id=w
       AND l.location_id=a.parent_location_id
      WHERE NOT l.location_id=ANY(a.visited)
    )
    SELECT 1 FROM ancestor WHERE location_id=req.record_id)
   THEN RAISE EXCEPTION 'P3_R77_LOCATION_INDIRECT_PARENT_CYCLE'; END IF;
  END IF;
  IF req.operation='DEACTIVATE' AND EXISTS(
   SELECT 1 FROM hft.location child WHERE child.legal_entity_id=e
   AND child.warehouse_id=w AND child.parent_location_id=req.record_id
   AND child.active)
  THEN RAISE EXCEPTION 'P3_R77_LOCATION_HAS_ACTIVE_CHILDREN'; END IF;
 END IF;
 IF d->>'decision'='APPROVED' THEN
  -- The master remains INACTIVE after CREATE. No stock effect is possible.
  IF req.kind='ITEM' THEN
   IF req.operation='CREATE' THEN
    INSERT INTO hft.item(legal_entity_id,item_code,uom,control_type,active,version,description)
    VALUES(e,req.record_id,req.proposed_values->>'uom',
     req.proposed_values->>'controlType',false,1,req.proposed_values->>'description');
   ELSIF req.operation='EDIT' THEN
    UPDATE hft.item SET uom=req.proposed_values->>'uom',
      control_type=req.proposed_values->>'controlType',version=version+1,
      description=CASE WHEN req.proposed_values?'description' THEN req.proposed_values->>'description' ELSE description END
    WHERE legal_entity_id=e AND item_code=req.record_id
      AND version=req.expected_version;
   ELSE
    UPDATE hft.item SET active=(req.operation='ACTIVATE'),version=version+1
    WHERE legal_entity_id=e AND item_code=req.record_id
      AND version=req.expected_version;
   END IF;
  ELSIF req.kind='SUPPLIER' THEN
   IF req.operation='CREATE' THEN
    INSERT INTO hft.supplier(legal_entity_id,supplier_id,legal_name,active,version)
    VALUES(e,req.record_id,req.proposed_values->>'legalName',false,1);
   ELSIF req.operation='EDIT' THEN
    UPDATE hft.supplier SET legal_name=req.proposed_values->>'legalName',
     version=version+1 WHERE legal_entity_id=e AND supplier_id=req.record_id
     AND version=req.expected_version;
   ELSE
    UPDATE hft.supplier SET active=(req.operation='ACTIVATE'),version=version+1
    WHERE legal_entity_id=e AND supplier_id=req.record_id
    AND version=req.expected_version;
   END IF;
  ELSIF req.kind='WAREHOUSE' THEN
   IF req.operation='EDIT' THEN
    IF req.proposed_values->>'siteId'<>s THEN
     RAISE EXCEPTION 'P3_R77_WAREHOUSE_SITE_REHOME_DENIED'; END IF;
    UPDATE hft.warehouse SET name=req.proposed_values->>'name',
     version=version+1 WHERE legal_entity_id=e AND warehouse_id=w
     AND site_id=s AND version=req.expected_version;
   ELSE
    UPDATE hft.warehouse SET active=(req.operation='ACTIVATE'),
      version=version+1 WHERE legal_entity_id=e AND warehouse_id=w
      AND site_id=s AND version=req.expected_version;
   END IF;
  ELSIF req.kind='LOCATION' THEN
   IF req.operation='CREATE' THEN
    INSERT INTO hft.location(legal_entity_id,warehouse_id,location_id,
      parent_location_id,active,version)
    VALUES(e,w,req.record_id,NULLIF(parent,''),false,1);
   ELSIF req.operation='EDIT' THEN
    UPDATE hft.location SET parent_location_id=NULLIF(parent,''),
     version=version+1 WHERE legal_entity_id=e AND warehouse_id=w
      AND location_id=req.record_id AND version=req.expected_version;
   ELSE
    UPDATE hft.location SET active=(req.operation='ACTIVATE'),version=version+1
    WHERE legal_entity_id=e AND warehouse_id=w AND location_id=req.record_id
    AND version=req.expected_version;
   END IF;
  END IF;
  GET DIAGNOSTICS updated_count=ROW_COUNT;
  IF updated_count<>1 THEN
   RAISE EXCEPTION 'P3_R77_MASTER_ATOMIC_COMPARE_AND_SET_FAILED'; END IF;
 END IF;
 -- Decision and its original nonce must be unique and immutable.
 INSERT INTO hft.p3_master_decision_nonce(key_version,nonce,request_id,
 payload_sha256,actor_subject,session_id,proof_mac_sha256)
 VALUES(v,proof->>'nonce',req.request_id,digest,actor,
 proof->>'sessionId',pg_catalog.encode(hft_crypto.digest(mac_given,'sha256'),'hex'));
 INSERT INTO hft.p3_master_decision(request_id,decision,approver_subject,
 approver_session_id,approver_person_id,policy_revision,
 request_payload_sha256,signed_decision_sha256,signed_proof_mac_sha256,
 evidence_sha256,reason)
 VALUES(req.request_id,d->>'decision',actor,proof->>'sessionId',
 reviewer_person,policy.policy_revision,req.payload_sha256,digest,
 pg_catalog.encode(hft_crypto.digest(mac_given,'sha256'),'hex'),
 d->>'evidenceSha256',d->>'reason');
 INSERT INTO hft.p3_master_audit(request_id,event_type,evidence_sha256,actor_subject)
 VALUES(req.request_id,CASE WHEN d->>'decision'='DENIED' THEN 'DENIED' ELSE 'APPROVED' END,
 digest,actor);
 IF d->>'decision'='DENIED' THEN
  RETURN pg_catalog.jsonb_build_object('state','DENIED','kind',req.kind,
   'requestId',req.request_id::text,'recordId',req.record_id,
   'version',NULL,'active',NULL);
 END IF;
 SELECT master_row.version,master_row.active,pg_catalog.to_jsonb(master_row)
 INTO applied_version,prior_active,after_value FROM hft.p3_master_read_v1 master_row
 WHERE master_row.legal_entity_id=e AND master_row.kind=req.kind AND master_row.record_id=req.record_id
 AND master_row.site_id IN('',s) AND master_row.warehouse_id IN('',w);
 IF applied_version IS NULL OR applied_version<>req.expected_version+1 OR
  (req.operation='CREATE' AND prior_active)
 THEN RAISE EXCEPTION 'P3_R77_APPLIED_REVISION_OR_INACTIVE_CREATE_FAILED'; END IF;
 INSERT INTO hft.p3_master_revision(legal_entity_id,kind,record_id,version,
  request_id,before_snapshot,after_snapshot,actor_subject)
 VALUES(e,req.kind,req.record_id,applied_version,req.request_id,
  prior,after_value,actor);
 INSERT INTO hft.p3_master_audit(request_id,event_type,evidence_sha256,actor_subject)
 VALUES(req.request_id,'APPLIED',pg_catalog.encode(hft_crypto.digest(
  pg_catalog.convert_to(after_value::text,'UTF8'),'sha256'),'hex'),actor);
 RETURN pg_catalog.jsonb_build_object('state','APPLIED','kind',req.kind,
  'requestId',req.request_id::text,'recordId',req.record_id,
  'version',applied_version::text,'active',prior_active);
END $hf113_old_4$) THEN RAISE EXCEPTION 'HF113_NATIVE_BASELINE_4_DENIED'; END IF;
 IF NOT EXISTS(SELECT 1 FROM pg_proc p WHERE p.oid='hft_p3_employee.execute_v1(text,jsonb,jsonb,jsonb,text)'::regprocedure AND p.prosrc=$hf113_old_5$
DECLARE
 action text:=CASE WHEN mode='OPEN_READ' THEN 'READ' ELSE mode END;
 e text:=a->>'legalEntityId';s text:=a->>'siteId';w text:=p->>'warehouseId';
 actor text:=a->>'subject';employee text:=a->>'employeeId';person text:=a->>'personId';
 master_kind text:=CASE WHEN mode='DECIDE' AND p->>'decisionVersion'='HFT-R1-P3-EMPLOYEE-DECISION-V1' THEN 'EMPLOYEE' ELSE p->>'kind' END;
 module_name text; pending_op text;
 sk bytea;expected bytea;given bytea;digest text;protocol text;field text;
 issued bigint;expires bigint;session_exp bigint;now_epoch bigint;keyver integer;i integer;diff integer:=0;
 ctx jsonb;required_perm text;session_key text;target hft.employee%ROWTYPE;mapping record;n integer;
BEGIN
 IF session_user<>'hft_r1_p3_employee_np_login' OR NOT pg_has_role(session_user,'hft_r1_p3_master_runtime','MEMBER')
 OR pg_has_role(session_user,'hft_r1_p3_master_runtime','SET') OR pg_has_role(session_user,'hft_r1_p3_master_runtime','USAGE')
 OR mode NOT IN('READ','OPEN_READ','SUBMIT','DECIDE','BIND')
 OR (mode='READ' AND (current_setting('transaction_read_only')<>'on' OR current_setting('transaction_isolation')<>'repeatable read'))
 OR (mode<>'READ' AND (current_setting('transaction_read_only')<>'off' OR current_setting('transaction_isolation')<>'serializable'))
 OR NOT EXISTS(SELECT 1 FROM pg_locks WHERE locktype='advisory' AND pid=pg_backend_pid() AND database=(SELECT oid FROM pg_database WHERE datname=current_database())
  AND classid=1212568624::oid AND objid=77::oid AND objsubid=2 AND granted AND (CASE WHEN execute_v1.mode='READ' THEN pg_locks.mode IN('ShareLock','ExclusiveLock') ELSE pg_locks.mode='ExclusiveLock' END))
 THEN RAISE EXCEPTION 'HF111_RUNTIME_FENCE_DENIED' USING ERRCODE='42501'; END IF;
 IF jsonb_typeof(a) IS DISTINCT FROM 'object' OR (SELECT count(*) FROM jsonb_object_keys(a))<>9
 OR jsonb_typeof(proof) IS DISTINCT FROM 'object' OR (SELECT count(*) FROM jsonb_object_keys(proof))<>9
 OR jsonb_typeof(p) IS DISTINCT FROM 'object' OR mac IS NULL OR mac!~'^[0-9a-f]{64}$'
 THEN RAISE EXCEPTION 'HF111_ENVELOPE_DENIED'; END IF;
 FOREACH field IN ARRAY ARRAY['legalEntityId','siteId','employeeId','subject','personId','loginVersion','employeeVersion','sessionId','expiresAt'] LOOP
  IF jsonb_typeof(a->field) IS DISTINCT FROM 'string' THEN RAISE EXCEPTION 'HF111_ENVELOPE_DENIED'; END IF;
 END LOOP;
 FOREACH field IN ARRAY ARRAY['proofVersion','actorSubject','sessionId','payloadSha256','issuedAt','expiresAt','nonce','keyVersion','macSha256'] LOOP
  IF jsonb_typeof(proof->field) IS DISTINCT FROM 'string' THEN RAISE EXCEPTION 'HF111_ENVELOPE_DENIED'; END IF;
 END LOOP;
 FOREACH field IN ARRAY ARRAY['legalEntityId','siteId','employeeId','subject','personId'] LOOP
  IF a->>field!~'^[A-Za-z0-9][A-Za-z0-9._:-]{1,127}$' THEN RAISE EXCEPTION 'HF111_ENVELOPE_DENIED'; END IF;
 END LOOP;
 IF e IS DISTINCT FROM p->>'legalEntityId' OR s IS DISTINCT FROM p->>'siteId' OR w IS NULL
 OR a->>'loginVersion'!~'^[1-9][0-9]{0,15}$' OR a->>'employeeVersion'!~'^[1-9][0-9]{0,15}$'
 OR a->>'sessionId'!~'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'
 OR a->>'expiresAt'!~'^[1-9][0-9]{0,11}$' OR proof->>'issuedAt'!~'^[1-9][0-9]{0,11}$' OR proof->>'expiresAt'!~'^[1-9][0-9]{0,11}$'
 OR proof->>'keyVersion'!~'^[1-9][0-9]{0,8}$' OR proof->>'nonce'!~'^[0-9a-f]{48}$'
 OR proof->>'macSha256'!~'^[0-9a-f]{64}$' OR proof->>'payloadSha256'!~'^[0-9a-f]{64}$'
 OR proof->>'actorSubject' IS DISTINCT FROM actor OR proof->>'sessionId' IS DISTINCT FROM 'HF111-P3-'||(a->>'sessionId')
 OR (master_kind='EMPLOYEE' AND action<>'READ' AND p->>'recordId'=employee)
 THEN RAISE EXCEPTION 'HF111_SCOPE_OR_SELF_CHANGE_DENIED' USING ERRCODE='42501'; END IF;
 IF master_kind IS NULL OR master_kind NOT IN('EMPLOYEE','ITEM','SUPPLIER')
 THEN RAISE EXCEPTION 'HF112_KIND_DENIED'; END IF;
 module_name:=CASE master_kind WHEN 'EMPLOYEE' THEN 'EMPLOYEES' WHEN 'ITEM' THEN 'ITEMS' ELSE 'SUPPLIERS' END;
 IF action='SUBMIT' THEN
  IF p->>'operation' NOT IN('CREATE','EDIT','ACTIVATE')
   OR (master_kind='ITEM' AND (p->>'operation' NOT IN('CREATE','EDIT') OR p->>'contractVersion'<>'HFT-R1-P3-ITEM-DESCRIPTION-V2'))
  THEN RAISE EXCEPTION 'HF112_MASTER_ACTION_DENIED'; END IF;
  digest:=hft.p3_master_digest_v1(p);protocol:='HFT-R1-P3-MASTER-HMAC-V1';
  required_perm:='module.'||module_name||CASE WHEN p->>'operation'='CREATE' THEN '.create' ELSE '.update' END;
 ELSIF action='DECIDE' THEN
  IF master_kind='EMPLOYEE' THEN
   digest:=hft.p3_employee_decision_digest_v1(p);protocol:='HFT-R1-P3-EMPLOYEE-DECISION-HMAC-V1';
  ELSE
   digest:=hft.p3_nonemployee_decision_digest_v1(p);protocol:='HFT-R1-P3-NONEMPLOYEE-DECISION-HMAC-V1';
  END IF;
  required_perm:='module.'||module_name||'.update';
 ELSIF action='READ' THEN
  IF p->>'intent' NOT IN('LIST','GET','REQUESTS','REVIEW_QUEUE') THEN RAISE EXCEPTION 'HF112_MASTER_ACTION_DENIED'; END IF;
  digest:=hft.p3_master_read_digest_v1(p);protocol:='HFT-R1-P3-MASTER-READ-HMAC-V1';required_perm:='module.'||module_name||'.read';
 ELSE
  IF master_kind<>'EMPLOYEE' THEN RAISE EXCEPTION 'HF112_MASTER_ACTION_DENIED'; END IF;
  IF (SELECT count(*) FROM jsonb_object_keys(p))<>8 THEN RAISE EXCEPTION 'HF111_INPUT_DENIED'; END IF;
  FOREACH field IN ARRAY ARRAY['requestId','kind','legalEntityId','siteId','warehouseId','recordId','expectedVersion','reason'] LOOP
   IF jsonb_typeof(p->field) IS DISTINCT FROM 'string' THEN RAISE EXCEPTION 'HF111_INPUT_DENIED'; END IF;
  END LOOP;
  IF p->>'kind'<>'EMPLOYEE' OR p->>'requestId'!~'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'
  OR p->>'recordId'!~'^[A-Z0-9][A-Z0-9._-]{1,63}$' OR p->>'expectedVersion'!~'^[1-9][0-9]{0,14}$'
  OR length(p->>'reason') NOT BETWEEN 8 AND 300 OR p->>'reason'<>btrim(p->>'reason') OR p->>'reason'~'[[:cntrl:]]'
  THEN RAISE EXCEPTION 'HF111_INPUT_DENIED'; END IF;
  digest:=encode(hft_crypto.digest(hft.p2_length_prefixed_v1(ARRAY['HFT-R1-P3-EMPLOYEE-BIND-V1',p->>'requestId',p->>'kind',e,s,w,p->>'recordId',p->>'expectedVersion',p->>'reason']),'sha256'),'hex');
  protocol:='HFT-R1-P3-EMPLOYEE-BIND-HMAC-V1';required_perm:='module.EMPLOYEES.update';
 END IF;
 IF proof->>'proofVersion' IS DISTINCT FROM protocol OR proof->>'payloadSha256' IS DISTINCT FROM digest THEN RAISE EXCEPTION 'HF111_PROOF_BINDING_DENIED'; END IF;
 now_epoch:=floor(extract(epoch FROM clock_timestamp()))::bigint;
 issued:=(proof->>'issuedAt')::bigint;expires:=(proof->>'expiresAt')::bigint;session_exp:=(a->>'expiresAt')::bigint;keyver:=(proof->>'keyVersion')::integer;
 IF issued>now_epoch+30 OR expires<=now_epoch OR expires<=issued OR expires-issued>35 OR expires>session_exp OR session_exp>now_epoch+630
 THEN RAISE EXCEPTION 'HF111_PROOF_EXPIRED'; END IF;
 IF action='DECIDE' THEN
  SELECT key_bytes INTO sk FROM hft_secret.p3_master_decision_key k WHERE k.key_version=keyver AND k.revoked_at IS NULL AND clock_timestamp()>=k.not_before AND clock_timestamp()<k.not_after;
 ELSE
  SELECT key_bytes INTO sk FROM hft_secret.p3_master_invocation_key k WHERE k.key_version=keyver AND k.revoked_at IS NULL AND clock_timestamp()>=k.not_before AND clock_timestamp()<k.not_after;
 END IF;
 IF sk IS NULL THEN RAISE EXCEPTION 'HF111_SIGNER_DENIED'; END IF;
 expected:=hft_crypto.hmac(hft.p2_length_prefixed_v1(ARRAY[protocol,actor,proof->>'sessionId',digest,proof->>'issuedAt',proof->>'expiresAt',proof->>'nonce',proof->>'keyVersion']),sk,'sha256');
 given:=decode(proof->>'macSha256','hex');
 FOR i IN 0..31 LOOP diff:=diff|(get_byte(expected,i)#get_byte(given,i)); END LOOP;
 expected:=hft_crypto.hmac(hft.p2_length_prefixed_v1(ARRAY['HFT-R1-HF111-EMPLOYEE-P3-SESSION-V1',action,e,s,employee,actor,person,a->>'loginVersion',a->>'employeeVersion',a->>'sessionId',a->>'expiresAt',
 protocol,actor,proof->>'sessionId',digest,proof->>'issuedAt',proof->>'expiresAt',proof->>'nonce',proof->>'keyVersion',proof->>'macSha256']),sk,'sha256');
 given:=decode(mac,'hex');
 FOR i IN 0..31 LOOP diff:=diff|(get_byte(expected,i)#get_byte(given,i)); END LOOP;
 IF diff<>0 THEN RAISE EXCEPTION 'HF111_SESSION_MAC_DENIED' USING ERRCODE='42501'; END IF;
 ctx:=hft_employee_login.employee_login_context_v1(e,employee,actor,person,(a->>'loginVersion')::bigint,(a->>'employeeVersion')::bigint);
 IF ctx->>'siteId' IS DISTINCT FROM s OR NOT EXISTS(
  SELECT 1 FROM jsonb_array_elements(ctx->'assignments') AS ass CROSS JOIN LATERAL jsonb_array_elements(ass->'periods') AS period
  WHERE ass->>'employeeId'=employee AND ass->'scope'->>'legalEntityId'=e AND ass->'scope'->>'siteId'=s AND ass->'scope'->>'warehouseId'=w
  AND (period->>'from')::timestamptz<=clock_timestamp() AND (period->>'to' IS NULL OR (period->>'to')::timestamptz>clock_timestamp())
  AND (period->'roles' @> '["OWNER_ADMIN"]'::jsonb OR (action<>'BIND' AND period->'modulePermissions' @> jsonb_build_array(required_perm) AND period->'modulePermissions' @> jsonb_build_array('module.'||module_name||'.read'))))
 THEN RAISE EXCEPTION 'HF111_CURRENT_ROLE_SCOPE_DENIED' USING ERRCODE='42501'; END IF;
 IF NOT EXISTS(SELECT 1 FROM hft.approval_human_login l JOIN hft.approval_human h USING(legal_entity_id,person_id)
  JOIN hft.employee_person_link link USING(legal_entity_id,person_id)
  WHERE l.legal_entity_id=e AND l.actor_subject=actor AND l.person_id=person AND link.employee_id=employee
  AND h.revoked_at IS NULL AND clock_timestamp()>=h.valid_from AND clock_timestamp()<h.valid_until AND clock_timestamp()>=link.valid_from AND clock_timestamp()<link.valid_until
  AND NOT EXISTS(SELECT 1 FROM hft.approval_human_revocation rev WHERE rev.legal_entity_id=e AND rev.person_id=person)
  AND NOT EXISTS(SELECT 1 FROM hft.employee_person_link_revocation rev WHERE rev.legal_entity_id=e AND rev.employee_id=employee))
 THEN RAISE EXCEPTION 'HF111_CANONICAL_PERSON_NOT_ADMITTED' USING ERRCODE='42501'; END IF;
 IF NOT EXISTS(SELECT 1 FROM hft.p3_master_actor_grant g WHERE g.legal_entity_id=e AND g.site_id=s AND g.warehouse_id=w AND g.actor_subject=actor AND g.active AND g.may_read
  AND (action NOT IN('SUBMIT','BIND') OR g.may_submit)
  AND NOT EXISTS(SELECT 1 FROM hft.p3_master_actor_grant_revocation rev WHERE rev.legal_entity_id=e AND rev.site_id=s AND rev.warehouse_id=w AND rev.actor_subject=actor))
 THEN RAISE EXCEPTION 'HF111_P3_SCOPE_DENIED' USING ERRCODE='42501'; END IF;
 session_key:=proof->>'sessionId';
 IF mode<>'READ' THEN
  INSERT INTO hft.posting_session(session_id,actor_subject,expires_at) VALUES(session_key,actor,to_timestamp(session_exp)) ON CONFLICT(session_id) DO NOTHING;
 END IF;
 IF NOT EXISTS(SELECT 1 FROM hft.posting_session ps WHERE ps.session_id=session_key AND ps.actor_subject=actor AND ps.expires_at=to_timestamp(session_exp) AND ps.revoked_at IS NULL AND ps.expires_at>clock_timestamp())
 THEN RAISE EXCEPTION 'HF111_SESSION_REVOKED_OR_CONFLICT' USING ERRCODE='42501'; END IF;
 IF mode='OPEN_READ' THEN RETURN jsonb_build_object('state','SESSION_ADMITTED'); END IF;
 IF action='READ' THEN RETURN hft.p3_read_masters_v1(p,proof); END IF;
 IF action='SUBMIT' THEN
  -- This slice admits description edits only; preserve existing literal UOM
  -- and tracking type. The original P3 compare-and-set still binds revision.
  IF master_kind='ITEM' AND p->>'operation'='EDIT' AND NOT EXISTS(
   SELECT 1 FROM hft.item i WHERE i.legal_entity_id=e AND i.item_code=p->>'recordId' AND i.version::text=p->>'expectedVersion'
   AND i.uom COLLATE "C"=(p->'values'->>'uom') COLLATE "C" AND i.control_type=p->'values'->>'controlType')
  THEN RAISE EXCEPTION 'HF112_ITEM_DESCRIPTION_ONLY'; END IF;
  RETURN jsonb_build_object('state','PENDING_APPROVAL','requestId',hft.p3_submit_master_change_v1(p,proof)::text);
 END IF;
 IF action='DECIDE' THEN
  IF master_kind='EMPLOYEE' THEN RETURN hft.p3_decide_apply_employee_v1(p,proof); END IF;
  SELECT r.operation INTO pending_op FROM hft.p3_master_change_request r WHERE r.request_id=(p->>'requestId')::uuid
   AND r.legal_entity_id=e AND r.site_id=s AND r.warehouse_id=w AND r.kind=master_kind AND r.record_id=p->>'recordId'
   AND r.expected_version::text=p->>'expectedVersion' AND r.payload_sha256=p->>'requestPayloadSha256'
   AND (master_kind<>'ITEM' OR (r.proposed_values?'description' AND (r.operation='CREATE' OR EXISTS(
    SELECT 1 FROM hft.item i WHERE i.legal_entity_id=e AND i.item_code=r.record_id AND i.version=r.expected_version
    AND i.uom COLLATE "C"=(r.proposed_values->>'uom') COLLATE "C" AND i.control_type=r.proposed_values->>'controlType'))));
  IF pending_op IS NULL OR pending_op NOT IN('CREATE','EDIT','ACTIVATE') OR (master_kind='ITEM' AND pending_op NOT IN('CREATE','EDIT'))
  THEN RAISE EXCEPTION 'HF112_MASTER_ACTION_DENIED'; END IF;
  RETURN hft.p3_decide_apply_nonemployee_v1(p,proof);
 END IF;
 -- Bind only already independently enrolled person evidence to an active,
 -- exact-revision employee. No subject/person/email/roles supplied by caller.
 SELECT * INTO target FROM hft.employee t WHERE t.legal_entity_id=e AND t.site_id=s AND t.employee_id=p->>'recordId' AND t.active AND t.version::text=p->>'expectedVersion';
 IF target.employee_id IS NULL OR NOT EXISTS(SELECT 1 FROM hft.employee_revision rev WHERE rev.legal_entity_id=e AND rev.employee_id=target.employee_id AND rev.version=target.version)
 THEN RAISE EXCEPTION 'HF111_TARGET_REVISION_DENIED'; END IF;
 SELECT count(*) INTO n FROM hft.employee_person_link link JOIN hft.approval_human h USING(legal_entity_id,person_id) JOIN hft.approval_human_login l USING(legal_entity_id,person_id)
 WHERE link.legal_entity_id=e AND link.employee_id=target.employee_id AND clock_timestamp()>=link.valid_from AND clock_timestamp()<link.valid_until
 AND h.revoked_at IS NULL AND clock_timestamp()>=h.valid_from AND clock_timestamp()<h.valid_until
 AND NOT EXISTS(SELECT 1 FROM hft.employee_person_link_revocation rev WHERE rev.legal_entity_id=e AND rev.employee_id=target.employee_id)
 AND NOT EXISTS(SELECT 1 FROM hft.approval_human_revocation rev WHERE rev.legal_entity_id=e AND rev.person_id=link.person_id);
 IF n<>1 THEN RAISE EXCEPTION 'HF111_TARGET_PERSON_EVIDENCE_REQUIRED'; END IF;
 SELECT link.person_id,l.actor_subject,link.identity_evidence_sha256 INTO STRICT mapping FROM hft.employee_person_link link JOIN hft.approval_human_login l USING(legal_entity_id,person_id)
 WHERE link.legal_entity_id=e AND link.employee_id=target.employee_id;
 IF mapping.person_id=person OR mapping.actor_subject=actor OR mapping.identity_evidence_sha256=repeat('0',64)
 OR EXISTS(SELECT 1 FROM hft_app_roles.identity_binding b WHERE b.person_id=mapping.person_id OR (b.legal_entity_id=e AND (b.employee_id=target.employee_id OR b.subject=mapping.actor_subject)))
 THEN RAISE EXCEPTION 'HF111_DUPLICATE_OR_SELF_BINDING_DENIED'; END IF;
 INSERT INTO hft_app_roles.identity_binding(subject,legal_entity_id,employee_id,person_id,active) VALUES(mapping.actor_subject,e,target.employee_id,mapping.person_id,true);
 INSERT INTO hft_p3_employee.binding_event(request_id,legal_entity_id,employee_id,employee_version,person_id,subject,actor_subject,actor_person_id,source_evidence_sha256,request_sha256,reason)
 VALUES((p->>'requestId')::uuid,e,target.employee_id,target.version,mapping.person_id,mapping.actor_subject,actor,person,mapping.identity_evidence_sha256,digest,p->>'reason');
 RETURN jsonb_build_object('state','BINDING_VERIFIED','employeeId',target.employee_id,'version',target.version::text,'emailRegistrationRequired',true,'rolesGranted',false);
END $hf113_old_5$) THEN RAISE EXCEPTION 'HF113_NATIVE_BASELINE_5_DENIED'; END IF;
 IF (SELECT count(*) FROM pg_trigger t WHERE t.tgrelid='hft.item_version_catalog'::regclass AND NOT t.tgisinternal)<>1
 OR NOT EXISTS(SELECT 1 FROM pg_trigger t JOIN pg_proc f ON f.oid=t.tgfoid WHERE t.tgrelid='hft.item_version_catalog'::regclass
 AND t.tgname='immutable_item_version_catalog' AND t.tgfoid='hft.deny_fact_mutation()'::regprocedure AND t.tgtype=27 AND t.tgenabled='O'
 AND t.tgattr::text='' AND t.tgqual IS NULL AND f.prosrc=E'\nBEGIN RAISE EXCEPTION ''IMMUTABLE_HFT_FACT''; END ')
 THEN RAISE EXCEPTION 'HF113_VERSION_TRIGGER_BASELINE_DENIED'; END IF;
END $hf113_preflight$;
CREATE TEMP VIEW hf113_expected_master_projection AS
 SELECT 'EMPLOYEE'::text kind,legal_entity_id,site_id,''::text warehouse_id,
 employee_id record_id,version,active,
 pg_catalog.jsonb_build_object('fullName',full_name,'department',department,
  'designation',designation,'siteId',site_id) AS master_values FROM hft.employee
 UNION ALL SELECT 'ITEM',legal_entity_id,''::text,''::text,item_code,
 version,active,pg_catalog.jsonb_build_object('uom',uom,'controlType',control_type)
 || CASE WHEN description IS NULL THEN '{}'::jsonb ELSE pg_catalog.jsonb_build_object('description',description) END
 FROM hft.item
 UNION ALL SELECT 'SUPPLIER',legal_entity_id,''::text,''::text,supplier_id,
 version,active,pg_catalog.jsonb_build_object('legalName',legal_name)
 FROM hft.supplier
 UNION ALL SELECT 'WAREHOUSE',legal_entity_id,site_id,warehouse_id,warehouse_id,
 version,active,pg_catalog.jsonb_build_object('name',name,'siteId',site_id)
 FROM hft.warehouse
 UNION ALL SELECT 'LOCATION',l.legal_entity_id,w.site_id,l.warehouse_id,l.location_id,
 l.version,l.active,pg_catalog.jsonb_build_object('parentLocationId',
 coalesce(l.parent_location_id,''))
 FROM hft.location l JOIN hft.warehouse w ON
 w.legal_entity_id=l.legal_entity_id AND w.warehouse_id=l.warehouse_id;
DO $view_preflight$ BEGIN
 IF pg_get_viewdef('hft.p3_master_read_v1'::regclass,false) IS DISTINCT FROM pg_get_viewdef('pg_temp.hf113_expected_master_projection'::regclass,false)
 THEN RAISE EXCEPTION 'HF113_MASTER_PROJECTION_BASELINE_DENIED'; END IF;
END $view_preflight$;
DROP VIEW pg_temp.hf113_expected_master_projection;
ALTER TABLE hft.p3_master_change_request DROP CONSTRAINT p3_master_change_request_kind_check;
ALTER TABLE hft.p3_master_change_request ADD CONSTRAINT p3_master_change_request_kind_check CHECK(kind IN('EMPLOYEE','ITEM','SUPPLIER','WAREHOUSE','LOCATION','ITEM_VERSION'));
ALTER TABLE hft.p3_master_action_policy DROP CONSTRAINT p3_master_action_policy_kind_check;
ALTER TABLE hft.p3_master_action_policy ADD CONSTRAINT p3_master_action_policy_kind_check CHECK(kind IN('EMPLOYEE','ITEM','SUPPLIER','WAREHOUSE','LOCATION','ITEM_VERSION'));
ALTER TABLE hft.p3_master_approver_qualification DROP CONSTRAINT p3_master_approver_qualification_kind_check;
ALTER TABLE hft.p3_master_approver_qualification ADD CONSTRAINT p3_master_approver_qualification_kind_check CHECK(kind IN('EMPLOYEE','ITEM','SUPPLIER','WAREHOUSE','LOCATION','ITEM_VERSION'));
CREATE OR REPLACE VIEW hft.p3_master_read_v1 AS
 SELECT 'EMPLOYEE'::text kind,legal_entity_id,site_id,''::text warehouse_id,
 employee_id record_id,version,active,
 pg_catalog.jsonb_build_object('fullName',full_name,'department',department,
  'designation',designation,'siteId',site_id) AS master_values FROM hft.employee
 UNION ALL SELECT 'ITEM',legal_entity_id,''::text,''::text,item_code,
 version,active,pg_catalog.jsonb_build_object('uom',uom,'controlType',control_type)
 || CASE WHEN description IS NULL THEN '{}'::jsonb ELSE pg_catalog.jsonb_build_object('description',description) END
 FROM hft.item
 UNION ALL SELECT 'SUPPLIER',legal_entity_id,''::text,''::text,supplier_id,
 version,active,pg_catalog.jsonb_build_object('legalName',legal_name)
 FROM hft.supplier
 UNION ALL SELECT 'WAREHOUSE',legal_entity_id,site_id,warehouse_id,warehouse_id,
 version,active,pg_catalog.jsonb_build_object('name',name,'siteId',site_id)
 FROM hft.warehouse
 UNION ALL SELECT 'LOCATION',l.legal_entity_id,w.site_id,l.warehouse_id,l.location_id,
 l.version,l.active,pg_catalog.jsonb_build_object('parentLocationId',
 coalesce(l.parent_location_id,''))
 FROM hft.location l JOIN hft.warehouse w ON
 w.legal_entity_id=l.legal_entity_id AND w.warehouse_id=l.warehouse_id
 UNION ALL SELECT 'ITEM_VERSION',v.legal_entity_id,''::text,''::text,upper(encode(sha256(hft.p2_length_prefixed_v1(ARRAY['HFT-R1-P3-ITEM-VERSION-IDENTITY-V1',v.legal_entity_id,v.item_code,v.version_code])),'hex')),
 (CASE v.state WHEN 'DRAFT' THEN 1 WHEN 'ACTIVE' THEN 2 ELSE 3 END)::bigint,v.state='ACTIVE',
 jsonb_build_object('itemCode',v.item_code,'versionCode',v.version_code,'state',v.state,'approvedPrimaryCount',c.approved_primary_count::text)
 FROM hft.item_version_catalog v JOIN hft.item_version_photo_coverage_v1 c USING(legal_entity_id,item_code,version_code);
CREATE OR REPLACE FUNCTION hft.p3_master_fields_v1(p jsonb) RETURNS text[]
 LANGUAGE plpgsql IMMUTABLE SET search_path=pg_catalog,pg_temp AS $p3fields$
DECLARE names text[]:=ARRAY['contractVersion','requestId','kind','operation',
 'legalEntityId','siteId','warehouseId','recordId','expectedVersion','reason','values'];
 extra text[];k text;result text[];v text;
BEGIN
 IF pg_catalog.jsonb_typeof(p)<>'object'
  OR (SELECT count(*) FROM pg_catalog.jsonb_object_keys(p))<>11
 THEN RAISE EXCEPTION 'P3_PAYLOAD_SHAPE_INVALID'; END IF;
 FOREACH k IN ARRAY names LOOP
  IF NOT (p?k) THEN RAISE EXCEPTION 'P3_FIELD_MISSING:%',k; END IF;
 END LOOP;
 IF (p->>'contractVersion' NOT IN ('HFT-R1-P3-MASTER-V1','HFT-R1-P3-ITEM-DESCRIPTION-V2','HFT-R1-P3-ITEM-VERSION-V3'))
 OR (p->>'contractVersion'='HFT-R1-P3-ITEM-DESCRIPTION-V2' AND
    (p->>'kind'<>'ITEM' OR p->>'operation' NOT IN ('CREATE','EDIT')))
 OR ((p->>'kind'='ITEM_VERSION') IS DISTINCT FROM (p->>'contractVersion'='HFT-R1-P3-ITEM-VERSION-V3'))
 OR (p->>'kind'='ITEM_VERSION' AND p->>'operation' NOT IN('CREATE','ACTIVATE','DEACTIVATE'))
  OR p->>'kind' NOT IN ('EMPLOYEE','ITEM','SUPPLIER','WAREHOUSE','LOCATION','ITEM_VERSION')
  OR p->>'operation' NOT IN ('CREATE','EDIT','ACTIVATE','DEACTIVATE')
  OR (p->>'requestId') !~ '^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'
 THEN RAISE EXCEPTION 'P3_PAYLOAD_ACTION_INVALID'; END IF;
 FOREACH k IN ARRAY ARRAY['legalEntityId','siteId','warehouseId','recordId'] LOOP
  IF pg_catalog.jsonb_typeof(p->k)<>'string' OR
   (p->>k) !~ '^[A-Z0-9][A-Z0-9._-]{1,63}$'
  THEN RAISE EXCEPTION 'P3_SCOPE_IDENTIFIER_INVALID:%',k; END IF;
 END LOOP;
 IF pg_catalog.jsonb_typeof(p->'expectedVersion')<>'string'
 OR (p->>'expectedVersion') !~ '^(0|[1-9][0-9]*)$'
 OR pg_catalog.length(p->>'expectedVersion')>19
 OR (p->>'expectedVersion')::numeric>9223372036854775807
 OR ((p->>'operation'='CREATE')<>(p->>'expectedVersion'='0'))
 THEN RAISE EXCEPTION 'P3_EXPECTED_VERSION_INVALID'; END IF;
 IF pg_catalog.jsonb_typeof(p->'reason')<>'string'
 OR pg_catalog.length(p->>'reason') NOT BETWEEN 8 AND 300
 OR pg_catalog.btrim(p->>'reason')<>p->>'reason'
 THEN RAISE EXCEPTION 'P3_REASON_INVALID'; END IF;
 IF pg_catalog.jsonb_typeof(p->'values')<>'object'
 THEN RAISE EXCEPTION 'P3_VALUES_SHAPE_INVALID'; END IF;
 extra:=CASE WHEN p->>'kind'='ITEM_VERSION' THEN ARRAY['itemCode','versionCode']
 WHEN p->>'operation' IN ('ACTIVATE','DEACTIVATE') THEN ARRAY[]::text[]
 WHEN p->>'kind'='EMPLOYEE' THEN ARRAY['fullName','department','designation','siteId']
 WHEN p->>'kind'='ITEM' AND p->>'contractVersion'='HFT-R1-P3-ITEM-DESCRIPTION-V2' THEN ARRAY['uom','controlType','description']
 WHEN p->>'kind'='ITEM' THEN ARRAY['uom','controlType']
 WHEN p->>'kind'='SUPPLIER' THEN ARRAY['legalName']
 WHEN p->>'kind'='WAREHOUSE' THEN ARRAY['name','siteId']
 ELSE ARRAY['parentLocationId'] END;
 IF (SELECT count(*) FROM pg_catalog.jsonb_object_keys(p->'values'))<>
    pg_catalog.cardinality(extra) THEN RAISE EXCEPTION 'P3_VALUES_COUNT_INVALID'; END IF;
 FOREACH k IN ARRAY extra LOOP
  IF NOT (p->'values'?k) OR pg_catalog.jsonb_typeof(p->'values'->k)<>'string'
  THEN RAISE EXCEPTION 'P3_VALUE_MISSING_OR_NOT_STRING:%',k; END IF;
  v:=p->'values'->>k;
  IF k='description' AND v ~ '[[:cntrl:]]'
  THEN RAISE EXCEPTION 'P3_ITEM_DESCRIPTION_INVALID'; END IF;
  IF NOT (k='parentLocationId' AND v='') AND
    (v='' OR pg_catalog.length(v)>160 OR v<>pg_catalog.btrim(v))
  THEN RAISE EXCEPTION 'P3_VALUE_INVALID:%',k; END IF;
  IF k='uom' AND v COLLATE "C" !~ '^[A-Za-z0-9][A-Za-z0-9._-]{1,63}$'
  THEN RAISE EXCEPTION 'P3_VALUE_REFERENCE_INVALID:%',k; END IF;
  IF k IN ('siteId','parentLocationId') AND v<>'' AND
    v !~ '^[A-Z0-9][A-Z0-9._-]{1,63}$'
  THEN RAISE EXCEPTION 'P3_VALUE_REFERENCE_INVALID:%',k; END IF;
 END LOOP;
 IF p->>'kind'='ITEM_VERSION' AND (
  p->'values'->>'itemCode' !~ '^[A-Z0-9][A-Z0-9._-]{1,63}$'
  OR p->'values'->>'versionCode' !~ '^[A-Z0-9][A-Z0-9._-]{0,63}$'
  OR p->>'recordId' IS DISTINCT FROM upper(encode(sha256(hft.p2_length_prefixed_v1(ARRAY['HFT-R1-P3-ITEM-VERSION-IDENTITY-V1',p->>'legalEntityId',p->'values'->>'itemCode',p->'values'->>'versionCode'])),'hex'))
  OR (p->>'operation'='ACTIVATE' AND p->>'expectedVersion'<>'1')
  OR (p->>'operation'='DEACTIVATE' AND p->>'expectedVersion'<>'2'))
 THEN RAISE EXCEPTION 'HF113_TYPED_VERSION_IDENTITY_DENIED'; END IF;
 IF p->>'kind'='ITEM' AND p->>'operation' IN ('CREATE','EDIT')
 AND p->'values'->>'controlType' NOT IN ('NONE','BATCH','SERIAL')
 THEN RAISE EXCEPTION 'P3_CONTROL_TYPE_INVALID'; END IF;
 IF p->>'kind'='WAREHOUSE' AND p->>'recordId'<>p->>'warehouseId'
 OR p->>'kind' IN ('EMPLOYEE','WAREHOUSE') AND p->>'operation' IN ('CREATE','EDIT')
   AND p->'values'->>'siteId'<>p->>'siteId'
 OR p->>'kind'='LOCATION' AND p->'values'->>'parentLocationId'=p->>'recordId'
 THEN RAISE EXCEPTION 'P3_SCOPE_FIELD_MISMATCH'; END IF;
 result:=ARRAY[p->>'contractVersion',p->>'requestId',p->>'kind',p->>'operation',
 p->>'legalEntityId',p->>'siteId',p->>'warehouseId',p->>'recordId',
 p->>'expectedVersion',p->>'reason'];
 RETURN result||ARRAY(SELECT p->'values'->>x.key
  FROM pg_catalog.unnest(extra) WITH ORDINALITY AS x(key,ordinality)
  ORDER BY x.ordinality);
END $p3fields$;
CREATE OR REPLACE FUNCTION hft.p3_master_read_fields_v1(q jsonb) RETURNS text[]
 LANGUAGE plpgsql IMMUTABLE SET search_path=pg_catalog,pg_temp AS $readfields$
DECLARE field text;expected text[]:=ARRAY['intent','kind','legalEntityId',
 'siteId','warehouseId','search'];v text;
BEGIN
 IF pg_catalog.jsonb_typeof(q)<>'object' THEN
  RAISE EXCEPTION 'P3_READ_SHAPE_INVALID'; END IF;
 IF q->>'intent' NOT IN ('LIST','GET','REQUESTS','REVIEW_QUEUE','ITEM_GALLERY')
  OR q->>'kind' NOT IN ('EMPLOYEE','ITEM','SUPPLIER','WAREHOUSE','LOCATION','ITEM_VERSION')
 THEN RAISE EXCEPTION 'P3_READ_KIND_INVALID'; END IF;
 IF q->>'intent'='REVIEW_QUEUE' AND q->>'kind' NOT IN('EMPLOYEE','SUPPLIER','ITEM','ITEM_VERSION')
 THEN RAISE EXCEPTION 'P3_EMPLOYEE_ONLY_REVIEW_QUEUE'; END IF;
 IF q->>'intent'='ITEM_GALLERY' AND q->>'kind'<>'ITEM'
 THEN RAISE EXCEPTION 'P3_ITEM_GALLERY_KIND_REQUIRED'; END IF;
 IF q->>'intent' IN ('GET','ITEM_GALLERY') THEN expected:=expected||ARRAY['recordId']; END IF;
 IF (SELECT count(*) FROM pg_catalog.jsonb_object_keys(q))<>pg_catalog.cardinality(expected)
 THEN RAISE EXCEPTION 'P3_READ_FIELD_COUNT_INVALID'; END IF;
 FOREACH field IN ARRAY expected LOOP
  IF NOT (q?field) OR pg_catalog.jsonb_typeof(q->field)<>'string'
  THEN RAISE EXCEPTION 'P3_READ_FIELD_MISSING:%',field; END IF;
 END LOOP;
 FOREACH field IN ARRAY ARRAY['legalEntityId','siteId','warehouseId'] LOOP
  IF (q->>field) !~ '^[A-Z0-9][A-Z0-9._-]{1,63}$'
  THEN RAISE EXCEPTION 'P3_READ_SCOPE_INVALID:%',field; END IF;
 END LOOP;
 v:=q->>'search';
 IF pg_catalog.length(v)>80 OR v !~ '^[A-Za-z0-9 ._-]*$'
 THEN RAISE EXCEPTION 'P3_READ_SEARCH_INVALID'; END IF;
 IF q->>'intent' IN ('GET','ITEM_GALLERY') AND (q->>'recordId') !~ '^[A-Z0-9][A-Z0-9._-]{1,63}$'
 THEN RAISE EXCEPTION 'P3_READ_RECORD_INVALID'; END IF;
 IF q->>'intent'='GET' AND q->>'kind'='WAREHOUSE' AND
 q->>'recordId'<>q->>'warehouseId'
 THEN RAISE EXCEPTION 'P3_READ_WAREHOUSE_CROSS_SCOPE'; END IF;
 RETURN ARRAY['HFT-R1-P3-MASTER-READ-V1',q->>'intent',q->>'kind',
 q->>'legalEntityId',q->>'siteId',q->>'warehouseId',q->>'search',
 coalesce(q->>'recordId','')];
END $readfields$;
CREATE OR REPLACE FUNCTION hft.p3_read_masters_v1(q jsonb,proof jsonb) RETURNS jsonb
 LANGUAGE plpgsql VOLATILE SECURITY DEFINER
 SET search_path=pg_catalog,pg_temp AS $reader$
DECLARE
 e text:=q->>'legalEntityId';s text:=q->>'siteId';w text:=q->>'warehouseId';
 actor text; digest text;given bytea;expected bytea;difference integer:=0; idx integer;
 issued bigint;expires bigint;ver integer;now_epoch bigint;
 secret hft_secret.p3_master_invocation_key%ROWTYPE;
 rows_json jsonb:='[]'::jsonb; who text; decision_person text;
 version_count bigint; version_rows jsonb;
BEGIN
 IF pg_catalog.current_setting('transaction_read_only')<>'on'
 OR NOT pg_catalog.pg_has_role(session_user,'hft_r1_p3_master_runtime','MEMBER')
 OR pg_catalog.pg_has_role(session_user,'hft_r1_p3_master_owner','MEMBER')
 OR pg_catalog.pg_has_role(session_user,'hft_engineering','MEMBER')
 THEN RAISE EXCEPTION 'P3_RESTRICTED_READ_ONLY_LOGIN_REQUIRED'; END IF;
 PERFORM hft.p3_master_read_fields_v1(q);
 digest:=hft.p3_master_read_digest_v1(q);
 IF pg_catalog.jsonb_typeof(proof)<>'object'
 OR (SELECT count(*) FROM pg_catalog.jsonb_object_keys(proof))<>9
 OR proof->>'proofVersion'<>'HFT-R1-P3-MASTER-READ-HMAC-V1'
 OR proof->>'payloadSha256' IS DISTINCT FROM digest
 OR (proof->>'actorSubject') !~ '^[A-Za-z0-9][A-Za-z0-9._:-]{1,127}$'
 OR (proof->>'sessionId') !~ '^[A-Za-z0-9][A-Za-z0-9._:-]{1,127}$'
 OR (proof->>'nonce') !~ '^[0-9a-f]{48}$'
 OR (proof->>'macSha256') !~ '^[0-9a-f]{64}$'
 OR (proof->>'issuedAt') !~ '^[1-9][0-9]{0,18}$'
 OR (proof->>'expiresAt') !~ '^[1-9][0-9]{0,18}$'
 OR (proof->>'keyVersion') !~ '^[1-9][0-9]{0,9}$'
 THEN RAISE EXCEPTION 'P3_READ_PROOF_FORMAT_INVALID'; END IF;
 FOR who IN SELECT x.name FROM pg_catalog.unnest(ARRAY['proofVersion',
 'actorSubject','sessionId','payloadSha256','issuedAt','expiresAt',
 'nonce','keyVersion','macSha256']) AS x(name) LOOP
 IF pg_catalog.jsonb_typeof(proof->who)<>'string'
 THEN RAISE EXCEPTION 'P3_READ_PROOF_NOT_STRING'; END IF; END LOOP;
 IF (proof->>'issuedAt')::numeric>9223372036854775807
 OR (proof->>'expiresAt')::numeric>9223372036854775807
 OR (proof->>'keyVersion')::numeric>2147483647
 THEN RAISE EXCEPTION 'P3_READ_PROOF_NUMBER_RANGE'; END IF;
 actor:=proof->>'actorSubject';
 issued:=(proof->>'issuedAt')::bigint;expires:=(proof->>'expiresAt')::bigint;
 ver:=(proof->>'keyVersion')::integer;
 now_epoch:=pg_catalog.floor(extract(epoch FROM pg_catalog.clock_timestamp()))::bigint;
 IF issued>now_epoch+30 OR expires<=now_epoch OR expires<=issued OR expires-issued>60
 THEN RAISE EXCEPTION 'P3_READ_PROOF_EXPIRED'; END IF;
 SELECT * INTO secret FROM hft_secret.p3_master_invocation_key key
 WHERE key.key_version=ver;
 IF secret.key_version IS NULL OR secret.revoked_at IS NOT NULL
 OR pg_catalog.clock_timestamp()<secret.not_before OR
 pg_catalog.clock_timestamp()>=secret.not_after
 THEN RAISE EXCEPTION 'P3_READ_SIGNING_KEY_INACTIVE'; END IF;
 expected:=hft_crypto.hmac(hft.p2_length_prefixed_v1(ARRAY[
 'HFT-R1-P3-MASTER-READ-HMAC-V1',actor,proof->>'sessionId',digest,
 proof->>'issuedAt',proof->>'expiresAt',proof->>'nonce',proof->>'keyVersion']),
 secret.key_bytes,'sha256');
 given:=pg_catalog.decode(proof->>'macSha256','hex');
 IF pg_catalog.octet_length(expected)<>32 OR pg_catalog.octet_length(given)<>32
 THEN RAISE EXCEPTION 'P3_READ_MAC_LENGTH_INVALID'; END IF;
 FOR idx IN 0..31 LOOP difference:=difference |
  (pg_catalog.get_byte(expected,idx) # pg_catalog.get_byte(given,idx)); END LOOP;
 IF difference<>0 THEN RAISE EXCEPTION 'P3_READ_MAC_INVALID'; END IF;
 PERFORM 1 FROM hft.posting_session sess
 WHERE sess.session_id=proof->>'sessionId' AND sess.actor_subject=actor
 AND sess.revoked_at IS NULL AND sess.expires_at>pg_catalog.clock_timestamp();
 IF NOT FOUND THEN RAISE EXCEPTION 'P3_READ_SESSION_NOT_ACTIVE'; END IF;
 PERFORM 1 FROM hft.p3_master_actor_grant grant_row
 WHERE grant_row.legal_entity_id=e AND grant_row.site_id=s
 AND grant_row.warehouse_id=w AND grant_row.actor_subject=actor
 AND grant_row.active AND grant_row.may_read
 AND NOT EXISTS (SELECT 1 FROM hft.p3_master_actor_grant_revocation rev
  WHERE rev.legal_entity_id=e AND rev.site_id=s AND rev.warehouse_id=w
   AND rev.actor_subject=actor);
 IF NOT FOUND THEN RAISE EXCEPTION 'P3_READ_PERSISTED_SCOPE_DENIED'; END IF;
 PERFORM 1 FROM hft.warehouse wh JOIN hft.site site
  ON site.legal_entity_id=wh.legal_entity_id AND site.id=wh.site_id
 JOIN hft.legal_entity le ON le.id=wh.legal_entity_id
 WHERE wh.legal_entity_id=e AND wh.site_id=s AND wh.warehouse_id=w
 AND wh.active AND site.active AND le.active;
 IF NOT FOUND THEN RAISE EXCEPTION 'P3_READ_SCOPE_INACTIVE'; END IF;
 IF q->>'intent' IN ('LIST','GET') THEN
  SELECT coalesce(pg_catalog.jsonb_agg(pg_catalog.to_jsonb(t)
   ORDER BY t.record_id),'[]'::jsonb) INTO rows_json
  FROM (SELECT record_id,kind,legal_entity_id,site_id,warehouse_id,
   version,active,master_values AS "values"
   FROM hft.p3_master_read_v1
   WHERE legal_entity_id=e AND kind=q->>'kind'
   AND site_id IN ('',s) AND warehouse_id IN ('',w)
   AND (q->>'intent'<>'GET' OR record_id=q->>'recordId')
   AND (q->>'intent'<>'LIST' OR
     (pg_catalog.strpos(pg_catalog.lower(record_id),pg_catalog.lower(q->>'search'))>0
     OR (q->>'kind' IN('SUPPLIER','ITEM') AND pg_catalog.strpos(pg_catalog.lower(coalesce(master_values->>'legalName',master_values->>'description','')),pg_catalog.lower(q->>'search'))>0)
     OR (q->>'kind'='ITEM_VERSION' AND (strpos(lower(master_values->>'itemCode'),lower(q->>'search'))>0 OR strpos(lower(master_values->>'versionCode'),lower(q->>'search'))>0))))
   ORDER BY record_id LIMIT 50) t;
 ELSIF q->>'intent'='ITEM_GALLERY' THEN
  -- This separate HFT media schema is governed and deliberately optional
  -- during Employee P3 qualification. It must exist before Item gallery use.
  IF pg_catalog.to_regclass('hft.item_version_photo_coverage_v1') IS NULL
  OR pg_catalog.to_regclass('hft.item_photo_asset') IS NULL
  OR pg_catalog.to_regclass('hft.item_version_photo_link_revocation') IS NULL
  THEN RAISE EXCEPTION 'P3_ITEM_GALLERY_CATALOG_NOT_QUALIFIED'; END IF;
  PERFORM 1 FROM hft.item AS i
  WHERE i.legal_entity_id=e AND i.item_code=q->>'recordId';
  IF NOT FOUND THEN RAISE EXCEPTION 'P3_ITEM_GALLERY_ITEM_NOT_FOUND'; END IF;
  SELECT pg_catalog.count(*) INTO version_count
  FROM hft.item_version_photo_coverage_v1 AS v
  WHERE v.legal_entity_id=e AND v.item_code=q->>'recordId';
  IF version_count=0 THEN RAISE EXCEPTION 'P3_ITEM_VERSION_CENSUS_NOT_VERIFIED'; END IF;
  IF version_count>500 THEN RAISE EXCEPTION 'P3_ITEM_VERSION_CENSUS_TOO_LARGE'; END IF;
  -- Exactly one response record, with ALL product versions (including retired).
  -- Do not truncate a version list and call partial coverage complete.
  SELECT coalesce(pg_catalog.jsonb_agg(
    pg_catalog.jsonb_build_object(
     'versionCode',v.version_code,'state',v.state,
     'linkedCount',v.linked_count,'primaryLinkedCount',v.primary_link_count,
     'approvedCount',v.approved_count,
     'approvedPrimaryCount',v.approved_primary_count,
     'photos',coalesce((
       SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object(
        'mediaId',p.media_id::text,'versionCode',l.version_code,
        'role',l.photo_role,'sha256',p.sha256,'mimeType',p.mime_type,
        'byteSize',p.byte_size,'width',p.width,'height',p.height,
        'storageKey',p.storage_key,'source',p.source,
        'rightsEvidenceSha256',p.rights_evidence_sha256,
        'verification',p.review_state)
        ORDER BY l.photo_role,p.media_id)
       FROM hft.item_version_photo_link AS l
       JOIN hft.item_photo_asset AS p
        ON p.legal_entity_id=l.legal_entity_id AND p.item_code=l.item_code
        AND p.captured_version_code=l.version_code AND p.media_id=l.media_id
       WHERE l.legal_entity_id=v.legal_entity_id AND l.item_code=v.item_code
        AND l.version_code=v.version_code AND l.active
        AND p.review_state='APPROVED'
        AND p.rights_evidence_sha256 IS NOT NULL
        AND p.verified_by IS NOT NULL AND p.verified_at IS NOT NULL
        AND NOT EXISTS(SELECT 1 FROM hft.item_version_photo_link_revocation AS rev
         WHERE rev.legal_entity_id=l.legal_entity_id AND rev.item_code=l.item_code
           AND rev.version_code=l.version_code AND rev.media_id=l.media_id)
      ),'[]'::jsonb))
    ORDER BY v.version_code),'[]'::jsonb)
    INTO version_rows
  FROM hft.item_version_photo_coverage_v1 AS v
  WHERE v.legal_entity_id=e AND v.item_code=q->>'recordId';
  rows_json:=pg_catalog.jsonb_build_array(pg_catalog.jsonb_build_object(
   'legal_entity_id',e,'site_id','','warehouse_id','',
   'kind','ITEM','record_id',q->>'recordId','versions',version_rows));
 ELSIF q->>'intent'='REQUESTS' THEN
  SELECT coalesce(pg_catalog.jsonb_agg(CASE WHEN t.kind='ITEM_VERSION' THEN to_jsonb(t) ELSE to_jsonb(t)-'proposed_values' END
   ORDER BY t.requested_at DESC,t.request_id DESC),'[]'::jsonb) INTO rows_json
  FROM (SELECT request_id::text AS request_id,kind,operation,record_id,
   expected_version,state,reason,requested_at,requester_subject,
   legal_entity_id,site_id,warehouse_id,payload_sha256,proposed_values
   FROM hft.p3_master_request_status_v1
   WHERE legal_entity_id=e AND site_id=s AND warehouse_id=w
     AND kind=q->>'kind' AND requester_subject=actor
   ORDER BY requested_at DESC,request_id DESC LIMIT 50) t;
 ELSIF q->>'intent'='REVIEW_QUEUE' THEN
  -- P2 human IDs prevent two login aliases being counted as two people.
  -- A reviewer sees only pending Employee requests they are eligible to
  -- decide, under a currently effective action-specific policy.
  SELECT l.person_id INTO decision_person FROM hft.approval_human_login l
  JOIN hft.approval_human h ON h.legal_entity_id=l.legal_entity_id
  AND h.person_id=l.person_id
  WHERE l.legal_entity_id=e AND l.actor_subject=actor
  AND h.revoked_at IS NULL AND h.valid_from<=pg_catalog.clock_timestamp()
  AND h.valid_until>pg_catalog.clock_timestamp()
  AND NOT EXISTS(SELECT 1 FROM hft.approval_human_revocation hr
    WHERE hr.legal_entity_id=e AND hr.person_id=h.person_id);
  IF decision_person IS NULL THEN RAISE EXCEPTION 'P3_REVIEWER_IDENTITY_NOT_VERIFIED'; END IF;
  SELECT coalesce(pg_catalog.jsonb_agg(pg_catalog.to_jsonb(t)
   ORDER BY t.requested_at DESC,t.request_id DESC),'[]'::jsonb) INTO rows_json
  FROM (
  SELECT r.request_id::text AS request_id,r.legal_entity_id,r.site_id,
   r.warehouse_id,r.kind,r.operation,r.record_id,r.expected_version,
   r.reason,r.requested_at,r.requester_subject,r.payload_sha256,
   r.proposed_values,pol.policy_revision::text AS policy_revision,
   'PENDING_APPROVAL'::text AS state
  FROM hft.p3_master_change_request r
  JOIN hft.approval_human_login maker ON maker.legal_entity_id=r.legal_entity_id
   AND maker.actor_subject=r.requester_subject
  JOIN hft.p3_master_action_policy pol ON pol.legal_entity_id=r.legal_entity_id
   AND pol.site_id=r.site_id AND pol.warehouse_id=r.warehouse_id
   AND pol.kind=r.kind AND pol.operation=r.operation
   AND pol.policy_revision=(SELECT pg_catalog.max(p2.policy_revision)
     FROM hft.p3_master_action_policy p2
     WHERE p2.legal_entity_id=pol.legal_entity_id AND p2.site_id=pol.site_id
     AND p2.warehouse_id=pol.warehouse_id AND p2.kind=pol.kind
     AND p2.operation=pol.operation)
  JOIN hft.p3_master_approver_qualification qual ON
   qual.legal_entity_id=r.legal_entity_id AND qual.site_id=r.site_id
   AND qual.warehouse_id=r.warehouse_id AND qual.kind=r.kind
   AND qual.operation=r.operation AND qual.person_id=decision_person
  WHERE r.legal_entity_id=e AND r.site_id=s AND r.warehouse_id=w
   AND r.kind=q->>'kind' AND maker.person_id<>decision_person
   AND (r.kind='EMPLOYEE' OR (r.kind='SUPPLIER' AND r.operation IN('CREATE','EDIT','ACTIVATE'))
    OR (r.kind='ITEM' AND r.operation IN('CREATE','EDIT') AND r.proposed_values?'description')
    OR (r.kind='ITEM_VERSION' AND r.operation IN('CREATE','ACTIVATE','DEACTIVATE')))
   AND pol.allow_action AND pol.require_independent_person
   AND NOT pol.require_checker
   AND pol.valid_from<=pg_catalog.clock_timestamp()
   AND pol.valid_until>pg_catalog.clock_timestamp()
   AND qual.valid_from<=pg_catalog.clock_timestamp()
   AND qual.valid_until>pg_catalog.clock_timestamp()
   AND NOT EXISTS(SELECT 1 FROM hft.p3_master_qualification_revocation rev
     WHERE rev.legal_entity_id=e AND rev.site_id=s AND rev.warehouse_id=w
       AND rev.person_id=decision_person AND rev.kind=r.kind
       AND rev.operation=r.operation)
   AND NOT EXISTS(SELECT 1 FROM hft.p3_master_decision d
      WHERE d.request_id=r.request_id)
  ORDER BY r.requested_at DESC,r.request_id DESC LIMIT 50
  ) t;
 ELSE RAISE EXCEPTION 'P3_READ_INTENT_DENIED'; END IF;
 RETURN pg_catalog.jsonb_build_object('state','AVAILABLE','records',rows_json);
END $reader$;
CREATE OR REPLACE FUNCTION hft.p3_nonemployee_decision_fields_v1(d jsonb)
RETURNS text[] LANGUAGE plpgsql IMMUTABLE SET search_path=pg_catalog,pg_temp
AS $nonemployee_fields$
DECLARE keys text[]:=ARRAY['decisionVersion','kind','requestId',
 'requestPayloadSha256','recordId','expectedVersion','policyRevision',
 'decision','evidenceSha256','reason','legalEntityId','siteId','warehouseId'];
 k text;
BEGIN
 IF pg_catalog.jsonb_typeof(d)<>'object' OR
    (SELECT count(*) FROM pg_catalog.jsonb_object_keys(d))<>13
 THEN RAISE EXCEPTION 'P3_R77_NONEMPLOYEE_EXACT_DECISION_FIELDS'; END IF;
 FOREACH k IN ARRAY keys LOOP
  IF NOT(d?k) OR pg_catalog.jsonb_typeof(d->k)<>'string'
  THEN RAISE EXCEPTION 'P3_R77_NONEMPLOYEE_DECISION_FIELD_INVALID:%',k; END IF;
 END LOOP;
 IF d->>'decisionVersion'<>'HFT-R1-P3-NONEMPLOYEE-DECISION-V1'
 OR d->>'kind' NOT IN('ITEM','SUPPLIER','WAREHOUSE','LOCATION','ITEM_VERSION')
 OR d->>'decision' NOT IN('APPROVED','DENIED')
 OR d->>'requestId' !~ '^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'
 OR d->>'requestPayloadSha256' !~ '^[0-9a-f]{64}$'
 OR d->>'evidenceSha256' !~ '^[0-9a-f]{64}$'
 OR d->>'expectedVersion' !~ '^(0|[1-9][0-9]{0,17})$'
 OR d->>'policyRevision' !~ '^[1-9][0-9]{0,17}$'
 OR pg_catalog.length(d->>'reason') NOT BETWEEN 8 AND 300
 OR pg_catalog.btrim(d->>'reason')<>d->>'reason'
 THEN RAISE EXCEPTION 'P3_R77_NONEMPLOYEE_DECISION_INVALID'; END IF;
 FOREACH k IN ARRAY ARRAY['recordId','legalEntityId','siteId','warehouseId'] LOOP
  IF d->>k !~ '^[A-Z0-9][A-Z0-9._-]{1,63}$'
  THEN RAISE EXCEPTION 'P3_R77_NONEMPLOYEE_SCOPE_ID_INVALID:%',k; END IF;
 END LOOP;
 RETURN ARRAY(SELECT d->>v.field FROM
   pg_catalog.unnest(keys) WITH ORDINALITY v(field,ord) ORDER BY v.ord);
END $nonemployee_fields$;
CREATE OR REPLACE FUNCTION hft.p3_decide_apply_nonemployee_v1(d jsonb,proof jsonb)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER
SET search_path=pg_catalog,pg_temp AS $nonemployee_apply$
DECLARE
 e text:=d->>'legalEntityId'; s text:=d->>'siteId';
 w text:=d->>'warehouseId'; actor text;
 req hft.p3_master_change_request%ROWTYPE;
 policy hft.p3_master_action_policy%ROWTYPE;
 k hft_secret.p3_master_decision_key%ROWTYPE;
 prior jsonb;after_value jsonb; applied_version bigint;
 prior_version bigint; prior_active boolean;
 maker_person text;reviewer_person text;updated_count integer;
 digest text;mac_expected bytea;mac_given bytea;diff integer:=0;
 i integer;v integer;issued bigint;expires bigint;now_epoch bigint;
 result_id text; parent text; item_id text; version_code_input text; version_state text;
BEGIN
 IF pg_catalog.current_setting('transaction_isolation')<>'serializable'
 OR NOT pg_catalog.pg_has_role(session_user,'hft_r1_p3_master_runtime','MEMBER')
 OR pg_catalog.pg_has_role(session_user,'hft_r1_p3_master_owner','MEMBER')
 OR pg_catalog.pg_has_role(session_user,'hft_engineering','MEMBER')
 OR pg_catalog.pg_has_role(session_user,'hft_r1_posting_owner','MEMBER')
 OR pg_catalog.pg_has_role(session_user,'hft_r1_governance_issuer','MEMBER')
 THEN RAISE EXCEPTION 'P3_R77_RESTRICTED_RUNTIME_REQUIRED'; END IF;
 PERFORM hft.p3_nonemployee_decision_fields_v1(d);
 digest:=hft.p3_nonemployee_decision_digest_v1(d);
 PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(
  'HFT:GATE:'||e||':'||s||':'||w,0));
 PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(
  'HFT:P3:MASTER:'||e||':'||(d->>'kind')||':'||(d->>'recordId'),0));
 SELECT * INTO req FROM hft.p3_master_change_request r
 WHERE r.request_id=(d->>'requestId')::uuid AND r.legal_entity_id=e
 AND r.site_id=s AND r.warehouse_id=w AND r.kind=d->>'kind'
 AND r.record_id=d->>'recordId'
 AND r.expected_version=(d->>'expectedVersion')::bigint
 AND r.payload_sha256=d->>'requestPayloadSha256' FOR UPDATE;
 IF req.request_id IS NULL OR
 EXISTS(SELECT 1 FROM hft.p3_master_decision dec WHERE dec.request_id=req.request_id)
 OR EXISTS(SELECT 1 FROM hft.p3_master_revision rev WHERE rev.request_id=req.request_id)
 THEN RAISE EXCEPTION 'P3_R77_SOURCE_ALREADY_DECIDED_OR_UNVERIFIED'; END IF;
 SELECT * INTO policy FROM hft.p3_master_action_policy pol
 WHERE pol.legal_entity_id=e AND pol.site_id=s AND pol.warehouse_id=w
 AND pol.kind=req.kind AND pol.operation=req.operation
 ORDER BY pol.policy_revision DESC LIMIT 1 FOR SHARE;
 IF policy.policy_revision IS NULL OR NOT policy.allow_action
 OR NOT policy.require_independent_person OR policy.require_checker
 OR policy.policy_revision::text<>d->>'policyRevision'
 OR pg_catalog.clock_timestamp()<policy.valid_from
 OR pg_catalog.clock_timestamp()>=policy.valid_until
 THEN RAISE EXCEPTION 'P3_R77_INDEPENDENT_POLICY_REQUIRED'; END IF;
 -- A checker-required policy remains DENIED until a separately qualified
 -- signed checker attestation and immutable chain exist. Never waive it.
 PERFORM 1 FROM hft.warehouse anchor
 JOIN hft.site site ON site.legal_entity_id=anchor.legal_entity_id
  AND site.id=anchor.site_id
 JOIN hft.legal_entity legal ON legal.id=anchor.legal_entity_id
 WHERE anchor.legal_entity_id=e AND anchor.site_id=s AND anchor.warehouse_id=w
 AND anchor.active AND site.active AND legal.active FOR SHARE OF anchor,site,legal;
 IF NOT FOUND THEN RAISE EXCEPTION 'P3_R77_ACTIVE_ANCHOR_REQUIRED'; END IF;
 IF pg_catalog.jsonb_typeof(proof)<>'object' OR
  (SELECT count(*) FROM pg_catalog.jsonb_object_keys(proof))<>9
 OR proof->>'proofVersion'<>'HFT-R1-P3-NONEMPLOYEE-DECISION-HMAC-V1'
 OR proof->>'actorSubject' !~ '^[A-Za-z0-9][A-Za-z0-9._:-]{1,127}$'
 OR proof->>'sessionId' !~ '^[A-Za-z0-9][A-Za-z0-9._:-]{1,127}$'
 OR proof->>'nonce' !~ '^[0-9a-f]{48}$'
 OR proof->>'macSha256' !~ '^[0-9a-f]{64}$'
 OR proof->>'payloadSha256' IS DISTINCT FROM digest
 OR proof->>'issuedAt' !~ '^[1-9][0-9]{0,18}$'
 OR proof->>'expiresAt' !~ '^[1-9][0-9]{0,18}$'
 OR proof->>'keyVersion' !~ '^[1-9][0-9]{0,8}$'
 THEN RAISE EXCEPTION 'P3_R77_SIGNED_PROOF_FORMAT_INVALID'; END IF;
 actor:=proof->>'actorSubject';
 issued:=(proof->>'issuedAt')::bigint;expires:=(proof->>'expiresAt')::bigint;
 v:=(proof->>'keyVersion')::integer;
 now_epoch:=pg_catalog.floor(extract(epoch FROM pg_catalog.clock_timestamp()))::bigint;
 IF issued>now_epoch+30 OR expires<=now_epoch OR expires<=issued OR
 expires-issued>40 THEN RAISE EXCEPTION 'P3_R77_SIGNED_PROOF_EXPIRED'; END IF;
 SELECT * INTO k FROM hft_secret.p3_master_decision_key
 WHERE key_version=v FOR SHARE;
 IF k.key_version IS NULL OR k.revoked_at IS NOT NULL OR
 pg_catalog.clock_timestamp()<k.not_before OR
 pg_catalog.clock_timestamp()>=k.not_after
 THEN RAISE EXCEPTION 'P3_R77_SIGNING_KEY_NOT_AUTHORIZED'; END IF;
 mac_expected:=hft_crypto.hmac(hft.p2_length_prefixed_v1(ARRAY[
  proof->>'proofVersion',actor,proof->>'sessionId',digest,
  proof->>'issuedAt',proof->>'expiresAt',proof->>'nonce',
  proof->>'keyVersion']),k.key_bytes,'sha256');
 mac_given:=pg_catalog.decode(proof->>'macSha256','hex');
 IF pg_catalog.octet_length(mac_expected)<>32 OR
  pg_catalog.octet_length(mac_given)<>32
 THEN RAISE EXCEPTION 'P3_R77_HMAC_SIZE_DENIED'; END IF;
 FOR i IN 0..31 LOOP
  diff:=diff | (pg_catalog.get_byte(mac_expected,i) #
                pg_catalog.get_byte(mac_given,i));
 END LOOP;
 IF diff<>0 THEN RAISE EXCEPTION 'P3_R77_HMAC_MISMATCH'; END IF;
 PERFORM 1 FROM hft.posting_session ss
 WHERE ss.session_id=proof->>'sessionId' AND ss.actor_subject=actor
 AND ss.revoked_at IS NULL AND ss.expires_at>pg_catalog.clock_timestamp()
 FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'P3_R77_REVIEWER_SESSION_REVOKED'; END IF;
 SELECT hm.person_id INTO maker_person FROM hft.approval_human_login hm
 JOIN hft.approval_human human
 ON human.legal_entity_id=hm.legal_entity_id AND human.person_id=hm.person_id
 WHERE hm.legal_entity_id=e AND hm.actor_subject=req.requester_subject
 AND human.revoked_at IS NULL AND human.valid_from<=pg_catalog.clock_timestamp()
 AND human.valid_until>pg_catalog.clock_timestamp();
 SELECT hm.person_id INTO reviewer_person FROM hft.approval_human_login hm
 JOIN hft.approval_human human
 ON human.legal_entity_id=hm.legal_entity_id AND human.person_id=hm.person_id
 JOIN hft.p3_master_approver_qualification qual
 ON qual.legal_entity_id=hm.legal_entity_id AND qual.person_id=hm.person_id
 AND qual.site_id=s AND qual.warehouse_id=w AND qual.kind=req.kind
 AND qual.operation=req.operation
 WHERE hm.legal_entity_id=e AND hm.actor_subject=actor
 AND human.revoked_at IS NULL
 AND human.valid_from<=pg_catalog.clock_timestamp()
 AND human.valid_until>pg_catalog.clock_timestamp()
 AND qual.valid_from<=pg_catalog.clock_timestamp()
 AND qual.valid_until>pg_catalog.clock_timestamp()
 AND NOT EXISTS(SELECT 1 FROM hft.p3_master_qualification_revocation rev
 WHERE rev.legal_entity_id=e AND rev.site_id=s AND rev.warehouse_id=w
 AND rev.person_id=hm.person_id AND rev.kind=req.kind
 AND rev.operation=req.operation);
 IF maker_person IS NULL OR reviewer_person IS NULL OR
 maker_person=reviewer_person OR req.requester_subject=actor OR
 EXISTS(SELECT 1 FROM hft.approval_human_revocation rr
 WHERE rr.legal_entity_id=e AND rr.person_id IN(maker_person,reviewer_person))
 THEN RAISE EXCEPTION 'P3_R77_INDEPENDENT_HUMAN_REVIEW_REQUIRED'; END IF;
 PERFORM 1 FROM hft.p3_master_actor_grant g
 WHERE g.legal_entity_id=e AND g.site_id=s AND g.warehouse_id=w
 AND g.actor_subject=actor AND g.active AND g.may_read AND
 NOT EXISTS(SELECT 1 FROM hft.p3_master_actor_grant_revocation rev
 WHERE rev.legal_entity_id=e AND rev.site_id=s
 AND rev.warehouse_id=w AND rev.actor_subject=actor);
 IF NOT FOUND THEN RAISE EXCEPTION 'P3_R77_REVIEWER_SCOPE_NOT_GRANTED'; END IF;
 -- Identity state is loaded under the same advisory lock as P3 submission.
 SELECT master_row.version,master_row.active,pg_catalog.to_jsonb(master_row)
 INTO prior_version,prior_active,prior FROM hft.p3_master_read_v1 master_row
 WHERE master_row.legal_entity_id=e AND master_row.kind=req.kind AND master_row.record_id=req.record_id
 AND master_row.site_id IN('',s) AND master_row.warehouse_id IN('',w);
 IF req.operation='CREATE' THEN
  IF prior_version IS NOT NULL OR req.expected_version<>0
  THEN RAISE EXCEPTION 'P3_R77_DUPLICATE_MASTER_IDENTITY'; END IF;
 ELSE
  IF prior_version IS NULL OR prior_version<>req.expected_version OR
   (req.operation='ACTIVATE' AND prior_active) OR
   (req.operation='DEACTIVATE' AND NOT prior_active)
  THEN RAISE EXCEPTION 'P3_R77_STALE_MASTER_REVISION_OR_STATE'; END IF;
 END IF;
 IF req.kind='WAREHOUSE' AND req.operation='CREATE'
 THEN RAISE EXCEPTION 'P3_R77_FIRST_OR_NEW_WAREHOUSE_REQUIRES_SEPARATE_BOOTSTRAP'; END IF;
 IF req.kind='LOCATION' AND req.operation IN('EDIT','DEACTIVATE')
  AND EXISTS(SELECT 1 FROM hft.stock_account stock
   WHERE stock.legal_entity_id=e AND stock.warehouse_id=w
   AND stock.location_key=req.record_id)
 THEN RAISE EXCEPTION 'P3_R77_LOCATION_HAS_PROTECTED_STOCK_HISTORY'; END IF;
 IF req.kind='ITEM' AND req.operation IN('EDIT','DEACTIVATE')
 AND (EXISTS(SELECT 1 FROM hft.stock_command sc
   WHERE sc.legal_entity_id=e AND sc.item_code=req.record_id)
 OR EXISTS(SELECT 1 FROM hft.stock_account a
   WHERE a.legal_entity_id=e AND a.item_code=req.record_id)
 OR EXISTS(SELECT 1 FROM hft.serial_registry serial
   WHERE serial.legal_entity_id=e AND serial.item_code=req.record_id)
 OR EXISTS(SELECT 1 FROM hft.grn_line grn
   WHERE grn.legal_entity_id=e AND grn.item_code=req.record_id))
 THEN RAISE EXCEPTION 'P3_R77_ITEM_HAS_PROTECTED_STOCK_HISTORY'; END IF;
 IF req.kind='ITEM' AND req.operation='ACTIVATE' AND
  (pg_catalog.to_regclass('hft.item_version_photo_coverage_v1') IS NULL
   OR NOT EXISTS(SELECT 1 FROM hft.item_version_photo_coverage_v1 photo
    WHERE photo.legal_entity_id=e AND photo.item_code=req.record_id
    AND photo.state='ACTIVE' AND photo.approved_primary_count=1))
 THEN RAISE EXCEPTION 'P3_R77_ITEM_VERSION_PRIMARY_PHOTO_REQUIRED'; END IF;
 IF req.kind='WAREHOUSE' AND req.operation='DEACTIVATE'
 AND (EXISTS(SELECT 1 FROM hft.stock_account acct
   WHERE acct.legal_entity_id=e AND acct.warehouse_id=w)
 OR EXISTS(SELECT 1 FROM hft.location loc
   WHERE loc.legal_entity_id=e AND loc.warehouse_id=w AND loc.active)
 OR EXISTS(SELECT 1 FROM hft.grn doc
   WHERE doc.legal_entity_id=e AND doc.warehouse_id=w))
 THEN RAISE EXCEPTION 'P3_R77_WAREHOUSE_OPERATIONAL_HISTORY_HOLD'; END IF;
 IF req.kind='LOCATION' AND req.operation='ACTIVATE'
 THEN RAISE EXCEPTION 'P3_R77_LOCATION_P0_CERTIFICATION_APPLY_NOT_QUALIFIED'; END IF;
 IF req.kind='LOCATION' THEN
  parent:=COALESCE(req.proposed_values->>'parentLocationId','');
  IF req.operation IN('CREATE','EDIT') THEN
   IF parent=req.record_id THEN
    RAISE EXCEPTION 'P3_R77_LOCATION_SELF_PARENT_DENIED'; END IF;
   IF parent<>'' AND NOT EXISTS(
    SELECT 1 FROM hft.location loc
    WHERE loc.legal_entity_id=e AND loc.warehouse_id=w
    AND loc.location_id=parent AND loc.active)
   THEN RAISE EXCEPTION 'P3_R77_LOCATION_PARENT_NOT_ACTIVE'; END IF;
   -- Recursive walk of the proposed parent chain. A direct/self/indirect
   -- cycle is denied before the UPDATE, not repaired after posting.
   IF parent<>'' AND req.operation='EDIT' AND EXISTS(
    WITH RECURSIVE ancestor AS (
      SELECT l.location_id,l.parent_location_id,
       ARRAY[l.location_id]::text[] AS visited
      FROM hft.location l WHERE l.legal_entity_id=e
       AND l.warehouse_id=w AND l.location_id=parent
      UNION ALL
      SELECT l.location_id,l.parent_location_id,
       a.visited||l.location_id
      FROM ancestor a JOIN hft.location l
       ON l.legal_entity_id=e AND l.warehouse_id=w
       AND l.location_id=a.parent_location_id
      WHERE NOT l.location_id=ANY(a.visited)
    )
    SELECT 1 FROM ancestor WHERE location_id=req.record_id)
   THEN RAISE EXCEPTION 'P3_R77_LOCATION_INDIRECT_PARENT_CYCLE'; END IF;
  END IF;
  IF req.operation='DEACTIVATE' AND EXISTS(
   SELECT 1 FROM hft.location child WHERE child.legal_entity_id=e
   AND child.warehouse_id=w AND child.parent_location_id=req.record_id
   AND child.active)
  THEN RAISE EXCEPTION 'P3_R77_LOCATION_HAS_ACTIVE_CHILDREN'; END IF;
 END IF;
 IF d->>'decision'='APPROVED' THEN
  -- Manufacturing identity is typed, distinct from item master revision.
  IF req.kind='ITEM_VERSION' THEN
   item_id:=req.proposed_values->>'itemCode';version_code_input:=req.proposed_values->>'versionCode';
   IF item_id IS NULL OR version_code_input IS NULL OR req.record_id IS DISTINCT FROM upper(encode(sha256(hft.p2_length_prefixed_v1(ARRAY['HFT-R1-P3-ITEM-VERSION-IDENTITY-V1',e,item_id,version_code_input])),'hex'))
   THEN RAISE EXCEPTION 'HF113_TYPED_VERSION_IDENTITY_DENIED'; END IF;
   IF NOT EXISTS(SELECT 1 FROM hft.item i WHERE i.legal_entity_id=e AND i.item_code=item_id)
   THEN RAISE EXCEPTION 'HF113_CANONICAL_ITEM_REQUIRED'; END IF;
   IF req.operation='CREATE' THEN
    INSERT INTO hft.item_version_catalog(legal_entity_id,item_code,version_code,state,created_by)
    VALUES(e,item_id,version_code_input,'DRAFT',actor);
   ELSE
    SELECT v.state INTO version_state FROM hft.item_version_catalog v
    WHERE v.legal_entity_id=e AND v.item_code=item_id AND v.version_code=version_code_input FOR UPDATE;
    IF NOT EXISTS(SELECT 1 FROM hft.p3_master_revision mr WHERE mr.legal_entity_id=e AND mr.kind='ITEM_VERSION' AND mr.record_id=req.record_id
     AND mr.version=req.expected_version AND mr.after_snapshot->'master_values'->>'state'=version_state)
    THEN RAISE EXCEPTION 'HF113_EXISTING_VERSION_HISTORY_REQUIRED'; END IF;
    IF req.operation='ACTIVATE' THEN
     IF version_state IS DISTINCT FROM 'DRAFT' OR NOT EXISTS(
      SELECT 1 FROM hft.item_version_photo_coverage_v1 c WHERE c.legal_entity_id=e AND c.item_code=item_id AND c.version_code=version_code_input AND c.approved_primary_count=1)
     THEN RAISE EXCEPTION 'HF113_APPROVED_PRIMARY_REQUIRED'; END IF;
     UPDATE hft.item_version_catalog SET state='ACTIVE' WHERE legal_entity_id=e AND item_code=item_id AND version_code=version_code_input AND state='DRAFT';
    ELSIF req.operation='DEACTIVATE' THEN
     -- Bounded retirement: historical or prepared operational obligations
     -- remain HOLD until a separate stock/custody retirement policy is qualified.
     IF version_state IS DISTINCT FROM 'ACTIVE' OR EXISTS(SELECT 1 FROM hft.stock_command c WHERE c.legal_entity_id=e AND c.item_code=item_id AND c.product_version_code=version_code_input)
     OR EXISTS(SELECT 1 FROM hft.stock_account a WHERE a.legal_entity_id=e AND a.item_code=item_id AND a.product_version_code=version_code_input)
     OR EXISTS(SELECT 1 FROM hft.serial_registry a WHERE a.legal_entity_id=e AND a.item_code=item_id AND a.product_version_code=version_code_input)
     OR EXISTS(SELECT 1 FROM hft.employee_custody a WHERE a.legal_entity_id=e AND a.item_code=item_id AND a.product_version_code=version_code_input)
     OR EXISTS(SELECT 1 FROM hft.grn_line a WHERE a.legal_entity_id=e AND a.item_code=item_id)
     OR EXISTS(SELECT 1 FROM hft.material_issue_line a WHERE a.legal_entity_id=e AND a.item_code=item_id)
     OR EXISTS(SELECT 1 FROM hft.material_return_line a WHERE a.legal_entity_id=e AND a.item_code=item_id)
     THEN RAISE EXCEPTION 'HF113_VERSION_OPERATIONAL_HISTORY_HOLD'; END IF;
     UPDATE hft.item_version_catalog SET state='RETIRED' WHERE legal_entity_id=e AND item_code=item_id AND version_code=version_code_input AND state='ACTIVE';
    ELSE RAISE EXCEPTION 'HF113_VERSION_ACTION_DENIED'; END IF;
   END IF;
  ELSIF req.kind='ITEM' THEN
   IF req.operation='CREATE' THEN
    INSERT INTO hft.item(legal_entity_id,item_code,uom,control_type,active,version,description)
    VALUES(e,req.record_id,req.proposed_values->>'uom',
     req.proposed_values->>'controlType',false,1,req.proposed_values->>'description');
   ELSIF req.operation='EDIT' THEN
    UPDATE hft.item SET uom=req.proposed_values->>'uom',
      control_type=req.proposed_values->>'controlType',version=version+1,
      description=CASE WHEN req.proposed_values?'description' THEN req.proposed_values->>'description' ELSE description END
    WHERE legal_entity_id=e AND item_code=req.record_id
      AND version=req.expected_version;
   ELSE
    UPDATE hft.item SET active=(req.operation='ACTIVATE'),version=version+1
    WHERE legal_entity_id=e AND item_code=req.record_id
      AND version=req.expected_version;
   END IF;
  ELSIF req.kind='SUPPLIER' THEN
   IF req.operation='CREATE' THEN
    INSERT INTO hft.supplier(legal_entity_id,supplier_id,legal_name,active,version)
    VALUES(e,req.record_id,req.proposed_values->>'legalName',false,1);
   ELSIF req.operation='EDIT' THEN
    UPDATE hft.supplier SET legal_name=req.proposed_values->>'legalName',
     version=version+1 WHERE legal_entity_id=e AND supplier_id=req.record_id
     AND version=req.expected_version;
   ELSE
    UPDATE hft.supplier SET active=(req.operation='ACTIVATE'),version=version+1
    WHERE legal_entity_id=e AND supplier_id=req.record_id
    AND version=req.expected_version;
   END IF;
  ELSIF req.kind='WAREHOUSE' THEN
   IF req.operation='EDIT' THEN
    IF req.proposed_values->>'siteId'<>s THEN
     RAISE EXCEPTION 'P3_R77_WAREHOUSE_SITE_REHOME_DENIED'; END IF;
    UPDATE hft.warehouse SET name=req.proposed_values->>'name',
     version=version+1 WHERE legal_entity_id=e AND warehouse_id=w
     AND site_id=s AND version=req.expected_version;
   ELSE
    UPDATE hft.warehouse SET active=(req.operation='ACTIVATE'),
      version=version+1 WHERE legal_entity_id=e AND warehouse_id=w
      AND site_id=s AND version=req.expected_version;
   END IF;
  ELSIF req.kind='LOCATION' THEN
   IF req.operation='CREATE' THEN
    INSERT INTO hft.location(legal_entity_id,warehouse_id,location_id,
      parent_location_id,active,version)
    VALUES(e,w,req.record_id,NULLIF(parent,''),false,1);
   ELSIF req.operation='EDIT' THEN
    UPDATE hft.location SET parent_location_id=NULLIF(parent,''),
     version=version+1 WHERE legal_entity_id=e AND warehouse_id=w
      AND location_id=req.record_id AND version=req.expected_version;
   ELSE
    UPDATE hft.location SET active=(req.operation='ACTIVATE'),version=version+1
    WHERE legal_entity_id=e AND warehouse_id=w AND location_id=req.record_id
    AND version=req.expected_version;
   END IF;
  END IF;
  GET DIAGNOSTICS updated_count=ROW_COUNT;
  IF updated_count<>1 THEN
   RAISE EXCEPTION 'P3_R77_MASTER_ATOMIC_COMPARE_AND_SET_FAILED'; END IF;
 END IF;
 -- Decision and its original nonce must be unique and immutable.
 INSERT INTO hft.p3_master_decision_nonce(key_version,nonce,request_id,
 payload_sha256,actor_subject,session_id,proof_mac_sha256)
 VALUES(v,proof->>'nonce',req.request_id,digest,actor,
 proof->>'sessionId',pg_catalog.encode(hft_crypto.digest(mac_given,'sha256'),'hex'));
 INSERT INTO hft.p3_master_decision(request_id,decision,approver_subject,
 approver_session_id,approver_person_id,policy_revision,
 request_payload_sha256,signed_decision_sha256,signed_proof_mac_sha256,
 evidence_sha256,reason)
 VALUES(req.request_id,d->>'decision',actor,proof->>'sessionId',
 reviewer_person,policy.policy_revision,req.payload_sha256,digest,
 pg_catalog.encode(hft_crypto.digest(mac_given,'sha256'),'hex'),
 d->>'evidenceSha256',d->>'reason');
 INSERT INTO hft.p3_master_audit(request_id,event_type,evidence_sha256,actor_subject)
 VALUES(req.request_id,CASE WHEN d->>'decision'='DENIED' THEN 'DENIED' ELSE 'APPROVED' END,
 digest,actor);
 IF d->>'decision'='DENIED' THEN
  RETURN pg_catalog.jsonb_build_object('state','DENIED','kind',req.kind,
   'requestId',req.request_id::text,'recordId',req.record_id,
   'version',NULL,'active',NULL);
 END IF;
 SELECT master_row.version,master_row.active,pg_catalog.to_jsonb(master_row)
 INTO applied_version,prior_active,after_value FROM hft.p3_master_read_v1 master_row
 WHERE master_row.legal_entity_id=e AND master_row.kind=req.kind AND master_row.record_id=req.record_id
 AND master_row.site_id IN('',s) AND master_row.warehouse_id IN('',w);
 IF applied_version IS NULL OR applied_version<>req.expected_version+1 OR
  (req.operation='CREATE' AND prior_active)
 THEN RAISE EXCEPTION 'P3_R77_APPLIED_REVISION_OR_INACTIVE_CREATE_FAILED'; END IF;
 INSERT INTO hft.p3_master_revision(legal_entity_id,kind,record_id,version,
  request_id,before_snapshot,after_snapshot,actor_subject)
 VALUES(e,req.kind,req.record_id,applied_version,req.request_id,
  prior,after_value,actor);
 INSERT INTO hft.p3_master_audit(request_id,event_type,evidence_sha256,actor_subject)
 VALUES(req.request_id,'APPLIED',pg_catalog.encode(hft_crypto.digest(
  pg_catalog.convert_to(after_value::text,'UTF8'),'sha256'),'hex'),actor);
 RETURN pg_catalog.jsonb_build_object('state','APPLIED','kind',req.kind,
  'requestId',req.request_id::text,'recordId',req.record_id,
  'version',applied_version::text,'active',prior_active);
END $nonemployee_apply$;
CREATE OR REPLACE FUNCTION hft_p3_employee.execute_v1(mode text,p jsonb,proof jsonb,a jsonb,mac text) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER VOLATILE SET search_path=pg_catalog,pg_temp AS $bridge$
DECLARE
 action text:=CASE WHEN mode='OPEN_READ' THEN 'READ' ELSE mode END;
 e text:=a->>'legalEntityId';s text:=a->>'siteId';w text:=p->>'warehouseId';
 actor text:=a->>'subject';employee text:=a->>'employeeId';person text:=a->>'personId';
 master_kind text:=CASE WHEN mode='DECIDE' AND p->>'decisionVersion'='HFT-R1-P3-EMPLOYEE-DECISION-V1' THEN 'EMPLOYEE' ELSE p->>'kind' END;
 module_name text; pending_op text;
 sk bytea;expected bytea;given bytea;digest text;protocol text;field text;
 issued bigint;expires bigint;session_exp bigint;now_epoch bigint;keyver integer;i integer;diff integer:=0;
 ctx jsonb;required_perm text;session_key text;target hft.employee%ROWTYPE;mapping record;n integer;
BEGIN
 IF session_user<>'hft_r1_p3_employee_np_login' OR NOT pg_has_role(session_user,'hft_r1_p3_master_runtime','MEMBER')
 OR pg_has_role(session_user,'hft_r1_p3_master_runtime','SET') OR pg_has_role(session_user,'hft_r1_p3_master_runtime','USAGE')
 OR mode NOT IN('READ','OPEN_READ','SUBMIT','DECIDE','BIND')
 OR (mode='READ' AND (current_setting('transaction_read_only')<>'on' OR current_setting('transaction_isolation')<>'repeatable read'))
 OR (mode<>'READ' AND (current_setting('transaction_read_only')<>'off' OR current_setting('transaction_isolation')<>'serializable'))
 OR NOT EXISTS(SELECT 1 FROM pg_locks WHERE locktype='advisory' AND pid=pg_backend_pid() AND database=(SELECT oid FROM pg_database WHERE datname=current_database())
  AND classid=1212568624::oid AND objid=77::oid AND objsubid=2 AND granted AND (CASE WHEN execute_v1.mode='READ' THEN pg_locks.mode IN('ShareLock','ExclusiveLock') ELSE pg_locks.mode='ExclusiveLock' END))
 THEN RAISE EXCEPTION 'HF111_RUNTIME_FENCE_DENIED' USING ERRCODE='42501'; END IF;
 IF jsonb_typeof(a) IS DISTINCT FROM 'object' OR (SELECT count(*) FROM jsonb_object_keys(a))<>9
 OR jsonb_typeof(proof) IS DISTINCT FROM 'object' OR (SELECT count(*) FROM jsonb_object_keys(proof))<>9
 OR jsonb_typeof(p) IS DISTINCT FROM 'object' OR mac IS NULL OR mac!~'^[0-9a-f]{64}$'
 THEN RAISE EXCEPTION 'HF111_ENVELOPE_DENIED'; END IF;
 FOREACH field IN ARRAY ARRAY['legalEntityId','siteId','employeeId','subject','personId','loginVersion','employeeVersion','sessionId','expiresAt'] LOOP
  IF jsonb_typeof(a->field) IS DISTINCT FROM 'string' THEN RAISE EXCEPTION 'HF111_ENVELOPE_DENIED'; END IF;
 END LOOP;
 FOREACH field IN ARRAY ARRAY['proofVersion','actorSubject','sessionId','payloadSha256','issuedAt','expiresAt','nonce','keyVersion','macSha256'] LOOP
  IF jsonb_typeof(proof->field) IS DISTINCT FROM 'string' THEN RAISE EXCEPTION 'HF111_ENVELOPE_DENIED'; END IF;
 END LOOP;
 FOREACH field IN ARRAY ARRAY['legalEntityId','siteId','employeeId','subject','personId'] LOOP
  IF a->>field!~'^[A-Za-z0-9][A-Za-z0-9._:-]{1,127}$' THEN RAISE EXCEPTION 'HF111_ENVELOPE_DENIED'; END IF;
 END LOOP;
 IF e IS DISTINCT FROM p->>'legalEntityId' OR s IS DISTINCT FROM p->>'siteId' OR w IS NULL
 OR a->>'loginVersion'!~'^[1-9][0-9]{0,15}$' OR a->>'employeeVersion'!~'^[1-9][0-9]{0,15}$'
 OR a->>'sessionId'!~'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'
 OR a->>'expiresAt'!~'^[1-9][0-9]{0,11}$' OR proof->>'issuedAt'!~'^[1-9][0-9]{0,11}$' OR proof->>'expiresAt'!~'^[1-9][0-9]{0,11}$'
 OR proof->>'keyVersion'!~'^[1-9][0-9]{0,8}$' OR proof->>'nonce'!~'^[0-9a-f]{48}$'
 OR proof->>'macSha256'!~'^[0-9a-f]{64}$' OR proof->>'payloadSha256'!~'^[0-9a-f]{64}$'
 OR proof->>'actorSubject' IS DISTINCT FROM actor OR proof->>'sessionId' IS DISTINCT FROM 'HF111-P3-'||(a->>'sessionId')
 OR (master_kind='EMPLOYEE' AND action<>'READ' AND p->>'recordId'=employee)
 THEN RAISE EXCEPTION 'HF111_SCOPE_OR_SELF_CHANGE_DENIED' USING ERRCODE='42501'; END IF;
 IF master_kind IS NULL OR master_kind NOT IN('EMPLOYEE','ITEM','SUPPLIER','ITEM_VERSION')
 THEN RAISE EXCEPTION 'HF112_KIND_DENIED'; END IF;
 module_name:=CASE master_kind WHEN 'EMPLOYEE' THEN 'EMPLOYEES' WHEN 'ITEM' THEN 'ITEMS' WHEN 'ITEM_VERSION' THEN 'ITEMS' ELSE 'SUPPLIERS' END;
 IF action='SUBMIT' THEN
  IF (master_kind<>'ITEM_VERSION' AND p->>'operation' NOT IN('CREATE','EDIT','ACTIVATE'))
   OR (master_kind='ITEM_VERSION' AND (p->>'operation' NOT IN('CREATE','ACTIVATE','DEACTIVATE') OR p->>'contractVersion'<>'HFT-R1-P3-ITEM-VERSION-V3'))
   OR (master_kind='ITEM' AND (p->>'operation' NOT IN('CREATE','EDIT') OR p->>'contractVersion'<>'HFT-R1-P3-ITEM-DESCRIPTION-V2'))
  THEN RAISE EXCEPTION 'HF112_MASTER_ACTION_DENIED'; END IF;
  digest:=hft.p3_master_digest_v1(p);protocol:='HFT-R1-P3-MASTER-HMAC-V1';
  required_perm:='module.'||module_name||CASE WHEN p->>'operation'='CREATE' THEN '.create' ELSE '.update' END;
 ELSIF action='DECIDE' THEN
  IF master_kind='EMPLOYEE' THEN
   digest:=hft.p3_employee_decision_digest_v1(p);protocol:='HFT-R1-P3-EMPLOYEE-DECISION-HMAC-V1';
  ELSE
   digest:=hft.p3_nonemployee_decision_digest_v1(p);protocol:='HFT-R1-P3-NONEMPLOYEE-DECISION-HMAC-V1';
  END IF;
  required_perm:='module.'||module_name||'.update';
 ELSIF action='READ' THEN
  IF p->>'intent' NOT IN('LIST','GET','REQUESTS','REVIEW_QUEUE') THEN RAISE EXCEPTION 'HF112_MASTER_ACTION_DENIED'; END IF;
  digest:=hft.p3_master_read_digest_v1(p);protocol:='HFT-R1-P3-MASTER-READ-HMAC-V1';required_perm:='module.'||module_name||'.read';
 ELSE
  IF master_kind<>'EMPLOYEE' THEN RAISE EXCEPTION 'HF112_MASTER_ACTION_DENIED'; END IF;
  IF (SELECT count(*) FROM jsonb_object_keys(p))<>8 THEN RAISE EXCEPTION 'HF111_INPUT_DENIED'; END IF;
  FOREACH field IN ARRAY ARRAY['requestId','kind','legalEntityId','siteId','warehouseId','recordId','expectedVersion','reason'] LOOP
   IF jsonb_typeof(p->field) IS DISTINCT FROM 'string' THEN RAISE EXCEPTION 'HF111_INPUT_DENIED'; END IF;
  END LOOP;
  IF p->>'kind'<>'EMPLOYEE' OR p->>'requestId'!~'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'
  OR p->>'recordId'!~'^[A-Z0-9][A-Z0-9._-]{1,63}$' OR p->>'expectedVersion'!~'^[1-9][0-9]{0,14}$'
  OR length(p->>'reason') NOT BETWEEN 8 AND 300 OR p->>'reason'<>btrim(p->>'reason') OR p->>'reason'~'[[:cntrl:]]'
  THEN RAISE EXCEPTION 'HF111_INPUT_DENIED'; END IF;
  digest:=encode(hft_crypto.digest(hft.p2_length_prefixed_v1(ARRAY['HFT-R1-P3-EMPLOYEE-BIND-V1',p->>'requestId',p->>'kind',e,s,w,p->>'recordId',p->>'expectedVersion',p->>'reason']),'sha256'),'hex');
  protocol:='HFT-R1-P3-EMPLOYEE-BIND-HMAC-V1';required_perm:='module.EMPLOYEES.update';
 END IF;
 IF proof->>'proofVersion' IS DISTINCT FROM protocol OR proof->>'payloadSha256' IS DISTINCT FROM digest THEN RAISE EXCEPTION 'HF111_PROOF_BINDING_DENIED'; END IF;
 now_epoch:=floor(extract(epoch FROM clock_timestamp()))::bigint;
 issued:=(proof->>'issuedAt')::bigint;expires:=(proof->>'expiresAt')::bigint;session_exp:=(a->>'expiresAt')::bigint;keyver:=(proof->>'keyVersion')::integer;
 IF issued>now_epoch+30 OR expires<=now_epoch OR expires<=issued OR expires-issued>35 OR expires>session_exp OR session_exp>now_epoch+630
 THEN RAISE EXCEPTION 'HF111_PROOF_EXPIRED'; END IF;
 IF action='DECIDE' THEN
  SELECT key_bytes INTO sk FROM hft_secret.p3_master_decision_key k WHERE k.key_version=keyver AND k.revoked_at IS NULL AND clock_timestamp()>=k.not_before AND clock_timestamp()<k.not_after;
 ELSE
  SELECT key_bytes INTO sk FROM hft_secret.p3_master_invocation_key k WHERE k.key_version=keyver AND k.revoked_at IS NULL AND clock_timestamp()>=k.not_before AND clock_timestamp()<k.not_after;
 END IF;
 IF sk IS NULL THEN RAISE EXCEPTION 'HF111_SIGNER_DENIED'; END IF;
 expected:=hft_crypto.hmac(hft.p2_length_prefixed_v1(ARRAY[protocol,actor,proof->>'sessionId',digest,proof->>'issuedAt',proof->>'expiresAt',proof->>'nonce',proof->>'keyVersion']),sk,'sha256');
 given:=decode(proof->>'macSha256','hex');
 FOR i IN 0..31 LOOP diff:=diff|(get_byte(expected,i)#get_byte(given,i)); END LOOP;
 expected:=hft_crypto.hmac(hft.p2_length_prefixed_v1(ARRAY['HFT-R1-HF111-EMPLOYEE-P3-SESSION-V1',action,e,s,employee,actor,person,a->>'loginVersion',a->>'employeeVersion',a->>'sessionId',a->>'expiresAt',
 protocol,actor,proof->>'sessionId',digest,proof->>'issuedAt',proof->>'expiresAt',proof->>'nonce',proof->>'keyVersion',proof->>'macSha256']),sk,'sha256');
 given:=decode(mac,'hex');
 FOR i IN 0..31 LOOP diff:=diff|(get_byte(expected,i)#get_byte(given,i)); END LOOP;
 IF diff<>0 THEN RAISE EXCEPTION 'HF111_SESSION_MAC_DENIED' USING ERRCODE='42501'; END IF;
 ctx:=hft_employee_login.employee_login_context_v1(e,employee,actor,person,(a->>'loginVersion')::bigint,(a->>'employeeVersion')::bigint);
 IF ctx->>'siteId' IS DISTINCT FROM s OR NOT EXISTS(
  SELECT 1 FROM jsonb_array_elements(ctx->'assignments') AS ass CROSS JOIN LATERAL jsonb_array_elements(ass->'periods') AS period
  WHERE ass->>'employeeId'=employee AND ass->'scope'->>'legalEntityId'=e AND ass->'scope'->>'siteId'=s AND ass->'scope'->>'warehouseId'=w
  AND (period->>'from')::timestamptz<=clock_timestamp() AND (period->>'to' IS NULL OR (period->>'to')::timestamptz>clock_timestamp())
  AND (period->'roles' @> '["OWNER_ADMIN"]'::jsonb OR (action<>'BIND' AND period->'modulePermissions' @> jsonb_build_array(required_perm) AND period->'modulePermissions' @> jsonb_build_array('module.'||module_name||'.read'))))
 THEN RAISE EXCEPTION 'HF111_CURRENT_ROLE_SCOPE_DENIED' USING ERRCODE='42501'; END IF;
 IF NOT EXISTS(SELECT 1 FROM hft.approval_human_login l JOIN hft.approval_human h USING(legal_entity_id,person_id)
  JOIN hft.employee_person_link link USING(legal_entity_id,person_id)
  WHERE l.legal_entity_id=e AND l.actor_subject=actor AND l.person_id=person AND link.employee_id=employee
  AND h.revoked_at IS NULL AND clock_timestamp()>=h.valid_from AND clock_timestamp()<h.valid_until AND clock_timestamp()>=link.valid_from AND clock_timestamp()<link.valid_until
  AND NOT EXISTS(SELECT 1 FROM hft.approval_human_revocation rev WHERE rev.legal_entity_id=e AND rev.person_id=person)
  AND NOT EXISTS(SELECT 1 FROM hft.employee_person_link_revocation rev WHERE rev.legal_entity_id=e AND rev.employee_id=employee))
 THEN RAISE EXCEPTION 'HF111_CANONICAL_PERSON_NOT_ADMITTED' USING ERRCODE='42501'; END IF;
 IF NOT EXISTS(SELECT 1 FROM hft.p3_master_actor_grant g WHERE g.legal_entity_id=e AND g.site_id=s AND g.warehouse_id=w AND g.actor_subject=actor AND g.active AND g.may_read
  AND (action NOT IN('SUBMIT','BIND') OR g.may_submit)
  AND NOT EXISTS(SELECT 1 FROM hft.p3_master_actor_grant_revocation rev WHERE rev.legal_entity_id=e AND rev.site_id=s AND rev.warehouse_id=w AND rev.actor_subject=actor))
 THEN RAISE EXCEPTION 'HF111_P3_SCOPE_DENIED' USING ERRCODE='42501'; END IF;
 session_key:=proof->>'sessionId';
 IF mode<>'READ' THEN
  INSERT INTO hft.posting_session(session_id,actor_subject,expires_at) VALUES(session_key,actor,to_timestamp(session_exp)) ON CONFLICT(session_id) DO NOTHING;
 END IF;
 IF NOT EXISTS(SELECT 1 FROM hft.posting_session ps WHERE ps.session_id=session_key AND ps.actor_subject=actor AND ps.expires_at=to_timestamp(session_exp) AND ps.revoked_at IS NULL AND ps.expires_at>clock_timestamp())
 THEN RAISE EXCEPTION 'HF111_SESSION_REVOKED_OR_CONFLICT' USING ERRCODE='42501'; END IF;
 IF mode='OPEN_READ' THEN RETURN jsonb_build_object('state','SESSION_ADMITTED'); END IF;
 IF action='READ' THEN RETURN hft.p3_read_masters_v1(p,proof); END IF;
 IF action='SUBMIT' THEN
  -- This slice admits description edits only; preserve existing literal UOM
  -- and tracking type. The original P3 compare-and-set still binds revision.
  IF master_kind='ITEM' AND p->>'operation'='EDIT' AND NOT EXISTS(
   SELECT 1 FROM hft.item i WHERE i.legal_entity_id=e AND i.item_code=p->>'recordId' AND i.version::text=p->>'expectedVersion'
   AND i.uom COLLATE "C"=(p->'values'->>'uom') COLLATE "C" AND i.control_type=p->'values'->>'controlType')
  THEN RAISE EXCEPTION 'HF112_ITEM_DESCRIPTION_ONLY'; END IF;
  RETURN jsonb_build_object('state','PENDING_APPROVAL','requestId',hft.p3_submit_master_change_v1(p,proof)::text);
 END IF;
 IF action='DECIDE' THEN
  IF master_kind='EMPLOYEE' THEN RETURN hft.p3_decide_apply_employee_v1(p,proof); END IF;
  SELECT r.operation INTO pending_op FROM hft.p3_master_change_request r WHERE r.request_id=(p->>'requestId')::uuid
   AND r.legal_entity_id=e AND r.site_id=s AND r.warehouse_id=w AND r.kind=master_kind AND r.record_id=p->>'recordId'
   AND r.expected_version::text=p->>'expectedVersion' AND r.payload_sha256=p->>'requestPayloadSha256'
   AND (master_kind<>'ITEM' OR (r.proposed_values?'description' AND (r.operation='CREATE' OR EXISTS(
    SELECT 1 FROM hft.item i WHERE i.legal_entity_id=e AND i.item_code=r.record_id AND i.version=r.expected_version
    AND i.uom COLLATE "C"=(r.proposed_values->>'uom') COLLATE "C" AND i.control_type=r.proposed_values->>'controlType'))));
  IF pending_op IS NULL OR (master_kind<>'ITEM_VERSION' AND pending_op NOT IN('CREATE','EDIT','ACTIVATE'))
   OR (master_kind='ITEM_VERSION' AND pending_op NOT IN('CREATE','ACTIVATE','DEACTIVATE')) OR (master_kind='ITEM' AND pending_op NOT IN('CREATE','EDIT'))
  THEN RAISE EXCEPTION 'HF112_MASTER_ACTION_DENIED'; END IF;
  RETURN hft.p3_decide_apply_nonemployee_v1(p,proof);
 END IF;
 -- Bind only already independently enrolled person evidence to an active,
 -- exact-revision employee. No subject/person/email/roles supplied by caller.
 SELECT * INTO target FROM hft.employee t WHERE t.legal_entity_id=e AND t.site_id=s AND t.employee_id=p->>'recordId' AND t.active AND t.version::text=p->>'expectedVersion';
 IF target.employee_id IS NULL OR NOT EXISTS(SELECT 1 FROM hft.employee_revision rev WHERE rev.legal_entity_id=e AND rev.employee_id=target.employee_id AND rev.version=target.version)
 THEN RAISE EXCEPTION 'HF111_TARGET_REVISION_DENIED'; END IF;
 SELECT count(*) INTO n FROM hft.employee_person_link link JOIN hft.approval_human h USING(legal_entity_id,person_id) JOIN hft.approval_human_login l USING(legal_entity_id,person_id)
 WHERE link.legal_entity_id=e AND link.employee_id=target.employee_id AND clock_timestamp()>=link.valid_from AND clock_timestamp()<link.valid_until
 AND h.revoked_at IS NULL AND clock_timestamp()>=h.valid_from AND clock_timestamp()<h.valid_until
 AND NOT EXISTS(SELECT 1 FROM hft.employee_person_link_revocation rev WHERE rev.legal_entity_id=e AND rev.employee_id=target.employee_id)
 AND NOT EXISTS(SELECT 1 FROM hft.approval_human_revocation rev WHERE rev.legal_entity_id=e AND rev.person_id=link.person_id);
 IF n<>1 THEN RAISE EXCEPTION 'HF111_TARGET_PERSON_EVIDENCE_REQUIRED'; END IF;
 SELECT link.person_id,l.actor_subject,link.identity_evidence_sha256 INTO STRICT mapping FROM hft.employee_person_link link JOIN hft.approval_human_login l USING(legal_entity_id,person_id)
 WHERE link.legal_entity_id=e AND link.employee_id=target.employee_id;
 IF mapping.person_id=person OR mapping.actor_subject=actor OR mapping.identity_evidence_sha256=repeat('0',64)
 OR EXISTS(SELECT 1 FROM hft_app_roles.identity_binding b WHERE b.person_id=mapping.person_id OR (b.legal_entity_id=e AND (b.employee_id=target.employee_id OR b.subject=mapping.actor_subject)))
 THEN RAISE EXCEPTION 'HF111_DUPLICATE_OR_SELF_BINDING_DENIED'; END IF;
 INSERT INTO hft_app_roles.identity_binding(subject,legal_entity_id,employee_id,person_id,active) VALUES(mapping.actor_subject,e,target.employee_id,mapping.person_id,true);
 INSERT INTO hft_p3_employee.binding_event(request_id,legal_entity_id,employee_id,employee_version,person_id,subject,actor_subject,actor_person_id,source_evidence_sha256,request_sha256,reason)
 VALUES((p->>'requestId')::uuid,e,target.employee_id,target.version,mapping.person_id,mapping.actor_subject,actor,person,mapping.identity_evidence_sha256,digest,p->>'reason');
 RETURN jsonb_build_object('state','BINDING_VERIFIED','employeeId',target.employee_id,'version',target.version::text,'emailRegistrationRequired',true,'rolesGranted',false);
END $bridge$;
GRANT SELECT,INSERT ON hft.item_version_catalog TO hft_r1_p3_master_owner;
GRANT UPDATE(state) ON hft.item_version_catalog TO hft_r1_p3_master_owner;
GRANT SELECT ON hft.material_issue_line,hft.material_return_line TO hft_r1_p3_master_owner;
CREATE FUNCTION hft.hf113_version_transition_guard_v1() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog,pg_temp AS $version_guard$
BEGIN
 IF TG_RELID<>'hft.item_version_catalog'::regclass OR TG_WHEN<>'BEFORE' OR TG_OP IN('DELETE','TRUNCATE')
 OR TG_LEVEL<>'ROW' OR current_user<>'hft_r1_p3_master_owner' OR session_user<>'hft_r1_p3_employee_np_login'
 OR current_setting('transaction_isolation')<>'serializable'
 OR NOT pg_has_role(session_user,'hft_r1_p3_master_runtime','MEMBER') OR pg_has_role(session_user,'hft_r1_p3_master_runtime','SET') OR pg_has_role(session_user,'hft_r1_p3_master_runtime','USAGE')
 THEN RAISE EXCEPTION 'HF113_VERSION_DIRECT_MUTATION_DENIED' USING ERRCODE='42501'; END IF;
 IF TG_OP='INSERT' THEN
  IF NEW.state<>'DRAFT' THEN RAISE EXCEPTION 'HF113_VERSION_TRANSITION_DENIED'; END IF;
 ELSIF TG_OP='UPDATE' THEN
  IF (NEW.legal_entity_id,NEW.item_code,NEW.version_code,NEW.introduced_at,NEW.created_by) IS DISTINCT FROM
     (OLD.legal_entity_id,OLD.item_code,OLD.version_code,OLD.introduced_at,OLD.created_by)
   OR (OLD.state,NEW.state) NOT IN (('DRAFT','ACTIVE'),('ACTIVE','RETIRED'))
  THEN RAISE EXCEPTION 'HF113_VERSION_TRANSITION_DENIED'; END IF;
 ELSE RAISE EXCEPTION 'HF113_VERSION_DIRECT_MUTATION_DENIED'; END IF;
 RETURN NEW;
END $version_guard$;
CREATE FUNCTION hft.hf113_version_audit_guard_v1() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $version_audit$
DECLARE rid text; rv bigint; op text;
BEGIN
 IF TG_RELID<>'hft.item_version_catalog'::regclass OR TG_WHEN<>'AFTER' OR TG_LEVEL<>'ROW' OR TG_OP NOT IN('INSERT','UPDATE')
 THEN RAISE EXCEPTION 'HF113_VERSION_AUDIT_CONTEXT_DENIED'; END IF;
 rid:=upper(encode(sha256(hft.p2_length_prefixed_v1(ARRAY['HFT-R1-P3-ITEM-VERSION-IDENTITY-V1',NEW.legal_entity_id,NEW.item_code,NEW.version_code])),'hex'));
 rv:=CASE NEW.state WHEN 'DRAFT' THEN 1 WHEN 'ACTIVE' THEN 2 ELSE 3 END;
 op:=CASE NEW.state WHEN 'DRAFT' THEN 'CREATE' WHEN 'ACTIVE' THEN 'ACTIVATE' ELSE 'DEACTIVATE' END;
 IF NOT EXISTS(SELECT 1 FROM hft.p3_master_revision mr JOIN hft.p3_master_change_request req ON req.request_id=mr.request_id
 JOIN hft.p3_master_decision d ON d.request_id=req.request_id
 JOIN hft.p3_master_audit a ON a.request_id=req.request_id AND a.event_type='APPLIED'
 WHERE mr.legal_entity_id=NEW.legal_entity_id AND mr.kind='ITEM_VERSION' AND mr.record_id=rid AND mr.version=rv
 AND req.legal_entity_id=NEW.legal_entity_id AND req.kind='ITEM_VERSION' AND req.record_id=rid AND req.operation=op AND req.expected_version=rv-1
 AND req.proposed_values->>'itemCode'=NEW.item_code AND req.proposed_values->>'versionCode'=NEW.version_code
 AND mr.after_snapshot->'master_values'->>'itemCode'=NEW.item_code AND mr.after_snapshot->'master_values'->>'versionCode'=NEW.version_code
 AND mr.after_snapshot->'master_values'->>'state'=NEW.state AND d.decision='APPROVED' AND d.approver_subject=mr.actor_subject
 AND a.actor_subject=mr.actor_subject AND (op<>'CREATE' OR NEW.created_by=mr.actor_subject))
 THEN RAISE EXCEPTION 'HF113_VERSION_AUDIT_REQUIRED'; END IF;
 RETURN NULL;
END $version_audit$;
GRANT CREATE ON SCHEMA hft TO hft_r1_p3_master_owner;
ALTER FUNCTION hft.hf113_version_audit_guard_v1() OWNER TO hft_r1_p3_master_owner;
REVOKE CREATE ON SCHEMA hft FROM hft_r1_p3_master_owner;
REVOKE ALL ON FUNCTION hft.hf113_version_transition_guard_v1(),hft.hf113_version_audit_guard_v1() FROM PUBLIC,hft_r1_app_runtime,hft_r1_p3_master_runtime,hft_r1_p3_employee_np_login;
DROP TRIGGER immutable_item_version_catalog ON hft.item_version_catalog;
CREATE TRIGGER hf113_version_transition BEFORE INSERT OR UPDATE OR DELETE ON hft.item_version_catalog FOR EACH ROW EXECUTE FUNCTION hft.hf113_version_transition_guard_v1();
CREATE TRIGGER hf113_version_no_truncate BEFORE TRUNCATE ON hft.item_version_catalog FOR EACH STATEMENT EXECUTE FUNCTION hft.hf113_version_transition_guard_v1();
CREATE CONSTRAINT TRIGGER hf113_version_audit AFTER INSERT OR UPDATE ON hft.item_version_catalog DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION hft.hf113_version_audit_guard_v1();
ALTER TABLE hft.item_version_catalog ENABLE ALWAYS TRIGGER hf113_version_transition;
ALTER TABLE hft.item_version_catalog ENABLE ALWAYS TRIGGER hf113_version_no_truncate;
ALTER TABLE hft.item_version_catalog ENABLE ALWAYS TRIGGER hf113_version_audit;
COMMIT;
