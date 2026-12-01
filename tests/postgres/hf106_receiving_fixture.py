"""HF106 exact HF105 plus receiving extension; disposable PG18 only."""
import base64,hashlib,importlib.util,json,struct,time,uuid,zlib
from pathlib import Path
ROOT=Path(__file__).resolve().parents[2]
spec=importlib.util.spec_from_file_location("fixture",ROOT/"tests/postgres/hf101_employee_login_fixture.py")
f=importlib.util.module_from_spec(spec);spec.loader.exec_module(f)
f.DB="hft_r1_disposable_hf106"
f.C="hf106-"+uuid.uuid4().hex[:12]
def q(s,db=None,user='postgres',check=True):return f.q(s,db=f.DB if db is None else db,user=user,check=check)
def need(p):assert p.returncode==0,p.stderr
def quoted(value):return "'"+value.replace("'","''")+"'"
def data(p,actor="OWNER",warehouse="HF102-WH",login=1):
    a="HF102-"+actor
    return "SELECT hft_grn_workflow.receiving_v2('HF102-HFT',"+quoted(a)+","+quoted(a+"-SUB")+","+quoted(a+"-PERSON")+","+str(login)+",1,'HF102-SITE',"+quoted(warehouse)+","+quoted(json.dumps(p))+"::jsonb);"
def call(p,actor="OWNER",warehouse="HF102-WH",login=1,denied=None):
    # A session-level role fence precedes the SERIALIZABLE transaction.
    s="SELECT pg_advisory_lock(1212568624,77);\nBEGIN ISOLATION LEVEL SERIALIZABLE;\n"+data(p,actor,warehouse,login)+"\nCOMMIT;"
    out=q(s,user="hf105_gateway",check=False)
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
CREATE ROLE hf105_gateway LOGIN NOINHERIT;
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
        q("REVOKE CREATE ON DATABASE "+f.DB+" FROM hft_r1_grn_workflow_owner; GRANT USAGE ON SCHEMA hft_grn_workflow TO hf105_gateway; GRANT EXECUTE ON FUNCTION hft_grn_workflow.dispatch_v1(text,text,text,text,bigint,bigint,text,text,jsonb) TO hf105_gateway;")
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
        q("REVOKE EXECUTE ON FUNCTION hft_grn_workflow.dispatch_v1(text,text,text,text,bigint,bigint,text,text,jsonb) FROM hf105_gateway; GRANT EXECUTE ON FUNCTION hft_grn_workflow.receiving_v2(text,text,text,text,bigint,bigint,text,text,jsonb) TO hf105_gateway;")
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
        def step(action,result,**kw):
            return cmd(action,fragmentId=result["fragmentId"],expectedInspectionId=result["inspectionId"],**kw)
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
            denied=q(statement,check=False,user="hf105_gateway");assert denied.returncode and "permission denied" in denied.stderr
        denied=q("SET ROLE hft_r1_grn_workflow_owner; UPDATE hft.supplier_invoice_line SET received_micro=1;",check=False);assert denied.returncode and "permission denied" in denied.stderr
        denied=q("UPDATE hft_grn_workflow.inspection_revision SET result='PASS';",check=False);assert denied.returncode and "HF105_IMMUTABLE_EVIDENCE" in denied.stderr
        pins=json.loads(q("SELECT jsonb_object_agg(p.proname,encode(sha256(convert_to(p.prosrc,'UTF8')),'hex')) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='hft_grn_workflow';").stdout)
        expected=json.loads((ROOT/"lib/hft/stores/grn-workflow-pins.ts").read_text().split(">>=",1)[1].strip().rstrip(";"))
        assert pins=={k.rsplit(".",1)[-1]:v["sha256"] for k,v in expected.items()},(pins,expected)
        print("HF106_NATIVE_PINS="+json.dumps(pins,sort_keys=True))
        print("HF106_RECEIVING_PG18=PASS; actual HOLD/VERIFIED invoice, version/UOM binding, two-delivery ceiling, partial and serial QC, failed-fragment reinspection authority and independent check/release evidence, no canonical receipts or stock mutation")
    finally:f.run("rm","-f",f.C,check=False)
if __name__=="__main__":main()
