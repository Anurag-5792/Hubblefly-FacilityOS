#!/usr/bin/env python3
"""Actual disposable canonical PG18 employee identity lifecycle. No provider or live credentials."""
from pathlib import Path
import hashlib, json, subprocess, time, uuid, tempfile, os, shutil
ROOT=Path(__file__).resolve().parents[2]
DB="hft_r1_disposable_hf101"
C="hf101-"+uuid.uuid4().hex[:12]
def run(*args,data=None,check=True):
    p=subprocess.run(["docker",*args],input=data,text=True,capture_output=True,timeout=180)
    if check and p.returncode:raise RuntimeError(p.stderr[-4000:])
    return p
def q(s,db=DB,user="postgres",check=True):
    return run("exec","-i",C,"psql","-X","-Atq","-v","ON_ERROR_STOP=1","-U",user,"-d",db,data=s,check=check)
def deny(s,code,user="hf101_gateway"):
    p=q(s,user=user,check=False);assert p.returncode and code in p.stderr,p.stderr
def query(s):return json.loads(q(s,user="hf101_gateway").stdout)
def main():
    socket_root=tempfile.mkdtemp(prefix="hf101-private-")
    socket_dir=os.path.join(socket_root,"hf101-pg-socket-"+uuid.uuid4().hex[:8])
    os.mkdir(socket_dir,0o777)
    os.chmod(socket_dir,0o777)
    try:
        run("run","-d","--rm","--network","none","--name",C,"-v",socket_dir+":/var/run/postgresql","-e","POSTGRES_HOST_AUTH_METHOD=trust","postgres:18.7")
        for _ in range(60):
            # The entrypoint briefly runs a temporary server on the same socket.
            # Wait until the final postgres process replaces the entrypoint.
            if (run("exec",C,"cat","/proc/1/comm",check=False).stdout.strip()=="postgres"
                    and run("exec",C,"pg_isready","-U","postgres",check=False).returncode==0):
                break
            time.sleep(1)
        else:raise RuntimeError("fixture startup")
        q("CREATE DATABASE "+DB,db="postgres")
        assert q("SHOW server_version_num;").stdout.strip()=="180007"
        manifest=json.loads((ROOT/"db/migrations/manifest.v1.json").read_text())
        for m in manifest["migrations"]:
            raw=(ROOT/"db/migrations"/m["file"]).read_bytes();assert hashlib.sha256(raw).hexdigest()==m["sha256"];q(raw.decode())
        base=(ROOT/"db/security/HFT-R1-APP-ROLE-ASSIGNMENT-NONEXECUTABLE.sql").read_text()
        stop="DO $STOP_APP_ROLE_ASSIGNMENT$ BEGIN\n RAISE EXCEPTION 'HFT_APP_ROLE_BACKEND_INSTALLATION_NOT_ADMITTED';\nEND $STOP_APP_ROLE_ASSIGNMENT$;"
        assert base.count(stop)==1;q(base.replace(stop,""))
        src=(ROOT/"review-candidates/hf101-employee-login/10-employee-login.NONEXECUTABLE.sql").read_text()
        stop="DO $STOP_HF101$ BEGIN\n RAISE EXCEPTION 'HF101_EMPLOYEE_LOGIN_INSTALLATION_NOT_ADMITTED';\nEND $STOP_HF101$;"
        deny(src,"HF101_EMPLOYEE_LOGIN_INSTALLATION_NOT_ADMITTED",user="postgres")
        assert src.count(stop)==1
        q("CREATE ROLE hft_r1_employee_login_owner NOLOGIN NOINHERIT; GRANT CREATE ON DATABASE "+DB+" TO hft_r1_employee_login_owner; GRANT USAGE ON SCHEMA hft,hft_app_roles TO hft_r1_employee_login_owner; GRANT SELECT ON hft.employee,hft.legal_entity,hft.site,hft.warehouse,hft_app_roles.identity_binding,hft_app_roles.scope_lock,hft_app_roles.assignment TO hft_r1_employee_login_owner; GRANT REFERENCES ON hft_app_roles.identity_binding TO hft_r1_employee_login_owner;")
        q("SET ROLE hft_r1_employee_login_owner;\n"+src.replace(stop,"")+"\nRESET ROLE;")
        q("REVOKE CREATE ON DATABASE "+DB+" FROM hft_r1_employee_login_owner;")
        q("""
INSERT INTO hft.legal_entity(id,name) VALUES('HF101-HFT','Synthetic company');
INSERT INTO hft.site VALUES('HF101-HFT','HF101-SITE','Synthetic site',true);
INSERT INTO hft.warehouse(legal_entity_id,warehouse_id,site_id,name) VALUES('HF101-HFT','HF101-WH','HF101-SITE','Synthetic warehouse');
INSERT INTO hft.employee(legal_entity_id,employee_id,site_id,full_name,department,designation,active) VALUES
 ('HF101-HFT','HF101-OWNER','HF101-SITE','Synthetic owner','QA','Fixture',true),
 ('HF101-HFT','HF101-A','HF101-SITE','Synthetic A','QA','Fixture',true),
 ('HF101-HFT','HF101-B','HF101-SITE','Synthetic B','QA','Fixture',true),
 ('HF101-HFT','HF101-C','HF101-SITE','Synthetic C unbound','QA','Fixture',true),
 ('HF101-HFT','HF101-D','HF101-SITE','Synthetic D inactive','QA','Fixture',false);
INSERT INTO hft_app_roles.identity_binding VALUES
 ('HF101-OWNER-SUB','HF101-HFT','HF101-OWNER','HF101-OWNER-PERSON',true),
 ('HF101-A-SUB','HF101-HFT','HF101-A','HF101-A-PERSON',true),
 ('HF101-B-SUB','HF101-HFT','HF101-B','HF101-B-PERSON',true);
INSERT INTO hft_app_roles.scope_lock(legal_entity_id,site_id,warehouse_id) VALUES('HF101-HFT','HF101-SITE','HF101-WH');
INSERT INTO hft_employee_login.employee_login_registration(legal_entity_id,employee_id,subject,person_id,email,google_subject)
 VALUES('HF101-HFT','HF101-OWNER','HF101-OWNER-SUB','HF101-OWNER-PERSON','owner@example.invalid','10001');
INSERT INTO hft_employee_login.employee_login_event(legal_entity_id,employee_id,version,action,actor_subject,reason)
 VALUES('HF101-HFT','HF101-OWNER',1,'REGISTER','FIXTURE-AUTHORITY','Synthetic owner fixture only');
CREATE ROLE hf101_gateway LOGIN NOINHERIT;
GRANT USAGE ON SCHEMA hft_employee_login TO hf101_gateway;
GRANT EXECUTE ON FUNCTION hft_employee_login.employee_login_context_v1(text,text,text,text,bigint,bigint),
 hft_employee_login.employee_google_claim_v1(text,text),
 hft_employee_login.employee_email_register_v1(text,text,text,bigint,text,text,text,bigint,bigint,text,text),
 hft_employee_login.employee_email_target_v1(text,text,text,text,text,bigint,bigint,text),
 hft_employee_login.employee_directory_v1(text,text,text,text,bigint,bigint,text,text),
 hft_employee_login.employee_provider_rebind_v1(text,text,text,bigint,bigint,text,text,text,bigint,bigint,text,text,text) TO hf101_gateway;
CREATE ROLE hf101_role_runtime LOGIN NOINHERIT;
GRANT USAGE ON SCHEMA hft_employee_login TO hf101_role_runtime;
GRANT EXECUTE ON FUNCTION hft_employee_login.employee_session_assert_v1(text,text,text,text,bigint,bigint,text) TO hf101_role_runtime;
-- Same role-service business-table capabilities as the frozen HF100
-- runtime; no employee, stock or identity-registration mutation.
REVOKE ALL ON SCHEMA hft,hft_app_roles FROM PUBLIC;
REVOKE ALL ON ALL TABLES IN SCHEMA hft,hft_app_roles FROM PUBLIC;
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA hft,hft_app_roles FROM PUBLIC;
GRANT USAGE ON SCHEMA hft,hft_app_roles TO hf101_role_runtime;
GRANT SELECT ON hft.employee,hft.legal_entity,hft.site,hft.warehouse,hft_app_roles.identity_binding,hft_app_roles.scope_lock TO hf101_role_runtime;
GRANT UPDATE(epoch) ON hft_app_roles.scope_lock TO hf101_role_runtime;
GRANT SELECT,INSERT,UPDATE ON hft_app_roles.assignment TO hf101_role_runtime;
GRANT SELECT,INSERT ON hft_app_roles.assignment_event TO hf101_role_runtime;
""")
        # Compare actual native PostgreSQL prosrc (not a fixture-invented pass)
        # to the source-pinned function catalog and dedicated ownership.
        pins=json.loads((ROOT/"lib/hft/live/employee-login-pins.ts").read_text().split(">>=",1)[1].strip().rstrip(";"))
        cat=json.loads(q("SELECT jsonb_agg(jsonb_build_object('name',p.proname,'args',oidvectortypes(p.proargtypes),'sha256',encode(sha256(convert_to(p.prosrc,'UTF8')),'hex'),'definer',p.prosecdef,'owner',pg_get_userbyid(p.proowner))) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='hft_employee_login';").stdout)
        assert len(cat)==len(pins)
        for x in cat:
            assert x.pop("owner")=="hft_r1_employee_login_owner"
            assert {k:v for k,v in x.items() if k!="name"}==pins[x["name"]],x
        assert q("SELECT has_table_privilege('hft_r1_employee_login_owner','hft.employee','SELECT') AND NOT has_table_privilege('hft_r1_employee_login_owner','hft.employee','INSERT,UPDATE,DELETE') AND NOT has_table_privilege('hft_r1_employee_login_owner','hft_app_roles.assignment','INSERT,UPDATE,DELETE');").stdout.strip()=="t"
        assert q("SELECT count(*) FROM pg_trigger t JOIN pg_class c ON c.oid=t.tgrelid JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname='hft_employee_login' AND NOT t.tgisinternal AND t.tgenabled='A' AND t.tgtype=58;").stdout.strip()=="1"
        # Execute the exact runtime catalog queries, including the dedicated
        # definer privilege census, as each least-privilege fixture login.
        import re
        backend=(ROOT/"lib/hft/live/employee-login-backend.ts").read_text()
        for user in ("hf101_gateway","hf101_role_runtime"):
            for name in ("identitySql","functionsSql","ownerAclSql","triggerSql"):
                raw=re.search(r"const "+name+r'=("(?:[^"\\\\]|\\\\.)*");',backend)
                assert raw is not None,name
                query_sql=json.loads(raw.group(1))
                rows=json.loads(q("SELECT COALESCE(jsonb_agg(to_jsonb(t)),'[]'::jsonb) FROM ("+query_sql+") t;",user=user).stdout)
                if name=="identitySql":assert len(rows)==1 and rows[0]["restricted"] and rows[0]["memberships"]==0 and rows[0]["schema_owner"]=="hft_r1_employee_login_owner" and rows[0]["usage"] and not rows[0]["create_schema"],rows
                if name=="functionsSql":assert len(rows)==8 and sum(x["executable"] for x in rows)==(6 if user=="hf101_gateway" else 1),rows
                if name=="ownerAclSql":assert rows==[{"memberships":0,"excess":0,"reads":7}],rows
                if name=="triggerSql":assert len(rows)==1 and rows[0]["enabled"]=="A" and rows[0]["type"]==58,rows
        print("HF101_NATIVE_FUNCTION_PINS_AND_DEFINER_ACL=PASS; actual runtime catalog queries")
        def assignment(emp,rev,roles):
            s={"employeeId":emp,"scope":{"legalEntityId":"HF101-HFT","siteId":"HF101-SITE","warehouseId":"HF101-WH"},"revision":rev,"revokedFrom":None,"periods":[{"from":"2020-01-01T00:00:00.000Z","to":None,"roles":roles}] if roles else []}
            req=str(uuid.uuid4());ev={"requestId":req,"after":s,"actorSubject":"HF101-OWNER-SUB","actorSessionId":"FIXTURE","reason":"Synthetic role fixture"}
            q("BEGIN; INSERT INTO hft_app_roles.assignment VALUES('HF101-HFT','HF101-SITE','HF101-WH','"+emp+"',"+str(rev)+",'"+json.dumps(s)+"') ON CONFLICT(legal_entity_id,site_id,warehouse_id,employee_id) DO UPDATE SET revision=EXCLUDED.revision,snapshot=EXCLUDED.snapshot; INSERT INTO hft_app_roles.assignment_event(request_id,legal_entity_id,site_id,warehouse_id,employee_id,revision,event,event_sha256) VALUES('"+req+"','HF101-HFT','HF101-SITE','HF101-WH','"+emp+"',"+str(rev)+",'"+json.dumps(ev)+"',repeat('a',64)); COMMIT;")
        assignment("HF101-OWNER",1,["OWNER_ADMIN"])
        def reg(emp,email,expected=0):
            return "SELECT hft_employee_login.employee_email_register_v1('HF101-HFT','"+emp+"','"+email+"',"+str(expected)+",'HF101-OWNER','HF101-OWNER-SUB','HF101-OWNER-PERSON',1,1,'HF101-WH','Synthetic registration');"
        def claim(email,sub):return "SELECT hft_employee_login.employee_google_claim_v1('"+email+"','"+sub+"');"
        def ctx(emp,ver,ev=1):return "SELECT hft_employee_login.employee_login_context_v1('HF101-HFT','HF101-"+emp+"','HF101-"+emp+"-SUB','HF101-"+emp+"-PERSON',"+str(ver)+","+str(ev)+");"
        def target(emp):
            return "SELECT hft_employee_login.employee_email_target_v1('HF101-HFT','"+emp+"','HF101-OWNER','HF101-OWNER-SUB','HF101-OWNER-PERSON',1,1,'HF101-WH');"
        assert query(target("HF101-A"))["version"]==0
        def directory(search=""):
            return "SELECT hft_employee_login.employee_directory_v1('HF101-HFT','HF101-OWNER','HF101-OWNER-SUB','HF101-OWNER-PERSON',1,1,'HF101-WH','"+search+"');"
        rows={x["employeeId"]:x for x in query(directory())}
        assert set(rows)=={"HF101-A","HF101-B","HF101-C","HF101-D"}
        assert rows["HF101-C"]["registrationStatus"]=="BINDING_REQUIRED" and rows["HF101-D"]["registrationStatus"]=="INACTIVE"
        assert query(directory("Synthetic C"))==[rows["HF101-C"]]
        deny(directory().replace("'HF101-WH'","'CROSS-SCOPE'"),"HF101_EMPLOYEE_REGISTRATION_DENIED")
        deny(target("HF101-C"),"HF101_CANONICAL_BINDING_REQUIRED")
        deny(claim("unknown@example.invalid","20000"),"HF101_EMPLOYEE_LOGIN_DENIED")
        assert q(reg("HF101-A","A@example.invalid"),user="hf101_gateway").stdout.strip()=="1"
        deny(reg("HF101-B","a@example.invalid"),"duplicate key")
        assert q(reg("HF101-B","b@example.invalid"),user="hf101_gateway").stdout.strip()=="1"
        a=query(claim("a@example.invalid","20001"));b=query(claim("b@example.invalid","20002"))
        assert a["employeeId"]=="HF101-A" and b["employeeId"]=="HF101-B" and a["loginVersion"]==b["loginVersion"]==2
        assert a["assignments"]==b["assignments"]==[]
        assert query(target("HF101-A"))=={"employeeId":"HF101-A","fullName":"Synthetic A","email":"a@example.invalid","version":2,"employeeVersion":1,"bound":True}
        deny(target("HF101-A").replace("'HF101-OWNER','HF101-OWNER-SUB','HF101-OWNER-PERSON',1,1","'HF101-B','HF101-B-SUB','HF101-B-PERSON',2,1"),"HF101_EMPLOYEE_REGISTRATION_DENIED")
        check="SELECT hft_employee_login.employee_session_assert_v1('HF101-HFT','HF101-A','HF101-A-SUB','HF101-A-PERSON',2,1,'HF101-SITE');"
        assert q(check,user="hf101_role_runtime").stdout.strip()=="t"
        deny(check.replace("HF101-SITE","WRONG-SITE"),"HF101_EMPLOYEE_SESSION_DENIED",user="hf101_role_runtime")
        deny(ctx("A",2),"permission denied",user="hf101_role_runtime")
        deny(check,"permission denied")
        deny(claim("a@example.invalid","20002"),"HF101_EMPLOYEE_LOGIN_DENIED")
        deny(claim("a@example.invalid","99999"),"HF101_EMPLOYEE_LOGIN_DENIED")
        deny(reg("HF101-B","other@example.invalid",2).replace("'HF101-OWNER','HF101-OWNER-SUB','HF101-OWNER-PERSON',1,1","'HF101-A','HF101-A-SUB','HF101-A-PERSON',2,1"),"HF101_EMPLOYEE_REGISTRATION_DENIED")
        assert {x["employeeId"]:x for x in query(directory())}["HF101-A"]["registrationStatus"]=="REGISTERED"
        deny(directory().replace("'HF101-OWNER','HF101-OWNER-SUB','HF101-OWNER-PERSON',1,1","'HF101-A','HF101-A-SUB','HF101-A-PERSON',2,1"),"HF101_EMPLOYEE_REGISTRATION_DENIED")
        def rebind(emp,email,version,ev=1):
            return "SELECT hft_employee_login.employee_provider_rebind_v1('HF101-HFT','"+emp+"','"+email+"',"+str(version)+","+str(ev)+",'HF101-OWNER','HF101-OWNER-SUB','HF101-OWNER-PERSON',1,1,'HF101-WH','Synthetic recovery authority',repeat('c',64));"
        # Use the actual shared RoleService/RoleStore on the existing disposable
        # database over its private Unix socket. No network or live credentials.
        worker=subprocess.run(["node","--experimental-strip-types",str(ROOT/"tests/postgres/hf101_role_service_worker.ts"),socket_dir],cwd=ROOT,text=True,capture_output=True,timeout=90)
        if worker.returncode:raise RuntimeError(worker.stdout[-2000:]+"\n"+worker.stderr[-6000:])
        assert "HF101_ROLE_SERVICE_PG18=PASS" in worker.stdout
        print(worker.stdout.strip())
        assignment("HF101-A",1,["VIEWER"]);assert query(ctx("A",2))["assignments"][0]["periods"][0]["roles"]==["VIEWER"]
        deny(rebind("HF101-A","a@example.invalid",2),"HF101_REBIND_REVOKE_ROLES_FIRST")
        assignment("HF101-A",2,[]);assert query(ctx("A",2))["assignments"][0]["periods"]==[]
        assert q(reg("HF101-A","a-new@example.invalid",2),user="hf101_gateway").stdout.strip()=="3"
        deny(ctx("A",2),"HF101_EMPLOYEE_SESSION_DENIED")
        deny(check,"HF101_EMPLOYEE_SESSION_DENIED",user="hf101_role_runtime")
        deny(claim("a@example.invalid","20001"),"HF101_EMPLOYEE_LOGIN_DENIED")
        deny(claim("a-new@example.invalid","99999"),"HF101_EMPLOYEE_LOGIN_DENIED")
        assert query(claim("a-new@example.invalid","20001"))["loginVersion"]==3
        q("UPDATE hft.employee SET active=false,version=version+1 WHERE employee_id='HF101-A';")
        deny(ctx("A",3),"HF101_EMPLOYEE_SESSION_DENIED")
        deny(claim("a-new@example.invalid","20001"),"HF101_EMPLOYEE_LOGIN_DENIED")
        q("UPDATE hft.employee SET active=true,version=version+1 WHERE employee_id='HF101-A';")
        deny(ctx("A",3),"HF101_EMPLOYEE_SESSION_DENIED")
        assert query(claim("a-new@example.invalid","20001"))["employeeVersion"]==3
        deny(rebind("HF101-A","replacement@example.invalid",3,1),"HF101_LOGIN_VERSION_CONFLICT")
        deny(rebind("HF101-A","replacement@example.invalid",3,3).replace("repeat('c',64)","repeat('0',64)"),"HF101_REBIND_EVIDENCE_REQUIRED")
        assert q(rebind("HF101-A","replacement@example.invalid",3,3),user="hf101_gateway").stdout.strip()=="4"
        deny(ctx("A",3,3),"HF101_EMPLOYEE_SESSION_DENIED")
        deny(claim("replacement@example.invalid","20001"),"HF101_EMPLOYEE_LOGIN_DENIED")
        deny(claim("replacement@example.invalid","20002"),"HF101_EMPLOYEE_LOGIN_DENIED")
        recovered=query(claim("replacement@example.invalid","20003"))
        assert recovered["employeeId"]=="HF101-A" and recovered["loginVersion"]==5 and recovered["assignments"][0]["periods"]==[]
        assert q("SELECT count(*) FROM hft_employee_login.employee_login_event WHERE action='PROVIDER_REBIND' AND previous_email='a-new@example.invalid' AND new_email='replacement@example.invalid' AND evidence_sha256=repeat('c',64) AND retired_subject_sha256=encode(sha256(convert_to('20001','UTF8')),'hex');").stdout.strip()=="1"
        deny("SELECT * FROM hft_employee_login.employee_login_registration","permission denied")
        deny("SELECT * FROM hft_employee_login.employee_login_registration","permission denied",user="hf101_role_runtime")
        deny("SELECT * FROM hft.employee","permission denied")
        assert q("SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='hft_employee_login' AND has_function_privilege('hf101_gateway',p.oid,'EXECUTE')").stdout.strip()=="6"
        deny("UPDATE hft_employee_login.employee_login_event SET reason='tampered'","permission denied")
        deny("DELETE FROM hft_employee_login.employee_login_event","HF101_LOGIN_AUDIT_IMMUTABLE",user="postgres")
        assert int(q("SELECT count(*) FROM hft_employee_login.employee_login_event").stdout)>5
        print("HF101_DIRECTORY_AND_PROVIDER_REBIND_PG18=PASS; scoped directory, missing binding, role revocation, old provider denial, immutable recovery event")
        print("HF101_EMPLOYEE_LOGIN_PG18=PASS; canonical registration, two identities, pending role, duplicate/conflict denial, role persistence/revocation, email change, deactivation/old session denial, audit and gateway ACL")
        # V13-021 guarded incremental remembered-device tests run only in this disposable database.
        remember_src=(ROOT/"review-candidates/v13-021-remembered-device/10-remembered-device.NONEXECUTABLE.sql").read_text()
        remember_stop="DO $STOP_V13021$ BEGIN\n RAISE EXCEPTION 'HFT_REMEMBERED_DEVICE_INSTALLATION_NOT_ADMITTED';\nEND $STOP_V13021$;"
        # This identity owner has the original schema ownership; no installer privileges are retained.
        # The original fixture switches the provider admin later; admission is tested before that switch.
        deny(remember_src,"HFT_REMEMBERED_DEVICE_INSTALLATION_NOT_ADMITTED",user="postgres")
        assert remember_src.count(remember_stop)==1
        q("SET ROLE hft_r1_employee_login_owner;\n"+remember_src.replace(remember_stop,"")+"\nRESET ROLE;")
        q("GRANT EXECUTE ON FUNCTION hft_employee_login.employee_remember_issue_v1(uuid,text,text,text,text,text,text,bigint,bigint,uuid,text),hft_employee_login.employee_remember_assert_v1(uuid,text),hft_employee_login.employee_remember_revoke_v1(uuid,text) TO hf101_gateway;")
        def rm_issue(s,d,old="NULL,NULL",version=1):
            return "SELECT hft_employee_login.employee_remember_issue_v1('"+s+"',repeat('"+d+"',64),'HF101-HFT','HF101-OWNER','HF101-OWNER-SUB','HF101-OWNER-PERSON','HF101-SITE',1,"+str(version)+","+old+");"
        def rm_assert(s,d):return "SELECT hft_employee_login.employee_remember_assert_v1('"+s+"',repeat('"+d+"',64));"
        def rm_revoke(s,d):return "SELECT hft_employee_login.employee_remember_revoke_v1('"+s+"',repeat('"+d+"',64));"
        d1,d2,d3=[str(uuid.uuid4()) for _ in range(3)]
        a=query(rm_issue(d1,"a"))
        assert a["sessionId"]==d1 and 2591995<=a["expiresAt"]-time.time()<=2592001
        assert query(rm_assert(d1,"a"))==a
        deny(rm_assert(d1,"b"),"HFREMEMBER_SESSION_DENIED")
        deny(rm_assert(d1,"a"),"permission denied",user="hf101_role_runtime")
        deny("SELECT * FROM hft_employee_login.employee_remembered_device_v1","permission denied")
        deny("UPDATE hft_employee_login.employee_remembered_device_v1 SET revoked_at=clock_timestamp()","permission denied")
        deny(rm_issue(d2,"b",version=999),"HF101_EMPLOYEE_SESSION_DENIED")
        a2=query(rm_issue(d2,"b","'"+d1+"',repeat('a',64)"))
        deny(rm_assert(d1,"a"),"HFREMEMBER_SESSION_DENIED")
        assert query(rm_assert(d2,"b"))==a2
        assert q(rm_revoke(d2,"a"),user="hf101_gateway").stdout.strip()=="f"
        assert q(rm_revoke(d2,"b"),user="hf101_gateway").stdout.strip()=="t"
        assert q(rm_revoke(d2,"b"),user="hf101_gateway").stdout.strip()=="f"
        deny(rm_assert(d2,"b"),"HFREMEMBER_SESSION_DENIED")
        query(rm_issue(d3,"c"))
        q("UPDATE hft_employee_login.employee_remembered_device_v1 SET issued_at=issued_at-interval '2592001 seconds',expires_at=expires_at-interval '2592001 seconds' WHERE session_id='"+d3+"';")
        deny(rm_assert(d3,"c"),"HFREMEMBER_SESSION_DENIED")
        pins=(ROOT/"lib/hft/live/employee-remembered-pins.ts").read_text()
        for user,n in [("hf101_gateway",9),("hf101_role_runtime",1)]:
            rows=json.loads(q("SELECT jsonb_agg(to_jsonb(t)) FROM ("+json.loads(re.search(r'const functionsSql=("(?:[^"\\\\]|\\\\.)*");',backend).group(1))+") t",user=user).stdout)
            assert len(rows)==11 and sum(x["executable"] for x in rows)==n,rows
            for x in rows:
                if x["name"].startswith("employee_remember_"):
                    assert hashlib.sha256(x["body"].encode()).hexdigest() in pins and not x["public_execute"] and x["definer"] and x["secure_owner"],x
        print("V13_021_REMEMBERED_DEVICE_PG18=PASS; guard, exact pins, 30-day expiry, rotation, revoke, stale identity, wrong token and runtime table ACL")
        q("DROP FUNCTION hft_employee_login.employee_remember_issue_v1(uuid,text,text,text,text,text,text,bigint,bigint,uuid,text),hft_employee_login.employee_remember_assert_v1(uuid,text),hft_employee_login.employee_remember_revoke_v1(uuid,text); DROP TABLE hft_employee_login.employee_remembered_device_v1;")
        # New separate read gateway, candidate STOP remains enforced outside this
        # network-isolated PG18 fixture. No original HF101 body/owner grants edited.
        reader_src=(ROOT/"review-candidates/hf110-master-read/10-master-read.NONEXECUTABLE.sql").read_text()
        reader_stop="""DO $STOP_HF110$ BEGIN
 RAISE EXCEPTION 'HF110_MASTER_READ_INSTALLATION_NOT_ADMITTED';
END $STOP_HF110$;"""
        deny(reader_src,"HF110_MASTER_READ_INSTALLATION_NOT_ADMITTED",user="postgres")
        assert reader_src.count(reader_stop)==1
        assert reader_src.count("TO hft_r1_employee_login_np_login")==2
        q(reader_src.replace(reader_stop,"").replace("TO hft_r1_employee_login_np_login","TO hf101_gateway"))
        q("""INSERT INTO hft.item(legal_entity_id,item_code,uom,control_type,active) VALUES('HF101-HFT','TEST-ITEM','Each','BATCH',true);
INSERT INTO hft.location(legal_entity_id,warehouse_id,location_id,active) VALUES('HF101-HFT','HF101-WH','TEST-RACK-L1',true);
INSERT INTO hft.supplier(legal_entity_id,supplier_id,legal_name,active) VALUES('HF101-HFT','TEST-SUP','Synthetic supplier',true);""")
        def read(kind,query="",record="",warehouse="HF101-WH",actor="'HF101-OWNER','HF101-OWNER-SUB','HF101-OWNER-PERSON',1,1",site="HF101-SITE"):
            return "SELECT hft_master_read.master_list_v1('HF101-HFT',"+actor+",'"+site+"','"+warehouse+"','"+kind+"','"+query+"','','"+record+"');"
        # Real literal preservation, scoped selection, search, empty result.
        assert query(read("ITEM"))["rows"]==[{"code":"TEST-ITEM","name":None,"uom":"Each","tracking":"BATCH","parent":None,"active":True,"revision":"1"}]
        assert len(query(read("LOCATION",query="rack"))["rows"])==1
        assert query(read("SUPPLIER",record="TEST-SUP"))["rows"][0]["name"]=="Synthetic supplier"
        assert query(read("ITEM",query="missing"))["rows"]==[]
        deny(read("ITEM",warehouse="WRONG-WH"),"HF110_READ_SCOPE_DENIED")
        deny(read("ITEM",site="WRONG-SITE"),"HF110_READ_SCOPE_DENIED")
        deny(read("ITEM",actor="'HF101-A','HF101-A-SUB','HF101-A-PERSON',5,3"),"HF110_READ_SCOPE_DENIED")
        deny(read("ITEM",actor="'HF101-OWNER','HF101-OWNER-SUB','HF101-OWNER-PERSON',99,1"),"HF101_EMPLOYEE_SESSION_DENIED")
        deny(read("ITEM"),"permission denied",user="hf101_role_runtime")
        deny("SELECT * FROM hft.item","permission denied")
        deny("INSERT INTO hft.item(legal_entity_id,item_code,uom,control_type) VALUES('HF101-HFT','BAD','EA','NONE')","permission denied")
        admission=(ROOT/"lib/hft/live/master-read-admission.ts").read_text()
        body=json.loads(admission.split("MASTER_READ_BODY=",1)[1].split(";\nexport const",1)[0])
        sql=admission.split("masterReadCatalogSql=`",1)[1].split("`;",1)[0]
        for user,expected in (("hf101_gateway",True),("hf101_role_runtime",False)):
            rows=json.loads(q("SELECT jsonb_agg(to_jsonb(t)) FROM ("+sql+") t;",user=user).stdout)
            assert len(rows)==1 and rows[0]["body"]==body and rows[0]["safe"] is True and rows[0]["executable"] is expected and rows[0]["grantable"] is False,rows

        # Existing scoped account and role checks remain independently usable
        # both before installation and after revoking the reader grant.
        q("INSERT INTO hft.legal_entity(id,name) VALUES('OTHER-HFT','Synthetic unrelated company'); INSERT INTO hft.item(legal_entity_id,item_code,uom,control_type) VALUES('OTHER-HFT','OTHER-ITEM','EA','NONE');")
        assert len(query(read("ITEM"))["rows"])==1
        deny(read("ITEM").replace("'HF101-HFT'","'OTHER-HFT'"),"HF101_EMPLOYEE_SESSION_DENIED")
        q("INSERT INTO hft.item(legal_entity_id,item_code,uom,control_type) SELECT 'HF101-HFT','TEST-'||lpad(i::text,3,'0'),'Each','BATCH' FROM generate_series(1,101) i;")
        first=query(read("ITEM"))["rows"]
        assert len(first)==101
        cursor=first[99]["code"]
        second=query(read("ITEM").replace(",'','','');",",'','"+cursor+"','');"))["rows"]
        assert len(second)==2 and not set(x["code"] for x in second)&set(x["code"] for x in first[:100]),second
        # A second unexpected definer grant must fail the exact reader catalog.
        q("GRANT SELECT ON hft.employee TO hft_r1_master_reader_owner;")
        unsafe=json.loads(q("SELECT jsonb_agg(to_jsonb(t)) FROM ("+sql+") t;",user="hf101_gateway").stdout)
        assert unsafe[0]["safe"] is False
        q("REVOKE SELECT ON hft.employee FROM hft_r1_master_reader_owner;")
        # Only the networkless Docker fixture is used here. PostgreSQL records
        # superuser role grants under the bootstrap identity, so a separately
        # created synthetic superuser cannot stand in for that grantor. Rename
        # the fixture's bootstrap role after completing the inherited campaign.
        # Never apply this to a provider cluster or an existing database.
        assert json.loads(run("inspect",C).stdout)[0]["HostConfig"]["NetworkMode"]=="none"
        assert q("SELECT oid=10 AND rolsuper FROM pg_roles WHERE rolname=current_user;").stdout.strip()=="t"
        q("CREATE ROLE hf110_fixture_rename LOGIN SUPERUSER;")
        q("ALTER ROLE postgres RENAME TO cloud_admin;",user="hf110_fixture_rename")
        def admin(sql_text):return q(sql_text,user="cloud_admin")
        admin("DROP ROLE hf110_fixture_rename;")
        admin("""CREATE ROLE hft_r1_retained_masters_np077_owner LOGIN NOINHERIT CREATEROLE;
CREATE ROLE hf110_unexpected NOLOGIN NOINHERIT;
ALTER DATABASE hft_r1_disposable_hf101 OWNER TO hft_r1_retained_masters_np077_owner;
GRANT hft_r1_master_reader_owner TO hft_r1_retained_masters_np077_owner WITH ADMIN TRUE, INHERIT FALSE, SET FALSE GRANTED BY CURRENT_USER;""")
        def reader_safe():
            rows=json.loads(q("SELECT jsonb_agg(to_jsonb(t)) FROM ("+sql+") t;",user="hf101_gateway").stdout)
            return rows[0]["safe"]
        assert reader_safe() is True
        assert admin("SELECT NOT pg_has_role('hft_r1_retained_masters_np077_owner','hft_r1_master_reader_owner','SET') AND NOT pg_has_role('hft_r1_retained_masters_np077_owner','hft_r1_master_reader_owner','USAGE') AND pg_has_role('hft_r1_retained_masters_np077_owner','hft_r1_master_reader_owner','MEMBER WITH ADMIN OPTION');").stdout.strip()=="t"
        deny("SET ROLE hft_r1_master_reader_owner;","permission denied",user="hft_r1_retained_masters_np077_owner")
        def provider_grant(options):
            admin("GRANT hft_r1_master_reader_owner TO hft_r1_retained_masters_np077_owner WITH "+options+" GRANTED BY CURRENT_USER;")
        provider_grant("SET TRUE")
        assert reader_safe() is False
        provider_grant("SET FALSE")
        assert reader_safe() is True
        provider_grant("INHERIT TRUE")
        assert reader_safe() is False
        provider_grant("INHERIT FALSE")
        assert reader_safe() is True
        provider_grant("ADMIN FALSE")
        assert reader_safe() is False
        provider_grant("ADMIN TRUE")
        assert reader_safe() is True
        admin("GRANT hft_r1_master_reader_owner TO hf110_unexpected WITH ADMIN TRUE, INHERIT FALSE, SET FALSE GRANTED BY CURRENT_USER;")
        assert reader_safe() is False
        admin("REVOKE hft_r1_master_reader_owner FROM hf110_unexpected GRANTED BY CURRENT_USER;")
        assert reader_safe() is True
        admin("GRANT hf110_unexpected TO hft_r1_master_reader_owner WITH INHERIT FALSE, SET FALSE;")
        assert reader_safe() is False
        admin("REVOKE hf110_unexpected FROM hft_r1_master_reader_owner;")
        assert reader_safe() is True
        admin("GRANT hft_r1_retained_masters_np077_owner TO hf110_unexpected WITH INHERIT FALSE, SET TRUE;")
        assert reader_safe() is False
        admin("REVOKE hft_r1_retained_masters_np077_owner FROM hf110_unexpected;")
        assert reader_safe() is True
        admin("REVOKE hft_r1_master_reader_owner FROM hft_r1_retained_masters_np077_owner GRANTED BY CURRENT_USER; ALTER DATABASE hft_r1_disposable_hf101 OWNER TO cloud_admin;")
        assert reader_safe() is True
        print("HF110_PROVIDER_ADMIN_ONLY_CATALOG=PASS; exact provider grant, effective SET/INHERIT denied, wrong admin and indirect admin denied, zero-edge control")
        if os.environ.get("HF_PROVIDER_CRYPTO_QUALIFICATION")=="1":
            # The accepted fixture is a networkless private socket, not retained.
            # Re-establish the exact provider admin edge and DB owner for capsule.
            admin("ALTER DATABASE hft_r1_disposable_hf101 OWNER TO hft_r1_retained_masters_np077_owner; GRANT hft_r1_master_reader_owner TO hft_r1_retained_masters_np077_owner WITH ADMIN TRUE, INHERIT FALSE, SET FALSE GRANTED BY CURRENT_USER;")
            oid=admin("SELECT oid::text FROM pg_database WHERE datname=current_database();").stdout.strip()
            worker=subprocess.run(["node","--experimental-strip-types",str(ROOT/"tests/postgres/hf_provider_crypto_admission_worker.mjs")],input=json.dumps(dict(socket=socket_dir,db=DB,oid=oid)),text=True,capture_output=True,timeout=180)
            if worker.returncode:raise RuntimeError(worker.stdout[-1500:]+"\n"+worker.stderr[-6000:])
            assert "HF_PROVIDER_CRYPTO_ADMISSION_PG18=PASS" in worker.stdout
            print(worker.stdout.strip(),flush=True)

        admin("REVOKE EXECUTE ON FUNCTION hft_master_read.master_list_v1(text,text,text,text,bigint,bigint,text,text,text,text,text,text) FROM hf101_gateway;")
        deny(read("ITEM"),"permission denied")
        assert query(ctx("OWNER",1))["employeeId"]=="HF101-OWNER"
        print("HF110_SCOPED_MASTER_READ_PG18=PASS; actual owner reads, literal UOM, search/GET, cross-scope/pending/stale/direct table denials, exact reader catalog and rollback")
    finally:
        # The isolated container changes permissions on its bind-mounted socket
        # directory. Restore owner access before stopping, then use graceful
        # PostgreSQL shutdown so the socket and lock files are removed.
        # The enclosing host directory remains private (0700) throughout.
        run("exec","--user","0",C,"chmod","0777","/var/run/postgresql",check=False)
        run("stop","--time","10",C,check=False)
        run("rm","-f",C,check=False)
        shutil.rmtree(socket_root)
        assert not os.path.exists(socket_root), "HF101_DISPOSABLE_SOCKET_CLEANUP_FAILED"
        print("HF101_DISPOSABLE_SOCKET_CLEANUP=PASS")
if __name__=="__main__":main()

