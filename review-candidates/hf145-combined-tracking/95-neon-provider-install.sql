-- Exact accepted source 088cac3e69040c25697519464e070135f367baaf; blob ded4485ca7b3f3e6238599f83a55008dfdaab9cf. Provider-only transitions; no business DML.
BEGIN;

SET LOCAL lock_timeout='5s';

DO $target$
BEGIN
 IF current_database()<>'hft_r1_retained_masters_np077'
 OR (SELECT oid::text FROM pg_database WHERE datname=current_database())<>'16397'
 OR current_setting('server_version_num')<>'180007' OR pg_is_in_recovery()
 OR session_user<>'hft_r1_retained_masters_np077_owner'
 THEN RAISE EXCEPTION 'HF145_TARGET_DENIED'; END IF;
END $target$;

SELECT pg_advisory_xact_lock(1212568624,77);

DO $preflight$
BEGIN
 IF NOT EXISTS(SELECT 1 FROM pg_proc WHERE oid=to_regprocedure('hft_phase1_inventory.dispatch_v1(jsonb,jsonb)') AND encode(sha256(convert_to(prosrc,'UTF8')),'hex')='b0c58ee513e13b84d3a6f5849d7a950cec6d462cd2cfe38e07f57a0880daf0c0')
 OR NOT EXISTS(SELECT 1 FROM pg_proc WHERE oid=to_regprocedure('hft_phase1_inventory.assert_serial_state_v1(text,text,text)') AND encode(sha256(convert_to(prosrc,'UTF8')),'hex')='f4e58d464954466010d8d3c49d55023a38a8b9e9a9d38c74956abee324dab55d')
 OR NOT EXISTS(SELECT 1 FROM pg_proc WHERE oid=to_regprocedure('hft_phase1_inventory.freeze_serial_identity_v1()') AND encode(sha256(convert_to(prosrc,'UTF8')),'hex')='ea13002ad0f438436b96f4007e1da474b679d956d8c90a5eac7eca465e646e43')
 OR NOT EXISTS(SELECT 1 FROM pg_proc WHERE oid=to_regprocedure('hft_phase1.dispatch_v1(jsonb,jsonb)') AND encode(sha256(convert_to(prosrc,'UTF8')),'hex')='fb0bfbbd49cbfc1fcc5ab9c68f82f5833c4c7b5a58be3aa6f0a5acee19b38fae')
 OR NOT EXISTS(SELECT 1 FROM pg_proc WHERE oid=to_regprocedure('hft_qr_media.canonical_identity_v1(text,text,text,text,jsonb)') AND encode(sha256(convert_to(prosrc,'UTF8')),'hex')='a224f74cc9066458ec567ecb2a39b490138b32e4e608145faeea879c97dffd17')
 OR EXISTS(SELECT 1 FROM pg_attribute WHERE attrelid='hft.serial_registry'::regclass AND attname='batch_no' AND NOT attisdropped)
 OR NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='hft.item'::regclass AND conname='item_control_type_check' AND contype='c' AND convalidated AND pg_get_constraintdef(oid)='CHECK ((control_type = ANY (ARRAY[''NONE''::text, ''SERIAL''::text, ''BATCH''::text])))')
 OR EXISTS(SELECT 1 FROM hft.stock_account WHERE serial_key<>'' AND batch_key<>'')
 OR EXISTS(SELECT 1 FROM hft.stock_command WHERE serial_no<>'' AND batch_no<>'')
 OR EXISTS(SELECT 1 FROM hft.employee_custody WHERE serial_no<>'' AND batch_no<>'')
 THEN RAISE EXCEPTION 'HF145_PREREQUISITES_DENIED'; END IF;
END $preflight$;

DO $provider_preflight$ BEGIN IF current_user<>session_user OR (SELECT count(*) FROM pg_auth_members m JOIN pg_roles r ON r.oid=m.roleid JOIN pg_roles g ON g.oid=m.grantor JOIN pg_roles u ON u.oid=m.member WHERE r.rolname IN('hft_engineering','hft_r1_phase1_owner','hft_r1_phase1_inventory_owner','hft_r1_qr_media_owner') AND u.rolname=session_user AND g.rolname='cloud_admin' AND g.rolsuper AND m.admin_option AND NOT m.inherit_option AND NOT m.set_option)<>4 OR EXISTS(SELECT 1 FROM pg_roles r WHERE r.rolname IN('hft_engineering','hft_r1_phase1_owner','hft_r1_phase1_inventory_owner','hft_r1_qr_media_owner') AND (r.rolcanlogin OR r.rolinherit OR r.rolsuper OR r.rolcreaterole OR r.rolcreatedb OR r.rolreplication OR r.rolbypassrls OR pg_has_role(session_user,r.oid,'SET') OR pg_has_role(session_user,r.oid,'USAGE'))) THEN RAISE EXCEPTION 'HF145_NEON_PROVIDER_PREFLIGHT_DENIED'; END IF; END $provider_preflight$;

GRANT hft_engineering,hft_r1_phase1_owner,hft_r1_phase1_inventory_owner,hft_r1_qr_media_owner TO hft_r1_retained_masters_np077_owner WITH ADMIN FALSE, INHERIT FALSE, SET TRUE GRANTED BY CURRENT_USER;

SET LOCAL ROLE hft_engineering;

ALTER TABLE hft.item DROP CONSTRAINT item_control_type_check;

ALTER TABLE hft.item ADD CONSTRAINT item_control_type_check CHECK(control_type IN('NONE','SERIAL','BATCH','BATCH_SERIAL'));

-- Existing serialized identities were admitted only without a batch.
ALTER TABLE hft.serial_registry ADD COLUMN batch_no text NOT NULL DEFAULT '' CHECK(batch_no='' OR batch_no~'^[A-Za-z0-9][A-Za-z0-9._:-]{0,127}$');

RESET ROLE;

SET LOCAL ROLE hft_r1_phase1_inventory_owner;

CREATE OR REPLACE FUNCTION hft_phase1_inventory.dispatch_v1(a jsonb,p jsonb) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER VOLATILE SET search_path=pg_catalog,pg_temp AS $dispatch$
DECLARE
 e text:=a->>'legalEntityId'; emp text:=a->>'employeeId'; sub text:=a->>'subject'; person text:=a->>'personId'; site text:=a->>'siteId';
 he text:=p->>'hostEntity'; hs text:=p->>'hostSite'; hw text:=p->>'hostWarehouse'; action text:=p->>'action'; code text:=p->>'code';
 ctx jsonb; roles text[]; scope_rows jsonb; rows jsonb; now_at timestamptz:=clock_timestamp();
 req uuid; payload_digest text; previous hft_phase1_inventory.operation%ROWTYPE; observation hft_phase1_inventory.operation%ROWTYPE;
 count_id uuid; cmd_id uuid; doc_id uuid; outbox_id uuid; source_id uuid; dest_id uuid;
 source hft.stock_account%ROWTYPE; dest hft.stock_account%ROWTYPE; chosen hft.stock_account%ROWTYPE;
 im hft.item%ROWTYPE; selected_version text; lot text; serial text; loc text; dest_loc text; uom text; qty bigint; delta bigint; observed bigint;
 stock_kind text; source_doc text; source_action text:='1'; result jsonb; movements jsonb; audit_event jsonb; audit_text text;
 movement_digest text; read_only boolean; f text; affected integer;
 inv hft.supplier_invoice%ROWTYPE; il hft.supplier_invoice_line%ROWTYPE; gr hft.grn%ROWTYPE; invoice_op hft_phase1_inventory.operation%ROWTYPE;
 invoice_id uuid; invoice_line_id uuid; receipt_id uuid; receipt_line integer; invoice_date_value date; delivered bigint; qc_note text;
 orig hft.stock_command%ROWTYPE; cu hft.employee_custody%ROWTYPE; issue_doc hft.material_issue%ROWTYPE;
 holder text:=''; holder_home text; original_issue text:=''; return_condition text:='GOOD'; target_bucket text:='AVAILABLE'; target_condition text:='GOOD'; target_holder text:='';
 dest_site text:=hs;dest_warehouse text:=hw;dest_roles text[]; cross_transfer boolean:=false;
 serial_record hft.serial_registry%ROWTYPE;serial_disposition text;serial_after_version bigint;
BEGIN
 IF session_user<>'hft_r1_phase1_inventory_np_login' OR current_setting('session_replication_role')<>'origin'
 OR jsonb_typeof(a) IS DISTINCT FROM 'object' OR jsonb_typeof(p) IS DISTINCT FROM 'object'
 OR (SELECT count(*) FROM jsonb_object_keys(a))<>9 OR action IS NULL
 THEN RAISE EXCEPTION 'HF133_TRANSPORT_DENIED' USING ERRCODE='42501'; END IF;
 FOREACH f IN ARRAY ARRAY['legalEntityId','employeeId','subject','personId','siteId','employeeVersion','loginVersion','sessionId','expiresAt'] LOOP
  IF jsonb_typeof(a->f) IS DISTINCT FROM 'string' THEN RAISE EXCEPTION 'HF133_TRANSPORT_DENIED'; END IF;
 END LOOP;
 IF a->>'expiresAt'!~'^[0-9]{1,12}$' OR (a->>'expiresAt')::bigint<=extract(epoch FROM clock_timestamp()) OR (a->>'expiresAt')::bigint>extract(epoch FROM clock_timestamp())+630
 OR a->>'employeeVersion'!~'^[1-9][0-9]{0,15}$' OR a->>'loginVersion'!~'^[1-9][0-9]{0,15}$'
 THEN RAISE EXCEPTION 'HF133_SESSION_DENIED' USING ERRCODE='42501'; END IF;
 read_only:=action IN('CONTEXT','CATALOG','BALANCES','HISTORY','RECONCILE','INVOICES','CUSTODY');
 IF NOT EXISTS(SELECT 1 FROM pg_locks WHERE locktype='advisory' AND pid=pg_backend_pid() AND database=(SELECT oid FROM pg_database WHERE datname=current_database())
 AND classid=1212568624::oid AND objid=77::oid AND objsubid=2 AND granted AND mode=CASE WHEN read_only THEN 'ShareLock' ELSE 'ExclusiveLock' END)
 OR (read_only AND (current_setting('transaction_read_only')<>'on' OR current_setting('transaction_isolation')<>'repeatable read'))
 OR (NOT read_only AND (current_setting('transaction_read_only')<>'off' OR current_setting('transaction_isolation')<>'serializable'))
 THEN RAISE EXCEPTION 'HF133_TRANSACTION_FENCE_DENIED' USING ERRCODE='42501'; END IF;
 ctx:=hft_employee_login.employee_login_context_v1(e,emp,sub,person,(a->>'loginVersion')::bigint,(a->>'employeeVersion')::bigint);
 IF ctx->>'siteId' IS DISTINCT FROM site THEN RAISE EXCEPTION 'HF133_IDENTITY_DENIED' USING ERRCODE='42501'; END IF;
 WITH candidates AS (
 SELECT e AS entity,site AS site_id,x->'scope'->>'warehouseId' AS warehouse,role
 FROM jsonb_array_elements(ctx->'assignments') x CROSS JOIN LATERAL jsonb_array_elements(x->'periods') per CROSS JOIN LATERAL jsonb_array_elements_text(per->'roles') role
 WHERE x->'scope'->>'legalEntityId'=e AND x->'scope'->>'siteId'=site
 AND (per->>'from')::timestamptz<=now_at AND (per->>'to' IS NULL OR (per->>'to')::timestamptz>now_at)
 UNION ALL
 SELECT host_entity,host_site,host_warehouse,ordinary_role FROM hft_phase1.host_assignment WHERE home_entity=e AND employee_id=emp AND active
 ), allowed AS (
 SELECT c.entity,c.site_id,c.warehouse,array_agg(DISTINCT c.role ORDER BY c.role) AS roles FROM candidates c
 JOIN hft_app_roles.scope_lock sl ON (sl.legal_entity_id,sl.site_id,sl.warehouse_id)=(c.entity,c.site_id,c.warehouse)
 JOIN hft.warehouse w ON (w.legal_entity_id,w.site_id,w.warehouse_id)=(c.entity,c.site_id,c.warehouse)
 JOIN hft.legal_entity le ON le.id=c.entity JOIN hft.site st ON (st.legal_entity_id,st.id)=(c.entity,c.site_id)
 WHERE w.active AND le.active AND st.active AND c.role IN('OWNER_ADMIN','STORES_OPERATOR','STORES_IN_CHARGE','STORES_CHECKER','QC_INSPECTOR','PROCUREMENT','INVENTORY_AUDITOR','VIEWER')
 GROUP BY c.entity,c.site_id,c.warehouse
 )
 SELECT COALESCE(jsonb_agg(jsonb_build_object('legalEntityId',entity,'siteId',site_id,'warehouseId',allowed.warehouse,'roles',allowed.roles) ORDER BY allowed.entity,allowed.site_id,allowed.warehouse),'[]'::jsonb)
 INTO scope_rows FROM allowed;
 IF action='CONTEXT' THEN RETURN jsonb_build_object('state','CONTEXT_VERIFIED','scopes',scope_rows); END IF;
 SELECT ARRAY(SELECT jsonb_array_elements_text(sc->'roles')) INTO roles FROM jsonb_array_elements(scope_rows) sc
 WHERE sc->>'legalEntityId'=he AND sc->>'siteId'=hs AND sc->>'warehouseId'=hw;
 IF roles IS NULL OR cardinality(roles)=0 THEN RAISE EXCEPTION 'HF133_SCOPE_DENIED' USING ERRCODE='42501'; END IF;
 IF action IN('OPENING','TRANSFER','WAREHOUSE_TRANSFER','RECONCILE_COUNT') AND NOT roles&&ARRAY['OWNER_ADMIN','STORES_IN_CHARGE']
 OR action='INVOICE_LINE' AND NOT roles&&ARRAY['OWNER_ADMIN','STORES_IN_CHARGE','PROCUREMENT']
 OR action IN('RECEIVE','ISSUE','RETURN') AND NOT roles&&ARRAY['OWNER_ADMIN','STORES_IN_CHARGE','STORES_OPERATOR']
 OR action='COUNT' AND NOT roles&&ARRAY['OWNER_ADMIN','STORES_IN_CHARGE','STORES_OPERATOR','STORES_CHECKER','INVENTORY_AUDITOR']
 THEN RAISE EXCEPTION 'HF133_ACTION_DENIED' USING ERRCODE='42501'; END IF;
 IF action='WAREHOUSE_TRANSFER' THEN
  cross_transfer:=true;dest_site:=p->>'destinationSiteId';dest_warehouse:=p->>'destinationWarehouseId';
  IF dest_site IS NULL OR dest_warehouse IS NULL OR dest_warehouse=hw THEN RAISE EXCEPTION 'HF136_DESTINATION_SCOPE_DENIED' USING ERRCODE='42501'; END IF;
  SELECT ARRAY(SELECT jsonb_array_elements_text(sc->'roles')) INTO dest_roles FROM jsonb_array_elements(scope_rows) sc
  WHERE sc->>'legalEntityId'=he AND sc->>'siteId'=dest_site AND sc->>'warehouseId'=dest_warehouse;
  IF dest_roles IS NULL OR NOT dest_roles&&ARRAY['OWNER_ADMIN','STORES_IN_CHARGE'] THEN RAISE EXCEPTION 'HF136_DESTINATION_SCOPE_DENIED' USING ERRCODE='42501'; END IF;
 END IF;
 IF action='CATALOG' THEN
  SELECT COALESCE(jsonb_agg(to_jsonb(x)),'[]'::jsonb) INTO rows FROM (
   SELECT i.item_code AS code,i.description,i.uom,i.control_type AS tracking,v.version_code AS "productVersion"
   FROM hft.item i JOIN hft.item_version_catalog v USING(legal_entity_id,item_code)
   WHERE i.legal_entity_id=he AND i.active AND v.state='ACTIVE' AND position(lower(COALESCE(p->>'query','')) IN lower(i.item_code||' '||COALESCE(i.description,'')))>0
   ORDER BY i.item_code,v.version_code LIMIT 101) x;
  RETURN jsonb_build_object('state','CATALOG_VERIFIED','items',rows,'locations',(SELECT COALESCE(jsonb_agg(to_jsonb(l) ORDER BY l."locationId"),'[]'::jsonb) FROM (
   SELECT location_id AS "locationId",parent_location_id AS "parentId" FROM hft.location ll WHERE ll.legal_entity_id=he AND ll.warehouse_id=hw AND ll.active
   AND NOT EXISTS(SELECT 1 FROM hft.location child WHERE child.legal_entity_id=he AND child.warehouse_id=hw AND child.parent_location_id=ll.location_id)
   ORDER BY location_id LIMIT 1001) l),'suppliers',(SELECT COALESCE(jsonb_agg(to_jsonb(su) ORDER BY su.code),'[]'::jsonb) FROM (SELECT supplier_id AS code,legal_name AS name FROM hft.supplier WHERE legal_entity_id=he AND active ORDER BY supplier_id LIMIT 1001) su),'recipients',CASE WHEN roles&&ARRAY['OWNER_ADMIN','STORES_IN_CHARGE','STORES_OPERATOR'] THEN (SELECT coalesce(jsonb_agg(to_jsonb(em) ORDER BY em.code),'[]'::jsonb) FROM (SELECT em.employee_id AS code,em.full_name AS name,em.legal_entity_id AS "homeEntity" FROM hft.employee em WHERE em.active AND EXISTS(SELECT 1 FROM hft.legal_entity le WHERE le.id=em.legal_entity_id AND le.active) AND EXISTS(SELECT 1 FROM hft.site si WHERE si.legal_entity_id=em.legal_entity_id AND si.id=em.site_id AND si.active) AND ((em.legal_entity_id=he AND em.site_id=hs) OR (em.legal_entity_id<>he AND EXISTS(SELECT 1 FROM hft_phase1.host_assignment ha WHERE (ha.home_entity,ha.employee_id,ha.host_entity,ha.host_site,ha.host_warehouse)=(em.legal_entity_id,em.employee_id,he,hs,hw) AND ha.active AND ha.ordinary_role IN('STORES_OPERATOR','STORES_IN_CHARGE','PROCUREMENT','QC_INSPECTOR')) AND (SELECT count(*) FROM hft.employee other WHERE other.employee_id=em.employee_id)=1)) ORDER BY em.employee_id,em.legal_entity_id LIMIT 1001) em) ELSE '[]'::jsonb END);
 END IF;
 IF action='INVOICES' THEN
  SELECT COALESCE(jsonb_agg(to_jsonb(x) ORDER BY x."invoiceLineId"),'[]'::jsonb) INTO rows FROM (
   SELECT ln.id::text AS "invoiceLineId",iv.id::text AS "invoiceId",iv.supplier_id AS "supplierId",su.legal_name AS "supplierName",
   iv.invoice_key AS "invoiceNumber",iv.invoice_date::text AS "invoiceDate",iv.status,ln.line_no AS "lineNumber",ln.item_code AS code,
   io.payload->>'productVersion' AS "productVersion",io.payload->>'uom' AS uom,it.control_type AS tracking,
   ln.authorized_micro::text AS "orderedMicro",ln.received_micro::text AS "receivedMicro",(ln.authorized_micro-ln.received_micro)::text AS "remainingMicro"
   FROM hft.supplier_invoice_line ln JOIN hft.supplier_invoice iv ON iv.id=ln.invoice_id
   JOIN hft_phase1_inventory.operation io ON io.request_id=ln.phase1_request_id AND io.action='INVOICE_LINE'
   JOIN hft.supplier su ON (su.legal_entity_id,su.supplier_id)=(iv.legal_entity_id,iv.supplier_id)
   JOIN hft.item it ON (it.legal_entity_id,it.item_code)=(ln.legal_entity_id,ln.item_code)
   WHERE (io.host_entity,io.host_site,io.host_warehouse)=(he,hs,hw) AND iv.phase1_direct AND ln.legal_entity_id=he
   AND (COALESCE(p->>'after','')='' OR ln.id>(p->>'after')::uuid)
   AND (COALESCE(p->>'query','')='' OR position(lower(p->>'query') IN lower(iv.invoice_key||' '||iv.supplier_id||' '||ln.item_code))>0)
   ORDER BY ln.id LIMIT 101) x;
  RETURN jsonb_build_object('state','INVOICES_VERIFIED','rows',rows);
 END IF;
 IF action='CUSTODY' THEN
  SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x."issueCommandId"),'[]'::jsonb) INTO rows FROM (
   SELECT ic.command_id AS "issueCommandId",ec.employee_id AS "employeeId",ec.custody_employee_entity_id AS "employeeHomeEntity",ee.full_name AS "employeeName",ec.item_code AS code,ec.product_version_code AS "productVersion",it.uom,ec.location_id AS "locationId",ec.batch_no AS batch,ec.serial_no AS serial,
   ec.issued_micro::text AS "issuedMicro",ec.returned_micro::text AS "returnedMicro",(ec.issued_micro-ec.returned_micro)::text AS "outstandingMicro",ec.version::text AS "custodyVersion",sa.version::text AS "accountVersion",sa.id::text AS "accountId"
   FROM hft.employee_custody ec JOIN hft.stock_command ic ON ic.id=ec.issue_command_id AND ic.kind='ISSUE' AND ic.payload_contract_version='HFT_PHASE1_STOCK_V1'
   JOIN hft.stock_account sa ON sa.id=ic.phase1_destination_account_id
   JOIN hft.employee ee ON (ee.legal_entity_id,ee.employee_id)=(ec.custody_employee_entity_id,ec.employee_id)
   JOIN hft.item it ON (it.legal_entity_id,it.item_code)=(ec.legal_entity_id,ec.item_code)
   WHERE (ic.legal_entity_id,ic.site_id,ic.warehouse_id)=(he,hs,hw) AND ec.issued_micro>ec.returned_micro
   AND (coalesce(p->>'after','')='' OR ic.command_id>p->>'after')
   AND (coalesce(p->>'query','')='' OR position(lower(p->>'query') IN lower(ec.employee_id||' '||ee.full_name||' '||ec.item_code))>0)
   ORDER BY ic.command_id LIMIT 101) x;
  RETURN jsonb_build_object('state','CUSTODY_VERIFIED','rows',rows);
 END IF;
 IF action='BALANCES' THEN
  SELECT COALESCE(jsonb_agg(to_jsonb(x) ORDER BY x."accountId"),'[]'::jsonb) INTO rows FROM (
   SELECT sa.id::text AS "accountId",sa.item_code AS code,sa.product_version_code AS "productVersion",i.description,i.uom,i.control_type AS tracking,sa.location_key AS "locationId",
    sa.batch_key AS batch,sa.serial_key AS serial,sa.account_kind AS bucket,sa.condition,sa.custodian_employee_id AS "custodianEmployeeId",CASE WHEN sa.custodian_employee_id<>'' THEN sa.custody_employee_entity_id ELSE NULL END AS "custodianHomeEntity",
    sa.qty_micro::text AS "quantityMicro",sa.reserved_micro::text AS "reservedMicro",sa.version::text AS "accountVersion",
    sr.state AS "serialState",sr.warehouse_id AS "serialWarehouseId",sr.version::text AS "serialRegistryVersion",sr.batch_no AS "serialBatchNo"
   FROM hft.stock_account sa JOIN hft.item i USING(legal_entity_id,item_code)
   LEFT JOIN hft.serial_registry sr ON (sr.legal_entity_id,sr.item_code,sr.serial_no)=(sa.legal_entity_id,sa.item_code,sa.serial_key)
   WHERE (sa.legal_entity_id,sa.site_id,sa.warehouse_id)=(he,hs,hw) AND (COALESCE(p->>'query','')='' OR position(lower(p->>'query') IN lower(sa.item_code||' '||COALESCE(i.description,'')))>0)
   AND (COALESCE(p->>'locationId','')='' OR sa.location_key=p->>'locationId')
   AND (COALESCE(p->>'after','')='' OR sa.id>(p->>'after')::uuid)
   ORDER BY sa.id LIMIT 101) x;
  RETURN jsonb_build_object('state','BALANCES_VERIFIED','rows',rows);
 END IF;
 IF action='HISTORY' THEN
  SELECT COALESCE(jsonb_agg(to_jsonb(x) ORDER BY x."requestId"),'[]'::jsonb) INTO rows FROM (
   SELECT op.request_id::text AS "requestId",op.action,op.actor_subject AS actor,op.recorded_at AS "recordedAt",op.result
   FROM hft_phase1_inventory.operation op WHERE ((op.host_entity,op.host_site,op.host_warehouse)=(he,hs,hw)
   OR (op.host_entity=he AND op.action='WAREHOUSE_TRANSFER' AND op.payload->>'destinationSiteId'=hs AND op.payload->>'destinationWarehouseId'=hw))
   AND (COALESCE(p->>'after','')='' OR op.request_id>(p->>'after')::uuid)
   AND (COALESCE(p->>'query','')='' OR position(lower(p->>'query') IN lower(op.payload->>'code'))>0)
   ORDER BY op.request_id LIMIT 101) x;
  RETURN jsonb_build_object('state','HISTORY_VERIFIED','rows',rows);
 END IF;
 IF action='RECONCILE' THEN
  SELECT * INTO previous FROM hft_phase1_inventory.operation op WHERE op.request_id=(p->>'requestId')::uuid AND op.actor_subject=sub
  AND (op.host_entity,op.host_site,op.host_warehouse)=(he,hs,hw);
  IF NOT FOUND THEN RETURN jsonb_build_object('state','NOT_FOUND'); END IF;
  IF previous.command_uuid IS NOT NULL THEN PERFORM hft_phase1_inventory.assert_seal_v1(previous.command_uuid); END IF;
  RETURN previous.result;
 END IF;
 IF action NOT IN('OPENING','TRANSFER','WAREHOUSE_TRANSFER','COUNT','RECONCILE_COUNT','INVOICE_LINE','RECEIVE','ISSUE','RETURN') OR code IS NULL OR code!~'^[A-Za-z0-9][A-Za-z0-9._:-]{1,127}$'
 OR p->>'requestId' IS NULL THEN RAISE EXCEPTION 'HF133_INPUT_DENIED'; END IF;
 req:=(p->>'requestId')::uuid;payload_digest:=encode(sha256(convert_to(p::text,'UTF8')),'hex');
 SELECT * INTO previous FROM hft_phase1_inventory.operation WHERE request_id=req;
 IF FOUND THEN
  IF previous.actor_subject<>sub OR previous.payload_sha256<>payload_digest OR (previous.host_entity,previous.host_site,previous.host_warehouse)<>(he,hs,hw) THEN RAISE EXCEPTION 'HF133_REQUEST_CONFLICT' USING ERRCODE='23505'; END IF;
  IF previous.command_uuid IS NOT NULL THEN PERFORM hft_phase1_inventory.assert_seal_v1(previous.command_uuid); END IF;
  RETURN previous.result;
 END IF;
 -- The inherited exclusive global role fence serializes native inventory writes.
 PERFORM pg_advisory_xact_lock(hashtextextended('HFT:GATE:'||he||':'||hs||':'||hw,0));
 IF cross_transfer THEN PERFORM pg_advisory_xact_lock(hashtextextended('HFT:GATE:'||he||':'||dest_site||':'||dest_warehouse,0)); END IF;
 IF action='INVOICE_LINE' THEN
  IF p->>'quantityMicro' IS NULL OR p->>'quantityMicro'!~'^[1-9][0-9]{0,18}$' OR p->>'lineNumber' IS NULL OR p->>'lineNumber'!~'^[1-9][0-9]{0,3}$'
  OR p->>'invoiceDate' IS NULL OR p->>'invoiceDate'!~'^[0-9]{4}-[0-9]{2}-[0-9]{2}$'
  OR p->>'invoiceNumber' IS NULL OR length(p->>'invoiceNumber') NOT BETWEEN 1 AND 96 OR p->>'invoiceNumber'<>btrim(p->>'invoiceNumber') OR p->>'invoiceNumber'~'[[:cntrl:]]'
  OR NOT EXISTS(SELECT 1 FROM hft.supplier su WHERE su.legal_entity_id=he AND su.supplier_id=p->>'supplierId' AND su.active)
  THEN RAISE EXCEPTION 'HF134_INVOICE_INPUT_DENIED'; END IF;
  qty:=(p->>'quantityMicro')::bigint;receipt_line:=(p->>'lineNumber')::integer;invoice_date_value:=(p->>'invoiceDate')::date;
  selected_version:=p->>'productVersion';uom:=p->>'uom';
  SELECT * INTO im FROM hft.item WHERE legal_entity_id=he AND item_code=code AND active;
  IF NOT FOUND OR im.uom IS DISTINCT FROM uom OR NOT EXISTS(SELECT 1 FROM hft.item_version_catalog v WHERE v.legal_entity_id=he AND v.item_code=code AND v.version_code=selected_version AND v.state='ACTIVE')
  OR (im.control_type IN('SERIAL','BATCH_SERIAL') AND qty%1000000<>0) THEN RAISE EXCEPTION 'HF133_ITEM_UOM_VERSION_TRACKING_DENIED'; END IF;
  SELECT * INTO inv FROM hft.supplier_invoice si WHERE si.legal_entity_id=he AND si.supplier_id=p->>'supplierId' AND si.invoice_key=p->>'invoiceNumber';
  IF FOUND THEN
   IF NOT inv.phase1_direct OR inv.invoice_date<>invoice_date_value OR inv.status<>'VERIFIED' THEN RAISE EXCEPTION 'HF134_INVOICE_CONFLICT' USING ERRCODE='23505'; END IF;
   invoice_id:=inv.id;
  ELSE
   INSERT INTO hft.supplier_invoice(legal_entity_id,supplier_id,invoice_key,invoice_date,status,phase1_direct) VALUES(he,p->>'supplierId',p->>'invoiceNumber',invoice_date_value,'VERIFIED',true) RETURNING id INTO invoice_id;
  END IF;
  INSERT INTO hft.supplier_invoice_line(invoice_id,legal_entity_id,line_no,item_code,authorized_micro,phase1_request_id)
  VALUES(invoice_id,he,receipt_line,code,qty,req) RETURNING id INTO invoice_line_id;
  result:=jsonb_build_object('state','COMMITTED','requestId',req::text,'action',action,'kind','INVENTORY','code',code,'productVersion',selected_version,'uom',uom,'quantityMicro',qty::text,'invoiceId',invoice_id::text,'invoiceLineId',invoice_line_id::text,'stockChanged',false,'authorizationMode','PHASE1_DIRECT');
  INSERT INTO hft_phase1_inventory.operation(request_id,action,host_entity,host_site,host_warehouse,home_entity,employee_id,person_id,actor_subject,session_id,payload,payload_sha256,result)
  VALUES(req,action,he,hs,hw,e,emp,person,sub,a->>'sessionId',p,payload_digest,result);
  PERFORM hft_phase1_inventory.assert_invoice_source_v1(invoice_line_id);
  SET CONSTRAINTS ALL IMMEDIATE;
  RETURN result;
 END IF;
 IF action='RECEIVE' THEN
  invoice_line_id:=(p->>'invoiceLineId')::uuid;
  SELECT * INTO il FROM hft.supplier_invoice_line WHERE id=invoice_line_id FOR UPDATE;
  IF NOT FOUND OR il.legal_entity_id<>he OR il.item_code<>code OR il.phase1_request_id IS NULL THEN RAISE EXCEPTION 'HF134_INVOICE_SCOPE_DENIED' USING ERRCODE='42501'; END IF;
  SELECT * INTO STRICT inv FROM hft.supplier_invoice WHERE id=il.invoice_id;
  SELECT * INTO STRICT invoice_op FROM hft_phase1_inventory.operation io WHERE io.request_id=il.phase1_request_id AND io.action='INVOICE_LINE';
  IF NOT inv.phase1_direct OR inv.status<>'VERIFIED' OR (invoice_op.host_entity,invoice_op.host_site,invoice_op.host_warehouse)<>(he,hs,hw)
  OR p->>'productVersion' IS DISTINCT FROM invoice_op.payload->>'productVersion' OR p->>'uom' IS DISTINCT FROM invoice_op.payload->>'uom'
  OR NOT EXISTS(SELECT 1 FROM hft.supplier su WHERE (su.legal_entity_id,su.supplier_id)=(he,inv.supplier_id) AND su.active)
  THEN RAISE EXCEPTION 'HF134_INVOICE_SCOPE_DENIED' USING ERRCODE='42501'; END IF;
  PERFORM hft_phase1_inventory.assert_invoice_source_v1(il.id);
  IF p->>'quantityMicro' IS NULL OR p->>'quantityMicro'!~'^(0|[1-9][0-9]{0,18})$' OR p->>'deliveredMicro' IS NULL OR p->>'deliveredMicro'!~'^[1-9][0-9]{0,18}$'
  OR p->>'physicalReceiptId' IS NULL OR p->>'physicalReceiptId'!~'^[A-Za-z0-9][A-Za-z0-9._:-]{1,127}$'
  OR p->>'qcNote' IS NULL OR length(btrim(p->>'qcNote')) NOT BETWEEN 1 AND 500 OR p->>'qcNote'~'[[:cntrl:]]'
  THEN RAISE EXCEPTION 'HF134_RECEIPT_INPUT_DENIED'; END IF;
  qty:=(p->>'quantityMicro')::bigint;delivered:=(p->>'deliveredMicro')::bigint;
  IF qty>delivered OR delivered>il.authorized_micro-il.received_micro THEN RAISE EXCEPTION 'HF134_RECEIPT_CEILING'; END IF;
  loc:=p->>'locationId';selected_version:=p->>'productVersion';lot:=p->>'batch';serial:=p->>'serial';uom:=p->>'uom';qc_note:=p->>'qcNote';receipt_line:=il.line_no;
 ELSIF action='RETURN' THEN
  SELECT * INTO orig FROM hft.stock_command ic WHERE ic.command_id=p->>'issueCommandId' AND ic.legal_entity_id=he AND ic.site_id=hs AND ic.warehouse_id=hw AND ic.kind='ISSUE' AND ic.payload_contract_version='HFT_PHASE1_STOCK_V1';
  IF NOT FOUND OR orig.item_code<>code THEN RAISE EXCEPTION 'HF135_ORIGINAL_ISSUE_DENIED' USING ERRCODE='42501'; END IF;
  SELECT * INTO STRICT cu FROM hft.employee_custody WHERE legal_entity_id=he AND issue_command_id=orig.id FOR UPDATE;
  IF cu.version::text IS DISTINCT FROM p->>'expectedCustodyVersion' THEN RAISE EXCEPTION 'HF135_CUSTODY_STALE' USING ERRCODE='23505'; END IF;
  source_id:=orig.phase1_destination_account_id;
  SELECT * INTO STRICT chosen FROM hft.stock_account WHERE id=source_id FOR UPDATE;
  IF chosen.version::text IS DISTINCT FROM p->>'expectedVersion' THEN RAISE EXCEPTION 'HF133_ACCOUNT_STALE' USING ERRCODE='23505'; END IF;
  IF (chosen.legal_entity_id,chosen.site_id,chosen.warehouse_id,chosen.item_code,chosen.product_version_code,chosen.location_key,chosen.batch_key,chosen.serial_key,chosen.account_kind,chosen.custodian_employee_id)
   IS DISTINCT FROM (he,hs,hw,code,orig.product_version_code,orig.location_id,orig.batch_no,orig.serial_no,'CUSTODY',cu.employee_id)
   OR chosen.custody_employee_entity_id IS DISTINCT FROM cu.custody_employee_entity_id
  THEN RAISE EXCEPTION 'HF135_ORIGINAL_ISSUE_DENIED' USING ERRCODE='42501'; END IF;
  IF p->>'quantityMicro' IS NULL OR p->>'quantityMicro'!~'^[1-9][0-9]{0,18}$' OR p->>'condition' IS NULL OR p->>'condition' NOT IN('GOOD','DAMAGED','QUARANTINE')
   OR p->>'inspectionNote' IS NULL OR length(btrim(p->>'inspectionNote')) NOT BETWEEN 1 AND 500 OR p->>'inspectionNote'~'[[:cntrl:]]'
  THEN RAISE EXCEPTION 'HF135_RETURN_INPUT_DENIED'; END IF;
  qty:=(p->>'quantityMicro')::bigint;
  IF qty>cu.issued_micro-cu.returned_micro THEN RAISE EXCEPTION 'HF135_RETURN_CEILING'; END IF;
  holder:=cu.employee_id;holder_home:=cu.custody_employee_entity_id;original_issue:=orig.command_id;return_condition:=p->>'condition';uom:=p->>'uom';loc:=chosen.location_key;selected_version:=chosen.product_version_code;lot:=chosen.batch_key;serial:=chosen.serial_key;
 ELSIF action='OPENING' THEN
  loc:=p->>'locationId';selected_version:=p->>'productVersion';lot:=p->>'batch';serial:=p->>'serial';uom:=p->>'uom';
  IF p->>'quantityMicro' IS NULL OR p->>'quantityMicro'!~'^[1-9][0-9]{0,18}$' THEN RAISE EXCEPTION 'HF133_QUANTITY_DENIED'; END IF;
  qty:=(p->>'quantityMicro')::bigint;
  IF EXISTS(SELECT 1 FROM hft.stock_command WHERE legal_entity_id=he AND site_id=hs AND warehouse_id=hw AND kind<>'OPENING') THEN RAISE EXCEPTION 'HF133_OPENING_CLOSED'; END IF;
 ELSE
  IF action='RECONCILE_COUNT' THEN
   count_id:=(p->>'countRequestId')::uuid;
   SELECT * INTO observation FROM hft_phase1_inventory.operation ob WHERE ob.request_id=count_id AND ob.action='COUNT' AND (ob.host_entity,ob.host_site,ob.host_warehouse)=(he,hs,hw);
   IF NOT FOUND OR observation.result->>'code'<>code OR EXISTS(SELECT 1 FROM hft_phase1_inventory.operation WHERE count_request_id=count_id) THEN RAISE EXCEPTION 'HF133_COUNT_REFERENCE_DENIED'; END IF;
   source_id:=(observation.result->>'accountId')::uuid;
  ELSE source_id:=(p->>'sourceAccountId')::uuid; END IF;
  SELECT * INTO chosen FROM hft.stock_account WHERE id=source_id FOR UPDATE;
  IF NOT FOUND OR (chosen.legal_entity_id,chosen.site_id,chosen.warehouse_id,chosen.item_code)<>(he,hs,hw,code) OR chosen.account_kind<>'AVAILABLE' OR chosen.condition<>'GOOD' OR chosen.custodian_employee_id<>''
  THEN RAISE EXCEPTION 'HF133_ACCOUNT_SCOPE_DENIED' USING ERRCODE='42501'; END IF;
  IF action='RECONCILE_COUNT' THEN
   IF chosen.version::text<>observation.result->>'accountVersion' OR chosen.qty_micro::text<>observation.result->>'referenceMicro' THEN RAISE EXCEPTION 'HF133_COUNT_STALE' USING ERRCODE='23505'; END IF;
   delta:=(observation.result->>'varianceMicro')::bigint;qty:=abs(delta::numeric)::bigint;uom:=observation.result->>'uom';
  ELSE
   IF chosen.version::text IS DISTINCT FROM p->>'expectedVersion' THEN RAISE EXCEPTION 'HF133_ACCOUNT_STALE' USING ERRCODE='23505'; END IF;
   uom:=p->>'uom';
   IF p->>'quantityMicro' IS NULL OR p->>'quantityMicro'!~'^(0|[1-9][0-9]{0,18})$' THEN RAISE EXCEPTION 'HF133_QUANTITY_DENIED'; END IF;
   qty:=(p->>'quantityMicro')::bigint;
  END IF;
  loc:=chosen.location_key;selected_version:=chosen.product_version_code;lot:=chosen.batch_key;serial:=chosen.serial_key;
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('HFT:STOCK:'||he||':'||hw||':'||code||':'||COALESCE(lot,'')||':'||COALESCE(serial,''),0));
 SELECT * INTO im FROM hft.item WHERE legal_entity_id=he AND item_code=code AND (active OR action='RETURN');
 IF NOT FOUND OR im.uom IS DISTINCT FROM uom OR NOT EXISTS(SELECT 1 FROM hft.item_version_catalog v WHERE v.legal_entity_id=he AND v.item_code=code AND v.version_code=selected_version AND (v.state='ACTIVE' OR action='RETURN' AND v.state='RETIRED'))
 OR lot IS NULL OR serial IS NULL OR (lot<>'' AND lot!~'^[A-Za-z0-9][A-Za-z0-9._:-]{0,127}$') OR (serial<>'' AND serial!~'^[A-Za-z0-9][A-Za-z0-9._:-]{0,127}$')
 OR NOT ((im.control_type='NONE' AND lot='' AND serial='') OR (im.control_type='BATCH' AND lot<>'' AND serial='') OR (im.control_type='SERIAL' AND lot='' AND serial<>'') OR (im.control_type='BATCH_SERIAL' AND lot<>'' AND serial<>''))
 OR (serial<>'' AND qty<>1000000 AND NOT(action IN('COUNT','RECONCILE_COUNT','RECEIVE') AND qty=0))
 OR (action='RECEIVE' AND serial<>'' AND delivered<>1000000)
 THEN RAISE EXCEPTION 'HF133_ITEM_UOM_VERSION_TRACKING_DENIED'; END IF;
 PERFORM hft_phase1_inventory.assert_leaf_v1(he,hw,loc);
 IF serial<>'' AND action IN('COUNT','RECONCILE_COUNT') THEN
  SELECT * INTO serial_record FROM hft.serial_registry WHERE (legal_entity_id,item_code,serial_no)=(he,code,serial) FOR UPDATE;
  IF NOT FOUND OR serial_record.product_version_code<>selected_version OR serial_record.batch_no<>lot THEN RAISE EXCEPTION 'HF137_SERIAL_NOT_REGISTERED'; END IF;
  PERFORM hft_phase1_inventory.assert_serial_state_v1(he,code,serial);
  IF action='RECONCILE_COUNT' AND (observation.result->>'serialNumber' IS DISTINCT FROM serial OR observation.result->>'serialRegistryVersion' IS DISTINCT FROM serial_record.version::text
   OR observation.result->>'serialRegistryState' IS DISTINCT FROM serial_record.state OR observation.result->>'serialRegistryWarehouseId' IS DISTINCT FROM serial_record.warehouse_id)
  THEN RAISE EXCEPTION 'HF137_SERIAL_COUNT_STALE' USING ERRCODE='23505'; END IF;
 END IF;
 IF action='ISSUE' THEN
  holder:=p->>'employeeId';holder_home:=coalesce(p->>'recipientHomeEntity',he);
  IF holder IS NULL OR NOT EXISTS(SELECT 1 FROM hft.employee em WHERE em.legal_entity_id=holder_home AND em.employee_id=holder AND em.active AND EXISTS(SELECT 1 FROM hft.legal_entity le WHERE le.id=em.legal_entity_id AND le.active) AND EXISTS(SELECT 1 FROM hft.site si WHERE si.legal_entity_id=em.legal_entity_id AND si.id=em.site_id AND si.active) AND ((em.legal_entity_id=he AND em.site_id=hs) OR (em.legal_entity_id<>he AND EXISTS(SELECT 1 FROM hft_phase1.host_assignment ha WHERE (ha.home_entity,ha.employee_id,ha.host_entity,ha.host_site,ha.host_warehouse)=(em.legal_entity_id,em.employee_id,he,hs,hw) AND ha.active AND ha.ordinary_role IN('STORES_OPERATOR','STORES_IN_CHARGE','PROCUREMENT','QC_INSPECTOR')) AND (SELECT count(*) FROM hft.employee other WHERE other.employee_id=em.employee_id)=1)))
  THEN RAISE EXCEPTION 'HF135_RECIPIENT_DENIED' USING ERRCODE='42501'; END IF;
  IF p->>'purpose' IS NULL OR length(btrim(p->>'purpose')) NOT BETWEEN 1 AND 240 OR p->>'purpose'~'[[:cntrl:]]'
   OR p->>'workOrderId' IS NULL OR length(p->>'workOrderId')>128 OR p->>'workOrderId'~'[[:cntrl:]]'
  THEN RAISE EXCEPTION 'HF135_ISSUE_INPUT_DENIED'; END IF;
 END IF;
 IF action='RECEIVE' THEN
  SELECT * INTO gr FROM hft.grn g WHERE g.legal_entity_id=he AND g.supplier_id=inv.supplier_id AND g.physical_receipt_id=p->>'physicalReceiptId' FOR UPDATE;
  IF FOUND THEN
   IF NOT gr.phase1_direct OR (gr.invoice_id,gr.warehouse_id)<>(inv.id,hw) THEN RAISE EXCEPTION 'HF134_DELIVERY_CONFLICT' USING ERRCODE='23505'; END IF;
   doc_id:=gr.id;
  ELSE
   INSERT INTO hft.grn(legal_entity_id,supplier_id,invoice_key,invoice_date,warehouse_id,status,prepared_by,invoice_id,physical_receipt_id,phase1_direct)
   VALUES(he,inv.supplier_id,inv.invoice_key,inv.invoice_date,hw,'PREPARED',sub,inv.id,p->>'physicalReceiptId',true) RETURNING id INTO doc_id;
  END IF;
  INSERT INTO hft.grn_line(grn_id,line_no,legal_entity_id,item_code,ordered_micro,accepted_micro,invoice_line_id,invoice_id,phase1_request_id)
  VALUES(doc_id,receipt_line,he,code,delivered,0,il.id,inv.id,req);
  IF qty>0 THEN
   INSERT INTO hft.grn_partial_receipt(grn_id,receipt_key,line_no,accepted_micro,qc_state,evidence_reference,location_id,legal_entity_id,warehouse_id,batch_no,serial_no)
   VALUES(doc_id,p->>'physicalReceiptId',receipt_line,qty,'ACCEPTED',qc_note,loc,he,hw,lot,serial) RETURNING id INTO receipt_id;
  END IF;
 END IF;
 IF action='RECEIVE' AND qty=0 THEN
  UPDATE hft.grn SET status=CASE WHEN (SELECT sum(accepted_micro) FROM hft.grn_line WHERE grn_id=doc_id)>0 THEN 'PARTIALLY_RECEIVED' ELSE 'PREPARED' END WHERE id=doc_id;
  result:=jsonb_build_object('state','COMMITTED','requestId',req::text,'action',action,'kind','INVENTORY','code',code,'productVersion',selected_version,'uom',uom,'quantityMicro','0','stockChanged',false,'authorizationMode','PHASE1_DIRECT');
 ELSIF action='COUNT' THEN
  observed:=qty;delta:=observed-chosen.qty_micro;
  result:=jsonb_build_object('state','COMMITTED','requestId',req::text,'action',action,'kind','INVENTORY','code',code,'productVersion',selected_version,'uom',uom,'accountId',chosen.id::text,'accountVersion',chosen.version::text,'locationId',loc,'referenceMicro',chosen.qty_micro::text,'observedMicro',observed::text,'varianceMicro',delta::text,'stockChanged',false,'authorizationMode','PHASE1_DIRECT');
  IF serial<>'' THEN result:=result||jsonb_build_object('serialNumber',serial,'serialRegistryVersion',serial_record.version::text,'serialRegistryState',serial_record.state,'serialRegistryWarehouseId',serial_record.warehouse_id); END IF;
 ELSIF action='RECONCILE_COUNT' AND delta=0 THEN
  result:=jsonb_build_object('state','COMMITTED','requestId',req::text,'action',action,'kind','INVENTORY','code',code,'productVersion',selected_version,'uom',uom,'countRequestId',count_id::text,'quantityMicro','0','stockChanged',false,'authorizationMode','PHASE1_DIRECT');
 ELSE
  IF qty<=0 OR EXISTS(SELECT 1 FROM hft.stock_hold WHERE legal_entity_id=he AND ((site_id,warehouse_id)=(hs,hw) OR (cross_transfer AND (site_id,warehouse_id)=(dest_site,dest_warehouse))) AND active AND (item_code IS NULL OR item_code=code)) THEN RAISE EXCEPTION 'HF133_QUANTITY_OR_HOLD_DENIED'; END IF;
  IF action='RECEIVE' THEN
   source_id:=NULL;dest_loc:=loc;stock_kind:='RECEIVE';source_doc:=doc_id::text;source_action:=(p->>'physicalReceiptId')||':'||receipt_line::text;
   IF serial<>'' THEN INSERT INTO hft.serial_registry(legal_entity_id,item_code,serial_no,warehouse_id,state,product_version_code,batch_no) VALUES(he,code,serial,hw,'AVAILABLE',selected_version,lot); END IF;
  ELSIF action='OPENING' THEN
   source_id:=NULL;dest_loc:=loc;stock_kind:='OPENING';
   IF EXISTS(SELECT 1 FROM hft.stock_account WHERE (legal_entity_id,site_id,warehouse_id,item_code,product_version_code,location_key,batch_key,serial_key)=(he,hs,hw,code,selected_version,loc,lot,serial)) THEN RAISE EXCEPTION 'HF133_OPENING_DUPLICATE' USING ERRCODE='23505'; END IF;
   IF serial<>'' THEN INSERT INTO hft.serial_registry(legal_entity_id,item_code,serial_no,warehouse_id,state,product_version_code,batch_no) VALUES(he,code,serial,hw,'AVAILABLE',selected_version,lot); END IF;
   INSERT INTO hft.opening_count_session(legal_entity_id,warehouse_id,stock_epoch,status,counted_by) VALUES(he,hw,'PHASE1-'||req::text,'POSTED',sub) RETURNING id INTO doc_id;
   INSERT INTO hft.opening_count_line(session_id,line_no,item_code,inventory_state,location_key,serial_key,batch_key,counted_micro,variance_micro) VALUES(doc_id,1,code,'LOOSE',loc,serial,lot,qty,qty);
   source_doc:=doc_id::text;
  ELSIF action='ISSUE' THEN
   dest_loc:=loc;stock_kind:='ISSUE';target_bucket:='CUSTODY';target_holder:=holder;source_action:='ISSUE-1';
   INSERT INTO hft.material_issue(legal_entity_id,warehouse_id,employee_id,work_order_id,purpose,status,prepared_by,approved_by,phase1_request_id,recipient_home_entity_id)
   VALUES(he,hw,holder,NULLIF(p->>'workOrderId',''),p->>'purpose','ISSUED',sub,NULL,req,NULLIF(holder_home,he)) RETURNING id INTO doc_id;
   INSERT INTO hft.material_issue_line(issue_id,legal_entity_id,warehouse_id,source_action_key,item_code,location_id,batch_no,serial_no,authorized_micro,issued_micro)
   VALUES(doc_id,he,hw,source_action,code,loc,lot,serial,qty,qty);source_doc:=doc_id::text;
  ELSIF action='RETURN' THEN
   dest_loc:=loc;stock_kind:='RETURN';source_action:='RETURN-1';target_condition:=return_condition;target_bucket:=CASE WHEN return_condition='GOOD' THEN 'AVAILABLE' ELSE return_condition END;
   SELECT * INTO STRICT issue_doc FROM hft.material_issue WHERE id::text=orig.source_document_id;
   INSERT INTO hft.material_return(issue_id,condition,accepted_by,status,evidence_reference,legal_entity_id,warehouse_id,phase1_request_id)
   VALUES(issue_doc.id,return_condition,sub,'RETURNED',p->>'inspectionNote',he,hw,req) RETURNING id INTO doc_id;
   INSERT INTO hft.material_return_line(return_id,legal_entity_id,warehouse_id,source_action_key,original_issue_command_id,item_code,location_id,batch_no,serial_no,authorized_micro,returned_micro)
   VALUES(doc_id,he,hw,source_action,original_issue,code,loc,lot,serial,qty,qty);source_doc:=doc_id::text;
  ELSIF action IN('TRANSFER','WAREHOUSE_TRANSFER') THEN
   dest_loc:=p->>'destinationLocation';stock_kind:='TRANSFER';source_doc:=req::text;
   IF dest_loc IS NULL OR (NOT cross_transfer AND dest_loc=loc) THEN RAISE EXCEPTION 'HF133_IDENTICAL_LOCATION_DENIED'; END IF;
   PERFORM hft_phase1_inventory.assert_leaf_v1(he,dest_warehouse,dest_loc);
   IF serial<>'' AND NOT EXISTS(SELECT 1 FROM hft.serial_registry WHERE (legal_entity_id,item_code,serial_no,warehouse_id,product_version_code,state)=(he,code,serial,hw,selected_version,'AVAILABLE') AND custodian_employee_id IS NULL) THEN RAISE EXCEPTION 'HF133_SERIAL_STATE_DENIED'; END IF;
  ELSE
   stock_kind:='COUNT_ADJUSTMENT';source_doc:=count_id::text;
   IF serial<>'' THEN
    IF qty<>1000000 OR serial_record.warehouse_id<>hw OR serial_record.custodian_employee_id IS NOT NULL THEN RAISE EXCEPTION 'HF137_SERIAL_COUNT_CONFLICT'; END IF;
    IF delta=-1000000 AND chosen.qty_micro=1000000 AND serial_record.state='AVAILABLE' THEN serial_disposition:='MISSING';
    ELSIF delta=1000000 AND chosen.qty_micro=0 AND serial_record.state='MISSING' THEN serial_disposition:='RESTORED';
    ELSE RAISE EXCEPTION 'HF137_SERIAL_COUNT_CONFLICT'; END IF;
   END IF;
   IF delta>0 THEN source_id:=NULL;dest_id:=chosen.id; ELSE dest_id:=NULL; END IF;
  END IF;
  IF action IN('OPENING','TRANSFER','WAREHOUSE_TRANSFER','RECEIVE','ISSUE','RETURN') THEN
   INSERT INTO hft.stock_account(legal_entity_id,site_id,warehouse_id,item_code,product_version_code,location_key,batch_key,serial_key,condition,account_kind,custodian_employee_id,recipient_home_entity_id)
   VALUES(he,dest_site,dest_warehouse,code,selected_version,dest_loc,lot,serial,target_condition,target_bucket,target_holder,CASE WHEN target_bucket='CUSTODY' THEN NULLIF(holder_home,he) END)
   ON CONFLICT(legal_entity_id,site_id,warehouse_id,item_code,product_version_code,location_key,batch_key,serial_key,condition,account_kind,custodian_employee_id) DO NOTHING;
   SELECT id INTO STRICT dest_id FROM hft.stock_account WHERE (legal_entity_id,site_id,warehouse_id,item_code,product_version_code,location_key,batch_key,serial_key,condition,account_kind,custodian_employee_id)=(he,dest_site,dest_warehouse,code,selected_version,dest_loc,lot,serial,target_condition,target_bucket,target_holder);
  END IF;
  PERFORM 1 FROM hft.stock_account WHERE id=source_id OR id=dest_id ORDER BY id FOR UPDATE;
  IF source_id IS NOT NULL THEN
   SELECT * INTO STRICT source FROM hft.stock_account WHERE id=source_id;
   UPDATE hft.stock_account SET qty_micro=qty_micro-qty,version=version+1 WHERE id=source_id AND version=source.version AND qty_micro-qty>=reserved_micro;
   GET DIAGNOSTICS affected=ROW_COUNT;IF affected<>1 THEN RAISE EXCEPTION 'HF133_INSUFFICIENT_AVAILABLE'; END IF;
  END IF;
  IF dest_id IS NOT NULL THEN
   SELECT * INTO STRICT dest FROM hft.stock_account WHERE id=dest_id;
   IF dest.recipient_home_entity_id IS DISTINCT FROM (CASE WHEN target_bucket='CUSTODY' THEN NULLIF(holder_home,he) END) THEN RAISE EXCEPTION 'HF142_CUSTODY_IDENTITY_COLLISION'; END IF;
   UPDATE hft.stock_account SET qty_micro=qty_micro+qty,version=version+1 WHERE id=dest_id AND version=dest.version AND qty_micro::numeric+qty<=9223372036854775807;
   GET DIAGNOSTICS affected=ROW_COUNT;IF affected<>1 THEN RAISE EXCEPTION 'HF133_DESTINATION_CONFLICT'; END IF;
  END IF;
  IF serial_disposition IS NOT NULL THEN
   UPDATE hft.serial_registry SET state=CASE WHEN serial_disposition='MISSING' THEN 'MISSING' ELSE 'AVAILABLE' END,version=version+1
   WHERE (legal_entity_id,item_code,serial_no,warehouse_id,product_version_code,state,version)
   =(he,code,serial,hw,selected_version,serial_record.state,serial_record.version)
   AND custodian_employee_id IS NULL RETURNING version INTO serial_after_version;
   IF NOT FOUND THEN RAISE EXCEPTION 'HF137_SERIAL_COUNT_STALE' USING ERRCODE='23505'; END IF;
  ELSIF serial<>'' AND cross_transfer THEN
   UPDATE hft.serial_registry SET warehouse_id=dest_warehouse,version=version+1
   WHERE (legal_entity_id,item_code,serial_no,warehouse_id,product_version_code,state)=(he,code,serial,hw,selected_version,'AVAILABLE') AND custodian_employee_id IS NULL;
   IF NOT FOUND THEN RAISE EXCEPTION 'HF136_SERIAL_TRANSFER_DENIED'; END IF;
  ELSIF serial<>'' AND action='ISSUE' THEN
   UPDATE hft.serial_registry SET state='CUSTODY',custodian_employee_id=holder,recipient_home_entity_id=NULLIF(holder_home,he),version=version+1
   WHERE (legal_entity_id,item_code,serial_no,warehouse_id,product_version_code,state)=(he,code,serial,hw,selected_version,'AVAILABLE') AND custodian_employee_id IS NULL;
   IF NOT FOUND THEN RAISE EXCEPTION 'HF135_SERIAL_ISSUE_DENIED'; END IF;
  ELSIF serial<>'' AND action='RETURN' THEN
   UPDATE hft.serial_registry SET state=target_bucket,custodian_employee_id=NULL,recipient_home_entity_id=NULL,version=version+1
   WHERE (legal_entity_id,item_code,serial_no,warehouse_id,product_version_code,state,custodian_employee_id)=(he,code,serial,hw,selected_version,'CUSTODY',holder) AND custody_employee_entity_id=holder_home;
   IF NOT FOUND THEN RAISE EXCEPTION 'HF135_SERIAL_RETURN_DENIED'; END IF;
  END IF;
  INSERT INTO hft.stock_command(legal_entity_id,command_id,idempotency_key,payload_sha256,kind,source_document_id,source_action_key,actor_subject,approval_id,approval_revision,payload_contract_version,warehouse_id,item_code,location_id,batch_no,serial_no,site_id,quantity_micro,product_version_code,phase1_request_id,phase1_source_account_id,phase1_destination_account_id,source_receipt_id,source_line_no,phase1_destination_site_id,phase1_destination_warehouse_id)
  VALUES(he,req::text,req::text,payload_digest,stock_kind,source_doc,source_action,sub,NULL,NULL,'HFT_PHASE1_STOCK_V1',hw,code,loc,lot,serial,hs,qty,selected_version,req,source_id,dest_id,receipt_id,CASE WHEN action='RECEIVE' THEN receipt_line ELSE NULL END,CASE WHEN cross_transfer THEN dest_site ELSE NULL END,CASE WHEN cross_transfer THEN dest_warehouse ELSE NULL END) RETURNING id INTO cmd_id;
  IF action='ISSUE' THEN
   INSERT INTO hft.employee_custody(legal_entity_id,employee_id,issue_command_id,item_code,warehouse_id,issued_micro,serial_no,batch_no,location_id,product_version_code,recipient_home_entity_id)
   VALUES(he,holder,cmd_id,code,hw,qty,serial,lot,loc,selected_version,NULLIF(holder_home,he));
  ELSIF action='RETURN' THEN
   UPDATE hft.employee_custody SET returned_micro=returned_micro+qty,version=version+1
   WHERE legal_entity_id=he AND issue_command_id=orig.id AND version=cu.version AND returned_micro+qty<=issued_micro;
   IF NOT FOUND THEN RAISE EXCEPTION 'HF135_RETURN_CEILING'; END IF;
  END IF;
  INSERT INTO hft.stock_entry(command_id,account_id,bucket,qty_delta_micro,employee_id,batch_no,serial_no,product_version_code,account_before_version,account_after_version)
  VALUES(cmd_id,source_id,CASE WHEN source_id IS NULL THEN 'EXTERNAL' ELSE source.account_kind END,-qty,NULLIF(holder,''),NULLIF(lot,''),NULLIF(serial,''),selected_version,source.version,source.version+1),
  (cmd_id,dest_id,CASE WHEN dest_id IS NULL THEN 'EXTERNAL' ELSE dest.account_kind END,qty,NULLIF(holder,''),NULLIF(lot,''),NULLIF(serial,''),selected_version,dest.version,dest.version+1);
  IF action='RECEIVE' THEN
   UPDATE hft.grn_line SET accepted_micro=qty WHERE grn_id=doc_id AND line_no=receipt_line AND accepted_micro=0 AND qty<=ordered_micro;
   IF NOT FOUND THEN RAISE EXCEPTION 'HF134_GRN_COUNTER_DENIED'; END IF;
   UPDATE hft.supplier_invoice_line SET received_micro=received_micro+qty WHERE id=il.id AND received_micro=il.received_micro AND received_micro+qty<=authorized_micro;
   IF NOT FOUND THEN RAISE EXCEPTION 'HF134_RECEIPT_CEILING'; END IF;
   UPDATE hft.grn SET status=CASE WHEN (SELECT sum(accepted_micro)=sum(ordered_micro) FROM hft.grn_line WHERE grn_id=doc_id) THEN 'RECEIVED' ELSE 'PARTIALLY_RECEIVED' END WHERE id=doc_id;
  END IF;
  SELECT jsonb_agg(jsonb_build_object('entryId',en.id::text,'accountId',en.account_id::text,'bucket',en.bucket,'location',sa.location_key,'deltaMicro',en.qty_delta_micro::text,
    'beforeVersion',en.account_before_version::text,'afterVersion',en.account_after_version::text,'beforeMicro',CASE WHEN sa.id IS NULL THEN NULL ELSE (sa.qty_micro-en.qty_delta_micro)::text END,
    'afterMicro',sa.qty_micro::text)||CASE WHEN cross_transfer THEN jsonb_build_object('siteId',sa.site_id,'warehouseId',sa.warehouse_id) ELSE '{}'::jsonb END ORDER BY en.id),
   encode(sha256(convert_to(string_agg(en.id::text||'/'||en.bucket||'/'||COALESCE(en.account_id::text,'-')||'/'||en.qty_delta_micro::text||'/'||COALESCE(en.employee_id,'')||'/'||COALESCE(en.batch_no,'')||'/'||COALESCE(en.serial_no,''),E'\n' ORDER BY en.id),'UTF8')),'hex')
  INTO movements,movement_digest FROM hft.stock_entry en LEFT JOIN hft.stock_account sa ON sa.id=en.account_id WHERE en.command_id=cmd_id;
  result:=jsonb_build_object('state','COMMITTED','requestId',req::text,'commandId',req::text,'action',action,'kind','INVENTORY','code',code,'stockKind',stock_kind,'productVersion',selected_version,'uom',uom,'quantityMicro',qty::text,'movements',movements,'stockChanged',true,'authorizationMode','PHASE1_DIRECT');
  IF action='RECEIVE' THEN result:=result||jsonb_build_object('invoiceLineId',il.id::text,'grnId',doc_id::text,'receiptId',receipt_id::text,'physicalReceiptId',p->>'physicalReceiptId','deliveredMicro',delivered::text,'rejectedMicro',(delivered-qty)::text,'qcNote',qc_note); END IF;
  IF serial_disposition IS NOT NULL THEN result:=result||jsonb_build_object('serialDisposition',serial_disposition,'serialNumber',serial,'serialRegistryBeforeVersion',serial_record.version::text,'serialRegistryAfterVersion',serial_after_version::text); END IF;
  IF cross_transfer THEN result:=result||jsonb_build_object('destinationSiteId',dest_site,'destinationWarehouseId',dest_warehouse,'destinationLocation',dest_loc); END IF;
  IF action IN('ISSUE','RETURN') THEN
   SELECT * INTO STRICT chosen FROM hft.stock_account WHERE id=CASE WHEN action='RETURN' THEN orig.phase1_source_account_id ELSE source_id END;
   result:=result||jsonb_build_object('employeeHomeEntity',holder_home,'employeeId',holder,'originalIssueId',NULLIF(original_issue,''),'condition',CASE WHEN action='RETURN' THEN return_condition ELSE NULL END,'availableAccountId',chosen.id::text,'availableAfterMicro',chosen.qty_micro::text,'availableAfterVersion',chosen.version::text);
  END IF;
  audit_event:=jsonb_build_object('schema','HFT_PHASE1_STOCK_EVENT_V1','actor',sub,'homeEntity',e,'employeeId',emp,'personId',person,'sessionId',a->>'sessionId','payloadSha256',payload_digest,'result',result);
  audit_text:=audit_event::text;
  INSERT INTO hft.audit_outbox(command_id,canonical_event,canonical_text,canonical_sha256) VALUES(cmd_id,audit_event,audit_text,encode(sha256(convert_to(audit_text,'UTF8')),'hex')) RETURNING id INTO outbox_id;
  INSERT INTO hft.audit_delivery(outbox_id,state) VALUES(outbox_id,'PENDING');
  INSERT INTO hft.stock_command_outcome(command_id,result,committed_by) VALUES(cmd_id,result,sub);
  SELECT * INTO STRICT chosen FROM hft.stock_account WHERE id=CASE WHEN action='RETURN' THEN orig.phase1_source_account_id ELSE COALESCE(source_id,dest_id) END;
  INSERT INTO hft.stock_command_seal(command_id,movement_sha256,audit_sha256,outcome_sha256,quantity_micro,available_account_id,available_after_micro,available_after_version,sealed_by,product_version_code,employee_id,original_issue_command_id)
  VALUES(cmd_id,movement_digest,encode(sha256(convert_to(audit_text,'UTF8')),'hex'),encode(sha256(convert_to(result::text,'UTF8')),'hex'),qty,chosen.id,chosen.qty_micro,chosen.version,sub,selected_version,holder,original_issue);
 END IF;
 IF action='RECEIVE' AND qty=0 THEN result:=result||jsonb_build_object('invoiceLineId',il.id::text,'grnId',doc_id::text,'receiptId',receipt_id::text,'physicalReceiptId',p->>'physicalReceiptId','deliveredMicro',delivered::text,'rejectedMicro',(delivered-qty)::text,'qcNote',qc_note); END IF;
 INSERT INTO hft_phase1_inventory.operation(request_id,action,host_entity,host_site,host_warehouse,home_entity,employee_id,person_id,actor_subject,session_id,payload,payload_sha256,command_uuid,count_request_id,result)
 VALUES(req,action,he,hs,hw,e,emp,person,sub,a->>'sessionId',p,payload_digest,cmd_id,count_id,result);
 IF action='RECEIVE' THEN PERFORM hft_phase1_inventory.assert_receipt_source_v1(doc_id,receipt_line); END IF;
 IF cmd_id IS NOT NULL THEN PERFORM hft_phase1_inventory.assert_seal_v1(cmd_id); END IF;
 SET CONSTRAINTS ALL IMMEDIATE;
 RETURN result;
END $dispatch$;

CREATE OR REPLACE FUNCTION hft_phase1_inventory.assert_serial_state_v1(p_entity text,p_code text,p_serial text) RETURNS void LANGUAGE plpgsql VOLATILE SET search_path=pg_catalog,pg_temp AS $serialcheck$
DECLARE sr hft.serial_registry%ROWTYPE; physical hft.stock_account%ROWTYPE; total_qty numeric; positions bigint; outstanding numeric;
BEGIN
 IF p_serial IS NULL OR p_serial='' THEN RAISE EXCEPTION 'HF137_SERIAL_IDENTITY_DENIED'; END IF;
 SELECT * INTO sr FROM hft.serial_registry WHERE (legal_entity_id,item_code,serial_no)=(p_entity,p_code,p_serial);
 IF NOT FOUND THEN RAISE EXCEPTION 'HF137_SERIAL_NOT_REGISTERED'; END IF;
 IF NOT EXISTS(SELECT 1 FROM hft.item i WHERE (i.legal_entity_id,i.item_code)=(p_entity,p_code) AND ((i.control_type='SERIAL' AND sr.batch_no='') OR (i.control_type='BATCH_SERIAL' AND sr.batch_no<>'')))
 THEN RAISE EXCEPTION 'HF145_SERIAL_TRACKING_DENIED'; END IF;
 IF EXISTS(SELECT 1 FROM hft.stock_account WHERE (legal_entity_id,item_code,serial_key)=(p_entity,p_code,p_serial) AND (product_version_code<>sr.product_version_code OR batch_key<>sr.batch_no))
 OR EXISTS(SELECT 1 FROM hft.stock_command WHERE (legal_entity_id,item_code,serial_no)=(p_entity,p_code,p_serial) AND (product_version_code<>sr.product_version_code OR batch_no<>sr.batch_no))
 OR EXISTS(SELECT 1 FROM hft.employee_custody WHERE (legal_entity_id,item_code,serial_no)=(p_entity,p_code,p_serial) AND (product_version_code<>sr.product_version_code OR batch_no<>sr.batch_no))
 THEN RAISE EXCEPTION 'HF137_SERIAL_VERSION_DENIED'; END IF;
 SELECT coalesce(sum(qty_micro),0),count(*) FILTER(WHERE qty_micro>0) INTO total_qty,positions FROM hft.stock_account
 WHERE (legal_entity_id,item_code,serial_key)=(p_entity,p_code,p_serial);
 SELECT coalesce(sum(issued_micro::numeric-returned_micro),0) INTO outstanding FROM hft.employee_custody
 WHERE (legal_entity_id,item_code,serial_no)=(p_entity,p_code,p_serial);
 IF sr.state='MISSING' THEN
  IF total_qty<>0 OR positions<>0 OR outstanding<>0 OR sr.custodian_employee_id IS NOT NULL OR NOT EXISTS(
   SELECT 1 FROM hft.stock_command c JOIN hft_phase1_inventory.operation o ON o.command_uuid=c.id AND o.request_id=c.phase1_request_id
   JOIN hft.stock_command_seal s ON s.command_id=c.id
   WHERE (c.legal_entity_id,c.item_code,c.serial_no,c.product_version_code,c.warehouse_id,c.batch_no)=(p_entity,p_code,p_serial,sr.product_version_code,sr.warehouse_id,sr.batch_no)
   AND c.kind='COUNT_ADJUSTMENT' AND c.payload_contract_version='HFT_PHASE1_STOCK_V1' AND o.action='RECONCILE_COUNT'
   AND o.result->>'serialDisposition'='MISSING' AND o.result->>'serialRegistryAfterVersion'=sr.version::text
   AND c.phase1_source_account_id IS NOT NULL AND c.phase1_destination_account_id IS NULL AND c.quantity_micro=1000000)
  THEN RAISE EXCEPTION 'HF137_MISSING_STATE_DENIED'; END IF;
  RETURN;
 END IF;
 IF total_qty<>1000000 OR positions<>1 THEN RAISE EXCEPTION 'HF137_SERIAL_POSITION_DENIED'; END IF;
 SELECT * INTO STRICT physical FROM hft.stock_account WHERE (legal_entity_id,item_code,serial_key)=(p_entity,p_code,p_serial) AND qty_micro>0;
 IF (sr.warehouse_id,sr.product_version_code,sr.state,coalesce(sr.custodian_employee_id,''),sr.recipient_home_entity_id) IS DISTINCT FROM
 (physical.warehouse_id,physical.product_version_code,physical.account_kind,physical.custodian_employee_id,physical.recipient_home_entity_id)
 OR outstanding IS DISTINCT FROM (CASE WHEN sr.state='CUSTODY' THEN 1000000::numeric ELSE 0::numeric END)
 THEN RAISE EXCEPTION 'HF137_SERIAL_REGISTRY_RECONSTRUCTION_DENIED'; END IF;
END $serialcheck$;

CREATE OR REPLACE FUNCTION hft_phase1_inventory.freeze_serial_identity_v1() RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $serialfreeze$
BEGIN
 IF TG_TABLE_SCHEMA<>'hft' OR TG_TABLE_NAME<>'serial_registry' OR TG_OP='DELETE' THEN RAISE EXCEPTION 'HF137_SERIAL_IDENTITY_IMMUTABLE'; END IF;
 IF (NEW.legal_entity_id,NEW.item_code,NEW.serial_no,NEW.product_version_code,NEW.batch_no) IS DISTINCT FROM
 (OLD.legal_entity_id,OLD.item_code,OLD.serial_no,OLD.product_version_code,OLD.batch_no)
 OR NEW.version<>OLD.version+1 OR (NEW.state,NEW.warehouse_id,NEW.custodian_employee_id) IS NOT DISTINCT FROM (OLD.state,OLD.warehouse_id,OLD.custodian_employee_id)
 OR (NEW.recipient_home_entity_id IS DISTINCT FROM OLD.recipient_home_entity_id AND NOT ((OLD.state='AVAILABLE' AND NEW.state='CUSTODY') OR (OLD.state='CUSTODY' AND NEW.state IN('AVAILABLE','DAMAGED','QUARANTINE'))))
 THEN RAISE EXCEPTION 'HF137_SERIAL_IDENTITY_IMMUTABLE'; END IF;
 RETURN NEW;
END $serialfreeze$;

RESET ROLE;

SET LOCAL ROLE hft_r1_phase1_owner;

CREATE OR REPLACE FUNCTION hft_phase1.dispatch_v1(a jsonb,p jsonb) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER VOLATILE SET search_path=pg_catalog,pg_temp AS $phase1$
DECLARE
 ctx jsonb; e text:=a->>'legalEntityId'; emp text:=a->>'employeeId'; sub text:=a->>'subject'; person text:=a->>'personId';
 site text:=a->>'siteId'; he text:=p->>'hostEntity'; hs text:=p->>'hostSite'; hw text:=p->>'hostWarehouse';
 action text:=p->>'action'; kind text:=p->>'kind'; code text:=p->>'code'; home text:=p->>'homeEntity'; hsite text:=p->>'homeSite';
 rid uuid; digest text; previous hft_phase1.operation%ROWTYPE; target hft.employee%ROWTYPE;
 before_row jsonb; after_row jsonb; result jsonb; rows jsonb; now_at timestamptz:=clock_timestamp();
 expected bigint; binding text; person_key text; owner_access boolean; shared_access boolean; planning_access boolean; f text;
 selected_version text; identity_kind_input text; version_state_input text; parent_location text; name_input text;
BEGIN
 IF session_user<>'hft_r1_phase1_np_login' OR current_setting('session_replication_role')<>'origin'
 OR NOT EXISTS(SELECT 1 FROM pg_locks WHERE locktype='advisory' AND pid=pg_backend_pid() AND database=(SELECT oid FROM pg_database WHERE datname=current_database()) AND classid=1212568624::oid AND objid=77::oid AND objsubid=2 AND granted AND mode=CASE WHEN action IN('CONTEXT','LIST','RECONCILE','PLAN_DIRECTORY','PLAN_DETAIL','PLAN_SOURCE') THEN 'ShareLock' ELSE 'ExclusiveLock' END)
 OR jsonb_typeof(a) IS DISTINCT FROM 'object' OR jsonb_typeof(p) IS DISTINCT FROM 'object'
 OR (SELECT count(*) FROM jsonb_object_keys(a))<>9
 THEN RAISE EXCEPTION 'HF132_TRANSPORT_DENIED' USING ERRCODE='42501'; END IF;
 FOREACH f IN ARRAY ARRAY['legalEntityId','employeeId','subject','personId','siteId','employeeVersion','loginVersion','sessionId','expiresAt'] LOOP
  IF jsonb_typeof(a->f) IS DISTINCT FROM 'string' THEN RAISE EXCEPTION 'HF132_TRANSPORT_DENIED'; END IF;
 END LOOP;
 IF a->>'expiresAt'!~'^[0-9]{1,12}$' OR (a->>'expiresAt')::bigint<=extract(epoch FROM clock_timestamp())
 OR (a->>'expiresAt')::bigint>extract(epoch FROM clock_timestamp())+630
 OR a->>'employeeVersion'!~'^[1-9][0-9]{0,15}$' OR a->>'loginVersion'!~'^[1-9][0-9]{0,15}$'
 THEN RAISE EXCEPTION 'HF132_SESSION_EXPIRED' USING ERRCODE='42501'; END IF;
 IF action IN('CONTEXT','LIST','RECONCILE','PLAN_DIRECTORY','PLAN_DETAIL','PLAN_SOURCE') THEN
  IF current_setting('transaction_read_only')<>'on' OR current_setting('transaction_isolation')<>'repeatable read' THEN RAISE EXCEPTION 'HF132_READ_TRANSACTION_DENIED'; END IF;
  PERFORM pg_advisory_xact_lock_shared(1212568624,77);
 ELSE
  IF current_setting('transaction_read_only')<>'off' OR current_setting('transaction_isolation')<>'serializable' THEN RAISE EXCEPTION 'HF132_WRITE_TRANSACTION_DENIED'; END IF;
  PERFORM pg_advisory_xact_lock(1212568624,77);
 END IF;
 ctx:=hft_employee_login.employee_login_context_v1(e,emp,sub,person,(a->>'loginVersion')::bigint,(a->>'employeeVersion')::bigint);
 IF ctx->>'siteId' IS DISTINCT FROM site THEN RAISE EXCEPTION 'HF132_IDENTITY_DENIED' USING ERRCODE='42501'; END IF;
 IF action='CONTEXT' THEN
  IF (SELECT count(*) FROM jsonb_object_keys(p))<>1 THEN RAISE EXCEPTION 'HF132_INPUT_DENIED'; END IF;
  SELECT COALESCE(jsonb_agg(jsonb_build_object('legalEntityId',x.host_entity,'siteId',x.host_site,'warehouseId',x.host_warehouse,'role',x.ordinary_role) ORDER BY x.host_entity,x.host_site,x.host_warehouse),'[]'::jsonb)
  INTO rows FROM hft_phase1.host_assignment x JOIN hft.warehouse w ON (w.legal_entity_id,w.site_id,w.warehouse_id)=(x.host_entity,x.host_site,x.host_warehouse)
   JOIN hft.legal_entity le ON le.id=x.host_entity JOIN hft.site st ON (st.legal_entity_id,st.id)=(x.host_entity,x.host_site)
  WHERE x.home_entity=e AND x.employee_id=emp AND x.active AND w.active AND le.active AND st.active;
  RETURN jsonb_build_object('state','CONTEXT_VERIFIED','sharedScopes',rows);
 END IF;
 IF he IS NULL OR hs IS NULL OR hw IS NULL OR NOT EXISTS(SELECT 1 FROM hft_app_roles.scope_lock l
 JOIN hft.warehouse w ON (w.legal_entity_id,w.site_id,w.warehouse_id)=(l.legal_entity_id,l.site_id,l.warehouse_id)
 JOIN hft.site s ON (s.legal_entity_id,s.id)=(l.legal_entity_id,l.site_id) JOIN hft.legal_entity le ON le.id=l.legal_entity_id
 WHERE (l.legal_entity_id,l.site_id,l.warehouse_id)=(he,hs,hw) AND w.active AND s.active AND le.active)
 THEN RAISE EXCEPTION 'HF132_SCOPE_DENIED' USING ERRCODE='42501'; END IF;
 owner_access:=e=he AND site=hs AND EXISTS(
  SELECT 1 FROM jsonb_array_elements(ctx->'assignments') ass CROSS JOIN LATERAL jsonb_array_elements(ass->'periods') period
  WHERE ass->'scope'->>'legalEntityId'=he AND ass->'scope'->>'siteId'=hs AND ass->'scope'->>'warehouseId'=hw
  AND (period->>'from')::timestamptz<=now_at AND (period->>'to' IS NULL OR (period->>'to')::timestamptz>now_at)
  AND period->'roles' @> '["OWNER_ADMIN"]'::jsonb);
 shared_access:=EXISTS(SELECT 1 FROM hft_phase1.host_assignment x WHERE (x.home_entity,x.employee_id,x.host_entity,x.host_site,x.host_warehouse)=(e,emp,he,hs,hw) AND x.active);
 planning_access:= (e=he AND site=hs AND EXISTS(
  SELECT 1 FROM jsonb_array_elements(ctx->'assignments') ass CROSS JOIN LATERAL jsonb_array_elements(ass->'periods') period
  WHERE (ass->'scope'->>'legalEntityId',ass->'scope'->>'siteId',ass->'scope'->>'warehouseId')=(he,hs,hw)
  AND (period->>'from')::timestamptz<=now_at AND (period->>'to' IS NULL OR (period->>'to')::timestamptz>now_at)
  AND period->'roles' @> '["PLANNING_VIEWER"]'::jsonb))
 OR EXISTS(SELECT 1 FROM hft_phase1.host_assignment sh WHERE (sh.home_entity,sh.employee_id,sh.host_entity,sh.host_site,sh.host_warehouse)=(e,emp,he,hs,hw) AND sh.active AND sh.ordinary_role='PLANNING_VIEWER');
 IF NOT owner_access AND NOT (shared_access AND action='LIST' AND kind IN('ITEM','SUPPLIER','LOCATION')) AND NOT (planning_access AND action IN('PLAN_DIRECTORY','PLAN_DETAIL','PLAN_SOURCE')) THEN RAISE EXCEPTION 'HF132_ACCESS_DENIED' USING ERRCODE='42501'; END IF;
 IF action IN('PLAN_DIRECTORY','PLAN_DETAIL','PLAN_SOURCE') THEN RETURN hft_phase1.plan_read_v1(p,he,hs,hw,sub,emp,person); END IF;
 IF action='LIST' THEN
  IF (SELECT count(*) FROM jsonb_object_keys(p))<>7 OR p->>'query' IS NULL OR length(p->>'query')>80 OR p->>'after' IS NULL OR length(p->>'after')>128 THEN RAISE EXCEPTION 'HF132_INPUT_DENIED'; END IF;
  IF kind='EMPLOYEE' THEN
   SELECT COALESCE(jsonb_agg(to_jsonb(x) ORDER BY x."code"),'[]'::jsonb) INTO rows FROM (
    SELECT ee.employee_id AS code,ee.legal_entity_id AS "homeEntity",ee.site_id AS "homeSite",ee.full_name AS "fullName",ee.department,ee.designation,ee.active,ee.version::text AS version,r.email,
     COALESCE(r.google_subject IS NOT NULL,false) AS bound,sh.ordinary_role AS "sharedRole",sh.revision::text AS "sharedRevision",sh.active AS "sharedActive"
    FROM hft.employee ee LEFT JOIN hft_employee_login.employee_login_registration r USING(legal_entity_id,employee_id)
    LEFT JOIN hft_phase1.host_assignment sh ON (sh.home_entity,sh.employee_id,sh.host_entity,sh.host_site,sh.host_warehouse)=(ee.legal_entity_id,ee.employee_id,he,hs,hw)
    WHERE ((ee.legal_entity_id=he AND ee.site_id=hs) OR sh.employee_id IS NOT NULL)
    AND (ee.employee_id COLLATE "C")>p->>'after' AND (position(lower(p->>'query') IN lower(ee.employee_id))>0 OR position(lower(p->>'query') IN lower(ee.full_name))>0)
    ORDER BY ee.employee_id COLLATE "C" LIMIT 101) x;
  ELSIF kind='ITEM' THEN
   SELECT COALESCE(jsonb_agg(to_jsonb(x) ORDER BY x.code COLLATE "C"),'[]'::jsonb) INTO rows FROM (
    SELECT i.item_code AS code,i.description,i.uom,i.control_type AS tracking,i.active,i.version::text AS version,
     (SELECT coalesce(jsonb_agg(to_jsonb(v) ORDER BY v.version_code),'[]'::jsonb) FROM hft.item_version_catalog v WHERE (v.legal_entity_id,v.item_code)=(i.legal_entity_id,i.item_code)) AS versions
    FROM hft.item i WHERE i.legal_entity_id=he
    AND item_code COLLATE "C">p->>'after' AND (position(lower(p->>'query') IN lower(item_code))>0 OR position(lower(p->>'query') IN lower(coalesce(description,'')))>0)
    ORDER BY item_code COLLATE "C" LIMIT 101) x;
  ELSIF kind='LOCATION' THEN
   SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.code COLLATE "C"),'[]'::jsonb) INTO rows FROM (
    SELECT l.location_id AS code,coalesce(l.display_name,l.location_id) AS "displayName",coalesce(l.parent_location_id,'') AS "parentLocation",l.active,l.version::text AS version,
    NOT EXISTS(SELECT 1 FROM hft.location c WHERE (c.legal_entity_id,c.warehouse_id,c.parent_location_id)=(l.legal_entity_id,l.warehouse_id,l.location_id)) AS leaf
    FROM hft.location l WHERE (l.legal_entity_id,l.warehouse_id)=(he,hw) AND l.location_id COLLATE "C">p->>'after'
    AND (position(lower(p->>'query') IN lower(l.location_id||' '||coalesce(l.display_name,'')))>0)
    ORDER BY l.location_id COLLATE "C" LIMIT 101) x;
  ELSIF kind='WAREHOUSE' THEN
   SELECT coalesce(jsonb_agg(to_jsonb(x)),'[]'::jsonb) INTO rows FROM (
    SELECT w.warehouse_id AS code,w.name AS "displayName",w.active,w.version::text AS version
    FROM hft.warehouse w WHERE (w.legal_entity_id,w.site_id,w.warehouse_id)=(he,hs,hw) AND w.warehouse_id COLLATE "C">p->>'after'
    AND position(lower(p->>'query') IN lower(w.warehouse_id||' '||w.name))>0) x;
  ELSIF kind='SUPPLIER' THEN
   SELECT COALESCE(jsonb_agg(to_jsonb(x) ORDER BY x.code COLLATE "C"),'[]'::jsonb) INTO rows FROM (
    SELECT supplier_id AS code,legal_name AS "legalName",active,version::text AS version FROM hft.supplier WHERE legal_entity_id=he
    AND supplier_id COLLATE "C">p->>'after' AND (position(lower(p->>'query') IN lower(supplier_id))>0 OR position(lower(p->>'query') IN lower(legal_name))>0)
    ORDER BY supplier_id COLLATE "C" LIMIT 101) x;
  ELSE RAISE EXCEPTION 'HF132_KIND_DENIED'; END IF;
  RETURN jsonb_build_object('state','LIST_VERIFIED','kind',kind,'rows',rows);
 END IF;
 IF action='RECONCILE' THEN
  IF (SELECT count(*) FROM jsonb_object_keys(p))<>5 THEN RAISE EXCEPTION 'HF132_INPUT_DENIED'; END IF;
  SELECT * INTO previous FROM hft_phase1.operation o WHERE o.request_id=(p->>'requestId')::uuid AND o.actor_subject=sub AND (o.host_entity,o.host_site,o.host_warehouse)=(he,hs,hw);
  IF NOT FOUND THEN RETURN jsonb_build_object('state','NOT_FOUND'); END IF;
  RETURN previous.result;
 END IF;
 IF action NOT IN('CREATE','EDIT','DEACTIVATE','CREATE_SHARED','SHARE_ROLE','REVOKE_SHARED','CREATE_VERSION','ACTIVATE_VERSION','RETIRE_VERSION','LOCATION_MOVE','LOCATION_DEACTIVATE','LOCATION_REACTIVATE','DRONE_CREATE','DRONE_EDIT','BOM_CREATE','BOM_REVISE','BOM_ACTIVATE') OR p->>'requestId' IS NULL
 OR p->>'expectedVersion' IS NULL OR p->>'expectedVersion'!~'^(0|[1-9][0-9]{0,15})$'
 OR code IS NULL OR code!~'^[A-Za-z0-9][A-Za-z0-9._:-]{1,127}$'
 THEN RAISE EXCEPTION 'HF132_INPUT_DENIED'; END IF;
 rid:=(p->>'requestId')::uuid;expected:=(p->>'expectedVersion')::bigint;
 digest:=encode(sha256(convert_to(p::text,'UTF8')),'hex');
 SELECT * INTO previous FROM hft_phase1.operation o WHERE o.request_id=rid;
 IF FOUND THEN
  IF previous.actor_subject<>sub OR previous.payload_sha256<>digest OR (previous.host_entity,previous.host_site,previous.host_warehouse)<>(he,hs,hw) THEN RAISE EXCEPTION 'HF132_REQUEST_CONFLICT' USING ERRCODE='23505'; END IF;
  RETURN previous.result;
 END IF;
 IF kind='EMPLOYEE' THEN
  IF action IN('CREATE','CREATE_SHARED') THEN
   IF expected<>0 OR code=emp OR EXISTS(SELECT 1 FROM hft.employee ee WHERE ee.employee_id=code) THEN RAISE EXCEPTION 'HF132_EMPLOYEE_DUPLICATE' USING ERRCODE='23505'; END IF;
   FOREACH f IN ARRAY ARRAY['fullName','department','designation','email'] LOOP
    IF jsonb_typeof(p->f) IS DISTINCT FROM 'string' OR length(btrim(p->>f)) NOT BETWEEN 1 AND 254 OR p->>f~'[[:cntrl:]]' THEN RAISE EXCEPTION 'HF132_INPUT_DENIED'; END IF;
   END LOOP;
   IF p->>'email'<>lower(btrim(p->>'email')) OR p->>'email'!~'^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$' THEN RAISE EXCEPTION 'HF132_EMAIL_DENIED'; END IF;
   IF action='CREATE' THEN home:=he;hsite:=hs;
   ELSE
    IF home IS NULL OR hsite IS NULL OR home=he OR p->>'ordinaryRole' IS NULL OR p->>'ordinaryRole' NOT IN('STORES_OPERATOR','STORES_IN_CHARGE','VIEWER','PROCUREMENT','QC_INSPECTOR','INVENTORY_AUDITOR','PLANNING_VIEWER') THEN RAISE EXCEPTION 'HF132_SHARED_ROLE_DENIED' USING ERRCODE='42501'; END IF;
    -- The administrative site is explicitly not a physical worksite.
    IF home!~'^[A-Z0-9][A-Z0-9._-]{1,63}$' OR jsonb_typeof(p->'homeLegalName') IS DISTINCT FROM 'string' OR length(btrim(p->>'homeLegalName')) NOT BETWEEN 1 AND 254 OR p->>'homeLegalName'~'[[:cntrl:]]' THEN RAISE EXCEPTION 'HF132_INPUT_DENIED'; END IF;
    IF NOT EXISTS(SELECT 1 FROM hft.legal_entity le WHERE le.id=home) THEN
     IF hsite<>'EMPLOYMENT-ADMIN' THEN RAISE EXCEPTION 'HF132_HOME_EMPLOYER_SITE_REQUIRED'; END IF;
     INSERT INTO hft.legal_entity(id,name) VALUES(home,btrim(p->>'homeLegalName'));
    END IF;
    IF NOT EXISTS(SELECT 1 FROM hft.legal_entity le WHERE le.id=home AND le.active AND le.name=btrim(p->>'homeLegalName')) THEN RAISE EXCEPTION 'HF132_HOME_EMPLOYER_SITE_REQUIRED'; END IF;
    IF NOT EXISTS(SELECT 1 FROM hft.site st WHERE st.legal_entity_id=home AND st.id=hsite) THEN
     IF hsite<>'EMPLOYMENT-ADMIN' OR EXISTS(SELECT 1 FROM hft.site st WHERE st.legal_entity_id=home) THEN RAISE EXCEPTION 'HF132_HOME_EMPLOYER_SITE_REQUIRED'; END IF;
     INSERT INTO hft.site(legal_entity_id,id,name,active) VALUES(home,hsite,'Employment administration (no physical worksite assigned)',true);
    END IF;
    IF NOT EXISTS(SELECT 1 FROM hft.site st WHERE st.legal_entity_id=home AND st.id=hsite AND st.active) THEN RAISE EXCEPTION 'HF132_HOME_EMPLOYER_SITE_REQUIRED'; END IF;
   END IF;
   IF EXISTS(SELECT 1 FROM hft_employee_login.employee_login_registration r WHERE r.email=p->>'email') THEN RAISE EXCEPTION 'HF132_EMAIL_DUPLICATE' USING ERRCODE='23505'; END IF;
   binding:='EMP-'||gen_random_uuid()::text;person_key:='PERSON-'||gen_random_uuid()::text;
   INSERT INTO hft.employee(legal_entity_id,employee_id,site_id,full_name,department,designation,active) VALUES(home,code,hsite,btrim(p->>'fullName'),btrim(p->>'department'),btrim(p->>'designation'),true) RETURNING * INTO target;
   INSERT INTO hft_app_roles.identity_binding(subject,legal_entity_id,employee_id,person_id,active) VALUES(binding,home,code,person_key,true);
   INSERT INTO hft_employee_login.employee_login_registration(legal_entity_id,employee_id,subject,person_id,email) VALUES(home,code,binding,person_key,p->>'email');
   INSERT INTO hft_employee_login.employee_login_event(legal_entity_id,employee_id,version,action,actor_subject,reason,new_email) VALUES(home,code,1,'REGISTER',sub,'Owner Admin employee creation',p->>'email');
   IF action='CREATE_SHARED' THEN
    INSERT INTO hft_phase1.host_assignment VALUES(home,code,he,hs,hw,p->>'ordinaryRole',1,true);
   END IF;
  ELSIF action IN('SHARE_ROLE','REVOKE_SHARED') THEN
   IF home IS NULL OR home=he OR code=emp THEN RAISE EXCEPTION 'HF132_SHARED_ROLE_DENIED' USING ERRCODE='42501'; END IF;
   SELECT to_jsonb(sh) INTO before_row FROM hft_phase1.host_assignment sh WHERE (sh.home_entity,sh.employee_id,sh.host_entity,sh.host_site,sh.host_warehouse)=(home,code,he,hs,hw);
   IF (before_row IS NULL AND (expected<>0 OR action<>'SHARE_ROLE')) OR (before_row IS NOT NULL AND (before_row->>'revision')::bigint<>expected) THEN RAISE EXCEPTION 'HF132_REVISION_CONFLICT' USING ERRCODE='23505'; END IF;
   IF action='SHARE_ROLE' THEN
    IF p->>'ordinaryRole' IS NULL OR p->>'ordinaryRole' NOT IN('STORES_OPERATOR','STORES_IN_CHARGE','VIEWER','PROCUREMENT','QC_INSPECTOR','INVENTORY_AUDITOR','PLANNING_VIEWER') OR NOT EXISTS(SELECT 1 FROM hft.employee ee WHERE ee.legal_entity_id=home AND ee.employee_id=code AND ee.active) THEN RAISE EXCEPTION 'HF132_SHARED_ROLE_DENIED' USING ERRCODE='42501'; END IF;
    IF before_row IS NULL THEN
     IF NOT EXISTS(SELECT 1 FROM hft_employee_login.employee_login_registration r WHERE r.legal_entity_id=home AND r.employee_id=code) THEN RAISE EXCEPTION 'HF132_SHARED_IDENTITY_REQUIRED' USING ERRCODE='42501'; END IF;
     INSERT INTO hft_phase1.host_assignment VALUES(home,code,he,hs,hw,p->>'ordinaryRole',1,true) RETURNING to_jsonb(host_assignment) INTO after_row;
    ELSE
     UPDATE hft_phase1.host_assignment sh SET ordinary_role=p->>'ordinaryRole',active=true,revision=revision+1 WHERE (sh.home_entity,sh.employee_id,sh.host_entity,sh.host_site,sh.host_warehouse)=(home,code,he,hs,hw) RETURNING to_jsonb(sh) INTO after_row;
    END IF;
   ELSE
    UPDATE hft_phase1.host_assignment sh SET active=false,revision=revision+1 WHERE (sh.home_entity,sh.employee_id,sh.host_entity,sh.host_site,sh.host_warehouse)=(home,code,he,hs,hw) AND active RETURNING to_jsonb(sh) INTO after_row;
    IF after_row IS NULL THEN RAISE EXCEPTION 'HF132_REVISION_CONFLICT' USING ERRCODE='23505'; END IF;
   END IF;
  ELSE
   -- Host admin cannot edit another company's employment, or their own/admin account.
   IF code=emp OR action NOT IN('EDIT','DEACTIVATE') THEN RAISE EXCEPTION 'HF132_EMPLOYEE_ACCESS_DENIED' USING ERRCODE='42501'; END IF;
   SELECT * INTO target FROM hft.employee ee WHERE ee.legal_entity_id=he AND ee.employee_id=code AND ee.site_id=hs AND ee.active AND ee.version=expected;
   IF NOT FOUND THEN RAISE EXCEPTION 'HF132_REVISION_CONFLICT' USING ERRCODE='23505'; END IF;
   IF EXISTS(SELECT 1 FROM hft_app_roles.assignment x CROSS JOIN LATERAL jsonb_array_elements(x.snapshot->'periods') per WHERE x.legal_entity_id=he AND x.employee_id=code AND (per->>'to' IS NULL OR (per->>'to')::timestamptz>now_at) AND per->'roles' ?| ARRAY['OWNER_ADMIN','ROLE_ADMINISTRATOR']) THEN RAISE EXCEPTION 'HF132_PRIVILEGED_EMPLOYEE_DENIED' USING ERRCODE='42501'; END IF;
   before_row:=to_jsonb(target);
   IF action='EDIT' THEN
    FOREACH f IN ARRAY ARRAY['fullName','department','designation'] LOOP
     IF jsonb_typeof(p->f) IS DISTINCT FROM 'string' OR length(btrim(p->>f)) NOT BETWEEN 1 AND 254 OR p->>f~'[[:cntrl:]]' THEN RAISE EXCEPTION 'HF132_INPUT_DENIED'; END IF;
    END LOOP;
    UPDATE hft.employee SET full_name=btrim(p->>'fullName'),department=btrim(p->>'department'),designation=btrim(p->>'designation'),version=version+1,updated_at=clock_timestamp()
    WHERE legal_entity_id=he AND employee_id=code AND version=expected RETURNING * INTO target;
   ELSE
    IF EXISTS(SELECT 1 FROM hft.employee_custody c WHERE c.custody_employee_entity_id=he AND c.employee_id=code AND c.issued_micro>c.returned_micro) THEN RAISE EXCEPTION 'HF132_OPEN_CUSTODY_DENIED'; END IF;
    UPDATE hft.employee SET active=false,version=version+1,updated_at=clock_timestamp() WHERE legal_entity_id=he AND employee_id=code AND version=expected RETURNING * INTO target;
   END IF;
  END IF;
  IF action NOT IN('SHARE_ROLE','REVOKE_SHARED') THEN
   after_row:=jsonb_build_object('legalEntityId',target.legal_entity_id,'employeeId',target.employee_id,'siteId',target.site_id,'fullName',target.full_name,'department',target.department,'designation',target.designation,'active',target.active,'version',target.version::text);
   INSERT INTO hft.employee_revision(legal_entity_id,employee_id,version,snapshot,actor_subject) VALUES(target.legal_entity_id,target.employee_id,target.version,after_row,sub);
  END IF;
 ELSIF kind='PLANNING' AND action IN('DRONE_CREATE','DRONE_EDIT','BOM_CREATE','BOM_REVISE','BOM_ACTIVATE') THEN
  after_row:=hft_phase1.plan_write_v1(p,he,hs,hw,sub,emp,person,rid);
 ELSIF kind='ITEM' AND action IN('CREATE_VERSION','ACTIVATE_VERSION','RETIRE_VERSION') THEN
  selected_version:=p->>'productVersion';
  IF selected_version IS NULL OR selected_version!~'^[A-Z0-9][A-Z0-9._-]{0,63}$'
  OR NOT EXISTS(SELECT 1 FROM hft.item i WHERE (i.legal_entity_id,i.item_code)=(he,code) AND i.active AND i.version=expected)
  THEN RAISE EXCEPTION 'HF138_ITEM_VERSION_DENIED' USING ERRCODE='23505'; END IF;
  IF action='CREATE_VERSION' THEN
   identity_kind_input:=p->>'identityKind';version_state_input:=p->>'versionState';
   IF identity_kind_input IS NULL OR identity_kind_input NOT IN('STOCK','STOCK_REVISION')
    OR (identity_kind_input='STOCK') IS DISTINCT FROM (selected_version='STOCK')
    OR version_state_input IS NULL OR version_state_input NOT IN('DRAFT','ACTIVE')
   THEN RAISE EXCEPTION 'HF132_INPUT_DENIED'; END IF;
   IF (SELECT count(*) FROM hft.item_version_catalog WHERE legal_entity_id=he AND item_code=code)>=100 THEN RAISE EXCEPTION 'HF138_VERSION_LIMIT'; END IF;
   INSERT INTO hft.item_version_catalog(legal_entity_id,item_code,version_code,state,created_by,identity_kind,phase1_creation_request_id,phase1_state_request_id)
   VALUES(he,code,selected_version,version_state_input,sub,identity_kind_input,rid,rid) RETURNING to_jsonb(item_version_catalog) INTO after_row;
  ELSE
   SELECT to_jsonb(v) INTO before_row FROM hft.item_version_catalog v WHERE (v.legal_entity_id,v.item_code,v.version_code)=(he,code,selected_version) AND v.identity_kind IN('STOCK','STOCK_REVISION') AND v.state=(CASE WHEN action='RETIRE_VERSION' THEN 'ACTIVE' ELSE 'DRAFT' END);
   IF NOT FOUND THEN RAISE EXCEPTION 'HF138_ITEM_VERSION_DENIED' USING ERRCODE='23505'; END IF;
   UPDATE hft.item_version_catalog SET state=CASE WHEN action='RETIRE_VERSION' THEN 'RETIRED' ELSE 'ACTIVE' END,phase1_state_request_id=rid WHERE (legal_entity_id,item_code,version_code)=(he,code,selected_version) AND state=(CASE WHEN action='RETIRE_VERSION' THEN 'ACTIVE' ELSE 'DRAFT' END)
   RETURNING to_jsonb(item_version_catalog) INTO after_row;
  END IF;
 ELSIF kind='LOCATION' AND action IN('LOCATION_MOVE','LOCATION_DEACTIVATE','LOCATION_REACTIVATE') THEN
  SELECT to_jsonb(l) INTO before_row FROM hft.location l WHERE (l.legal_entity_id,l.warehouse_id,l.location_id)=(he,hw,code) AND l.version=expected;
  IF NOT FOUND OR (action='LOCATION_REACTIVATE') IS DISTINCT FROM (before_row->>'active'='false') THEN RAISE EXCEPTION 'HF132_REVISION_CONFLICT' USING ERRCODE='23505'; END IF;
  IF action='LOCATION_MOVE' THEN
   IF p->>'parentLocation' IS NULL THEN RAISE EXCEPTION 'HF132_INPUT_DENIED'; END IF;
   parent_location:=nullif(p->>'parentLocation','');
   IF parent_location IS NOT DISTINCT FROM before_row->>'parent_location_id' THEN RAISE EXCEPTION 'HF141_LOCATION_PARENT_DENIED'; END IF;
   PERFORM hft_phase1.assert_location_unused_v1(he,hw,code);
   PERFORM hft_phase1.assert_location_parent_v1(he,hw,code,parent_location);
   UPDATE hft.location SET parent_location_id=parent_location,version=version+1 WHERE (legal_entity_id,warehouse_id,location_id)=(he,hw,code) AND version=expected RETURNING to_jsonb(location) INTO after_row;
  ELSIF action='LOCATION_DEACTIVATE' THEN
   PERFORM hft_phase1.assert_location_unused_v1(he,hw,code);
   IF EXISTS(SELECT 1 FROM hft.location l WHERE (l.legal_entity_id,l.warehouse_id,l.parent_location_id)=(he,hw,code) AND l.active) THEN RAISE EXCEPTION 'HF141_LOCATION_CHILDREN_DENIED'; END IF;
   UPDATE hft.location SET active=false,version=version+1 WHERE (legal_entity_id,warehouse_id,location_id)=(he,hw,code) AND version=expected RETURNING to_jsonb(location) INTO after_row;
  ELSE
   PERFORM hft_phase1.assert_location_parent_v1(he,hw,code,before_row->>'parent_location_id');
   UPDATE hft.location SET active=true,version=version+1 WHERE (legal_entity_id,warehouse_id,location_id)=(he,hw,code) AND version=expected RETURNING to_jsonb(location) INTO after_row;
  END IF;
 ELSIF kind='LOCATION' AND action IN('CREATE','EDIT') THEN
  name_input:=p->>'displayName';
  IF name_input IS NULL OR length(btrim(name_input)) NOT BETWEEN 1 AND 240 OR name_input~'[[:cntrl:]]' THEN RAISE EXCEPTION 'HF132_INPUT_DENIED'; END IF;
  IF action='CREATE' THEN
   parent_location:=nullif(p->>'parentLocation','');
   IF expected<>0 OR p->>'parentLocation' IS NULL OR parent_location=code OR (parent_location IS NOT NULL AND (
    NOT EXISTS(SELECT 1 FROM hft.location WHERE (legal_entity_id,warehouse_id,location_id)=(he,hw,parent_location) AND active)
    OR EXISTS(SELECT 1 FROM hft.stock_account WHERE (legal_entity_id,warehouse_id,location_key)=(he,hw,parent_location))
   )) THEN RAISE EXCEPTION 'HF138_LOCATION_PARENT_DENIED'; END IF;
   PERFORM hft_phase1.assert_location_parent_v1(he,hw,code,parent_location);
   INSERT INTO hft.location(legal_entity_id,warehouse_id,location_id,parent_location_id,display_name)
    VALUES(he,hw,code,parent_location,btrim(name_input)) RETURNING to_jsonb(location) INTO after_row;
  ELSE
   SELECT to_jsonb(l) INTO before_row FROM hft.location l WHERE (l.legal_entity_id,l.warehouse_id,l.location_id)=(he,hw,code) AND l.version=expected AND l.active;
   IF NOT FOUND THEN RAISE EXCEPTION 'HF132_REVISION_CONFLICT' USING ERRCODE='23505'; END IF;
   UPDATE hft.location SET display_name=btrim(name_input),version=version+1 WHERE (legal_entity_id,warehouse_id,location_id)=(he,hw,code) AND version=expected
   RETURNING to_jsonb(location) INTO after_row;
  END IF;
 ELSIF kind='WAREHOUSE' AND action='CREATE' THEN
  after_row:=hft_phase1.create_warehouse_v1(a,p,rid);
 ELSIF kind='WAREHOUSE' AND action='EDIT' THEN
  name_input:=p->>'displayName';
  IF code<>hw OR name_input IS NULL OR length(btrim(name_input)) NOT BETWEEN 1 AND 240 OR name_input~'[[:cntrl:]]' THEN RAISE EXCEPTION 'HF132_INPUT_DENIED'; END IF;
  SELECT to_jsonb(w) INTO before_row FROM hft.warehouse w WHERE (w.legal_entity_id,w.site_id,w.warehouse_id)=(he,hs,hw) AND w.version=expected AND w.active;
  IF NOT FOUND THEN RAISE EXCEPTION 'HF132_REVISION_CONFLICT' USING ERRCODE='23505'; END IF;
  UPDATE hft.warehouse SET name=btrim(name_input),version=version+1 WHERE (legal_entity_id,site_id,warehouse_id)=(he,hs,hw) AND version=expected RETURNING to_jsonb(warehouse) INTO after_row;
 ELSIF kind='ITEM' AND action IN('CREATE','EDIT') THEN
  IF jsonb_typeof(p->'description') IS DISTINCT FROM 'string' OR length(btrim(p->>'description')) NOT BETWEEN 1 AND 500 OR p->>'description'~'[[:cntrl:]]' THEN RAISE EXCEPTION 'HF132_INPUT_DENIED'; END IF;
  IF action='CREATE' THEN
   IF expected<>0 OR jsonb_typeof(p->'uom') IS DISTINCT FROM 'string' OR length(p->>'uom') NOT BETWEEN 1 AND 40 OR p->>'uom'<>btrim(p->>'uom') OR p->>'uom'~'[[:cntrl:]]' OR p->>'tracking' IS NULL OR p->>'tracking' NOT IN('NONE','BATCH','SERIAL','BATCH_SERIAL') THEN RAISE EXCEPTION 'HF132_INPUT_DENIED'; END IF;
   INSERT INTO hft.item(legal_entity_id,item_code,description,uom,control_type) VALUES(he,code,btrim(p->>'description'),p->>'uom',p->>'tracking') RETURNING to_jsonb(item) INTO after_row;
  ELSE
   SELECT to_jsonb(i) INTO before_row FROM hft.item i WHERE i.legal_entity_id=he AND i.item_code=code AND i.version=expected AND i.active;
   IF NOT FOUND THEN RAISE EXCEPTION 'HF132_REVISION_CONFLICT' USING ERRCODE='23505'; END IF;
   UPDATE hft.item SET description=btrim(p->>'description'),version=version+1 WHERE legal_entity_id=he AND item_code=code AND version=expected RETURNING to_jsonb(item) INTO after_row;
  END IF;
 ELSIF kind='SUPPLIER' AND action IN('CREATE','EDIT') THEN
  IF jsonb_typeof(p->'legalName') IS DISTINCT FROM 'string' OR length(btrim(p->>'legalName')) NOT BETWEEN 1 AND 500 OR p->>'legalName'~'[[:cntrl:]]' THEN RAISE EXCEPTION 'HF132_INPUT_DENIED'; END IF;
  IF action='CREATE' THEN
   IF expected<>0 THEN RAISE EXCEPTION 'HF132_REVISION_CONFLICT' USING ERRCODE='23505'; END IF;
   INSERT INTO hft.supplier(legal_entity_id,supplier_id,legal_name) VALUES(he,code,btrim(p->>'legalName')) RETURNING to_jsonb(supplier) INTO after_row;
  ELSE
   SELECT to_jsonb(s) INTO before_row FROM hft.supplier s WHERE s.legal_entity_id=he AND s.supplier_id=code AND s.version=expected AND s.active;
   IF NOT FOUND THEN RAISE EXCEPTION 'HF132_REVISION_CONFLICT' USING ERRCODE='23505'; END IF;
   UPDATE hft.supplier SET legal_name=btrim(p->>'legalName'),version=version+1 WHERE legal_entity_id=he AND supplier_id=code AND version=expected RETURNING to_jsonb(supplier) INTO after_row;
  END IF;
 ELSE RAISE EXCEPTION 'HF132_ACTION_DENIED' USING ERRCODE='42501'; END IF;
 IF after_row IS NULL THEN RAISE EXCEPTION 'HF132_WRITE_NOT_APPLIED'; END IF;
 result:=jsonb_build_object('state','COMMITTED','requestId',rid::text,'kind',kind,'action',action,'code',code,'before',before_row,'after',after_row);
 IF action='CREATE_SHARED' THEN result:=result||jsonb_build_object('sharedAssignment',(SELECT to_jsonb(sh) FROM hft_phase1.host_assignment sh WHERE (sh.home_entity,sh.employee_id,sh.host_entity,sh.host_site,sh.host_warehouse)=(home,code,he,hs,hw))); END IF;
 INSERT INTO hft_phase1.operation(request_id,actor_subject,host_entity,host_site,host_warehouse,payload_sha256,result) VALUES(rid,sub,he,hs,hw,digest,result);
 SET CONSTRAINTS ALL IMMEDIATE;
 RETURN result;
END $phase1$;

RESET ROLE;

SET LOCAL ROLE hft_r1_qr_media_owner;

CREATE OR REPLACE FUNCTION hft_qr_media.canonical_identity_v1(e text,s text,w text,k text,v jsonb)
 RETURNS jsonb LANGUAGE plpgsql STABLE SET search_path=pg_catalog,pg_temp AS $fn$
DECLARE result jsonb; item text; ver text; obj text; tr text; serial_batch text;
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
   IF result->>'controlType' NOT IN('SERIAL','BATCH_SERIAL') OR tr IS NULL OR tr='' OR NOT EXISTS(SELECT 1 FROM pg_attribute WHERE attrelid='hft.serial_registry'::regclass AND attname='product_version_code' AND NOT attisdropped) THEN RAISE EXCEPTION 'HF102_VERSIONED_TRACEABILITY_NOT_ADMITTED'; END IF;
   SELECT x.batch_no INTO serial_batch FROM hft.serial_registry x WHERE x.legal_entity_id=e AND x.warehouse_id=w AND x.item_code=item AND x.product_version_code=ver AND x.serial_no=tr;
   IF NOT FOUND OR ((result->>'controlType'='BATCH_SERIAL') IS DISTINCT FROM (serial_batch<>'')) THEN RAISE EXCEPTION 'HF102_CANONICAL_IDENTITY_UNAVAILABLE'; END IF;
   result:=result||jsonb_build_object('serialNo',tr);
   IF result->>'controlType'='BATCH_SERIAL' THEN result:=result||jsonb_build_object('batchNo',serial_batch); END IF;
  ELSIF k='BATCH' THEN
   tr:=v->>'batchNo';
   IF result->>'controlType' NOT IN('BATCH','BATCH_SERIAL') OR tr IS NULL OR tr='' OR NOT EXISTS(SELECT 1 FROM pg_attribute WHERE attrelid='hft.stock_account'::regclass AND attname='product_version_code' AND NOT attisdropped) THEN RAISE EXCEPTION 'HF102_VERSIONED_TRACEABILITY_NOT_ADMITTED'; END IF;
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

RESET ROLE;

SET LOCAL ROLE hft_r1_phase1_inventory_owner;

DO $readback$
DECLARE row_data record;
BEGIN
 FOR row_data IN SELECT legal_entity_id,item_code,serial_no FROM hft.serial_registry LOOP
  PERFORM hft_phase1_inventory.assert_serial_state_v1(row_data.legal_entity_id,row_data.item_code,row_data.serial_no);
 END LOOP;
END $readback$;

RESET ROLE;

REVOKE hft_engineering,hft_r1_phase1_owner,hft_r1_phase1_inventory_owner,hft_r1_qr_media_owner FROM hft_r1_retained_masters_np077_owner GRANTED BY CURRENT_USER;

DO $provider_postflight$ BEGIN IF current_user<>session_user OR EXISTS(SELECT 1 FROM pg_roles r WHERE r.rolname IN('hft_engineering','hft_r1_phase1_owner','hft_r1_phase1_inventory_owner','hft_r1_qr_media_owner') AND (pg_has_role(session_user,r.oid,'SET') OR pg_has_role(session_user,r.oid,'USAGE')))
OR (SELECT count(*) FROM pg_roles r WHERE r.rolname IN('hft_r1_phase1_np_login','hft_r1_phase1_inventory_np_login','hft_r1_qr_media_np_login') AND NOT(rolinherit OR rolsuper OR rolcreaterole OR rolcreatedb OR rolreplication OR rolbypassrls))<>3
OR EXISTS(SELECT 1 FROM pg_class c JOIN pg_namespace z ON z.oid=c.relnamespace CROSS JOIN (VALUES ('hft_r1_phase1_np_login'),('hft_r1_phase1_inventory_np_login'),('hft_r1_qr_media_np_login')) s(role_name) WHERE left(z.nspname,3)<>'pg_' AND z.nspname<>'information_schema' AND ((c.relkind IN('r','p','v','m','f') AND (has_table_privilege(s.role_name::name,c.oid,'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER,MAINTAIN') OR has_any_column_privilege(s.role_name::name,c.oid,'SELECT,INSERT,UPDATE,REFERENCES'))) OR (c.relkind='S' AND has_sequence_privilege(s.role_name::name,c.oid,'SELECT,USAGE,UPDATE'))))
OR (SELECT count(*) FROM (VALUES ('hft_phase1','dispatch_v1','jsonb, jsonb','c1dcc9a86563879ff2a1f8a80e4aae4064bfc2f2b17cdbd2edb2e2096e04ae90','hft_r1_phase1_owner',true,true,'v'),
('hft_phase1','stock_version_transition_v1','','4e4c40a9767e49b6c36f42df450532048c607f689b8034e0760c74b307eb405f','hft_r1_phase1_owner',false,true,'v'),
('hft_phase1','stock_version_audit_v1','','ac43b211f4806ccf2b1e97b6beb8f18651552df91fc5178b691aa9fcb335da23','hft_r1_phase1_owner',false,true,'v'),
('hft_phase1','plan_write_v1','jsonb, text, text, text, text, text, text, uuid','3129b17cc467b9cbeda67874597d9f593a9066d445264a29be40bd2380466889','hft_r1_phase1_owner',false,true,'v'),
('hft_phase1','plan_read_v1','jsonb, text, text, text, text, text, text','1160f3f83b8c125258890d8d3093751dae4c364fad8e5f09f3f9608cd3922373','hft_r1_phase1_owner',false,true,'v'),
('hft','planning_draft_write_v1','text, text, text, text, text, text, uuid, text, text, jsonb','dff722d9ba473cffb27e82b0b7e378fd5b0254e2b84a5332d9f2c3d8e1336c23','hft_engineering',false,true,'v'),
('hft','planning_requirements_read_v1','text, text, text, text, text, text, uuid','75ecc9d2f383855faa0b69fb7de17a4e348db2266bc2d34cd4cb74c465e2da0d','hft_engineering',false,true,'v'),
('hft_phase1','role_event_canonical_v1','jsonb','e8a5dca6aa0d53428acf00bf1cc4f256793b06f52037eda61b3469dbb370141a','hft_r1_phase1_owner',false,true,'v'),
('hft_phase1','create_warehouse_v1','jsonb, jsonb, uuid','bde35c8874a849821eac8a3b5dee564454c7b20dd95d1350f7a162fae6a4f01a','hft_r1_phase1_owner',false,true,'v'),
('hft_phase1','assert_version_retirable_v1','text, text, text','fc673531007ba74e8da5296b30a5ca03a8488b65537114db183951a3ddd8017b','hft_r1_phase1_owner',false,true,'v'),
('hft_phase1','assert_location_parent_v1','text, text, text, text','242bd00af66a3668432af309febff34d5fcf42fc9f980c4b648b460e8bfba8af','hft_r1_phase1_owner',false,true,'v'),
('hft_phase1','assert_location_unused_v1','text, text, text','65b2c1a1ac4921b56fd4f835430d8d18c712c6a125731d11dd6797058f6bb93f','hft_r1_phase1_owner',false,true,'v'),
('hft_phase1','deny_audit_change_v1','','b1f08032edee397e72ef0ab6e86401464eac150293772b0b4b3206eeb3b41223','hft_r1_phase1_owner',false,true,'v'),
('hft_employee_login','employee_login_context_v1','text, text, text, text, bigint, bigint','60f09abd2701c1dda282ff648a0fe8cd7cf0a58d241a6c02022238bcdebf5d29','hft_r1_employee_login_owner',true,true,'v'),
('hft_phase1_inventory','dispatch_v1','jsonb, jsonb','470cb1069c2fe5ea850014fb0870f4b083d6a2617fb73da209771bd496f99adf','hft_r1_phase1_inventory_owner',true,true,'v'),
('hft_phase1_inventory','assert_seal_v1','uuid','06dc7f46d96e096756294a667b8eac4ef207806be083d211bcbd5281d8c2da87','hft_r1_phase1_inventory_owner',false,true,'v'),
('hft_phase1_inventory','assert_account_version_v1','','3a21dce5e1bb9eebe272531e8a046443f268f397b289814b549dbb715fd0966a','hft_r1_phase1_inventory_owner',false,true,'v'),
('hft_phase1_inventory','assert_leaf_v1','text, text, text','e7cf38d128d298a29b6365be65a57d8e6fc0608975322a9bc819e46058beb117','hft_r1_phase1_inventory_owner',false,true,'v'),
('hft_phase1_inventory','freeze_opening_source_v1','','04538e48d5cceacb10868bdb709b2b224eb31a026689713dd081387ddbbd7bc8','hft_r1_phase1_inventory_owner',false,true,'v'),
('hft_phase1_inventory','assert_invoice_source_v1','uuid','9ce5cdc0a4a987ecccf10b120dcf0998cef855d4c493fc21a448876bab8cd14f','hft_r1_phase1_inventory_owner',false,true,'v'),
('hft_phase1_inventory','assert_receipt_source_v1','uuid, integer','8c65bd33c06b378d58330eb93acfc82fd6ff1ac66d0d8a7d554e518caa1432a0','hft_r1_phase1_inventory_owner',false,true,'v'),
('hft_phase1_inventory','freeze_receiving_v1','','c41302c388b241f5846fcc13f1427daad04bf34ff8b904e8e310a66fa7cd3c40','hft_r1_phase1_inventory_owner',false,true,'v'),
('hft_phase1_inventory','assert_custody_source_v1','uuid','3cfb699155caf6c92eeb327c18dece0e3a47d2e00ff21ca3aca91082d073f0cc','hft_r1_phase1_inventory_owner',false,true,'v'),
('hft_phase1_inventory','freeze_custody_v1','','9817c299038b9b67de5af957c09680a7fcdd5df9f6c7942be15a45a00a1aaed5','hft_r1_phase1_inventory_owner',false,true,'v'),
('hft_phase1_inventory','require_custody_reconstruction_v1','','ca1ed5eb97459fdd25288ca42147d7b89a2fa1869fa20294d1422f7440cbbc23','hft_r1_phase1_inventory_owner',false,true,'v'),
('hft_phase1_inventory','assert_serial_state_v1','text, text, text','dd3108076b3d57c8dbe9dd85859a9c7c71fa0c36bd8d4a73911d7e5ffddafe57','hft_r1_phase1_inventory_owner',false,true,'v'),
('hft_phase1_inventory','serial_state_gate_v1','','323a00e30edbdcb7ea8b5dd5f149f723cea8d5438eb568a8f55035933e4b7628','hft_r1_phase1_inventory_owner',false,true,'v'),
('hft_phase1_inventory','freeze_serial_identity_v1','','2932862ed19005a9cf1812bc59880443358949703bf4ae4af6b5953ed012cc15','hft_r1_phase1_inventory_owner',false,true,'v'),
('hft','assert_grn_receipt_cumulative_v2','uuid','1e5ecc69b2d037b5e99a0856303e363afcd7ed1e686b979c90eccc218cd48479','hft_engineering',false,false,'v'),
('hft_phase1_inventory','deny_operation_change_v1','','602caae644ce9ea2c6df15e66f9fef011dd0d4e8aaf02bdb51bed5455146d75b','hft_r1_phase1_inventory_owner',false,true,'v'),
('hft','enforce_stock_command_parent_v3','','1785cb8b82a4b6b2c8fba851ab0e6a93380626d7e68d183f78d36d2d51bbd67a','hft_engineering',false,false,'v'),
('hft','verify_stock_entry_account_v2','','ee16743cd18401d8adddb825f608413420d98c130fe88760a069758dffe68d99','hft_engineering',false,false,'v'),
('hft','require_stock_command_seal_v1','','aeea9ff9429bb0960322c199ee34b6661971c2a35d16c6980c247939747d8570','hft_engineering',false,false,'v'),
('hft','ops_a_assert_immutable_versioned_entry_v1','','e9ef5447948ec5c4762f0e987d16a58ea6893501beff429228f784a807d415a3','hft_engineering',false,true,'v'),
('hft','ops_a_deny_versioned_account_identity_change_v1','','5b4fff01ad3e18cd8010010d5dcf52ebf502af411c15cb884d3f3ec80a6728c2','hft_engineering',false,true,'v'),
('hft','deny_fact_mutation','','72020861294d9bc338ca4c426b604fd45c1b28c35251e8ede3bba8170394b0e9','hft_engineering',false,false,'v'),
('hft','require_balanced_command','','320987ceeb3325eea2bc117f191aff71d4a49f22aa4f1f07a764a6fa4e128097','hft_engineering',false,false,'v'),
('hft','require_command_entries','','3931072187bf70dc337bc5c1c38e8ed6b23c0dbbf2d1134877d5a6d381502723','hft_engineering',false,false,'v'),
('hft','require_command_completion','','2a183f9d15f97f2cb44fd5c87efeebe965031e89bb598fd49062a1535c75c252','hft_engineering',false,false,'v'),
('hft','assert_account_reconstruction_v2','','c32c443565784a9f1c460d9765b63abaeb40e5d43f7521a62d05f0d3cae86552','hft_engineering',false,false,'v'),
('hft','deny_stock_account_identity_change_v1','','0ac5455ecfbe4a4f0434ba4a2ec9c9f324c80d3816d1162c6f9868e0e05dc37e','hft_engineering',false,false,'v'),
('hft','block_postseal_entry_insert_v1','','2137603f984417e1240ccc63498831da7145194f531ed547a7d324384aaad4d9','hft_engineering',false,false,'v'),
('hft','verify_invoice_line_reconstruction_v2','','0b39d0684db43c4b6866262937b1ced230312986b414c80f8b89abb2129bc860','hft_engineering',false,false,'v'),
('hft','verify_posted_invoice_receipt_v2','','2e61c2244d71f8b8bc523f631bd56249c6ab68aac3ae42f8f19277983eca6022','hft_engineering',false,false,'v'),
('hft','enforce_grn_cumulative_trigger_v2','','b5acfe4d9abf19b58aa63ac42b52e4a6ef9c6db64669483d76bc74707347b5d8','hft_engineering',false,false,'v'),
('hft','deny_posted_receipt_mutation_v1','','f05d4d2fd4bcd5526aeb0f5337fb0e19b5676acd96be599d43479a5fff282277','hft_engineering',false,false,'v'),
('hft','deny_posted_grn_line_rewrite_v1','','f0a1c596927ee471c43f9a340b0e6a591a9084994c2c3d05943fa0c3f0f1045a','hft_engineering',false,false,'v'),
('hft','deny_posted_grn_header_rewrite_v1','','9caafc0b942781c052c62b24d2c86b1ec035ceb152afc22eeffecca6efac836e','hft_engineering',false,false,'v'),
('hft','deny_posted_invoice_line_rewrite_v1','','04ba7fbfb115a3a8ca4c46b3d78ea2d8a7f52cefbdf9bc4de001b274bb6f39a7','hft_engineering',false,false,'v'),
('hft','deny_posted_invoice_header_rewrite_v1','','1a4726fd71b5d18e4c042eb1aeceb1cd6c66df0629cdc183d99c714b7e3d3060','hft_engineering',false,false,'v'),
('hft','enforce_original_issue_line_v3','','0d69419047112c1ee766abfdc7a816ec3ef24f3706b259f42c1f2051e2ed31c2','hft_engineering',false,false,'v'),
('hft_qr_media','deny_change_v1','','667e23e264bd96250074b114c22e6763ee003e219f14cea4f87378ad8735ee39','hft_r1_qr_media_owner',false,true,'v'),
('hft_qr_media','canonical_identity_v1','text, text, text, text, jsonb','b6328e22045945524f4a85ef599d3d16f2ec28e84a907ef65e18b94a16263bb4','hft_r1_qr_media_owner',false,true,'s'),
('hft_qr_media','dispatch_v1','text, text, text, text, bigint, bigint, text, text, jsonb','1ba3561c66aa4afbc047d81057c7aada4b1a88f12f34ddaac29f488ffcf7341b','hft_r1_qr_media_owner',true,true,'v'),
('hft','hf102_primary_link_v1','','d267d2c7abe6aed102ff542daae560c89ea9e972fc25e0275a8803efcb0b503b','hft_engineering',true,true,'v'),
('hft','hf102_primary_revoke_v1','','0c392c1faf6deea9f07fff58ea5aa8b5ce8f78d17c8bdc693bcdbeaa51e03b17','hft_engineering',true,true,'v')) ex(ns,name,args,sha,own,definer,scoped,vol) JOIN pg_namespace z ON z.nspname=ex.ns JOIN pg_proc f ON f.pronamespace=z.oid AND f.proname=ex.name AND oidvectortypes(f.proargtypes)=ex.args WHERE encode(sha256(convert_to(f.prosrc,'UTF8')),'hex')=ex.sha AND pg_get_userbyid(f.proowner)=ex.own AND f.prosecdef=ex.definer AND f.provolatile::text=ex.vol AND (NOT ex.scoped OR f.proconfig=ARRAY['search_path=pg_catalog, pg_temp']) AND has_function_privilege('hft_r1_phase1_np_login',f.oid,'EXECUTE')=(ex.ns='hft_phase1' AND ex.name='dispatch_v1') AND has_function_privilege('hft_r1_phase1_inventory_np_login',f.oid,'EXECUTE')=(ex.ns='hft_phase1_inventory' AND ex.name='dispatch_v1') AND has_function_privilege('hft_r1_qr_media_np_login',f.oid,'EXECUTE')=(ex.ns='hft_qr_media' AND ex.name='dispatch_v1') AND NOT EXISTS(SELECT 1 FROM aclexplode(coalesce(f.proacl,acldefault('f',f.proowner))) a WHERE a.grantee=0))<>56
OR (SELECT count(*) FROM (VALUES ('hft_phase1_inventory.operation','phase1_inventory_immutable','deny_operation_change_v1',58,true),
('hft.stock_account','hf133_account_version_gate','assert_account_version_v1',21,false),
('hft.stock_entry','hf133_entry_version_gate','assert_account_version_v1',5,false),
('hft.opening_count_session','hf133_opening_session_immutable','freeze_opening_source_v1',27,true),
('hft.opening_count_line','hf133_opening_line_immutable','freeze_opening_source_v1',27,true),
('hft.stock_account','ops_a_account_identity_version_immutable_v1','ops_a_deny_versioned_account_identity_change_v1',27,false),
('hft.stock_entry','ops_a_entry_version_commit_gate_v1','ops_a_assert_immutable_versioned_entry_v1',5,false),
('hft.stock_command','stock_command_scoped_parent_v3','enforce_stock_command_parent_v3',7,false),
('hft.stock_entry','stock_entry_account_identity_v2','verify_stock_entry_account_v2',7,false),
('hft.stock_command','stock_command_requires_seal_v1','require_stock_command_seal_v1',5,false),
('hft.stock_entry','balanced_stock_command','require_balanced_command',5,false),
('hft.stock_command','command_requires_entries','require_command_entries',5,false),
('hft.stock_command','command_requires_completion','require_command_completion',5,false),
('hft.stock_account','stock_account_reconstruction_v2','assert_account_reconstruction_v2',17,false),
('hft.stock_account','stock_account_insert_reconstruction_v2','assert_account_reconstruction_v2',5,false),
('hft.stock_entry','stock_entry_reconstruction_v2','assert_account_reconstruction_v2',5,false),
('hft.stock_entry','block_stock_entry_after_seal_v1','block_postseal_entry_insert_v1',7,false),
('hft.stock_command','no_stock_command_change','deny_fact_mutation',27,false),
('hft.stock_entry','no_stock_entry_change','deny_fact_mutation',27,false),
('hft.stock_command_seal','immutable_stock_command_seal_v1','deny_fact_mutation',27,false),
('hft.stock_account','immutable_stock_account_identity_v1','deny_stock_account_identity_change_v1',27,false),
('hft.stock_command_outcome','no_stock_command_outcome_change','deny_fact_mutation',27,false),
('hft.audit_outbox','no_audit_outbox_change','deny_fact_mutation',27,false),
('hft.supplier_invoice','hf134_invoice_identity','freeze_receiving_v1',27,true),
('hft.supplier_invoice_line','hf134_invoice_line_identity','freeze_receiving_v1',27,true),
('hft.grn','hf134_grn_identity','freeze_receiving_v1',27,true),
('hft.grn_line','hf134_grn_line_identity','freeze_receiving_v1',27,true),
('hft.supplier_invoice_line','invoice_line_reconstruction_v2','verify_invoice_line_reconstruction_v2',17,false),
('hft.supplier_invoice_line','invoice_line_insert_reconstruction_v2','verify_invoice_line_reconstruction_v2',5,false),
('hft.stock_command','posted_receipt_reconstruction_v2','verify_posted_invoice_receipt_v2',5,false),
('hft.grn_line','grn_line_requires_posted_receipts_v2','enforce_grn_cumulative_trigger_v2',29,false),
('hft.grn','grn_header_requires_posted_receipts_v2','enforce_grn_cumulative_trigger_v2',21,false),
('hft.grn_partial_receipt','physical_receipt_requires_posting_consistency_v2','enforce_grn_cumulative_trigger_v2',29,false),
('hft.stock_command','stock_command_receipt_counter_v2','enforce_grn_cumulative_trigger_v2',5,false),
('hft.grn_partial_receipt','posted_receipt_immutable_v1','deny_posted_receipt_mutation_v1',27,false),
('hft.grn_line','posted_grn_line_immutable_v1','deny_posted_grn_line_rewrite_v1',27,false),
('hft.grn','posted_grn_header_immutable_v1','deny_posted_grn_header_rewrite_v1',27,false),
('hft.supplier_invoice_line','posted_invoice_line_immutable_v1','deny_posted_invoice_line_rewrite_v1',27,false),
('hft.supplier_invoice','posted_invoice_header_immutable_v1','deny_posted_invoice_header_rewrite_v1',27,false),
('hft.material_issue','hf135_issue_immutable','freeze_custody_v1',27,true),
('hft.material_issue_line','hf135_issue_line_immutable','freeze_custody_v1',27,true),
('hft.material_return','hf135_return_immutable','freeze_custody_v1',27,true),
('hft.material_return_line','hf135_return_line_immutable','freeze_custody_v1',27,true),
('hft.employee_custody','hf135_custody_identity','freeze_custody_v1',27,true),
('hft.employee_custody','hf135_custody_reconstruction','require_custody_reconstruction_v1',21,false),
('hft.serial_registry','hf137_serial_registry_reconstruction','serial_state_gate_v1',21,false),
('hft.stock_account','hf137_serial_account_reconstruction','serial_state_gate_v1',21,false),
('hft.serial_registry','hf137_serial_identity','freeze_serial_identity_v1',27,true),
('hft.material_return_line','material_return_line_origin_v3','enforce_original_issue_line_v3',23,false)) ex(relation,name,fn,typ,always) JOIN pg_namespace z ON z.nspname=split_part(ex.relation,'.',1) JOIN pg_class c ON c.relnamespace=z.oid AND c.relname=split_part(ex.relation,'.',2) JOIN pg_trigger t ON t.tgrelid=c.oid AND t.tgname=ex.name JOIN pg_proc f ON f.oid=t.tgfoid WHERE NOT t.tgisinternal AND f.proname=ex.fn AND t.tgtype=ex.typ AND t.tgqual IS NULL AND t.tgnargs=0 AND t.tgenabled=CASE WHEN ex.always THEN 'A' ELSE 'O' END AND (ex.typ NOT IN(5,17,21,29) OR (t.tgdeferrable AND t.tginitdeferred)))<>49
OR NOT EXISTS(SELECT 1 FROM pg_constraint c WHERE c.conrelid='hft.item'::regclass AND c.conname='item_control_type_check' AND c.convalidated AND pg_get_constraintdef(c.oid) LIKE '%BATCH_SERIAL%')
OR NOT EXISTS(SELECT 1 FROM pg_attribute WHERE attrelid='hft.serial_registry'::regclass AND attname='batch_no' AND attnotnull AND NOT attisdropped)
THEN RAISE EXCEPTION 'HF145_NEON_PROVIDER_POSTFLIGHT_DENIED'; END IF; END $provider_postflight$;

COMMIT;
