-- HF168 Singapore test only. Apply exact replacements to pinned native functions. No ledger writes.
BEGIN;
SET LOCAL lock_timeout='5s';
SET LOCAL statement_timeout='20s';
DO $target$
BEGIN
 IF current_database()<>'hft_r1_retained_masters_np077' OR (SELECT oid::text FROM pg_database WHERE datname=current_database())<>'16397' OR current_setting('server_version_num')<>'180007' OR pg_is_in_recovery() OR session_user<>'hft_r1_retained_masters_np077_owner' THEN RAISE EXCEPTION 'HF168_TARGET_DENIED'; END IF;
END $target$;
SELECT pg_advisory_xact_lock(1212568624,77);
DO $permissions$ BEGIN
 IF session_user='hft_r1_retained_masters_np077_owner' THEN
  IF EXISTS(SELECT FROM pg_auth_members WHERE member=session_user::regrole AND grantor=session_user::regrole AND roleid IN('hft_r1_phase1_owner'::regrole,'hft_r1_phase1_inventory_owner'::regrole)) THEN RAISE EXCEPTION 'HF168_ROLE_BASELINE'; END IF;
  GRANT hft_r1_phase1_owner,hft_r1_phase1_inventory_owner TO hft_r1_retained_masters_np077_owner WITH SET TRUE, INHERIT FALSE, ADMIN FALSE;
 END IF;
END $permissions$;

SET LOCAL ROLE hft_r1_phase1_owner;
DO $unused$ BEGIN
 IF EXISTS(SELECT FROM hft_phase1.operation o WHERE o.result->'after'->>'invoiceFormat'='HF168')
 THEN RAISE EXCEPTION 'HF168_HAS_ACTIVITY'; END IF;
END $unused$;
RESET ROLE;
SET LOCAL ROLE hft_r1_phase1_owner;
DO $patch$
DECLARE
 fn regprocedure:='hft_phase1.dispatch_v1(jsonb,jsonb)'::regprocedure;
 definition text;
BEGIN
 IF NOT EXISTS(SELECT FROM pg_proc WHERE oid=fn AND pg_get_userbyid(proowner)=current_user
  AND prosecdef=true AND encode(sha256(convert_to(prosrc,'UTF8')),'hex')='a3a6f3a2103ef5a9c732632ad4af5064c9a0858cf5f9e24803ed500220872420')
  THEN RAISE EXCEPTION 'HF168_BASELINE_DENIED'; END IF;
 definition:=pg_get_functiondef(fn);
 definition:=replace(definition,$old$coalesce(v.lines->0->'challan'->>'number','')||' '||coalesce(d.record->'document'->>'documentNumber','')$old$,$new$coalesce(v.lines->0->'challan'->>'number',d.record->'document'->>'documentNumber','')$new$);
 definition:=replace(definition,$old$   IF draft_doc->>'documentType'='TAX_INVOICE' THEN
    IF draft_line->>'hsn'!~'^([0-9]{4}|[0-9]{6}|[0-9]{8})$' OR draft_line->>'taxableValue'=''
       OR draft_line->>'serial'<>'' OR draft_line->>'batch'<>''
       OR draft_tracking IN('SERIAL','BATCH_SERIAL') AND (draft_line->>'quantity')::numeric%1<>0
     THEN RAISE EXCEPTION 'HF132_INPUT_DENIED'; END IF;
     IF draft_line->>'taxDetails'!~'^(IGST|SGST|UTGST):(0|[1-9][0-9]?|100)(\.[0-9]{1,3})?:(0|[1-9][0-9]?|100)(\.[0-9]{1,3})?$'
      THEN RAISE EXCEPTION 'HF132_INPUT_DENIED'; END IF;
     IF split_part(draft_line->>'taxDetails',':',2)::numeric>(CASE WHEN draft_line->>'taxDetails' LIKE 'IGST:%' THEN 100 ELSE 50 END)
        OR split_part(draft_line->>'taxDetails',':',3)::numeric>100 THEN RAISE EXCEPTION 'HF132_INPUT_DENIED'; END IF;
   END IF;
$old$,$new$   IF draft_doc->>'documentType'='ISSUE_CHALLAN' THEN
    IF draft_line->>'hsn'!~'^([0-9]{4}|[0-9]{6}|[0-9]{8})$' OR draft_line->>'taxableValue'='' THEN RAISE EXCEPTION 'HF132_INPUT_DENIED'; END IF;
    IF draft_doc->>'movementReason'='Notified supply' THEN
     IF draft_line->>'taxDetails'!~'^(IGST|SGST|UTGST):(0|[1-9][0-9]?|100)(\.[0-9]{1,3})?:(0|[1-9][0-9]?|100)(\.[0-9]{1,3})?$'
      THEN RAISE EXCEPTION 'HF132_INPUT_DENIED'; END IF;
     IF split_part(draft_line->>'taxDetails',':',2)::numeric>(CASE WHEN draft_line->>'taxDetails' LIKE 'IGST:%' THEN 100 ELSE 50 END)
        OR split_part(draft_line->>'taxDetails',':',3)::numeric>100 THEN RAISE EXCEPTION 'HF132_INPUT_DENIED'; END IF;
    ELSIF draft_line->>'taxDetails'<>'NONE' THEN RAISE EXCEPTION 'HF132_INPUT_DENIED';
    END IF;
   END IF;
$new$);
 definition:=replace(definition,$old$  IF upper(btrim(draft_doc->>'documentNumber')) LIKE 'TDC/%' THEN RAISE EXCEPTION 'HF132_INPUT_DENIED'; END IF;
  IF draft_doc->>'documentType'='TAX_INVOICE' AND (
    draft_doc->>'documentNumber'!~'^[A-Za-z0-9][A-Za-z0-9/-]{0,15}$' OR draft_doc->>'documentDate'=''
    OR btrim(draft_doc->>'placeOfSupply')='' OR draft_doc->>'transportMode'='NOT_DECIDED'
    OR ((draft_doc->>'ewayBillDate'<>'' OR draft_doc->>'ewayBillValidUntil'<>'') AND draft_doc->>'ewayBillNo'='')
   ) THEN RAISE EXCEPTION 'HF132_INPUT_DENIED'; END IF;
$old$,$new$  IF upper(btrim(draft_doc->>'documentNumber')) LIKE 'TDC/%' THEN RAISE EXCEPTION 'HF132_INPUT_DENIED'; END IF;
  IF draft_doc->>'documentType'='ISSUE_CHALLAN' AND (
    draft_doc->>'documentNumber'<>'' OR draft_doc->>'documentDate'<>'' OR draft_doc->>'transportMode'='NOT_DECIDED'
    OR btrim(draft_doc->>'placeOfSupply')='' OR draft_doc->>'movementReason' NOT IN ('Job work','Other than supply','Notified supply')
    OR (draft_doc->>'movementReason'='Notified supply' AND btrim(draft_doc->>'movementReference')='')
    OR (draft_doc->>'movementReason'='Other than supply' AND btrim(draft_doc->>'remarks')='')
    OR ((draft_doc->>'ewayBillDate'<>'' OR draft_doc->>'ewayBillValidUntil'<>'') AND draft_doc->>'ewayBillNo'='')
   ) THEN RAISE EXCEPTION 'HF132_INPUT_DENIED'; END IF;
$new$);
 definition:=replace(definition,$old$NOT IN('DELIVERY_CHALLAN','TAX_INVOICE','OTHER')$old$,$new$NOT IN('ISSUE_CHALLAN','DELIVERY_CHALLAN','TAX_INVOICE','OTHER')$new$);
 definition:=replace(definition,$old$  SELECT o.result->'after' INTO before_row FROM hft_phase1.operation o WHERE (o.host_entity,o.host_site,o.host_warehouse)=(he,hs,hw) AND o.result->>'kind'='DISPATCH_DOCUMENT' AND o.result->>'action'='DISPATCH_DRAFT_SAVE' AND o.result->>'code'=code ORDER BY (o.result->'after'->>'revision')::bigint DESC LIMIT 1;
  IF coalesce((before_row->>'revision')::bigint,0)<>expected THEN RAISE EXCEPTION 'HF132_REVISION_CONFLICT' USING ERRCODE='23505'; END IF;
  -- A transition has a single field and cannot carry an invoice, lines, party or a different warehouse.
  IF draft_doc ? 'transition' THEN
   IF before_row IS NULL OR before_row->'document'->>'documentType' IS DISTINCT FROM 'TAX_INVOICE'
      OR draft_doc NOT IN ('{"transition":"LOCK_INVOICE"}'::jsonb,'{"transition":"CREATE_CHALLAN"}'::jsonb)
    THEN RAISE EXCEPTION 'HF168_INVOICE_STATE'; END IF;
   IF draft_doc->>'transition'='LOCK_INVOICE' THEN
    IF before_row->>'state'<>'DRAFT' OR before_row->>'invoiceFormat' IS DISTINCT FROM 'HF168'
      THEN RAISE EXCEPTION 'HF168_INVOICE_STATE'; END IF;
    draft_doc:=before_row->'document';
    IF (draft_doc->>'documentDate')::date>(now_at AT TIME ZONE 'Asia/Kolkata')::date THEN RAISE EXCEPTION 'HF168_INVOICE_DATE'; END IF;
    -- The existing exclusive writer lock serialises number checks across all warehouses.
    IF EXISTS(SELECT 1 FROM hft_phase1.operation o WHERE o.host_entity=he
      AND o.result->>'kind'='DISPATCH_DOCUMENT' AND o.result->'after'->>'state'='LOCKED'
      AND upper(o.result->'after'->'invoice'->>'number')=upper(draft_doc->>'documentNumber')
      AND extract(year from ((o.result->'after'->'invoice'->>'date')::date-interval '3 months'))=
          extract(year from ((draft_doc->>'documentDate')::date-interval '3 months')))
      THEN RAISE EXCEPTION 'HF168_INVOICE_DUPLICATE'; END IF;
    IF EXISTS(SELECT 1 FROM jsonb_array_elements(draft_doc->'lines') z
     WHERE NOT EXISTS(SELECT 1 FROM hft.item im JOIN hft.item_version_catalog vc USING(legal_entity_id,item_code)
      WHERE (im.legal_entity_id,im.item_code,vc.version_code,im.uom,im.control_type,im.description)=
       (he,z->>'itemCode',z->>'productVersion',z->>'uom',z->>'tracking',z->>'itemName') AND im.active AND vc.state='ACTIVE'))
     THEN RAISE EXCEPTION 'HF168_INVOICE_ITEM'; END IF;
    after_row:=before_row||jsonb_build_object('revision',expected+1,'updatedAt',now_at,'state','LOCKED',
     'invoice',jsonb_build_object('code',code,'number',draft_doc->>'documentNumber','date',draft_doc->>'documentDate',
       'revision',(expected+1)::text,'lockId',rid,'lockedBy',emp,'employer',e,'lockedAt',now_at,'entity',he,'site',hs,'warehouse',hw));
   ELSE
    IF before_row->>'state' IS DISTINCT FROM 'LOCKED' OR before_row->'invoice'->>'revision' IS DISTINCT FROM expected::text
      THEN RAISE EXCEPTION 'HF168_INVOICE_STATE'; END IF;
    after_row:=before_row||jsonb_build_object('revision',expected+1,'updatedAt',now_at,'state','CHALLAN_READY',
      'challanId',rid,'preparedBy',emp,'preparedEmployer',e);
   END IF;
  ELSE
  IF before_row IS NOT NULL AND (before_row->>'state'<>'DRAFT' OR before_row->'document'->>'documentType' IS DISTINCT FROM draft_doc->>'documentType')
      THEN RAISE EXCEPTION 'HF168_INVOICE_STATE'; END IF;
  IF (SELECT count(*) FROM jsonb_object_keys(draft_doc))<>23$old$,$new$  IF (SELECT count(*) FROM jsonb_object_keys(draft_doc))<>23$new$);
 definition:=replace(definition,$old$  after_row:=jsonb_build_object('revision',expected+1,'state','DRAFT','stockChanged',false,'externalEwayBillStatus',CASE WHEN draft_doc->>'ewayBillNo'='' THEN 'NOT_RECORDED' ELSE 'REFERENCE_ONLY_UNVERIFIED' END,'updatedAt',now_at,'document',jsonb_set(draft_doc,'{lines}',draft_lines));
  IF draft_doc->>'documentType'='TAX_INVOICE' THEN after_row:=after_row||jsonb_build_object('invoiceFormat','HF168'); END IF;
  END IF;
$old$,$new$  SELECT o.result->'after' INTO before_row FROM hft_phase1.operation o WHERE (o.host_entity,o.host_site,o.host_warehouse)=(he,hs,hw) AND o.result->>'kind'='DISPATCH_DOCUMENT' AND o.result->>'action'='DISPATCH_DRAFT_SAVE' AND o.result->>'code'=code ORDER BY (o.result->'after'->>'revision')::bigint DESC LIMIT 1;
  IF coalesce((before_row->>'revision')::bigint,0)<>expected THEN RAISE EXCEPTION 'HF132_REVISION_CONFLICT' USING ERRCODE='23505'; END IF;
  after_row:=jsonb_build_object('revision',expected+1,'state','DRAFT','stockChanged',false,'externalEwayBillStatus',CASE WHEN draft_doc->>'ewayBillNo'='' THEN 'NOT_RECORDED' ELSE 'REFERENCE_ONLY_UNVERIFIED' END,'updatedAt',now_at,'document',jsonb_set(draft_doc,'{lines}',draft_lines));
$new$);
 EXECUTE definition;
 IF NOT EXISTS(SELECT FROM pg_proc WHERE oid=fn AND pg_get_userbyid(proowner)=current_user
  AND prosecdef=true AND encode(sha256(convert_to(prosrc,'UTF8')),'hex')='12b528227f44214b80e2de4d22918fdddba8592e87586f483712145737d4a34a')
  THEN RAISE EXCEPTION 'HF168_READBACK_DENIED'; END IF;
END $patch$;
RESET ROLE;
SET LOCAL ROLE hft_r1_phase1_inventory_owner;
DO $patch$
DECLARE
 fn regprocedure:='hft_phase1_inventory.fulfil_v1(jsonb,jsonb)'::regprocedure;
 definition text;
BEGIN
 IF NOT EXISTS(SELECT FROM pg_proc WHERE oid=fn AND pg_get_userbyid(proowner)=current_user
  AND prosecdef=false AND encode(sha256(convert_to(prosrc,'UTF8')),'hex')='882330539d6fb55113f5e8b2a7e112bbef43c60fed3cd94bb4f45d05a77f442b')
  THEN RAISE EXCEPTION 'HF168_BASELINE_DENIED'; END IF;
 definition:=pg_get_functiondef(fn);
 definition:=replace(definition,$old$'reference',ref,'consignee',draft->>'consigneeName','invoice',receipt->'invoice','challanId',receipt->>'challanId','lines',plan,$old$,$new$'reference',ref,'consignee',draft->>'consigneeName','lines',plan,$new$);
 definition:=replace(definition,$old$  IF NOT building AND item.control_type IS DISTINCT FROM draft->'lines'->(i-1)->>'tracking'
    THEN RAISE EXCEPTION 'HF168_INVOICE_ITEM'; END IF;
  held:=EXISTS(SELECT FROM hft.stock_hold h WHERE$old$,$new$  held:=EXISTS(SELECT FROM hft.stock_hold h WHERE$new$);
 definition:=replace(definition,$old$  IF draft->>'documentType' IS DISTINCT FROM 'TAX_INVOICE' OR receipt->>'state' IS DISTINCT FROM 'CHALLAN_READY'
    OR receipt->>'challanId' IS NULL OR receipt->'invoice'->>'code' IS DISTINCT FROM doc_code
    OR receipt->'invoice'->>'number' IS DISTINCT FROM draft->>'documentNumber'
    OR receipt->'invoice'->>'date' IS DISTINCT FROM draft->>'documentDate'
    OR (draft->>'documentDate')::date>today
    OR NOT EXISTS(SELECT 1 FROM hft_phase1.dispatch_source_v1 inv
     WHERE (inv.host_entity,inv.host_site,inv.host_warehouse,inv.code)=(he,hs,hw,doc_code)
       AND inv.record->>'state'='LOCKED' AND (inv.record->>'revision')::bigint=rev::bigint-1
       AND inv.record->'document'=draft AND inv.record->'invoice'=receipt->'invoice')
    THEN RAISE EXCEPTION 'HF168_LOCK_REQUIRED'; END IF;
  IF draft->>'transportMode'='NOT_DECIDED' OR nullif(draft->>'ewayBillValidUntil','')::date<today
     OR nullif(draft->>'ewayBillDate','')::date>today THEN RAISE EXCEPTION 'HF165_DOCUMENT'; END IF;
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
      'employer',a->>'legalEntityId','entity',he,'site',hs,'warehouse',hw,'code',doc_code,'invoiceNumber',draft->>'documentNumber',
      'invoiceDate',draft->>'documentDate','invoiceRevision',receipt->'invoice'->>'revision',
      'invoiceLockId',receipt->'invoice'->>'lockId','challanId',receipt->>'challanId');
   END IF;
$old$,$new$  IF draft->>'transportMode'='NOT_DECIDED' OR nullif(draft->>'ewayBillValidUntil','')::date<today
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
$new$);
 EXECUTE definition;
 IF NOT EXISTS(SELECT FROM pg_proc WHERE oid=fn AND pg_get_userbyid(proowner)=current_user
  AND prosecdef=false AND encode(sha256(convert_to(prosrc,'UTF8')),'hex')='f05a499a4bc89649b70c6032ead7a61a5748fc7e9c4317dc699a672cdd817787')
  THEN RAISE EXCEPTION 'HF168_READBACK_DENIED'; END IF;
END $patch$;
RESET ROLE;
DO $cleanup$ BEGIN
 IF session_user='hft_r1_retained_masters_np077_owner' THEN
  REVOKE hft_r1_phase1_owner,hft_r1_phase1_inventory_owner FROM hft_r1_retained_masters_np077_owner GRANTED BY CURRENT_USER;
  IF pg_has_role(session_user,'hft_r1_phase1_owner','SET') OR pg_has_role(session_user,'hft_r1_phase1_inventory_owner','SET') THEN RAISE EXCEPTION 'HF168_ROLE_RESTORE'; END IF;
 END IF;
END $cleanup$;
COMMIT;
