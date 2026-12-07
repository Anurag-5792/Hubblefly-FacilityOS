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
with tempfile.TemporaryDirectory(prefix="hf118-receiving-",ignore_cleanup_errors=True) as tmp:
    sock=Path(tmp)/"socket"
    sock.mkdir(mode=0o777);sock.chmod(0o777);Path(tmp).chmod(0o755)
    p=native/"tests/postgres/hf109_protected_integration_fixture.py"
    src=p.read_text()
    anchor='"--network","none","--name",C,"-e"'
    assert src.count(anchor)==1
    p.write_text(src.replace(anchor,'"--network","none","--name",C,"-v",'+repr(str(sock)+":/var/run/postgresql")+',"-e"'))
    sys.path.insert(0,str(native/"tests/postgres"))
    import hf109_protected_integration_fixture as base
    f=native/"tests/postgres/hf115_receive_fixture.py"
    src=f.read_text()
    at=src.index('    submitted=call(cmd("SUBMIT_INVOICE"')
    f.write_text(src[:at]+'''
    import os,subprocess
    # The full protected fixture already has the original P2/P3/P0 ACL
    # closure. Keep the gateway isolated and verify its exact native catalog.
    worker=subprocess.run(["node","--experimental-strip-types",os.environ["HF118_WORKER"]],input=json.dumps(dict(db=db,oid=oid,socket=os.environ["HF118_SOCKET"])),text=True,capture_output=True,timeout=120)
    if worker.returncode:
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
    base.main(receive=True)
