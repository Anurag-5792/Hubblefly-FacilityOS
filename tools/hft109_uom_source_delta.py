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
        # V2 is intentionally item CREATE/EDIT only. V1 fields and digests
        # are unchanged. The optional canonical field is never invented.
        one("IF p->>'contractVersion'<>'HFT-R1-P3-MASTER-V1'",
            """IF (p->>'contractVersion' NOT IN ('HFT-R1-P3-MASTER-V1','HFT-R1-P3-ITEM-DESCRIPTION-V2'))
 OR (p->>'contractVersion'='HFT-R1-P3-ITEM-DESCRIPTION-V2' AND
    (p->>'kind'<>'ITEM' OR p->>'operation' NOT IN ('CREATE','EDIT')))""")
        one(" WHEN p->>'kind'='ITEM' THEN ARRAY['uom','controlType']",
            """ WHEN p->>'kind'='ITEM' AND p->>'contractVersion'='HFT-R1-P3-ITEM-DESCRIPTION-V2' THEN ARRAY['uom','controlType','description']
 WHEN p->>'kind'='ITEM' THEN ARRAY['uom','controlType']""")
        one("  v:=p->'values'->>k;",
            """  v:=p->'values'->>k;
  IF k='description' AND v ~ '[[:cntrl:]]'
  THEN RAISE EXCEPTION 'P3_ITEM_DESCRIPTION_INVALID'; END IF;""")
        one("version,active,pg_catalog.jsonb_build_object('uom',uom,'controlType',control_type)",
            """version,active,pg_catalog.jsonb_build_object('uom',uom,'controlType',control_type)
 || CASE WHEN description IS NULL THEN '{}'::jsonb ELSE pg_catalog.jsonb_build_object('description',description) END""")
    if name=="HFT-R1-P3-NONEMPLOYEE-APPLY-NONEXECUTABLE.sql":
        one("""    INSERT INTO hft.item(legal_entity_id,item_code,uom,control_type,active,version)
    VALUES(e,req.record_id,req.proposed_values->>'uom',
     req.proposed_values->>'controlType',false,1);""",
            """    INSERT INTO hft.item(legal_entity_id,item_code,uom,control_type,active,version,description)
    VALUES(e,req.record_id,req.proposed_values->>'uom',
     req.proposed_values->>'controlType',false,1,req.proposed_values->>'description');""")
        one("""    UPDATE hft.item SET uom=req.proposed_values->>'uom',
      control_type=req.proposed_values->>'controlType',version=version+1""",
            """    UPDATE hft.item SET uom=req.proposed_values->>'uom',
      control_type=req.proposed_values->>'controlType',version=version+1,
      description=CASE WHEN req.proposed_values?'description' THEN req.proposed_values->>'description' ELSE description END""")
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
