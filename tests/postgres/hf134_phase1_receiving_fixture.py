#!/usr/bin/env python3
"""Direct inventory on the actual canonical schema, existing HF101 setup and
HF132 native admin. Network-none PG18.7; synthetic data only."""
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
        import re
        q("ALTER TABLE hft.item ADD COLUMN IF NOT EXISTS description text;")
        version=(ROOT/"db/security/HFT-R1-ITEM-VERSION-PHOTOS-REVIEW.sql").read_text()
        table=re.search(r"CREATE TABLE hft\.item_version_catalog \([\s\S]*?\n\);",version)
        assert table
        q(table.group()+"\nCREATE TRIGGER immutable_item_version_catalog BEFORE UPDATE OR DELETE ON hft.item_version_catalog FOR EACH ROW EXECUTE FUNCTION hft.deny_fact_mutation();")
        q("""INSERT INTO hft.item(legal_entity_id,item_code,uom,control_type,description) VALUES
            ('HF101-HFT','HF133-BATCH','Nos','BATCH','Synthetic batch component'),
            ('HF101-HFT','HF133-SERIAL','Nos','SERIAL','Synthetic serialized component'),
            ('HF101-HFT','HF134-RECV','Nos','BATCH','Synthetic receiving item');
            INSERT INTO hft.item_version_catalog(legal_entity_id,item_code,version_code,state,created_by) VALUES
            ('HF101-HFT','HF133-BATCH','V1','ACTIVE','fixture'),
            ('HF101-HFT','HF133-BATCH','V2','ACTIVE','fixture'),
            ('HF101-HFT','HF133-SERIAL','V1','ACTIVE','fixture'),
            ('HF101-HFT','HF134-RECV','V1','ACTIVE','fixture');
            INSERT INTO hft.location(legal_entity_id,warehouse_id,location_id,parent_location_id) VALUES
            ('HF101-HFT','HF101-WH','RACK1',NULL),('HF101-HFT','HF101-WH','BIN1','RACK1'),('HF101-HFT','HF101-WH','BIN2','RACK1');""")
        oid=q("SELECT oid FROM pg_database WHERE datname=current_database();").stdout.strip()
        for num,path in [(132,"hf132-phase1-direct/10-phase1-direct.sql"),(133,"hf133-phase1-inventory/10-direct-inventory.sql"),(134,"hf134-phase1-receiving/20-direct-receiving.sql")]:
            migration=(ROOT/"review-candidates"/path).read_text()
            denied=q(migration,check=False)
            assert denied.returncode and "HF"+str(num)+"_TARGET_DENIED" in denied.stderr,denied.stderr
            guard=re.search(r"DO \$target\$\n[\s\S]*?END \$target\$;",migration)
            assert guard is not None and migration.count(guard.group())==1
            assert q("SELECT current_database();").stdout.strip()==DB
            fixture_guard="DO $fixture$ BEGIN IF current_database()<> '"+DB+"' OR (SELECT oid::text FROM pg_database WHERE datname=current_database())<>'"+oid+"' OR current_setting('server_version_num')<>'180007' THEN RAISE EXCEPTION 'HF133_FIXTURE_TARGET_DENIED'; END IF; END $fixture$;"
            q(migration.replace(guard.group(),fixture_guard))
        q("ALTER ROLE hft_r1_phase1_np_login LOGIN; ALTER ROLE hft_r1_phase1_inventory_np_login LOGIN;")
        worker=subprocess.run(["node","--experimental-strip-types",str(ROOT/"tests/postgres/hf134_phase1_receiving_worker.mjs")],input=json.dumps({"db":DB,"oid":oid,"socket":socket_dir}),text=True,capture_output=True,cwd=ROOT,timeout=160)
        print(worker.stdout,flush=True)
        if worker.returncode:raise RuntimeError(worker.stderr[-10000:])
        assert q("SELECT count(*) FROM hft.stock_command;").stdout.strip()=="12"
        assert q("SELECT count(*) FROM hft.stock_entry;").stdout.strip()=="24"
        assert q("SELECT count(*) FROM hft.stock_command WHERE approval_id IS NOT NULL OR approval_revision IS NOT NULL OR payload_contract_version<>'HFT_PHASE1_STOCK_V1';").stdout.strip()=="0"
        assert q("SELECT count(*) FROM hft.stock_command_seal;").stdout.strip()=="12"
        assert q("SELECT count(*) FROM hft.audit_outbox;").stdout.strip()=="12"
        assert q("SELECT count(*) FROM hft.stock_command_outcome;").stdout.strip()=="12"
        assert q("SELECT count(*) FROM (SELECT command_id FROM hft.stock_entry GROUP BY command_id HAVING count(*)<>2 OR sum(qty_delta_micro)<>0) x;").stdout.strip()=="0"
        assert q("SELECT count(*) FROM hft.stock_account a LEFT JOIN LATERAL (SELECT coalesce(sum(qty_delta_micro),0) q,coalesce(max(account_after_version),0) v,count(*) n FROM hft.stock_entry WHERE account_id=a.id) x ON true WHERE a.qty_micro<>x.q OR a.version<>x.v OR a.version<>x.n;").stdout.strip()=="0"
        assert q("SELECT count(*) FROM hft.stock_account WHERE item_code='HF133-BATCH' AND product_version_code='V1' AND location_key='BIN1' AND qty_micro=5000000;").stdout.strip()=="1"
        assert q("SELECT count(*) FROM hft.stock_account WHERE item_code='HF133-BATCH' AND product_version_code='V1' AND location_key='BIN2' AND qty_micro=2000000;").stdout.strip()=="1"
        assert q("SELECT count(*) FROM hft.stock_account WHERE item_code='HF133-BATCH' AND product_version_code='V2' AND qty_micro=1000000;").stdout.strip()=="1"
        assert q("SELECT count(*) FROM hft.serial_registry WHERE item_code='HF133-SERIAL' AND serial_no='SERIAL1' AND product_version_code='V1' AND state='AVAILABLE';").stdout.strip()=="1"
        assert q("SELECT count(*) FROM hft.stock_account WHERE item_code='HF133-SERIAL' AND location_key='BIN2' AND qty_micro=1000000;").stdout.strip()=="1"
        assert q("SELECT count(*) FROM hft.supplier_invoice;").stdout.strip()=="1"
        assert q("SELECT count(*) FROM hft.supplier_invoice_line WHERE received_micro=7000000 AND authorized_micro=7000000;").stdout.strip()=="1"
        assert q("SELECT count(*) FROM hft.supplier_invoice_line WHERE received_micro=1000000 AND authorized_micro=1000000;").stdout.strip()=="1"
        assert q("SELECT count(*) FROM hft.grn WHERE phase1_direct AND authorized_by IS NULL AND checked_by IS NULL;").stdout.strip()=="4"
        assert q("SELECT count(*) FROM hft.grn_line WHERE accepted_micro=0 AND ordered_micro=1000000;").stdout.strip()=="1"
        assert q("SELECT count(*) FROM hft.grn_partial_receipt;").stdout.strip()=="4"
        assert q("SELECT count(*) FROM hft.stock_command WHERE kind='RECEIVE' AND source_receipt_id IS NOT NULL;").stdout.strip()=="4"
        assert q("SELECT count(*) FROM hft.invoice_line_receipt_reconstruction_v2 WHERE received_micro<>reconstructed_received_micro;").stdout.strip()=="0"
        assert q("SELECT count(*) FROM hft.stock_account WHERE item_code='HF134-RECV' AND qty_micro=7000000;").stdout.strip()=="1"
        assert q("SELECT count(*) FROM hft.serial_registry WHERE serial_no='SERIAL2' AND state='AVAILABLE';").stdout.strip()=="1"
        for statement,marker in [
           ("UPDATE hft.stock_account SET qty_micro=qty_micro+1 WHERE item_code='HF133-BATCH';","ACCOUNT_LEDGER_RECONSTRUCTION_FAILED"),
           ("UPDATE hft.stock_command SET approval_id='false';","IMMUTABLE_HFT_FACT"),
           ("UPDATE hft_phase1_inventory.operation SET result='{}'::jsonb;","HF133_OPERATION_IMMUTABLE"),
           ("UPDATE hft.opening_count_line SET counted_micro=counted_micro+1;","HF133_OPENING_SOURCE_IMMUTABLE"),
           ("UPDATE hft.grn_line SET accepted_micro=accepted_micro+1 WHERE accepted_micro<ordered_micro;","GRN_ACCEPTED_QTY_NOT_BACKED_BY_POSTED_RECEIPTS"),
           ("UPDATE hft.supplier_invoice_line SET item_code='HF133-BATCH' WHERE item_code='HF134-RECV';","HF134_SOURCE_IMMUTABLE")]:
            denied=q(statement,check=False)
            assert denied.returncode and marker in denied.stderr,denied.stderr
        denied=q("SELECT * FROM hft.stock_account;",user="hft_r1_phase1_inventory_np_login",check=False)
        assert denied.returncode and "permission denied" in denied.stderr
        print("HF134_CANONICAL_LEDGER_READBACK=PASS; 12 commands, 24 legs, 12 seals, invoice ceilings, 4 accepted receipts, 1 rejected-only line, exact versioned balances and no approval facts",flush=True)
        return
'''
exec(compile(src.replace(anchor,anchor+test),str(original),"exec"),{"__file__":str(original),"__name__":"__main__"})
