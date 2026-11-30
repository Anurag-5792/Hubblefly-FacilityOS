import importlib.util, unittest
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
s=importlib.util.spec_from_file_location("hf100_native",ROOT/"tools/hf100-native-transport/native-guarded.py")
n=importlib.util.module_from_spec(s);s.loader.exec_module(n)
class NativeTests(unittest.TestCase):
    def test_compiler_and_frozen_assembly(self):
        t=n.h.v1.TARGET
        statements=n.compile_transaction("BEGIN READ ONLY;\nSELECT 'a;b';\nCOMMIT;",t)
        self.assertEqual(statements[0],"SET TRANSACTION READ ONLY")
        self.assertIn("HF100_TARGET_IDENTITY_DENIED",statements[2])
        self.assertEqual(statements[-1],"SELECT 'a;b';")
        _,sql,plan=n.h.inspect()
        original=n.h.v1.build_transaction(sql,plan,"a"*64,"b"*64,"2026-12-01T00:00:00Z")
        compiled=n.compile_transaction(original,t)
        self.assertGreater(len(compiled),240)
        self.assertEqual(sum("INSERT INTO hft.schema_revision" in x for x in compiled),6)
        self.assertTrue(any(n.MARKER in x for x in compiled))
        for invalid in ("BEGIN;\nSELECT 1;\nCOMMIT;","BEGIN READ ONLY;\nCOMMIT;\nCOMMIT;"):
            with self.assertRaises(RuntimeError):n.compile_transaction(invalid,t)
    def test_strict_connector_results(self):
        good={"data":[{"rows":[],"totalRowCount":0,"truncated":False},{"rows":[{"v":"pass"}],"totalRowCount":1,"truncated":False}]}
        self.assertEqual(n.result_lines(good,2),"pass")
        for bad in ({"data":[]},{"data":[{"rows":[],"totalRowCount":1,"truncated":False}]},{"data":[{"rows":[{"a":"b","c":"d"}],"totalRowCount":1,"truncated":False}]},{"data":[{"rows":[],"totalRowCount":0,"truncated":True}]}):
            with self.assertRaises(RuntimeError):n.result_lines(bad,2 if not bad["data"] else 1)
    def test_native_adapter_exact_provider_selectors(self):
        t=n.h.v1.TARGET
        ep={"id":t["endpoint"],"project_id":t["project"],"branch_id":t["branch"],"host":t["host"],"disabled":False,"type":"read_write"}
        db={"id":860001,"branch_id":t["branch"],"name":t["database"],"owner_name":t["installer"]}
        called=[]
        def transact(payload):
            called.append(payload);return {"data":[{"rows":[],"totalRowCount":0,"truncated":False} for _ in payload["sql_statements"]]}
        p=n.NativePg(t,860001,lambda *args:(ep,[db]),transact)
        self.assertEqual(p.exec("BEGIN READ ONLY;\nSELECT 1;\nCOMMIT;"),"")
        self.assertEqual({k:called[0][k] for k in ("project_id","branch_id","compute_id","database_name","role_name")},{"project_id":t["project"],"branch_id":t["branch"],"compute_id":t["endpoint"],"database_name":t["database"],"role_name":t["installer"]})
        ep["branch_id"]="wrong"
        with self.assertRaises(RuntimeError):p.exec("BEGIN READ ONLY;\nSELECT 1;\nCOMMIT;")
        self.assertEqual(len(called),1)
    def test_unsigned_does_not_reach_provider(self):
        with self.assertRaises(Exception):n.apply_native(raw=b"{}",contract=b"{}",signature=b"",receipt_key=b"",invoke=lambda *_:self.fail('Docs reached'),github_read=lambda *_:self.fail("GitHub reached"),provider_read=lambda *_:self.fail("provider reached"),transact=lambda *_:self.fail("SQL reached"),recovery_read=lambda:self.fail("recovery reached"))
    def test_mediated_contract_rejects_legacy_and_duplicate_docs(self):
        import copy
        def doc(i):
            return {"id":"fixture_doc_"+str(i),"title":"fixture-"+str(i),"revision_id":"docs-rev-"+str(i),"drive_revision_id":"drive-rev-"+str(i),"sha256":n.sha(b"")}
        c={"control":{"folder_id":"fixture_control","owner_email":"owner@example.invalid","author_id":"revision-author","status":doc(1),"owner_keyring":doc(2)},"custody":{"folder_id":"fixture_custody","phases":{name:doc(i+3) for i,name in enumerate(n.PHASE_NAMES)}}}
        n.validate_docs_contract(c)
        for change in ("numeric","duplicate","nonblank","keyring"):
            bad=copy.deepcopy(c)
            if change=="numeric":bad["control"]["status"]["version"]="1"
            if change=="duplicate":bad["custody"]["phases"]["claim.json"]["id"]=bad["control"]["status"]["id"]
            if change=="nonblank":bad["custody"]["phases"]["claim.json"]["sha256"]="a"*64
            if change=="keyring":bad["control"]["recovery_keyring"]=doc(9)
            with self.assertRaises(RuntimeError):n.validate_docs_contract(bad)
    def test_mediated_write_once_and_digest_only(self):
        import copy
        d={"id":"fixture_doc_1","title":"claim","revision_id":"r1","drive_revision_id":"d1","sha256":n.sha(b"")}
        order={"control":{"owner_email":"owner@example.invalid","author_id":"author"},"custody":{"folder_id":"fixture_custody","phases":{"claim.json":d}}}
        calls=[];comments=[];state={"raw":b"","rev":"r1","drive":"d1"}
        def invoke(name,args):
            calls.append((name,copy.deepcopy(args)))
            if name.endswith("get_file_metadata"):
                return {"result":{"id":args["fileId"],"title":"claim","mime_type":n.DOC_MIME if args["fileId"]==d["id"] else n.FOLDER_MIME,"parent_ids":["fixture_custody"],"shared":False,"current_user_can_share":True,"permissions":[{"type":"user","role":"owner","emailAddress":"owner@example.invalid"}]}}
            if name.endswith("list_folder_page"):return {"result":{"files":[{"id":d["id"],"title":"claim","mime_type":n.DOC_MIME}]}}
            if name.endswith("get_document"):
                assert args["fields"]=="documentId,title,revisionId,tabs(tabProperties,documentTab(body(content)))"
                return {"result":{"documentId":d["id"],"title":"claim","revisionId":state["rev"],"body":None,"tabs":[{"tabId":"fixture_tab","parentTabId":None,"body":{"content":[{"paragraph":{"elements":[{"textRun":{"content":state["raw"].decode()+"\n"}}]}}]}}]}}
            if name.endswith("list_file_revisions"):return {"result":{"fileId":d["id"],"currentRevisionId":state["drive"],"revisions":[{"id":state["drive"],"lastModifyingUser":{"me":True,"emailAddress":"owner@example.invalid","permissionId":"author"}}]}}
            if name.endswith("fetch_issue_comments"):return {"result":{"comments":comments}}
            if name.endswith("batch_update_document"):
                assert args["write_control"]=={"requiredRevisionId":"r1"}
                state.update(raw=args["requests"][0]["insertText"]["text"].encode(),rev="r2",drive="d2")
                return {"result":{"documentId":d["id"]}}
            if name.endswith("add_comment_to_issue"):
                comments.append({"id":123,"body":args["comment"]})
                return {"result":{"id":123}}
            self.fail(name)
        c=n.MediatedDocsCustody(order,invoke)
        c.absent();raw=b"private fixture receipt"
        ref=c.put_once("claim.json",raw)
        self.assertEqual(c.read("claim.json"),(raw,ref))
        self.assertNotIn(raw.decode(),comments[0]["body"])
        with self.assertRaises(RuntimeError):c.put_once("claim.json",raw)
        state["rev"]="r3"
        with self.assertRaises(RuntimeError):c.read("claim.json")
        self.assertEqual(sum(name.endswith("batch_update_document") for name,_ in calls),1)
if __name__=="__main__":unittest.main()
