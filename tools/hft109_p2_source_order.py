"""Pinned prospective P2 installation-order correction. Source-only, no DB/IO entrypoint."""
import hashlib
BASE_BLOB="25489b56cbd5049e409d4ffebaf3c33635ea74b9"
def corrected_p2_source(raw:bytes)->str:
    assert hashlib.sha1(b"blob "+str(len(raw)).encode()+b"\0"+raw).hexdigest()==BASE_BLOB
    src=raw.decode()
    a=src.index("DO $immutable_governance$")
    b=src.index("END $immutable_governance$;",a)+len("END $immutable_governance$;")
    guard=src[a:b]
    assert "parent_hold_clearance_policy" in guard
    # Only relocate the exact original block until all its tables exist.
    # No removed trigger, changed predicate, ACL or installation authority.
    src=src[:a]+src[b:]
    target="CREATE TABLE hft.posting_parent_hold_clearance ("
    assert src.count(target)==1
    return src.replace(target,guard+"\n\n"+target,1)

# PostgreSQL SQL special forms are grammar constructs, not schema-qualified
# ordinary function calls. Preserve operands, predicates and protected
# search_path. Each accepted inherited blob/count is exact.
GRAMMAR={
 "HFT-R1-P2-ONE-WRITER-REVIEW.sql":("25489b56cbd5049e409d4ffebaf3c33635ea74b9",{"coalesce":4,"nullif":2,"extract":8}),
 "HFT-R1-P3-MASTERS-REVIEW.sql":("5f6945c98e71adfb99f7db0b50425ecc60b62a86",{"coalesce":7,"extract":3}),
 "HFT-R1-P3-NONEMPLOYEE-APPLY-NONEXECUTABLE.sql":("cc8ad2b4d67442e92854c4325b89cb697b4afc8d",{"extract":1}),
 "HFT-R1-P0-STORES-PERSISTENCE-REVIEW.sql":("b47f82b5e4845d185caf995a03e6c702d059f0ff",{"extract":1,"coalesce":1,"trim":4}),
 "HFT-R1-OPS-A2-PG18-CONSOLIDATED-FORWARD-NONEXECUTABLE.sql":("f17573ce348ab330dd488fedbe1821b5bbf56e9e",{"extract":10}),
}
def corrected_grammar_source(name,raw:bytes)->str:
    import re
    blob,expected=GRAMMAR[name]
    assert hashlib.sha1(b"blob "+str(len(raw)).encode()+b"\0"+raw).hexdigest()==blob,name
    src=corrected_p2_source(raw) if name=="HFT-R1-P2-ONE-WRITER-REVIEW.sql" else raw.decode()
    for key,count in expected.items():
        src,actual=re.subn(r"pg_catalog\."+key+r"(?=\s*\()",key,src)
        assert actual==count,(name,key,actual)
    if name=="HFT-R1-P3-MASTERS-REVIEW.sql":
        # Trigger records differ by relation. PL/pgSQL may resolve NEW fields
        # before evaluating an AND predicate. Keep identical lock and check,
        # but only resolve policy_revision in the policy trigger branch.
        before="IF TG_TABLE_NAME='p3_master_action_policy' AND EXISTS("
        assert src.count(before)==1
        src=src.replace(before,"IF TG_RELID='hft.p3_master_action_policy'::regclass THEN\n IF EXISTS(",1)
        after="THEN RAISE EXCEPTION 'P3_POLICY_REVISION_NOT_MONOTONIC'; END IF;"
        assert src.count(after)==1
        src=src.replace(after,after+"\n END IF;",1)
    if name in ("HFT-R1-P3-MASTERS-REVIEW.sql","HFT-R1-P3-NONEMPLOYEE-APPLY-NONEXECUTABLE.sql"):
        # Concatenation and JSON extraction share operator precedence.
        # Parenthesize the exact scope operands, preserving lock identities.
        before="'HFT:P3:MASTER:'||e||':'||"+("p" if name=="HFT-R1-P3-MASTERS-REVIEW.sql" else "d")+"->>'kind'||':'||"+("p" if name=="HFT-R1-P3-MASTERS-REVIEW.sql" else "d")+"->>'recordId'"
        arg="p" if name=="HFT-R1-P3-MASTERS-REVIEW.sql" else "d"
        assert src.count(before)==1
        src=src.replace(before,"'HFT:P3:MASTER:'||e||':'||("+arg+"->>'kind')||':'||("+arg+"->>'recordId')",1)
    if name=="HFT-R1-P3-NONEMPLOYEE-APPLY-NONEXECUTABLE.sql":
        # The local integer key-version v conflicts with the whole-row
        # alias v in to_jsonb(v). Rename only the two view aliases.
        old="SELECT v.version,v.active,pg_catalog.to_jsonb(v)"
        assert src.count(old)==2
        src=src.replace(old,"SELECT master_row.version,master_row.active,pg_catalog.to_jsonb(master_row)")
        old="FROM hft.p3_master_read_v1 v"
        assert src.count(old)==2
        src=src.replace(old,"FROM hft.p3_master_read_v1 master_row")
        for field in ("legal_entity_id","kind","record_id","site_id","warehouse_id"):
            old="v."+field
            assert src.count(old)==2
            src=src.replace(old,"master_row."+field)
    if name=="HFT-R1-OPS-A2-PG18-CONSOLIDATED-FORWARD-NONEXECUTABLE.sql":
        # PL/pgSQL IF scanner needs parentheses around CASE expressions,
        # particularly a final END immediately before THEN. Exact predicates
        # and operands are unchanged.
        pairs=[
          ("NEW.status<>CASE WHEN NEW.moved_micro=OLD.authorized_micro\n  THEN 'MOVED' ELSE 'PARTIALLY_MOVED' END","NEW.status<>(CASE WHEN NEW.moved_micro=OLD.authorized_micro\n  THEN 'MOVED' ELSE 'PARTIALLY_MOVED' END)"),
          ("a.location_id<>CASE WHEN b.action_kind='RECEIVE' THEN b.destination_leaf ELSE b.source_leaf END","a.location_id<>(CASE WHEN b.action_kind='RECEIVE' THEN b.destination_leaf ELSE b.source_leaf END)"),
          ("source.custodian_employee_id<>\n       CASE WHEN action='RETURN' THEN custodian ELSE '' END","source.custodian_employee_id<>(\n       CASE WHEN action='RETURN' THEN custodian ELSE '' END)"),
          ("target.location_key<>CASE WHEN action='ISSUE' THEN p->>'sourceLeafId'\n   ELSE p->>'destinationLeafId' END","target.location_key<>(CASE WHEN action='ISSUE' THEN p->>'sourceLeafId'\n   ELSE p->>'destinationLeafId' END)"),
          ("target.custodian_employee_id<>CASE WHEN action='ISSUE' THEN custodian ELSE '' END","target.custodian_employee_id<>(CASE WHEN action='ISSUE' THEN custodian ELSE '' END)"),
          ("target.condition<>CASE WHEN target_bucket IN('DAMAGED','QUARANTINE')\n  THEN target_bucket ELSE 'GOOD' END","target.condition<>(CASE WHEN target_bucket IN('DAMAGED','QUARANTINE')\n  THEN target_bucket ELSE 'GOOD' END)"),
        ]
        for before,after in pairs:
            assert src.count(before)==1,before
            src=src.replace(before,after,1)
        # GRANT is a reserved SQL keyword in PL/pgSQL record expressions.
        # Change the local variable only, inside the exact recovery function.
        lo=src.index("CREATE OR REPLACE FUNCTION hft.ops_a2_reconcile_post_v3(")
        hi=src.index("\nCREATE OR REPLACE FUNCTION ",lo+1)
        block=src[lo:hi]
        assert block.count(" grant hft.ops_a2_recovery_reviewer_entitlement_v1%ROWTYPE;")==1
        assert block.count("INTO grant FROM")==1
        assert block.count("grant.")==38
        block=block.replace(" grant hft.ops_a2_recovery_reviewer_entitlement_v1%ROWTYPE;"," recovery_grant hft.ops_a2_recovery_reviewer_entitlement_v1%ROWTYPE;").replace("INTO grant FROM","INTO recovery_grant FROM").replace("grant.","recovery_grant.")
        src=src[:lo]+block+src[hi:]
    return src
