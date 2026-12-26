-- HF176 Singapore test only. Receipt reporting and external reference history. No ledger posts.
BEGIN;
SET LOCAL lock_timeout='5s';
SET LOCAL statement_timeout='20s';
DO $target$
BEGIN
 IF current_database()<>'hft_r1_retained_masters_np077' OR (SELECT oid::text FROM pg_database WHERE datname=current_database())<>'16397' OR current_setting('server_version_num')<>'180007' OR pg_is_in_recovery() OR session_user<>'hft_r1_retained_masters_np077_owner' THEN RAISE EXCEPTION 'HF176_TARGET_DENIED'; END IF;
END $target$;
SELECT pg_advisory_xact_lock(1212568624,77);
DO $permissions$ BEGIN
 IF session_user='hft_r1_retained_masters_np077_owner' THEN
  IF EXISTS(SELECT FROM pg_auth_members WHERE member=session_user::regrole AND grantor=session_user::regrole AND roleid IN('hft_r1_phase1_owner'::regrole,'hft_r1_phase1_inventory_owner'::regrole)) THEN RAISE EXCEPTION 'HF176_ROLE_BASELINE'; END IF;
  GRANT hft_r1_phase1_owner,hft_r1_phase1_inventory_owner TO hft_r1_retained_masters_np077_owner WITH SET TRUE, INHERIT FALSE, ADMIN FALSE;
 END IF;
END $permissions$;

SET LOCAL ROLE hft_r1_phase1_owner;
DO $patch$
DECLARE
 fn regprocedure:='hft_phase1.dispatch_v1(jsonb,jsonb)'::regprocedure;
 definition text;
BEGIN
 IF NOT EXISTS(SELECT FROM pg_proc WHERE oid=fn AND pg_get_userbyid(proowner)=current_user
 AND prosecdef=true AND encode(sha256(convert_to(prosrc,'UTF8')),'hex')='b2351333f7d3dc20bc3672f91ed23e245bdda8b3199c4c339659e4271cc08aee')
 THEN RAISE EXCEPTION 'HF176_BASELINE_DENIED'; END IF;
 IF EXISTS(SELECT FROM hft_phase1.operation o WHERE o.result->>'kind'='DISPATCH_EWAY_EVENT') THEN RAISE EXCEPTION 'HF176_HAS_ACTIVITY'; END IF;
 definition:=pg_get_functiondef(fn);
 definition:=replace(definition,$old$ ELSIF kind='DISPATCH_EWAY_EVENT' AND action='DISPATCH_EWAY_EVENT' THEN
  -- Retain every external report. No edits to the invoice, issued goods or prior references.
  IF NOT dispatch_access OR (SELECT count(*) FROM jsonb_object_keys(p))<>16 OR
    NOT p ?& ARRAY['requestId','expectedVersion','code','lockId','previousId','event','reason','reference','number','issuedAt','validUntil']
    OR EXISTS(SELECT FROM jsonb_each(p) t WHERE jsonb_typeof(t.value)<>'string')
    OR p->>'event' NOT IN('CORRECT','EXTEND','CANCEL')
    OR length(btrim(p->>'reason')) NOT BETWEEN 5 AND 300 OR length(btrim(p->>'reference')) NOT BETWEEN 2 AND 120
    OR ((p->>'reason')||(p->>'reference'))~'[[:cntrl:]]'
    OR p->>'number'!~'^[1-9][0-9]{11}$'
    OR p->>'issuedAt'!~'^20[0-9]{2}-[0-9]{2}-[0-9]{2}T([01][0-9]|2[0-3]):[0-5][0-9]:[0-5][0-9]$'
    OR p->>'validUntil'!~'^20[0-9]{2}-[0-9]{2}-[0-9]{2}T([01][0-9]|2[0-3]):[0-5][0-9]:[0-5][0-9]$'
   THEN RAISE EXCEPTION 'HF176_EVENT_INPUT'; END IF;
  SELECT o.result->'after' INTO draft_doc FROM hft_phase1.operation o
   WHERE (o.host_entity,o.host_site,o.host_warehouse)=(he,hs,hw)
     AND o.result->>'kind'='DISPATCH_DOCUMENT' AND o.result->>'action'='DISPATCH_DRAFT_SAVE'
     AND o.result->>'code'=code ORDER BY (o.result->'after'->>'revision')::bigint DESC LIMIT 1;
  SELECT o.result->'after' INTO before_row FROM hft_phase1.operation o
   WHERE (o.host_entity,o.host_site,o.host_warehouse)=(he,hs,hw)
    AND o.result->>'kind' IN('DISPATCH_EWAY','DISPATCH_EWAY_EVENT')
    AND o.result->>'code'=code AND o.result->'after'->>'lockId'=p->>'lockId'
   ORDER BY coalesce((o.result->'after'->>'sequence')::int,0) DESC LIMIT 1;
  IF draft_doc IS NULL OR before_row IS NULL OR draft_doc->>'state' NOT IN('LOCKED','CHALLAN_READY')
   OR draft_doc->>'revision' IS DISTINCT FROM expected::text
   OR draft_doc->'invoice'->>'lockId' IS DISTINCT FROM p->>'lockId'
   OR before_row->>'requestId' IS DISTINCT FROM p->>'previousId' OR before_row->>'event'='CANCEL'
   THEN RAISE EXCEPTION 'HF176_EVENT_STALE'; END IF;
  IF (p->>'event'<>'CORRECT' AND (p->>'number'<>before_row->>'number' OR p->>'issuedAt'<>before_row->>'issuedAt'))
   OR (p->>'event'='EXTEND' AND p->>'validUntil'<=before_row->>'validUntil')
   OR (p->>'event'='CANCEL' AND p->>'validUntil'<>before_row->>'validUntil')
   OR (p->>'event'='CORRECT' AND (p->>'number',p->>'issuedAt',p->>'validUntil')=(before_row->>'number',before_row->>'issuedAt',before_row->>'validUntil'))
   OR (draft_doc->'document'->>'ewayBillNo'<>'' AND draft_doc->'document'->>'ewayBillNo'<>p->>'number')
   OR (draft_doc->'document'->>'ewayBillDate'<>'' AND draft_doc->'document'->>'ewayBillDate'<>left(p->>'issuedAt',10))
   OR (p->>'event'='CORRECT' AND draft_doc->'document'->>'ewayBillValidUntil'<>'' AND p->>'validUntil'<>before_row->>'validUntil'
       AND draft_doc->'document'->>'ewayBillValidUntil'<>left(p->>'validUntil',10))
   THEN RAISE EXCEPTION 'HF176_EVENT_INPUT'; END IF;
  BEGIN
   IF (p->>'issuedAt')::timestamp < (before_row->>'invoiceDate')::date OR
      (p->>'issuedAt')::timestamp > (now_at AT TIME ZONE 'Asia/Kolkata') OR
      (p->>'validUntil')::timestamp <= (p->>'issuedAt')::timestamp
     THEN RAISE EXCEPTION 'HF174_EWAY_TIME'; END IF;
  EXCEPTION WHEN datetime_field_overflow OR invalid_datetime_format THEN RAISE EXCEPTION 'HF174_EWAY_TIME';
  END;
  IF EXISTS(SELECT FROM hft_phase1.operation o WHERE o.host_entity=he AND (
    (o.result->>'kind' IN('DISPATCH_EWAY','DISPATCH_EWAY_EVENT') AND o.result->'after'->>'number'=p->>'number' AND o.result->'after'->>'lockId'<>p->>'lockId')
    OR (o.result->>'kind'='DISPATCH_DOCUMENT' AND o.result->'after'->>'state'='LOCKED'
        AND o.result->'after'->'invoice'->>'lockId'<>p->>'lockId' AND o.result->'after'->'document'->>'ewayBillNo'=p->>'number')))
   THEN RAISE EXCEPTION 'HF174_EWAY_DUPLICATE'; END IF;
  after_row:=before_row||jsonb_build_object('number',p->>'number','issuedAt',p->>'issuedAt','validUntil',p->>'validUntil',
    'event',p->>'event','reason',btrim(p->>'reason'),'reference',btrim(p->>'reference'),'previousId',p->>'previousId',
    'sequence',coalesce((before_row->>'sequence')::int,0)+1,'rootId',coalesce(before_row->>'rootId',before_row->>'requestId'),
    'method','ENTRY','recordedBy',emp,'employer',e,'recordedAt',now_at,'requestId',rid);
 ELSIF kind='DISPATCH_DOCUMENT' AND action='DISPATCH_DRAFT_SAVE' THEN$old$,$new$ ELSIF kind='DISPATCH_DOCUMENT' AND action='DISPATCH_DRAFT_SAVE' THEN$new$);
 definition:=replace(definition,$old$o.result->>'kind' IN('DISPATCH_EWAY','DISPATCH_EWAY_EVENT') AND o.result->'after'->>'number'=draft_doc$old$,$new$o.result->>'kind'='DISPATCH_EWAY' AND o.result->'after'->>'number'=draft_doc$new$);
 definition:=replace(definition,$old$o.result->>'kind' IN('DISPATCH_EWAY','DISPATCH_EWAY_EVENT') AND (o.result$old$,$new$o.result->>'kind'='DISPATCH_EWAY' AND (o.result$new$);
 definition:=replace(definition,$old$coalesce(ew.numbers,'')$old$,$new$coalesce(ew.result->'after'->>'number','')$new$);
 definition:=replace(definition,$old$   LEFT JOIN LATERAL (
    SELECT jsonb_agg(o.result->'after' ORDER BY coalesce((o.result->'after'->>'sequence')::int,0)) AS history,
      string_agg(o.result->'after'->>'number',' ') AS numbers
    FROM hft_phase1.operation o WHERE (o.host_entity,o.host_site,o.host_warehouse)=(he,hs,hw)
     AND o.result->>'kind' IN ('DISPATCH_EWAY','DISPATCH_EWAY_EVENT')
     AND o.result->>'code'=d.code AND o.result->'after'->>'lockId'=d.record->'invoice'->>'lockId'
   ) ew ON true
$old$,$new$   LEFT JOIN hft_phase1.operation ew ON (ew.host_entity,ew.host_site,ew.host_warehouse)=(he,hs,hw)
    AND ew.result->>'kind'='DISPATCH_EWAY' AND ew.result->>'action'='DISPATCH_EWAY_LINK'
    AND ew.result->>'code'=d.code AND ew.result->'after'->>'lockId'=d.record->'invoice'->>'lockId'
$new$);
 definition:=replace(definition,$old$'eway',ew.history->-1,'ewayHistory',ew.history,$old$,$new$'eway',ew.result->'after',$new$);
 definition:=replace(definition,$old$CASE WHEN ew.history IS NULL$old$,$new$CASE WHEN ew.request_id IS NULL$new$);
 definition:=replace(definition,$old$'DISPATCH_DRAFT_SAVE','DISPATCH_EWAY_LINK','DISPATCH_EWAY_EVENT')$old$,$new$'DISPATCH_DRAFT_SAVE','DISPATCH_EWAY_LINK')$new$);
 definition:=replace(definition,$old$'DISPATCH_EWAY_LINK','DISPATCH_EWAY_EVENT','RECONCILE'$old$,$new$'DISPATCH_EWAY_LINK','RECONCILE'$new$);
 EXECUTE definition;
 IF NOT EXISTS(SELECT FROM pg_proc WHERE oid=fn AND pg_get_userbyid(proowner)=current_user
 AND prosecdef=true AND encode(sha256(convert_to(prosrc,'UTF8')),'hex')='ae9fe36b75f28c1253f13cb0b3bf85f174d33982824727fa1b8d6255fbe727b7')
 THEN RAISE EXCEPTION 'HF176_READBACK_DENIED'; END IF;
END $patch$;
RESET ROLE;
SET LOCAL ROLE hft_r1_phase1_inventory_owner;
DO $patch$
DECLARE
 fn regprocedure:='hft_phase1_inventory.dispatch_v1(jsonb,jsonb)'::regprocedure;
 definition text;
BEGIN
 IF NOT EXISTS(SELECT FROM pg_proc WHERE oid=fn AND pg_get_userbyid(proowner)=current_user
 AND prosecdef=true AND encode(sha256(convert_to(prosrc,'UTF8')),'hex')='efd112eee6ac59ec99458f7723195bd5e57ad976ec94ae05440ade3093bb8cb2')
 THEN RAISE EXCEPTION 'HF176_BASELINE_DENIED'; END IF;
 definition:=pg_get_functiondef(fn);
 definition:=replace(definition,$old$ IF action='RECEIPTS' THEN
  -- Exact warehouse and action. Rejected deliveries have no stock entries. Never return raw evidence bytes.
  SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x."requestId"),'[]'::jsonb) INTO rows FROM (
   SELECT op.request_id::text AS "requestId",op.employee_id AS "operatorId",op.recorded_at AS "recordedAt",
    op.payload->>'locationId' AS "locationId",op.payload->>'batch' AS batch,op.payload->>'serial' AS serial,
    op.result - 'movements' AS result
   FROM hft_phase1_inventory.operation op WHERE op.action='RECEIVE' AND (op.host_entity,op.host_site,op.host_warehouse)=(he,hs,hw)
    AND (coalesce(p->>'after','')='' OR op.request_id>(p->>'after')::uuid)
   ORDER BY op.request_id LIMIT 101) x;
  RETURN jsonb_build_object('state','RECEIPTS_VERIFIED','rows',rows);
 END IF;
 IF action='INVOICES' THEN$old$,$new$ IF action='INVOICES' THEN$new$);
 definition:=replace(definition,$old$'INVOICES','RECEIPTS','CUSTODY','MOVEMENT_PHOTO'$old$,$new$'INVOICES','CUSTODY','MOVEMENT_PHOTO'$new$);
 EXECUTE definition;
 IF NOT EXISTS(SELECT FROM pg_proc WHERE oid=fn AND pg_get_userbyid(proowner)=current_user
 AND prosecdef=true AND encode(sha256(convert_to(prosrc,'UTF8')),'hex')='de63f425d158455a39aa162c925251eeccf9a97f65b79705054def3d1514f925')
 THEN RAISE EXCEPTION 'HF176_READBACK_DENIED'; END IF;
END $patch$;
RESET ROLE;
DO $cleanup$ BEGIN
 IF session_user='hft_r1_retained_masters_np077_owner' THEN
  REVOKE hft_r1_phase1_owner,hft_r1_phase1_inventory_owner FROM hft_r1_retained_masters_np077_owner GRANTED BY CURRENT_USER;
  IF pg_has_role(session_user,'hft_r1_phase1_owner','SET') OR pg_has_role(session_user,'hft_r1_phase1_inventory_owner','SET') THEN RAISE EXCEPTION 'HF176_ROLE_RESTORE'; END IF;
 END IF;
END $cleanup$;
COMMIT;
