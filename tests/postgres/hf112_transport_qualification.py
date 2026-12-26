"""Run only changed application transport against exact accepted HF111 source.
The caller checks out the fixed predecessor in a separate disposable directory.
No hosted profile, connection, retained database or secrets are used."""
from pathlib import Path
import os,sys,tempfile,subprocess,shutil
ROOT=Path(__file__).resolve().parents[2]
accepted=Path(sys.argv[1]).resolve()
assert subprocess.check_output(["git","rev-parse","HEAD"],cwd=accepted,text=True).strip()=="8b3ac80b7bcbbe03645c13988aec4bbd84cca4b9"
for name in ("employee-p3-admission.ts","employee-p3-backend.ts","employee-p3-proof.ts","employee-login-profile.ts","governed-masters-pin.ts","provider-crypto-admission.ts"):
    shutil.copyfile(ROOT/"lib/hft/live"/name,accepted/"lib/hft/live"/name)
shutil.copyfile(ROOT/"tests/postgres/hf112_governed_masters_worker.mjs",accepted/"tests/postgres/hf112_governed_masters_worker.mjs")
candidate="review-candidates/hf112-governed-masters/10-governed-masters.NONEXECUTABLE.sql"
(accepted/candidate).parent.mkdir(parents=True,exist_ok=True)
shutil.copyfile(ROOT/candidate,accepted/candidate)
crypto_path="review-candidates/hf111-app-admission/10-crypto-public-acl.NONEXECUTABLE.sql"
(accepted/crypto_path).parent.mkdir(parents=True,exist_ok=True)
shutil.copyfile(ROOT/crypto_path,accepted/crypto_path)
p=accepted/"tests/postgres/hf109_protected_integration_fixture.py"
b=accepted/"tests/postgres/hf111_employee_bridge_fixture.py"
def once(s,a,b):
    assert s.count(a)==1,a
    return s.replace(a,b,1)
with tempfile.TemporaryDirectory(prefix="hf111-app-private-") as parent:
    sock=Path(parent)/"hf111-app-socket-pg"
    sock.mkdir(mode=0o777);sock.chmod(0o777)
    s=p.read_text()
    s=once(s,'"--network","none","--name",C,"-e"', '"--network","none","--name",C,"-v",'+repr(str(sock)+":/var/run/postgresql")+'," -e"'.replace('" -e"','"-e"'))
    s=once(s,'        run("rm","-f",C,check=False)','        run("exec","--user","0",C,"chmod","0777","/var/run/postgresql",check=False)\n        run("rm","-f",C,check=False)')
    anchor='        manifest=json.loads((ROOT/"db/migrations/manifest.v1.json").read_text())'
    extra=r'''        crypto=(ROOT/"review-candidates/hf111-app-admission/10-crypto-public-acl.NONEXECUTABLE.sql").read_text()
        stop="DO $STOP_HF111_CRYPTO$ BEGIN RAISE EXCEPTION 'HF111_CRYPTO_ACL_INSTALLATION_NOT_ADMITTED'; END $STOP_HF111_CRYPTO$;"
        refused=q(crypto,check=False)
        assert refused.returncode and "HF111_CRYPTO_ACL_INSTALLATION_NOT_ADMITTED" in refused.stderr
        assert crypto.count(stop)==1 and q("SELECT inet_server_addr() IS NULL;").stdout.strip()=="t"
        oid=q("SELECT oid::text FROM pg_database WHERE datname=current_database();").stdout.strip()
        guard="DO $hf111_crypto_fixture$ BEGIN IF current_database()<>"+quoted(DB)+" OR inet_server_addr() IS NOT NULL OR (SELECT oid::text FROM pg_database WHERE datname=current_database())<>"+quoted(oid)+" OR current_user<>'postgres' THEN RAISE EXCEPTION 'HF111_CRYPTO_FIXTURE_DENIED'; END IF; END $hf111_crypto_fixture$;"
        bootstrap.stdin.write(crypto.replace(stop,guard)+"\n\\echo HF111_CRYPTO_ACL_READY\n");bootstrap.stdin.flush()
        ready=bootstrap.stdout.readline().strip()
        assert ready=="HF111_CRYPTO_ACL_READY",ready
        print("HF111_CRYPTO_ACL=PASS; actual function owner revoked PUBLIC and granted only two exact crypto helpers to protected owners",flush=True)
'''
    s=once(s,anchor,extra+anchor)
    p.write_text(s)
    s=b.read_text()
    at='    stale=sign("READ",dict(intent="LIST",kind="EMPLOYEE",**scope,search=""))'
    extra=r'''    # Reuse the exact accepted bridge setup; then apply only the changed native
    # successor in this networkless synthetic database.
    candidate=(root/"review-candidates/hf112-governed-masters/10-governed-masters.NONEXECUTABLE.sql").read_text()
    stop="DO $STOP_HF112$ BEGIN RAISE EXCEPTION 'HF112_INSTALLATION_NOT_ADMITTED'; END $STOP_HF112$;"
    refused=q(candidate,check=False)
    assert refused.returncode and "HF112_INSTALLATION_NOT_ADMITTED" in refused.stderr,refused.stderr
    assert candidate.count(stop)==1 and q("SELECT inet_server_addr() IS NULL;").stdout.strip()=="t"
    guard="DO $hf112_fixture$ BEGIN IF current_database()<>"+quote(db)+" OR session_user<>'hft_engineering' OR inet_server_addr() IS NOT NULL OR (SELECT oid::text FROM pg_database WHERE datname=current_database())<>"+quote(oid)+" THEN RAISE EXCEPTION 'HF112_FIXTURE_DENIED'; END IF; END $hf112_fixture$;"
    q(candidate.replace(stop,guard,1))
    q("""INSERT INTO hft.p3_master_action_policy SELECT 'FIX111','SITE1','WH1',k,o,1,true,true,false,repeat('d',64),now()-interval '1 day',now()+interval '1 day' FROM unnest(ARRAY['SUPPLIER','ITEM']) k CROSS JOIN unnest(ARRAY['CREATE','EDIT','ACTIVATE']) o;
INSERT INTO hft.p3_master_approver_qualification SELECT 'FIX111','SITE1','WH1','PERSON2',k,o,now()-interval '1 day',now()+interval '1 day',repeat('e',64) FROM unnest(ARRAY['SUPPLIER','ITEM']) k CROSS JOIN unnest(ARRAY['CREATE','EDIT','ACTIVATE']) o;""")
    worker=subprocess.run(["node","--experimental-strip-types",str(root/"tests/postgres/hf112_governed_masters_worker.mjs")],input=json.dumps(dict(actors=actors,key=k1.hex(),decisionKey=k2.hex(),db=db,oid=oid,socket=SOCKET_PATH)),text=True,capture_output=True,timeout=150)
    if worker.returncode:raise RuntimeError(worker.stdout[-1500:]+"\n"+worker.stderr[-6500:])
    assert "HF112_AUTHENTICATED_GOVERNED_MASTERS_PG18=PASS" in worker.stdout
    print(worker.stdout.strip(),flush=True)
    assert q("SELECT count(*) FROM hft.p3_master_revision WHERE legal_entity_id='FIX111' AND kind IN('ITEM','SUPPLIER');").stdout.strip()=="5"
    assert q("SELECT count(*) FROM hft.p3_master_audit a JOIN hft.p3_master_change_request r ON r.request_id=a.request_id WHERE r.legal_entity_id='FIX111' AND r.kind IN('ITEM','SUPPLIER');").stdout.strip()=="15"
    assert q("SELECT count(*) FROM hft.stock_entry;").stdout.strip()=="0"
    assert q("SELECT count(*) FROM hft.stock_command;").stdout.strip()=="0"
    print("HF112_COMMITTED_MASTER_AUDIT=PASS; five revisions, fifteen audit events, zero stock",flush=True)
'''.replace("SOCKET_PATH",repr(str(sock)))
    b.write_text(once(s,at,extra+at))
    subprocess.run([sys.executable,"tests/postgres/hf111_employee_bridge_fixture.py"],cwd=accepted,check=True,timeout=420)
