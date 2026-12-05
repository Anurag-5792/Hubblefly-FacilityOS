#!/usr/bin/env python3
"""HF115: original canonical invoice/GRN/QC -> protected RECEIVE.
Only the existing HF109 network-none disposable harness can invoke exercise.
All people, approvals, keys and zero-account identities below are synthetic.
The R77 fixture admission is intentionally not production authority.
"""
import hashlib,hmac,json,secrets,time,uuid
from decimal import Decimal
import hf109_protected_integration_fixture as base

def exercise(q,db,container,root,quote,continuation=None):
    assert db.startswith("hft_r1_disposable_hf109_")
    assert json.loads(base.run("inspect",container).stdout)[0]["HostConfig"]["NetworkMode"]=="none"
    oid=q("SELECT oid::text FROM pg_database WHERE datname=current_database();").stdout.strip()
    def guarded(path,stop,code,blob=None):
        raw=(root/path).read_bytes()
        if blob:assert hashlib.sha1(b"blob "+str(len(raw)).encode()+b"\0"+raw).hexdigest()==blob
        src=raw.decode()
        assert src.count(stop)==1
        refused=q(src,check=False)
        assert refused.returncode and code in refused.stderr,refused.stderr
        guard="DO $hf111_fixture$ BEGIN IF current_database()<>"+quote(db)+" OR (SELECT oid::text FROM pg_database WHERE datname=current_database())<>"+quote(oid)+" OR session_user<>'hft_engineering' OR inet_server_addr() IS NOT NULL THEN RAISE EXCEPTION 'HF111_ISOLATED_FIXTURE_REQUIRED'; END IF; END $hf111_fixture$;"
        return src.replace(stop,guard)
    role=guarded("db/security/HFT-R1-APP-ROLE-ASSIGNMENT-NONEXECUTABLE.sql","DO $STOP_APP_ROLE_ASSIGNMENT$ BEGIN\n RAISE EXCEPTION 'HFT_APP_ROLE_BACKEND_INSTALLATION_NOT_ADMITTED';\nEND $STOP_APP_ROLE_ASSIGNMENT$;","HFT_APP_ROLE_BACKEND_INSTALLATION_NOT_ADMITTED","f4376b476aac5da377a5ab8b23b51e884d491622")
    q(role)
    login=guarded("review-candidates/hf101-employee-login/10-employee-login.NONEXECUTABLE.sql","DO $STOP_HF101$ BEGIN\n RAISE EXCEPTION 'HF101_EMPLOYEE_LOGIN_INSTALLATION_NOT_ADMITTED';\nEND $STOP_HF101$;","HF101_EMPLOYEE_LOGIN_INSTALLATION_NOT_ADMITTED","ab8736d2e6fb2fbef24efe43b1af8158f63d43e2")
    # Separate original owner, no changes to accepted native function bodies.
    q("GRANT USAGE ON SCHEMA hft,hft_app_roles TO hft_r1_employee_login_owner; GRANT SELECT ON hft.employee,hft.legal_entity,hft.site,hft.warehouse,hft_app_roles.identity_binding,hft_app_roles.scope_lock,hft_app_roles.assignment TO hft_r1_employee_login_owner; GRANT REFERENCES ON hft_app_roles.identity_binding TO hft_r1_employee_login_owner; GRANT CREATE ON DATABASE "+db+" TO hft_r1_employee_login_owner;")
    # Run guarded derivative as engineering, then transfer objects exactly to
    # the dedicated owner (no fixture-only mutation of accepted bodies).
    q(login)
    q("ALTER SCHEMA hft_employee_login OWNER TO hft_r1_employee_login_owner; ALTER TABLE hft_employee_login.employee_login_registration OWNER TO hft_r1_employee_login_owner; ALTER TABLE hft_employee_login.employee_login_event OWNER TO hft_r1_employee_login_owner;")
    q("""DO $owners$ DECLARE f record; BEGIN FOR f IN SELECT p.oid::regprocedure AS proc FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='hft_employee_login' LOOP EXECUTE 'ALTER FUNCTION '||f.proc||' OWNER TO hft_r1_employee_login_owner'; END LOOP; END $owners$;""")
    q("REVOKE CREATE ON DATABASE "+db+" FROM hft_r1_employee_login_owner;")
    q("""GRANT USAGE ON SCHEMA hft_employee_login TO hft_r1_employee_login_np_login;
GRANT EXECUTE ON FUNCTION hft_employee_login.employee_email_register_v1(text,text,text,bigint,text,text,text,bigint,bigint,text,text),hft_employee_login.employee_google_claim_v1(text,text),hft_employee_login.employee_login_context_v1(text,text,text,text,bigint,bigint) TO hft_r1_employee_login_np_login;""")

    q("GRANT CREATE ON DATABASE "+db+" TO hft_r1_grn_workflow_owner;")
    q("""GRANT USAGE ON SCHEMA hft,hft_app_roles,hft_employee_login TO hft_r1_grn_workflow_owner;
GRANT SELECT ON hft.item,hft.item_version_catalog,hft.warehouse,hft.supplier,hft.supplier_invoice,hft.supplier_invoice_line,hft.grn,hft.grn_line,hft.grn_partial_receipt,hft.stock_command,hft_app_roles.scope_lock TO hft_r1_grn_workflow_owner;
GRANT INSERT ON hft.grn,hft.grn_line TO hft_r1_grn_workflow_owner;
GRANT REFERENCES ON hft.grn,hft.grn_line,hft.item_version_catalog,hft_app_roles.scope_lock TO hft_r1_grn_workflow_owner;
GRANT EXECUTE ON FUNCTION hft_employee_login.employee_login_context_v1(text,text,text,text,bigint,bigint),hft.assert_grn_receipt_cumulative_v2(uuid) TO hft_r1_grn_workflow_owner;""")
    src=(root/"review-candidates/hf105-grn-qc/10-grn-qc.NONEXECUTABLE.sql").read_text()
    stop="DO $STOP_HF105$ BEGIN RAISE EXCEPTION 'HF105_GRN_QC_INSTALLATION_NOT_ADMITTED'; END $STOP_HF105$;"
    p=q(src,check=False);assert p.returncode and "HF105_GRN_QC_INSTALLATION_NOT_ADMITTED" in p.stderr
    assert src.count(stop)==1
    q("SET ROLE hft_r1_grn_workflow_owner;\n"+guarded("review-candidates/hf105-grn-qc/10-grn-qc.NONEXECUTABLE.sql",stop,"HF105_GRN_QC_INSTALLATION_NOT_ADMITTED")+"\nRESET ROLE;")
    q("REVOKE CREATE ON DATABASE "+db+" FROM hft_r1_grn_workflow_owner; GRANT USAGE ON SCHEMA hft_grn_workflow TO hft_r1_grn_workflow_np_login; GRANT EXECUTE ON FUNCTION hft_grn_workflow.dispatch_v1(text,text,text,text,bigint,bigint,text,text,jsonb) TO hft_r1_grn_workflow_np_login;")
    # Install HF106 on top of the exact HF105 migration and canonical tables.
    # Only INSERT invoice fields and status-column UPDATE; no supplier,
    # received counter, partial receipt or stock writes.
    q("""GRANT SELECT ON hft.invoice_line_receipt_reconstruction_v2 TO hft_r1_grn_workflow_owner;
GRANT INSERT(id,legal_entity_id,supplier_id,invoice_key,invoice_date,status) ON hft.supplier_invoice TO hft_r1_grn_workflow_owner;
GRANT INSERT(id,invoice_id,legal_entity_id,line_no,item_code,authorized_micro) ON hft.supplier_invoice_line TO hft_r1_grn_workflow_owner;
GRANT REFERENCES ON hft.supplier_invoice,hft.supplier_invoice_line TO hft_r1_grn_workflow_owner;""")
    ext=(root/"review-candidates/hf106-receiving/10-receiving.NONEXECUTABLE.sql").read_text()
    stop="DO $STOP_HF106$ BEGIN RAISE EXCEPTION 'HF106_RECEIVING_INSTALLATION_NOT_ADMITTED'; END $STOP_HF106$;"
    assert ext.count(stop)==1
    stopped=q(ext,check=False);assert stopped.returncode and "HF106_RECEIVING_INSTALLATION_NOT_ADMITTED" in stopped.stderr
    q("SET ROLE hft_r1_grn_workflow_owner;\n"+guarded("review-candidates/hf106-receiving/10-receiving.NONEXECUTABLE.sql",stop,"HF106_RECEIVING_INSTALLATION_NOT_ADMITTED")+"\nRESET ROLE;")
    q("REVOKE EXECUTE ON FUNCTION hft_grn_workflow.dispatch_v1(text,text,text,text,bigint,bigint,text,text,jsonb) FROM hft_r1_grn_workflow_np_login; GRANT EXECUTE ON FUNCTION hft_grn_workflow.receiving_v2(text,text,text,text,bigint,bigint,text,text,jsonb) TO hft_r1_grn_workflow_np_login;")

    q("""GRANT USAGE ON SCHEMA hft_grn_workflow,hft_employee_login TO hft_engineering;
GRANT SELECT ON hft_grn_workflow.draft_evidence,hft_grn_workflow.line_version,hft_grn_workflow.request_event,hft_grn_workflow.receiving_event,hft_grn_workflow.inspection_fragment,hft_grn_workflow.inspection_revision,hft_grn_workflow.fragment_check,hft_grn_workflow.fragment_release TO hft_engineering;
GRANT EXECUTE ON FUNCTION hft_employee_login.employee_login_context_v1(text,text,text,text,bigint,bigint) TO hft_engineering;
GRANT REFERENCES ON hft.grn_partial_receipt TO hft_r1_grn_workflow_owner;""")
    q(guarded("review-candidates/hf107-receipt-source/10-canonical-receipt-source.NONEXECUTABLE.sql","DO $STOP_HF107$ BEGIN RAISE EXCEPTION 'HF107_RECEIPT_SOURCE_INSTALLATION_NOT_ADMITTED'; END $STOP_HF107$;","HF107_RECEIPT_SOURCE_INSTALLATION_NOT_ADMITTED"))
    q("""GRANT SELECT,INSERT ON hft_grn_workflow.receipt_issuance,hft_grn_workflow.receipt_issuance_link TO hft_engineering;
GRANT EXECUTE ON FUNCTION hft.hf107_issue_receipt_source_v1(text,text,text,text,bigint,bigint,text,text,jsonb) TO hft_r1_grn_workflow_owner;
REVOKE EXECUTE ON FUNCTION hft_grn_workflow.receiving_v2(text,text,text,text,bigint,bigint,text,text,jsonb) FROM hft_r1_grn_workflow_np_login;
GRANT EXECUTE ON FUNCTION hft_grn_workflow.receiving_v3(text,text,text,text,bigint,bigint,text,text,jsonb) TO hft_r1_grn_workflow_np_login;""")
    q(guarded("review-candidates/hf108-receipt-evolution/10-receipt-evolution.NONEXECUTABLE.sql","DO $STOP_HF108$ BEGIN RAISE EXCEPTION 'HF108_RECEIPT_EVOLUTION_NOT_ADMITTED'; END $STOP_HF108$;","HF108_RECEIPT_EVOLUTION_NOT_ADMITTED"))
    print("HF115_CANONICAL_RECEIVING_INSTALL=PASS",flush=True)
    e,s,w="HF102-HFT","HF102-SITE","HF102-WH"
    def enc(v):return quote(json.dumps(v,separators=(",",":")))+"::jsonb"
    def vals(*v):return ",".join(quote(str(x)) for x in v)
    q("""INSERT INTO hft.legal_entity(id,name) VALUES('HF102-HFT','Synthetic company');
INSERT INTO hft.site(legal_entity_id,id,name) VALUES('HF102-HFT','HF102-SITE','Fixture site');
INSERT INTO hft.warehouse(legal_entity_id,warehouse_id,site_id,name) VALUES('HF102-HFT','HF102-WH','HF102-SITE','Fixture warehouse');
INSERT INTO hft.location(legal_entity_id,warehouse_id,location_id) VALUES('HF102-HFT','HF102-WH','AREA1');
INSERT INTO hft.location(legal_entity_id,warehouse_id,location_id,parent_location_id) VALUES('HF102-HFT','HF102-WH','BIN1','AREA1');
INSERT INTO hft.item(legal_entity_id,item_code,uom,control_type) VALUES('HF102-HFT','PART1','mL','NONE');
INSERT INTO hft.item_version_catalog(legal_entity_id,item_code,version_code,state,created_by) VALUES('HF102-HFT','PART1','V1','ACTIVE','FIXTURE');
INSERT INTO hft.supplier(legal_entity_id,supplier_id,legal_name,active) VALUES('HF102-HFT','SUP1','Synthetic supplier',true);
INSERT INTO hft_app_roles.scope_lock(legal_entity_id,site_id,warehouse_id) VALUES('HF102-HFT','HF102-SITE','HF102-WH');
INSERT INTO hft.p0_location_kind(legal_entity_id,warehouse_id,location_id,kind,certified_location_version,certified_by,certified_at) VALUES('HF102-HFT','HF102-WH','AREA1','AREA',1,'FIXTURE',clock_timestamp()),('HF102-HFT','HF102-WH','BIN1','BIN',1,'FIXTURE',clock_timestamp());
INSERT INTO hft.item_photo_asset(legal_entity_id,item_code,captured_version_code,media_id,sha256,mime_type,byte_size,width,height,storage_key,source,rights_evidence_sha256,review_state,verified_by,verified_at) VALUES('HF102-HFT','PART1','V1','11111111-1111-4111-8111-111111111111',repeat('a',64),'image/png',256,128,128,'hft-item-media/fixture-only','HFT_CAPTURE',repeat('b',64),'APPROVED','fixture-only',now());
INSERT INTO hft.item_version_photo_link(legal_entity_id,item_code,version_code,media_id,photo_role,linked_by) VALUES('HF102-HFT','PART1','V1','11111111-1111-4111-8111-111111111111','PRIMARY','fixture-only');""")
    for i,(name,roles) in enumerate([("BUYER",["PROCUREMENT"]),("QC",["QC_INSPECTOR"]),("CHECKER",["STORES_CHECKER"]),("OWNER",["OWNER_ADMIN"])]):
        emp="HF102-"+name
        subject,person=emp+"-SUB",emp+"-PERSON"
        q("BEGIN; INSERT INTO hft.employee(legal_entity_id,employee_id,site_id,full_name,department,designation,active) VALUES("+vals(e,emp,s,"Synthetic "+name,"Fixture","Fixture")+",true); INSERT INTO hft_app_roles.identity_binding VALUES("+vals(subject,e,emp,person)+",true); INSERT INTO hft_employee_login.employee_login_registration(legal_entity_id,employee_id,subject,person_id,email,google_subject) VALUES("+vals(e,emp,subject,person,name.lower()+"@example.invalid",str(31001+i))+"); INSERT INTO hft.approval_human(legal_entity_id,person_id,identity_evidence_sha256,verified_by,valid_from,valid_until) VALUES("+vals(e,person,"a"*64,"fixture-only")+",now()-interval '1 day',now()+interval '1 day'); INSERT INTO hft.approval_human_login VALUES("+vals(e,subject,person)+"); INSERT INTO hft.posting_session(session_id,actor_subject,expires_at) VALUES("+vals("sess-"+subject,subject)+",now()+interval '1 hour'); COMMIT;")
        a=dict(employeeId=emp,scope=dict(legalEntityId=e,siteId=s,warehouseId=w),revision=1,revokedFrom=None,periods=[{"from":"2020-01-01T00:00:00.000Z","to":None,"roles":roles}])
        req=str(uuid.uuid4());ev=dict(requestId=req,after=a,actorSubject="FIXTURE",actorSessionId="FIXTURE",reason="Synthetic qualification only")
        q("BEGIN; INSERT INTO hft_app_roles.assignment VALUES("+vals(e,s,w,emp)+",1,"+enc(a)+"); INSERT INTO hft_app_roles.assignment_event(request_id,legal_entity_id,site_id,warehouse_id,employee_id,revision,event,event_sha256) VALUES("+vals(req,e,s,w,emp)+",1,"+enc(ev)+",repeat('a',64)); COMMIT;")
    def call(p,actor="OWNER",denied=None):
        a="HF102-"+actor
        result=q("SELECT pg_advisory_lock(1212568624,77); BEGIN ISOLATION LEVEL SERIALIZABLE; SELECT hft_grn_workflow.receiving_v3("+vals(e,a,a+"-SUB",a+"-PERSON")+",1,1,"+vals(s,w)+","+enc(p)+"); COMMIT;",user="hft_r1_grn_workflow_np_login",check=False)
        if denied:assert result.returncode and denied in result.stderr,result.stderr;return
        assert result.returncode==0,result.stderr
        return json.loads(result.stdout.strip().splitlines()[-1])
    def cmd(action,**kw):return dict(action=action,requestId=str(uuid.uuid4()),reason="Synthetic qualification evidence",evidenceSha256="c"*64,**kw)
    submitted=call(cmd("SUBMIT_INVOICE",supplierId="SUP1",invoiceNumber="INV-FIX115",invoiceDate="2026-11-01",lines=[dict(itemCode="PART1",productVersion="V1",uom="mL",quantity="5")]),actor="BUYER")
    assert submitted["invoiceStatus"]=="HOLD"
    assert call(cmd("VERIFY_INVOICE",invoiceId=submitted["invoiceId"],confirm=True))["invoiceStatus"]=="VERIFIED"
    verified=call(dict(action="READ_INVOICE_ADMISSION",invoiceId=submitted["invoiceId"]))
    line=verified["lines"][0]
    one=call(cmd("CREATE_GRN",invoiceId=submitted["invoiceId"],physicalReceiptId="FIX115-DELIVERY",lines=[dict(invoiceLineId=line["invoiceLineId"],productVersion="V1",quantity="5")]),actor="BUYER")
    first=call(cmd("INSPECT_FRAGMENT",grnId=one["grnId"],lineNo=1,fragmentKey="F1",quantity="5",batchNo="",serialNo="",result="PASS",evidenceReference="QC-FIX115"),actor="QC")
    step=dict(fragmentId=first["fragmentId"],expectedInspectionId=first["inspectionId"],confirm=True)
    call(cmd("CHECK_FRAGMENT",**step),actor="CHECKER")
    call(cmd("RELEASE_FRAGMENT",**step),actor="OWNER")
    issue=cmd("ISSUE_RECEIPT_SOURCE",grnId=one["grnId"],confirm=True,fragments=[dict(fragmentId=first["fragmentId"],expectedInspectionId=first["inspectionId"],leafLocationId="BIN1")])
    saved=call(issue);receipt=saved["receipts"][0]
    assert saved["durable"] and not saved["stockChanged"] and not saved["postingAuthorized"]
    assert call(dict(action="READ_RECEIPT_SOURCE",requestId=issue["requestId"]))==saved
    assert q("SELECT count(*) FROM hft.stock_entry").stdout.strip()=="0"
    print("HF115_INVOICE_GRN_QC_SOURCE=PASS",flush=True)
    # Synthetic independent approval/decision records and a zero-only account fixture.
    # Real account provisioning and corporate approval issuance are not claimed.
    actor,approver,checker="HF102-BUYER-SUB","HF102-OWNER-SUB","HF102-CHECKER-SUB"
    for person,duty in [("HF102-BUYER-PERSON","PREPARER"),("HF102-CHECKER-PERSON","CHECKER"),("HF102-OWNER-PERSON","APPROVER")]:
        q("INSERT INTO hft.approval_role_qualification(legal_entity_id,person_id,action_kind,duty,qualified_from,qualified_until,evidence_sha256) VALUES("+vals(e,person,"RECEIVE",duty)+",now()-interval '1 day',now()+interval '1 day',repeat('d',64));")
    q("INSERT INTO hft.posting_action_policy VALUES("+vals(e,s,w,"RECEIVE")+",1,true,true,false,true,false,now()-interval '1 day',now()+interval '1 day',repeat('d',64)); INSERT INTO hft.actor_warehouse_grant(legal_entity_id,site_id,warehouse_id,actor_subject,active,may_post) VALUES("+vals(e,s,w,actor)+",true,true);")
    generation=q("SELECT generation FROM hft.posting_policy_epoch WHERE legal_entity_id="+quote(e)+" AND site_id="+quote(s)+" AND warehouse_id="+quote(w)).stdout.strip()
    account,command,approval=str(uuid.uuid4()),str(uuid.uuid4()),"FIX115-APPROVAL"
    p0={**receipt["request"],"requestId":command}
    p=dict(contractVersion="HFT-R1-OPS-A-P2-VERSIONED-POST-V2-PROPOSED",commandId=command,idempotencyKey=command,kind="RECEIVE",legalEntityId=e,siteId=s,warehouseId=w,itemCode="PART1",productVersion="V1",controlType="NONE",serialNo="",batchNo="",sourceLeafId="",destinationLeafId="BIN1",sourceAccountId="",destinationAccountId=account,sourceAccountBeforeVersion="",destinationAccountBeforeVersion="0",employeeId="",originalIssueId="",sourceDocumentId=one["grnId"],sourceActionKey=receipt["sourceActionKey"],fragmentId="",quantityMicro="5000000",sourceRevision=str(saved["sourceRevision"]),approvalId=approval,approvalRevision="1",policyGeneration=generation,approvedPayloadSha256=hashlib.sha256(enc(p0).encode()).hexdigest(),approvedBy=approver,actorSubject=actor,inspectedCondition="GOOD",inspectionEvidenceId=p0["qcEvidenceId"])
    def lp(a):return b"".join(len(x.encode()).to_bytes(4,"big")+x.encode() for x in a)
    def owner(sql):return q("BEGIN; SET LOCAL ROLE hft_r1_posting_owner; "+sql+"; COMMIT;").stdout.strip()
    digest=hashlib.sha256(lp(list(p.values()))).hexdigest()
    assert owner("SELECT hft.ops_a_payload_digest_v2("+enc(p)+")")==digest
    q("INSERT INTO hft.stock_account(id,legal_entity_id,warehouse_id,item_code,location_key,batch_key,serial_key,condition,qty_micro,reserved_micro,version,account_kind,custodian_employee_id,site_id,product_version_code) VALUES("+vals(account,e,w,"PART1","BIN1","","","GOOD")+",0,0,0,"+vals("AVAILABLE","",s,"V1")+");")
    q("BEGIN; INSERT INTO hft.protected_stock_approval(legal_entity_id,approval_id,approval_revision,approved,kind,document_id,source_action_key,document_revision,site_id,warehouse_id,item_code,location_id,quantity_micro,actor_subject,approver_subject,prepared_by,checked_by,policy_generation,condition,inspection_evidence_id,payload_sha256,approved_scope_sha256,valid_from,valid_until,policy_revision) VALUES("+vals(e,approval)+",1,true,"+vals("RECEIVE",one["grnId"],p["sourceActionKey"],p["sourceRevision"],s,w,"PART1","BIN1",5000000,actor,approver,actor,checker,generation,"GOOD",p["inspectionEvidenceId"],digest,p["approvedPayloadSha256"])+",now()-interval '1 minute',now()+interval '10 minutes',1); INSERT INTO hft.protected_approval_decision(legal_entity_id,approval_id,approval_revision,policy_revision,source_revision,payload_sha256,prepared_subject,prepared_session_id,checked_subject,checked_session_id,approver_subject,approver_session_id,inspection_evidence_id,decision_evidence_sha256) VALUES("+vals(e,approval)+",1,1,"+vals(p["sourceRevision"],digest,actor,"sess-"+actor,checker,"sess-"+checker,approver,"sess-"+approver,p["inspectionEvidenceId"],"e"*64)+"); COMMIT;")
    keys=[secrets.token_bytes(32),secrets.token_bytes(32)]
    for table,key in zip(["p0_stores_proof_key","invocation_key"],keys):
        sql="INSERT INTO hft_secret."+table+"(key_version,key_bytes,not_before,not_after) VALUES(1,decode("+quote(key.hex())+",'hex'),now()-interval '1 day',now()+interval '1 day')"
        if table=="p0_stores_proof_key":q(sql+";")
        else:owner(sql)
    def proof(domain,d,key):
        now=int(time.time());v=dict(proofVersion=domain,actorSubject=actor,sessionId="sess-"+actor,payloadSha256=d,issuedAt=str(now),expiresAt=str(now+35),nonce=secrets.token_hex(24),keyVersion="1")
        v["macSha256"]=hmac.new(key,lp(list(v.values())),hashlib.sha256).hexdigest();return v
    q(guarded("review-candidates/hf115-receive-lock-capability/10-receive-lock-capability.NONEXECUTABLE.sql","DO $STOP_HF115_LOCKS$ BEGIN\n RAISE EXCEPTION 'HF115_LOCK_CAPABILITY_INSTALLATION_NOT_ADMITTED';\nEND $STOP_HF115_LOCKS$;","HF115_LOCK_CAPABILITY_INSTALLATION_NOT_ADMITTED"))
    for table,column in [["protected_stock_approval","approval_id"],["protected_approval_decision","approval_id"],["ops_a2_source_binding","request_id"],["posting_policy_epoch","warehouse_id"],["posting_action_policy","policy_revision"],["item_version_catalog","version_code"],["posting_parent_hold","hold_id"],["stock_hold","legal_entity_id"],["grn_partial_receipt","id"],["supplier","supplier_id"],["supplier_invoice","id"],["stock_command","id"],["location","location_id"],["p0_location_kind","location_id"],["warehouse","warehouse_id"],["site","id"],["legal_entity","id"]]:
        failed=q("BEGIN; SET LOCAL ROLE hft_r1_posting_owner; UPDATE hft."+table+" SET "+column+"="+column+" WHERE false; COMMIT;",check=False)
        assert failed.returncode and ("HF115_LOCK_COLUMN_MUTATION_DENIED" in failed.stderr or "HF109_LOCK_COLUMN_MUTATION_DENIED" in failed.stderr),failed.stderr
        assert q("SELECT has_any_column_privilege('hf109_stock_login','hft."+table+"','UPDATE')").stdout.strip()=="f"
    print("HF115_LOCK_ONLY_CAPABILITY=PASS",flush=True)
    # Existing R77 exact-admission gateway, only its positive posting slice.
    # PG18.7 version delta is isolated here. No general app writer grant.
    gateway=(root/"db/qa/HFT-R1-R77-RECEIVE-QUALIFICATION-GATEWAY-NONEXECUTABLE.sql").read_text()
    stop="DO $STOP_R77_GATEWAY$ BEGIN\n RAISE EXCEPTION 'HFT_R77_RECEIVE_QUALIFICATION_INSTALLATION_HOLD';\nEND $STOP_R77_GATEWAY$;"
    refused=q(gateway,check=False);assert refused.returncode and "HFT_R77_RECEIVE_QUALIFICATION_INSTALLATION_HOLD" in refused.stderr
    cut=gateway.index("-- Each independently pre-signed negative case")
    src=gateway[:cut];assert src.count(stop)==1 and src.count("<>180006")==1
    guard="DO $hf115_fixture$ BEGIN IF current_database()<>"+quote(db)+" OR (SELECT oid::text FROM pg_database WHERE datname=current_database())<>"+quote(oid)+" OR session_user<>'hft_engineering' OR inet_server_addr() IS NOT NULL THEN RAISE EXCEPTION 'HF115_ISOLATED_FIXTURE_REQUIRED'; END IF; END $hf115_fixture$;"
    q(src.replace(stop,guard).replace("<>180006","<>180007")+"""GRANT USAGE,CREATE ON SCHEMA hft_qa077 TO hft_r77_gateway_owner;
ALTER FUNCTION hft_qa077.post_receive_v1(uuid,text,jsonb,jsonb) OWNER TO hft_r77_gateway_owner;
REVOKE CREATE ON SCHEMA hft_qa077 FROM hft_r77_gateway_owner;
REVOKE ALL ON FUNCTION hft_qa077.assert_receive_fixture_v1(uuid,text,jsonb,jsonb),hft_qa077.post_receive_v1(uuid,text,jsonb,jsonb) FROM PUBLIC;
GRANT SELECT ON hft_qa077.receive_fixture_v1 TO hft_r77_gateway_owner;
GRANT EXECUTE ON FUNCTION hft_qa077.assert_receive_fixture_v1(uuid,text,jsonb,jsonb) TO hft_r77_gateway_owner;
GRANT USAGE ON SCHEMA hft_qa077 TO hf109_stock_login;
GRANT EXECUTE ON FUNCTION hft_qa077.post_receive_v1(uuid,text,jsonb,jsonb) TO hf109_stock_login;
GRANT USAGE ON SCHEMA hft TO hft_r77_gateway_owner,hf115_issuer;
COMMIT;""")
    owner("GRANT EXECUTE ON FUNCTION hft.ops_a2_post_stock_command_v2(jsonb,jsonb) TO hft_r77_gateway_owner; GRANT EXECUTE ON FUNCTION hft.ops_a2_issue_source_binding_v2(jsonb,jsonb,jsonb) TO hf115_issuer")
    assert q("SELECT has_function_privilege('hf109_stock_login','hft.ops_a2_post_stock_command_v2(jsonb,jsonb)','EXECUTE')").stdout.strip()=="f"
    p0_digest=owner("SELECT hft.p0_stores_payload_sha256_v1("+enc(p0)+")")
    pr0=proof("HFT-R1-P0-STORES-HMAC-V1",p0_digest,keys[0])
    issued=q("BEGIN ISOLATION LEVEL SERIALIZABLE; SELECT hft.ops_a2_issue_source_binding_v2("+enc(p0)+","+enc(pr0)+","+enc(p)+"); COMMIT;",user="hf115_issuer",check=False)
    assert issued.returncode==0,issued.stderr
    assert issued.stdout.strip()==command
    print("HF115_PROTECTED_SOURCE_BINDING=PASS",flush=True)
    pr=proof("HFT-R1-OPS-A-P2-HMAC-V2-PROPOSED",digest,keys[1])
    fixture=str(uuid.uuid4())
    proof_sha=q("SELECT encode(sha256(convert_to("+enc(pr)+"::text,'UTF8')),'hex')").stdout.strip()
    # Registry pins the exact synthetic payload/proof; not independent live admission.
    q("INSERT INTO hft_qa077.receive_fixture_v1(fixture_id,case_id,qa_login,approved_payload,original_proof_sha256,legal_entity_id,site_id,warehouse_id,item_code,product_version_code,grn_id,physical_receipt_uuid,invoice_id,invoice_line_uuid,grn_line_no,account_uuid,leaf_location_id,control_type,serial_no,batch_no,expected_quantity_micro,approval_id,approval_revision,invoice_evidence_sha256,qc_evidence_sha256,physical_receipt_evidence_sha256,approval_decision_sha256,approved_resource_sha256,approved_migration_sha256,approved_acl_sha256,independent_admission_sha256,admission_authority,admitted_at,expires_at) VALUES("+vals(fixture,"BULK_5","hf109_stock_login")+","+enc(p)+","+vals(proof_sha,e,s,w,"PART1","V1",one["grnId"],receipt["receiptId"],submitted["invoiceId"],line["invoiceLineId"],1,account,"BIN1","NONE","","",5000000,approval,1,*["f"*64]*8,"synthetic-disposable-only")+",now()-interval '1 second',now()+interval '5 minutes');")
    stmt="BEGIN ISOLATION LEVEL SERIALIZABLE; SELECT hft_qa077.post_receive_v1("+vals(fixture,"BULK_5")+","+enc(p)+","+enc(pr)+"); COMMIT;"
    posted=q(stmt,user="hf109_stock_login",check=False)
    assert posted.returncode==0,posted.stderr
    assert json.loads(posted.stdout.strip())["state"]=="POSTED_PENDING_READBACK"
    # Independent transaction, not the writer result itself.
    assert q("SELECT count(*) FROM hft.stock_entry").stdout.strip()=="2"
    assert q("SELECT sum(qty_delta_micro) FROM hft.stock_entry").stdout.strip()=="0"
    assert q("SELECT qty_micro::text||':'||version::text FROM hft.stock_account WHERE id="+quote(account)).stdout.strip()=="5000000:1"
    assert q("SELECT count(*) FROM hft.stock_command WHERE legal_entity_id="+quote(e)+" AND command_id="+quote(command)).stdout.strip()=="1"
    replay=q(stmt,user="hf109_stock_login",check=False)
    assert replay.returncode,replay.stdout
    assert q("SELECT count(*) FROM hft.stock_entry").stdout.strip()=="2"
    print("HF115_PROTECTED_RECEIVE_PG18=PASS; two balanced ledger legs; persisted account 5.000000 version 1; replay denied",flush=True)

    if continuation is not None:
        continuation(q,db,container,root,quote,guarded,owner,call,cmd,keys,account,command)

if __name__=="__main__":base.main(receive=True)
