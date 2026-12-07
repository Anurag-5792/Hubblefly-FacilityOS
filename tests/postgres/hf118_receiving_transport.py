#!/usr/bin/env python3
"""Run only the changed application transport against the accepted native fixture.
Native checkout is disposable; exact original files are read before deriving
the network-none setup. No retained resource or real credentials.
"""
import os,sys,tempfile,shutil,subprocess,json
from pathlib import Path
ROOT=Path(__file__).resolve().parents[2]
native=Path(sys.argv[1]).resolve()
assert subprocess.check_output(["git","-C",str(native),"rev-parse","HEAD"],text=True).strip()=="d8710d83477ee2e5a4cf18c6d3c0a1ef0bdb93b0"
tmp=tempfile.mkdtemp(prefix="hf118-receiving-")
if True:
    sock=Path(tmp)/"socket"
    sock.mkdir(mode=0o777);sock.chmod(0o777);Path(tmp).chmod(0o755)
    p=native/"tests/postgres/hf109_protected_integration_fixture.py"
    src=p.read_text()
    anchor='"--network","none","--name",C,"-e"'
    assert src.count(anchor)==1
    src=src.replace(anchor,'"--network","none","--name",C,"-v",'+repr(str(sock)+":/var/run/postgresql")+',"-e"')
    # Keep the original disposable bootstrap session until setup ends.
    # Disable the temporary engineering LOGIN before actual application tests.
    # Never create another administrator login or alter any retained role.
    old="        output,_=bootstrap.communicate(timeout=180)\n        assert bootstrap.returncode==0,output[-8000:]"
    new="""        bootstrap.stdin.write("\\\\echo HF118_BASE_INSTALLED\\n");bootstrap.stdin.flush()
        output=[]
        while True:
            line=bootstrap.stdout.readline()
            assert line,"".join(output)[-8000:]
            if line.strip()=="HF118_BASE_INSTALLED":break
            output.append(line)
        assert bootstrap.poll() is None,"".join(output)[-8000:]
        globals()["hf118_bootstrap"]=bootstrap"""
    assert src.count(old)==1
    src=src.replace(old,new)
    p.write_text(src)
    sys.path.insert(0,str(native/"tests/postgres"))
    import hf109_protected_integration_fixture as base
    f=native/"tests/postgres/hf115_receive_fixture.py"
    src=f.read_text()
    at=src.index('    submitted=call(cmd("SUBMIT_INVOICE"')
    f.write_text(src[:at]+'''
    import os,subprocess
    # Use the original fixture-only bootstrap, whose LOGIN is already off.
    # Exact retained owner properties, with a separate read-only witness.
    b=base.hf118_bootstrap
    b.stdin.write("""RESET SESSION AUTHORIZATION;
-- The plain PG fixture predates the retained private wrapper capsule.
-- Exact extension membership is checked before removing only its PUBLIC
-- function EXECUTE defaults. Never exempt raw functions from the census.
DO $hf118_crypto_fixture$ DECLARE x record; BEGIN
 IF (SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='hft_crypto')<>37
 OR (SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace JOIN pg_depend d ON d.classid='pg_proc'::regclass AND d.objid=p.oid AND d.deptype='e' JOIN pg_extension e ON e.oid=d.refobjid WHERE n.nspname='hft_crypto' AND e.extname='pgcrypto' AND e.extnamespace=n.oid AND e.extversion='1.4')<>37
 THEN RAISE EXCEPTION 'HF118_UNEXPECTED_FIXTURE_CRYPTO'; END IF;
 FOR x IN SELECT p.oid::regprocedure AS signature FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='hft_crypto' LOOP
 EXECUTE format('REVOKE EXECUTE ON FUNCTION %s FROM PUBLIC',x.signature);
 END LOOP;
END $hf118_crypto_fixture$;
ALTER ROLE hft_engineering NOLOGIN NOINHERIT;
GRANT hft_r1_employee_login_owner,hft_r1_p3_employee_bridge_owner,hft_r1_grn_workflow_owner,hft_r77_gateway_owner,hft_r1_p3_master_owner TO hft_engineering WITH INHERIT FALSE;
CREATE ROLE hf118_observer LOGIN NOINHERIT;
GRANT USAGE ON SCHEMA hft,hft_grn_workflow TO hf118_observer;
GRANT SELECT ON hft.supplier_invoice,hft.grn,hft_grn_workflow.inspection_fragment,hft.grn_partial_receipt,hft.stock_entry,hft.stock_command TO hf118_observer;
\\\\echo HF118_OWNER_FENCED
""")
    b.stdin.flush()
    observed=[]
    while True:
        row=b.stdout.readline()
        assert row,"".join(observed)[-8000:]
        if row.strip()=="HF118_OWNER_FENCED":break
        observed.append(row)
    from functools import partial
    q=partial(q,user="hf118_observer")
    assert q("SELECT rolcanlogin OR rolinherit FROM pg_roles WHERE rolname='hft_engineering'").stdout.strip()=="f"
    worker=subprocess.run(["node","--experimental-strip-types",os.environ["HF118_WORKER"]],input=json.dumps(dict(db=db,oid=oid,socket=os.environ["HF118_SOCKET"])),text=True,capture_output=True,timeout=120)
    if worker.returncode:
        print("HF118_EXTRA_GATEWAY_EXECUTE="+q("""SELECT coalesce(jsonb_agg(n.nspname||'.'||p.proname||'('||oidvectortypes(p.proargtypes)||')'),'[]'::jsonb) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE left(n.nspname,3)<>'pg_' AND n.nspname<>'information_schema' AND NOT(n.nspname='hft_grn_workflow' AND p.proname='receiving_v3') AND has_function_privilege('hft_r1_grn_workflow_np_login',p.oid,'EXECUTE');""").stdout.strip(),flush=True)
        print("HF118_EXTRA_GATEWAY_RELATIONS="+q("""SELECT coalesce(jsonb_agg(n.nspname||'.'||c.relname),'[]'::jsonb) FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace WHERE left(n.nspname,3)<>'pg_' AND n.nspname<>'information_schema' AND c.relkind IN('r','p','v','m','f') AND has_table_privilege('hft_r1_grn_workflow_np_login',c.oid,'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER,MAINTAIN');""").stdout.strip(),flush=True)
        print("HF118_FUNCTION_CATALOG="+q("""SELECT jsonb_agg(jsonb_build_object('name',n.nspname||'.'||p.proname,'args',oidvectortypes(p.proargtypes),'sha256',encode(sha256(convert_to(p.prosrc,'UTF8')),'hex'),'owner',r.rolname,'login',r.rolcanlogin,'definer',p.prosecdef,'volatility',p.provolatile,'config',p.proconfig,'execute',has_function_privilege('hft_r1_grn_workflow_np_login',p.oid,'EXECUTE'),'public',EXISTS(SELECT 1 FROM aclexplode(COALESCE(p.proacl,acldefault('f',p.proowner))) a WHERE a.grantee=0 AND a.privilege_type='EXECUTE')) ORDER BY n.nspname,p.proname) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace JOIN pg_roles r ON r.oid=p.proowner WHERE n.nspname='hft_grn_workflow' OR (n.nspname='hft' AND p.proname IN('hf107_issue_receipt_source_v1','p2_bump_source_revision_v1','p2_bump_unposted_receipt_revision_v1','p2_bump_line_revision_v1','hf108_current_receipt_revision_v1','hf108_correct_receipt_v1','p0_resolve_count_leaf_v1','ops_a2_resolve_signed_grn_line_v3'));""").stdout.strip(),flush=True)
        raise RuntimeError(worker.stdout[-2000:]+"\\n"+worker.stderr[-12000:])
    assert "HF118_AUTHENTICATED_RECEIVING_TRANSPORT=PASS" in worker.stdout
    print(worker.stdout.strip(),flush=True)
    assert q("SELECT count(*) FROM hft.supplier_invoice").stdout.strip()=="1"
    assert q("SELECT count(*) FROM hft.grn").stdout.strip()=="1"
    assert q("SELECT count(*) FROM hft_grn_workflow.inspection_fragment").stdout.strip()=="1"
    assert q("SELECT count(*) FROM hft.grn_partial_receipt").stdout.strip()=="1"
    assert q("SELECT count(*) FROM hft.stock_entry").stdout.strip()=="0"
    assert q("SELECT count(*) FROM hft.stock_command").stdout.strip()=="0"
    print("HF118_PERSISTED_RECEIVING_READBACK=PASS; invoice, GRN, inspection, canonical receipt; zero stock",flush=True)
''')
    os.environ["HF118_WORKER"]=str(ROOT/"tests/postgres/hf118_receiving_worker.mjs")
    os.environ["HF118_SOCKET"]=str(sock)
    try:base.main(receive=True)
    finally:shutil.rmtree(tmp,ignore_errors=True)
