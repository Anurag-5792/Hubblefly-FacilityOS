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
