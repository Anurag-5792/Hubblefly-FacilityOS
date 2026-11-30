"""HF100 native transaction successor; internal integration, not a live CLI.

The accepted V3 installer and frozen SQL remain unchanged. A deployment
adapter must provide authenticated Neon/GitHub/Drive operations. No connector
credentials are exported. No environment switch enables fixtures in this code.
An original owner order finalized for this exact native contract, current
owner signature, independent execution-method acceptance, fixed target and
private receipt custody remain mandatory. Provider snapshots are NOT portable
encrypted backups or immutable storage. No parent rewind/finalization API.
"""
from __future__ import annotations
import base64, copy, datetime as dt, importlib.util, json, re, subprocess, uuid
from pathlib import Path

ROOT=Path(__file__).resolve().parents[2]
def load(name,path):
    s=importlib.util.spec_from_file_location(name,path)
    m=importlib.util.module_from_spec(s);s.loader.exec_module(m);return m
h=load("hf100_accepted",ROOT/"tools/hft_roles_only_install_100.py")
control=h.control
registry=h.registry
v2=h.v2
need=control.need
sha=control.sha
canonical=control.canonical
strict=control.strict
exact=control.exact
pin=control.pin
utc=control.utc
clock=control.clock
original_canonical=control.original_canonical
SCHEMA=control.SCHEMA
TEMPLATE_SHA=control.TEMPLATE_SHA
FINAL_FIELDS=control.FINAL_FIELDS
TIME_FIELDS=control.TIME_FIELDS
SHA=control.SHA
RUNNER_PATH="tools/hf100-native-transport/native-guarded.py"
POLICY=ROOT/"review-candidates/hf100-native/policy.json"
FROZEN="281ddaff096c37910395e5470d6948f966010834"
TRANSPORT="9984ed1434be65a80668d061754dd98a15e19a0c"
COMPILER=ROOT/"tools/hf100-native-transport/native-statements.mjs"
COMPILER_SHA="bba2d9a92121bb9496c1f8d8d82acf3d0a4529ed984da28b24ecb23d799224bd"
WORKFLOW=".github/workflows/hft-roles-only-native-integration.yml"
MARKER="HF094_ROLES_ONLY_CATALOG_ACL_PASS"
def compile_transaction(sql,target):
    # Exact reviewed lexer, not naive semicolon splitting. Connector owns the
    # single outer transaction; the original bodies and ordering are preserved.
    need(sha(COMPILER.read_bytes())==COMPILER_SHA,"HF100_NATIVE_COMPILER_DRIFT")
    p=subprocess.run(["node","--input-type=module","-e",
        "import{readFileSync}from'node:fs';import{compileGuardedTransaction}from "+json.dumps(COMPILER.as_uri())+";process.stdout.write(JSON.stringify(compileGuardedTransaction(readFileSync(0,'utf8'))));"],
        input=sql.encode(),capture_output=True,check=False,timeout=20)
    need(p.returncode==0,"HF100_NATIVE_SQL_ENVELOPE_DENIED")
    statements=json.loads(p.stdout)
    need(isinstance(statements,list) and 2<=len(statements)<=1000 and statements[0] in ("SET TRANSACTION ISOLATION LEVEL SERIALIZABLE","SET TRANSACTION READ ONLY") and all(isinstance(x,str) and x for x in statements),"HF100_NATIVE_SQL_ENVELOPE_DENIED")
    # Explicit standard-conforming parser setting and in-transaction identity
    # guard. External branch/compute/DB ID is also checked before EVERY call.
    return [statements[0],"SET LOCAL standard_conforming_strings=on",registry.identity_gate(target).strip(),*statements[1:]]
def result_lines(response,count):
    need(isinstance(response,dict) and isinstance(response.get("data"),list) and len(response["data"])==count,"HF100_NATIVE_RESULT_COUNT_UNCERTAIN_NO_RETRY")
    lines=[]
    for result in response["data"]:
        need(isinstance(result,dict) and result.get("truncated") is False and isinstance(result.get("rows"),list) and type(result.get("totalRowCount")) is int and result["totalRowCount"]==len(result["rows"]),"HF100_NATIVE_RESULT_TRUNCATED_OR_UNCERTAIN")
        for row in result["rows"]:
            need(isinstance(row,dict) and len(row)==1,"HF100_NATIVE_RESULT_SHAPE_DENIED")
            value=next(iter(row.values()))
            if value not in (None,""):
                need(isinstance(value,str),"HF100_NATIVE_RESULT_TYPE_DENIED")
                lines.append(value)
    return "\n".join(lines)

class NativePg(h.Pg):
    """An authenticated operation adapter, not an authorization boundary.
    transact must invoke exactly one provider run_sql_transaction with the
    explicit selectors below. provider_read returns fresh endpoint/db metadata.
    The application must never expose these callbacks to HTTP users.
    """
    def __init__(self,target,provider_id,provider_read,transact):
        self.target=copy.deepcopy(target);self.provider_id=provider_id
        self.provider_read=provider_read;self.transact=transact
    def provider(self):
        endpoint,databases=self.provider_read(self.target["project"],self.target["branch"],self.target["endpoint"])
        return v2.check_provider(endpoint,databases,self.target,self.provider_id)
    def exec(self,sql):
        self.provider()
        statements=compile_transaction(sql,self.target)
        t=self.target
        return result_lines(self.transact({"project_id":t["project"],"branch_id":t["branch"],"compute_id":t["endpoint"],"database_name":t["database"],"role_name":t["installer"],"sql_statements":statements,"max_rows":100}),len(statements))
    def wire(self):
        q="BEGIN READ ONLY;\nSET LOCAL search_path=pg_catalog,pg_temp;\n"+registry.catalog_query(v2.CATALOG)+";\nCOMMIT;"
        c=strict(self.exec(q));t=self.target
        need(c["database"]==t["database"] and c["oid"]==str(t["database_oid"]) and c["session"]==c["current"]==c["owner"]==t["installer"] and c["version"]==str(t["server_version_num"]) and c["replica"] is False and c["port"]==t["port"] and c["address"],"HF100_NATIVE_DATABASE_IDENTITY_DENIED")
        return c,{"transport":"authenticated_neon_connector","provider":self.provider(),"catalog_sha256":sha(canonical(c)),"direct_client_tls":"NOT_OBSERVED_PROVIDER_MANAGED"}
    def dump(self):
        raise RuntimeError("HF100_NATIVE_NO_PORTABLE_DUMP")

def native_order(raw,contract_raw,now=None):
    """Normalize ONLY the original designated final fields back to NULL.
    Digest matches the independently recovered actual HF11 unsigned template.
    All routine actions, exclusions, owner, targets and SQL pins stay exact.
    """
    o=strict(raw);c=strict(contract_raw);now=now or clock()
    need(raw==original_canonical(o),"V2_ORIGINAL_CANONICAL_BYTES_REQUIRED")
    need(contract_raw==canonical(c),"V2_CONTRACT_CANONICAL_BYTES_REQUIRED")
    need(o.get("schema")==SCHEMA,"V2_COMBINED_ORIGINAL_REQUIRED")
    f=o["single_initial_hf094_order"]["final_v2_successor"];v=o["validity"]
    exact(f,FINAL_FIELDS)
    n=copy.deepcopy(o)
    n["status"]="PROPOSED_UNSIGNED_NOT_EFFECTIVE"
    n["execution_status"]="UNSIGNED_PENDING_SUCCESSOR_RUNNER_AND_AUTHENTIC_TECHNICAL_EVIDENCE"
    for k in FINAL_FIELDS:n["single_initial_hf094_order"]["final_v2_successor"][k]=None
    for k in TIME_FIELDS:n["validity"][k]=None
    need(sha(canonical(n))==TEMPLATE_SHA,"V2_ORIGINAL_STANDING_SCOPE_OR_SQL_DRIFT")
    need(o["status"]=="FINAL_UNSIGNED_AWAITING_OWNER_SIGNATURE" and o["execution_status"]=="FINAL_UNSIGNED_AWAITING_CORPORATE_SIGNATURE","V2_ORIGINAL_NOT_FINAL")
    issued,start,end=[utc(v[k]) for k in TIME_FIELDS[:3]]
    need(issued<=start<=now<end<=utc("2026-12-26T18:29:59Z") and end-issued<=dt.timedelta(days=366),"V2_ORIGINAL_VALIDITY_DENIED")
    need(f["runner_path"]==RUNNER_PATH and f["runner_sha256"]==sha(Path(__file__).read_bytes()) and f["versioned_contract_sha256"]==sha(contract_raw),"V2_SIGNED_RUNNER_OR_CONTRACT_DRIFT")
    need(all(isinstance(f[k],str) and SHA.fullmatch(f[k]) for k in FINAL_FIELDS[:2]),"V2_SUCCESSOR_SOURCE_UNBOUND")
    ci=re.fullmatch(r"https://github\.com/Anurag-5792/Hubblefly-FacilityOS/actions/runs/([1-9]\d*)",str(f["exact_head_ci_ref"]))
    refpat=r"https://github\.com/Anurag-5792/Hubblefly-FacilityOS/(?:pull/[1-9]\d*|issues/12)#issuecomment-([1-9]\d*)"
    sec=re.fullmatch(refpat,str(f["bounded_security_acceptance_ref"]))
    kp=re.fullmatch(refpat,str(v["accepted_key_expiry_and_revocation_policy_ref"]))
    need(ci and sec and kp,"V2_FINAL_ACCEPTANCE_OR_KEY_POLICY_REFERENCE_REQUIRED")
    need(o["resources"]["retained_roles_only"]==h.v1.TARGET and o["single_initial_hf094_order"]["authorized_action"]==h.v1.ACTION,"V2_TARGET_ACTION_DENIED")
    exact(c,("schema","nonce","policy_sha256","security_acceptance_sha256","key_policy_sha256","owner_keyring_sha256","provider_database_id",
     "control","custody","recovery","receipt_key_sha256","baseline_sha256"))
    need(c["schema"]=="HF100_NEON_NATIVE_DOCS_CONTRACT_V2" and c["policy_sha256"]==sha(POLICY.read_bytes()) and c["provider_database_id"]==860001,"HF100_CONTRACT_DENIED")
    need(all(pin(c[k]) for k in ("security_acceptance_sha256","key_policy_sha256","owner_keyring_sha256","receipt_key_sha256","baseline_sha256")),"HF100_PIN_INVALID")
    need(str(uuid.UUID(c["nonce"]))==c["nonce"] and uuid.UUID(c["nonce"]).version==4,"HF100_NONCE_INVALID")
    validate_docs_contract(c)
    recovery=c["recovery"]
    exact(recovery,("snapshot_id","restore_branch_id","restore_endpoint_id","restore_database_id","proof_sha256","expires_at"))
    need(re.fullmatch(r"snap-[a-z0-9-]{1,90}",recovery["snapshot_id"]) and re.fullmatch(r"br-[a-z0-9-]{1,90}",recovery["restore_branch_id"]) and re.fullmatch(r"ep-[a-z0-9-]{1,90}",recovery["restore_endpoint_id"]) and recovery["restore_branch_id"]!=h.v1.TARGET["branch"] and recovery["restore_endpoint_id"]!=h.v1.TARGET["endpoint"] and type(recovery["restore_database_id"]) is int and recovery["restore_database_id"]!=860001 and pin(recovery["proof_sha256"]) and utc(recovery["expires_at"])>=end,"HF100_NATIVE_RECOVERY_CONTRACT_DENIED")
    need(o["issuer"]["corporate_openpgp_primary_fingerprint"]=="7C2FED6F5C4288AB5BA2662BC26C479D6885C73C","HF100_OWNER_PIN_DENIED")
    return {**c,"owner_fingerprint":o["issuer"]["corporate_openpgp_primary_fingerprint"],"order_id":c["nonce"],"owner_order_sha256":sha(raw),"contract_sha256":sha(contract_raw),
      "issued_at":v["issued_at_utc"],"not_before":v["not_before_utc"],"expires_at":v["expires_at_utc"],
      "installer_source_commit":f["accepted_runner_commit"],"installer_source_tree":f["accepted_runner_tree"],"ci_run_id":int(ci.group(1)),
      "security_comment_id":int(sec.group(1)),"key_policy_comment_id":int(kp.group(1)),
      "security_ref":f["bounded_security_acceptance_ref"],"key_policy_ref":v["accepted_key_expiry_and_revocation_policy_ref"]}


PHASE_NAMES=("claim.json","backup-capture.json","prepared.json","terminal.json")
DOC_MIME="application/vnd.google-apps.document"
FOLDER_MIME="application/vnd.google-apps.folder"
REPOSITORY="Anurag-5792/Hubblefly-FacilityOS"
def validate_docs_contract(c):
    # The revision author ID is NOT an ACL permission ID. Bind the actual
    # owner-only ACL email plus author attribution separately.
    ctl=c["control"];cust=c["custody"]
    exact(ctl,("folder_id","owner_email","author_id","status","owner_keyring"))
    exact(cust,("folder_id","phases"))
    idpat=re.compile(r"[A-Za-z0-9_-]{8,128}\Z")
    need(isinstance(ctl["owner_email"],str) and re.fullmatch(r"[^\s@]+@[^\s@]+\.[^\s@]+",ctl["owner_email"]) and isinstance(ctl["author_id"],str) and 1<=len(ctl["author_id"])<=128,"HF100_DOCS_OWNER_PIN_DENIED")
    exact(cust["phases"],PHASE_NAMES)
    docs=[ctl["status"],ctl["owner_keyring"],*cust["phases"].values()]
    for d in docs:
        exact(d,("id","title","revision_id","drive_revision_id","sha256"))
        need(isinstance(d["id"],str) and idpat.fullmatch(d["id"]) and all(isinstance(d[k],str) and 1<=len(d[k])<=256 for k in ("title","revision_id","drive_revision_id")) and pin(d["sha256"]),"HF100_DOCS_PIN_DENIED")
    ids=[ctl["folder_id"],cust["folder_id"],*[d["id"] for d in docs]]
    need(all(isinstance(x,str) and idpat.fullmatch(x) for x in ids) and len(set(ids))==len(ids),"HF100_DOCS_ID_COLLISION")
    need(all(d["sha256"]==sha(b"") for d in cust["phases"].values()),"HF100_DOCS_PHASE_NOT_BLANK")

class MediatedDocsCustody:
    """Uses supported mediated operation schemas, not numeric Drive versions.
    invoke is the trusted execution environment's connector dispatcher. Never
    accept an invoke implementation from application users. No tokens exported.
    """
    def __init__(self,order,invoke):
        self.o=order;self.invoke=invoke;self.ctl=order["control"];self.cust=order["custody"]
        self.witnesses={};self.written={};self.attempted=set()
    def call(self,name,args):
        result=self.invoke(name,args)
        need(isinstance(result,dict) and isinstance(result.get("result"),dict),"HF100_DOCS_CONNECTOR_RESULT_DENIED")
        return result["result"]
    def metadata(self,id,mime,parent=None,title=None):
        m=self.call("mcp__Google_Drive__get_file_metadata",{"fileId":id})
        p=m.get("permissions")
        need(m.get("id")==id and m.get("mime_type")==mime and m.get("shared") is False and m.get("current_user_can_share") is True and not m.get("drive_id") and isinstance(p,list) and len(p)==1 and p[0].get("type")=="user" and p[0].get("role")=="owner" and p[0].get("emailAddress")==self.ctl["owner_email"],"HF100_DOCS_OWNER_ONLY_ACL_DENIED")
        if parent is not None:need(m.get("parent_ids")==[parent] and m.get("title")==title,"HF100_DOCS_PARENT_OR_NAME_DRIFT")
        return m
    def census(self,folder,docs):
        self.metadata(folder,FOLDER_MIME)
        expected={d["id"]:d["title"] for d in docs}
        found={};token=None
        for _ in range(20):
            args={"url":"https://drive.google.com/drive/folders/"+folder,"page_size":100}
            if token:args["page_token"]=token
            page=self.call("mcp__Google_Drive__list_folder_page",args)
            need(isinstance(page.get("files"),list),"HF100_DOCS_CENSUS_DENIED")
            for row in page["files"]:
                id=row.get("id")
                need(id in expected and id not in found and row.get("title")==expected[id] and row.get("mime_type")==DOC_MIME,"HF100_DOCS_STOP_OR_CENSUS_DRIFT")
                found[id]=row["title"]
            token=page.get("next_page_token")
            if not token:break
        else:raise RuntimeError("HF100_DOCS_CENSUS_LIMIT")
        need(found==expected,"HF100_DOCS_STOP_OR_CENSUS_DRIFT")
    def read_doc(self,d,parent):
        self.metadata(d["id"],DOC_MIME,parent,d["title"])
        def doc():
            return self.call("mcp__Google_Drive__get_document",{"document_id":d["id"],"fields":"documentId,title,revisionId,tabs(tabProperties,documentTab(body(content)))"})
        a=doc()
        need(a.get("documentId")==d["id"] and a.get("title")==d["title"] and isinstance(a.get("revisionId"),str) and bool(a["revisionId"]),"HF100_DOCS_IDENTITY_DENIED")
        # Only plain text paragraphs; reject tables, objects and missing runs.
        tabs=a.get("tabs")
        need(isinstance(tabs,list) and len(tabs)==1 and isinstance(tabs[0].get("tabId"),str) and bool(tabs[0]["tabId"]) and not tabs[0].get("parentTabId") and isinstance(tabs[0].get("body"),dict),"HF100_DOCS_SINGLE_TAB_REQUIRED")
        parts=[]
        for block in tabs[0]["body"].get("content",[]):
            need("paragraph" in block or "sectionBreak" in block,"HF100_DOCS_NONPLAIN_CONTENT")
            if "sectionBreak" in block:continue
            for el in block["paragraph"].get("elements",[]):
                need(isinstance(el.get("textRun",{}).get("content"),str),"HF100_DOCS_NONPLAIN_CONTENT")
                parts.append(el["textRun"]["content"])
        value="".join(parts)
        need(value.endswith("\n"),"HF100_DOCS_TERMINATOR_MISSING")
        raw=value[:-1].encode("utf-8")
        revisions=[];token=None;current=None
        for _ in range(20):
            args={"fileId":d["id"],"pageSize":100}
            if token:args["pageToken"]=token
            q=self.call("mcp__Google_Drive__list_file_revisions",args)
            need(q.get("fileId")==d["id"] and isinstance(q.get("revisions"),list),"HF100_DOCS_REVISION_DENIED")
            if current is None:current=q.get("currentRevisionId")
            revisions.extend(q["revisions"]);token=q.get("nextPageToken")
            if not token:break
        else:raise RuntimeError("HF100_DOCS_REVISION_LIMIT")
        matches=[x for x in revisions if x.get("id")==current]
        need(isinstance(current,str) and len(matches)==1,"HF100_DOCS_CURRENT_REVISION_DENIED")
        author=matches[0].get("lastModifyingUser") or {}
        need(author.get("me") is True and author.get("emailAddress")==self.ctl["owner_email"] and author.get("permissionId")==self.ctl["author_id"],"HF100_DOCS_REVISION_AUTHOR_DENIED")
        need(doc()==a,"HF100_DOCS_READBACK_CHANGED")
        self.metadata(d["id"],DOC_MIME,parent,d["title"])
        return raw,{"id":d["id"],"revision_id":a["revisionId"],"drive_revision_id":current,"sha256":sha(raw),"size":len(raw)}
    def pinned(self,d,parent):
        raw,ref=self.read_doc(d,parent)
        need(all(ref[k]==d[k] for k in ("id","revision_id","drive_revision_id","sha256")),"HF100_DOCS_INITIAL_PIN_DRIFT")
        return raw,ref
    def authority(self):
        self.census(self.ctl["folder_id"],[self.ctl["status"],self.ctl["owner_keyring"]])
        status,sref=self.pinned(self.ctl["status"],self.ctl["folder_id"])
        keytext,kref=self.pinned(self.ctl["owner_keyring"],self.ctl["folder_id"])
        need(strict(status)=={"schema":"HF100_ACTIVE_NATIVE_DOCS_V2","nonce":self.o["order_id"],"owner_fingerprint":self.o["owner_fingerprint"],"expires_at":self.o["expires_at"],"state":"ACTIVE"},"HF100_STOP_OR_REVOCATION_ACTIVE")
        need(utc(self.o["not_before"])<=clock()<utc(self.o["expires_at"]),"HF100_AUTHORITY_EXPIRED")
        keyring=base64.b64decode(keytext,validate=True)
        need(sha(keyring)==self.o["owner_keyring_sha256"],"HF100_OWNER_KEYRING_DRIFT")
        return {"status":sref,"owner_keyring":kref},{"owner_keyring":keyring}
    def comments(self):
        # Full issue comment census, not an operator-provided PASS.
        q=self.call("mcp__GitHub__fetch_issue_comments",{"repo_full_name":REPOSITORY,"issue_number":31})
        need(isinstance(q.get("comments"),list),"HF100_WITNESS_CENSUS_DENIED")
        return q["comments"]
    def marker(self,name,digest):
        return "HF100_NATIVE_RECEIPT_V2 target=retained-oid16397 phase="+name+" sha256="+digest
    def phase_comments(self,name):
        prefix=self.marker(name,"")
        return [x for x in self.comments() if isinstance(x.get("body"),str) and x["body"].startswith(prefix)]
    def absent(self):
        self.census(self.cust["folder_id"],list(self.cust["phases"].values()))
        for name,d in self.cust["phases"].items():
            raw,_=self.pinned(d,self.cust["folder_id"])
            need(raw==b"" and not self.phase_comments(name),"HF100_DOCS_PRIOR_EXECUTION_NO_RETRY")
    def read(self,name):
        need(name in self.written,"HF100_DOCS_UNTRACKED_PHASE_NO_RETRY")
        self.census(self.cust["folder_id"],list(self.cust["phases"].values()))
        raw,ref=self.read_doc(self.cust["phases"][name],self.cust["folder_id"])
        comments=self.phase_comments(name)
        need(ref==self.written[name] and len(comments)==1 and comments[0].get("body")==self.marker(name,ref["sha256"]) and comments[0].get("id")==self.witnesses[name],"HF100_DOCS_OR_WITNESS_DRIFT")
        return raw,{**ref,"witness_id":self.witnesses[name]}
    def put_once(self,name,raw):
        need(name in PHASE_NAMES and name not in self.attempted and name not in self.written and isinstance(raw,bytes) and len(raw)<=1048576,"HF100_DOCS_PHASE_WRITE_DENIED")
        self.census(self.cust["folder_id"],list(self.cust["phases"].values()))
        d=self.cust["phases"][name];before,_=self.pinned(d,self.cust["folder_id"])
        need(before==b"" and not self.phase_comments(name),"HF100_DOCS_PRIOR_EXECUTION_NO_RETRY")
        self.attempted.add(name)
        result=self.call("mcp__Google_Drive__batch_update_document",{"document_id":d["id"],"write_control":{"requiredRevisionId":d["revision_id"]},"requests":[{"insertText":{"location":{"index":1},"text":raw.decode("utf-8")}}]})
        need(result.get("documentId")==d["id"],"HF100_DOCS_WRITE_UNCERTAIN_NO_RETRY")
        got,ref=self.read_doc(d,self.cust["folder_id"])
        need(got==raw and ref["revision_id"]!=d["revision_id"] and ref["drive_revision_id"]!=d["drive_revision_id"],"HF100_DOCS_WRITE_READBACK_DENIED")
        need(not self.phase_comments(name),"HF100_WITNESS_PRIOR_EXECUTION_NO_RETRY")
        w=self.call("mcp__GitHub__add_comment_to_issue",{"repo_full_name":REPOSITORY,"pr_number":31,"comment":self.marker(name,ref["sha256"])})
        need(type(w.get("id")) is int,"HF100_WITNESS_WRITE_UNCERTAIN_NO_RETRY")
        self.written[name]=ref;self.witnesses[name]=w["id"]
        read,receipt=self.read(name)
        need(read==raw,"HF100_DOCS_WRITE_READBACK_DENIED")
        return receipt

def verify_source(order,github_read):
    """Read GitHub exact accepted source, pinned native successor and CI using
    authenticated connector metadata; never trust a supplied success boolean."""
    ref=order["installer_source_commit"];root="/repos/Anurag-5792/Hubblefly-FacilityOS"
    def gh(path):return github_read(root+path)
    commit=gh("/git/commits/"+ref)
    need(commit.get("sha")==ref and commit.get("tree",{}).get("sha")==order["installer_source_tree"],"HF100_NATIVE_SOURCE_TREE_DRIFT")
    comparison=gh("/compare/"+FROZEN+"..."+ref)
    allowed={"tools/hf100-native-transport/native-statements.mjs","tools/hf100-native-transport/native-statements.test.mjs",RUNNER_PATH,
             "tests/test_hf100_native_integration.py","tests/postgres/hf100_native_connector_fixture.py",WORKFLOW,"review-candidates/hf100-native/policy.json","review-candidates/hf100-native/README.md"}
    files=comparison.get("files",[])
    need(comparison.get("merge_base_commit",{}).get("sha")==FROZEN and files and len(files)<50 and all(x["filename"] in allowed for x in files),"HF100_NATIVE_FROZEN_SOURCE_DRIFT")
    # Pin local executable and helper to the exact remote Git blobs before any
    # SQL assembly. All original SQL also receives accepted V1 byte checks.
    for path in (RUNNER_PATH,"tools/hf100-native-transport/native-statements.mjs","review-candidates/hf100-native/policy.json",
                 "tools/hft_roles_only_install_100.py","tools/hf100_registry.py","tools/hf100_control.py","tools/hft_roles_only_install_094.py","tools/hft_roles_only_install_094_v2.py"):
        obj=gh("/contents/"+path+"?ref="+ref)
        raw=(ROOT/path).read_bytes()
        import hashlib
        need(obj.get("sha")==hashlib.sha1(("blob %d\0"%len(raw)).encode()+raw).hexdigest(),"HF100_NATIVE_EXECUTABLE_SOURCE_DRIFT")
    for field,marker,pin_field,identity in (
        ("security","HF100_NATIVE_METHOD_SECURITY=ACCEPT","security_acceptance_sha256","HEAD="+ref),
        ("key_policy","HF094_OWNER_KEY_POLICY=ACCEPT","key_policy_sha256","FINGERPRINT="+v2.OWNER)):
        comment=gh("/issues/comments/"+str(order[field+"_comment_id"]))
        body=comment.get("body")
        need(comment.get("html_url")==order[field+"_ref"] and isinstance(body,str) and sha(body.encode())==order[pin_field] and marker in body.splitlines() and identity in body.splitlines(),"HF100_NATIVE_ACCEPTANCE_REFERENCE_DRIFT")
        if field=="key_policy":need("VALID_UNTIL="+v2.MAX_VALIDITY in body.splitlines(),"HF100_NATIVE_KEY_POLICY_WINDOW")
    run=gh("/actions/runs/"+str(order["ci_run_id"]))
    jobs=gh("/actions/runs/"+str(order["ci_run_id"])+"/attempts/"+str(run["run_attempt"])+"/jobs?per_page=100")
    return v2.check_ci_run(run,jobs,ref,WORKFLOW,("Verify frozen source and native transport guards","Verify accepted native PostgreSQL campaign reference"))
def stable_catalog(c):
    # Restored compute has a different backend address; all other catalog and
    # effective privilege details must match, including SQL database OID.
    return {k:v for k,v in c.items() if k!="address"}
def recovery_proof(order,base,observed):
    """Validate actual independently collected provider and SQL evidence.
    A snapshot of the pre-claim empty target is sufficient for recovery ONLY
    under the separately signed native method contract. The independent Drive
    claim remains the replay witness even if a database is restored.
    """
    exact(observed,("snapshot","restore_branch","restore_endpoint","restore_database","restore_catalog","parent_siblings","restore_siblings"))
    p=order["recovery"];t=h.v1.TARGET;s=observed["snapshot"];b=observed["restore_branch"];e=observed["restore_endpoint"];d=observed["restore_database"]
    need(s.get("id")==p["snapshot_id"] and s.get("source_branch_id")==t["branch"] and s.get("manual") is True and s.get("expires_at")==p["expires_at"] and utc(s["expires_at"])>=utc(order["expires_at"]) and clock()<utc(s["expires_at"]),"HF100_NATIVE_SNAPSHOT_NOT_CURRENT")
    need(b.get("id")==p["restore_branch_id"] and b.get("project_id")==t["project"] and b.get("default") is False and b.get("primary") is False and b.get("current_state")=="ready" and b.get("restore_status")=="restored" and b.get("restored_from")==p["snapshot_id"] and b.get("restored_as")==t["branch"] and utc(b["expires_at"])>=utc(order["expires_at"]),"HF100_NATIVE_ISOLATED_RESTORE_DENIED")
    need(e.get("id")==p["restore_endpoint_id"] and e.get("project_id")==t["project"] and e.get("branch_id")==p["restore_branch_id"] and e.get("disabled") is False and e.get("type")=="read_write","HF100_NATIVE_RESTORE_ENDPOINT_DENIED")
    need(d.get("id")==p["restore_database_id"] and d.get("id")!=order["provider_database_id"] and d.get("branch_id")==p["restore_branch_id"] and d.get("name")==t["database"] and d.get("owner_name")==t["installer"],"HF100_NATIVE_RESTORE_DATABASE_DENIED")
    restored=observed["restore_catalog"]
    need(stable_catalog(restored)==stable_catalog(base),"HF100_NATIVE_RESTORE_CATALOG_MISMATCH")
    # No whole-branch restore; verify the sibling inventory source is preserved.
    siblings=observed["parent_siblings"]
    need(isinstance(siblings,dict) and set(siblings)=={"item_candidates","opening_observations","source_rows","snapshots","grants","change_events","rename_events"} and siblings==observed["restore_siblings"],"HF100_NATIVE_SIBLING_RECOVERY_MISMATCH")
    for value in siblings.values():
        exact(value,("count","sha256"));need(type(value["count"]) is int and value["count"]>=0 and pin(value["sha256"]),"HF100_NATIVE_SIBLING_DIGEST_DENIED")
    # Hash the stable evidence, not mutable endpoint state timestamps. This
    # exact digest is pinned in the signed native order.
    evidence={"snapshot_id":s["id"],"snapshot_created_at":s["created_at"],"snapshot_expires_at":s["expires_at"],
      "restore_branch":b["id"],"restore_parent_lsn":b["parent_lsn"],"restore_endpoint":e["id"],"restore_database":d["id"],
      "catalog_sha256":sha(canonical(stable_catalog(base))),"siblings":siblings,
      "whole_branch_rewind_authorized":False,"portable_encrypted_backup":False,"provider_admin_immutable":False}
    need(sha(canonical(evidence))==p["proof_sha256"],"HF100_NATIVE_RECOVERY_PROOF_PIN_DRIFT")
    return evidence

def guarded_native(pg,custody,order,key,ci_result,authorize,recovery_read,sql,plan):
    # Private integration core; the public entry function below verifies the
    # genuine signature and current source/CI before calling this.
    authorize();custody.absent()
    provider=pg.provider();base,wire=pg.wire();v2.fresh(base,pg.target)
    registry.eligible(base["registry_privileges"],pg.target)
    need(sha(canonical(base))==order["baseline_sha256"],"HF100_SIGNED_BASELINE_DRIFT")
    evidence=recovery_proof(order,base,recovery_read())
    authorize();need(pg.provider()==provider,"HF100_NATIVE_PROVIDER_DRIFT")
    attempt=str(uuid.uuid4())
    claim=control.seal(key,order,attempt,"CLAIM",None,{"transport":"NEON_NATIVE","provider":provider,"baseline_sha256":sha(canonical(base)),"recovery_sha256":sha(canonical(evidence))})
    raws=[];refs={};claimed=False;ddl=False;committed=False
    try:
        anchor=custody.put_once("claim.json",claim);refs["claim.json"]=anchor
        authorize();pg.claim(base,claim);claimed=True;raws.append(claim)
        cat,wire=pg.wire();registry.check_delta(base,cat)
        shape=h.verify_chain(pg,custody,key,raws,refs)
        # Unlike V3, this receipt records the actual provider recovery proof,
        # not a fake target-backup.pgp or a claimed encrypted dump.
        capture=control.seal(key,order,attempt,"BACKUP_CAPTURE",sha(claim),{"method":"NEON_SNAPSHOT_ISOLATED_RESTORE","evidence":evidence})
        capture_ref=custody.put_once("backup-capture.json",capture)
        need(custody.read("backup-capture.json")== (capture,capture_ref),"HF100_NATIVE_CAPTURE_READBACK_DENIED")
        again,_=pg.wire();need(again==cat and h.verify_chain(pg,custody,key,raws,refs)==shape,"HF100_NATIVE_PREPARE_DRIFT")
        auth=authorize();need(pg.provider()==provider and recovery_proof(order,base,recovery_read())==evidence,"HF100_NATIVE_RECOVERY_DRIFT")
        prepared=control.seal(key,order,attempt,"PREPARED",sha(claim),{"claim":anchor,"ci":ci_result,"authority":auth,"wire":wire,"recovery":capture_ref,"catalog_sha256":sha(canonical(cat))})
        pref=custody.put_once("prepared.json",prepared);refs["prepared.json"]=pref
        pg.append(prepared);raws.append(prepared)
        final_shape=h.verify_chain(pg,custody,key,raws,refs)
        final,_=pg.wire();need(final==cat,"HF100_PRE_DDL_BASELINE_DRIFT")
        raw,ref=custody.read("backup-capture.json");need(raw==capture and ref==capture_ref and control.unseal(key,raw)["previous_sha256"]==sha(claim),"HF100_NATIVE_RECOVERY_CUSTODY_DRIFT")
        authorize();need(pg.provider()==provider and recovery_proof(order,base,recovery_read())==evidence,"HF100_NATIVE_PRE_DDL_PROVIDER_OR_RECOVERY_DRIFT")
        statement=h.assemble(sql,plan,order,cat,final_shape,pref["sha256"],pg.target)
        ddl=True
        need(MARKER in pg.exec(statement).splitlines(),"HF100_COMMIT_UNCERTAIN_NO_RETRY")
        committed=True
        post=pg.exec("BEGIN READ ONLY;\nSET LOCAL search_path=pg_catalog,pg_temp;\n"+sql[h.v1.FILES[2]]+"\nCOMMIT;")
        need(post==MARKER and h.verify_chain(pg,custody,key,raws,refs)==final_shape,"HF100_POSTFLIGHT_UNCONFIRMED")
        terminal=control.seal(key,order,attempt,"TERMINAL",sha(prepared),{"state":"COMMITTED_CATALOG_READBACK","prepared":pref,"postflight_sha256":sha(post.encode()),"runtime_login_enabled":False})
        pg.append(terminal);raws.append(terminal);refs["terminal.json"]=custody.put_once("terminal.json",terminal)
        h.verify_chain(pg,custody,key,raws,refs)
        return refs["terminal.json"]
    except BaseException:
        state="COMMIT_OBSERVED_POSTFLIGHT_OR_CUSTODY_UNCONFIRMED" if committed else "SQL_OUTCOME_UNCERTAIN_NO_RETRY" if ddl else "FAILED_BEFORE_DDL_NO_RETRY"
        try:
            if claimed and len(raws)<3 and control.unseal(key,raws[-1])["phase"]!="TERMINAL":
                terminal=control.seal(key,order,attempt,"TERMINAL",sha(raws[-1]),{"state":state})
                pg.append(terminal);custody.put_once("terminal.json",terminal)
            elif not claimed:
                got,_=custody.read("claim.json")
                if got==claim:
                    terminal=control.seal(key,order,attempt,"TERMINAL",sha(claim),{"state":"CLAIM_UNCERTAIN_NO_DDL"})
                    custody.put_once("terminal.json",terminal)
        except BaseException:raise RuntimeError("HF100_TERMINAL_CUSTODY_UNCONFIRMED_NO_RETRY") from None
        raise RuntimeError("HF100_"+state) from None

def apply_native(*,raw,contract,signature,receipt_key,invoke,github_read,provider_read,transact,recovery_read):
    """Integration entrypoint; no caller-supplied 'accepted' flag or target.
    Trusted provider adapter and private custody connections are mandatory.
    No CLI, token export, fake fixture admission or automatic retries.
    """
    order=native_order(raw,contract)
    need(isinstance(receipt_key,bytes) and len(receipt_key)==32 and sha(receipt_key)==order["receipt_key_sha256"],"HF100_RECEIPT_KEY_PIN_DENIED")
    custody=MediatedDocsCustody(order,invoke)
    def authorize():
        refs,keys=custody.authority()
        verified=v2.verify_owner(raw,signature,keys["owner_keyring"],order)
        return {"control":refs,"owner":verified}
    authorize()
    ci_result=verify_source(order,github_read)
    _,sql,plan=h.inspect()
    pg=NativePg(h.v1.TARGET,order["provider_database_id"],provider_read,transact)
    return guarded_native(pg,custody,order,receipt_key,ci_result,authorize,recovery_read,sql,plan)
