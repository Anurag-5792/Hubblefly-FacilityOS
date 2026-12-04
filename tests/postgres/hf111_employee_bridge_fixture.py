#!/usr/bin/env python3
"""Actual HF101 signed cookies -> protected P3 employee writer on disposable PG18."""
import hashlib,json,subprocess,secrets,uuid
import hf109_protected_integration_fixture as base

def exercise(q,db,container,root,quote):
    assert db.startswith("hft_r1_disposable_hf109_")
    assert json.loads(base.run("inspect",container).stdout)[0]["HostConfig"]["NetworkMode"]=="none"
    oid=q("SELECT oid::text FROM pg_database WHERE datname=current_database();").stdout.strip()
    def guarded(path,stop,code,blob=None):
        raw=(root/path).read_bytes()
        if blob:assert hashlib.sha1(b"blob "+str(len(raw)).encode()+b"\0"+raw).hexdigest()==blob
        src=raw.decode()
        assert src.count(stop)==1
        refused=q(src,check=False)
        assert refused.returncode and code in refused.stderr,refused.stderr
        guard="DO $hf111_fixture$ BEGIN IF current_database()<>"+quote(db)+" OR (SELECT oid::text FROM pg_database WHERE datname=current_database())<>"+quote(oid)+" OR session_user<>'hft_engineering' OR inet_server_addr() IS NOT NULL THEN RAISE EXCEPTION 'HF111_ISOLATED_FIXTURE_REQUIRED'; END IF; END $hf111_fixture$;"
        return src.replace(stop,guard)
    role=guarded("db/security/HFT-R1-APP-ROLE-ASSIGNMENT-NONEXECUTABLE.sql","DO $STOP_APP_ROLE_ASSIGNMENT$ BEGIN\n RAISE EXCEPTION 'HFT_APP_ROLE_BACKEND_INSTALLATION_NOT_ADMITTED';\nEND $STOP_APP_ROLE_ASSIGNMENT$;","HFT_APP_ROLE_BACKEND_INSTALLATION_NOT_ADMITTED","f4376b476aac5da377a5ab8b23b51e884d491622")
    q(role)
    login=guarded("review-candidates/hf101-employee-login/10-employee-login.NONEXECUTABLE.sql","DO $STOP_HF101$ BEGIN\n RAISE EXCEPTION 'HF101_EMPLOYEE_LOGIN_INSTALLATION_NOT_ADMITTED';\nEND $STOP_HF101$;","HF101_EMPLOYEE_LOGIN_INSTALLATION_NOT_ADMITTED","ab8736d2e6fb2fbef24efe43b1af8158f63d43e2")
    # Separate original owner, no changes to accepted native function bodies.
    q("GRANT USAGE ON SCHEMA hft,hft_app_roles TO hft_r1_employee_login_owner; GRANT SELECT ON hft.employee,hft.legal_entity,hft.site,hft.warehouse,hft_app_roles.identity_binding,hft_app_roles.scope_lock,hft_app_roles.assignment TO hft_r1_employee_login_owner; GRANT REFERENCES ON hft_app_roles.identity_binding TO hft_r1_employee_login_owner; GRANT CREATE ON DATABASE "+db+" TO hft_r1_employee_login_owner;")
    # Run guarded derivative as engineering, then transfer objects exactly to
    # the dedicated owner (no fixture-only mutation of accepted bodies).
    q(login)
    q("ALTER SCHEMA hft_employee_login OWNER TO hft_r1_employee_login_owner; ALTER TABLE hft_employee_login.employee_login_registration OWNER TO hft_r1_employee_login_owner; ALTER TABLE hft_employee_login.employee_login_event OWNER TO hft_r1_employee_login_owner;")
    q("""DO $owners$ DECLARE f record; BEGIN FOR f IN SELECT p.oid::regprocedure AS proc FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='hft_employee_login' LOOP EXECUTE 'ALTER FUNCTION '||f.proc||' OWNER TO hft_r1_employee_login_owner'; END LOOP; END $owners$;""")
    q("REVOKE CREATE ON DATABASE "+db+" FROM hft_r1_employee_login_owner;")
    q("""GRANT USAGE ON SCHEMA hft_employee_login TO hft_r1_employee_login_np_login;
GRANT EXECUTE ON FUNCTION hft_employee_login.employee_email_register_v1(text,text,text,bigint,text,text,text,bigint,bigint,text,text),hft_employee_login.employee_google_claim_v1(text,text),hft_employee_login.employee_login_context_v1(text,text,text,text,bigint,bigint) TO hft_r1_employee_login_np_login;""")
    bridge=guarded("review-candidates/hf111-employee-p3/10-employee-p3.NONEXECUTABLE.sql","DO $STOP_HF111$ BEGIN RAISE EXCEPTION 'HF111_EMPLOYEE_P3_INSTALLATION_NOT_ADMITTED'; END $STOP_HF111$;","HF111_EMPLOYEE_P3_INSTALLATION_NOT_ADMITTED")
    q(bridge)
    body=json.loads((root/"lib/hft/live/employee-p3-pin.ts").read_text().split("EMPLOYEE_P3_BODY=",1)[1].strip().rstrip(";"))
    assert q("SELECT prosrc="+quote(body)+" FROM pg_proc WHERE oid='hft_p3_employee.execute_v1(text,jsonb,jsonb,jsonb,text)'::regprocedure;").stdout.strip()=="t"
    assert q("SELECT encode(sha256(convert_to(prosrc,'UTF8')),'hex') FROM pg_proc WHERE oid='hft_employee_login.employee_login_context_v1(text,text,text,text,bigint,bigint)'::regprocedure;").stdout.strip()=="60f09abd2701c1dda282ff648a0fe8cd7cf0a58d241a6c02022238bcdebf5d29"
    k1,k2=secrets.token_bytes(32),secrets.token_bytes(32)
    q("INSERT INTO hft_secret.p3_master_invocation_key VALUES(1,decode("+quote(k1.hex())+",'hex'),now()-interval '1 day',now()+interval '1 day',NULL); INSERT INTO hft_secret.p3_master_decision_key VALUES(1,decode("+quote(k2.hex())+",'hex'),now()-interval '1 day',now()+interval '1 day',NULL);")
    q("""INSERT INTO hft.legal_entity(id,name) VALUES('FIX111','Synthetic entity');
INSERT INTO hft.site(legal_entity_id,id,name) VALUES('FIX111','SITE1','Synthetic site');
INSERT INTO hft.warehouse(legal_entity_id,warehouse_id,site_id,name) VALUES('FIX111','WH1','SITE1','Synthetic warehouse');
INSERT INTO hft.employee(legal_entity_id,employee_id,site_id,full_name,department,designation,active) VALUES('FIX111','MAKER','SITE1','Synthetic maker','QA','Maker',true),('FIX111','REVIEWER','SITE1','Synthetic reviewer','QA','Reviewer',true);
INSERT INTO hft_app_roles.identity_binding VALUES('maker111','FIX111','MAKER','PERSON1',true),('reviewer111','FIX111','REVIEWER','PERSON2',true);
INSERT INTO hft_app_roles.scope_lock(legal_entity_id,site_id,warehouse_id) VALUES('FIX111','SITE1','WH1');
INSERT INTO hft_employee_login.employee_login_registration(legal_entity_id,employee_id,subject,person_id,email,google_subject) VALUES('FIX111','MAKER','maker111','PERSON1','maker@example.invalid','1001'),('FIX111','REVIEWER','reviewer111','PERSON2','reviewer@example.invalid','1002');
INSERT INTO hft.approval_human(legal_entity_id,person_id,identity_evidence_sha256,verified_by,valid_from,valid_until) SELECT 'FIX111',p,repeat('a',64),'fixture-only',now()-interval '1 day',now()+interval '1 day' FROM unnest(ARRAY['PERSON1','PERSON2','PERSON3']) p;
INSERT INTO hft.approval_human_login VALUES('FIX111','maker111','PERSON1'),('FIX111','reviewer111','PERSON2'),('FIX111','employee111','PERSON3');
INSERT INTO hft.employee_person_link(legal_entity_id,employee_id,person_id,identity_evidence_sha256,verified_by_subject,valid_from,valid_until) VALUES('FIX111','MAKER','PERSON1',repeat('b',64),'fixture-only',now()-interval '1 day',now()+interval '1 day'),('FIX111','REVIEWER','PERSON2',repeat('b',64),'fixture-only',now()-interval '1 day',now()+interval '1 day');
INSERT INTO hft.p3_master_actor_grant VALUES('FIX111','SITE1','WH1','maker111',true,true,true,repeat('c',64)),('FIX111','SITE1','WH1','reviewer111',true,false,true,repeat('c',64));
INSERT INTO hft.p3_master_action_policy SELECT 'FIX111','SITE1','WH1','EMPLOYEE',o,1,true,true,false,repeat('d',64),now()-interval '1 day',now()+interval '1 day' FROM unnest(ARRAY['CREATE','EDIT','ACTIVATE']) o;
INSERT INTO hft.p3_master_approver_qualification SELECT 'FIX111','SITE1','WH1','PERSON2','EMPLOYEE',o,now()-interval '1 day',now()+interval '1 day',repeat('e',64) FROM unnest(ARRAY['CREATE','EDIT','ACTIVATE']) o;""")
    scope=dict(legalEntityId="FIX111",siteId="SITE1",warehouseId="WH1")
    def enc(v):return quote(json.dumps(v,separators=(',',':')))+"::jsonb"
    def assignment(emp,revision,roles):
        a=dict(employeeId=emp,scope=scope,revision=revision,revokedFrom=None,periods=[dict(**{"from":"2020-01-01T00:00:00.000Z","to":None},roles=roles)])
        req=str(uuid.uuid4());ev=dict(requestId=req,after=a,actorSubject="FIXTURE",actorSessionId="FIXTURE",reason="Synthetic qualified assignment")
        q("BEGIN; INSERT INTO hft_app_roles.assignment VALUES('FIX111','SITE1','WH1',"+quote(emp)+","+str(revision)+","+enc(a)+") ON CONFLICT(legal_entity_id,site_id,warehouse_id,employee_id) DO UPDATE SET revision=excluded.revision,snapshot=excluded.snapshot; INSERT INTO hft_app_roles.assignment_event(request_id,legal_entity_id,site_id,warehouse_id,employee_id,revision,event,event_sha256) VALUES("+quote(req)+",'FIX111','SITE1','WH1',"+quote(emp)+","+str(revision)+","+enc(ev)+",repeat('a',64)); COMMIT;")
    assignment("MAKER",1,["OWNER_ADMIN"]);assignment("REVIEWER",1,["OWNER_ADMIN"])
    actors={emp:dict(legalEntityId="FIX111",siteId="SITE1",employeeId=emp,subject=emp.lower()+"111",personId=person,loginVersion=1,employeeVersion=1) for emp,person in [("MAKER","PERSON1"),("REVIEWER","PERSON2")]}
    def sign(action,p,who="MAKER"):
        x=subprocess.run(["node","--experimental-strip-types",str(root/"tests/postgres/hf111_employee_proof_worker.mjs")],input=json.dumps(dict(actor=actors[who],raw=dict(action=action,payload=p),key=k1.hex(),decisionKey=k2.hex())),text=True,capture_output=True,check=True,timeout=30)
        return json.loads(x.stdout)
    def call(envelope,mode=None,denied=None):
        m=mode or envelope["action"];read=m=="READ"
        stmt="SELECT pg_advisory_lock"+("_shared" if read else "")+"(1212568624,77); BEGIN ISOLATION LEVEL "+("REPEATABLE READ READ ONLY" if read else "SERIALIZABLE")+"; SELECT hft_p3_employee.execute_v1("+quote(m)+","+enc(envelope["payload"])+","+enc(envelope["proof"])+","+enc(envelope["actor"])+","+quote(envelope["bridgeMac"])+"); COMMIT;"
        out=q(stmt,user="hft_r1_p3_employee_np_login",check=False)
        if denied:
            assert out.returncode and denied in out.stderr,(denied,out.stderr);return
        assert out.returncode==0,out.stderr
        return json.loads(out.stdout.strip().splitlines()[-1])
    def read(intent,who="MAKER",record=None):
        v=dict(intent=intent,kind="EMPLOYEE",**scope,search="")
        if record:v["recordId"]=record
        e=sign("READ",v,who);assert call(e,"OPEN_READ")["state"]=="SESSION_ADMITTED";return call(e)["records"]
    def change(op,version,values):
        p=dict(contractVersion="HFT-R1-P3-MASTER-V1",requestId=str(uuid.uuid4()),kind="EMPLOYEE",operation=op,**scope,recordId="EMP111",expectedVersion=str(version),reason="Synthetic authorized change",values=values)
        e=sign("SUBMIT",p)
        bad={**e,"actor":{**e["actor"],"personId":"PERSON2"}}
        call(bad,denied="HF111_SESSION_MAC_DENIED")
        bad={**e,"payload":{**p,"warehouseId":"OTHER"}}
        call(bad,denied="HF111_PROOF_BINDING_DENIED")
        assert call(e)=={"state":"PENDING_APPROVAL","requestId":p["requestId"]}
        assert any(row["request_id"]==p["requestId"] for row in read("REQUESTS"))
        queue=read("REVIEW_QUEUE","REVIEWER")
        row=next(x for x in queue if x["request_id"]==p["requestId"])
        d=dict(decisionVersion="HFT-R1-P3-EMPLOYEE-DECISION-V1",requestId=p["requestId"],requestPayloadSha256=row["payload_sha256"],recordId=p["recordId"],expectedVersion=str(version),policyRevision=row["policy_revision"],decision="APPROVED",evidenceSha256="f"*64,reason="Independent synthetic reviewer",**scope)
        call(sign("DECIDE",d),denied="P3_ELIGIBLE_INDEPENDENT_PERSON_REQUIRED")
        decision=sign("DECIDE",d,"REVIEWER")
        out=call(decision);assert out["state"]=="APPLIED" and out["version"]==str(version+1)
        call(decision,denied="P3_DECISION_SOURCE_OR_REVISION_CONFLICT")
        observed=read("GET",record="EMP111")[0]
        assert str(observed["version"])==str(version+1) and observed["active"]==(op=="ACTIVATE")
    change("CREATE",0,dict(fullName="Synthetic employee",department="QA",designation="Operator",siteId="SITE1"))
    change("EDIT",1,dict(fullName="Synthetic employee",department="QA",designation="Technician",siteId="SITE1"))
    change("ACTIVATE",2,{})
    b=dict(requestId=str(uuid.uuid4()),kind="EMPLOYEE",**scope,recordId="EMP111",expectedVersion="3",reason="Verified synthetic person mapping")
    call(sign("BIND",b),denied="HF111_TARGET_PERSON_EVIDENCE_REQUIRED")
    # Independent fixture governance supplies the actual typed person link.
    q("INSERT INTO hft.employee_person_link VALUES('FIX111','EMP111','PERSON3',repeat('c',64),'fixture-only',now()-interval '1 day',now()+interval '1 day');")
    binding=sign("BIND",b);assert call(binding)==dict(state="BINDING_VERIFIED",employeeId="EMP111",version="3",emailRegistrationRequired=True,rolesGranted=False)
    call(binding,denied="HF111_DUPLICATE_OR_SELF_BINDING_DENIED")
    assert q("SELECT count(*) FROM hft_p3_employee.binding_event;").stdout.strip()=="1"
    assert q("SELECT count(*) FROM hft_app_roles.assignment WHERE employee_id='EMP111';").stdout.strip()=="0"
    # Original HF101 registration and verified-provider claim are reused;
    # this is a synthetic provider subject, not a genuine Google login.
    login="hft_r1_employee_login_np_login"
    assert q("SELECT hft_employee_login.employee_email_register_v1('FIX111','EMP111','new@example.invalid',0,'MAKER','maker111','PERSON1',1,1,'WH1','Synthetic verified mailbox');",user=login).stdout.strip()=="1"
    claimed=json.loads(q("SELECT hft_employee_login.employee_google_claim_v1('new@example.invalid','1003');",user=login).stdout)
    assert claimed["employeeId"]=="EMP111" and claimed["personId"]=="PERSON3" and claimed["assignments"]==[] and claimed["loginVersion"]==2
    stale=sign("READ",dict(intent="LIST",kind="EMPLOYEE",**scope,search=""))
    assignment("MAKER",2,["VIEWER"]);call(stale,"OPEN_READ",denied="HF111_CURRENT_ROLE_SCOPE_DENIED")
    assignment("MAKER",3,["OWNER_ADMIN"])
    q("UPDATE hft.employee SET version=version+1 WHERE legal_entity_id='FIX111' AND employee_id='MAKER';")
    call(stale,"OPEN_READ",denied="HF101_EMPLOYEE_SESSION_DENIED")
    for statement in ["SELECT * FROM hft.employee","SELECT * FROM hft.posting_session","SELECT * FROM hft_p3_employee.binding_event","SELECT hft.p3_submit_master_change_v1('{}'::jsonb,'{}'::jsonb)","SET ROLE hft_r1_p3_master_runtime"]:
        out=q(statement,user="hft_r1_p3_employee_np_login",check=False);assert out.returncode and "permission denied" in out.stderr,out.stderr
    assert q("SELECT count(*) FROM hft.stock_entry;").stdout.strip()=="0"
    print("HF111_AUTHENTICATED_EMPLOYEE_P3_PG18=PASS; signed HF101 cookies, protected employee create/edit/activate, current scoped role and independent approval, canonical binding, original email/claim pending role, stale identity/role and direct runtime access denied",flush=True)
if __name__=="__main__":base.main(bridge=True)
