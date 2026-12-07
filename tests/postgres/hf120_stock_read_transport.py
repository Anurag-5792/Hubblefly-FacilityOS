#!/usr/bin/env python3
"""HF120 changed application transport: accepted native fixture is data setup only.
No retained database or real identity/credential is accessed."""
import os,sys,tempfile,shutil,subprocess
from pathlib import Path
ROOT=Path(__file__).resolve().parents[2]
native=Path(sys.argv[1]).resolve()
assert subprocess.check_output(["git","-C",str(native),"rev-parse","HEAD"],text=True).strip()=="d8710d83477ee2e5a4cf18c6d3c0a1ef0bdb93b0"
tmp=tempfile.mkdtemp(prefix="hf120-inventory-")
try:
    sock=Path(tmp)/"socket"
    sock.mkdir(mode=0o777);sock.chmod(0o777);Path(tmp).chmod(0o755)
    p=native/"tests/postgres/hf109_protected_integration_fixture.py"
    src=p.read_text()
    anchor='"--network","none","--name",C,"-e"'
    assert src.count(anchor)==1
    src=src.replace(anchor,'"--network","none","--name",C,"-v",'+repr(str(sock)+":/var/run/postgresql")+',"-e"')
    anchor="CREATE ROLE hf115_issuer LOGIN NOINHERIT;"
    assert src.count(anchor)==1
    src=src.replace(anchor,anchor+"\\nCREATE ROLE hft_r1_stores_read_np_login LOGIN NOINHERIT;")
    # Retain the existing network-isolated bootstrap session exactly as HF118.
    # The trusted extension's functions belong to the bootstrap owner, not
    # the ordinary engineering session; REVOKE by the latter was ineffective.
    old="        output,_=bootstrap.communicate(timeout=180)\n        assert bootstrap.returncode==0,output[-8000:]"
    new="""        bootstrap.stdin.write("\\\\echo HF120_BASE_INSTALLED\\n");bootstrap.stdin.flush()
        output=[]
        while True:
            line=bootstrap.stdout.readline()
            assert line,"".join(output)[-8000:]
            if line.strip()=="HF120_BASE_INSTALLED":break
            output.append(line)
        assert bootstrap.poll() is None,"".join(output)[-8000:]
        globals()["hf120_bootstrap"]=bootstrap"""
    assert src.count(old)==1
    src=src.replace(old,new)
    p.write_text(src)
    candidate="review-candidates/hf120-employee-stock-read/10-employee-stock-read.NONEXECUTABLE.sql"
    (native/candidate).parent.mkdir(parents=True,exist_ok=True)
    shutil.copyfile(ROOT/candidate,native/candidate)
    sys.path.insert(0,str(native/"tests/postgres"))
    import hf109_protected_integration_fixture as base
    f=native/"tests/postgres/hf116_cycle_fixture.py"
    src=f.read_text()
    anchor='    print("HF116_CANONICAL_CYCLE=PASS",flush=True)'
    assert src.count(anchor)==1
    f.write_text(src.replace(anchor,anchor+'''
    import os,subprocess
    q("INSERT INTO hft_employee_login.employee_login_registration(legal_entity_id,employee_id,subject,person_id,email,google_subject) VALUES('HF102-HFT','HF102-POSTER','HF102-POSTER-SUB','HF102-POSTER-PERSON','poster@example.invalid','31009');")
    q("INSERT INTO hft.employee_person_link(legal_entity_id,employee_id,person_id,identity_evidence_sha256,verified_by_subject,valid_from,valid_until) VALUES('HF102-HFT','HF102-POSTER','HF102-POSTER-PERSON',repeat('b',64),'fixture-only',now()-interval '1 day',now()+interval '1 day');")
    assignment=dict(employeeId="HF102-POSTER",scope=dict(legalEntityId=e,siteId=s,warehouseId=w),revision=1,revokedFrom=None,periods=[{"from":"2020-01-01T00:00:00.000Z","to":None,"roles":["STORES_IN_CHARGE"]}])
    req=rid()
    event=dict(requestId=req,after=assignment,actorSubject="FIXTURE",actorSessionId="FIXTURE",reason="Synthetic inventory reader qualification")
    q("BEGIN; INSERT INTO hft_app_roles.assignment VALUES("+",".join(val(x) for x in (e,s,w,"HF102-POSTER"))+",1,"+enc(assignment)+"); INSERT INTO hft_app_roles.assignment_event(request_id,legal_entity_id,site_id,warehouse_id,employee_id,revision,event,event_sha256) VALUES("+",".join(val(x) for x in (req,e,s,w,"HF102-POSTER"))+",1,"+enc(event)+",repeat('a',64)); COMMIT;")
    q(guarded("review-candidates/hf120-employee-stock-read/10-employee-stock-read.NONEXECUTABLE.sql","DO $STOP_HF120$ BEGIN RAISE EXCEPTION 'HF120_READ_INSTALLATION_NOT_ADMITTED'; END $STOP_HF120$;","HF120_READ_INSTALLATION_NOT_ADMITTED"))
    # The original network-none bootstrap owns the trusted extension.
    # Do not exempt raw function ACLs in the real application predicate.
    b=base.hf120_bootstrap
    b.stdin.write("""RESET SESSION AUTHORIZATION;
DO $hf120_fixture_crypto$ DECLARE x record; BEGIN
    IF (SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='hft_crypto')<>37
    OR (SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace JOIN pg_depend d ON d.classid='pg_proc'::regclass AND d.objid=p.oid AND d.deptype='e' JOIN pg_extension e ON e.oid=d.refobjid WHERE n.nspname='hft_crypto' AND e.extname='pgcrypto' AND e.extnamespace=n.oid AND e.extversion='1.4' AND p.proowner=(SELECT oid FROM pg_roles WHERE rolname=current_user))<>37 THEN RAISE EXCEPTION 'HF120_UNEXPECTED_FIXTURE_CRYPTO'; END IF;
    FOR x IN SELECT p.oid::regprocedure AS signature FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='hft_crypto' LOOP EXECUTE format('REVOKE EXECUTE ON FUNCTION %s FROM PUBLIC',x.signature); END LOOP;
END $hf120_fixture_crypto$;
GRANT EXECUTE ON FUNCTION hft_crypto.digest(bytea,text),hft_crypto.hmac(bytea,bytea,text) TO hft_r1_posting_owner;
DO $post$ BEGIN
 IF EXISTS(SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='hft_crypto' AND (has_function_privilege('hft_r1_stores_read_np_login',p.oid,'EXECUTE') OR EXISTS(SELECT 1 FROM aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) a WHERE a.grantee=0 AND a.privilege_type='EXECUTE'))) THEN RAISE EXCEPTION 'HF120_FIXTURE_RAW_EXECUTE_REMAINS'; END IF;
END $post$;
\\\\echo HF120_FIXTURE_CRYPTO_CLOSED
""")
    b.stdin.flush()
    observed=[]
    while True:
        row=b.stdout.readline()
        assert row,"".join(observed)[-8000:]
        if row.strip()=="HF120_FIXTURE_CRYPTO_CLOSED":break
        observed.append(row)
    print("HF120_FIXTURE_CRYPTO_CLOSED=PASS; original bootstrap owner, exact extension functions, no raw gateway execute",flush=True)
    before=snapshot()
    worker=subprocess.run(["node","--experimental-strip-types",os.environ["HF120_WORKER"]],input=json.dumps(dict(db=db,oid=oid,socket=os.environ["HF120_SOCKET"],key=keys[0].hex(),employee=emp,issue=fresh["commandId"])),text=True,capture_output=True,timeout=120)
    if worker.returncode:raise RuntimeError(worker.stdout[-4000:]+"\\\\n"+worker.stderr[-12000:])
    assert "HF120_AUTHENTICATED_INVENTORY_TRANSPORT=PASS" in worker.stdout
    print(worker.stdout.strip(),flush=True)
    assert snapshot()==before,"inventory read changed canonical stock/evidence"
    print("HF120_LEDGER_DIGEST_UNCHANGED=PASS",flush=True)
'''))
    os.environ["HF120_WORKER"]=str(ROOT/"tests/postgres/hf120_stock_read_worker.mjs")
    os.environ["HF120_SOCKET"]=str(sock)
    import hf116_cycle_fixture as cycle
    base.main(receive=True,receive_continuation=cycle.cycle)
finally:shutil.rmtree(tmp,ignore_errors=True)
