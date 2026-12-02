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
    return corrected_grammar_source(name,source(name).encode())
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
def main():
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
    finally:
        if bootstrap is not None and bootstrap.poll() is None:
            bootstrap.terminate()
            bootstrap.wait(timeout=10)
        run("rm","-f",C,check=False)
if __name__=="__main__":main()
