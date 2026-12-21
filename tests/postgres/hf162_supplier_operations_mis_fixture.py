#!/usr/bin/env python3
"""Direct inventory on the actual canonical schema, existing HF101 setup and
HF132 native admin. Network-none PG18.7; synthetic data only."""
from pathlib import Path
ROOT=Path(__file__).resolve().parents[2]
original=ROOT/"tests/postgres/hf101_employee_login_fixture.py"
src=original.read_text()
start=src.index("        # Compare actual native PostgreSQL prosrc")
end=src.index("        def assignment(emp,rev,roles):",start)
src=src[:start]+src[end:]
anchor='        assignment("HF101-OWNER",1,["OWNER_ADMIN"])\n'
assert src.count(anchor)==1
test=r'''
        import re
        q("ALTER TABLE hft.item ADD COLUMN IF NOT EXISTS description text;")
        version=(ROOT/"db/security/HFT-R1-ITEM-VERSION-PHOTOS-REVIEW.sql").read_text()
        q("CREATE ROLE hft_r1_p3_master_owner NOLOGIN; CREATE ROLE hft_r1_p3_master_runtime NOLOGIN;")
        q(version)
        q("""INSERT INTO hft.item(legal_entity_id,item_code,uom,control_type,description) VALUES
            ('HF101-HFT','HF133-BATCH','Nos','BATCH','Synthetic batch component'),
            ('HF101-HFT','HF133-SERIAL','Nos','SERIAL','Synthetic serialized component'),
            ('HF101-HFT','HF134-RECV','Nos','BATCH','Synthetic receiving item');
            INSERT INTO hft.item_version_catalog(legal_entity_id,item_code,version_code,state,created_by) VALUES
            ('HF101-HFT','HF133-BATCH','V1','ACTIVE','fixture'),
            ('HF101-HFT','HF133-BATCH','V2','ACTIVE','fixture'),
            ('HF101-HFT','HF133-SERIAL','V1','ACTIVE','fixture'),
            ('HF101-HFT','HF134-RECV','V1','ACTIVE','fixture');
            INSERT INTO hft.item(legal_entity_id,item_code,uom,control_type,description)
             SELECT 'HF101-HFT','ZZ173-'||n,'Nos','BATCH','Synthetic large BOM item '||n FROM generate_series(1,201) n;
            INSERT INTO hft.item_version_catalog(legal_entity_id,item_code,version_code,state,created_by)
             SELECT 'HF101-HFT','ZZ173-'||n,'V1','ACTIVE','fixture' FROM generate_series(1,201) n;
            INSERT INTO hft.location(legal_entity_id,warehouse_id,location_id,parent_location_id) VALUES
            ('HF101-HFT','HF101-WH','RACK1',NULL),('HF101-HFT','HF101-WH','BIN1','RACK1'),('HF101-HFT','HF101-WH','BIN2','RACK1');""")
        # A genuine second synthetic warehouse in the same legal entity.
        q("""INSERT INTO hft.warehouse(legal_entity_id,warehouse_id,site_id,name)
              VALUES('HF101-HFT','HF136-WH','HF101-SITE','Synthetic second warehouse');
              INSERT INTO hft.location(legal_entity_id,warehouse_id,location_id,parent_location_id)
              VALUES('HF101-HFT','HF136-WH','RACK1',NULL),('HF101-HFT','HF136-WH','BIN1','RACK1');
              INSERT INTO hft_app_roles.scope_lock(legal_entity_id,site_id,warehouse_id)
              VALUES('HF101-HFT','HF101-SITE','HF136-WH');""")
        snapshot={"employeeId":"HF101-OWNER","scope":{"legalEntityId":"HF101-HFT","siteId":"HF101-SITE","warehouseId":"HF136-WH"},"revision":1,"revokedFrom":None,"periods":[{"from":"2020-01-01T00:00:00.000Z","to":None,"roles":["OWNER_ADMIN"]}]}
        req=str(uuid.uuid4());event={"requestId":req,"after":snapshot,"actorSubject":"HF101-OWNER-SUB","actorSessionId":"FIXTURE","reason":"Synthetic destination owner"}
        q("BEGIN; INSERT INTO hft_app_roles.assignment VALUES('HF101-HFT','HF101-SITE','HF136-WH','HF101-OWNER',1,'"+json.dumps(snapshot)+"'); INSERT INTO hft_app_roles.assignment_event(request_id,legal_entity_id,site_id,warehouse_id,employee_id,revision,event,event_sha256) VALUES('"+req+"','HF101-HFT','HF101-SITE','HF136-WH','HF101-OWNER',1,'"+json.dumps(event)+"',repeat('a',64)); COMMIT;")
        oid=q("SELECT oid FROM pg_database WHERE datname=current_database();").stdout.strip()
        for num,path in [(132,"hf132-phase1-direct/10-phase1-direct.sql"),(133,"hf133-phase1-inventory/10-direct-inventory.sql"),(134,"hf134-phase1-receiving/20-direct-receiving.sql"),(135,"hf135-phase1-custody/30-direct-custody.sql"),(136,"hf136-phase1-transfer/40-warehouse-transfer.sql"),(137,"hf137-phase1-serial/50-serial-reconciliation.sql"),(138,"hf138-phase1-stock-masters/60-stock-masters.sql"),(139,"hf139-phase1-planning/70-direct-planning.sql"),(141,"hf141-phase1-master-lifecycle/80-master-lifecycle.sql"),(142,"hf142-phase1-shared-custody/90-shared-custody.sql"),(145,"hf145-combined-tracking/100-combined-tracking.sql"),(147,"hf147-scoped-stores/110-scoped-stores.sql"),(149,"hf149-shared-role-sets/120-shared-role-sets.sql"),(150,"hf150-shared-qr/130-shared-qr.sql"),(152,"hf152-inventory-source/140-inventory-source.sql"),(154,"hf154-sfg-management/150-sfg-management.sql"),(155,"hf155-source-attributes/160-source-attributes.sql"),(156,"hf156-dispatch-documents/170-dispatch-document-drafts.sql"),(157,"hf157-operational-corrections/180-operational-read-scope.sql"),(158,"hf158-operational-review/190-master-availability-and-contacts.sql"),(159,"hf159-movement-evidence/200-movement-evidence.sql"),(160,"hf160-operational-workflow/210-item-opening-cutover.sql"),(161,"hf161-complete-inventory-reference/220-traceability-reference.sql"),(162,"hf162-supplier-operations-mis/230-supplier-operations-mis.sql"),(163,"hf163-integrated-operations/240-integrated-operations.sql"),(165,"hf165-assembly-dispatch/250-assembly-dispatch.sql"),(167,"hf167-delivery-challan/260-delivery-challan.sql"),(168,"hf168-invoice-challan/270-invoice-challan.sql"),(169,"hf169-accounts-invoice/280-accounts-invoice.sql"),(170,"hf170-opening-review/290-opening-review.sql"),(173,"hf173-bom-review/300-bom-review.sql"),(174,"hf174-dispatch-eway/310-dispatch-eway.sql"),(176,"hf176-receiving-eway/320-receiving-eway.sql"),(183,"hf183-movement-ledger/330-movement-ledger.sql"),(187,"hf187-eway-sandbox/340-eway-sandbox.sql"),(188,"hf188-eway-numbers/350-eway-numbers.sql")]:
            if num==145:
                q("CREATE ROLE hft_r1_qr_media_owner NOLOGIN NOINHERIT; CREATE ROLE hft_r1_qr_media_np_login LOGIN NOINHERIT; GRANT CREATE ON DATABASE "+DB+" TO hft_r1_qr_media_owner;")
                q("""GRANT USAGE ON SCHEMA hft,hft_app_roles,hft_employee_login TO hft_r1_qr_media_owner;
                GRANT SELECT ON hft.item,hft.item_version_catalog,hft.warehouse,hft.location,hft.supplier,hft.employee,hft.supplier_invoice,hft.grn,hft.grn_partial_receipt,hft.material_issue,hft.material_return,hft.opening_count_session,hft.serial_registry,hft.stock_account,hft_app_roles.scope_lock TO hft_r1_qr_media_owner;
                GRANT REFERENCES ON hft.item_version_catalog,hft_app_roles.scope_lock TO hft_r1_qr_media_owner;
                GRANT EXECUTE ON FUNCTION hft_employee_login.employee_login_context_v1(text,text,text,text,bigint,bigint) TO hft_r1_qr_media_owner;""")
                # Use the full photo schema and ownership model on this disposable database.
                primary=(ROOT/"review-candidates/hf102-qr-media/20-effective-primary.NONEXECUTABLE.sql").read_text()
                stop="DO $STOP_HF102_PRIMARY$ BEGIN RAISE EXCEPTION 'HF102_PRIMARY_INSTALLATION_NOT_ADMITTED'; END $STOP_HF102_PRIMARY$;"
                assert primary.count(stop)==1
                q(primary.replace(stop,""))
                q("""DO $fixture_owner$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_roles WHERE rolname='hft_engineering') THEN CREATE ROLE hft_engineering NOLOGIN NOINHERIT; END IF; END $fixture_owner$;
    GRANT USAGE ON SCHEMA hft TO hft_engineering;
    ALTER TABLE hft.item_version_current_primary OWNER TO hft_engineering;
    ALTER FUNCTION hft.hf102_primary_link_v1() OWNER TO hft_engineering;
    ALTER FUNCTION hft.hf102_primary_revoke_v1() OWNER TO hft_engineering;""")

                q("""GRANT SELECT ON hft.item_version_current_primary,hft.item_photo_asset,hft.item_version_photo_coverage_v1 TO hft_r1_qr_media_owner;
                GRANT INSERT ON hft.item_photo_asset,hft.item_version_photo_link,hft.item_version_photo_link_revocation TO hft_r1_qr_media_owner;""")
                qr=(ROOT/"review-candidates/hf102-qr-media/10-qr-media.NONEXECUTABLE.sql").read_text()
                stop="DO $STOP_HF102$ BEGIN RAISE EXCEPTION 'HF102_QR_MEDIA_INSTALLATION_NOT_ADMITTED'; END $STOP_HF102$;"
                assert qr.count(stop)==1
                q("SET ROLE hft_r1_qr_media_owner;\n"+qr.replace(stop,"")+"\nRESET ROLE;")
                q("REVOKE CREATE ON DATABASE "+DB+" FROM hft_r1_qr_media_owner; GRANT USAGE ON SCHEMA hft_qr_media TO hft_r1_qr_media_np_login; GRANT EXECUTE ON FUNCTION hft_qr_media.dispatch_v1(text,text,text,text,bigint,bigint,text,text,jsonb) TO hft_r1_qr_media_np_login;")
            migration=(ROOT/"review-candidates"/path).read_text()
            denied=q(migration,check=False)
            assert denied.returncode and "HF"+str(num)+"_TARGET_DENIED" in denied.stderr,denied.stderr
            guard=re.search(r"DO \$target\$\n[\s\S]*?END \$target\$;",migration)
            assert guard is not None and migration.count(guard.group())==1
            assert q("SELECT current_database();").stdout.strip()==DB
            fixture_guard="DO $fixture$ BEGIN IF current_database()<> '"+DB+"' OR (SELECT oid::text FROM pg_database WHERE datname=current_database())<>'"+oid+"' OR current_setting('server_version_num')<>'180007' THEN RAISE EXCEPTION 'HF133_FIXTURE_TARGET_DENIED'; END IF; END $fixture$;"
            if num==188:
                reverse188=(ROOT/"review-candidates/hf188-eway-numbers/rollback-to-hf187.sql").read_text()
                assert guard.group() in reverse188 and "HF188_TARGET_DENIED" in q(reverse188,check=False).stderr
                hf188reverse=reverse188.replace(guard.group(),fixture_guard)
                hf188forward=migration.replace(guard.group(),fixture_guard)
                q(hf188forward)
                assert "HF188_BASELINE_DENIED" in q(hf188forward,check=False).stderr
                q(hf188reverse)
                assert "HF188_BASELINE_DENIED" in q(hf188reverse,check=False).stderr
                q(hf188forward)
                print("HF188_RECOVERY=PASS",flush=True)
            elif num==187:
                reverse187=(ROOT/"review-candidates/hf187-eway-sandbox/rollback-to-hf186.sql").read_text()
                assert guard.group() in reverse187 and "HF187_TARGET_DENIED" in q(reverse187,check=False).stderr
                hf187reverse=reverse187.replace(guard.group(),fixture_guard)
                hf187forward=migration.replace(guard.group(),fixture_guard)
                q(hf187forward)
                assert "HF187_BASELINE_DENIED" in q(hf187forward,check=False).stderr
                q(hf187reverse)
                assert "HF187_BASELINE_DENIED" in q(hf187reverse,check=False).stderr
                q(hf187forward)
                print("HF187_RECOVERY=PASS",flush=True)
            elif num==183:
                reverse183=(ROOT/"review-candidates/hf183-movement-ledger/rollback-to-hf176.sql").read_text()
                assert guard.group() in reverse183 and 'HF183_TARGET_DENIED' in q(reverse183,check=False).stderr
                hf183reverse=reverse183.replace(guard.group(),fixture_guard)
                hf183forward=migration.replace(guard.group(),fixture_guard)
                q(hf183forward)
                print("HF183_FUNCTION_SHA="+q("SELECT encode(sha256(convert_to(prosrc,'UTF8')),'hex') FROM pg_proc WHERE oid='hft_phase1_inventory.dispatch_v1(jsonb,jsonb)'::regprocedure;").stdout.strip(),flush=True)
                assert "HF183_BASELINE_DENIED" in q(hf183forward,check=False).stderr
                q(hf183reverse)
                q(hf183forward)
                print("HF183_RECOVERY=PASS",flush=True)
            elif num==176:
                reverse176=(ROOT/"review-candidates/hf176-receiving-eway/rollback-to-hf175.sql").read_text()
                assert guard.group() in reverse176 and 'HF176_TARGET_DENIED' in q(reverse176,check=False).stderr
                hf176reverse=reverse176.replace(guard.group(),fixture_guard)
                hf176forward=migration.replace(guard.group(),fixture_guard)
                q(hf176forward)
                assert "HF176_BASELINE_DENIED" in q(hf176forward,check=False).stderr
                q(hf176reverse)
                assert "HF176_BASELINE_DENIED" in q(hf176reverse,check=False).stderr
                q(hf176forward)
                print("HF176_RECOVERY=PASS",flush=True)
            elif num==174:
                reverse174=(ROOT/"review-candidates/hf174-dispatch-eway/rollback-to-hf173.sql").read_text()
                assert guard.group() in reverse174 and 'HF174_TARGET_DENIED' in q(reverse174,check=False).stderr
                hf174reverse=reverse174.replace(guard.group(),fixture_guard)
                hf174forward=migration.replace(guard.group(),fixture_guard)
                q(hf174forward)
                assert "HF174_BASELINE_DENIED" in q(hf174forward,check=False).stderr
                q(hf174reverse)
                assert "HF174_BASELINE_DENIED" in q(hf174reverse,check=False).stderr
                q(hf174forward)
                print("HF174_RECOVERY=PASS",flush=True)
            elif num==173:
                reverse173=(ROOT/"review-candidates/hf173-bom-review/rollback-to-hf170.sql").read_text()
                assert guard.group() in reverse173 and 'HF173_TARGET_DENIED' in q(reverse173,check=False).stderr
                hf173reverse=reverse173.replace(guard.group(),fixture_guard)
                hf173forward=migration.replace(guard.group(),fixture_guard)
                q(hf173forward)
                assert "HF173_BASELINE_DENIED" in q(hf173forward,check=False).stderr
                q(hf173reverse)
                assert "HF173_BASELINE_DENIED" in q(hf173reverse,check=False).stderr
                q(hf173forward)
                print("HF173_RECOVERY=PASS",flush=True)
            elif num==170:
                reverse170=(ROOT/"review-candidates/hf170-opening-review/rollback-to-hf169.sql").read_text()
                assert guard.group() in reverse170 and 'HF170_TARGET_DENIED' in q(reverse170,check=False).stderr
                hf170reverse=reverse170.replace(guard.group(),fixture_guard)
                hf170forward=migration.replace(guard.group(),fixture_guard)
                q(hf170forward)
                assert "HF170_BASELINE_DENIED" in q(hf170forward,check=False).stderr
                q(hf170reverse)
                assert "HF170_BASELINE_DENIED" in q(hf170reverse,check=False).stderr
                q(hf170forward)
                print("HF170_RECOVERY=PASS",flush=True)
            elif num==169:
                reverse169=(ROOT/"review-candidates/hf169-accounts-invoice/rollback-to-hf168.sql").read_text()
                assert guard.group() in reverse169 and 'HF169_TARGET_DENIED' in q(reverse169,check=False).stderr
                hf169reverse=reverse169.replace(guard.group(),fixture_guard)
                hf169forward=migration.replace(guard.group(),fixture_guard)
                q(hf169forward)
                assert "HF169_BASELINE_DENIED" in q(hf169forward,check=False).stderr
                q(hf169reverse)
                assert "HF169_BASELINE_DENIED" in q(hf169reverse,check=False).stderr
                q(hf169forward)
                print("HF169_RECOVERY=PASS",flush=True)
            elif num==168:
                reverse168=(ROOT/"review-candidates/hf168-invoice-challan/rollback-to-hf167.sql").read_text()
                assert guard.group() in reverse168 and 'HF168_TARGET_DENIED' in q(reverse168,check=False).stderr
                hf168reverse=reverse168.replace(guard.group(),fixture_guard)
                hf168forward=migration.replace(guard.group(),fixture_guard)
                q(hf168forward)
                assert "HF168_BASELINE_DENIED" in q(hf168forward,check=False).stderr
                q(hf168reverse)
                assert "HF168_BASELINE_DENIED" in q(hf168reverse,check=False).stderr
                q(hf168forward)
                print("HF168_RECOVERY=PASS",flush=True)
            elif num==167:
                reverse167=(ROOT/"review-candidates/hf167-delivery-challan/rollback-to-hf166.sql").read_text()
                assert guard.group() in reverse167 and 'HF167_TARGET_DENIED' in q(reverse167,check=False).stderr
                hf167reverse=reverse167.replace(guard.group(),fixture_guard)
                hf167forward=migration.replace(guard.group(),fixture_guard)
                q(hf167forward)
                assert "HF167_BASELINE_DENIED" in q(hf167forward,check=False).stderr
                q(hf167reverse)
                assert "HF167_BASELINE_DENIED" in q(hf167reverse,check=False).stderr
                q(hf167forward)
                print("HF167_RECOVERY=PASS",flush=True)
            elif num==165:
                def adapt_165(sql):
                    # The isolated database bootstrap owns the base tables as postgres.
                    return sql.replace(guard.group(),fixture_guard).replace("SET LOCAL ROLE hft_engineering;","SET LOCAL ROLE postgres;").replace("pg_get_userbyid(proowner)='hft_engineering'","pg_get_userbyid(proowner)='postgres'")
                hf165forward=adapt_165(migration)
                rollback165=(ROOT/"review-candidates/hf165-assembly-dispatch/rollback-to-hf164.sql").read_text()
                assert guard.group() in rollback165
                assert 'HF165_TARGET_DENIED' in q(rollback165,check=False).stderr
                hf165reverse=adapt_165(rollback165)
                q(hf165forward)
                assert "HF165_BASELINE_DENIED" in q(hf165forward,check=False).stderr
                q(hf165reverse)
                assert "HF165_BASELINE_DENIED" in q(hf165reverse,check=False).stderr
                q(hf165forward)
                print("HF165_RECOVERY=PASS",flush=True)
            else:
                q(migration.replace(guard.group(),fixture_guard))
            if num==163:
                # Only the isolated test target may receive the forward and reverse migrations.
                rollback=(ROOT/"review-candidates/hf163-integrated-operations/rollback-to-hf162-mis.sql").read_text()
                assert rollback.count(guard.group())==1
                denied=q(rollback,check=False)
                assert denied.returncode and "HF163_TARGET_DENIED" in denied.stderr
                forward=migration.replace(guard.group(),fixture_guard)
                reverse=rollback.replace(guard.group(),fixture_guard)
                duplicate=q(forward,check=False)
                assert duplicate.returncode and "HF163_BASELINE_DENIED" in duplicate.stderr
                q(reverse)
                duplicate=q(reverse,check=False)
                assert duplicate.returncode and "HF163_BASELINE_DENIED" in duplicate.stderr
                q(forward)
                print("HF163_RECOVERY=PASS; both target guards enforced, predecessor restored, repeat transitions denied, candidate reapplied",flush=True)
        q("ALTER ROLE hft_r1_phase1_np_login LOGIN; ALTER ROLE hft_r1_phase1_inventory_np_login LOGIN;")
        source={"sourceTitle":"Synthetic fixture source","summary":{"counts":{"Opening":1,"IN":0,"Out":0,"Current Stock":0,"HFT":0},"candidateCodes":1,"existingCandidateCodes":0,"missingCandidateCodes":1,"blankCodeRows":0,"negativeRows":0,"unmatchedMovements":0},"rows":[{"sheet":"Candidates","row":2,"code":"HF152-DRAFT","name":"Synthetic pending identity","dimensions":"","tracking":"Batch","quantity":"","date":"","location":"","status":"DRAFT — UOM required","detail":"Synthetic candidate","raw":["private fixture"]}]}
        source["sourceHeaders"]={"Opening":["Item Name","Position","Position","Item Status","Qty","Extra","Item Group"]}
        source["rows"].append({"sheet":"Opening","row":3,"code":"HF133-BATCH","name":"Synthetic batch component","dimensions":"","tracking":"Batch","quantity":"10","date":"","location":"","status":"Recorded","detail":"Fixture group","raw":["Synthetic batch component","A","B","New",10,"","Fasteners"]})
        source["rows"].append({"sheet":"Opening","row":2,"code":"HF152-DRAFT","name":"Synthetic pending identity","dimensions":"","tracking":"Batch","quantity":"2","date":"","location":"","status":"DRAFT","detail":"Synthetic source","raw":["Synthetic pending identity","A","B","Damaged",2,"Extra attribute",0]})
        q("WITH v AS (SELECT '"+json.dumps(source)+"'::jsonb d) INSERT INTO hft_phase1.inventory_source_snapshot(host_entity,host_site,host_warehouse,source_revision,source_id,snapshot_sha256,captured_by,document) SELECT 'HF101-HFT','HF101-SITE','HF101-WH','2026-12-14T00:00:00Z','fixture',encode(sha256(convert_to(d::text,'UTF8')),'hex'),'fixture',d FROM v;")
        trace={"headers":["Item","Code","Batch","Serial","Legacy ID","Condition","Quantity"],"rows":[{"row":4,"name":"Synthetic batch component","code":"HF133-BATCH","batch":"LOT1","serial":"PROPOSED-1","legacy":"LEGACY-1","tracking":"Batch + serial reference","quantity":"1","date":"","location":"","dimensions":"","status":"PROPOSED — NOT ISSUED","detail":"Fixture reference","raw":["Synthetic batch component","HF133-BATCH","LOT1","PROPOSED-1","LEGACY-1","Not checked",1]}]}
        batch_trace={"headers":["Item","Code","Legacy heading","Shifted value"],"rows":[{"row":4,"name":"Synthetic batch component","code":"HF133-BATCH","legacy":"","raw":["Synthetic batch component","HF133-BATCH",None,"HFT-B3-I000001"],"detail":"Fixture shifted source"}]}
        legacy_trace={"headers":["Sticker","Name"],"rows":[{"row":2,"name":"Synthetic batch component","code":"","legacy":"HFT-B3-I000001","raw":["HFT-B3-I000001","Synthetic batch component"],"detail":"Fixture no direct link"}]}
        manifest={"counts":{"SERIAL_REFERENCE":1,"BATCH_REFERENCE":1,"LEGACY_STICKER":1},"coreVerified":True}

        for n,code,legacy in ((5,"HF133-BATCH","HFT-B3-I000002"),(6,"HF133-SERIAL","HFT-B3-I000002"),(7,"HF133-BATCH","HFT-B3-I000004")):
            batch_trace["rows"].append({"row":n,"name":"Synthetic ref","code":code,"legacy":"","raw":["Synthetic ref",code,None,legacy],"detail":"Synthetic support link"})
        for n,legacy,direct in ((3,"HFT-B3-I000002","HF133-BATCH"),(4,"HFT-B3-I000003",""),(5,"HFT-B3-I000004","HF133-SERIAL")):
            legacy_trace["rows"].append({"row":n,"name":"Synthetic sticker","code":direct,"legacy":legacy,"raw":[legacy,"Synthetic sticker"],"detail":"Fixture supplemental sticker"})
        manifest["counts"]["BATCH_REFERENCE"]=len(batch_trace["rows"])
        manifest["counts"]["LEGACY_STICKER"]=len(legacy_trace["rows"])
        for typ,num,doc in [("SERIAL_REFERENCE",1,trace),("BATCH_REFERENCE",1,batch_trace),("LEGACY_STICKER",1,legacy_trace),("MANIFEST",0,manifest)]:
            q("WITH v AS (SELECT '"+json.dumps(doc)+"'::jsonb d) INSERT INTO hft_phase1.inventory_traceability_chunk(host_entity,host_site,host_warehouse,source_revision,source_id,record_type,chunk_no,document,document_sha256,captured_by) SELECT 'HF101-HFT','HF101-SITE','HF101-WH','2026-12-14T00:00:00Z','fixture','"+typ+"',"+str(num)+",d,encode(sha256(convert_to(d::text,'UTF8')),'hex'),'fixture' FROM v;")
        sfg={"sourceTitle":"Synthetic assembly reference","designs":[{"row":6,"status":"DESIGN MASTER","code":"SFG-HF154","name":"Fixture assembly","family":"Fixture","stage":"DESIGN DEFINED","note":"Fixture only"}],"components":[]}
        q("WITH v AS (SELECT '"+json.dumps(sfg)+"'::jsonb d) INSERT INTO hft_phase1.sfg_source_snapshot(host_entity,host_site,host_warehouse,source_revision,source_id,snapshot_sha256,captured_by,document) SELECT 'HF101-HFT','HF101-SITE','HF101-WH','2026-12-14T00:00:00Z','fixture',encode(sha256(convert_to(d::text,'UTF8')),'hex'),'fixture',d FROM v;")
        count_dir=ROOT/"review-candidates/v13-013-count-absent-batch"
        def count_migration(name):
            sql=(count_dir/name).read_text()
            target=re.search(r"DO \$target\$\n[\s\S]*?END \$target\$;",sql)
            assert target and "V13013_TARGET_DENIED" in q(sql,check=False).stderr
            return sql.replace(target.group(),fixture_guard)
        count_forward=count_migration("340-count-absent-batch.sql")
        count_reverse=count_migration("rollback-v13-013.sql")
        q(count_forward)
        assert "V13013_BASELINE_DENIED" in q(count_forward,check=False).stderr
        q(count_reverse)
        q(count_forward)
        worker=subprocess.run(["node","--experimental-strip-types",str(ROOT/"tests/postgres/hf162_supplier_operations_mis_worker.mjs")],input=json.dumps({"db":DB,"oid":oid,"socket":socket_dir}),text=True,capture_output=True,cwd=ROOT,timeout=160)
        print(worker.stdout,flush=True)
        if worker.returncode:raise RuntimeError(worker.stderr[-10000:])
        q(count_reverse)
        assert q("SELECT count(*) FROM hft.stock_command;").stdout.strip()=="45"
        assert q("SELECT count(*) FROM hft.stock_entry;").stdout.strip()=="90"
        assert q("SELECT count(*) FROM hft.stock_command WHERE approval_id IS NOT NULL OR approval_revision IS NOT NULL OR payload_contract_version<>'HFT_PHASE1_STOCK_V1';").stdout.strip()=="0"
        assert q("SELECT count(*) FROM hft.stock_command_seal;").stdout.strip()=="45"
        assert q("SELECT count(*) FROM hft.audit_outbox;").stdout.strip()=="45"
        assert q("SELECT count(*) FROM hft.stock_command_outcome;").stdout.strip()=="45"
        assert q("SELECT count(*) FROM (SELECT command_id FROM hft.stock_entry GROUP BY command_id HAVING count(*)<>2 OR sum(qty_delta_micro)<>0) x;").stdout.strip()=="0"
        assert q("SELECT count(*) FROM hft.stock_account a LEFT JOIN LATERAL (SELECT coalesce(sum(qty_delta_micro),0) q,coalesce(max(account_after_version),0) v,count(*) n FROM hft.stock_entry WHERE account_id=a.id) x ON true WHERE a.qty_micro<>x.q OR a.version<>x.v OR a.version<>x.n;").stdout.strip()=="0"
        assert q("SELECT count(*) FROM hft.stock_account WHERE item_code='HF133-BATCH' AND product_version_code='V1' AND warehouse_id='HF101-WH' AND location_key='BIN1' AND qty_micro=3000000;").stdout.strip()=="1"
        assert q("SELECT count(*) FROM hft.stock_account WHERE item_code='HF133-BATCH' AND product_version_code='V1' AND warehouse_id='HF101-WH' AND location_key='BIN2' AND qty_micro=3000000;").stdout.strip()=="1"
        assert q("SELECT count(*) FROM hft.stock_account WHERE item_code='HF133-BATCH' AND product_version_code='V2' AND qty_micro=1000000;").stdout.strip()=="1"
        assert q("SELECT count(*) FROM hft.serial_registry WHERE item_code='HF133-SERIAL' AND serial_no='SERIAL1' AND product_version_code='V1' AND state='AVAILABLE' AND warehouse_id='HF136-WH' AND version=9;").stdout.strip()=="1"
        assert q("SELECT count(*) FROM hft.stock_account WHERE item_code='HF133-SERIAL' AND serial_key='SERIAL1' AND warehouse_id='HF136-WH' AND location_key='BIN1' AND qty_micro=1000000;").stdout.strip()=="1"
        assert q("SELECT count(*) FROM hft.supplier_invoice;").stdout.strip()=="2"
        assert q("SELECT count(*) FROM hft.supplier_invoice_line WHERE received_micro=7000000 AND authorized_micro=7000000;").stdout.strip()=="1"
        assert q("SELECT count(*) FROM hft.supplier_invoice_line WHERE received_micro=1000000 AND authorized_micro=1000000;").stdout.strip()=="2"
        assert q("SELECT count(*) FROM hft.grn WHERE phase1_direct AND authorized_by IS NULL AND checked_by IS NULL;").stdout.strip()=="5"
        assert q("SELECT count(*) FROM hft.grn_line WHERE accepted_micro=0 AND ordered_micro=1000000;").stdout.strip()=="1"
        assert q("SELECT count(*) FROM hft.grn_partial_receipt;").stdout.strip()=="5"
        assert q("SELECT count(*) FROM hft.stock_command WHERE kind='RECEIVE' AND source_receipt_id IS NOT NULL;").stdout.strip()=="5"
        assert q("SELECT count(*) FROM hft.invoice_line_receipt_reconstruction_v2 WHERE received_micro<>reconstructed_received_micro;").stdout.strip()=="0"
        assert q("SELECT count(*) FROM hft.stock_account WHERE item_code='HF134-RECV' AND account_kind='AVAILABLE' AND qty_micro=4000000;").stdout.strip()=="1"
        assert q("SELECT count(*) FROM hft.serial_registry WHERE serial_no='SERIAL2' AND state='DAMAGED' AND custodian_employee_id IS NULL;").stdout.strip()=="1"
        assert q("SELECT count(*) FROM hft.stock_command WHERE kind='ISSUE';").stdout.strip()=="7"
        assert q("SELECT count(*) FROM hft.stock_command WHERE kind='RETURN';").stdout.strip()=="9"
        assert q("SELECT count(*) FROM hft.material_issue WHERE approved_by IS NULL AND phase1_request_id IS NOT NULL;").stdout.strip()=="7"
        assert q("SELECT count(*) FROM hft.material_return WHERE phase1_request_id IS NOT NULL AND status='RETURNED';").stdout.strip()=="9"
        assert q("SELECT count(*) FROM hft.employee_custody WHERE employee_id='HF135-RECIPIENT';").stdout.strip()=="5"
        assert q("SELECT sum(issued_micro-returned_micro) FROM hft.employee_custody WHERE employee_id='HF135-RECIPIENT';").stdout.strip()=="1000000"
        assert q("SELECT count(*) FROM hft.stock_account WHERE item_code='HF134-RECV' AND account_kind IN('CUSTODY','DAMAGED','QUARANTINE') AND qty_micro=1000000;").stdout.strip()=="3"
        assert q("SELECT count(*) FROM hft.stock_account WHERE item_code='HF133-SERIAL' AND serial_key='SERIAL2' AND account_kind='DAMAGED' AND qty_micro=1000000;").stdout.strip()=="1"
        assert q("SELECT count(*) FROM hft.stock_command WHERE kind='TRANSFER' AND phase1_destination_warehouse_id IS NOT NULL;").stdout.strip()=="4"
        assert q("SELECT count(*) FROM hft.stock_account WHERE item_code='HF133-BATCH' AND product_version_code='V1' AND warehouse_id='HF136-WH' AND location_key='BIN1' AND qty_micro=1000000;").stdout.strip()=="1"
        assert q("SELECT count(*) FROM hft.stock_command c JOIN hft.stock_entry e ON e.command_id=c.id JOIN hft.stock_account a ON a.id=e.account_id WHERE c.phase1_destination_warehouse_id IS NOT NULL AND e.qty_delta_micro>0 AND (a.site_id,a.warehouse_id) IS DISTINCT FROM (c.phase1_destination_site_id,c.phase1_destination_warehouse_id);").stdout.strip()=="0"
        assert q("SELECT count(*) FROM hft.stock_command c JOIN hft.stock_entry e ON e.command_id=c.id WHERE c.phase1_destination_warehouse_id IS NOT NULL AND e.account_id IS NULL;").stdout.strip()=="0"
        assert q("SELECT count(*) FROM hft.stock_command WHERE kind='COUNT_ADJUSTMENT' AND serial_no='SERIAL1';").stdout.strip()=="4"
        assert q("SELECT count(*) FROM hft_phase1_inventory.operation WHERE result->>'serialDisposition'='MISSING';").stdout.strip()=="3"
        assert q("SELECT count(*) FROM hft_phase1_inventory.operation WHERE result->>'serialDisposition'='RESTORED';").stdout.strip()=="3"
        assert q("SELECT count(*) FROM hft.stock_account WHERE item_code='HF133-SERIAL' AND serial_key='SERIAL1' AND qty_micro>0;").stdout.strip()=="1"
        assert q("SELECT count(*) FROM hft.serial_registry WHERE serial_no='SERIAL1';").stdout.strip()=="1"
        assert q("SELECT count(*) FROM hft.item_version_catalog WHERE item_code='HF138-STOCK' AND version_code='STOCK' AND identity_kind='STOCK' AND state='ACTIVE';").stdout.strip()=="1"
        assert q("SELECT count(*) FROM hft.item_version_catalog WHERE item_code='HF138-REVISION' AND version_code='REV-A' AND identity_kind='STOCK_REVISION' AND state='ACTIVE' AND phase1_creation_request_id<>phase1_state_request_id;").stdout.strip()=="1"
        assert q("SELECT count(*) FROM hft.item_version_catalog WHERE identity_kind='LEGACY_ENGINEERING' AND phase1_creation_request_id IS NULL;").stdout.strip()=="205"
        assert q("SELECT count(*) FROM hft.stock_account WHERE item_code='HF138-STOCK' AND product_version_code='STOCK' AND location_key='HF138-BIN' AND qty_micro=2500000;").stdout.strip()=="1"
        assert q("SELECT count(*) FROM hft.stock_account WHERE item_code='HF138-REVISION' AND product_version_code='REV-A' AND location_key='HF138-BIN' AND qty_micro=1000000;").stdout.strip()=="1"
        assert q("SELECT count(*) FROM hft.location WHERE location_id='HF138-BIN' AND display_name='Renamed synthetic bin' AND version=2;").stdout.strip()=="1"
        assert q("SELECT count(*) FROM hft.warehouse WHERE warehouse_id='HF101-WH' AND name='Renamed synthetic warehouse' AND version=2;").stdout.strip()=="1"
        assert q("SELECT count(*) FROM hft_phase1.operation WHERE result->>'action' IN('CREATE_VERSION','ACTIVATE_VERSION');").stdout.strip()=="7"
        assert q("SELECT count(*) FROM hft.planning_drone_model;").stdout.strip()=="3"
        assert q("SELECT count(*) FROM hft.planning_drone_label_revision WHERE model_name='Synthetic revised drone A' AND revision_no=2;").stdout.strip()=="1"
        assert q("SELECT count(*) FROM hft.planning_bom_subject WHERE subject_kind='DRONE';").stdout.strip()=="3"
        assert q("SELECT count(*) FROM hft.planning_bom_subject WHERE subject_kind='SFG';").stdout.strip()=="1"
        assert q("SELECT count(*) FROM hft.planning_bom_revision;").stdout.strip()=="7"
        assert q("SELECT count(*) FROM hft.planning_bom_activation;").stdout.strip()=="6"
        assert q("SELECT count(*) FROM hft.planning_effective_interval_v1;").stdout.strip()=="5"
        assert q("SELECT to_regclass('hft.planning_bom_decision') IS NULL;").stdout.strip()=="t"
        assert q("SELECT count(*) FROM hft.warehouse WHERE warehouse_id='HF141-WH' AND site_id='HF101-SITE';").stdout.strip()=="1"
        assert q("SELECT count(*) FROM hft_app_roles.assignment WHERE warehouse_id='HF141-WH' AND employee_id='HF101-OWNER' AND snapshot->'periods'->0->'roles' @> '[\"OWNER_ADMIN\"]'::jsonb;").stdout.strip()=="1"
        assert q("SELECT count(*) FROM hft_app_roles.assignment_event WHERE warehouse_id='HF141-WH' AND employee_id='HF101-OWNER';").stdout.strip()=="1"
        assert q("SELECT count(*) FROM hft.item_version_catalog WHERE item_code='HF141-RETIRE' AND version_code='STOCK' AND state='RETIRED';").stdout.strip()=="1"
        assert q("SELECT count(*) FROM hft.stock_command WHERE item_code='HF141-RETIRE';").stdout.strip()=="2"
        assert q("SELECT count(*) FROM hft.stock_account WHERE item_code='HF141-RETIRE' AND qty_micro<>0;").stdout.strip()=="0"
        assert q("SELECT count(*) FROM hft.location WHERE warehouse_id='HF141-WH' AND location_id='HF141-UNUSED' AND active AND parent_location_id='HF141-RACK2' AND version=4;").stdout.strip()=="1"
        assert q("SELECT count(*) FROM hft.employee_custody WHERE recipient_home_entity_id='HF133-DD' AND employee_id='HF133-COUNTER' AND issued_micro=returned_micro;").stdout.strip()=="2"
        assert q("SELECT count(*) FROM hft.material_issue WHERE recipient_home_entity_id='HF133-DD' AND employee_id='HF133-COUNTER';").stdout.strip()=="2"
        assert q("SELECT count(*) FROM hft.employee WHERE legal_entity_id='HF101-HFT' AND employee_id='HF133-COUNTER';").stdout.strip()=="0"
        assert q("SELECT count(*) FROM hft.stock_account WHERE recipient_home_entity_id='HF133-DD' AND account_kind='CUSTODY' AND qty_micro=0;").stdout.strip()=="2"
        assert q("SELECT count(*) FROM hft.serial_registry WHERE item_code='HF145-COMBINED' AND batch_no='LOT-145';").stdout.strip()=="2"
        assert q("SELECT count(*) FROM hft.stock_command WHERE item_code='HF145-COMBINED';").stdout.strip()=="8"
        assert q("SELECT count(*) FROM hft.stock_account sa JOIN hft.serial_registry sr ON (sr.legal_entity_id,sr.item_code,sr.serial_no)=(sa.legal_entity_id,sa.item_code,sa.serial_key) WHERE sa.batch_key<>sr.batch_no;").stdout.strip()=="0"
        assert q("SELECT count(*) FROM hft.stock_command c JOIN hft.serial_registry sr USING(legal_entity_id,item_code,serial_no) WHERE c.batch_no<>sr.batch_no;").stdout.strip()=="0"
        assert q("SELECT count(*) FROM hft.serial_registry WHERE item_code='HF145-COMBINED' AND serial_no='HF145-SERIAL1' AND batch_no='LOT-145' AND state='AVAILABLE' AND warehouse_id='HF136-WH';").stdout.strip()=="1"
        assert q("SELECT count(*) FROM hft_qr_media.label WHERE identity->>'itemCode'='HF145-COMBINED';").stdout.strip()=="3"
        for statement,marker in [
           ("UPDATE hft.serial_registry SET batch_no='ALTERED',version=version+1 WHERE item_code='HF145-COMBINED';","HF137_SERIAL_IDENTITY_IMMUTABLE"),
           ("UPDATE hft.stock_account SET qty_micro=qty_micro+1 WHERE item_code='HF133-BATCH';","ACCOUNT_LEDGER_RECONSTRUCTION_FAILED"),
           ("UPDATE hft.stock_command SET approval_id='false';","IMMUTABLE_HFT_FACT"),
           ("UPDATE hft_phase1_inventory.operation SET result='{}'::jsonb;","HF133_OPERATION_IMMUTABLE"),
           ("UPDATE hft.opening_count_line SET counted_micro=counted_micro+1;","HF133_OPENING_SOURCE_IMMUTABLE"),
           ("UPDATE hft.grn_line SET accepted_micro=accepted_micro+1 WHERE accepted_micro<ordered_micro;","GRN_ACCEPTED_QTY_NOT_BACKED_BY_POSTED_RECEIPTS"),
           ("UPDATE hft.supplier_invoice_line SET item_code='HF133-BATCH' WHERE item_code='HF134-RECV';","HF134_SOURCE_IMMUTABLE"),
           ("UPDATE hft.material_issue SET purpose='altered';","HF135_SOURCE_IMMUTABLE"),
           ("UPDATE hft.employee_custody SET returned_micro=returned_micro+1,version=version+1 WHERE returned_micro<issued_micro;","HF135_CUSTODY_RECONSTRUCTION_DENIED"),
           ("UPDATE hft.serial_registry SET state='MISSING',version=version+1 WHERE serial_no='SERIAL1';","HF137_MISSING_STATE_DENIED"),
           ("UPDATE hft.serial_registry SET serial_no='ALTERED',version=version+1 WHERE serial_no='SERIAL1';","HF137_SERIAL_IDENTITY_IMMUTABLE"),
           ("UPDATE hft.item_version_catalog SET version_code='ALTERED' WHERE item_code='HF138-STOCK';","HF138_VERSION_IMMUTABLE"),
           ("DELETE FROM hft.item_version_catalog WHERE item_code='HF133-BATCH';","HF138_VERSION_IMMUTABLE"),
           ("UPDATE hft.planning_bom_line SET quantity_micro=quantity_micro+1;","IMMUTABLE_HFT_FACT"),
           ("DELETE FROM hft.planning_bom_activation;","IMMUTABLE_HFT_FACT")]:
            denied=q(statement,check=False)
            assert denied.returncode and marker in denied.stderr,denied.stderr
        denied=q("SELECT * FROM hft.stock_account;",user="hft_r1_phase1_inventory_np_login",check=False)
        assert denied.returncode and "permission denied" in denied.stderr
        print("HF145_COMBINED_TRACKING_READBACK=PASS; 45 commands, 90 entries, 45 seals, immutable original batch association and native registered QR labels",flush=True)
        assert q("SELECT count(*) FROM hft.item WHERE item_code='HF147-ITEM' AND description='Updated synthetic item';").stdout.strip()=="1"
        assert q("SELECT count(*) FROM hft.item_version_catalog WHERE item_code='HF147-ITEM' AND version_code='STOCK' AND state='ACTIVE';").stdout.strip()=="1"
        assert q("SELECT count(*) FROM hft.supplier WHERE supplier_id='HF147-SUP' AND legal_name='Updated synthetic supplier';").stdout.strip()=="1"
        print("HF147_SCOPED_MASTER_READBACK=PASS",flush=True)
        assert q("SELECT count(*) FROM hft_phase1.host_assignment WHERE employee_id='HF133-MANAGER' AND host_warehouse='HF101-WH' AND NOT active AND revision=4 AND ordinary_roles=ARRAY['PLANNING_VIEWER'];").stdout.strip()=="1"
        assert q("SELECT count(*) FROM hft_phase1.operation WHERE result->>'action'='SHARE_ROLE' AND result->>'code'='HF133-MANAGER' AND result->'after'->'ordinary_roles' @> '[\"PLANNING_VIEWER\",\"STORES_IN_CHARGE\"]'::jsonb;").stdout.strip()=="1"
        print("HF149_ROLE_SET_READBACK=PASS; compatible multi-role assignment, revision changes and full revocation persisted",flush=True)
        assert q("SELECT count(*) FROM hft_qr_media.label WHERE identity->>'itemCode'='HF147-ITEM' AND warehouse_id='HF101-WH';").stdout.strip()=="1"
        assert q("SELECT count(*) FROM hft_qr_media.label_event e JOIN hft_qr_media.label l ON l.code=e.code WHERE l.identity->>'itemCode'='HF147-ITEM' AND e.action='REPRINT';").stdout.strip()=="1"
        assert q("SELECT count(*) FROM hft_qr_media.label_event e JOIN hft_qr_media.label l ON l.code=e.code WHERE l.identity->>'itemCode'='HF147-ITEM' AND e.action='REVOKE';").stdout.strip()=="0"
        denied=q("SELECT * FROM hft_phase1.host_assignment;",user="hft_r1_qr_media_np_login",check=False)
        assert denied.returncode and "permission denied" in denied.stderr
        print("HF150_SHARED_QR_READBACK=PASS",flush=True)
        assert q("SELECT count(*) FROM hft_phase1.inventory_source_snapshot;").stdout.strip()=="1"
        denied=q("UPDATE hft_phase1.inventory_source_snapshot SET captured_by='changed';",check=False)
        assert denied.returncode and "HF132_AUDIT_IMMUTABLE" in denied.stderr
        denied=q("SELECT * FROM hft_phase1.inventory_source_snapshot;",user="hft_r1_phase1_np_login",check=False)
        assert denied.returncode and "permission denied" in denied.stderr
        assert q("SELECT count(*) FROM hft.item WHERE item_code='HF152-DRAFT';").stdout.strip()=="0"
        print("HF152_SOURCE_RECONCILIATION_READBACK=PASS",flush=True)
        assert q("SELECT count(*) FROM hft_phase1.sfg_source_snapshot;").stdout.strip()=="1"
        denied=q("UPDATE hft_phase1.sfg_source_snapshot SET captured_by='changed';",check=False)
        assert denied.returncode and "HF132_AUDIT_IMMUTABLE" in denied.stderr
        denied=q("SELECT * FROM hft_phase1.sfg_source_snapshot;",user="hft_r1_phase1_np_login",check=False)
        assert denied.returncode and "permission denied" in denied.stderr
        print("HF154_SFG_READBACK=PASS",flush=True)
        assert q("SELECT count(*) FROM hft_phase1.operation WHERE result->>'kind'='DISPATCH_DOCUMENT' AND result->>'action'='DISPATCH_DRAFT_SAVE';").stdout.strip()=="3"
        assert q("SELECT count(*) FROM hft_phase1.operation WHERE result->>'kind'='DISPATCH_DOCUMENT' AND result->'after'->>'stockChanged'='false';").stdout.strip()=="3"
        print("HF156_DISPATCH_DOCUMENT_READBACK=PASS",flush=True)
        assert q("SELECT count(*) FROM hft_phase1.supplier_contact_revision WHERE supplier_id='HF158-SUP';").stdout.strip()=="3"
        assert q("SELECT count(*) FROM hft_phase1.supplier_contact_revision WHERE supplier_id='HF158-SUP' AND supplier_version=3 AND mobile='1234567890' AND email='supplier@example.invalid' AND gst_number='06ABCDE1234F1Z9';").stdout.strip()=="1"
        denied=q("UPDATE hft_phase1.supplier_contact_revision SET mobile='9999999999';",check=False)
        assert denied.returncode and "HF132_AUDIT_IMMUTABLE" in denied.stderr
        denied=q("SELECT * FROM hft_phase1.supplier_contact_revision;",user="hft_r1_phase1_np_login",check=False)
        assert denied.returncode and "permission denied" in denied.stderr
        assert q("SELECT has_table_privilege('hft_r1_phase1_owner','hft.stock_command','SELECT');").stdout.strip()=="f"
        assert q("SELECT has_column_privilege('hft_r1_phase1_owner','hft.stock_command','kind','SELECT');").stdout.strip()=="t"
        print("HF162_SUPPLIER_CONTACT_TABLE=PASS; persisted create and edit revisions, immutable data, restricted runtime",flush=True)
        review=json.dumps({'schema':'OPENING_V1','opening':[{'name':'Held part','quantity':'450','condition':'','row':3}],'movements':[]})
        seed="INSERT INTO hft_phase1.opening_review(host_entity,host_site,host_warehouse,source_revision,source_sha256,review_sha256,document) SELECT 'HF101-HFT','HF101-SITE','HF101-WH','2026-12-15',repeat('a',64),encode(sha256(convert_to(d,'UTF8')),'hex'),d FROM (SELECT '"+review+"'::text AS d) args;"
        q(seed)
        assert q(seed,check=False).returncode
        assert 'HF132_AUDIT_IMMUTABLE' in q("UPDATE hft_phase1.opening_review SET document='{}';",check=False).stderr
        assert 'permission denied' in q("SELECT * FROM hft_phase1.opening_review;",user="hft_r1_phase1_np_login",check=False).stderr
        assert "HF170_BASELINE_DENIED" in q(hf170reverse,check=False).stderr
        q(hf188reverse)
        q(hf187reverse)
        q(hf183reverse)
        q(hf176reverse)
        q(hf174reverse)
        assert "HF170_HAS_ACTIVITY" in q(hf170reverse,check=False).stderr
        q(hf174forward)
        q(hf176forward)
        q(hf183forward)
        q(hf187forward)
        q(hf188forward)
        def dispatch_series(name):
            sql=(ROOT/"review-candidates/hf198-operational-dispatch"/name).read_text()
            for begin,finish in [('target','source'),('owner','patch'),('restore','verify')]:
                sql=sql.split('-- '+begin)[0]+sql.split('-- '+finish)[1]
            q(fixture_guard+sql)
        dispatch_series("apply.sql")
        dispatch_series("rollback.sql")
        dispatch_series("apply.sql")
        q(count_forward)
        worker=subprocess.run(["node","--experimental-strip-types",str(ROOT/"tests/postgres/hf165_assembly_dispatch_worker.mjs")],input=json.dumps({"db":DB,"oid":oid,"socket":socket_dir}),text=True,capture_output=True,cwd=ROOT,timeout=120)
        print(worker.stdout,flush=True)
        if worker.returncode:raise RuntimeError(worker.stderr[-6500:])
        q(count_reverse)
        for table,expected_count in [('stock_command',51),('stock_entry',102),('audit_outbox',51),('stock_command_seal',51),('stock_command_outcome',51)]:
            assert q("SELECT count(*) FROM hft."+table).stdout.strip()==str(expected_count)
        assert q("SELECT count(*) FROM (SELECT command_id FROM hft.stock_entry GROUP BY command_id HAVING count(*)<>2 OR sum(qty_delta_micro)<>0) x;").stdout.strip()=="0"
        assert q("SELECT count(*) FROM hft_phase1_inventory.operation WHERE action IN('BUILD','SHIP')").stdout.strip()=="4"
        assert q("SELECT count(DISTINCT result->'challan'->>'number') FROM hft_phase1_inventory.operation WHERE action='SHIP'").stdout.strip()=="3"
        assert q("SELECT count(DISTINCT result->'challan'->>'invoiceLockId') FROM hft_phase1_inventory.operation WHERE action='SHIP'").stdout.strip()=="3"
        before183=q("SELECT jsonb_build_array((SELECT count(*) FROM hft.stock_account),(SELECT count(*) FROM hft.stock_command),(SELECT count(*) FROM hft_phase1_inventory.operation));").stdout.strip()
        q(hf183reverse)
        q(hf183forward)
        assert q("SELECT jsonb_build_array((SELECT count(*) FROM hft.stock_account),(SELECT count(*) FROM hft.stock_command),(SELECT count(*) FROM hft_phase1_inventory.operation));").stdout.strip()==before183
        print("HF183_REPLAY=PASS rollback and replay preserved every stock and operation count",flush=True)
        q(hf183reverse)
        assert "HF188_HAS_ACTIVITY" in q(hf188reverse,check=False).stderr
        assert "HF187_BASELINE_DENIED" in q(hf187reverse,check=False).stderr
        assert q("SELECT count(*) FROM hft_phase1.operation WHERE result->>'kind'='DISPATCH_EWAY' AND length(result#>>'{after,number}')=14").stdout.strip()=="1"
        assert q("SELECT count(*) FROM hft_phase1.operation WHERE result->>'kind'='EWAY_TRIAL' AND length(result#>>'{after,number}')=14").stdout.strip()=="3"
        print("HF188_READBACK=PASS both lengths, no downgrade with new records",flush=True)
        assert "HF176_BASELINE_DENIED" in q(hf176reverse,check=False).stderr
        q(hf183forward)
        assert "HF174_BASELINE_DENIED" in q(hf174reverse,check=False).stderr
        assert q("SELECT count(*) FROM hft_phase1.operation WHERE result->>'kind'='DISPATCH_EWAY' AND result->'after'->>'status'='EXTERNAL_UNVERIFIED'").stdout.strip()=="3"
        assert "HF169_BASELINE_DENIED" in q(hf169reverse,check=False).stderr
        assert q("SELECT count(*) FROM hft_phase1.operation WHERE invoice_attachment IS NOT NULL AND encode(sha256(invoice_attachment),'hex')=result->'after'->'source'->>'sha256';").stdout.strip()=="1"
        assert q("SELECT has_function_privilege('hft_r1_phase1_inventory_np_login','hft_phase1_inventory.fulfil_v1(jsonb,jsonb)','EXECUTE')").stdout.strip()=="f"
        print("HF165_INDEPENDENT_READBACK=PASS",flush=True)
        q(count_forward)
        worker=subprocess.run(["node","--experimental-strip-types",str(ROOT/"tests/postgres/v13013_count_absent_batch_worker.mjs")],input=json.dumps({"db":DB,"oid":oid,"socket":socket_dir}),text=True,capture_output=True,cwd=ROOT,timeout=120)
        print(worker.stdout,flush=True)
        if worker.returncode:raise RuntimeError(worker.stderr[-6500:])
        for table,expected_count in [('stock_command',52),('stock_entry',104),('audit_outbox',52),('stock_command_seal',52),('stock_command_outcome',52)]:
            assert q("SELECT count(*) FROM hft."+table).stdout.strip()==str(expected_count)
        assert q("SELECT count(*) FROM hft.stock_account WHERE batch_key='V13013-FIX' AND item_code='HF133-BATCH' AND location_key='BIN2' AND qty_micro=48000000 AND version=1;").stdout.strip()=="1"
        assert q("SELECT count(*) FROM hft.stock_command WHERE kind='COUNT_ADJUSTMENT' AND batch_no='V13013-FIX';").stdout.strip()=="1"
        assert q("SELECT count(*) FROM (SELECT command_id FROM hft.stock_entry GROUP BY command_id HAVING count(*)<>2 OR sum(qty_delta_micro)<>0) x;").stdout.strip()=="0"
        assert "V13013_HAS_ACTIVITY" in q(count_reverse,check=False).stderr
        print("V13013_INDEPENDENT_READBACK=PASS; 52 commands, 104 entries, 52 seals, exact 48 units",flush=True)
        return
'''
exec(compile(src.replace(anchor,anchor+test),str(original),"exec"),{"__file__":str(original),"__name__":"__main__"})

