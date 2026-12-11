#!/usr/bin/env python3
"""Focused HF132 integration, using the existing HF101 fixture setup only.
Network-disabled PostgreSQL, synthetic records, no retained endpoint or keys."""
from pathlib import Path
ROOT=Path(__file__).resolve().parents[2]
original=ROOT/"tests/postgres/hf101_employee_login_fixture.py"
src=original.read_text()
start=src.index("        # Compare actual native PostgreSQL prosrc")
end=src.index("        def assignment(emp,rev,roles):",start)
src=src[:start]+src[end:]
anchor='        assignment("HF101-OWNER",1,["OWNER_ADMIN"])\n'
assert src.count(anchor)==1
test=r'''
        # Existing identity/role installation, with the canonical retained item
        # description column added only to this disposable fixture.
        q("ALTER TABLE hft.item ADD COLUMN IF NOT EXISTS description text;")
        migration=(ROOT/"review-candidates/hf132-phase1-direct/10-phase1-direct.sql").read_text()
        import re
        denied=q(migration,check=False)
        assert denied.returncode!=0 and "HF132_TARGET_DENIED" in denied.stderr,denied.stderr
        assert q("SELECT to_regnamespace('hft_phase1') IS NULL;").stdout.strip()=="t"
        guard=re.search(r"DO \$target\$\n[\s\S]*?END \$target\$;",migration)
        assert guard is not None and migration.count(guard.group())==1
        # Exact same DDL and native bodies; substitute only the retained target
        # assertion after independently verifying this network-none fixture.
        assert q("SELECT current_database();").stdout.strip()==DB
        q(migration.replace(guard.group(),"DO $fixture$ BEGIN IF current_database()<> '"+DB+"' OR current_setting('server_version_num')<>'180007' THEN RAISE EXCEPTION 'HF132_FIXTURE_TARGET_DENIED'; END IF; END $fixture$;"))
        q("ALTER ROLE hft_r1_phase1_np_login LOGIN;")
        oid=q("SELECT oid FROM pg_database WHERE datname=current_database();").stdout.strip()
        before=q("SELECT count(*) FROM hft.stock_entry; SELECT count(*) FROM hft.stock_account;").stdout
        test_input=json.dumps({"db":DB,"oid":oid,"socket":socket_dir})
        worker=subprocess.run(["node","--experimental-strip-types",str(ROOT/"tests/postgres/hf132_phase1_direct_worker.mjs")],input=test_input,text=True,capture_output=True,cwd=ROOT,timeout=120)
        print(worker.stdout,flush=True)
        if worker.returncode:raise RuntimeError(worker.stderr[-8000:])
        assert q("SELECT count(*) FROM hft.stock_entry; SELECT count(*) FROM hft.stock_account;").stdout==before
        assert q("SELECT count(*) FROM hft.employee WHERE employee_id='HF132-SHARED' AND legal_entity_id='HF132-DD';").stdout.strip()=="1"
        assert q("SELECT count(*) FROM hft.employee WHERE employee_id='HF132-SHARED';").stdout.strip()=="1"
        assert q("SELECT count(*) FROM hft_phase1.host_assignment WHERE employee_id='HF132-SHARED' AND ordinary_role='STORES_OPERATOR' AND NOT active AND revision=2;").stdout.strip()=="1"
        assert q("SELECT count(*) FROM hft_employee_login.employee_login_registration WHERE employee_id='HF132-SHARED' AND google_subject IS NOT NULL;").stdout.strip()=="1"
        assert q("SELECT count(*) FROM hft_app_roles.assignment WHERE employee_id='HF132-SHARED';").stdout.strip()=="0"
        assert q("SELECT count(*) FROM hft.employee_revision WHERE employee_id='HF132-LOCAL';").stdout.strip()=="3"
        assert q("SELECT count(*) FROM hft_phase1.operation;").stdout.strip()=="9"
        denied=q("SELECT * FROM hft.employee;",user="hft_r1_phase1_np_login",check=False)
        assert denied.returncode and "permission denied" in denied.stderr
        denied=q("UPDATE hft_phase1.operation SET result='{}'::jsonb;",check=False)
        assert denied.returncode and "HF132_AUDIT_IMMUTABLE" in denied.stderr
        print("HF132_NATIVE_READBACK=PASS; home employment, unique identity, shared revocation, employee revisions, audit, unchanged stock",flush=True)
        return
'''
exec(compile(src.replace(anchor,anchor+test),str(original),"exec"),{"__file__":str(original),"__name__":"__main__"})
