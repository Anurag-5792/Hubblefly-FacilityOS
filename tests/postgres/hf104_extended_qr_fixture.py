"""Focused HF102 real disposable PG18 persistence test. No retained target."""
import base64,hashlib,importlib.util,json,struct,time,uuid,zlib
from pathlib import Path
ROOT=Path(__file__).resolve().parents[2]
spec=importlib.util.spec_from_file_location("fixture",ROOT/"tests/postgres/hf101_employee_login_fixture.py")
f=importlib.util.module_from_spec(spec);spec.loader.exec_module(f)
f.DB="hft_r1_disposable_hf104"
f.C="hf104-"+uuid.uuid4().hex[:12]
def q(s,db=None,user='postgres',check=True):return f.q(s,db=f.DB if db is None else db,user=user,check=check)
def need(p):assert p.returncode==0,p.stderr
def quoted(value):return "'"+value.replace("'","''")+"'"
def data(p,actor="OWNER",warehouse="HF102-WH",login=1):
    a="HF102-"+actor
    return "SELECT hft_qr_media.dispatch_v1('HF102-HFT',"+quoted(a)+","+quoted(a+"-SUB")+","+quoted(a+"-PERSON")+","+str(login)+",1,'HF102-SITE',"+quoted(warehouse)+","+quoted(json.dumps(p))+"::jsonb);"
def call(p,actor="OWNER",warehouse="HF102-WH",login=1,denied=None):
    # A session-level role fence precedes the SERIALIZABLE transaction.
    s="SELECT pg_advisory_lock(1212568624,77);\nBEGIN ISOLATION LEVEL SERIALIZABLE;\n"+data(p,actor,warehouse,login)+"\nCOMMIT;"
    out=q(s,user="hf102_gateway",check=False)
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
        q("CREATE ROLE hft_r1_qr_media_owner NOLOGIN NOINHERIT; CREATE ROLE hf102_gateway LOGIN NOINHERIT; GRANT CREATE ON DATABASE "+f.DB+" TO hft_r1_qr_media_owner;")
        q("""GRANT USAGE ON SCHEMA hft,hft_app_roles,hft_employee_login TO hft_r1_qr_media_owner;
GRANT SELECT ON hft.item,hft.item_version_catalog,hft.item_version_photo_coverage_v1,hft.warehouse,hft.location,hft.supplier,hft.employee,hft.supplier_invoice,hft.grn,hft.grn_partial_receipt,hft.material_issue,hft.material_return,hft.opening_count_session,hft.serial_registry,hft.stock_account,hft_app_roles.scope_lock TO hft_r1_qr_media_owner;
GRANT SELECT ON hft.item_version_current_primary,hft.item_photo_asset TO hft_r1_qr_media_owner;
GRANT INSERT ON hft.item_photo_asset,hft.item_version_photo_link,hft.item_version_photo_link_revocation TO hft_r1_qr_media_owner;
GRANT REFERENCES ON hft.item_version_catalog,hft_app_roles.scope_lock TO hft_r1_qr_media_owner;
GRANT EXECUTE ON FUNCTION hft_employee_login.employee_login_context_v1(text,text,text,text,bigint,bigint) TO hft_r1_qr_media_owner;""")
        src=(ROOT/"review-candidates/hf102-qr-media/10-qr-media.NONEXECUTABLE.sql").read_text()
        stop="DO $STOP_HF102$ BEGIN RAISE EXCEPTION 'HF102_QR_MEDIA_INSTALLATION_NOT_ADMITTED'; END $STOP_HF102$;"
        p=q(src,check=False);assert p.returncode and "HF102_QR_MEDIA_INSTALLATION_NOT_ADMITTED" in p.stderr
        assert src.count(stop)==1
        q("SET ROLE hft_r1_qr_media_owner;\n"+src.replace(stop,"")+"\nRESET ROLE;")
        q("REVOKE CREATE ON DATABASE "+f.DB+" FROM hft_r1_qr_media_owner; GRANT USAGE ON SCHEMA hft_qr_media TO hf102_gateway; GRANT EXECUTE ON FUNCTION hft_qr_media.dispatch_v1(text,text,text,text,bigint,bigint,text,text,jsonb) TO hf102_gateway;")
        # Install exact relevant canonical source definitions in this disposable
        # fixture only. No planning writer/stock gateway admission is implied.
        planning=(ROOT/"review-candidates/hf095-planning-drafts/10-canonical-planning-drafts.NONEXECUTABLE.sql").read_text()
        a=planning.index("CREATE TABLE hft.planning_drone_model(");b=planning.index("CREATE TABLE hft.planning_bom_revision(")
        q(planning[a:b])
        lifecycle=(ROOT/"review-candidates/hf098-mis/20-planning-lifecycle-requirements.NONEXECUTABLE.sql").read_text()
        a=lifecycle.index("CREATE TABLE hft.planning_action_event(");b=lifecycle.index("CREATE FUNCTION hft.planning_action_fence_v1()")
        q(lifecycle[a:b])
        locations=(ROOT/"db/security/HFT-R1-P0-STORES-PERSISTENCE-REVIEW.sql").read_text()
        a=locations.index("CREATE TABLE hft.p0_location_kind (");b=locations.index("-- A COUNT epoch")
        q(locations[a:b])
        q("""
INSERT INTO hft.planning_drone_model(legal_entity_id,site_id,warehouse_id,model_id,model_name,variant_name) VALUES('HF102-HFT','HF102-SITE','HF102-WH','11111111-1111-4111-8111-111111111111','Fixture drone','Model only');
INSERT INTO hft.planning_bom_subject(legal_entity_id,site_id,warehouse_id,bom_id,subject_kind,item_code,version_code) VALUES('HF102-HFT','HF102-SITE','HF102-WH','22222222-2222-4222-8222-222222222222','SFG','PART1','V1');
INSERT INTO hft.location(legal_entity_id,warehouse_id,location_id,parent_location_id) VALUES('HF102-HFT','HF102-WH','AREA1',NULL),('HF102-HFT','HF102-WH','BIN2','AREA1'),('HF102-HFT','HF102-WH','BOX1','BIN2');
INSERT INTO hft.p0_location_kind(legal_entity_id,warehouse_id,location_id,kind,certified_location_version,certified_by,certified_at) VALUES('HF102-HFT','HF102-WH','AREA1','AREA',1,'FIXTURE',clock_timestamp()),('HF102-HFT','HF102-WH','BIN2','BIN',1,'FIXTURE',clock_timestamp()),('HF102-HFT','HF102-WH','BOX1','CONTAINER',1,'FIXTURE',clock_timestamp());
""")
        ext=(ROOT/"review-candidates/hf104-extended-qr/30-extended-qr.NONEXECUTABLE.sql").read_text()
        stop="DO $STOP_HF104$ BEGIN RAISE EXCEPTION 'HF104_EXTENDED_QR_INSTALLATION_NOT_ADMITTED'; END $STOP_HF104$;"
        assert ext.count(stop)==1
        blocked=q(ext,check=False);assert blocked.returncode and "HF104_EXTENDED_QR_INSTALLATION_NOT_ADMITTED" in blocked.stderr
        q(ext.replace(stop,""))
        def issue(kind,id):
            return {"action":"ISSUE_LABEL","kind":kind,"identity":{"id":id},"alias":"","reason":"Fixture label evidence","evidenceSha256":"b"*64}
        sfg=issue("SFG","22222222-2222-4222-8222-222222222222")
        drone=issue("DRONE_MODEL","11111111-1111-4111-8111-111111111111")
        call(sfg,denied="HF104_PLANNING_READ_DENIED")
        def planning_event(actor,enabled):
            emp="HF102-"+actor
            q("INSERT INTO hft.planning_action_event(legal_entity_id,site_id,warehouse_id,actor_subject,actor_employee_id,actor_person_id,action,enabled,valid_from,valid_until,authority_sha256) VALUES('HF102-HFT','HF102-SITE','HF102-WH',"+quoted(emp+"-SUB")+","+quoted(emp)+","+quoted(emp+"-PERSON")+",'MIS_REQUIREMENTS_READ',"+("true" if enabled else "false")+",'2020-01-01','2099-01-01',repeat('b',64));")
        planning_event("OWNER",True)
        sl=call(sfg);assert sl["fields"]["itemCode"]=="PART1" and sl["fields"]["productVersion"]=="V1" and sl["stockChanged"] is False
        dl=call(drone);assert dl["fields"]["droneModelId"]==drone["identity"]["id"] and "serialNo" not in dl["fields"]
        call({"action":"RESOLVE","code":dl["code"]},actor="VIEWER",denied="HF104_PLANNING_READ_DENIED")
        planning_event("VIEWER",True);assert call({"action":"RESOLVE","code":dl["code"]},actor="VIEWER")["fields"]==dl["fields"]
        planning_event("VIEWER",False);call({"action":"RESOLVE","code":sl["code"]},actor="VIEWER",denied="HF104_PLANNING_READ_DENIED")
        box=call(issue("CONTAINER","BOX1"))
        assert box["fields"]=={"locationId":"BOX1","leaf":True,"containerPath":"HF102-WH/AREA1/BIN2/BOX1"}
        assert call({"action":"RESOLVE","code":box["code"]},actor="VIEWER")["fields"]==box["fields"]
        call(issue("CONTAINER","BIN1"),denied="HF102_CANONICAL_IDENTITY_UNAVAILABLE")
        q("UPDATE hft.location SET version=2 WHERE legal_entity_id='HF102-HFT' AND warehouse_id='HF102-WH' AND location_id='BIN2';")
        call({"action":"RESOLVE","code":box["code"]},denied="HF102_CANONICAL_IDENTITY_UNAVAILABLE")
        pins=json.loads((ROOT/"lib/hft/stores/qr-media-pins.ts").read_text().split(">>=",1)[1].strip().rstrip(";"))
        observed=json.loads(q("SELECT jsonb_object_agg(n.nspname||'.'||p.proname,jsonb_build_object('args',oidvectortypes(p.proargtypes),'sha256',encode(sha256(convert_to(p.prosrc,'UTF8')),'hex'),'definer',p.prosecdef,'volatility',p.provolatile)) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='hft_qr_media' OR (n.nspname='hft' AND p.proname IN('hf102_primary_link_v1','hf102_primary_revoke_v1'));").stdout)
        assert observed==pins,(observed,pins)
        assert q("SELECT count(*) FROM hft.stock_entry;").stdout.strip()=="0"
        print("HF104_EXTENDED_QR_PG18=PASS; SFG/version, drone model identity, planning entitlement revocation, certified container hierarchy and stale ancestor denial; no stock mutation")
    finally:f.run("rm","-f",f.C,check=False)
if __name__=="__main__":main()
