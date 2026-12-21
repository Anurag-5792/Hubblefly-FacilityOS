"""Synthetic cross-company Stores acceptance on the isolated PG18.7 harness."""
from pathlib import Path
root=Path(__file__).resolve().parent
base=root/'hf162_supplier_operations_mis_fixture.py'
setup=base.read_text().split('        worker=subprocess.run(["node"')[0]
assert setup.endswith('        q(count_forward)\n')
source=base.read_text()
setup+=source[source.index("        def dispatch_series(name):"):source.index("        q(count_forward)",source.index("        def dispatch_series(name):"))]
verify=r"""
        q(fixture_guard)
        migration=(ROOT/'review-candidates/hf192-named-issue/apply.sql').read_text()
        grant=next(row for row in migration.splitlines() if "EXECUTE 'GRANT INSERT (" in row)
        replace=migration[migration.index(' EXECUTE replace(definition,'):].split(' EXECUTE \'RESET ROLE')[0]
        assert 'c93760a49b04403d9d5a66390827eeb5f75e045aeafe1039c91a0d3796aaaa20' in migration
        q(fixture_guard+" DO $named$ DECLARE definition text; BEGIN SELECT pg_get_functiondef('hft_phase1_inventory.dispatch_v1(jsonb,jsonb)'::regprocedure) INTO definition; "+grant+replace+" END $named$;")
        assert q("SELECT encode(sha256(convert_to(prosrc,'UTF8')),'hex') FROM pg_proc WHERE oid='hft_phase1_inventory.dispatch_v1(jsonb,jsonb)'::regprocedure;").stdout.strip()=="c93760a49b04403d9d5a66390827eeb5f75e045aeafe1039c91a0d3796aaaa20"
        worker=subprocess.run(["node","--experimental-strip-types",str(ROOT/"tests/postgres/hf194_stores_worker.mjs")],input=json.dumps({"db":DB,"oid":oid,"socket":socket_dir}),text=True,capture_output=True,cwd=ROOT,timeout=160)
        print(worker.stdout,flush=True)
        if worker.returncode:raise RuntimeError(worker.stderr[-4000:])
        for table,n in [('stock_command',12),('stock_entry',24),('stock_command_seal',12),('stock_command_outcome',12),('audit_outbox',12)]:
            assert q("SELECT count(*) FROM hft."+table).stdout.strip()==str(n),table
        assert q("SELECT count(*) FROM (SELECT command_id FROM hft.stock_entry GROUP BY 1 HAVING count(*)<>2 OR sum(qty_delta_micro)<>0) x").stdout.strip()=="0"
        assert q("SELECT count(*) FROM hft.employee_custody WHERE issued_micro=returned_micro AND issued_micro=3000000").stdout.strip()=="1"
        assert q("SELECT count(*) FROM hft.stock_account WHERE batch_key='LOT-194' AND account_kind='AVAILABLE' AND condition='GOOD' AND ((location_key='BIN1' AND qty_micro=3000000) OR (location_key='BIN2' AND qty_micro=2000000))").stdout.strip()=="2"
        print("HF194 PASS: 12 sealed commands, 24 balanced entries across native and mounted flows",flush=True)
        return
"""
exec(compile(setup+verify+base.read_text()[base.read_text().rindex("'''"):],str(base),"exec"),{"__file__":str(base),"__name__":"__main__"})

