-- HF167 Singapore test only. Apply exact replacements to pinned native functions. No ledger writes.
BEGIN;
SET LOCAL lock_timeout='5s';
SET LOCAL statement_timeout='20s';
DO $target$
BEGIN
 IF current_database()<>'hft_r1_retained_masters_np077' OR (SELECT oid::text FROM pg_database WHERE datname=current_database())<>'16397' OR current_setting('server_version_num')<>'180007' OR pg_is_in_recovery() OR session_user<>'hft_r1_retained_masters_np077_owner' THEN RAISE EXCEPTION 'HF167_TARGET_DENIED'; END IF;
END $target$;
SELECT pg_advisory_xact_lock(1212568624,77);
DO $permissions$ BEGIN
 IF session_user='hft_r1_retained_masters_np077_owner' THEN
  IF EXISTS(SELECT FROM pg_auth_members WHERE member=session_user::regrole AND grantor=session_user::regrole AND roleid IN('hft_r1_phase1_owner'::regrole,'hft_r1_phase1_inventory_owner'::regrole)) THEN RAISE EXCEPTION 'HF167_ROLE_BASELINE'; END IF;
  GRANT hft_r1_phase1_owner,hft_r1_phase1_inventory_owner TO hft_r1_retained_masters_np077_owner WITH SET TRUE, INHERIT FALSE, ADMIN FALSE;
 END IF;
END $permissions$;

SET LOCAL ROLE hft_r1_phase1_owner;
DO $unused$ BEGIN
 IF EXISTS(SELECT FROM hft_phase1.operation o WHERE o.result->'after'->'document'->>'documentType'='ISSUE_CHALLAN')
 THEN RAISE EXCEPTION 'HF167_HAS_ACTIVITY'; END IF;
END $unused$;
RESET ROLE;
SET LOCAL ROLE hft_r1_phase1_owner;
DO $patch$
DECLARE
 fn regprocedure:='hft_phase1.dispatch_v1(jsonb,jsonb)'::regprocedure;
 definition text;
BEGIN
 IF NOT EXISTS(SELECT FROM pg_proc WHERE oid=fn AND pg_get_userbyid(proowner)=current_user
  AND prosecdef=true AND encode(sha256(convert_to(prosrc,'UTF8')),'hex')='12b528227f44214b80e2de4d22918fdddba8592e87586f483712145737d4a34a')
  THEN RAISE EXCEPTION 'HF167_BASELINE_DENIED'; END IF;
 definition:=pg_get_functiondef(fn);
 definition:=replace(definition,$old$   IF draft_doc->>'documentType'='ISSUE_CHALLAN' THEN
    IF draft_line->>'hsn'!~'^([0-9]{4}|[0-9]{6}|[0-9]{8})$' OR draft_line->>'taxableValue'='' THEN RAISE EXCEPTION 'HF132_INPUT_DENIED'; END IF;
    IF draft_doc->>'movementReason'='Notified supply' THEN
     IF draft_line->>'taxDetails'!~'^(IGST|SGST|UTGST):(0|[1-9][0-9]?|100)(\.[0-9]{1,3})?:(0|[1-9][0-9]?|100)(\.[0-9]{1,3})?$'
      THEN RAISE EXCEPTION 'HF132_INPUT_DENIED'; END IF;
     IF split_part(draft_line->>'taxDetails',':',2)::numeric>(CASE WHEN draft_line->>'taxDetails' LIKE 'IGST:%' THEN 100 ELSE 50 END)
        OR split_part(draft_line->>'taxDetails',':',3)::numeric>100 THEN RAISE EXCEPTION 'HF132_INPUT_DENIED'; END IF;
    ELSIF draft_line->>'taxDetails'<>'NONE' THEN RAISE EXCEPTION 'HF132_INPUT_DENIED';
    END IF;
   END IF;
   draft_lines:=draft_lines||jsonb_build_array($old$,$new$   draft_lines:=draft_lines||jsonb_build_array($new$);
 definition:=replace(definition,$old$  IF upper(btrim(draft_doc->>'documentNumber')) LIKE 'TDC/%' THEN RAISE EXCEPTION 'HF132_INPUT_DENIED'; END IF;
  IF draft_doc->>'documentType'='ISSUE_CHALLAN' AND (
    draft_doc->>'documentNumber'<>'' OR draft_doc->>'documentDate'<>'' OR draft_doc->>'transportMode'='NOT_DECIDED'
    OR btrim(draft_doc->>'placeOfSupply')='' OR draft_doc->>'movementReason' NOT IN ('Job work','Other than supply','Notified supply')
    OR (draft_doc->>'movementReason'='Notified supply' AND btrim(draft_doc->>'movementReference')='')
    OR (draft_doc->>'movementReason'='Other than supply' AND btrim(draft_doc->>'remarks')='')
    OR ((draft_doc->>'ewayBillDate'<>'' OR draft_doc->>'ewayBillValidUntil'<>'') AND draft_doc->>'ewayBillNo'='')
   ) THEN RAISE EXCEPTION 'HF132_INPUT_DENIED'; END IF;
  draft_lines:='[]'::jsonb;$old$,$new$  draft_lines:='[]'::jsonb;$new$);
 definition:=replace(definition,$old$NOT IN('ISSUE_CHALLAN','DELIVERY_CHALLAN','TAX_INVOICE','OTHER')$old$,$new$NOT IN('DELIVERY_CHALLAN','TAX_INVOICE','OTHER')$new$);
 definition:=replace(definition,$old$ORDER BY o.result->>'code',(o.result->'after'->>'revision')::bigint DESC) d
   LEFT JOIN hft_phase1_inventory.dispatch_receipt_v1 v ON (v.host_entity,v.host_site,v.host_warehouse,v.code)=(he,hs,hw,d.code)
   WHERE position(lower(p->>'query') IN lower(d.code||' '||coalesce(v.lines->0->'challan'->>'number',d.record->'document'->>'documentNumber','')$old$,$new$ORDER BY o.result->>'code',(o.result->'after'->>'revision')::bigint DESC) d
   WHERE position(lower(p->>'query') IN lower(d.code||' '||coalesce(d.record->'document'->>'documentNumber','')$new$);
 definition:=replace(definition,$old$   SELECT d.code,d.record||CASE WHEN v.request_id IS NULL THEN '{}'::jsonb ELSE
    jsonb_build_object('state','DISPATCHED','stockChanged',true,'releaseId',v.request_id,'releasedAt',v.recorded_at,'picks',v.lines,
     'challan',v.lines->0->'challan') END AS record FROM ($old$,$new$   SELECT d.code,d.record||coalesce((SELECT jsonb_build_object('state','DISPATCHED','stockChanged',true,'releaseId',v.request_id,'releasedAt',v.recorded_at,'picks',v.lines)
    FROM hft_phase1_inventory.dispatch_receipt_v1 v WHERE (v.host_entity,v.host_site,v.host_warehouse,v.code)=(he,hs,hw,d.code)),'{}'::jsonb) AS record FROM ($new$);
 EXECUTE definition;
 IF NOT EXISTS(SELECT FROM pg_proc WHERE oid=fn AND pg_get_userbyid(proowner)=current_user
  AND prosecdef=true AND encode(sha256(convert_to(prosrc,'UTF8')),'hex')='2ebf928c096c298894f7daa4690cd3777fb734b10254427c7beb9cd4445ae1fe')
  THEN RAISE EXCEPTION 'HF167_READBACK_DENIED'; END IF;
END $patch$;
RESET ROLE;
SET LOCAL ROLE hft_r1_phase1_inventory_owner;
DO $patch$
DECLARE
 fn regprocedure:='hft_phase1_inventory.fulfil_v1(jsonb,jsonb)'::regprocedure;
 definition text;
BEGIN
 IF NOT EXISTS(SELECT FROM pg_proc WHERE oid=fn AND pg_get_userbyid(proowner)=current_user
  AND prosecdef=false AND encode(sha256(convert_to(prosrc,'UTF8')),'hex')='f05a499a4bc89649b70c6032ead7a61a5748fc7e9c4317dc699a672cdd817787')
  THEN RAISE EXCEPTION 'HF167_BASELINE_DENIED'; END IF;
 definition:=pg_get_functiondef(fn);
 definition:=replace(definition,$old$ IF issued IS NOT NULL THEN final_result:=final_result||jsonb_build_object('challan',issued); END IF;
 INSERT INTO hft_phase1_inventory.operation($old$,$new$ INSERT INTO hft_phase1_inventory.operation($new$);
 definition:=replace(definition,$old$  -- The first immutable posted line also carries the identity through the scoped receipt view.
  IF j=1 AND issued IS NOT NULL THEN part:=part||jsonb_build_object('challan',issued); END IF;
  resolved:=resolved||jsonb_build_array(part||$old$,$new$  resolved:=resolved||jsonb_build_array(part||$new$);
 definition:=replace(definition,$old$  IF draft->>'transportMode'='NOT_DECIDED' OR nullif(draft->>'ewayBillValidUntil','')::date<today
     OR nullif(draft->>'ewayBillDate','')::date>today THEN RAISE EXCEPTION 'HF165_DOCUMENT'; END IF;
  IF draft->>'documentType'='ISSUE_CHALLAN' THEN
   -- Only this new draft type requests a number. A preview never advertises or reserves a serial.
   IF ref<>'' OR draft->>'documentDate'<>'' THEN RAISE EXCEPTION 'HF165_DOCUMENT'; END IF;
   IF preview THEN ref:='Number on posting';
   ELSE
    -- The dispatch gateway holds the exclusive session lock before the transaction snapshot.
    -- The existing per-entity unique reference and shipped-once indexes guard every commit.
    fy:=(today-interval '3 months')::date;
    series:='TDC/'||to_char(fy,'YY')||to_char(fy+interval '1 year','YY')||'/';
    SELECT coalesce(max(right(o.result->>'reference',6)::int),0)+1 INTO next_no
     FROM hft_phase1_inventory.operation o WHERE o.host_entity=he AND o.action='SHIP'
     AND (o.result->>'reference') ~ ('^'||series||'[0-9]{6}$');
    IF next_no>999999 THEN RAISE EXCEPTION 'HF167_SERIES_FULL'; END IF;
    ref:=series||lpad(next_no::text,6,'0');
    issued:=jsonb_build_object('number',ref,'date',today,'revision',rev,'releaseId',parent_id,'issuer',a->>'employeeId',
      'employer',a->>'legalEntityId','entity',he,'site',hs,'warehouse',hw,'code',doc_code);
   END IF;
  ELSIF coalesce(ref,'')='' OR ref LIKE 'TDC/%' OR coalesce(draft->>'documentDate','')='' OR (draft->>'documentDate')::date>today
    THEN RAISE EXCEPTION 'HF165_DOCUMENT'; END IF;
$old$,$new$  IF coalesce(ref,'')='' OR coalesce(draft->>'documentDate','')='' OR (draft->>'documentDate')::date>today OR draft->>'transportMode'='NOT_DECIDED'
    OR nullif(draft->>'ewayBillValidUntil','')::date<today OR nullif(draft->>'ewayBillDate','')::date>today THEN RAISE EXCEPTION 'HF165_DOCUMENT'; END IF;
$new$);
 definition:=replace(definition,$old$ issued jsonb; fy date; series text; next_no int;
 parent_id uuid; ref text;$old$,$new$ parent_id uuid; ref text;$new$);
 EXECUTE definition;
 IF NOT EXISTS(SELECT FROM pg_proc WHERE oid=fn AND pg_get_userbyid(proowner)=current_user
  AND prosecdef=false AND encode(sha256(convert_to(prosrc,'UTF8')),'hex')='3bb4f5375b41a3869bfe31e0f42bb6d5d6073e6956b90e42ff7039bbb927e108')
  THEN RAISE EXCEPTION 'HF167_READBACK_DENIED'; END IF;
END $patch$;
RESET ROLE;
DO $cleanup$ BEGIN
 IF session_user='hft_r1_retained_masters_np077_owner' THEN
  REVOKE hft_r1_phase1_owner,hft_r1_phase1_inventory_owner FROM hft_r1_retained_masters_np077_owner GRANTED BY CURRENT_USER;
  IF pg_has_role(session_user,'hft_r1_phase1_owner','SET') OR pg_has_role(session_user,'hft_r1_phase1_inventory_owner','SET') THEN RAISE EXCEPTION 'HF167_ROLE_RESTORE'; END IF;
 END IF;
END $cleanup$;
COMMIT;
