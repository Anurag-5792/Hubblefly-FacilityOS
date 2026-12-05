#!/usr/bin/env python3
"""HF109 full protected-source compatibility test, disposable Docker PG18.7 only.

No provider connectivity, corporate data, existing database, external trust root,
real credentials or installation authority. Exact accepted review sources are
unchanged. The two STOP-guarded sources are first tested for refusal, then a
separately constructed fixture-only derivative substitutes the STOP with a
private disposable-cluster identity check. All substantive source preflights,
DDL, trigger functions and ACL postflights remain intact. No generated SQL is
retained as an installable artifact.
"""
import hashlib,json,re,subprocess,time,uuid,sys
from pathlib import Path
ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/"tools"))
from hft109_p2_source_order import corrected_p2_source,corrected_grammar_source
from hft109_uom_source_delta import corrected_uom_and_employee_source
C="hf109-"+uuid.uuid4().hex[:12]
DB="hft_r1_disposable_hf109_"+uuid.uuid4().hex[:8]
# Exact HF108 inherited Git blobs; independently compute actual bytes.
SOURCES={
 "HFT-R1-P2-ONE-WRITER-REVIEW.sql":"25489b56cbd5049e409d4ffebaf3c33635ea74b9",
 "HFT-R1-P3-MASTERS-REVIEW.sql":"5f6945c98e71adfb99f7db0b50425ecc60b62a86",
 "HFT-R1-P3-NONEMPLOYEE-APPLY-NONEXECUTABLE.sql":"cc8ad2b4d67442e92854c4325b89cb697b4afc8d",
 "HFT-R1-ITEM-VERSION-PHOTOS-REVIEW.sql":"16c478027637e8f16b805fecc51cf5671b0ea2e1",
 "HFT-R1-OPS-A-VERSIONED-FORWARD-NONEXECUTABLE-CANDIDATE.sql":"f7de0cc9a12bdc24a63894d5cda7bd3208e44ce7",
 "HFT-R1-P0-STORES-PERSISTENCE-REVIEW.sql":"b47f82b5e4845d185caf995a03e6c702d059f0ff",
 "HFT-R1-OPS-A2-PG18-CONSOLIDATED-FORWARD-NONEXECUTABLE.sql":"f17573ce348ab330dd488fedbe1821b5bbf56e9e",
}
def run(*a,data=None,check=True):
    p=subprocess.run(["docker",*a],input=data,text=True,capture_output=True,timeout=180)
    if check and p.returncode:raise RuntimeError(p.stderr[-8000:])
    return p
def q(s,user="hft_engineering",db=None,check=True):
    assert DB.startswith("hft_r1_disposable_hf109_") and re.fullmatch(r"hf109-[a-f0-9]{12}",C)
    return run("exec","-i",C,"psql","-X","-Atq","-v","ON_ERROR_STOP=1","-U",user,"-d",db or DB,data=s,check=check)
def quoted(s):return "'"+s.replace("'","''")+"'"
def source(name):
    b=(ROOT/"db/security"/name).read_bytes()
    assert hashlib.sha1(b"blob "+str(len(b)).encode()+b"\0"+b).hexdigest()==SOURCES[name],name
    return b.decode()
def corrected(name):
    return corrected_uom_and_employee_source(name,corrected_grammar_source(name,source(name).encode()))
def fixture_guarded(name,tag,code):
    s=source(name)
    rejected=q(s,check=False)
    assert rejected.returncode and code in rejected.stderr,rejected.stderr
    rx=r"DO \$"+re.escape(tag)+r"\$[\s\S]*?END \$"+re.escape(tag)+r"\$;"
    found=re.findall(rx,s)
    assert len(found)==1 and code in found[0]
    # This derivative has a random per-run DB name, private network and
    # postmaster catalog identity; cannot be used against retained database.
    oid=q("SELECT oid FROM pg_database WHERE datname=current_database();").stdout.strip()
    guard=("DO $fixture_only$ BEGIN IF current_database()<>"+quoted(DB)+" OR session_user<>'hft_engineering'"
           +" OR (SELECT oid::text FROM pg_database WHERE datname=current_database())<>"+quoted(oid)
           +" OR inet_server_addr() IS NOT NULL OR current_setting('server_version_num')<>'180007'"
           +" THEN RAISE EXCEPTION 'HF109_ISOLATED_FIXTURE_REQUIRED'; END IF; END $fixture_only$;")
    derived=corrected(name) if name!="HFT-R1-OPS-A-VERSIONED-FORWARD-NONEXECUTABLE-CANDIDATE.sql" else s
    return re.sub(rx,lambda _:guard,derived,count=1)

def exercise_p3():
    # Fresh, synthetic evidence and two independent fixture-only principals.
    # Neither application role gets relation or secret-schema access.
    import hmac,secrets
    k1,k2=secrets.token_bytes(32),secrets.token_bytes(32)
    assert k1!=k2
    q("""BEGIN;
INSERT INTO hft.legal_entity(id,name) VALUES ('FIX109','Disposable fixture');
INSERT INTO hft.site(legal_entity_id,id,name) VALUES ('FIX109','SITE1','Fixture');
INSERT INTO hft.warehouse(legal_entity_id,warehouse_id,site_id,name) VALUES ('FIX109','WH1','SITE1','Fixture');
INSERT INTO hft.approval_human(legal_entity_id,person_id,identity_evidence_sha256,verified_by,valid_from,valid_until)
 SELECT 'FIX109',p,repeat('a',64),'fixture-only',now()-interval '1 day',now()+interval '1 day' FROM unnest(ARRAY['PERSON1','PERSON2']) p;
INSERT INTO hft.approval_human_login VALUES ('FIX109','maker109','PERSON1'),('FIX109','reviewer109','PERSON2');
INSERT INTO hft.posting_session(session_id,actor_subject,expires_at) VALUES ('sess-maker109','maker109',now()+interval '1 hour'),('sess-reviewer109','reviewer109',now()+interval '1 hour');
INSERT INTO hft.p3_master_actor_grant VALUES ('FIX109','SITE1','WH1','maker109',true,true,true,repeat('b',64)),('FIX109','SITE1','WH1','reviewer109',true,false,true,repeat('c',64));
INSERT INTO hft.p3_master_action_policy SELECT 'FIX109','SITE1','WH1',k,o,1,true,true,false,repeat('d',64),now()-interval '1 day',now()+interval '1 day' FROM unnest(ARRAY['SUPPLIER','ITEM','EMPLOYEE']) k CROSS JOIN unnest(ARRAY['CREATE','EDIT','ACTIVATE']) o;
INSERT INTO hft.p3_master_approver_qualification SELECT 'FIX109','SITE1','WH1','PERSON2',k,o,now()-interval '1 day',now()+interval '1 day',repeat('e',64) FROM unnest(ARRAY['SUPPLIER','ITEM','EMPLOYEE']) k CROSS JOIN unnest(ARRAY['CREATE','EDIT','ACTIVATE']) o;
COMMIT;""")
    q("INSERT INTO hft_secret.p3_master_invocation_key VALUES (1,decode("+quoted(k1.hex())+",'hex'),now()-interval '1 day',now()+interval '1 day',NULL); INSERT INTO hft_secret.p3_master_decision_key VALUES (1,decode("+quoted(k2.hex())+",'hex'),now()-interval '1 day',now()+interval '1 day',NULL);")
    # Exact function and owner ACL qualification, disposable fixture only.
    q("""BEGIN;
GRANT CREATE ON SCHEMA hft TO hft_r1_p3_master_owner;
ALTER FUNCTION hft.p3_decide_apply_nonemployee_v1(jsonb,jsonb) OWNER TO hft_r1_p3_master_owner;
REVOKE CREATE ON SCHEMA hft FROM hft_r1_p3_master_owner;
GRANT EXECUTE ON FUNCTION hft.p3_nonemployee_decision_fields_v1(jsonb),hft.p3_nonemployee_decision_digest_v1(jsonb) TO hft_r1_p3_master_owner;
GRANT SELECT,INSERT,UPDATE ON hft.supplier,hft.item TO hft_r1_p3_master_owner;
GRANT SELECT ON hft.stock_command,hft.stock_account,hft.serial_registry,hft.grn_line,hft.item_version_photo_coverage_v1 TO hft_r1_p3_master_owner;
-- PostgreSQL row locks require UPDATE on at least one column. Preserve the
-- exact original lock clauses; grants are restricted to nonlogin owner and
-- one identity column on each relation, never to runtime or PUBLIC.
GRANT UPDATE(request_id) ON hft.p3_master_change_request TO hft_r1_p3_master_owner;
GRANT UPDATE(policy_revision) ON hft.p3_master_action_policy TO hft_r1_p3_master_owner;
GRANT UPDATE(warehouse_id) ON hft.warehouse TO hft_r1_p3_master_owner;
GRANT UPDATE(id) ON hft.site,hft.legal_entity TO hft_r1_p3_master_owner;
GRANT UPDATE(session_id) ON hft.posting_session TO hft_r1_p3_master_owner;
GRANT UPDATE(key_version) ON hft_secret.p3_master_decision_key TO hft_r1_p3_master_owner;
GRANT EXECUTE ON FUNCTION hft.p3_decide_apply_nonemployee_v1(jsonb,jsonb) TO hf109_p3_login;
COMMIT;""")
    def enc(v):return quoted(json.dumps(v,separators=(',',':')))+"::jsonb"
    def lp(values):
        return b''.join(len(x.encode()).to_bytes(4,'big')+x.encode() for x in values)
    def proof(domain,actor,digest,key):
        now=int(time.time())
        d=dict(proofVersion=domain,actorSubject=actor,sessionId="sess-"+actor, payloadSha256=digest,issuedAt=str(now),expiresAt=str(now+35),nonce=secrets.token_hex(24),keyVersion="1")
        d['macSha256']=hmac.new(key,lp(list(d.values())),hashlib.sha256).hexdigest()
        return d
    def call(fn,p,pr,check=True):
        return q("BEGIN ISOLATION LEVEL SERIALIZABLE; SELECT hft."+fn+"("+enc(p)+","+enc(pr)+"); COMMIT;",user="hf109_p3_login",check=check)
    def change(kind,op,record,version,values):
        p=dict(contractVersion="HFT-R1-P3-ITEM-DESCRIPTION-V2" if "description" in values else "HFT-R1-P3-MASTER-V1",requestId=str(uuid.uuid4()),kind=kind,operation=op,legalEntityId="FIX109",siteId="SITE1",warehouseId="WH1",recordId=record,expectedVersion=str(version),reason="Synthetic runtime qualification",values=values)
        digest=hashlib.sha256(lp(list(p.values())[:-1]+list(values.values()))).hexdigest()
        assert q("SELECT hft.p3_master_digest_v1("+enc(p)+");").stdout.strip()==digest
        if "description" in values:
            tampered={**p,"values":{**values,"description":"Tampered description"}}
            wrong=call("p3_submit_master_change_v1",tampered,proof("HFT-R1-P3-MASTER-HMAC-V1","maker109",digest,k1),check=False)
            assert wrong.returncode and "P3_INVOCATION_PROOF_INVALID" in wrong.stderr,wrong.stderr
            assert q("SELECT count(*) FROM hft.p3_master_change_request WHERE request_id="+quoted(p["requestId"])+";").stdout.strip()=="0"
        assert call("p3_submit_master_change_v1",p,proof("HFT-R1-P3-MASTER-HMAC-V1","maker109",digest,k1)).stdout.strip()==p["requestId"]
        d=dict(decisionVersion="HFT-R1-P3-EMPLOYEE-DECISION-V1" if kind=="EMPLOYEE" else "HFT-R1-P3-NONEMPLOYEE-DECISION-V1")
        if kind!="EMPLOYEE":d["kind"]=kind
        d.update(requestId=p["requestId"],requestPayloadSha256=digest,recordId=record,expectedVersion=str(version),policyRevision="1",decision="APPROVED",evidenceSha256="f"*64,reason="Independent fixture reviewer",legalEntityId="FIX109",siteId="SITE1",warehouseId="WH1")
        domain="HFT-R1-P3-EMPLOYEE-DECISION-HMAC-V1" if kind=="EMPLOYEE" else "HFT-R1-P3-NONEMPLOYEE-DECISION-HMAC-V1"
        fn="p3_decide_apply_employee_v1" if kind=="EMPLOYEE" else "p3_decide_apply_nonemployee_v1"
        codec="p3_employee_decision_digest_v1" if kind=="EMPLOYEE" else "p3_nonemployee_decision_digest_v1"
        dd=hashlib.sha256(lp(list(d.values()))).hexdigest()
        assert q("SELECT hft."+codec+"("+enc(d)+");").stdout.strip()==dd
        bad=call(fn,d,proof(domain,"maker109",dd,k2),check=False)
        assert bad.returncode and ("P3_ELIGIBLE_INDEPENDENT_PERSON_REQUIRED" if kind=="EMPLOYEE" else "P3_R77_INDEPENDENT_HUMAN_REVIEW_REQUIRED") in bad.stderr,bad.stderr
        pr=proof(domain,"reviewer109",dd,k2)
        out=json.loads(call(fn,d,pr).stdout.strip())
        assert out["state"]=="APPLIED" and out["version"]==str(version+1) and out["active"]==(op=="ACTIVATE"),out
        replay=call(fn,d,pr,check=False)
        assert replay.returncode and ("P3_DECISION_SOURCE_OR_REVISION_CONFLICT" if kind=="EMPLOYEE" else "P3_R77_SOURCE_ALREADY_DECIDED_OR_UNVERIFIED") in replay.stderr,replay.stderr
        return p
    change("SUPPLIER","CREATE","SUP109",0,{"legalName":"Synthetic supplier"})
    change("SUPPLIER","EDIT","SUP109",1,{"legalName":"Synthetic supplier revised"})
    change("SUPPLIER","ACTIVATE","SUP109",2,{})
    # Generic mixed-case fixture, not a corporate literal or record.
    item=change("ITEM","CREATE","ITEM109",0,{"uom":"mL","controlType":"NONE","description":"Synthetic part description"})
    change("ITEM","EDIT","ITEM109",1,{"uom":"mL","controlType":"NONE","description":"Synthetic revised part description"})
    # Original V1 EDIT does not erase a recorded V2 description.
    change("ITEM","EDIT","ITEM109",2,{"uom":"mL","controlType":"NONE"})
    assert q("SELECT description FROM hft.item WHERE item_code='ITEM109';").stdout.strip()=="Synthetic revised part description"
    assert q("SELECT master_values->>'description' FROM hft.p3_master_read_v1 WHERE kind='ITEM' AND record_id='ITEM109';").stdout.strip()=="Synthetic revised part description"
    assert q("SELECT count(*) FROM hft.p3_master_revision WHERE kind='ITEM' AND record_id='ITEM109' AND after_snapshot->'master_values'->>'description' IS NOT NULL;").stdout.strip()=="3"
    print("HF109_ITEM_DESCRIPTION_PG18=PASS; signed V2 create/edit, V1 preservation, actual canonical readback and three immutable revisions; tampering denied",flush=True)
    change("EMPLOYEE","CREATE","EMP109",0,{"fullName":"Synthetic employee","department":"QA","designation":"Operator","siteId":"SITE1"})
    change("EMPLOYEE","EDIT","EMP109",1,{"fullName":"Synthetic employee revised","department":"QA","designation":"Technician","siteId":"SITE1"})
    change("EMPLOYEE","ACTIVATE","EMP109",2,{})
    assert q("SELECT active::text||':'||version||':'||designation FROM hft.employee WHERE employee_id='EMP109';").stdout.strip()=="true:3:Technician"
    assert q("SELECT count(*) FROM hft.employee_revision WHERE employee_id='EMP109';").stdout.strip()=="3"
    assert q("SELECT count(*) FROM hft.p3_master_revision WHERE kind='EMPLOYEE' AND record_id='EMP109';").stdout.strip()=="3"
    assert q("SELECT count(*) FROM hft.p3_master_audit a JOIN hft.p3_master_change_request r ON r.request_id=a.request_id WHERE r.kind='EMPLOYEE' AND r.record_id='EMP109';").stdout.strip()=="9"
    assert q("SELECT uom FROM hft.item WHERE item_code='ITEM109';").stdout.strip()=="mL"
    assert q("SELECT hft.p3_master_digest_v1("+enc(item)+");").stdout.strip()!=q("SELECT hft.p3_master_digest_v1("+enc({**item,"values":{**item["values"],"uom":"ML"}})+");").stdout.strip()
    invalid=q("SELECT hft.p3_master_digest_v1("+enc({**item,"recordId":"item109"})+");",check=False)
    assert invalid.returncode and "P3_SCOPE_IDENTIFIER_INVALID" in invalid.stderr,invalid.stderr
    print("HF109_EMPLOYEE_CREATE_EDIT_ACTIVATE=PASS; independently signed actual canonical employee revisions and audit; self-approval and replay denied",flush=True)
    print("HF109_P3_LITERAL_UOM=PASS; exact persisted mixed-case UOM and case-sensitive SQL digest; unrelated identifier denied",flush=True)
    assert q("SELECT supplier_id||':'||active::text||':'||version FROM hft.supplier WHERE legal_entity_id='FIX109';").stdout.strip()=="SUP109:true:3"
    assert q("SELECT item_code||':'||active::text||':'||version FROM hft.item WHERE legal_entity_id='FIX109';").stdout.strip()=="ITEM109:false:3"
    assert q("SELECT count(*) FROM hft.p3_master_revision WHERE legal_entity_id='FIX109';").stdout.strip()=="9"
    assert q("SELECT count(*) FROM hft.stock_entry;").stdout.strip()=="0"
    assert q("SELECT count(*) FROM hft.stock_command;").stdout.strip()=="0"
    denied=q("SELECT * FROM hft.supplier;",user="hf109_p3_login",check=False)
    assert denied.returncode and "permission denied" in denied.stderr,denied.stderr
    assert q("SELECT legal_name FROM hft.supplier WHERE supplier_id='SUP109';").stdout.strip()=="Synthetic supplier revised"
    print("HF109_P3_GOVERNED_SUPPLIER_AND_ITEM_CREATE=PASS; supplier created edited and activated revision 3; item inactive revision 3; maker self-approval and replay denied; zero stock entries",flush=True)
    # Existing lock grants are confined to exact columns, with actual denied
    # UPDATE attempts. No runtime/PUBLIC privilege or trigger EXECUTE added.
    locks=[["hft_secret.p0_stores_proof_key","key_version",["hft_r1_posting_owner"]],["hft.posting_session","session_id",["hft_r1_posting_owner","hft_r1_p3_master_owner"]],["hft.item","item_code",["hft_r1_posting_owner"]],["hft.actor_warehouse_grant","actor_subject",["hft_r1_posting_owner"]],["hft.p3_master_change_request","request_id",["hft_r1_p3_master_owner"]],["hft.p3_master_action_policy","policy_revision",["hft_r1_p3_master_owner"]],["hft.warehouse","warehouse_id",["hft_r1_p3_master_owner"]],["hft.site","id",["hft_r1_p3_master_owner"]],["hft.legal_entity","id",["hft_r1_p3_master_owner"]],["hft_secret.p3_master_decision_key","key_version",["hft_r1_p3_master_owner"]]]
    for table,column,owners in locks:
        for owner_role in owners:
            assert q("SELECT has_column_privilege("+quoted(owner_role)+","+quoted(table)+","+quoted(column)+",'UPDATE');").stdout.strip()=="t"
            denied=q("BEGIN; SET LOCAL ROLE "+owner_role+"; UPDATE "+table+" SET "+column+"="+column+"; ROLLBACK;",check=False)
            assert denied.returncode and "HF109_LOCK_COLUMN_MUTATION_DENIED" in denied.stderr,denied.stderr
        for runtime in ("hf109_stock_login","hf109_p3_login"):
            assert q("SELECT has_column_privilege("+quoted(runtime)+","+quoted(table)+","+quoted(column)+",'UPDATE');").stdout.strip()=="f"
        assert q("SELECT count(*) FROM pg_trigger t JOIN pg_proc p ON p.oid=t.tgfoid WHERE t.tgrelid="+quoted(table)+"::regclass AND t.tgname='hf109_lock_column_guard' AND t.tgenabled='A' AND t.tgtype=18 AND p.oid='hft.hf109_lock_column_guard_v1()'::regprocedure AND NOT p.prosecdef AND pg_get_userbyid(p.proowner)='hft_engineering';").stdout.strip()=="1"
    assert q("SELECT count(*) FROM pg_proc p WHERE p.oid='hft.hf109_lock_column_guard_v1()'::regprocedure AND EXISTS(SELECT 1 FROM aclexplode(COALESCE(p.proacl,acldefault('f',p.proowner))) a WHERE a.grantee=0 AND a.privilege_type='EXECUTE');").stdout.strip()=="0"
    print("HF109_LOCK_COLUMN_MUTATION_DENIAL=PASS; exact guarded lock columns, owner mutation denied, runtime UPDATE denied, no PUBLIC execute",flush=True)
    # Execute actual installed original-P0 and RETURN proof verifiers as
    # their existing NOLOGIN owner, never grant helpers to the runtime.
    k0=secrets.token_bytes(32)
    q("INSERT INTO hft_secret.p0_stores_proof_key VALUES(1,decode("+quoted(k0.hex())+",'hex'),now()-interval '1 day',now()+interval '1 day',NULL);")
    q("INSERT INTO hft.actor_warehouse_grant(legal_entity_id,site_id,warehouse_id,actor_subject,active,may_post) VALUES('FIX109','SITE1','WH1','maker109',true,true);")
    common=dict(requestId=str(uuid.uuid4()),legalEntityId="FIX109",siteId="SITE1",warehouseId="WH1",itemCode="ITEM109",productVersion="V1",controlType="NONE",quantity="1",uom="mL",serialNo="",batchNo="")
    cases=[
      (dict(contractVersion="HFT-R1-STORES-P0-PREPARE-V1",requestId=common["requestId"],kind="IN",**{k:v for k,v in common.items() if k!="requestId"},leafLocationId="BIN1",grnId="GRN1",receiptKey="REC1",supplierId="SUP109",invoiceNumber="INV1",qcState="ACCEPTED",qcEvidenceId="EVID1"),"p0_stores_payload_sha256_v1","p0_verify_stores_proof_v1","HFT-R1-P0-STORES-HMAC-V1"),
      (dict(contractVersion="HFT-R1-OPS-A2-RETURN-PREPARE-V1",kind="RETURN",**common,leafLocationId="BIN1",employeeId="EMP109",returnDocumentId="AAAAAAAA-AAAA-4AAA-8AAA-AAAAAAAAAAAA",returnLineKey="LINE1",originalIssueId="bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb",inspectionEvidenceId="EVID1",inspectedCondition="GOOD"),"ops_a2_return_payload_sha256_v1","ops_a2_verify_return_proof_v1","HFT-R1-OPS-A2-RETURN-HMAC-V1")
    ]
    def owner_call(sql,check=True):
        return q("BEGIN ISOLATION LEVEL SERIALIZABLE; SET LOCAL ROLE hft_r1_posting_owner; "+sql+"; COMMIT;",check=check)
    for payload,codec,verifier,domain in cases:
        for literal,ok in [("mL",True),("ML",False)]:
            raw={**payload,"uom":literal}
            digest=hashlib.sha256(lp(list(raw.values()))).hexdigest()
            assert owner_call("SELECT hft."+codec+"("+enc(raw)+")").stdout.strip()==digest
            pr=proof(domain,"maker109",digest,k0)
            sql="SELECT hft."+verifier+"("+enc(raw)+","+enc(pr)+")"
            observed=owner_call(sql,check=False)
            if ok:assert observed.returncode==0 and observed.stdout.strip()=="maker109",observed.stderr
            else:assert observed.returncode and "HF109_CANONICAL_UOM_MISMATCH" in observed.stderr,observed.stderr
            direct=q("BEGIN ISOLATION LEVEL SERIALIZABLE; "+sql+"; COMMIT;",user="hf109_stock_login",check=False)
            assert direct.returncode and "permission denied" in direct.stderr,direct.stderr
    print("HF109_SIGNED_UOM_PROOF=PASS; real P0 and RETURN proof verifier exact canonical literal, valid wrong-case MAC denied, runtime helper EXECUTE denied; no stock post",flush=True)

def main(bridge=False,receive=False,receive_continuation=None):
    bootstrap=None
    try:
        run("run","-d","--rm","--network","none","--name",C,"-e","POSTGRES_HOST_AUTH_METHOD=trust","postgres:18.7")
        for _ in range(60):
            if run("exec",C,"pg_isready","-U","postgres",check=False).returncode==0:break
            time.sleep(1)
        else:raise RuntimeError("fixture startup")
        meta=json.loads(run("inspect",C).stdout)[0]
        assert meta["HostConfig"]["NetworkMode"]=="none" and not meta["HostConfig"]["PortBindings"]
        q("""CREATE ROLE hft_engineering LOGIN INHERIT;
CREATE ROLE hft_r1_posting_owner NOLOGIN NOINHERIT;
CREATE ROLE hft_r1_app_runtime NOLOGIN NOINHERIT;
CREATE ROLE hft_r1_audit_verify NOLOGIN NOINHERIT;
CREATE ROLE hft_r1_governance_issuer NOLOGIN NOINHERIT;
CREATE ROLE hft_r1_p3_master_owner NOLOGIN NOINHERIT;
CREATE ROLE hft_r1_p3_master_runtime NOLOGIN NOINHERIT;
CREATE ROLE hf109_stock_login LOGIN INHERIT;
CREATE ROLE hf109_p3_login LOGIN INHERIT;
GRANT hft_r1_posting_owner,hft_r1_p3_master_owner TO hft_engineering;
GRANT hft_r1_app_runtime TO hf109_stock_login;
GRANT hft_r1_p3_master_runtime TO hf109_p3_login;
""",user="postgres",db="postgres")
        if bridge or receive:
            q("""CREATE ROLE hft_r1_employee_login_owner NOLOGIN NOINHERIT;
CREATE ROLE hft_r1_employee_login_np_login LOGIN NOINHERIT;
CREATE ROLE hft_r1_p3_employee_bridge_owner NOLOGIN NOINHERIT;
CREATE ROLE hft_r1_p3_employee_np_login LOGIN NOINHERIT;
GRANT hft_r1_employee_login_owner,hft_r1_p3_employee_bridge_owner TO hft_engineering;
GRANT hft_r1_p3_master_runtime TO hft_r1_p3_employee_np_login WITH ADMIN FALSE, INHERIT FALSE, SET FALSE;""",user="postgres",db="postgres")
        if receive:
            q("""CREATE ROLE hft_r1_grn_workflow_owner NOLOGIN NOINHERIT;
CREATE ROLE hft_r1_grn_workflow_np_login LOGIN NOINHERIT;
CREATE ROLE hft_r77_gateway_owner NOLOGIN NOINHERIT;
CREATE ROLE hf115_issuer LOGIN NOINHERIT;
GRANT hft_r1_grn_workflow_owner,hft_r77_gateway_owner TO hft_engineering;
GRANT hft_r1_governance_issuer TO hf115_issuer WITH INHERIT FALSE, SET FALSE;""",user="postgres",db="postgres")
        q("CREATE DATABASE "+DB+" OWNER hft_engineering;",user="postgres",db="postgres")
        # The bootstrap superuser is not an application runtime login. On this
        # throwaway cluster only, disable its login before the original ACL
        # census (superusers are effectively members of every role). Do not
        # exempt any role from the original census or modify the accepted SQL.
        # Keep a single, isolated bootstrap session for the transactional
        # end of temporary installation membership. Future superuser logins
        # are denied throughout all application-role qualification.
        bootstrap=subprocess.Popen(["docker","exec","-i",C,"psql","-X","-Atq",
            "-v","ON_ERROR_STOP=1","-U","postgres","-d",DB],
            stdin=subprocess.PIPE,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,text=True)
        bootstrap.stdin.write("ALTER ROLE postgres NOLOGIN;\n\\echo HF109_BOOTSTRAP_READY\n")
        bootstrap.stdin.flush()
        assert bootstrap.stdout.readline().strip()=="HF109_BOOTSTRAP_READY"
        assert q("SELECT rolcanlogin FROM pg_roles WHERE rolname='postgres';").stdout.strip()=="f"
        assert q("SHOW server_version_num;").stdout.strip()=="180007"
        q("CREATE SCHEMA hft_crypto; CREATE EXTENSION pgcrypto WITH SCHEMA hft_crypto; REVOKE ALL ON SCHEMA hft_crypto FROM PUBLIC;")
        manifest=json.loads((ROOT/"db/migrations/manifest.v1.json").read_text())
        for m in manifest["migrations"]:
            raw=(ROOT/"db/migrations"/m["file"]).read_bytes();assert hashlib.sha256(raw).hexdigest()==m["sha256"]
            q(raw.decode())
            q("INSERT INTO hft.schema_revision(version,sha256,applied_by) VALUES("+str(m["version"])+","+quoted(m["sha256"])+",'HF109-FIXTURE');")
        p2=source("HFT-R1-P2-ONE-WRITER-REVIEW.sql")
        failure=q(p2,check=False);assert failure.returncode and 'relation "hft.parent_hold_clearance_policy" does not exist' in failure.stderr,failure.stderr
        assert q("SELECT to_regclass('hft.posting_session') IS NULL;").stdout.strip()=="t"
        intermediate=q(corrected_p2_source(p2.encode()),check=False)
        assert intermediate.returncode and 'syntax error at or near "FROM"' in intermediate.stderr,intermediate.stderr
        q(corrected("HFT-R1-P2-ONE-WRITER-REVIEW.sql"))
        assert q("SELECT count(*) FROM pg_trigger WHERE tgrelid='hft.parent_hold_clearance_policy'::regclass AND tgname='immutable_parent_hold_clearance_policy_v1';").stdout.strip()=="1"
        print("HF109_P2_ORDER_CORRECTION=PASS",flush=True)
        print("HF109_FULL_P2_INSTALL=PASS",flush=True)
        description=(ROOT/"review-candidates/hf109-item-description/10-item-description.NONEXECUTABLE.sql").read_text()
        stop="DO $STOP_HF109_ITEM_DESCRIPTION$ BEGIN\n RAISE EXCEPTION 'HF109_ITEM_DESCRIPTION_INSTALLATION_NOT_ADMITTED';\nEND $STOP_HF109_ITEM_DESCRIPTION$;"
        assert description.count(stop)==1
        refused=q(description,check=False)
        assert refused.returncode and "HF109_ITEM_DESCRIPTION_INSTALLATION_NOT_ADMITTED" in refused.stderr
        assert q("SELECT count(*) FROM information_schema.columns WHERE table_schema='hft' AND table_name='item' AND column_name='description';").stdout.strip()=="0"
        # Same private cluster/DB as the inherited qualification, no retained path.
        oid=q("SELECT oid::text FROM pg_database WHERE datname=current_database();").stdout.strip()
        guard="DO $hf109_item_fixture$ BEGIN IF current_database()<>"+quoted(DB)+" OR session_user<>'hft_engineering' OR inet_server_addr() IS NOT NULL OR (SELECT oid::text FROM pg_database WHERE datname=current_database())<>"+quoted(oid)+" THEN RAISE EXCEPTION 'HF109_ISOLATED_FIXTURE_REQUIRED'; END IF; END $hf109_item_fixture$;"
        q(description.replace(stop,guard,1))
        q(corrected("HFT-R1-P3-MASTERS-REVIEW.sql"))
        print("HF109_FULL_P3_INSTALL=PASS",flush=True)
        q(fixture_guarded("HFT-R1-P3-NONEMPLOYEE-APPLY-NONEXECUTABLE.sql","P3_R77_NONEMPLOYEE_STOP","P3_R77_NONEMPLOYEE_APPLY_INSTALLATION_NOT_AUTHORIZED"))
        q(source("HFT-R1-ITEM-VERSION-PHOTOS-REVIEW.sql"))
        q(fixture_guarded("HFT-R1-OPS-A-VERSIONED-FORWARD-NONEXECUTABLE-CANDIDATE.sql","ops_a_unapproved","OPS_A_PROTECTED_MIGRATION_NOT_AUTHORIZED"))
        print("HF109_FULL_VERSIONED_INSTALL=PASS",flush=True)
        q("GRANT CREATE ON SCHEMA hft_secret TO hft_engineering;")
        q(corrected("HFT-R1-P0-STORES-PERSISTENCE-REVIEW.sql"))
        ops=fixture_guarded("HFT-R1-OPS-A2-PG18-CONSOLIDATED-FORWARD-NONEXECUTABLE.sql","OPS_A2_CONSOLIDATED_STOP","OPS_A2_PROTECTED_SQL_EXECUTION_NOT_AUTHORIZED")
        # PostgreSQL role inheritance makes CREATE effective even after the
        # direct grant is revoked. End the temporary inherited installation
        # membership before the ORIGINAL unchanged final ACL postflight.
        # Only the disposable bootstrap session may change that membership;
        # no application login, owner or engineering login is made superuser.
        anchor="DO $ops_a2_check_final_acl$"
        assert ops.count(anchor)==1
        ops=ops.replace(anchor,
          "RESET SESSION AUTHORIZATION;\n"
          "GRANT hft_r1_posting_owner TO hft_engineering WITH INHERIT FALSE;\n"
          "SET SESSION AUTHORIZATION hft_engineering;\n"+anchor,1)
        bootstrap.stdin.write("SET SESSION AUTHORIZATION hft_engineering;\n"+ops+"\n")
        bootstrap.stdin.flush()
        output,_=bootstrap.communicate(timeout=180)
        assert bootstrap.returncode==0,output[-8000:]
        assert q("SELECT has_schema_privilege('hft_engineering','hft_secret','CREATE');").stdout.strip()=="f"
        assert q("SELECT rolcanlogin FROM pg_roles WHERE rolname='postgres';").stdout.strip()=="f"
        print("HF109_TEMPORARY_OWNER_INHERITANCE_REVOKED=PASS",flush=True)
        # Final original source explicitly leaves writer helper EXECUTE denied.
        assert q("SELECT has_function_privilege('hf109_stock_login','hft.ops_a2_post_stock_command_v2(jsonb,jsonb)','EXECUTE');").stdout.strip()=="f"
        assert q("SELECT pg_get_userbyid(proowner)||':'||prosecdef::text FROM pg_proc WHERE oid='hft.ops_a2_post_stock_command_v2(jsonb,jsonb)'::regprocedure;").stdout.strip()=="hft_r1_posting_owner:true"
        assert q("SELECT count(*) FROM hft.stock_entry;").stdout.strip()=="0"
        print("HF109_FULL_OPS_A2_INSTALL=PASS; exact inherited full source preflight and ACL closure; stock writer still denied",flush=True)
        lock_source=(ROOT/"review-candidates/hf109-lock-capability/10-lock-capability.NONEXECUTABLE.sql").read_text()
        stop="DO $STOP_HF109_LOCKS$ BEGIN\n RAISE EXCEPTION 'HF109_LOCK_CAPABILITY_INSTALLATION_NOT_ADMITTED';\nEND $STOP_HF109_LOCKS$;"
        assert lock_source.count(stop)==1
        refused=q(lock_source,check=False)
        assert refused.returncode and "HF109_LOCK_CAPABILITY_INSTALLATION_NOT_ADMITTED" in refused.stderr
        assert q("SELECT to_regprocedure('hft.hf109_lock_column_guard_v1()') IS NULL;").stdout.strip()=="t"
        oid=q("SELECT oid::text FROM pg_database WHERE datname=current_database();").stdout.strip()
        guard="DO $hf109_lock_fixture$ BEGIN IF current_database()<>"+quoted(DB)+" OR session_user<>'hft_engineering' OR inet_server_addr() IS NOT NULL OR (SELECT oid::text FROM pg_database WHERE datname=current_database())<>"+quoted(oid)+" THEN RAISE EXCEPTION 'HF109_ISOLATED_FIXTURE_REQUIRED'; END IF; END $hf109_lock_fixture$;"
        q(lock_source.replace(stop,guard,1))
        if receive:
            from hf115_receive_fixture import exercise
            exercise(q,DB,C,ROOT,quoted,continuation=receive_continuation)
        elif bridge:
            from hf111_employee_bridge_fixture import exercise
            exercise(q,DB,C,ROOT,quoted)
        else:
            exercise_p3()
    finally:
        if bootstrap is not None and bootstrap.poll() is None:
            bootstrap.terminate()
            bootstrap.wait(timeout=10)
        run("rm","-f",C,check=False)
if __name__=="__main__":main()
