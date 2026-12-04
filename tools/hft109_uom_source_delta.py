"""HF109 prospective SQL source delta; only used by disposable qualification.
No connection, installation, STOP removal or retained authority is provided.
Input is the exact already byte-verified/grammar-corrected inherited source.
"""
def corrected_uom_and_employee_source(name: str, src: str) -> str:
    def one(old, new):
        nonlocal src
        assert src.count(old)==1,(name,old)
        src=src.replace(old,new,1)
    if name=="HFT-R1-P3-MASTERS-REVIEW.sql":
        one("""  IF k IN ('siteId','uom','parentLocationId') AND v<>'' AND
    v !~ '^[A-Z0-9][A-Z0-9._-]{1,63}$'""","""  IF k='uom' AND v COLLATE "C" !~ '^[A-Za-z0-9][A-Za-z0-9._-]{1,63}$'
  THEN RAISE EXCEPTION 'P3_VALUE_REFERENCE_INVALID:%',k; END IF;
  IF k IN ('siteId','parentLocationId') AND v<>'' AND
    v !~ '^[A-Z0-9][A-Z0-9._-]{1,63}$'""")
        # Same JSON concatenation precedence fix as the qualified nonemployee path.
        one("'HFT:P3:MASTER:'||entity_id||':EMPLOYEE:'||d->>'recordId'",
            "'HFT:P3:MASTER:'||entity_id||':EMPLOYEE:'||(d->>'recordId')")
    if name in ("HFT-R1-P0-STORES-PERSISTENCE-REVIEW.sql","HFT-R1-OPS-A2-PG18-CONSOLIDATED-FORWARD-NONEXECUTABLE.sql"):
        tag="$verify$" if name.startswith("HFT-R1-P0-") else "$return_proof$"
        old=" RETURN proof->>'actorSubject';\nEND "+tag+";"
        one(old,""" -- Bind the original authenticated literal to the authoritative item.
 PERFORM 1 FROM hft.item AS canonical_item
 WHERE canonical_item.legal_entity_id=p->>'legalEntityId'
 AND canonical_item.item_code=p->>'itemCode'
 AND canonical_item.uom COLLATE "C"=(p->>'uom') COLLATE "C"
 FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'HF109_CANONICAL_UOM_MISMATCH'; END IF;
"""+old)
    return src
