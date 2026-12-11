"""Run only changed application transport against exact accepted HF111 source.
The caller checks out the fixed predecessor in a separate disposable directory.
No hosted profile, connection, retained database or secrets are used."""
from pathlib import Path
import os,sys,tempfile,subprocess,shutil
ROOT=Path(__file__).resolve().parents[2]
accepted=Path(sys.argv[1]).resolve()
assert subprocess.check_output(["git","rev-parse","HEAD"],cwd=accepted,text=True).strip()=="8b3ac80b7bcbbe03645c13988aec4bbd84cca4b9"
for name in ("employee-p3-admission.ts","employee-p3-backend.ts","provider-crypto-admission.ts"):
    shutil.copyfile(ROOT/"lib/hft/live"/name,accepted/"lib/hft/live"/name)
shutil.copyfile(ROOT/"tests/postgres/hf111_application_transport_worker.mjs",accepted/"tests/postgres/hf111_application_transport_worker.mjs")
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
    extra='    worker=subprocess.run(["node","--experimental-strip-types",str(root/"tests/postgres/hf111_application_transport_worker.mjs")],input=json.dumps(dict(actors=actors,key=k1.hex(),decisionKey=k2.hex(),db=db,oid=oid,socket='+repr(str(sock))+')),text=True,capture_output=True,timeout=90)\n    if worker.returncode:raise RuntimeError(worker.stdout[-1000:]+"\\n"+worker.stderr[-5000:])\n    assert "HF111_APPLICATION_TRANSPORT_PG18=PASS" in worker.stdout\n    print(worker.stdout.strip(),flush=True)\n'
    b.write_text(once(s,at,extra+at))
    subprocess.run([sys.executable,"tests/postgres/hf111_employee_bridge_fixture.py"],cwd=accepted,check=True,timeout=420)
