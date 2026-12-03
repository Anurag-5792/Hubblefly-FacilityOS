"""HF108 repeat and correct canonical unposted receipt sources; disposable PG18 only."""
import base64,hashlib,importlib.util,json,struct,time,uuid,zlib
from pathlib import Path
ROOT=Path(__file__).resolve().parents[2]
spec=importlib.util.spec_from_file_location("fixture",ROOT/"tests/postgres/hf101_employee_login_fixture.py")
f=importlib.util.module_from_spec(spec);spec.loader.exec_module(f)
f.DB="hft_r1_disposable_hf108"
f.C="hf108-"+uuid.uuid4().hex[:12]
def q(s,db=None,user='postgres',check=True):return f.q(s,db=f.DB if db is None else db,user=user,check=check)
def need(p):assert p.returncode==0,p.stderr
def quoted(value):return "'"+value.replace("'","''")+"'"
def data(p,actor="OWNER",warehouse="HF102-WH",login=1):
    a="HF102-"+actor
    return "SELECT hft_grn_workflow.receiving_v2('HF102-HFT',"+quoted(a)+","+quoted(a+"-SUB")+","+quoted(a+"-PERSON")+","+str(login)+",1,'HF102-SITE',"+quoted(warehouse)+","+quoted(json.dumps(p))+"::jsonb);"
def call(p,actor="OWNER",warehouse="HF102-WH",login=1,denied=None):
    # A session-level role fence precedes the SERIALIZABLE transaction.
    s="SELECT pg_advisory_lock(1212568624,77);\nBEGIN ISOLATION LEVEL SERIALIZABLE;\n"+data(p,actor,warehouse,login)+"\nCOMMIT;"
    out=q(s,user="hft_r1_grn_workflow_np_login",check=False)
    if denied:
        assert out.returncode and denied in out.stderr,out.stderr
        return
    need(out);return json.loads(out.stdout.strip().splitlines()[-1])
def png(rgb):
    def chunk(t,d):
        return struct.pack(">I",len(d))+t+d+struct.pack(">I",zlib.crc32(t+d)&0xffffffff)
    return b"\x89PNG\r\n\x1a\n"+chunk(b"IHDR",struct.pack(">IIBBBBB",128,128,8,2,0,0,0))+chunk(b"IDAT",zlib.compress((b"\x00"+bytes(rgb)*128)*128))+chunk(b"IEND",b"")
def capture(raw,prev=""):
    return {"action":"CAPTURE","itemCode":"PART1","productVersion":"V1","photoRole":"PRIMARY","expectedPreviousId":prev,"imageBase64":base64.b64encode(raw).decode(),"mimeType":"image/png","width":128,"height":128,"sha256":hashlib.sha256(raw).hexdigest(),"rightsEvidenceSha256":"c"*64}
def assignment(emp,roles):
    a={"employeeId":emp,"scope":{"legalEntityId":"HF102-HFT","siteId":"HF102-SITE","warehouseId":"HF102-WH"},"revision":1,"revokedFrom":None,"periods":[{"from":"2020-01-01T00:00:00.000Z","to":None,"roles":roles}]}
    req=str(uuid.uuid4());ev={"requestId":req,"after":a,"actorSubject":"FIXTURE","actorSessionId":"FIXTURE","reason":"Synthetic qualification only"}
    q("BEGIN; INSERT INTO hft_app_roles.assignment VALUES('HF102-HFT','HF102-SITE','HF102-WH',"+quoted(emp)+",1,"+quoted(json.dumps(a))+"); INSERT INTO hft_app_roles.assignment_event(request_id,legal_entity_id,site_id,warehouse_id,employee_id,revision,event,event_sha256) VALUES("+quoted(req)+",'HF102-HFT','HF102-SITE','HF102-WH',"+quoted(emp)+",1,"+quoted(json.dumps(ev))+",repeat('a',64)); COMMIT;")
def main():
    try:
        f.run("run","-d","--rm","--network","none","--name",f.C,"-e","POSTGRES_HOST_AUTH_METHOD=trust","postgres:18.7")
        for _ in range(60):
            if f.run("exec",f.C,"pg_isready","-U","postgres",check=False).returncode==0:break
            time.sleep(1)
        else:raise RuntimeError("fixture startup")
        q("CREATE DATABASE "+f.DB,db="postgres")
        assert q("SHOW server_version_num;").stdout.strip()=="180007"
        # Reuse exact frozen source to construct fixture only. No repeated HF100/HF101 campaign.
        manifest=json.loads((ROOT/"db/migrations/manifest.v1.json").read_text())
        for m in manifest["migrations"]:
            raw=(ROOT/"db/migrations"/m["file"]).read_bytes();assert hashlib.sha256(raw).hexdigest()==m["sha256"];q(raw.decode())
        role=(ROOT/"db/security/HFT-R1-APP-ROLE-ASSIGNMENT-NONEXECUTABLE.sql").read_text()
        stop="DO $STOP_APP_ROLE_ASSIGNMENT$ BEGIN\n RAISE EXCEPTION 'HFT_APP_ROLE_BACKEND_INSTALLATION_NOT_ADMITTED';\nEND $STOP_APP_ROLE_ASSIGNMENT$;"
        assert role.count(stop)==1;q(role.replace(stop,""))
        h=(ROOT/"review-candidates/hf101-employee-login/10-employee-login.NONEXECUTABLE.sql").read_text()
        stop="DO $STOP_HF101$ BEGIN\n RAISE EXCEPTION 'HF101_EMPLOYEE_LOGIN_INSTALLATION_NOT_ADMITTED';\nEND $STOP_HF101$;"
        assert h.count(stop)==1
        q("CREATE ROLE hft_r1_employee_login_owner NOLOGIN NOINHERIT; GRANT CREATE ON DATABASE "+f.DB+" TO hft_r1_employee_login_owner; GRANT USAGE ON SCHEMA hft,hft_app_roles TO hft_r1_employee_login_owner; GRANT SELECT ON hft.employee,hft.legal_entity,hft.site,hft.warehouse,hft_app_roles.identity_binding,hft_app_roles.scope_lock,hft_app_roles.assignment TO hft_r1_employee_login_owner; GRANT REFERENCES ON hft_app_roles.identity_binding TO hft_r1_employee_login_owner;")
        q("SET ROLE hft_r1_employee_login_owner;\n"+h.replace(stop,"")+"\nRESET ROLE;")
        q("REVOKE CREATE ON DATABASE "+f.DB+" FROM hft_r1_employee_login_owner;")
        q("CREATE ROLE hft_r1_p3_master_owner NOLOGIN; CREATE ROLE hft_r1_p3_master_runtime NOLOGIN;")
        q((ROOT/"db/security/HFT-R1-ITEM-VERSION-PHOTOS-REVIEW.sql").read_text())
        primary=(ROOT/"review-candidates/hf102-qr-media/20-effective-primary.NONEXECUTABLE.sql").read_text()
        stop="DO $STOP_HF102_PRIMARY$ BEGIN RAISE EXCEPTION 'HF102_PRIMARY_INSTALLATION_NOT_ADMITTED'; END $STOP_HF102_PRIMARY$;"
        p=q(primary,check=False);assert p.returncode and "HF102_PRIMARY_INSTALLATION_NOT_ADMITTED" in p.stderr
        assert primary.count(stop)==1;q(primary.replace(stop,""))
        q("""
INSERT INTO hft.legal_entity(id,name) VALUES('HF102-HFT','Synthetic company');
INSERT INTO hft.site VALUES('HF102-HFT','HF102-SITE','Synthetic site',true);
INSERT INTO hft.warehouse(legal_entity_id,warehouse_id,site_id,name) VALUES('HF102-HFT','HF102-WH','HF102-SITE','Fixture warehouse'),('HF102-HFT','HF102-WH2','HF102-SITE','Other fixture warehouse');
INSERT INTO hft.location(legal_entity_id,warehouse_id,location_id) VALUES('HF102-HFT','HF102-WH','BIN1');
INSERT INTO hft.item(legal_entity_id,item_code,uom,control_type) VALUES('HF102-HFT','PART1','EA','NONE');
INSERT INTO hft.item_version_catalog(legal_entity_id,item_code,version_code,state,created_by) VALUES('HF102-HFT','PART1','V1','ACTIVE','FIXTURE'),('HF102-HFT','PART1','V0','RETIRED','FIXTURE');
INSERT INTO hft.employee(legal_entity_id,employee_id,site_id,full_name,department,designation,active) VALUES
 ('HF102-HFT','HF102-OWNER','HF102-SITE','Synthetic owner','QA','Fixture',true),('HF102-HFT','HF102-VIEWER','HF102-SITE','Synthetic viewer','QA','Fixture',true);
INSERT INTO hft_app_roles.identity_binding VALUES ('HF102-OWNER-SUB','HF102-HFT','HF102-OWNER','HF102-OWNER-PERSON',true),('HF102-VIEWER-SUB','HF102-HFT','HF102-VIEWER','HF102-VIEWER-PERSON',true);
INSERT INTO hft_app_roles.scope_lock(legal_entity_id,site_id,warehouse_id) VALUES('HF102-HFT','HF102-SITE','HF102-WH'),('HF102-HFT','HF102-SITE','HF102-WH2');
INSERT INTO hft_employee_login.employee_login_registration(legal_entity_id,employee_id,subject,person_id,email,google_subject)
 VALUES('HF102-HFT','HF102-OWNER','HF102-OWNER-SUB','HF102-OWNER-PERSON','owner@example.invalid','10001'),('HF102-HFT','HF102-VIEWER','HF102-VIEWER-SUB','HF102-VIEWER-PERSON','viewer@example.invalid','10002');
""")
        assignment("HF102-OWNER",["OWNER_ADMIN"]);assignment("HF102-VIEWER",["VIEWER"])
        # Use the actual role catalog and invoice/GRN tables, not a separate ledger.
        for name,roles in [("BUYER",["PROCUREMENT","QC_INSPECTOR"]),("QC",["QC_INSPECTOR"]),("CHECKER",["STORES_CHECKER"])]:
            emp="HF102-"+name
            q("INSERT INTO hft.employee(legal_entity_id,employee_id,site_id,full_name,department,designation,active) VALUES('HF102-HFT',"+quoted(emp)+",'HF102-SITE','Fixture employee','QA','Fixture',true);"
              +"INSERT INTO hft_app_roles.identity_binding VALUES("+quoted(emp+"-SUB")+",'HF102-HFT',"+quoted(emp)+","+quoted(emp+"-PERSON")+",true);"
              +"INSERT INTO hft_employee_login.employee_login_registration(legal_entity_id,employee_id,subject,person_id,email,google_subject) VALUES('HF102-HFT',"+quoted(emp)+","+quoted(emp+"-SUB")+","+quoted(emp+"-PERSON")+","+quoted(name.lower()+"@example.invalid")+","+quoted({"BUYER":"20001","QC":"20002","CHECKER":"20003"}[name])+");")
            assignment(emp,roles)
        q("""
INSERT INTO hft.supplier(legal_entity_id,supplier_id,legal_name,active) VALUES('HF102-HFT','SUP1','Synthetic supplier',true);
INSERT INTO hft.item(legal_entity_id,item_code,uom,control_type) VALUES('HF102-HFT','PART2','EA','SERIAL');
INSERT INTO hft.item_version_catalog(legal_entity_id,item_code,version_code,state,created_by) VALUES('HF102-HFT','PART2','V2','ACTIVE','FIXTURE');
INSERT INTO hft.supplier_invoice(id,legal_entity_id,supplier_id,invoice_key,invoice_date,status) VALUES('11111111-1111-4111-8111-111111111111','HF102-HFT','SUP1','INV1','2026-11-01','VERIFIED'),('33333333-3333-4333-8333-333333333333','HF102-HFT','SUP1','HOLD1','2026-11-01','HOLD');
INSERT INTO hft.supplier_invoice_line(id,invoice_id,legal_entity_id,line_no,item_code,authorized_micro) VALUES('22222222-2222-4222-8222-222222222221','11111111-1111-4111-8111-111111111111','HF102-HFT',1,'PART1',10000000),('22222222-2222-4222-8222-222222222222','11111111-1111-4111-8111-111111111111','HF102-HFT',2,'PART2',3000000);
CREATE ROLE hft_r1_grn_workflow_owner NOLOGIN NOINHERIT;
CREATE ROLE hft_r1_grn_workflow_np_login LOGIN NOINHERIT;
""")
        q("GRANT CREATE ON DATABASE "+f.DB+" TO hft_r1_grn_workflow_owner;")
        q("""GRANT USAGE ON SCHEMA hft,hft_app_roles,hft_employee_login TO hft_r1_grn_workflow_owner;
GRANT SELECT ON hft.item,hft.item_version_catalog,hft.warehouse,hft.supplier,hft.supplier_invoice,hft.supplier_invoice_line,hft.grn,hft.grn_line,hft.grn_partial_receipt,hft.stock_command,hft_app_roles.scope_lock TO hft_r1_grn_workflow_owner;
GRANT INSERT ON hft.grn,hft.grn_line TO hft_r1_grn_workflow_owner;
GRANT REFERENCES ON hft.grn,hft.grn_line,hft.item_version_catalog,hft_app_roles.scope_lock TO hft_r1_grn_workflow_owner;
GRANT EXECUTE ON FUNCTION hft_employee_login.employee_login_context_v1(text,text,text,text,bigint,bigint),hft.assert_grn_receipt_cumulative_v2(uuid) TO hft_r1_grn_workflow_owner;""")
        src=(ROOT/"review-candidates/hf105-grn-qc/10-grn-qc.NONEXECUTABLE.sql").read_text()
        stop="DO $STOP_HF105$ BEGIN RAISE EXCEPTION 'HF105_GRN_QC_INSTALLATION_NOT_ADMITTED'; END $STOP_HF105$;"
        p=q(src,check=False);assert p.returncode and "HF105_GRN_QC_INSTALLATION_NOT_ADMITTED" in p.stderr
        assert src.count(stop)==1
        q("SET ROLE hft_r1_grn_workflow_owner;\n"+src.replace(stop,"")+"\nRESET ROLE;")
        q("REVOKE CREATE ON DATABASE "+f.DB+" FROM hft_r1_grn_workflow_owner; GRANT USAGE ON SCHEMA hft_grn_workflow TO hft_r1_grn_workflow_np_login; GRANT EXECUTE ON FUNCTION hft_grn_workflow.dispatch_v1(text,text,text,text,bigint,bigint,text,text,jsonb) TO hft_r1_grn_workflow_np_login;")
        # Install HF106 on top of the exact HF105 migration and canonical tables.
        # Only INSERT invoice fields and status-column UPDATE; no supplier,
        # received counter, partial receipt or stock writes.
        q("""GRANT SELECT ON hft.invoice_line_receipt_reconstruction_v2 TO hft_r1_grn_workflow_owner;
GRANT INSERT(id,legal_entity_id,supplier_id,invoice_key,invoice_date,status) ON hft.supplier_invoice TO hft_r1_grn_workflow_owner;
GRANT INSERT(id,invoice_id,legal_entity_id,line_no,item_code,authorized_micro) ON hft.supplier_invoice_line TO hft_r1_grn_workflow_owner;
GRANT REFERENCES ON hft.supplier_invoice,hft.supplier_invoice_line TO hft_r1_grn_workflow_owner;""")
        ext=(ROOT/"review-candidates/hf106-receiving/10-receiving.NONEXECUTABLE.sql").read_text()
        stop="DO $STOP_HF106$ BEGIN RAISE EXCEPTION 'HF106_RECEIVING_INSTALLATION_NOT_ADMITTED'; END $STOP_HF106$;"
        assert ext.count(stop)==1
        stopped=q(ext,check=False);assert stopped.returncode and "HF106_RECEIVING_INSTALLATION_NOT_ADMITTED" in stopped.stderr
        q("SET ROLE hft_r1_grn_workflow_owner;\n"+ext.replace(stop,"")+"\nRESET ROLE;")
        q("REVOKE EXECUTE ON FUNCTION hft_grn_workflow.dispatch_v1(text,text,text,text,bigint,bigint,text,text,jsonb) FROM hft_r1_grn_workflow_np_login; GRANT EXECUTE ON FUNCTION hft_grn_workflow.receiving_v2(text,text,text,text,bigint,bigint,text,text,jsonb) TO hft_r1_grn_workflow_np_login;")
        def cmd(action,**kw):
            return {"action":action,"requestId":str(uuid.uuid4()),"reason":"Fixture original evidence only","evidenceSha256":"c"*64,**kw}
        assert call({"action":"LOOKUP_SUPPLIER","supplierId":"SUP1"},actor="BUYER")["version"]=="1"
        call({"action":"LOOKUP_SUPPLIER","supplierId":"ABSENT"},actor="BUYER",denied="HF106_P3_ACTIVE_SUPPLIER_REQUIRED")
        invoice=cmd("SUBMIT_INVOICE",supplierId="SUP1",invoiceNumber="VERIFIED2",invoiceDate="2026-11-01",lines=[{"itemCode":"PART1","productVersion":"V1","uom":"EA","quantity":"10"},{"itemCode":"PART2","productVersion":"V2","uom":"EA","quantity":"3"}])
        call(invoice,actor="VIEWER",denied="HF106_ACTION_ROLE_DENIED")
        call(invoice,actor="BUYER",login=2,denied="HF101_EMPLOYEE_SESSION_DENIED")
        call({**invoice,"requestId":str(uuid.uuid4()),"invoiceNumber":"BAD1","lines":[{**invoice["lines"][0],"uom":"KG"}]},actor="BUYER",denied="HF106_INVOICE_VERSION_OR_UOM_DRIFT")
        call({**invoice,"requestId":str(uuid.uuid4()),"invoiceNumber":"BAD2","lines":[{**invoice["lines"][0],"productVersion":"V0"}]},actor="BUYER",denied="HF106_INVOICE_VERSION_OR_UOM_DRIFT")
        assert q("SELECT count(*) FROM hft.supplier_invoice WHERE invoice_key LIKE 'BAD%';").stdout.strip()=="0"
        submitted=call(invoice,actor="BUYER");assert submitted["invoiceStatus"]=="HOLD" and submitted["durable"] is True
        assert call(invoice,actor="BUYER")==submitted
        assert q("SELECT count(*) FROM hft.supplier_invoice WHERE invoice_key='VERIFIED2';").stdout.strip()=="0"
        call({**invoice,"reason":"Altered evidence"},actor="BUYER",denied="HF106_REQUEST_CONFLICT")
        call({"action":"LOOKUP_INVOICE","supplierId":"SUP1","invoiceNumber":"VERIFIED2"},actor="BUYER",denied="HF105_VERIFIED_INVOICE_REQUIRED")
        admission={"action":"READ_INVOICE_ADMISSION","invoiceId":submitted["invoiceId"]}
        observed=call(admission,actor="OWNER");assert observed["invoiceStatus"]=="HOLD" and observed["verified"] is False
        verify=cmd("VERIFY_INVOICE",invoiceId=submitted["invoiceId"],confirm=True)
        call(verify,actor="BUYER",denied="HF106_ACTION_ROLE_DENIED")
        call({**verify,"confirm":False},actor="OWNER",denied="HF106_CONFIRM_REQUIRED")
        q("UPDATE hft.supplier SET version=2 WHERE supplier_id='SUP1';")
        call(verify,actor="OWNER",denied="HF106_INVOICE_OR_SUPPLIER_DRIFT")
        q("UPDATE hft.supplier SET version=1 WHERE supplier_id='SUP1';")
        q("UPDATE hft.item SET version=2 WHERE item_code='PART1';")
        call(verify,actor="OWNER",denied="HF106_INVOICE_VERSION_OR_UOM_DRIFT")
        assert q("SELECT count(*) FROM hft.supplier_invoice WHERE invoice_key='VERIFIED2';").stdout.strip()=="0"
        q("UPDATE hft.item SET version=1 WHERE item_code='PART1';")
        good=call(verify,actor="OWNER");assert good["invoiceStatus"]=="VERIFIED"
        assert call(verify,actor="OWNER")==good
        call({"action":"READ_RECEIVING_REQUEST","requestId":verify["requestId"]},actor="BUYER",denied="HF106_REQUEST_UNAVAILABLE")
        assert call({"action":"READ_RECEIVING_REQUEST","requestId":verify["requestId"]},actor="OWNER")==good
        verified=call(admission,actor="OWNER");assert verified["verified"] is True and len(verified["lines"])==2
        lines=verified["lines"]
        def draft(key,rows):
            return cmd("CREATE_GRN",invoiceId=submitted["invoiceId"],physicalReceiptId=key,lines=rows)
        row={"invoiceLineId":lines[0]["invoiceLineId"],"productVersion":"V1","quantity":"6"}
        row2={"invoiceLineId":lines[1]["invoiceLineId"],"productVersion":"V2","quantity":"2"}
        one=call(draft("D1",[row,row2]),actor="BUYER");assert one["state"]=="REQUEST_RECORDED"
        call(draft("D2-BAD",[{**row,"quantity":"5"}]),actor="BUYER",denied="HF105_INVOICE_CEILING_DENIED")
        two=call(draft("D2",[{**row,"quantity":"4"}]),actor="BUYER")
        call(draft("D3-BAD",[{**row,"quantity":"0.000001"}]),actor="BUYER",denied="HF105_INVOICE_CEILING_DENIED")
        assert one["grnId"]!=two["grnId"]
        def fragment(key,quantity,result="PASS",line=1,serial=""):
            return cmd("INSPECT_FRAGMENT",grnId=one["grnId"],lineNo=line,fragmentKey=key,quantity=quantity,batchNo="",serialNo=serial,result=result,evidenceReference="QC-"+key)
        a=fragment("F1","2.5")
        call(a,actor="BUYER",denied="HF106_MAKER_INDEPENDENCE_DENIED")
        call(a,actor="VIEWER",denied="HF106_ACTION_ROLE_DENIED")
        first=call(a,actor="QC");assert first["result"]=="PASS" and first["revision"]==1
        assert call(a,actor="QC")==first
        failed=call(fragment("F2","1.5","FAIL"),actor="QC")
        call(fragment("F3","2.000001"),actor="QC",denied="HF106_FRAGMENT_CEILING_DENIED")
        third=call(fragment("F3","2"),actor="QC")
        call(fragment("S1","0.5",line=2,serial="SER1"),actor="QC",denied="HF106_TRACE_OR_QUANTITY_DENIED")
        serial=call(fragment("S1","1",line=2,serial="SER1"),actor="QC")
        call(fragment("S2","1",line=2,serial="SER1"),actor="QC",denied="HF106_DUPLICATE_OBSERVED_SERIAL")
        def step(action,prior,**kw):
            return cmd(action,fragmentId=prior["fragmentId"],expectedInspectionId=prior["inspectionId"],**kw)
        recheck=step("REINSPECT_FRAGMENT",failed,result="PASS",evidenceReference="QC-REINSPECT-F2")
        call(recheck,actor="QC",denied="HF106_REINSPECTION_AUTHORITY_REQUIRED")
        call(step("AUTHORIZE_REINSPECTION",first,confirm=True),actor="OWNER",denied="HF106_REINSPECTION_DENIED")
        call(step("AUTHORIZE_REINSPECTION",failed,confirm=True),actor="OWNER")
        nextobs=call(recheck,actor="QC");assert nextobs["revision"]==2 and nextobs["result"]=="PASS"
        call(step("CHECK_FRAGMENT",failed,confirm=True),actor="CHECKER",denied="HF106_INSPECTION_REVISION_CONFLICT")
        call(step("RELEASE_FRAGMENT",nextobs,confirm=True),actor="OWNER",denied="HF106_INDEPENDENT_CHECK_REQUIRED")
        call(step("CHECK_FRAGMENT",nextobs,confirm=True),actor="QC",denied="HF106_ACTION_ROLE_DENIED")
        call(step("CHECK_FRAGMENT",nextobs,confirm=True),actor="CHECKER")
        release=call(step("RELEASE_FRAGMENT",nextobs,confirm=True),actor="OWNER")
        assert release["stockChanged"] is False and release["postingAuthorized"] is False
        call(step("REINSPECT_FRAGMENT",nextobs,result="PASS",evidenceReference="QC-EXTRA"),actor="QC",denied="HF106_FRAGMENT_RELEASED")
        # Legacy and fragment modes cannot overlap.
        oldqc={"action":"RECORD_QC","requestId":str(uuid.uuid4()),"grnId":one["grnId"],"lineNo":1,"observedQuantity":"6","result":"PASS","evidenceReference":"LEGACY1","evidenceSha256":"c"*64}
        call(oldqc,actor="QC",denied="HF106_FRAGMENT_INSPECTION_EXISTS")
        call({**oldqc,"grnId":two["grnId"],"observedQuantity":"4","requestId":str(uuid.uuid4())},actor="QC")
        call({**fragment("LEGACY-BLOCK","1"),"grnId":two["grnId"]},actor="QC",denied="HF106_LEGACY_QC_EXISTS")
        fr=call({"action":"READ_FRAGMENTS","grnId":one["grnId"]},actor="VIEWER")
        assert len(fr["fragments"])==4 and sum(int(x["quantityMicro"]) for x in fr["fragments"] if x["lineNo"]==1)==6000000
        assert [x for x in fr["fragments"] if x["fragmentKey"]=="F2"][0]["released"] is True
        assert q("SELECT count(*) FROM hft_grn_workflow.inspection_revision;").stdout.strip()=="5"
        assert q("SELECT sum(received_micro) FROM hft.supplier_invoice_line;").stdout.strip()=="0"
        assert q("SELECT sum(accepted_micro) FROM hft.grn_line;").stdout.strip()=="0"
        for table in ("grn_partial_receipt","stock_entry","stock_command","stock_account","serial_registry"):
            assert q("SELECT count(*) FROM hft."+table+";").stdout.strip()=="0"
        for statement in ["UPDATE hft.supplier_invoice_line SET received_micro=1","INSERT INTO hft.supplier(legal_entity_id,supplier_id,legal_name) VALUES('HF102-HFT','BYPASS','Bypass')","INSERT INTO hft.grn_partial_receipt(grn_id) VALUES(gen_random_uuid())"]:
            denied=q(statement,check=False,user="hft_r1_grn_workflow_np_login");assert denied.returncode and "permission denied" in denied.stderr
        denied=q("SET ROLE hft_r1_grn_workflow_owner; UPDATE hft.supplier_invoice_line SET received_micro=1;",check=False);assert denied.returncode and "permission denied" in denied.stderr
        denied=q("UPDATE hft_grn_workflow.inspection_revision SET result='PASS';",check=False);assert denied.returncode and "HF105_IMMUTABLE_EVIDENCE" in denied.stderr
        # Construct the exact typed-source subset from original accepted SQL.
        # This is NOT installation or execution of the full protected P2 writer.
        p2=(ROOT/"db/security/HFT-R1-P2-ONE-WRITER-REVIEW.sql").read_text()
        a=p2.index("ALTER TABLE hft.grn ADD COLUMN authorization_revision");b=p2.index("-- Enforce global Hold/grant generation",a)
        q(p2[a:b])
        a=p2.index("CREATE TABLE hft.protected_stock_approval (");b=p2.index("-- P2-G11:",a)
        # Original P2 qualifying warehouse key is needed by approval FK.
        q("ALTER TABLE hft.warehouse ADD UNIQUE(legal_entity_id,warehouse_id,site_id);")
        q(p2[a:b])
        ops=(ROOT/"db/security/HFT-R1-OPS-A2-PG18-CONSOLIDATED-FORWARD-NONEXECUTABLE.sql").read_text()
        a=ops.index("ALTER TABLE hft.grn_partial_receipt\n ADD COLUMN ops_a2_item_code");b=ops.index("-- Physical receipt item",a)
        q(ops[a:b])
        a=ops.index("CREATE OR REPLACE FUNCTION hft.ops_a2_resolve_signed_grn_line_v3(");b=ops.index("REVOKE ALL ON FUNCTION hft.ops_a2_resolve_signed_grn_line_v3",a)
        q(ops[a:b])
        loc=(ROOT/"db/security/HFT-R1-P0-STORES-PERSISTENCE-REVIEW.sql").read_text()
        a=loc.index("CREATE TABLE hft.p0_location_kind (");b=loc.index("-- A COUNT epoch",a)
        q(loc[a:b])
        a=loc.index("CREATE OR REPLACE FUNCTION hft.p0_resolve_count_leaf_v1(");b=loc.index("-- COUNT is append-only evidence",a)
        q(loc[a:b])
        q("""
INSERT INTO hft.location(legal_entity_id,warehouse_id,location_id) VALUES('HF102-HFT','HF102-WH','AREA1'),('HF102-HFT','HF102-WH','BADBIN');
UPDATE hft.location SET parent_location_id='AREA1' WHERE location_id='BIN1';
INSERT INTO hft.p0_location_kind(legal_entity_id,warehouse_id,location_id,kind,certified_location_version,certified_by,certified_at) VALUES('HF102-HFT','HF102-WH','AREA1','AREA',1,'FIXTURE',clock_timestamp()),('HF102-HFT','HF102-WH','BIN1','BIN',1,'FIXTURE',clock_timestamp());
CREATE ROLE hft_engineering NOLOGIN NOINHERIT;
ALTER SCHEMA hft OWNER TO hft_engineering;
DO $owner$ DECLARE v record; BEGIN
 FOR v IN SELECT c.relname,c.relkind FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname='hft' AND c.relkind IN('r','p','v','m') LOOP
  EXECUTE format('ALTER %s hft.%I OWNER TO hft_engineering',CASE v.relkind WHEN 'v' THEN 'VIEW' WHEN 'm' THEN 'MATERIALIZED VIEW' ELSE 'TABLE' END,v.relname);
 END LOOP;
 FOR v IN SELECT p.oid::regprocedure AS sig FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='hft' LOOP
  EXECUTE format('ALTER FUNCTION %s OWNER TO hft_engineering',v.sig);
 END LOOP;
END $owner$;
GRANT USAGE ON SCHEMA hft_grn_workflow,hft_employee_login TO hft_engineering;
GRANT SELECT ON hft_grn_workflow.draft_evidence,hft_grn_workflow.line_version,hft_grn_workflow.request_event,hft_grn_workflow.receiving_event,hft_grn_workflow.inspection_fragment,hft_grn_workflow.inspection_revision,hft_grn_workflow.fragment_check,hft_grn_workflow.fragment_release TO hft_engineering;
GRANT EXECUTE ON FUNCTION hft_employee_login.employee_login_context_v1(text,text,text,text,bigint,bigint) TO hft_engineering;
GRANT REFERENCES ON hft.grn_partial_receipt TO hft_r1_grn_workflow_owner;
""")
        # Two independent released fragments, both mapped to actual certified
        # location. Initial fixture release already covers F2; release F1 now.
        call(step("CHECK_FRAGMENT",first,confirm=True),actor="CHECKER")
        call(step("RELEASE_FRAGMENT",first,confirm=True),actor="OWNER")
        ext=(ROOT/"review-candidates/hf107-receipt-source/10-canonical-receipt-source.NONEXECUTABLE.sql").read_text()
        stop="DO $STOP_HF107$ BEGIN RAISE EXCEPTION 'HF107_RECEIPT_SOURCE_INSTALLATION_NOT_ADMITTED'; END $STOP_HF107$;"
        assert ext.count(stop)==1;blocked=q(ext,check=False);assert blocked.returncode and "HF107_RECEIPT_SOURCE_INSTALLATION_NOT_ADMITTED" in blocked.stderr
        q(ext.replace(stop,""))
        q("""GRANT SELECT,INSERT ON hft_grn_workflow.receipt_issuance,hft_grn_workflow.receipt_issuance_link TO hft_engineering;
GRANT EXECUTE ON FUNCTION hft.hf107_issue_receipt_source_v1(text,text,text,text,bigint,bigint,text,text,jsonb) TO hft_r1_grn_workflow_owner;
REVOKE EXECUTE ON FUNCTION hft_grn_workflow.receiving_v2(text,text,text,text,bigint,bigint,text,text,jsonb) FROM hft_r1_grn_workflow_np_login;
GRANT EXECUTE ON FUNCTION hft_grn_workflow.receiving_v3(text,text,text,text,bigint,bigint,text,text,jsonb) TO hft_r1_grn_workflow_np_login;""")
        def source_call(p,actor="OWNER",warehouse="HF102-WH",login=1,denied=None):
            a="HF102-"+actor
            stmt="SELECT hft_grn_workflow.receiving_v3('HF102-HFT',"+quoted(a)+","+quoted(a+"-SUB")+","+quoted(a+"-PERSON")+","+str(login)+",1,'HF102-SITE',"+quoted(warehouse)+","+quoted(json.dumps(p))+"::jsonb);"
            out=q("SELECT pg_advisory_lock(1212568624,77);\nBEGIN ISOLATION LEVEL SERIALIZABLE;\n"+stmt+"\nCOMMIT;",user="hft_r1_grn_workflow_np_login",check=False)
            if denied:
                assert out.returncode and denied in out.stderr,out.stderr
                return
            need(out);return json.loads(out.stdout.strip().splitlines()[-1])
        def target(x,leaf="BIN1"):
            return {"fragmentId":x["fragmentId"],"expectedInspectionId":x["inspectionId"],"leafLocationId":leaf}
        issue=cmd("ISSUE_RECEIPT_SOURCE",grnId=one["grnId"],confirm=True,fragments=[target(first),target(nextobs)])
        source_call(issue,actor="QC",denied="HF107_CURRENT_OWNER_SCOPE_REQUIRED")
        source_call(issue,login=2,denied="HF101_EMPLOYEE_SESSION_DENIED")
        source_call(issue,warehouse="HF102-WH2",denied="HF107_CURRENT_OWNER_SCOPE_REQUIRED")
        source_call({**issue,"fragments":[target(first),target(nextobs,"BADBIN")]},denied="P0_COUNT_LOCATION_UNQUALIFIED")
        # First insert happened inside the failed transaction; all rows roll back.
        assert q("SELECT count(*) FROM hft.grn_partial_receipt;").stdout.strip()=="0"
        assert q("SELECT status FROM hft.grn WHERE id="+quoted(one["grnId"])+";").stdout.strip()=="DRAFT"
        source_call({**issue,"fragments":[target(first)]},denied="HF107_ALL_RELEASED_FRAGMENTS_REQUIRED")
        source_call({**issue,"fragments":[target(first),target(first)]},denied="HF107_FRAGMENT_SCOPE_OR_DUPLICATE")
        source_call({**issue,"fragments":[target(third)]},denied="HF107_INDEPENDENT_CHECK_REQUIRED")
        before_revision=int(q("SELECT authorization_revision FROM hft.grn WHERE id="+quoted(one["grnId"])+";").stdout.strip())
        saved=source_call(issue);assert saved["state"]=="CANONICAL_RECEIPT_SOURCE_RECORDED" and saved["durable"] and not saved["stockChanged"] and not saved["postingAuthorized"]
        assert int(saved["sourceRevision"])==before_revision+3
        assert len(saved["receipts"])==2 and {x["request"]["quantity"] for x in saved["receipts"]}=={"2.5","1.5"}
        assert source_call(issue)==saved
        assert source_call({"action":"READ_RECEIPT_SOURCE","requestId":issue["requestId"]})==saved
        source_call({**issue,"requestId":str(uuid.uuid4())},denied="HF107_UNISSUED_DRAFT_REQUIRED")
        source_call({**issue,"reason":"Changed source evidence"},denied="HF107_REQUEST_CONFLICT")
        for x in saved["receipts"]:
            p0=x["request"];assert p0["grnId"]==one["grnId"].upper() and p0["qcState"]=="ACCEPTED" and not x["posted"]
            from decimal import Decimal
            p2={"sourceDocumentId":one["grnId"],"sourceActionKey":x["sourceActionKey"],"legalEntityId":p0["legalEntityId"],"siteId":p0["siteId"],"warehouseId":p0["warehouseId"],"itemCode":p0["itemCode"],"productVersion":p0["productVersion"],"destinationLeafId":p0["leafLocationId"],"controlType":p0["controlType"],"serialNo":p0["serialNo"],"batchNo":p0["batchNo"],"inspectionEvidenceId":p0["qcEvidenceId"],"quantityMicro":str(int(Decimal(p0["quantity"])*1000000))}
            def bridge(v):return "SELECT hft.ops_a2_resolve_signed_grn_line_v3("+quoted(json.dumps(v))+"::jsonb,"+quoted(json.dumps(p2))+"::jsonb);"
            assert q(bridge(p0)).stdout.strip()==x["sourceActionKey"]
            denied=q(bridge({**p0,"leafLocationId":"BADBIN"}),check=False);assert denied.returncode and "OPS_A2_GRN_SIGNED_RAW_CANONICAL_SOURCE_MISMATCH" in denied.stderr
        assert q("SELECT count(*) FROM hft.grn_partial_receipt;").stdout.strip()=="2"
        assert q("SELECT sum(accepted_micro) FROM hft.grn_partial_receipt;").stdout.strip()=="4000000"
        assert q("SELECT sum(accepted_micro) FROM hft.grn_line;").stdout.strip()=="0"
        assert q("SELECT sum(received_micro) FROM hft.supplier_invoice_line;").stdout.strip()=="0"
        for table in ("protected_stock_approval","stock_entry","stock_command","stock_account","serial_registry"):
            assert q("SELECT count(*) FROM hft."+table+";").stdout.strip()=="0"
        denied=q("SELECT has_function_privilege(current_user,p.oid,'EXECUTE') FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='hft' AND p.proname='hf107_issue_receipt_source_v1';",user="hft_r1_grn_workflow_np_login");assert denied.stdout.strip()=="f"
        denied=q("INSERT INTO hft.grn_partial_receipt(grn_id) VALUES(gen_random_uuid());",user="hft_r1_grn_workflow_np_login",check=False);assert denied.returncode and "permission denied" in denied.stderr
        # Exact type-discriminated revision triggers work on original ISSUE
        # and RETURN headers too. No stock source or authorization created.
        q("INSERT INTO hft.material_issue(id,legal_entity_id,warehouse_id,employee_id,purpose,status,prepared_by) VALUES('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','HF102-HFT','HF102-WH','HF102-BUYER','Fixture draft','DRAFT','FIXTURE');")
        q("UPDATE hft.material_issue SET status='CHECKED' WHERE id='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';")
        assert q("SELECT authorization_revision FROM hft.material_issue WHERE id='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';").stdout.strip()=="1"
        q("UPDATE hft.material_issue SET purpose='Fixture changed purpose' WHERE id='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';")
        assert q("SELECT authorization_revision FROM hft.material_issue WHERE id='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';").stdout.strip()=="2"
        q("INSERT INTO hft.material_return(id,issue_id,condition,status,legal_entity_id,warehouse_id) VALUES('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','PENDING_INSPECTION','DRAFT','HF102-HFT','HF102-WH');")
        q("UPDATE hft.material_return SET status='INSPECTED' WHERE id='bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb';")
        assert q("SELECT authorization_revision FROM hft.material_return WHERE id='bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb';").stdout.strip()=="1"
        q("UPDATE hft.material_return SET condition='GOOD' WHERE id='bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb';")
        assert q("SELECT authorization_revision FROM hft.material_return WHERE id='bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb';").stdout.strip()=="2"
        ext=(ROOT/"review-candidates/hf108-receipt-evolution/10-receipt-evolution.NONEXECUTABLE.sql").read_text()
        stop="DO $STOP_HF108$ BEGIN RAISE EXCEPTION 'HF108_RECEIPT_EVOLUTION_NOT_ADMITTED'; END $STOP_HF108$;"
        assert ext.count(stop)==1
        blocked=q(ext,check=False);assert blocked.returncode and "HF108_RECEIPT_EVOLUTION_NOT_ADMITTED" in blocked.stderr
        q(ext.replace(stop,""))
        # HF109 focused changed-dependency witness; original HF108 path remains unchanged.
        import os,subprocess
        if os.environ.get("HF109_CATALOG_ONLY")=="1":
            subprocess.run(["node","--experimental-strip-types",str(ROOT/"tests/postgres/hf109_trigger_catalog_worker.mjs"),f.C,f.DB],check=True,timeout=120)
            return
        q("""INSERT INTO hft.location(legal_entity_id,warehouse_id,location_id,parent_location_id) VALUES('HF102-HFT','HF102-WH','BIN2','AREA1'),('HF102-HFT','HF102-WH','BIN3','AREA1');
INSERT INTO hft.p0_location_kind(legal_entity_id,warehouse_id,location_id,kind,certified_location_version,certified_by,certified_at) VALUES('HF102-HFT','HF102-WH','BIN2','BIN',1,'FIXTURE',clock_timestamp()),('HF102-HFT','HF102-WH','BIN3','BIN',1,'FIXTURE',clock_timestamp());""")
        old_revision=int(saved["sourceRevision"])
        # Later QC and independent decisions are valid for an already authorized GRN.
        source_call(step("CHECK_FRAGMENT",third,confirm=True),actor="CHECKER")
        source_call(step("RELEASE_FRAGMENT",third,confirm=True),actor="OWNER")
        source_call(step("CHECK_FRAGMENT",serial,confirm=True),actor="CHECKER")
        source_call(step("RELEASE_FRAGMENT",serial,confirm=True),actor="OWNER")
        later=cmd("ISSUE_RECEIPT_SOURCE",grnId=one["grnId"],confirm=True,fragments=[target(third),target(serial,"BADBIN")])
        source_call(later,denied="P0_COUNT_LOCATION_UNQUALIFIED")
        assert q("SELECT count(*) FROM hft.grn_partial_receipt;").stdout.strip()=="2"
        assert q("SELECT authorization_revision FROM hft.grn WHERE id="+quoted(one["grnId"])+";").stdout.strip()==str(old_revision)
        batch2=source_call({**later,"fragments":[target(third)]})
        assert int(batch2["sourceRevision"])==old_revision+1
        assert batch2["issuedSourceRevision"]==batch2["sourceRevision"]
        assert len(batch2["receipts"])==1 and batch2["receipts"][0]["request"]["quantity"]=="2"
        source_call({**later,"requestId":str(uuid.uuid4()),"fragments":[target(third)]},denied="HF107_FRAGMENT_SCOPE_OR_DUPLICATE")
        batch3=source_call(cmd("ISSUE_RECEIPT_SOURCE",grnId=one["grnId"],confirm=True,fragments=[target(serial)]))
        assert int(batch3["sourceRevision"])==old_revision+2
        # Late observed serial after prior issuance; no replay of old serial.
        late=source_call(fragment("S3","1",line=2,serial="SER3"),actor="QC")
        source_call(fragment("S4","1",line=2,serial="SER4"),actor="QC",denied="HF106_FRAGMENT_CEILING_DENIED")
        source_call(step("CHECK_FRAGMENT",late,confirm=True),actor="CHECKER")
        source_call(step("RELEASE_FRAGMENT",late,confirm=True),actor="OWNER")
        batch4=source_call(cmd("ISSUE_RECEIPT_SOURCE",grnId=one["grnId"],confirm=True,fragments=[target(late)]))
        current=int(batch4["sourceRevision"])
        assert current==old_revision+3
        original=source_call({"action":"READ_RECEIPT_SOURCE","requestId":saved["requestId"]})
        assert original["issuedSourceRevision"]==saved["sourceRevision"] and int(original["sourceRevision"])==current
        assert original["receipts"]==saved["receipts"]
        assert q("SELECT count(*) FROM hft_grn_workflow.receipt_issuance;").stdout.strip()=="4"
        assert q("SELECT sum(accepted_micro) FROM hft.grn_partial_receipt;").stdout.strip()=="8000000"
        # Original receipt source digest + evidence remains immutable. Correct
        # only destination through original checker and independent owner.
        rid=original["receipts"][0]["receiptId"]
        prop=cmd("PROPOSE_RECEIPT_CORRECTION",receiptId=rid,expectedSourceRevision=str(current),destinationLeafId="BIN2")
        source_call(prop,actor="OWNER",denied="HF108_CORRECTION_ROLE_DENIED")
        source_call(prop,actor="QC",denied="HF108_CORRECTION_ROLE_DENIED")
        source_call({**prop,"destinationLeafId":"BADBIN"},actor="CHECKER",denied="P0_COUNT_LOCATION_UNQUALIFIED")
        proposed=source_call(prop,actor="CHECKER");assert proposed["state"]=="RECEIPT_CORRECTION_PROPOSED"
        assert source_call(prop,actor="CHECKER")==proposed
        readp={"action":"READ_RECEIPT_CORRECTION","proposalId":proposed["proposalId"]}
        shown=source_call(readp,actor="OWNER")
        assert source_call(readp,actor="CHECKER")==shown
        source_call(readp,actor="QC",denied="HF108_CORRECTION_ROLE_DENIED")
        assert shown["beforeLeafId"]=="BIN1" and shown["destinationLeafId"]=="BIN2" and shown["currentLeafId"]=="BIN1" and not shown["posted"]
        stale=source_call(cmd("PROPOSE_RECEIPT_CORRECTION",receiptId=rid,expectedSourceRevision=str(current),destinationLeafId="BIN3"),actor="CHECKER")
        decision=cmd("APPROVE_RECEIPT_CORRECTION",proposalId=proposed["proposalId"],confirm=True)
        source_call(decision,actor="CHECKER",denied="HF108_CORRECTION_ROLE_DENIED")
        source_call(decision,login=2,denied="HF101_EMPLOYEE_SESSION_DENIED")
        source_call(decision,warehouse="HF102-WH2",denied="HF108_CORRECTION_ROLE_DENIED")
        applied=source_call(decision);assert applied["state"]=="RECEIPT_CORRECTION_APPLIED" and int(applied["sourceRevision"])==current+1
        assert source_call(decision)==applied
        source_call({**decision,"requestId":str(uuid.uuid4())},denied="HF108_CORRECTION_NO_CHANGE")
        source_call(cmd("APPROVE_RECEIPT_CORRECTION",proposalId=stale["proposalId"],confirm=True),denied="HF108_SOURCE_REVISION_CONFLICT")
        assert source_call(readp)["currentLeafId"]=="BIN2"
        updated=source_call({"action":"READ_RECEIPT_SOURCE","requestId":saved["requestId"]})
        assert updated["issuedSourceRevision"]==str(old_revision) and int(updated["sourceRevision"])==current+1
        changed=next(x for x in updated["receipts"] if x["receiptId"]==rid)
        assert changed["request"]["leafLocationId"]=="BIN2" and changed["request"]["quantity"]==original["receipts"][0]["request"]["quantity"]
        # Exact existing typed resolver rejects former destination and accepts
        # corrected source. This is not the protected writer/approval path.
        raw=changed["request"]
        from decimal import Decimal
        p2={"sourceDocumentId":one["grnId"],"sourceActionKey":changed["sourceActionKey"],"legalEntityId":raw["legalEntityId"],"siteId":raw["siteId"],"warehouseId":raw["warehouseId"],"itemCode":raw["itemCode"],"productVersion":raw["productVersion"],"destinationLeafId":raw["leafLocationId"],"controlType":raw["controlType"],"serialNo":raw["serialNo"],"batchNo":raw["batchNo"],"inspectionEvidenceId":raw["qcEvidenceId"],"quantityMicro":str(int(Decimal(raw["quantity"])*1000000))}
        bridge=lambda p,v:"SELECT hft.ops_a2_resolve_signed_grn_line_v3("+quoted(json.dumps(p))+"::jsonb,"+quoted(json.dumps(v))+"::jsonb);"
        assert q(bridge(raw,p2)).stdout.strip()==changed["sourceActionKey"]
        denied=q(bridge({**raw,"leafLocationId":"BIN1"},{**p2,"destinationLeafId":"BIN1"}),check=False);assert denied.returncode and "OPS_A2_GRN_RAW_RECEIPT_LINE_AMBIGUOUS_OR_FORGED" in denied.stderr
        assert q("SELECT count(*) FROM hft_grn_workflow.receipt_correction_decision;").stdout.strip()=="1"
        # Parent reassignment must fail without changing either header revision.
        before=q("SELECT jsonb_object_agg(id,authorization_revision) FROM hft.grn;").stdout.strip()
        denied=q("UPDATE hft.grn_partial_receipt SET grn_id="+quoted(two["grnId"])+" WHERE id="+quoted(rid)+";",check=False)
        assert denied.returncode and "HF108_RECEIPT_PARENT_OR_ID_IMMUTABLE" in denied.stderr,denied.stderr
        assert q("SELECT jsonb_object_agg(id,authorization_revision) FROM hft.grn;").stdout.strip()==before
        # Typed version edit bumps revision; rollback preserves history. A
        # quantity/counter-only GRN header update does not bump revision.
        q("BEGIN; UPDATE hft.grn_partial_receipt SET ops_a2_product_version_code='V0' WHERE id="+quoted(rid)+"; DO $$ BEGIN IF (SELECT authorization_revision FROM hft.grn WHERE id="+quoted(one["grnId"])+")<>"+str(current+2)+" THEN RAISE EXCEPTION 'typed revision failed'; END IF; END $$; ROLLBACK;")
        assert source_call({"action":"READ_RECEIPT_SOURCE","requestId":saved["requestId"]})==updated
        # New canonical draft AFTER installed revision trigger. Must not need
        # UPDATE or lock privileges on stock tables for the workflow owner.
        after=source_call(draft("D3-SERIAL",[{**row2,"quantity":"1"}]),actor="BUYER")
        assert q("SELECT authorization_revision FROM hft.grn WHERE id="+quoted(after["grnId"])+";").stdout.strip()=="2"
        source_call(draft("D4-BAD",[{**row,"quantity":"1"}]),actor="BUYER",denied="HF105_INVOICE_CEILING_DENIED")
        assert q("SELECT sum(received_micro) FROM hft.supplier_invoice_line;").stdout.strip()=="0"
        assert q("SELECT sum(accepted_micro) FROM hft.grn_line;").stdout.strip()=="0"
        for table in ("protected_stock_approval","stock_entry","stock_command","stock_account","serial_registry"):
            assert q("SELECT count(*) FROM hft."+table+";").stdout.strip()=="0"
        denied=q("SET ROLE hft_r1_grn_workflow_owner; UPDATE hft.stock_command SET quantity_micro=1;",check=False);assert denied.returncode and "permission denied" in denied.stderr
        denied=q("UPDATE hft_grn_workflow.receipt_correction_proposal SET reason='rewrite';",check=False);assert denied.returncode and "HF105_IMMUTABLE_EVIDENCE" in denied.stderr
        expected=json.loads((ROOT/"lib/hft/stores/grn-workflow-pins.ts").read_text().split(">>=",1)[1].strip().rstrip(";"))
        observed=json.loads(q("SELECT jsonb_object_agg(n.nspname||'.'||p.proname,encode(sha256(convert_to(p.prosrc,'UTF8')),'hex')) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='hft_grn_workflow' OR (n.nspname='hft' AND p.proname IN('hf107_issue_receipt_source_v1','p2_bump_source_revision_v1','p2_bump_unposted_receipt_revision_v1','p2_bump_line_revision_v1','hf108_current_receipt_revision_v1','hf108_correct_receipt_v1','p0_resolve_count_leaf_v1','ops_a2_resolve_signed_grn_line_v3'));").stdout)
        assert observed=={k:v["sha256"] for k,v in expected.items()},(observed,expected)
        print("HF108_NATIVE_PINS=PASS")
        print("HF108_RECEIPT_EVOLUTION_PG18=PASS; four issuance batches one GRN, late QC, stale revision and destination denial, independent correction, typed version invalidation, parent reassignment denial, new GRN after P2 trigger, atomic rollback and no stock or approval writes")
    finally:f.run("rm","-f",f.C,check=False)
if __name__=="__main__":main()
