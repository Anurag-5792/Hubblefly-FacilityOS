#!/usr/bin/env python3
"""HF116 cycle continuation; accepted HF115 RECEIVE is setup, not a new baseline campaign.
Synthetic people, orders, keys and independent signatures in a network-none PG18.7 fixture.
No retained installation or stock approval issuance authority.
"""
import hashlib,hmac,json,secrets,time,uuid
from decimal import Decimal
import hf109_protected_integration_fixture as base

def cycle(q,db,container,root,quote,guarded,owner,call,cmd,keys,available,received_command):
    assert db.startswith("hft_r1_disposable_hf109_")
    assert json.loads(base.run("inspect",container).stdout)[0]["HostConfig"]["NetworkMode"]=="none"
    oid=q("SELECT oid::text FROM pg_database WHERE datname=current_database() AND inet_server_addr() IS NULL;").stdout.strip()
    assert oid.isdigit()
    e,s,w="HF102-HFT","HF102-SITE","HF102-WH"
    maker,checker,approver,inspector,actor,signer=["HF102-"+x+"-SUB" for x in ["BUYER","CHECKER","OWNER","QC","POSTER","SCOPE"]]
    person=lambda sub:sub.removesuffix("-SUB")+"-PERSON"
    sess=lambda sub:"sess-"+sub
    rid=lambda:str(uuid.uuid4())
    enc=lambda v:quote(json.dumps(v,separators=(",",":")))+"::jsonb"
    lp=lambda seq:b"".join(len(x.encode()).to_bytes(4,"big")+x.encode() for x in seq)
    sha=lambda value:hashlib.sha256(value).hexdigest()
    def val(v):
        if v is None:return "NULL"
        if isinstance(v,bool):return "true" if v else "false"
        if isinstance(v,dict):return enc(v)
        return quote(str(v))
    def insert(t,d):return "INSERT INTO "+t+"("+",".join(d)+") VALUES("+",".join(val(v) for v in d.values())+");"
    def tx(sql,user="hft_engineering",check=True,rollback=False,read=False):
        return q("BEGIN ISOLATION LEVEL "+("REPEATABLE READ READ ONLY" if read else "SERIALIZABLE")+"; "+sql+"; "+("ROLLBACK" if rollback else "COMMIT")+";",user=user,check=check)
    def sql_result(out):
        assert out.returncode==0,out.stderr
        return json.loads(out.stdout.strip().splitlines()[-1])
    def one(sql):return q(sql+";").stdout.strip()
    def check_balance(a,n,v):
        assert one("SELECT qty_micro::text||':'||version::text FROM hft.stock_account WHERE id="+quote(a))==str(n)+":"+str(v)
    check_balance(available,5000000,1)
    assert one("SELECT count(*) FROM hft.stock_command WHERE command_id="+quote(received_command))=="1"
    q(guarded("review-candidates/hf116-stock-cycle/10-stock-cycle.NONEXECUTABLE.sql","DO $STOP_HF116$ BEGIN RAISE EXCEPTION 'HF116_STOCK_CYCLE_INSTALLATION_NOT_ADMITTED'; END $STOP_HF116$;","HF116_STOCK_CYCLE_INSTALLATION_NOT_ADMITTED"))
    for table,column in [["employee","employee_id"],["governance_evidence_manifest","manifest_id"],["ops_a2_account_provision_order","order_id"],["ops_a2_independent_scope_v1","order_id"],["approval_human_login","actor_subject"],["approval_human","person_id"],["p0_count_epoch","session_id"],["p0_count_counter_grant","person_id"]]:
        denied=q("BEGIN; SET LOCAL ROLE hft_r1_posting_owner; UPDATE hft."+table+" SET "+column+"="+column+" WHERE false; COMMIT;",check=False)
        assert denied.returncode and "HF116_LOCK_COLUMN_MUTATION_DENIED" in denied.stderr,denied.stderr
        assert one("SELECT has_any_column_privilege('hf109_stock_login','hft."+table+"','UPDATE')")=="f"
    print("HF116_ADDITIVE_DUTY_LOCK_GUARDS=PASS",flush=True)
    # Separate authenticated employee posting person and independent supplemental signer.
    for sub in (actor,signer):
        emp=sub.removesuffix("-SUB")
        q(insert("hft.employee",dict(legal_entity_id=e,employee_id=emp,site_id=s,full_name="Synthetic "+emp,department="QA",designation="Qualification",active=True))+
          "INSERT INTO hft_app_roles.identity_binding VALUES("+",".join(val(x) for x in (sub,e,emp,person(sub),True))+");")
        q("INSERT INTO hft.approval_human(legal_entity_id,person_id,identity_evidence_sha256,verified_by,valid_from,valid_until) VALUES("+",".join(val(x) for x in (e,person(sub),"a"*64,"fixture-only"))+",now()-interval '1 day',now()+interval '1 day');"+
          insert("hft.approval_human_login",dict(legal_entity_id=e,actor_subject=sub,person_id=person(sub)))+
          "INSERT INTO hft.posting_session(session_id,actor_subject,expires_at) VALUES("+val(sess(sub))+","+val(sub)+",now()+interval '1 hour');")
    q("INSERT INTO hft.actor_warehouse_grant(legal_entity_id,site_id,warehouse_id,actor_subject,active,may_post) VALUES("+",".join(val(x) for x in (e,s,w,actor))+",true,true);")
    for kind in ["RECEIVE","ISSUE","RETURN","TRANSFER"]:
        for sub,duty in [(maker,"PREPARER"),(checker,"CHECKER"),(approver,"APPROVER"),(signer,"APPROVER")]+([(inspector,"INSPECTOR")] if kind=="RETURN" else []):
            q("INSERT INTO hft.approval_role_qualification(legal_entity_id,person_id,action_kind,duty,qualified_from,qualified_until,evidence_sha256) VALUES("+",".join(val(x) for x in (e,person(sub),kind,duty))+",now()-interval '1 day',now()+interval '1 day',repeat('d',64)) ON CONFLICT DO NOTHING;")
        if kind!="RECEIVE":
            q("INSERT INTO hft.posting_action_policy VALUES("+",".join(val(x) for x in (e,s,w,kind))+",1,true,true,"+val(kind=="RETURN")+",true,"+val(kind=="RETURN")+",now()-interval '1 day',now()+interval '1 day',repeat('d',64));")
    q("INSERT INTO hft.location(legal_entity_id,warehouse_id,location_id,parent_location_id) VALUES('HF102-HFT','HF102-WH','BIN2','AREA1'); INSERT INTO hft.p0_location_kind(legal_entity_id,warehouse_id,location_id,kind,certified_location_version,certified_by,certified_at) VALUES('HF102-HFT','HF102-WH','BIN2','BIN',1,'FIXTURE',clock_timestamp()); INSERT INTO hft.item_version_catalog(legal_entity_id,item_code,version_code,state,created_by) VALUES('HF102-HFT','PART1','V2','DRAFT','FIXTURE');")
    governance_key,scope_key=secrets.token_bytes(32),secrets.token_bytes(32)
    owner("INSERT INTO hft_secret.governance_evidence_key VALUES('RETURN_INSPECTION',1,decode("+quote(governance_key.hex())+",'hex'),now()-interval '1 day',now()+interval '1 day',NULL); INSERT INTO hft_secret.ops_a2_scope_key_v1 VALUES('ACCOUNT_ZERO',1,decode("+quote(scope_key.hex())+",'hex'),now()-interval '1 day',now()+interval '1 day',NULL)")
    # Exact fixture-only admitted payload/proof transport; same existing R77 NOLOGIN owner.
    # No application login receives direct writer, protected tables or signing keys.
    q("CREATE TABLE hft_qa077.cycle_attempt(id uuid PRIMARY KEY,mode text NOT NULL CHECK(mode IN('POST','READ','COUNT','COUNT_READ')),payload jsonb NOT NULL,proof_sha text NOT NULL,expires_at timestamptz NOT NULL); REVOKE ALL ON hft_qa077.cycle_attempt FROM PUBLIC; GRANT SELECT ON hft_qa077.cycle_attempt TO hft_r77_gateway_owner;")
    gateway="""CREATE FUNCTION hft_qa077.cycle_call(p_id uuid,p jsonb,proof jsonb) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER VOLATILE SET search_path=pg_catalog,pg_temp AS $fn$
DECLARE f hft_qa077.cycle_attempt%ROWTYPE;
BEGIN
 IF current_database()<>DB_PIN OR (SELECT oid::text FROM pg_database WHERE datname=current_database())<>OID_PIN OR inet_server_addr() IS NOT NULL OR current_setting('server_version_num')<>'180007' OR session_user<>'hf109_stock_login' OR pg_has_role(session_user,'hft_r1_posting_owner','MEMBER') OR pg_has_role(session_user,'hft_r77_gateway_owner','MEMBER') THEN RAISE EXCEPTION 'HF116_ISOLATED_GATEWAY_DENIED'; END IF;
 SELECT * INTO f FROM hft_qa077.cycle_attempt WHERE id=p_id AND expires_at>clock_timestamp();
 IF f.id IS NULL OR f.payload IS DISTINCT FROM p OR f.proof_sha IS DISTINCT FROM encode(sha256(convert_to(proof::text,'UTF8')),'hex') THEN RAISE EXCEPTION 'HF116_EXACT_ATTEMPT_DENIED'; END IF;
 IF f.mode IN('POST','COUNT') THEN
  IF current_setting('transaction_isolation')<>'serializable' OR current_setting('transaction_read_only')<>'off' THEN RAISE EXCEPTION 'HF116_SERIALIZABLE_REQUIRED'; END IF;
  IF f.mode='POST' THEN RETURN hft.ops_a2_post_stock_command_v2(p,proof); END IF;
  RETURN hft.p0_append_count_observation_v1(p,proof);
 ELSE
  IF current_setting('transaction_isolation')<>'repeatable read' OR current_setting('transaction_read_only')<>'on' THEN RAISE EXCEPTION 'HF116_READ_ONLY_REQUIRED'; END IF;
  IF f.mode='READ' THEN RETURN hft.ops_a2_read_authoritative_v2(p,proof); END IF;
  RETURN hft.p0_reconcile_count_observation_v1(p,proof);
 END IF;
END $fn$;"""
    q(gateway.replace("DB_PIN",quote(db)).replace("OID_PIN",quote(oid))+"GRANT CREATE ON SCHEMA hft_qa077 TO hft_r77_gateway_owner; ALTER FUNCTION hft_qa077.cycle_call(uuid,jsonb,jsonb) OWNER TO hft_r77_gateway_owner; REVOKE CREATE ON SCHEMA hft_qa077 FROM hft_r77_gateway_owner; REVOKE ALL ON FUNCTION hft_qa077.cycle_call(uuid,jsonb,jsonb) FROM PUBLIC; GRANT EXECUTE ON FUNCTION hft_qa077.cycle_call(uuid,jsonb,jsonb) TO hf109_stock_login;")
    owner("GRANT EXECUTE ON FUNCTION hft.ops_a2_read_authoritative_v2(jsonb,jsonb),hft.p0_append_count_observation_v1(jsonb,jsonb),hft.p0_reconcile_count_observation_v1(jsonb,jsonb) TO hft_r77_gateway_owner; GRANT EXECUTE ON FUNCTION hft.ops_a2_provision_zero_account_v2(uuid) TO hf115_issuer")
    q("GRANT INSERT ON hft.governance_evidence_manifest TO hf115_issuer;")
    for fn in ["ops_a2_post_stock_command_v2(jsonb,jsonb)","ops_a2_read_authoritative_v2(jsonb,jsonb)","p0_append_count_observation_v1(jsonb,jsonb)","ops_a2_provision_zero_account_v2(uuid)"]:
        assert one("SELECT has_function_privilege('hf109_stock_login',"+quote("hft."+fn)+",'EXECUTE')")=="f"
    def attempt(mode,p,pr,denied=None,rollback=False):
        fixture=rid()
        digest=one("SELECT encode(sha256(convert_to("+enc(pr)+"::text,'UTF8')),'hex')")
        q("INSERT INTO hft_qa077.cycle_attempt VALUES("+val(fixture)+","+val(mode)+","+enc(p)+","+val(digest)+",now()+interval '2 minutes');")
        out=tx("SELECT hft_qa077.cycle_call("+val(fixture)+","+enc(p)+","+enc(pr)+")",user="hf109_stock_login",check=False,rollback=rollback,read=mode in ["READ","COUNT_READ"])
        if denied:
            assert out.returncode and denied in out.stderr,(denied,out.stderr)
            return
        return sql_result(out)
    def proof(domain,d,key,who=actor):
        now=int(time.time());out=dict(proofVersion=domain,actorSubject=who,sessionId=sess(who),payloadSha256=d,issuedAt=str(now),expiresAt=str(now+35),nonce=secrets.token_hex(24),keyVersion="1")
        out["macSha256"]=hmac.new(key,lp(out.values()),hashlib.sha256).hexdigest();return out
    def generation():return one("SELECT generation FROM hft.posting_policy_epoch WHERE legal_entity_id="+val(e)+" AND site_id="+val(s)+" AND warehouse_id="+val(w))
    tables=["stock_account","stock_command","stock_entry","stock_command_seal","ops_a2_command_envelope","stock_command_outcome","audit_outbox","audit_delivery","posting_invocation_nonce","posting_fragment","employee_custody","custody_ack_pending","serial_registry","grn","grn_line","grn_partial_receipt","supplier_invoice_line","material_issue","material_issue_line","material_return","material_return_line","ops_a2_transfer_document","ops_a2_transfer_counter_link","protected_stock_approval","protected_approval_decision","ops_a2_source_binding","return_inspection_attestation","governance_evidence_manifest","ops_a2_account_provision_receipt","p0_count_epoch","p0_count_snapshot","p0_count_observation","p0_count_proof_nonce","p0_count_audit"]
    def snapshot(ts=tables):
        parts=["(SELECT coalesce(jsonb_agg(to_jsonb(t) ORDER BY to_jsonb(t)::text),'[]'::jsonb) FROM hft."+t+" t)" for t in ts]
        return one("SELECT encode(sha256(convert_to(jsonb_build_array("+",".join(parts)+")::text,'UTF8')),'hex')")
    def reject(p,pr,reason):
        before=snapshot();attempt("POST",p,pr,denied=reason)
        assert snapshot()==before,"rejected attempt changed canonical rows"
    def rev(table,doc):return one("SELECT authorization_revision FROM hft."+table+" WHERE id="+val(doc))
    def newpayload(kind,doc,key,qty,src,dst,srcver,dstver,revision,approval_rev=1,emp="",orig="",evidence="",sourceleaf="BIN1",destleaf="BIN1"):
        cid=rid()
        return dict(contractVersion="HFT-R1-OPS-A-P2-VERSIONED-POST-V2-PROPOSED",commandId=cid,idempotencyKey=cid,kind=kind,legalEntityId=e,siteId=s,warehouseId=w,itemCode="PART1",productVersion="V1",controlType="NONE",serialNo="",batchNo="",sourceLeafId=sourceleaf,destinationLeafId=destleaf,sourceAccountId=src,destinationAccountId=dst,sourceAccountBeforeVersion=str(srcver),destinationAccountBeforeVersion=str(dstver),employeeId=emp,originalIssueId=orig,sourceDocumentId=doc,sourceActionKey=key,fragmentId="" if kind=="RECEIVE" else key,quantityMicro=str(qty),sourceRevision=str(revision),approvalId="HF116-"+rid(),approvalRevision=str(approval_rev),policyGeneration=generation(),approvedPayloadSha256=sha(lp([kind,doc,key,str(qty),src,dst,str(revision)])),approvedBy=approver,actorSubject=actor,inspectedCondition="GOOD",inspectionEvidenceId=evidence)
    def pd(p):
        d=sha(lp(p.values()))
        assert owner("SELECT hft.ops_a_payload_digest_v2("+enc(p)+")")==d
        return d
    def make_approval(p):
        d=pd(p);kind=p["kind"]; aid=p["approvalId"];revn=int(p["approvalRevision"])
        a=dict(legal_entity_id=e,approval_id=aid,approval_revision=revn,approved=True,kind=kind,document_id=p["sourceDocumentId"],source_action_key=p["sourceActionKey"],fragment_id=p["fragmentId"],document_revision=p["sourceRevision"],site_id=s,warehouse_id=w,item_code="PART1",location_id=p["destinationLeafId"] if kind=="RECEIVE" else p["sourceLeafId"],batch_no="",serial_no="",employee_id=p["employeeId"],original_issue_id=p["originalIssueId"],quantity_micro=p["quantityMicro"],actor_subject=actor,approver_subject=approver,prepared_by=maker,checked_by=checker,policy_generation=p["policyGeneration"],condition="GOOD",inspection_evidence_id=p["inspectionEvidenceId"],payload_sha256=d,approved_scope_sha256=p["approvedPayloadSha256"],policy_revision=1)
        evidence=sha(lp(["synthetic independent decision",aid,str(revn),d]))
        dec=dict(legal_entity_id=e,approval_id=aid,approval_revision=revn,policy_revision=1,source_revision=p["sourceRevision"],payload_sha256=d,prepared_subject=maker,prepared_session_id=sess(maker),checked_subject=checker,checked_session_id=sess(checker),approver_subject=approver,approver_session_id=sess(approver),inspector_subject=inspector if kind=="RETURN" else None,inspector_session_id=sess(inspector) if kind=="RETURN" else None,inspection_evidence_id=p["inspectionEvidenceId"],decision_evidence_sha256=evidence)
        extra=""
        if kind=="RETURN":
            now=int(time.time());mid=rid();evsha=sha(lp(["synthetic QC inspection",p["inspectionEvidenceId"]]))
            m=dict(purpose="RETURN_INSPECTION",legalEntityId=e,siteId=s,warehouseId=w,sourceDocumentId=p["sourceDocumentId"],sourceActionKey=p["sourceActionKey"],sourceRevision=p["sourceRevision"],approvalId=aid,approvalRevision=p["approvalRevision"],payloadSha256=d,commandId=p["commandId"],employeeId=p["employeeId"],itemCode="PART1",locationId=p["sourceLeafId"],batchNo="",serialNo="",condition="GOOD",quantityMicro=p["quantityMicro"],evidenceId=p["inspectionEvidenceId"],evidenceSha256=evsha,decisionSha256=evidence,actorSubject=inspector,sessionId=sess(inspector),personId=person(inspector),recipientKind="",counterpartySubject="",counterpartySessionId="",policyRevision="1",holdId="",holdPurpose="",holdGeneration="",scopeGenerationSha256="",occurredAt=str(now),issuedAt=str(now),expiresAt=str(now+55),nonce=secrets.token_hex(24),keyVersion="1")
            mac=hmac.new(governance_key,lp(["HFT-R1-P2-GOV-EVIDENCE-V1",*m.values()]),hashlib.sha256).hexdigest()
            tx(insert("hft.governance_evidence_manifest",dict(manifest_id=mid,purpose=m["purpose"],key_version=1,nonce=m["nonce"],payload=m,mac_sha256=mac)),user="hf115_issuer")
            att=dict(legal_entity_id=e,return_document_id=p["sourceDocumentId"],evidence_id=p["inspectionEvidenceId"],approval_id=aid,approval_revision=revn,inspector_subject=inspector,inspector_session_id=sess(inspector),evidence_sha256=evsha,manifest_id=mid)
            extra=insert("hft.return_inspection_attestation",att).replace(") VALUES(",",inspected_at) VALUES(",1).replace(");",",to_timestamp("+str(now)+"));")
        approve=insert("hft.protected_stock_approval",a).replace(") VALUES(",",valid_from,valid_until) VALUES(",1).replace(");",",now()-interval '1 minute',now()+interval '10 minutes');")
        tx(approve+insert("hft.protected_approval_decision",dec)+extra)
        return evidence
    def raw(p,**extra):
        k={"RECEIVE":"IN","ISSUE":"OUT","RETURN":"RETURN","TRANSFER":"TRANSFER"}[p["kind"]]
        common=dict(contractVersion="HFT-R1-STORES-P0-PREPARE-V1",requestId=p["commandId"],kind=k,legalEntityId=e,siteId=s,warehouseId=w,itemCode="PART1",productVersion="V1",controlType="NONE",quantity=str(Decimal(p["quantityMicro"])/Decimal(1000000)),uom="mL",serialNo="",batchNo="")
        if k=="OUT":common.update(leafLocationId=p["sourceLeafId"],employeeId=p["employeeId"],workOrderId="",issueDocumentId=p["sourceDocumentId"].upper(),fragmentId=p["sourceActionKey"],purpose="Synthetic material issue")
        elif k=="RETURN":common.update(contractVersion="HFT-R1-OPS-A2-RETURN-PREPARE-V1",leafLocationId=p["destinationLeafId"],employeeId=p["employeeId"],returnDocumentId=p["sourceDocumentId"].upper(),returnLineKey=p["sourceActionKey"],originalIssueId=p["originalIssueId"],inspectionEvidenceId=p["inspectionEvidenceId"],inspectedCondition="GOOD")
        elif k=="TRANSFER":common.update(sourceLeafId=p["sourceLeafId"],destinationLeafId=p["destinationLeafId"],transferDocumentId=p["sourceDocumentId"].upper(),reason="Synthetic movement")
        common.update(extra);return common
    def bind(p,p0=None):
        p0=p0 or raw(p)
        ret=p["kind"]=="RETURN"
        d=owner("SELECT hft."+("ops_a2_return_payload_sha256_v1" if ret else "p0_stores_payload_sha256_v1")+"("+enc(p0)+")")
        pr=proof("HFT-R1-OPS-A2-RETURN-HMAC-V1" if ret else "HFT-R1-P0-STORES-HMAC-V1",d,keys[0])
        out=tx("SELECT hft.ops_a2_issue_source_binding_v2("+enc(p0)+","+enc(pr)+","+enc(p)+")",user="hf115_issuer")
        assert out.stdout.strip()==p["commandId"]
    def provision(p,evidence,kind="CUSTODY",custodian=""):
        oid2=rid(); at=int(time.time())
        leaf=p["sourceLeafId"] if p["kind"]!="RECEIVE" else p["destinationLeafId"]
        o=dict(order_id=oid2,account_id=p["destinationAccountId"],legal_entity_id=e,site_id=s,warehouse_id=w,item_code="PART1",product_version_code="V1",leaf_location_id=leaf,account_kind=kind,condition="GOOD",serial_no="",batch_no="",custodian_employee_id=custodian,action_kind=p["kind"],source_document_id=p["sourceDocumentId"],source_revision=p["sourceRevision"],approval_id=p["approvalId"],approval_revision=p["approvalRevision"],policy_generation=p["policyGeneration"],prepared_subject=maker,prepared_session_id=sess(maker),checked_subject=checker,checked_session_id=sess(checker),approved_subject=approver,approved_session_id=sess(approver),decision_evidence_sha256=evidence,status="AUTHORIZED")
        q(insert("hft.ops_a2_account_provision_order",o).replace(") VALUES(",",approved_at) VALUES(",1).replace(");",",to_timestamp("+str(at)+"));"))
        scope=dict(contract="HFT-OPS-A2-ACCOUNT-ZERO-SCOPE-067-V1",orderId=oid2,accountId=o["account_id"],legalEntityId=e,siteId=s,warehouseId=w,itemCode="PART1",productVersion="V1",leaf=leaf,accountKind=kind,condition="GOOD",serialNo="",batchNo="",controlType="NONE",custodianEmployeeId=custodian,actionKind=p["kind"],sourceDocumentId=p["sourceDocumentId"],sourceRevision=int(p["sourceRevision"]),approvalId=p["approvalId"],approvalRevision=int(p["approvalRevision"]),approvedPayloadSha256=pd(p),approvedScopeSha256=p["approvedPayloadSha256"],decisionSha256=evidence,policyRevision=1,policyGeneration=int(p["policyGeneration"]),makerPerson=person(maker),checkerPerson=person(checker),approverPerson=person(approver),approvedAt=at)
        text=one("SELECT "+enc(scope)+"::text")
        digest=sha(text.encode());nonce=secrets.token_hex(24);now=int(time.time())
        mac=hmac.new(scope_key,lp(["HFT-OPS-A2-ORIGINAL-SCOPE-HMAC-V1","ACCOUNT_ZERO",oid2,e,p["approvalId"],p["approvalRevision"],text,digest,evidence,signer,sess(signer),person(signer),"1",nonce,str(now),str(now+120)]),hashlib.sha256).hexdigest()
        q(insert("hft.ops_a2_independent_scope_v1",dict(purpose="ACCOUNT_ZERO",order_id=oid2,legal_entity_id=e,approval_id=p["approvalId"],approval_revision=p["approvalRevision"],approved_scope=scope,scope_sha256=digest,original_decision_sha256=evidence,signer_subject=signer,signer_session_id=sess(signer),signer_person_id=person(signer),key_version=1,nonce=nonce,issued_epoch=now,expires_epoch=now+120,mac_sha256=mac)))
        before=one("SELECT count(*) FROM hft.stock_entry")
        out=tx("SELECT hft.ops_a2_provision_zero_account_v2("+val(oid2)+")",user="hf115_issuer")
        assert out.stdout.strip()==o["account_id"]
        check_balance(o["account_id"],0,0)
        assert one("SELECT count(*) FROM hft.stock_entry")==before
        assert one("SELECT count(*) FROM hft.ops_a2_account_provision_receipt WHERE order_id="+val(oid2))=="1"
        denial=tx("SELECT hft.ops_a2_provision_zero_account_v2("+val(oid2)+")",user="hf115_issuer",check=False)
        assert denial.returncode and "OPS_A2_ACCOUNT_ORDER_ABSENT_OR_CONSUMED" in denial.stderr,denial.stderr
        print("HF116_GOVERNED_ZERO_ACCOUNT=PASS "+kind,flush=True)
    def posted(p,pr,rollback=False):
        result=attempt("POST",p,pr,rollback=rollback)
        assert result["state"]=="POSTED_PENDING_READBACK" and result["commandId"]==p["commandId"]
        return result
    def signed(p):return proof("HFT-R1-OPS-A-P2-HMAC-V2-PROPOSED",pd(p),keys[1])
    def positive_rollback(p,pr):
        before=snapshot();posted(p,pr,rollback=True);assert snapshot()==before
    def parent_and_revision(table,header,doc,parent,pk,key,version_col,counter):
        before=snapshot()
        denied=q("UPDATE hft."+table+" SET "+pk+"="+val(parent)+" WHERE "+pk+"="+val(doc)+" AND source_action_key="+val(key)+";",check=False)
        assert denied.returncode and "HF108_LINE_PARENT_IMMUTABLE" in denied.stderr,denied.stderr
        assert snapshot()==before
        original=rev(header,doc)
        clause=" WHERE "+pk+"="+val(doc)+" AND source_action_key="+val(key)
        result=tx("UPDATE hft."+table+" SET "+counter+"="+counter+"+1"+clause+"; SELECT authorization_revision FROM hft."+header+" WHERE id="+val(doc),rollback=True)
        assert result.stdout.strip()==original and snapshot()==before
        result=tx("UPDATE hft."+table+" SET "+version_col+"='V2'"+clause+"; SELECT authorization_revision FROM hft."+header+" WHERE id="+val(doc),rollback=True)
        assert int(result.stdout.strip())==int(original)+1 and snapshot()==before
        return clause
    emp="HF102-QC"
    def issue_doc(qty):
        doc=rid();key="ISS-"+rid()
        q(insert("hft.material_issue",dict(id=doc,legal_entity_id=e,warehouse_id=w,employee_id=emp,purpose="Synthetic material issue",status="AUTHORIZED",prepared_by=maker,checked_by=checker,approved_by=approver)))
        q(insert("hft.material_issue_line",dict(issue_id=doc,legal_entity_id=e,warehouse_id=w,source_action_key=key,item_code="PART1",location_id="BIN1",authorized_micro=qty,ops_a2_product_version_code="V1")))
        return doc,key
    issue_id,issue_key=issue_doc(2000000);other,_=issue_doc(1000000)
    clause=parent_and_revision("material_issue_line","material_issue",issue_id,other,"issue_id",issue_key,"ops_a2_product_version_code","issued_micro")
    custody=rid()
    stale=newpayload("ISSUE",issue_id,issue_key,2000000,available,custody,1,0,rev("material_issue",issue_id),emp=emp,destleaf="")
    evidence=make_approval(stale);provision(stale,evidence,custodian=emp);bind(stale)
    old=signed(stale);positive_rollback(stale,old)
    q("UPDATE hft.material_issue_line SET ops_a2_product_version_code='V2'"+clause+";")
    reject(stale,old,"OPS_A2_V2_SOURCE_REVISION_OR_CEILING_CHANGED")
    q("UPDATE hft.material_issue_line SET ops_a2_product_version_code='V1'"+clause+";")
    assert int(rev("material_issue",issue_id))==int(stale["sourceRevision"])+2
    reject(stale,old,"OPS_A2_V2_SOURCE_REVISION_OR_CEILING_CHANGED")
    print("HF116_STALE_ISSUE_CHANGE_RESTORE_AND_PARENT=PASS",flush=True)
    # Correctly signed independent source above available quantity: writer must reject.
    big_id,big_key=issue_doc(6000000)
    big=newpayload("ISSUE",big_id,big_key,6000000,available,custody,1,0,rev("material_issue",big_id),emp=emp,destleaf="")
    make_approval(big);bind(big);reject(big,signed(big),"OPS_A2_SOURCE_ACCOUNT_SCOPE_BALANCE_OR_VERSION_INVALID")
    fresh=newpayload("ISSUE",issue_id,issue_key,2000000,available,custody,1,0,rev("material_issue",issue_id),approval_rev=2,emp=emp,destleaf="")
    make_approval(fresh);bind(fresh);good=signed(fresh)
    wrong={**fresh,"warehouseId":"OTHER-WH"};reject(wrong,signed(wrong),"OPS_A2_V2_SIGNED_SOURCE_BINDING_STALE_OR_FORGED")
    posted(fresh,good);check_balance(available,3000000,2);check_balance(custody,2000000,1)
    assert one("SELECT issued_micro FROM hft.material_issue_line WHERE issue_id="+val(issue_id))=="2000000"
    reject(fresh,good,"duplicate key")
    print("HF116_PROTECTED_ISSUE=PASS; available 3.000000 custody 2.000000; replay, wrong scope, insufficient stock leave exact row digests unchanged",flush=True)
    def return_doc(qty):
        doc=rid();key="RET-"+rid();ev="QC-"+rid()
        q(insert("hft.material_return",dict(id=doc,issue_id=issue_id,condition="GOOD",accepted_by=approver,status="AUTHORIZED",evidence_reference=ev,legal_entity_id=e,warehouse_id=w,prepared_by=maker,checked_by=checker)))
        q(insert("hft.material_return_line",dict(return_id=doc,legal_entity_id=e,warehouse_id=w,source_action_key=key,original_issue_command_id=fresh["commandId"],item_code="PART1",location_id="BIN1",authorized_micro=qty,ops_a2_product_version_code="V1")))
        return doc,key,ev
    ret_id,ret_key,ev=return_doc(1000000);other_ret,_,_=return_doc(1000000)
    clause=parent_and_revision("material_return_line","material_return",ret_id,other_ret,"return_id",ret_key,"ops_a2_product_version_code","returned_micro")
    stale=newpayload("RETURN",ret_id,ret_key,1000000,custody,available,1,2,rev("material_return",ret_id),emp=emp,orig=fresh["commandId"],evidence=ev)
    make_approval(stale);bind(stale);old=signed(stale);positive_rollback(stale,old)
    q("UPDATE hft.material_return_line SET ops_a2_product_version_code='V2'"+clause+";")
    reject(stale,old,"OPS_A2_V2_SOURCE_REVISION_OR_CEILING_CHANGED")
    q("UPDATE hft.material_return_line SET ops_a2_product_version_code='V1'"+clause+";")
    assert int(rev("material_return",ret_id))==int(stale["sourceRevision"])+2
    reject(stale,old,"OPS_A2_V2_SOURCE_REVISION_OR_CEILING_CHANGED")
    print("HF116_STALE_RETURN_CHANGE_RESTORE_AND_PARENT=PASS",flush=True)
    ev="QC-"+rid();q("UPDATE hft.material_return SET evidence_reference="+val(ev)+" WHERE id="+val(ret_id)+";")
    returned=newpayload("RETURN",ret_id,ret_key,1000000,custody,available,1,2,rev("material_return",ret_id),approval_rev=2,emp=emp,orig=fresh["commandId"],evidence=ev)
    make_approval(returned);bind(returned);pr=signed(returned);posted(returned,pr)
    check_balance(available,4000000,3);check_balance(custody,1000000,2)
    assert one("SELECT returned_micro FROM hft.employee_custody cu JOIN hft.stock_command c ON c.id=cu.issue_command_id WHERE c.command_id="+val(fresh["commandId"]))=="1000000"
    reject(returned,pr,"duplicate key")
    print("HF116_PROTECTED_RETURN=PASS; actual original issue lineage, available 4.000000 custody 1.000000; independent signed inspection, replay denied",flush=True)
    # Independent second physical receipt, needed to prove stale RECEIVE after
    # governed destination correction/restore and provide real BIN2 inventory.
    inv=call(cmd("SUBMIT_INVOICE",supplierId="SUP1",invoiceNumber="INV-FIX116",invoiceDate="2026-11-01",lines=[dict(itemCode="PART1",productVersion="V1",uom="mL",quantity="1")]),actor="BUYER")
    call(cmd("VERIFY_INVOICE",invoiceId=inv["invoiceId"],confirm=True))
    line=call(dict(action="READ_INVOICE_ADMISSION",invoiceId=inv["invoiceId"]))["lines"][0]
    grn=call(cmd("CREATE_GRN",invoiceId=inv["invoiceId"],physicalReceiptId="FIX116-DELIVERY",lines=[dict(invoiceLineId=line["invoiceLineId"],productVersion="V1",quantity="1")]),actor="BUYER")
    obs=call(cmd("INSPECT_FRAGMENT",grnId=grn["grnId"],lineNo=1,fragmentKey="F2",quantity="1",batchNo="",serialNo="",result="PASS",evidenceReference="QC-FIX116"),actor="QC")
    step=dict(fragmentId=obs["fragmentId"],expectedInspectionId=obs["inspectionId"],confirm=True)
    call(cmd("CHECK_FRAGMENT",**step),actor="CHECKER");call(cmd("RELEASE_FRAGMENT",**step),actor="OWNER")
    req=cmd("ISSUE_RECEIPT_SOURCE",grnId=grn["grnId"],confirm=True,fragments=[dict(fragmentId=obs["fragmentId"],expectedInspectionId=obs["inspectionId"],leafLocationId="BIN2")])
    source=call(req);rec=source["receipts"][0];bin2=rid()
    stale=newpayload("RECEIVE",grn["grnId"],rec["sourceActionKey"],1000000,"",bin2,"",0,source["sourceRevision"],evidence=rec["request"]["qcEvidenceId"],sourceleaf="",destleaf="BIN2")
    evidence=make_approval(stale);provision(stale,evidence,kind="AVAILABLE");bind(stale,{**rec["request"],"requestId":stale["commandId"]})
    old=signed(stale);positive_rollback(stale,old)
    for leaf in ["BIN1","BIN2"]:
        proposal=call(cmd("PROPOSE_RECEIPT_CORRECTION",receiptId=rec["receiptId"],expectedSourceRevision=source["sourceRevision"],destinationLeafId=leaf),actor="CHECKER")
        call(cmd("APPROVE_RECEIPT_CORRECTION",proposalId=proposal["proposalId"],confirm=True))
        source=call(dict(action="READ_RECEIPT_SOURCE",requestId=req["requestId"]))
        reject(stale,old,"OPS_A2_R77_GRN_HEADER_NOT_AUTHORIZED")
    assert int(source["sourceRevision"])==int(stale["sourceRevision"])+2
    rec=source["receipts"][0]
    again=newpayload("RECEIVE",grn["grnId"],rec["sourceActionKey"],1000000,"",bin2,"",0,source["sourceRevision"],approval_rev=2,evidence=rec["request"]["qcEvidenceId"],sourceleaf="",destleaf="BIN2")
    make_approval(again);bind(again,{**rec["request"],"requestId":again["commandId"]});posted(again,signed(again));check_balance(bin2,1000000,1)
    print("HF116_STALE_RECEIVE_GOVERNED_DESTINATION_CHANGE_RESTORE=PASS; fresh approval posts exact receipt",flush=True)
    # Existing typed transfer document with independently distinct persons.
    # Original transfer document issuance remains separate from writer qualification.
    transfer_id=rid();key="MOVE-"+rid()
    moved=newpayload("TRANSFER",transfer_id,key,1500000,available,bin2,3,1,1,destleaf="BIN2")
    decision_sha=sha(lp(["synthetic independent decision",moved["approvalId"],"1",pd(moved)]))
    t=dict(id=transfer_id,legal_entity_id=e,site_id=s,warehouse_id=w,item_code="PART1",product_version_code="V1",source_leaf="BIN1",destination_leaf="BIN2",batch_no="",serial_no="",authorized_micro=1500000,moved_micro=0,revision=1,status="AUTHORIZED",prepared_by=maker,checked_by=checker,approved_by=approver,approval_evidence_sha256=decision_sha)
    q(insert("hft.ops_a2_transfer_document",t).replace(") VALUES(",",approved_at) VALUES(",1).replace(");",",now());"))
    assert make_approval(moved)==decision_sha
    bind(moved);pr=signed(moved);posted(moved,pr)
    check_balance(available,2500000,4);check_balance(bin2,2500000,2);check_balance(custody,1000000,2)
    assert one("SELECT moved_micro::text||':'||status FROM hft.ops_a2_transfer_document WHERE id="+val(transfer_id))=="1500000:MOVED"
    assert one("SELECT count(*) FROM hft.ops_a2_transfer_counter_link WHERE transfer_document_id="+val(transfer_id))=="1"
    reject(moved,pr,"duplicate key")
    print("HF116_PROTECTED_TRANSFER=PASS; BIN1 2.500000 BIN2 2.500000; custody unchanged",flush=True)
    def read(intent,employee="",leaf=""):
        payload=dict(contractVersion="HFT-R1-P0-READ-V1",intent=intent,legalEntityId=e,siteId=s,warehouseId=w,itemCode="PART1",productVersion="V1",leafLocationId=leaf,employeeId=employee,cursor="",limit="100")
        out=attempt("READ",payload,proof("HFT-R1-P0-STORES-READ-HMAC-V1",sha(lp(payload.values())),keys[0]))
        assert out["state"]=="AUTHORITATIVE_VERSIONED_READ" and out["auditVerified"] is True and out["nextCursor"]==""
        return out["rows"]
    balances=read("BALANCES")
    assert len(balances)==3
    assert {x["accountKind"]+":"+x["leafLocationId"]:Decimal(x["quantity"]) for x in balances}=={"AVAILABLE:BIN1":Decimal("2.5"),"AVAILABLE:BIN2":Decimal("2.5"),"CUSTODY:BIN1":Decimal("1")}
    movements=read("MOVEMENTS");assert len(movements)==10 and sum(Decimal(x["quantity"]) for x in movements)==0
    held=read("CUSTODY",employee=emp);assert len(held)==1 and held[0]["originalIssueId"]==fresh["commandId"] and Decimal(held[0]["quantity"])==1 and held[0]["humanAcknowledgement"]=="ACK_PENDING"
    print("HF116_SIGNED_LEDGER_BALANCE_MOVEMENT_CUSTODY_READBACK=PASS; 3 balances 10 legs 1 typed outstanding issue",flush=True)
    # Explicit synthetic independent snapshot admission of actual warehouse
    # physical AVAILABLE accounts. Employee-held custody remains separate.
    count_session="COUNT-"+rid();epoch="EPOCH-"+rid()
    q("INSERT INTO hft.p0_count_epoch VALUES("+",".join(val(x) for x in (count_session,e,s,w,epoch,"OPEN",True,sha(lp(["physical available snapshot",count_session,available,bin2])),"f"*64,maker,checker))+",now());")
    q("INSERT INTO hft.p0_count_snapshot(session_id,legal_entity_id,site_id,warehouse_id,leaf_location_id,location_path,item_code,product_version,batch_no,serial_no,condition,bucket,reference_micro,snapshot_account_version) SELECT "+val(count_session)+",legal_entity_id,site_id,warehouse_id,location_key,warehouse_id||'/AREA1/'||location_key,item_code,product_version_code,batch_key,serial_key,condition,'LOOSE',qty_micro,version FROM hft.stock_account WHERE account_kind='AVAILABLE';")
    q("INSERT INTO hft.p0_count_counter_grant(legal_entity_id,site_id,warehouse_id,person_id,qualified_by,evidence_sha256,qualified_from,qualified_until) VALUES("+",".join(val(x) for x in (e,s,w,person(actor),person(approver),"f"*64))+",now()-interval '1 day',now()+interval '1 day');")
    stock_tables=[t for t in tables if not t.startswith("p0_count_")]
    before=snapshot(stock_tables)
    for leaf,qty,variance in [("BIN1","2.5","0"),("BIN2","2","-0.5")]:
        p=dict(contractVersion="HFT-R1-STORES-P0-PREPARE-V1",requestId=rid(),kind="COUNT",legalEntityId=e,siteId=s,warehouseId=w,itemCode="PART1",productVersion="V1",controlType="NONE",quantity=qty,uom="mL",serialNo="",batchNo="",leafLocationId=leaf,sessionId=count_session,stockEpoch=epoch,lineId="LINE-"+leaf,condition="GOOD",inventoryState="LOOSE",evidenceId="EVID-"+leaf)
        pr=proof("HFT-R1-P0-STORES-HMAC-V1",owner("SELECT hft.p0_stores_payload_sha256_v1("+enc(p)+")"),keys[0])
        result=attempt("COUNT",p,pr);assert result["state"]=="COUNT_OBSERVATION_COMMITTED" and Decimal(result["variance"])==Decimal(variance) and result["stockChanged"] is False
        assert attempt("COUNT_READ",p,pr)=={"state":"COMMITTED_VERIFIED","result":result}
        snap=snapshot();attempt("COUNT",p,pr,denied="duplicate key");assert snapshot()==snap
    assert snapshot(stock_tables)==before
    assert one("SELECT count(*) FROM hft.p0_count_observation")=="2" and one("SELECT count(*) FROM hft.p0_count_proof_nonce")=="2" and one("SELECT count(*) FROM hft.p0_count_audit")=="2"
    assert one("SELECT sum(variance_micro) FROM hft.p0_count_observation")=="-500000"
    print("HF116_PROTECTED_COUNT_RECONCILE=PASS; two immutable observations/nonces/audits; -0.500000 variance, original stock unchanged; no variance posting",flush=True)
    assert one("SELECT count(*) FROM hft.stock_command")=="5" and one("SELECT count(*) FROM hft.stock_entry")=="10"
    assert one("SELECT count(*) FROM hft.stock_command_seal")=="5" and one("SELECT count(*) FROM hft.audit_outbox")=="5"
    print("HF116_CANONICAL_CYCLE=PASS",flush=True)

if __name__=="__main__":base.main(receive=True,receive_continuation=cycle)
