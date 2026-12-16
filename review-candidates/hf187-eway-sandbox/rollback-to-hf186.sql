-- HF187 Singapore test only. Separate Clear sandbox request journal. No stock writer.
BEGIN;
SET LOCAL lock_timeout='5s';
SET LOCAL statement_timeout='20s';
DO $target$
BEGIN
 IF current_database()<>'hft_r1_retained_masters_np077' OR (SELECT oid::text FROM pg_database WHERE datname=current_database())<>'16397' OR current_setting('server_version_num')<>'180007' OR pg_is_in_recovery() OR session_user<>'hft_r1_retained_masters_np077_owner' THEN RAISE EXCEPTION 'HF187_TARGET_DENIED'; END IF;
END $target$;
SELECT pg_advisory_xact_lock(1212568624,77);
DO $permissions$ BEGIN
 IF session_user='hft_r1_retained_masters_np077_owner' THEN
  IF EXISTS(SELECT FROM pg_auth_members WHERE member=session_user::regrole AND grantor=session_user::regrole AND roleid IN('hft_r1_phase1_owner'::regrole)) THEN RAISE EXCEPTION 'HF187_ROLE_BASELINE'; END IF;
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
 AND prosecdef=true AND encode(sha256(convert_to(prosrc,'UTF8')),'hex')='86c6f41b8af4ce7ca438144b693cc4686ada2bc831110dc7185357dab4baf9dd') THEN RAISE EXCEPTION 'HF187_BASELINE_DENIED'; END IF;
 IF EXISTS(SELECT FROM hft_phase1.operation o WHERE o.result->>'kind'='EWAY_TRIAL') THEN RAISE EXCEPTION 'HF187_HAS_ACTIVITY'; END IF;
 definition:=pg_get_functiondef(fn);
 definition:=replace(definition,$old$'DISPATCH_EWAY_EVENT','EWAY_TRIAL') OR p->>'requestId'$old$,$new$'DISPATCH_EWAY_EVENT') OR p->>'requestId'$new$);
 definition:=replace(definition,$old$
 IF (kind='EWAY_TRIAL') IS DISTINCT FROM (action='EWAY_TRIAL') THEN RAISE EXCEPTION 'HF187_INPUT_DENIED'; END IF;
 IF kind='EMPLOYEE' THEN$old$,$new$
 IF kind='EMPLOYEE' THEN$new$);
 definition:=replace(definition,$old$ ELSIF kind='EWAY_TRIAL' AND action='EWAY_TRIAL' THEN
  -- Append-only, separate sandbox evidence. No inventory or external reference mutation.
  IF owner_access IS NOT TRUE OR (SELECT count(*) FROM jsonb_object_keys(p))<>14
    OR NOT (p ?& ARRAY['phase','number','reason','fingerprint','lockId','previousId'])
    OR EXISTS(SELECT FROM jsonb_each(p) j WHERE jsonb_typeof(j.value)<>'string')
    OR p->>'fingerprint'!~'^[0-9a-f]{64}$'
    OR p->>'phase' NOT IN ('GENERATING','GENERATED','CANCELLING','CANCELLED')
    OR p->>'reason' NOT IN ('','DUPLICATE','DATA_ENTRY_MISTAKE','ORDER_CANCELLED','OTHERS')
    OR (p->>'phase' IN ('CANCELLING','CANCELLED'))<>(p->>'reason'<>'')
    OR (CASE WHEN p->>'phase'='GENERATING' THEN p->>'number'<>'' ELSE p->>'number'!~'^[1-9][0-9]{11}$' END)
   THEN RAISE EXCEPTION 'HF187_INPUT_DENIED'; END IF;
  SELECT o.result->'after' INTO draft_doc FROM hft_phase1.operation o
   WHERE (o.host_entity,o.host_site,o.host_warehouse)=(he,hs,hw) AND o.result->>'code'=code
   AND o.result->>'kind'='DISPATCH_DOCUMENT' ORDER BY (o.result->'after'->>'revision')::bigint DESC LIMIT 1;
  IF draft_doc IS NULL OR draft_doc->>'state' NOT IN ('LOCKED','CHALLAN_READY')
    OR draft_doc->'invoice'->>'lockId' IS DISTINCT FROM p->>'lockId'
    OR draft_doc->'invoice'->>'number'!~'^TEST-[A-Z0-9-]{1,11}$'
    OR draft_doc->>'revision' IS DISTINCT FROM expected::text
    OR draft_doc->'document'->>'consignorGstin' IS DISTINCT FROM '06AAFCD5862R017'
    OR draft_doc->'document'->>'consigneeGstin' IS DISTINCT FROM '24AAFCD5862R005'
    OR coalesce(draft_doc->'document'->>'ewayBillNo','')<>''
    OR EXISTS(SELECT FROM hft_phase1.operation o WHERE o.result->>'kind'='DISPATCH_EWAY' AND o.result->'after'->>'lockId'=p->>'lockId')
    OR EXISTS(SELECT FROM hft_phase1_inventory.dispatch_receipt_v1 v WHERE (v.host_entity,v.host_site,v.host_warehouse,v.code)=(he,hs,hw,p->>'code'))
   THEN RAISE EXCEPTION 'HF187_BINDING_DENIED'; END IF;
  SELECT o.result->'after' INTO before_row FROM hft_phase1.operation o
   WHERE (o.host_entity,o.host_site,o.host_warehouse)=(he,hs,hw) AND o.result->>'code'=code
    AND o.result->>'kind'='EWAY_TRIAL' AND o.result->'after'->>'lockId'=p->>'lockId'
   ORDER BY (o.result->'after'->>'sequence')::int DESC LIMIT 1;
  IF coalesce(before_row->>'requestId','')<>p->>'previousId'
   OR (coalesce(before_row->>'phase','START'),p->>'phase') NOT IN
    (('START','GENERATING'),('GENERATING','GENERATED'),('GENERATED','CANCELLING'),('CANCELLING','CANCELLED'))
   OR (p->>'phase' IN ('CANCELLING','CANCELLED') AND p->>'number' IS DISTINCT FROM before_row->>'number')
   OR (p->>'phase'='CANCELLED' AND p->>'reason' IS DISTINCT FROM before_row->>'reason')
   OR (p->>'phase'='GENERATED' AND EXISTS(SELECT FROM hft_phase1.operation o WHERE o.result->>'kind'='EWAY_TRIAL' AND o.result->'after'->>'number'=p->>'number'))
   THEN RAISE EXCEPTION 'HF187_SEQUENCE_DENIED'; END IF;
  after_row:=jsonb_build_object('lockId',p->>'lockId','phase',p->>'phase','reason',p->>'reason','number',p->>'number',
    'fingerprint',p->>'fingerprint','requestId',rid,'previousId',p->>'previousId','sequence',coalesce((before_row->>'sequence')::int,0)+1,
    'recordedBy',emp,'recordedAt',now_at,'environment','CLEAR_SANDBOX');
 ELSIF kind='DISPATCH_EWAY' AND action='DISPATCH_EWAY_LINK' THEN
  IF EXISTS(SELECT FROM hft_phase1.operation o WHERE o.result->>'kind'='EWAY_TRIAL' AND o.result->'after'->>'lockId'=p->>'lockId') THEN RAISE EXCEPTION 'HF187_BINDING_DENIED'; END IF;$old$,$new$ ELSIF kind='DISPATCH_EWAY' AND action='DISPATCH_EWAY_LINK' THEN$new$);
 definition:=replace(definition,$old$SELECT d.code,d.record||CASE WHEN owner_access AND d.record ? 'invoice' THEN jsonb_build_object('trialOwner',true)||coalesce((
    SELECT jsonb_build_object('trial',o.result->'after') FROM hft_phase1.operation o
    WHERE (o.host_entity,o.host_site,o.host_warehouse)=(he,hs,hw) AND o.result->>'kind'='EWAY_TRIAL'
     AND o.result->>'code'=d.code AND o.result->'after'->>'lockId'=d.record->'invoice'->>'lockId'
    ORDER BY (o.result->'after'->>'sequence')::int DESC LIMIT 1),'{}'::jsonb) ELSE '{}'::jsonb END||CASE WHEN ew.history$old$,$new$SELECT d.code,d.record||CASE WHEN ew.history$new$);
 EXECUTE definition;
 IF NOT EXISTS(SELECT FROM pg_proc WHERE oid=fn AND pg_get_userbyid(proowner)=current_user
 AND prosecdef=true AND encode(sha256(convert_to(prosrc,'UTF8')),'hex')='b2351333f7d3dc20bc3672f91ed23e245bdda8b3199c4c339659e4271cc08aee')
 THEN RAISE EXCEPTION 'HF187_READBACK_DENIED'; END IF;
END $patch$;
RESET ROLE;
DO $cleanup$ BEGIN
 IF session_user='hft_r1_retained_masters_np077_owner' THEN
  REVOKE hft_r1_phase1_owner FROM hft_r1_retained_masters_np077_owner GRANTED BY CURRENT_USER;
  IF pg_has_role(session_user,'hft_r1_phase1_owner','SET') THEN RAISE EXCEPTION 'HF187_ROLE_RESTORE'; END IF;
 END IF;
END $cleanup$;
COMMIT;
