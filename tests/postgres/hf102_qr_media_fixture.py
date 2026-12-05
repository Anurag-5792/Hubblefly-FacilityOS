"""Focused HF102 real disposable PG18 persistence test. No retained target."""
import base64,hashlib,importlib.util,json,struct,time,uuid,zlib,os,tempfile,subprocess,shutil
from pathlib import Path
ROOT=Path(__file__).resolve().parents[2]
spec=importlib.util.spec_from_file_location("fixture",ROOT/"tests/postgres/hf101_employee_login_fixture.py")
f=importlib.util.module_from_spec(spec);spec.loader.exec_module(f)
f.DB="hft_r1_disposable_hf102"
f.C="hf102-"+uuid.uuid4().hex[:12]
def q(s,db=None,user='postgres',check=True):return f.q(s,db=f.DB if db is None else db,user=user,check=check)
def need(p):assert p.returncode==0,p.stderr
def quoted(value):return "'"+value.replace("'","''")+"'"
def data(p,actor="OWNER",warehouse="HF102-WH",login=1):
    a="HF102-"+actor
    return "SELECT hft_qr_media.dispatch_v1('HF102-HFT',"+quoted(a)+","+quoted(a+"-SUB")+","+quoted(a+"-PERSON")+","+str(login)+",1,'HF102-SITE',"+quoted(warehouse)+","+quoted(json.dumps(p))+"::jsonb);"
def call(p,actor="OWNER",warehouse="HF102-WH",login=1,denied=None):
    # A session-level role fence precedes the SERIALIZABLE transaction.
    s="SELECT pg_advisory_lock(1212568624,77);\nBEGIN ISOLATION LEVEL SERIALIZABLE;\n"+data(p,actor,warehouse,login)+"\nCOMMIT;"
    out=q(s,user="hft_r1_qr_media_np_login",check=False)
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
    socket_root=tempfile.mkdtemp(prefix="hf114-qr-private-")
    sock=Path(socket_root)/"hf114-qr-socket"
    sock.mkdir(mode=0o777);sock.chmod(0o777)
    try:
        f.run("run","-d","--rm","--network","none","--name",f.C,"-v",str(sock)+":/var/run/postgresql","-e","POSTGRES_HOST_AUTH_METHOD=trust","postgres:18.7")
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
        q("CREATE ROLE hft_r1_qr_media_owner NOLOGIN NOINHERIT; CREATE ROLE hft_r1_qr_media_np_login LOGIN NOINHERIT; GRANT CREATE ON DATABASE "+f.DB+" TO hft_r1_qr_media_owner;")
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
        q("REVOKE CREATE ON DATABASE "+f.DB+" FROM hft_r1_qr_media_owner; GRANT USAGE ON SCHEMA hft_qr_media TO hft_r1_qr_media_np_login; GRANT EXECUTE ON FUNCTION hft_qr_media.dispatch_v1(text,text,text,text,bigint,bigint,text,text,jsonb) TO hft_r1_qr_media_np_login;")
        if os.environ.get("HF114_QR_TRANSPORT_ONLY")=="1":
            # The installed HF102 primary functions/table belong to the
            # canonical engineering owner. Reproduce that owner in this
            # throwaway PG cluster, without a runtime grant.
            q("""DO $fixture_owner$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_roles WHERE rolname='hft_engineering') THEN CREATE ROLE hft_engineering NOLOGIN NOINHERIT; END IF; END $fixture_owner$;
GRANT USAGE ON SCHEMA hft TO hft_engineering;
ALTER TABLE hft.item_version_current_primary OWNER TO hft_engineering;
ALTER FUNCTION hft.hf102_primary_link_v1() OWNER TO hft_engineering;
ALTER FUNCTION hft.hf102_primary_revoke_v1() OWNER TO hft_engineering;""")
            # Reproduce exact retained HF100 closed ACLs, independently read
            # back for these 25 original helper signatures. No new grants.
            q("REVOKE EXECUTE ON FUNCTION hft.assert_account_reconstruction_v2(),hft.assert_command_seal_v1(uuid),hft.assert_grn_receipt_cumulative_v2(uuid),hft.block_postseal_entry_insert_v1(),hft.deny_fact_mutation(),hft.deny_posted_grn_header_rewrite_v1(),hft.deny_posted_grn_line_rewrite_v1(),hft.deny_posted_invoice_header_rewrite_v1(),hft.deny_posted_invoice_line_rewrite_v1(),hft.deny_posted_receipt_mutation_v1(),hft.deny_stock_account_identity_change_v1(),hft.enforce_grn_cumulative_trigger_v2(),hft.enforce_original_issue_line_v3(),hft.enforce_stock_command_parent_v3(),hft.format_signed_micro_v2(bigint),hft.lock_posting_gate_for_mutation(),hft.lock_seal_posting_dependencies_v2(uuid),hft.require_balanced_command(),hft.require_command_completion(),hft.require_command_entries(),hft.require_stock_command_seal_v1(),hft.seal_stock_command_v1(uuid),hft.verify_invoice_line_reconstruction_v2(),hft.verify_posted_invoice_receipt_v2(),hft.verify_stock_entry_account_v2() FROM PUBLIC;")
            meta=json.loads(f.run("inspect",f.C).stdout)[0]
            assert meta["HostConfig"]["NetworkMode"]=="none" and not meta["HostConfig"]["PortBindings"]
            oid=q("SELECT oid::text FROM pg_database WHERE datname=current_database();").stdout.strip()
            worker=subprocess.run(["node","--experimental-strip-types",str(ROOT/"tests/postgres/hf114_qr_transport_worker.mjs")],input=json.dumps(dict(db=f.DB,oid=oid,socket=str(sock))),text=True,capture_output=True,timeout=150)
            if worker.returncode:
                catalog=q("""SELECT jsonb_build_object('functions',(SELECT jsonb_agg(n.nspname||'.'||p.proname||'('||oidvectortypes(p.proargtypes)||')') FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE left(n.nspname,3)<>'pg_' AND n.nspname<>'information_schema' AND has_function_privilege('hft_r1_qr_media_np_login',p.oid,'EXECUTE')),'tables',(SELECT jsonb_agg(n.nspname||'.'||c.relname) FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace WHERE left(n.nspname,3)<>'pg_' AND n.nspname<>'information_schema' AND c.relkind IN('r','p','v','m','f') AND has_table_privilege('hft_r1_qr_media_np_login',c.oid,'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER,MAINTAIN')),'columns',(SELECT jsonb_agg(n.nspname||'.'||c.relname||'.'||a.attname) FROM pg_attribute a JOIN pg_class c ON c.oid=a.attrelid JOIN pg_namespace n ON n.oid=c.relnamespace WHERE left(n.nspname,3)<>'pg_' AND n.nspname<>'information_schema' AND c.relkind IN('r','p','v','m','f') AND a.attnum>0 AND NOT a.attisdropped AND has_column_privilege('hft_r1_qr_media_np_login',c.oid,a.attnum,'SELECT,INSERT,UPDATE,REFERENCES')));""").stdout.strip()
                print("HF114_ISOLATED_ACL_DIAGNOSTIC="+catalog,flush=True)
                raise RuntimeError(worker.stdout[-2000:]+"\n"+worker.stderr[-6000:])
            assert "HF114_AUTHENTICATED_QR_MEDIA_PG18=PASS" in worker.stdout
            print(worker.stdout.strip(),flush=True)
            assert q("SELECT count(*) FROM hft_qr_media.label;").stdout.strip()=="2"
            assert q("SELECT count(*) FROM hft_qr_media.label_event;").stdout.strip()=="4"
            assert q("SELECT count(*) FROM hft_qr_media.photo_capture;").stdout.strip()=="2"
            assert q("SELECT count(*) FROM hft_qr_media.photo_publication;").stdout.strip()=="2"
            assert q("SELECT count(*) FROM hft.item_version_photo_link_revocation;").stdout.strip()=="1"
            assert q("SELECT approved_primary_count FROM hft.item_version_photo_coverage_v1 WHERE version_code='V1';").stdout.strip()=="1"
            assert q("SELECT count(*) FROM hft.stock_entry;").stdout.strip()=="0"
            assert q("SELECT count(*) FROM hft.stock_command;").stdout.strip()=="0"
            print("HF114_CANONICAL_READBACK=PASS; 2 labels / 4 label events / 2 captures / 2 publications / 1 historical primary revocation / 0 stock entries and commands",flush=True)
            return
        issue={"action":"ISSUE_LABEL","kind":"ITEM","identity":{"itemCode":"PART1","productVersion":"V1"},"alias":"FIXTURE-OLD","reason":"Fixture evidence","evidenceSha256":"b"*64}
        call(issue,actor="VIEWER",denied="HF102_WRITE_DENIED")
        label=call(issue);assert label["state"]=="LABEL_ISSUED" and label["fields"]["uom"]=="EA" and label["stockChanged"] is False
        code=label["code"]
        assert call({"action":"RESOLVE","code":"FIXTURE-OLD"},actor="VIEWER")["code"]==code
        assert call({"action":"REPRINT","code":code,"reason":"Fixture reprint"})["code"]==code
        call(issue,denied="duplicate key")
        call({"action":"RESOLVE","code":code},warehouse="HF102-WH2",denied="HF102_ACCESS_DENIED")
        call({"action":"RESOLVE","code":code},login=2,denied="HF101_EMPLOYEE_SESSION_DENIED")
        call({**issue,"identity":{"itemCode":"PART1","productVersion":"V0"}},denied="HF102_CANONICAL_IDENTITY_UNAVAILABLE")
        call({"action":"REVOKE","code":code,"reason":"Fixture revoke"})
        call({"action":"RESOLVE","code":code},denied="HF102_LABEL_UNKNOWN_OR_REVOKED")
        loc=call({**issue,"kind":"LOCATION","identity":{"id":"BIN1"},"alias":""})
        assert loc["fields"]=={"locationId":"BIN1","leaf":True}
        raw=png((20,30,40)); second=png((60,70,80))
        call(capture(raw),actor="VIEWER",denied="HF102_WRITE_DENIED")
        one=call(capture(raw));two=call(capture(second,one["captureId"]))
        assert two["previousCaptureId"]==one["captureId"] and one["state"]=="PENDING_CAPTURE_SAVED"
        call(capture(raw),denied="HF102_CAPTURE_REVISION_CONFLICT")
        call(capture(raw,one["captureId"]),denied="HF102_CAPTURE_REVISION_CONFLICT")
        read={"action":"PHOTO_READ","itemCode":"PART1","productVersion":"V1","captureId":one["captureId"]}
        assert base64.b64decode(call(read)["imageBase64"])==raw
        assert base64.b64decode(call({**read,"captureId":two["captureId"]})["imageBase64"])==second
        call(read,actor="VIEWER",denied="HF102_CAPTURE_READ_DENIED")
        call({**read,"productVersion":"V0"},denied="HF102_CAPTURE_UNAVAILABLE")
        c=call({"action":"PHOTO_CENSUS","itemCode":"PART1"})
        assert len(c["versions"])==2 and all(v["approvedPrimaryCount"]==0 for v in c["versions"])
        assert sum(len(v["pendingCaptures"]) for v in c["versions"])==2
        publish={"action":"PUBLISH_PRIMARY","itemCode":"PART1","productVersion":"V1","captureId":two["captureId"],"expectedPrimaryId":"","approvalEvidenceSha256":"d"*64,"reason":"Fixture independent approval","confirm":True}
        call(publish,actor="VIEWER",denied="HF102_WRITE_DENIED")
        call({**publish,"captureId":one["captureId"]},denied="HF102_CURRENT_UNPUBLISHED_CAPTURE_REQUIRED")
        call({**publish,"confirm":False},denied="HF102_PUBLICATION_CONFIRMATION_REQUIRED")
        first=call(publish);assert first["state"]=="PRIMARY_PUBLISHED"
        approved={"action":"PHOTO_APPROVED","itemCode":"PART1","productVersion":"V1","mediaId":first["mediaId"]}
        assert base64.b64decode(call(approved,actor="VIEWER")["imageBase64"])==second
        third=call(capture(raw,two["captureId"]))
        nextpub={**publish,"captureId":third["captureId"],"expectedPrimaryId":first["mediaId"]}
        call({**nextpub,"expectedPrimaryId":""},denied="HF102_PRIMARY_REVISION_CONFLICT")
        final=call(nextpub);assert final["previousPrimaryId"]==first["mediaId"]
        call(approved,denied="HF102_APPROVED_PHOTO_UNAVAILABLE")
        assert base64.b64decode(call({**approved,"mediaId":final["mediaId"]},actor="VIEWER")["imageBase64"])==raw
        assert q("SELECT count(*) FROM hft.item_version_photo_link;").stdout.strip()=="2"
        assert q("SELECT count(*) FROM hft.item_version_photo_link_revocation;").stdout.strip()=="1"
        assert q("SELECT approved_primary_count FROM hft.item_version_photo_coverage_v1 WHERE version_code='V1';").stdout.strip()=="1"
        assert q("SELECT count(*) FROM hft.stock_entry;").stdout.strip()=="0"
        assert q("SELECT count(*) FROM hft_qr_media.label_event;").stdout.strip()=="4"
        denied=q("SELECT * FROM hft_qr_media.photo_capture;",user="hft_r1_qr_media_np_login",check=False);assert denied.returncode and "permission denied" in denied.stderr
        denied=q("UPDATE hft_qr_media.photo_capture SET width=128;",check=False);assert denied.returncode and "HF102_IMMUTABLE_EVIDENCE" in denied.stderr
        pins=json.loads((ROOT/"lib/hft/stores/qr-media-pins.ts").read_text().split(">>=",1)[1].strip().rstrip(";"))
        observed=json.loads(q("SELECT jsonb_object_agg(n.nspname||'.'||p.proname,jsonb_build_object('args',oidvectortypes(p.proargtypes),'sha256',encode(sha256(convert_to(p.prosrc,'UTF8')),'hex'),'definer',p.prosecdef,'volatility',p.provolatile)) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='hft_qr_media' OR (n.nspname='hft' AND p.proname IN('hf102_primary_link_v1','hf102_primary_revoke_v1'));").stdout)
        assert observed==pins,(observed,pins)
        print("HF102_EXACT_NATIVE_FUNCTION_PINS=PASS")
        print("HF102_QR_MEDIA_PG18=PASS; actual issue/alias/resolve/reprint/revoke, current scope/version denial, byte persistence/replacement/history, retired coverage, no stock mutation")
    finally:
        f.run("rm","-f",f.C,check=False)
        shutil.rmtree(socket_root,ignore_errors=True)
if __name__=="__main__":main()
