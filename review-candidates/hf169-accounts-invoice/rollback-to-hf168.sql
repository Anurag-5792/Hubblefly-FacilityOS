-- HF169 Store the original Accounts invoice on the immutable save operation in Singapore test only.
BEGIN;
SET LOCAL lock_timeout='5s';
SET LOCAL statement_timeout='20s';
DO $target$
BEGIN
 IF current_database()<>'hft_r1_retained_masters_np077' OR (SELECT oid::text FROM pg_database WHERE datname=current_database())<>'16397' OR current_setting('server_version_num')<>'180007' OR pg_is_in_recovery() OR session_user<>'hft_r1_retained_masters_np077_owner' THEN RAISE EXCEPTION 'HF169_TARGET_DENIED'; END IF;
END $target$;
SELECT pg_advisory_xact_lock(1212568624,77);
DO $permissions$ BEGIN
 IF session_user='hft_r1_retained_masters_np077_owner' THEN
  IF EXISTS(SELECT FROM pg_auth_members WHERE member=session_user::regrole AND grantor=session_user::regrole AND roleid IN('hft_r1_phase1_owner'::regrole)) THEN RAISE EXCEPTION 'HF169_ROLE_BASELINE'; END IF;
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
  AND prosecdef=true AND encode(sha256(convert_to(prosrc,'UTF8')),'hex')='c3d2c63026a0ced28f656e61970c5791c30c84bd3631ce44783efb02d44a105b')
  THEN RAISE EXCEPTION 'HF169_BASELINE_DENIED'; END IF;
 IF EXISTS(SELECT FROM hft_phase1.operation WHERE invoice_attachment IS NOT NULL OR (result->>'kind'='DISPATCH_DOCUMENT' AND (result->'after' ? 'source' OR result->'after'->'document' ? 'freight'))) THEN RAISE EXCEPTION 'HF169_HAS_ACTIVITY'; END IF;
 ALTER TABLE hft_phase1.operation DROP COLUMN invoice_attachment;
 definition:=pg_get_functiondef(fn);
 definition:=replace(definition,$old$payload_sha256,result,invoice_attachment) VALUES(rid,sub,he,hs,hw,digest,result,capture_file);$old$,$new$payload_sha256,result) VALUES(rid,sub,he,hs,hw,digest,result);$new$);
 definition:=replace(definition,$old$  IF draft_doc->>'documentType'='TAX_INVOICE' THEN after_row:=after_row||jsonb_build_object('invoiceFormat','HF168'); END IF;
  IF capture_meta IS NOT NULL THEN
   IF (capture_meta->>'number'<>'' AND upper(capture_meta->>'number')<>upper(draft_doc->>'documentNumber'))
    OR (capture_meta->>'date'<>'' AND capture_meta->>'date'<>draft_doc->>'documentDate')
    OR (capture_meta->>'seller'<>'' AND capture_meta->>'seller'<>draft_doc->>'consignorGstin')
    OR (capture_meta->>'buyer'<>'' AND capture_meta->>'buyer'<>draft_doc->>'consigneeGstin')
    OR (capture_meta->>'count'<>'' AND capture_meta->>'count'<>jsonb_array_length(draft_lines)::text)
    THEN RAISE EXCEPTION 'HF169_SOURCE_MISMATCH'; END IF;
   IF capture_meta->>'total'<>'' THEN
    SELECT sum(base+round(base*rate/100,2)*halves+round(base*cess/100,2)) INTO capture_total
     FROM (SELECT (l->>'taxableValue')::numeric base,split_part(l->>'taxDetails',':',2)::numeric rate,
           CASE WHEN l->>'taxDetails' LIKE 'IGST:%' THEN 1 ELSE 2 END halves,split_part(l->>'taxDetails',':',3)::numeric cess
           FROM jsonb_array_elements(draft_lines) l) tax;
    IF abs(capture_total+coalesce((draft_doc->>'freight')::numeric,0)-(capture_meta->>'total')::numeric)>0.50 THEN RAISE EXCEPTION 'HF169_TOTAL_MISMATCH'; END IF;
   END IF;
   after_row:=after_row||jsonb_build_object('source',capture_meta);
  END IF;$old$,$new$  IF draft_doc->>'documentType'='TAX_INVOICE' THEN after_row:=after_row||jsonb_build_object('invoiceFormat','HF168'); END IF;$new$);
 definition:=replace(definition,$old$  IF p ? 'source' THEN
   IF expected<>0 OR draft_doc ? 'transition' OR draft_doc->>'documentType' IS DISTINCT FROM 'TAX_INVOICE'
    OR jsonb_typeof(p->'source') IS DISTINCT FROM 'string' OR length(p->>'source')>4196000 THEN RAISE EXCEPTION 'HF169_SOURCE_INVALID'; END IF;
   BEGIN
    capture_meta:=(p->>'source')::jsonb;
    capture_file:=decode(capture_meta->>'body','base64');
   EXCEPTION WHEN data_exception THEN RAISE EXCEPTION 'HF169_SOURCE_INVALID'; END;
   IF capture_meta IS NULL OR jsonb_typeof(capture_meta)<>'object' OR capture_file IS NULL OR octet_length(capture_file) NOT BETWEEN 8 AND 3145728
     THEN RAISE EXCEPTION 'HF169_SOURCE_INVALID'; END IF;
   IF (SELECT count(*) FROM jsonb_object_keys(capture_meta))<>10 THEN RAISE EXCEPTION 'HF169_SOURCE_INVALID'; END IF;
   FOREACH f IN ARRAY ARRAY['kind','sha256','irn','number','date','seller','buyer','total','count','body'] LOOP
    IF jsonb_typeof(capture_meta->f) IS DISTINCT FROM 'string' OR (f<>'body' AND length(capture_meta->>f)>64) THEN RAISE EXCEPTION 'HF169_SOURCE_INVALID'; END IF;
   END LOOP;
   IF capture_meta->>'sha256'<>encode(sha256(capture_file),'hex') OR capture_meta->>'kind' NOT IN('PDF','PNG','JPG','JSON','QR')
    OR (capture_meta->>'kind'='PDF' AND substring(capture_file FROM 1 FOR 5)<>decode('255044462d','hex'))
    OR (capture_meta->>'kind'='PNG' AND substring(capture_file FROM 1 FOR 8)<>decode('89504e470d0a1a0a','hex'))
    OR (capture_meta->>'kind'='JPG' AND substring(capture_file FROM 1 FOR 3)<>decode('ffd8ff','hex'))
    OR (capture_meta->>'kind'='QR' AND octet_length(capture_file)>32768)
    OR capture_meta->>'irn'!~'^([a-f0-9]{64})?$' OR capture_meta->>'total'!~'^([0-9]{1,16}([.][0-9]{1,2})?)?$'
    OR capture_meta->>'count'!~'^([1-9]|1[0-2])?$'
    THEN RAISE EXCEPTION 'HF169_SOURCE_INVALID'; END IF;
   IF EXISTS(SELECT FROM hft_phase1.operation o WHERE o.host_entity=he AND o.result->>'kind'='DISPATCH_DOCUMENT'
       AND (o.result->'after'->'source'->>'sha256'=capture_meta->>'sha256'
       OR (capture_meta->>'irn'<>'' AND o.result->'after'->'source'->>'irn'=capture_meta->>'irn')))
    THEN RAISE EXCEPTION 'HF169_SOURCE_DUPLICATE'; END IF;
   capture_meta:=(capture_meta-'body')||jsonb_build_object('requestId',rid,'bytes',octet_length(capture_file));
  ELSE capture_meta:=before_row->'source';
  END IF;
  IF draft_doc ? 'transition' THEN$old$,$new$  IF draft_doc ? 'transition' THEN$new$);
 definition:=replace(definition,$old$jsonb_object_keys(draft_doc))<>23+(CASE WHEN draft_doc ? 'freight' THEN 1 ELSE 0 END)
   OR (draft_doc ? 'freight' AND (draft_doc->>'documentType'<>'TAX_INVOICE' OR jsonb_typeof(draft_doc->'freight')<>'string' OR draft_doc->>'freight'!~'^(0|[1-9][0-9]{0,11})([.][0-9]{1,2})?$'))$old$,$new$jsonb_object_keys(draft_doc))<>23$new$);
 definition:=replace(definition,$old$jsonb_object_keys(p))<>(CASE WHEN p ? 'source' THEN 10 ELSE 9 END) OR jsonb_typeof(p->'payload') IS DISTINCT FROM 'string' OR length(p->>'payload')>6500$old$,$new$jsonb_object_keys(p))<>9 OR jsonb_typeof(p->'payload') IS DISTINCT FROM 'string' OR length(p->>'payload')>6500$new$);
 definition:=replace(definition,$old$||' '||coalesce(d.record->'source'->>'irn','')||' '||coalesce(d.record->'document'->>'consigneeName','')$old$,$new$||' '||coalesce(d.record->'document'->>'consigneeName','')$new$);
 definition:=replace(definition,$old$ -- Return the original only from its bound request in this authorised warehouse.
 IF action='DISPATCH_SOURCE' THEN
  IF (SELECT count(*) FROM jsonb_object_keys(p))<>6 OR p->>'requestId' IS NULL OR p->>'code' IS NULL THEN RAISE EXCEPTION 'HF132_INPUT_DENIED'; END IF;
  SELECT jsonb_build_object('state','INVOICE_SOURCE_VERIFIED','code',o.result->>'code','source',o.result->'after'->'source',
   'body',translate(encode(o.invoice_attachment,'base64'),E'\n\r',''))
   INTO result FROM hft_phase1.operation o WHERE (o.host_entity,o.host_site,o.host_warehouse,o.request_id)=(he,hs,hw,(p->>'requestId')::uuid)
    AND o.result->>'kind'='DISPATCH_DOCUMENT' AND o.result->>'code'=p->>'code'
    AND o.result->'after'->'source'->>'requestId'=o.request_id::text
    AND encode(sha256(o.invoice_attachment),'hex')=o.result->'after'->'source'->>'sha256';
  IF NOT FOUND THEN RAISE EXCEPTION 'HF169_SOURCE_MISSING'; END IF;
  RETURN result;
 END IF;
 IF action='DISPATCH_DRAFT_LIST' THEN$old$,$new$ IF action='DISPATCH_DRAFT_LIST' THEN$new$);
 definition:=replace(definition,$old$ capture_file bytea; capture_meta jsonb; capture_total numeric; draft_doc jsonb;$old$,$new$ draft_doc jsonb;$new$);
 definition:=replace(definition,$old$ IF NOT owner_access AND NOT (dispatch_access AND action IN('DISPATCH_DRAFT_LIST','DISPATCH_SOURCE','DISPATCH_DRAFT_SAVE','RECONCILE','SOURCE_RECONCILIATION','INVENTORY_REGISTER')) AND NOT (sfg_access AND action='SFG_DIRECTORY') AND NOT ((shared_access OR dispatch_access) AND action='LIST' AND kind IN('ITEM','SUPPLIER','LOCATION')) AND NOT (dispatch_access AND ((kind IN('ITEM','SUPPLIER') AND action IN('CREATE','EDIT')) OR (kind='ITEM' AND action IN('CREATE_VERSION','ACTIVATE_VERSION')) OR action IN('RECONCILE','SOURCE_RECONCILIATION'))) AND NOT (planning_access AND action IN('PLAN_DIRECTORY','PLAN_DETAIL','PLAN_SOURCE')) AND NOT ((dispatch_access OR planning_access) AND action='OPERATIONAL_MIS') THEN RAISE EXCEPTION 'HF132_ACCESS_DENIED' USING ERRCODE='42501'; END IF;$old$,$new$ IF NOT owner_access AND NOT (dispatch_access AND action IN('DISPATCH_DRAFT_LIST','DISPATCH_DRAFT_SAVE','RECONCILE','SOURCE_RECONCILIATION','INVENTORY_REGISTER')) AND NOT (sfg_access AND action='SFG_DIRECTORY') AND NOT ((shared_access OR dispatch_access) AND action='LIST' AND kind IN('ITEM','SUPPLIER','LOCATION')) AND NOT (dispatch_access AND ((kind IN('ITEM','SUPPLIER') AND action IN('CREATE','EDIT')) OR (kind='ITEM' AND action IN('CREATE_VERSION','ACTIVATE_VERSION')) OR action IN('RECONCILE','SOURCE_RECONCILIATION'))) AND NOT (planning_access AND action IN('PLAN_DIRECTORY','PLAN_DETAIL','PLAN_SOURCE')) AND NOT ((dispatch_access OR planning_access) AND action='OPERATIONAL_MIS') THEN RAISE EXCEPTION 'HF132_ACCESS_DENIED' USING ERRCODE='42501'; END IF;$new$);
 definition:=replace(definition,$old$ IF action IN('CONTEXT','LIST','RECONCILE','PLAN_DIRECTORY','PLAN_DETAIL','PLAN_SOURCE','SOURCE_RECONCILIATION','INVENTORY_REGISTER','SFG_DIRECTORY','DISPATCH_DRAFT_LIST','DISPATCH_SOURCE','OPERATIONAL_MIS') THEN$old$,$new$ IF action IN('CONTEXT','LIST','RECONCILE','PLAN_DIRECTORY','PLAN_DETAIL','PLAN_SOURCE','SOURCE_RECONCILIATION','INVENTORY_REGISTER','SFG_DIRECTORY','DISPATCH_DRAFT_LIST','OPERATIONAL_MIS') THEN$new$);
 definition:=replace(definition,$old$ OR NOT EXISTS(SELECT 1 FROM pg_locks WHERE locktype='advisory' AND pid=pg_backend_pid() AND database=(SELECT oid FROM pg_database WHERE datname=current_database()) AND classid=1212568624::oid AND objid=77::oid AND objsubid=2 AND granted AND mode=CASE WHEN action IN('CONTEXT','LIST','RECONCILE','PLAN_DIRECTORY','PLAN_DETAIL','PLAN_SOURCE','SOURCE_RECONCILIATION','INVENTORY_REGISTER','SFG_DIRECTORY','DISPATCH_DRAFT_LIST','DISPATCH_SOURCE','OPERATIONAL_MIS') THEN 'ShareLock' ELSE 'ExclusiveLock' END)$old$,$new$ OR NOT EXISTS(SELECT 1 FROM pg_locks WHERE locktype='advisory' AND pid=pg_backend_pid() AND database=(SELECT oid FROM pg_database WHERE datname=current_database()) AND classid=1212568624::oid AND objid=77::oid AND objsubid=2 AND granted AND mode=CASE WHEN action IN('CONTEXT','LIST','RECONCILE','PLAN_DIRECTORY','PLAN_DETAIL','PLAN_SOURCE','SOURCE_RECONCILIATION','INVENTORY_REGISTER','SFG_DIRECTORY','DISPATCH_DRAFT_LIST','OPERATIONAL_MIS') THEN 'ShareLock' ELSE 'ExclusiveLock' END)$new$);
 EXECUTE definition;
 IF NOT EXISTS(SELECT FROM pg_proc WHERE oid=fn AND pg_get_userbyid(proowner)=current_user
  AND prosecdef=true AND encode(sha256(convert_to(prosrc,'UTF8')),'hex')='a3a6f3a2103ef5a9c732632ad4af5064c9a0858cf5f9e24803ed500220872420')
  THEN RAISE EXCEPTION 'HF169_READBACK_DENIED'; END IF;
END $patch$;
RESET ROLE;
DO $cleanup$ BEGIN
 IF session_user='hft_r1_retained_masters_np077_owner' THEN
  REVOKE hft_r1_phase1_owner FROM hft_r1_retained_masters_np077_owner GRANTED BY CURRENT_USER;
  IF pg_has_role(session_user,'hft_r1_phase1_owner','SET') THEN RAISE EXCEPTION 'HF169_ROLE_RESTORE'; END IF;
 END IF;
END $cleanup$;
COMMIT;
