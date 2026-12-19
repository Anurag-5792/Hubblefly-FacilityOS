-- HF174 Singapore test only. Immutable invoice-bound external references. No stock writer.
BEGIN;
SET LOCAL lock_timeout='5s';
SET LOCAL statement_timeout='20s';
DO $target$
BEGIN
 IF current_database()<>'hft_r1_retained_masters_np077' OR (SELECT oid::text FROM pg_database WHERE datname=current_database())<>'16397' OR current_setting('server_version_num')<>'180007' OR pg_is_in_recovery() OR session_user<>'hft_r1_retained_masters_np077_owner' THEN RAISE EXCEPTION 'HF174_TARGET_DENIED'; END IF;
END $target$;
SELECT pg_advisory_xact_lock(1212568624,77);
DO $permissions$ BEGIN
 IF session_user='hft_r1_retained_masters_np077_owner' THEN
  IF EXISTS(SELECT FROM pg_auth_members WHERE member=session_user::regrole AND grantor=session_user::regrole AND roleid IN('hft_r1_phase1_owner'::regrole)) THEN RAISE EXCEPTION 'HF174_ROLE_BASELINE'; END IF;
  GRANT hft_r1_phase1_owner TO hft_r1_retained_masters_np077_owner WITH SET TRUE, INHERIT FALSE, ADMIN FALSE;
 END IF;
END $permissions$;

SET LOCAL ROLE hft_r1_phase1_owner;
DO $patch$
DECLARE
 fn regprocedure:='hft_phase1.dispatch_v1(jsonb,jsonb)'::regprocedure;
 definition text;
BEGIN
 IF NOT EXISTS(SELECT FROM pg_proc WHERE oid=fn AND pg_get_userbyid(proowner)=current_user
 AND prosecdef=true AND encode(sha256(convert_to(prosrc,'UTF8')),'hex')='ae9fe36b75f28c1253f13cb0b3bf85f174d33982824727fa1b8d6255fbe727b7')
 THEN RAISE EXCEPTION 'HF174_BASELINE_DENIED'; END IF;
 IF EXISTS(SELECT FROM hft_phase1.operation o WHERE o.result->>'kind'='DISPATCH_EWAY') THEN RAISE EXCEPTION 'HF174_HAS_ACTIVITY'; END IF;
 definition:=pg_get_functiondef(fn);
 definition:=replace(definition,$old$    IF draft_doc->>'ewayBillNo'<>'' AND EXISTS(SELECT FROM hft_phase1.operation o WHERE o.host_entity=he AND (
      (o.result->>'kind'='DISPATCH_EWAY' AND o.result->'after'->>'number'=draft_doc->>'ewayBillNo')
      OR (o.result->>'kind'='DISPATCH_DOCUMENT' AND o.result->'after'->>'state'='LOCKED'
         AND o.result->'after'->'document'->>'ewayBillNo'=draft_doc->>'ewayBillNo')))
     THEN RAISE EXCEPTION 'HF174_EWAY_DUPLICATE'; END IF;
    -- The existing exclusive writer lock serialises number checks across all warehouses.$old$,$new$    -- The existing exclusive writer lock serialises number checks across all warehouses.$new$);
 definition:=replace(definition,$old$ ELSIF kind='DISPATCH_EWAY' AND action='DISPATCH_EWAY_LINK' THEN
  -- Link an external reference independently of the immutable invoice and stock release.
  IF NOT dispatch_access OR (SELECT count(*) FROM jsonb_object_keys(p))<>16 OR
    NOT p ?& ARRAY['requestId','expectedVersion','code','lockId','irn','invoiceNumber','invoiceDate','number','issuedAt','validUntil','method']
    OR EXISTS(SELECT FROM jsonb_each(p) t WHERE jsonb_typeof(t.value)<>'string')
    OR p->>'method' NOT IN('ENTRY','JSON') OR p->>'number'!~'^[1-9][0-9]{11}$'
    OR p->>'issuedAt'!~'^20[0-9]{2}-[0-9]{2}-[0-9]{2}T([01][0-9]|2[0-3]):[0-5][0-9]:[0-5][0-9]$'
    OR p->>'validUntil'!~'^20[0-9]{2}-[0-9]{2}-[0-9]{2}T([01][0-9]|2[0-3]):[0-5][0-9]:[0-5][0-9]$'
   THEN RAISE EXCEPTION 'HF174_EWAY_INPUT'; END IF;
  SELECT o.result->'after' INTO draft_doc FROM hft_phase1.operation o
   WHERE (o.host_entity,o.host_site,o.host_warehouse)=(he,hs,hw)
     AND o.result->>'kind'='DISPATCH_DOCUMENT' AND o.result->>'action'='DISPATCH_DRAFT_SAVE'
     AND o.result->>'code'=code ORDER BY (o.result->'after'->>'revision')::bigint DESC LIMIT 1;
  IF draft_doc IS NULL OR draft_doc->>'state' NOT IN('LOCKED','CHALLAN_READY')
   OR draft_doc->'document'->>'documentType' IS DISTINCT FROM 'TAX_INVOICE'
   OR draft_doc->>'revision' IS DISTINCT FROM expected::text
   OR draft_doc->'invoice'->>'lockId' IS DISTINCT FROM p->>'lockId'
   OR draft_doc->'invoice'->>'number' IS DISTINCT FROM p->>'invoiceNumber'
   OR draft_doc->'invoice'->>'date' IS DISTINCT FROM p->>'invoiceDate'
   OR coalesce(draft_doc->'source'->>'irn','')<>p->>'irn'
   OR (draft_doc->'document'->>'ewayBillNo'<>'' AND draft_doc->'document'->>'ewayBillNo'<>p->>'number')
   OR (draft_doc->'document'->>'ewayBillDate'<>'' AND draft_doc->'document'->>'ewayBillDate'<>left(p->>'issuedAt',10))
   OR (draft_doc->'document'->>'ewayBillValidUntil'<>'' AND draft_doc->'document'->>'ewayBillValidUntil'<>left(p->>'validUntil',10))
   THEN RAISE EXCEPTION 'HF174_EWAY_BINDING'; END IF;
  BEGIN
   IF (p->>'issuedAt')::timestamp < (p->>'invoiceDate')::date OR
      (p->>'issuedAt')::timestamp > (now_at AT TIME ZONE 'Asia/Kolkata') OR
      (p->>'validUntil')::timestamp <= (p->>'issuedAt')::timestamp
     THEN RAISE EXCEPTION 'HF174_EWAY_TIME'; END IF;
  EXCEPTION WHEN datetime_field_overflow OR invalid_datetime_format THEN RAISE EXCEPTION 'HF174_EWAY_TIME';
  END;
  IF EXISTS(SELECT FROM hft_phase1.operation o WHERE o.host_entity=he AND (
    (o.result->>'kind'='DISPATCH_EWAY' AND (o.result->'after'->>'number'=p->>'number' OR o.result->'after'->>'lockId'=p->>'lockId'))
    OR (o.result->>'kind'='DISPATCH_DOCUMENT' AND o.result->'after'->>'state'='LOCKED'
        AND o.result->'after'->'invoice'->>'lockId'<>p->>'lockId' AND o.result->'after'->'document'->>'ewayBillNo'=p->>'number')))
   THEN RAISE EXCEPTION 'HF174_EWAY_DUPLICATE'; END IF;
  before_row:=NULL;
  after_row:=jsonb_build_object('lockId',p->>'lockId','invoiceNumber',p->>'invoiceNumber','invoiceDate',p->>'invoiceDate',
    'irn',p->>'irn','number',p->>'number','issuedAt',p->>'issuedAt','validUntil',p->>'validUntil','status','EXTERNAL_UNVERIFIED',
    'method',p->>'method','recordedBy',emp,'employer',e,'recordedAt',now_at,'requestId',rid);
 ELSIF kind='DISPATCH_DOCUMENT' AND action='DISPATCH_DRAFT_SAVE' THEN$old$,$new$ ELSIF kind='DISPATCH_DOCUMENT' AND action='DISPATCH_DRAFT_SAVE' THEN$new$);
 definition:=replace(definition,$old$coalesce(d.record->'document'->>'ewayBillNo','')||' '||coalesce(ew.result->'after'->>'number','')$old$,$new$coalesce(d.record->'document'->>'ewayBillNo','')$new$);
 definition:=replace(definition,$old$   LEFT JOIN hft_phase1_inventory.dispatch_receipt_v1 v ON (v.host_entity,v.host_site,v.host_warehouse,v.code)=(he,hs,hw,d.code)
   LEFT JOIN hft_phase1.operation ew ON (ew.host_entity,ew.host_site,ew.host_warehouse)=(he,hs,hw)
    AND ew.result->>'kind'='DISPATCH_EWAY' AND ew.result->>'action'='DISPATCH_EWAY_LINK'
    AND ew.result->>'code'=d.code AND ew.result->'after'->>'lockId'=d.record->'invoice'->>'lockId'$old$,$new$   LEFT JOIN hft_phase1_inventory.dispatch_receipt_v1 v ON (v.host_entity,v.host_site,v.host_warehouse,v.code)=(he,hs,hw,d.code)$new$);
 definition:=replace(definition,$old$SELECT d.code,d.record||CASE WHEN ew.request_id IS NULL THEN '{}'::jsonb ELSE jsonb_build_object('eway',ew.result->'after','externalEwayBillStatus','EXTERNAL_UNVERIFIED') END||CASE WHEN v.request_id$old$,$new$SELECT d.code,d.record||CASE WHEN v.request_id$new$);
 definition:=replace(definition,$old$'BOM_ACTIVATE','DISPATCH_DRAFT_SAVE','DISPATCH_EWAY_LINK')$old$,$new$'BOM_ACTIVATE','DISPATCH_DRAFT_SAVE')$new$);
 definition:=replace(definition,$old$'DISPATCH_DRAFT_SAVE','DISPATCH_EWAY_LINK','RECONCILE'$old$,$new$'DISPATCH_DRAFT_SAVE','RECONCILE'$new$);
 EXECUTE definition;
 IF NOT EXISTS(SELECT FROM pg_proc WHERE oid=fn AND pg_get_userbyid(proowner)=current_user
 AND prosecdef=true AND encode(sha256(convert_to(prosrc,'UTF8')),'hex')='767c4a2773c7c7e9a462d0c3009747de75ba24988d6088712a2063f5ac88a0fe')
 THEN RAISE EXCEPTION 'HF174_READBACK_DENIED'; END IF;
END $patch$;
RESET ROLE;
DO $cleanup$ BEGIN
 IF session_user='hft_r1_retained_masters_np077_owner' THEN
  REVOKE hft_r1_phase1_owner FROM hft_r1_retained_masters_np077_owner GRANTED BY CURRENT_USER;
  IF pg_has_role(session_user,'hft_r1_phase1_owner','SET') THEN RAISE EXCEPTION 'HF174_ROLE_RESTORE'; END IF;
 END IF;
END $cleanup$;
COMMIT;
