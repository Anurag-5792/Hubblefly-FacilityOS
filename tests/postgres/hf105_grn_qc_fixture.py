"""Focused HF102 real disposable PG18 persistence test. No retained target."""
import base64,hashlib,importlib.util,json,struct,time,uuid,zlib
from pathlib import Path
ROOT=Path(__file__).resolve().parents[2]
spec=importlib.util.spec_from_file_location("fixture",ROOT/"tests/postgres/hf101_employee_login_fixture.py")
f=importlib.util.module_from_spec(spec);spec.loader.exec_module(f)
f.DB="hft_r1_disposable_hf105"
f.C="hf105-"+uuid.uuid4().hex[:12]
def q(s,db=None,user='postgres',check=True):return f.q(s,db=f.DB if db is None else db,user=user,check=check)
def need(p):assert p.returncode==0,p.stderr
def quoted(value):return "'"+value.replace("'","''")+"'"
def data(p,actor="OWNER",warehouse="HF102-WH",login=1):
    a="HF102-"+actor
    return "SELECT hft_grn_workflow.dispatch_v1('HF102-HFT',"+quoted(a)+","+quoted(a+"-SUB")+","+quoted(a+"-PERSON")+","+str(login)+",1,'HF102-SITE',"+quoted(warehouse)+","+quoted(json.dumps(p))+"::jsonb);"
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
        for name,roles in [("BUYER",["PROCUREMENT","QC_INSPECTOR"]),("QC",["QC_INSPECTOR"])]:
            emp="HF102-"+name
            q("INSERT INTO hft.employee(legal_entity_id,employee_id,site_id,full_name,department,designation,active) VALUES('HF102-HFT',"+quoted(emp)+",'HF102-SITE','Fixture employee','QA','Fixture',true);"
              +"INSERT INTO hft_app_roles.identity_binding VALUES("+quoted(emp+"-SUB")+",'HF102-HFT',"+quoted(emp)+","+quoted(emp+"-PERSON")+",true);"
              +"INSERT INTO hft_employee_login.employee_login_registration(legal_entity_id,employee_id,subject,person_id,email,google_subject) VALUES('HF102-HFT',"+quoted(emp)+","+quoted(emp+"-SUB")+","+quoted(emp+"-PERSON")+","+quoted(name.lower()+"@example.invalid")+","+quoted("20001" if name=="BUYER" else "20002")+");")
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
        lookup={"action":"LOOKUP_INVOICE","supplierId":"SUP1","invoiceNumber":"INV1"}
        call(lookup,actor="VIEWER",denied="HF105_INVOICE_LOOKUP_DENIED")
        call(lookup,actor="BUYER",warehouse="HF102-WH2",denied="HF105_ACCESS_DENIED")
        call({**lookup,"invoiceNumber":"HOLD1"},actor="BUYER",denied="HF105_VERIFIED_INVOICE_REQUIRED")
        call(lookup,actor="BUYER",login=2,denied="HF101_EMPLOYEE_SESSION_DENIED")
        got=call(lookup,actor="BUYER");assert got["state"]=="VERIFIED_INVOICE_READ" and len(got["lines"])==2 and got["lines"][0]["versions"]==["V1"]
        inp={"action":"CREATE_GRN","requestId":str(uuid.uuid4()),"invoiceId":got["invoiceId"],"physicalReceiptId":"DELIVERY1","reason":"Fixture verified receipt","evidenceSha256":"b"*64,"lines":[{"invoiceLineId":got["lines"][0]["invoiceLineId"],"productVersion":"V1","quantity":"2.5"},{"invoiceLineId":got["lines"][1]["invoiceLineId"],"productVersion":"V2","quantity":"2"}]}
        call(inp,actor="OWNER",denied="HF105_WRITE_ROLE_DENIED")
        bad=q("BEGIN ISOLATION LEVEL SERIALIZABLE;\n"+data(inp,"BUYER")+"\nCOMMIT;",user="hf105_gateway",check=False)
        assert bad.returncode and "HF105_SESSION_FENCE_REQUIRED" in bad.stderr
        def changed(**kw):return {**inp,"requestId":str(uuid.uuid4()),"physicalReceiptId":"BAD"+uuid.uuid4().hex[:8],**kw}
        call(changed(lines=[{**inp["lines"][0],"productVersion":"V0"}]),actor="BUYER",denied="HF105_ACTIVE_VERSION_REQUIRED")
        call(changed(lines=[inp["lines"][0],inp["lines"][0]]),actor="BUYER",denied="HF105_INVOICE_LINE_DENIED")
        call(changed(lines=[{**inp["lines"][1],"quantity":"0.5"}]),actor="BUYER",denied="HF105_QUANTITY_DENIED")
        assert q("SELECT count(*) FROM hft.grn;").stdout.strip()=="0"
        one=call(inp,actor="BUYER");assert one["durable"] and not one["stockChanged"] and not one["postingAuthorized"]
        assert call(inp,actor="BUYER")==one
        call({**inp,"reason":"Altered request evidence"},actor="BUYER",denied="HF105_REQUEST_CONFLICT")
        call({**inp,"requestId":str(uuid.uuid4())},actor="BUYER",denied="duplicate key")
        call(changed(lines=[{**inp["lines"][0],"quantity":"8"}]),actor="BUYER",denied="HF105_INVOICE_CEILING_DENIED")
        call({"action":"READ_REQUEST","requestId":one["requestId"]},actor="QC",denied="HF105_REQUEST_UNAVAILABLE")
        assert call({"action":"READ_REQUEST","requestId":one["requestId"]},actor="BUYER")==one
        read={"action":"READ_GRN","grnId":one["grnId"]}
        doc=call(read,actor="VIEWER");assert doc["documentStatus"]=="DRAFT" and len(doc["lines"])==2 and doc["lines"][0]["orderedMicro"]=="2500000"
        qc={"action":"RECORD_QC","requestId":str(uuid.uuid4()),"grnId":one["grnId"],"lineNo":1,"observedQuantity":"2.5","result":"PASS","evidenceReference":"QC-EVIDENCE1","evidenceSha256":"c"*64}
        call(qc,actor="BUYER",denied="HF105_SELF_INSPECTION_DENIED")
        call(qc,actor="VIEWER",denied="HF105_WRITE_ROLE_DENIED")
        call({**qc,"observedQuantity":"2"},actor="QC",denied="HF105_QC_QUANTITY_MISMATCH")
        obs=call(qc,actor="QC");assert obs["durable"] and obs["observationId"]
        assert call(qc,actor="QC")==obs
        call({**qc,"requestId":str(uuid.uuid4()),"evidenceReference":"QC-NEW"},actor="QC",denied="duplicate key")
        fail=call({**qc,"requestId":str(uuid.uuid4()),"lineNo":2,"observedQuantity":"1","result":"FAIL","evidenceReference":"QC-EVIDENCE2"},actor="QC")
        doc=call(read,actor="VIEWER");assert doc["lines"][0]["qc"]["result"]=="PASS" and doc["lines"][1]["qc"]["result"]=="FAIL" and doc["documentStatus"]=="DRAFT"
        assert doc["lines"][1]["qc"]["observationId"]==fail["observationId"]
        assert all(l["acceptedMicro"]=="0" for l in doc["lines"])
        assert q("SELECT count(*) FROM hft.grn;").stdout.strip()=="1"
        assert q("SELECT count(*) FROM hft.grn_line;").stdout.strip()=="2"
        assert q("SELECT count(*) FROM hft_grn_workflow.request_event;").stdout.strip()=="3"
        assert q("SELECT count(*) FROM hft.grn_partial_receipt;").stdout.strip()=="0"
        assert q("SELECT sum(received_micro) FROM hft.supplier_invoice_line;").stdout.strip()=="0"
        for table in ("stock_entry","stock_command","stock_account"):
            assert q("SELECT count(*) FROM hft."+table+";").stdout.strip()=="0"
        denied=q("INSERT INTO hft.grn(legal_entity_id) VALUES('HF102-HFT');",user="hf105_gateway",check=False);assert denied.returncode and "permission denied" in denied.stderr
        denied=q("UPDATE hft_grn_workflow.qc_observation SET result='FAIL';",check=False);assert denied.returncode and "HF105_IMMUTABLE_EVIDENCE" in denied.stderr
        print("HF105_GRN_QC_PG18=PASS; actual invoice-linked two-line GRN, QC PASS/FAIL evidence, ceiling/replay/role/scope/identity denial, immutable records, no receipt/stock counters")
        pins=json.loads(q("SELECT jsonb_object_agg(p.proname,encode(sha256(convert_to(p.prosrc,'UTF8')),'hex')) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='hft_grn_workflow';").stdout)
        expected=json.loads((ROOT/"lib/hft/stores/grn-workflow-pins.ts").read_text().split(">>=",1)[1].strip().rstrip(";"))
        assert pins=={k.rsplit(".",1)[-1]:v["sha256"] for k,v in expected.items()},(pins,expected)
        print("HF105_NATIVE_PINS="+json.dumps(pins,sort_keys=True))
    finally:f.run("rm","-f",f.C,check=False)
if __name__=="__main__":main()
