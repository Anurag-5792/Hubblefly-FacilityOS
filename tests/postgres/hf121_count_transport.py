#!/usr/bin/env python3
"""HF121 changed application transport: accepted native fixture is data setup only.
No retained database or real identity/credential is accessed."""
import os,sys,tempfile,shutil,subprocess
from pathlib import Path
ROOT=Path(__file__).resolve().parents[2]
native=Path(sys.argv[1]).resolve()
assert subprocess.check_output(["git","-C",str(native),"rev-parse","HEAD"],text=True).strip()=="d8710d83477ee2e5a4cf18c6d3c0a1ef0bdb93b0"
tmp=tempfile.mkdtemp(prefix="hf121-inventory-")
try:
    sock=Path(tmp)/"socket"
    sock.mkdir(mode=0o777);sock.chmod(0o777);Path(tmp).chmod(0o755)
    p=native/"tests/postgres/hf109_protected_integration_fixture.py"
    src=p.read_text()
    anchor='"--network","none","--name",C,"-e"'
    assert src.count(anchor)==1
    src=src.replace(anchor,'"--network","none","--name",C,"-v",'+repr(str(sock)+":/var/run/postgresql")+',"-e"')
    # Retain the existing network-isolated bootstrap session exactly as HF118.
    # The trusted extension's functions belong to the bootstrap owner, not
    # the ordinary engineering session; REVOKE by the latter was ineffective.
    old="        output,_=bootstrap.communicate(timeout=180)\n        assert bootstrap.returncode==0,output[-8000:]"
    new="""        bootstrap.stdin.write("\\\\echo HF121_BASE_INSTALLED\\n");bootstrap.stdin.flush()
        output=[]
        while True:
            line=bootstrap.stdout.readline()
            assert line,"".join(output)[-8000:]
            if line.strip()=="HF121_BASE_INSTALLED":break
            output.append(line)
        assert bootstrap.poll() is None,"".join(output)[-8000:]
        globals()["hf121_bootstrap"]=bootstrap"""
    assert src.count(old)==1
    src=src.replace(old,new)
    p.write_text(src)
    candidate="review-candidates/hf121-employee-count/10-employee-count.NONEXECUTABLE.sql"
    (native/candidate).parent.mkdir(parents=True,exist_ok=True)
    shutil.copyfile(ROOT/candidate,native/candidate)
    sys.path.insert(0,str(native/"tests/postgres"))
    import hf109_protected_integration_fixture as base
    f=native/"tests/postgres/hf116_cycle_fixture.py"
    src=f.read_text()
    # The native fixture used lowercase UUID suffixes in these synthetic IDs.
    # The existing public P0 contract requires uppercase reference IDs.
    # Keep the canonical request validator unchanged; only seed valid test IDs.
    count_ids='    count_session="COUNT-"+rid();epoch="EPOCH-"+rid()'
    assert src.count(count_ids)==1
    src=src.replace(count_ids,'    count_session="COUNT-"+rid().upper();epoch="EPOCH-"+rid().upper()',1)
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
    # Admit only the synthetic count role after the accepted native fixture
    # has completed its original runtime census. Never change its checks.
    b=base.hf121_bootstrap
    b.stdin.write("""RESET SESSION AUTHORIZATION;
CREATE ROLE hft_r1_stores_np_login LOGIN NOINHERIT;
GRANT hft_r1_app_runtime TO hft_r1_stores_np_login WITH ADMIN FALSE, INHERIT FALSE, SET FALSE;
\\\\echo HF121_FIXTURE_COUNT_ROLE_READY
""")
    b.stdin.flush()
    observed=[]
    while True:
        row=b.stdout.readline()
        assert row,"".join(observed)[-8000:]
        if row.strip()=="HF121_FIXTURE_COUNT_ROLE_READY":break
        observed.append(row)
    q(guarded("review-candidates/hf121-employee-count/10-employee-count.NONEXECUTABLE.sql","DO $STOP_HF121$ BEGIN RAISE EXCEPTION 'HF121_COUNT_INSTALLATION_NOT_ADMITTED'; END $STOP_HF121$;","HF121_COUNT_INSTALLATION_NOT_ADMITTED"))
    # The original network-none bootstrap owns the trusted extension.
    # Do not exempt raw function ACLs in the real application predicate.
    b=base.hf121_bootstrap
    b.stdin.write("""RESET SESSION AUTHORIZATION;
DO $hf121_fixture_crypto$ DECLARE x record; BEGIN
    IF (SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='hft_crypto')<>37
    OR (SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace JOIN pg_depend d ON d.classid='pg_proc'::regclass AND d.objid=p.oid AND d.deptype='e' JOIN pg_extension e ON e.oid=d.refobjid WHERE n.nspname='hft_crypto' AND e.extname='pgcrypto' AND e.extnamespace=n.oid AND e.extversion='1.4' AND p.proowner=(SELECT oid FROM pg_roles WHERE rolname=current_user))<>37 THEN RAISE EXCEPTION 'HF121_UNEXPECTED_FIXTURE_CRYPTO'; END IF;
    FOR x IN SELECT p.oid::regprocedure AS signature FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='hft_crypto' LOOP EXECUTE format('REVOKE EXECUTE ON FUNCTION %s FROM PUBLIC',x.signature); END LOOP;
END $hf121_fixture_crypto$;
GRANT EXECUTE ON FUNCTION hft_crypto.digest(bytea,text),hft_crypto.hmac(bytea,bytea,text) TO hft_r1_posting_owner;
DO $post$ BEGIN
 IF EXISTS(SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='hft_crypto' AND (has_function_privilege('hft_r1_stores_np_login',p.oid,'EXECUTE') OR EXISTS(SELECT 1 FROM aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) a WHERE a.grantee=0 AND a.privilege_type='EXECUTE'))) THEN RAISE EXCEPTION 'HF121_FIXTURE_RAW_EXECUTE_REMAINS'; END IF;
END $post$;
\\\\echo HF121_FIXTURE_CRYPTO_CLOSED
""")
    b.stdin.flush()
    observed=[]
    while True:
        row=b.stdout.readline()
        assert row,"".join(observed)[-8000:]
        if row.strip()=="HF121_FIXTURE_CRYPTO_CLOSED":break
        observed.append(row)
    print("HF121_FIXTURE_CRYPTO_CLOSED=PASS; original bootstrap owner, exact extension functions, no raw gateway execute",flush=True)
    # The accepted native cycle already counted BIN1 and BIN2 in its epoch.
    # Qualify the employee transport against a separate independently captured
    # disposable snapshot; preserve the native one-observation-per-key fence.
    count_session="COUNT-"+rid().upper();epoch="EPOCH-"+rid().upper()
    q("INSERT INTO hft.p0_count_epoch VALUES("+",".join(val(x) for x in (count_session,e,s,w,epoch,"OPEN",True,sha(lp(["HF121 synthetic physical snapshot",count_session,available,bin2])),"f"*64,maker,checker))+",now());")
    q("INSERT INTO hft.p0_count_snapshot(session_id,legal_entity_id,site_id,warehouse_id,leaf_location_id,location_path,item_code,product_version,batch_no,serial_no,condition,bucket,reference_micro,snapshot_account_version) SELECT "+val(count_session)+",legal_entity_id,site_id,warehouse_id,location_key,warehouse_id||'/AREA1/'||location_key,item_code,product_version_code,batch_key,serial_key,condition,'LOOSE',qty_micro,version FROM hft.stock_account WHERE account_kind='AVAILABLE';")
    assert one("SELECT count(*) FROM hft.p0_count_snapshot WHERE session_id="+val(count_session))=="2"
    assert one("SELECT count(*) FROM hft.p0_count_observation WHERE session_id="+val(count_session))=="0"
    before=snapshot([t for t in tables if not t.startswith('p0_count_')])
    worker=subprocess.run(["node","--experimental-strip-types",os.environ["HF121_WORKER"]],input=json.dumps(dict(db=db,oid=oid,socket=os.environ["HF121_SOCKET"],key=keys[0].hex(),countSession=count_session,stockEpoch=epoch)),text=True,capture_output=True,timeout=120)
    if worker.returncode:raise RuntimeError(worker.stdout[-4000:]+"\\\\n"+worker.stderr[-12000:])
    assert "HF121_AUTHENTICATED_COUNT_TRANSPORT=PASS" in worker.stdout
    print(worker.stdout.strip(),flush=True)
    assert snapshot([t for t in tables if not t.startswith('p0_count_')])==before,"COUNT changed stock/evidence outside count tables"
    assert one('SELECT count(*) FROM hft.p0_count_observation')=='3'
    assert one('SELECT count(*) FROM hft.p0_count_proof_nonce')=='3'
    assert one('SELECT count(*) FROM hft.p0_count_audit')=='3'
    print("HF121_STOCK_DIGEST_UNCHANGED=PASS",flush=True)
'''))
    os.environ["HF121_WORKER"]=str(ROOT/"tests/postgres/hf121_count_worker.mjs")
    os.environ["HF121_SOCKET"]=str(sock)
    import hf116_cycle_fixture as cycle
    base.main(receive=True,receive_continuation=cycle.cycle)
finally:shutil.rmtree(tmp,ignore_errors=True)
