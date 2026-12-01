import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {spawnSync} from 'node:child_process';
import {createHash} from 'node:crypto';
const path='tools/hf100-native-transport/direct-connector-runner.js';
const source=readFileSync(path,'utf8');
const denied=new Proxy({}, {get(){throw Error('CONNECTOR_FORBIDDEN_IN_OFFLINE_TEST')}});
const r=new Function('tools','selfSource','ref',source)(denied,source,'0'.repeat(40));
const test=r.selftest();assert.equal(test.passed,true);
for(const s of test.stages) assert.ok(s.cost+2+(s.kind==='INTENT'?2:0)+8<=19, 'stage budget '+s.name);
const a=await r.offlineSql();
const base={database:'hft_r1_retained_masters_np077',user_objects:0,registry_privileges:{roles:[{oid:'16393',rolname:'hft_r1_retained_masters_np077_owner'},{oid:'10',rolname:'cloud_admin'}],memberships:[]}};
const raw='{"fixture":true}\n';
const shape={...a.expected,functions:a.expected.functions.map(x=>({...x,definition:'fixture placeholder'})),rows:[{seq:0,raw,sha:createHash('sha256').update(raw).digest('hex')}]};
const cat={...base,user_objects:5};
const order={owner_order_sha256:'a'.repeat(64),expires_at:'2026-12-01T03:00:00Z'};
const prepared='b'.repeat(64);
const py=`
import json, sys, importlib.util
from pathlib import Path
s=importlib.util.spec_from_file_location("frozen",Path("tools/hft_roles_only_install_100.py").resolve())
h=importlib.util.module_from_spec(s);s.loader.exec_module(h)
x=json.load(sys.stdin);r=h.registry;t=h.v1.TARGET
_,sql,plan=h.inspect()
base=x["base"];raw=x["raw"].encode();o=x["order"]
catalog=r.catalog_query(h.v2.CATALOG)
out={
"body":r.body(t),
"catalog":catalog,
"shapeGate":r.shape_gate(t),
"bootstrap":r.bootstrap(t,catalog,base,raw),
"append":"BEGIN ISOLATION LEVEL SERIALIZABLE;\\nSET LOCAL search_path=pg_catalog,pg_temp;\\n"+r.privilege_gate(t,base["registry_privileges"])+r.shape_gate(t)+r.append_sql(raw)+"COMMIT;\\n",
"shape":"BEGIN READ ONLY;\\nSET LOCAL search_path=pg_catalog,pg_temp;\\n"+r.privilege_gate(t,base["registry_privileges"])+r.shape_gate(t)+r.SHAPE.strip()+";\\nCOMMIT;",
"install":h.assemble(sql,plan,o,x["cat"],x["shape"],x["prepared"],t),
"post":"BEGIN READ ONLY;\\nSET LOCAL search_path=pg_catalog,pg_temp;\\n"+sql[h.v1.FILES[2]]+"\\nCOMMIT;"
}
print(json.dumps(out))
`;
const p=spawnSync('python3',['-c',py],{input:JSON.stringify({base,raw,order,cat,shape,prepared}),encoding:'utf8',maxBuffer:8*1024*1024});
if(p.status!==0)throw Error(p.stderr);
const expected=JSON.parse(p.stdout),actual={body:a.body,catalog:a.queries.catalog,shapeGate:a.shapeGate,bootstrap:a.bootstrap(base,raw),append:a.appendEnvelope(base,raw),shape:a.shapeEnvelope(base),install:a.install(order,cat,shape,prepared),post:a.postflight()};
for(const k of Object.keys(expected)){assert.equal(createHash('sha256').update(actual[k]).digest('hex'),createHash('sha256').update(expected[k]).digest('hex'),k+' exact byte parity');console.log(k+' exact-byte parity PASS')}
assert.equal(a.plan.length,6);
console.log('HF100_DIRECT_METHOD_OFFLINE_PARITY_PASS');

/* HF100-DIRECT-RECOVERY-01: actual Neon endpoint response includes 0.25 CU.
 * These are synthetic isolated restore identities; no fixture authority or writes.
 * Both provider observation stages use recoveryProvider -> projectRecoveryCheckpoint.
 */
const target={project:"wandering-cake-50222227",branch:"br-shiny-night-b3qgsj8t",installer:"hft_r1_retained_masters_np077_owner",database:"hft_r1_retained_masters_np077"};
const rp={snapshot_id:"snap-projection-fixture",restore_branch_id:"br-projection-fixture",restore_endpoint_id:"ep-projection-fixture",restore_database_id:935611,expires_at:"2026-12-01T03:00:00Z"};
const snapshots=[{id:rp.snapshot_id,source_branch_id:target.branch,manual:true,created_at:"2026-11-30T18:15:00.123Z",expires_at:rp.expires_at,full_size:1.5}];
const restoredBranch={id:rp.restore_branch_id,project_id:target.project,default:false,primary:false,current_state:"ready",restore_status:"restored",restored_from:rp.snapshot_id,restored_as:target.branch,expires_at:rp.expires_at,parent_lsn:"0/357AAF8",cpu_used_sec:0.25};
const endpoints=[{id:rp.restore_endpoint_id,project_id:target.project,branch_id:rp.restore_branch_id,host:"ep-projection-fixture.c-4.ap-southeast-1.aws.neon.tech",disabled:false,type:"read_write",autoscaling_limit_min_cu:0.25,autoscaling_limit_max_cu:0.25}];
const databases=[{id:rp.restore_database_id,branch_id:rp.restore_branch_id,name:target.database,owner_name:target.installer,unrelated_metric:0.25},{id:935612,branch_id:rp.restore_branch_id,name:"hft_inventory_intake_087",owner_name:target.installer}];
const now=Date.parse("2026-11-30T18:20:00Z"),deadline="2026-12-01T01:00:00Z";
const project=(ss=snapshots,b=restoredBranch,es=endpoints,ds=databases)=>r.projectRecoveryCheckpoint(rp,deadline,ss,b,es,ds,now);
const projected=project();
assert.deepEqual(Object.keys(projected.endpoint).sort(),["branch_id","disabled","host","id","project_id","type"]);
assert.equal(projected.snapshot.created_at,snapshots[0].created_at);
assert.equal(projected.branch.parent_lsn,restoredBranch.parent_lsn);
assert.equal(projected.endpoint.id,endpoints[0].id);
assert.equal(projected.database.id,databases[0].id);
assert.equal(projected.sibling.id,databases[1].id);
assert.ok(!JSON.stringify(projected).includes("0.25"));
for(const stage of ["recovery-provider","pre-ddl-recovery-provider"]){
 assert.ok(test.stages.some(s=>s.name===stage&&s.cost===4));
 assert.deepEqual(project(),projected);
 console.log(stage+" strict projection PASS");
}
assert.throws(()=>project(snapshots,{...restoredBranch,primary:true}),/ISOLATED_RESTORE_DENIED/);
assert.throws(()=>project(snapshots,restoredBranch,[{...endpoints[0],disabled:true}]),/RESTORE_PROVIDER_DENIED/);
assert.throws(()=>project(snapshots,restoredBranch,[{...endpoints[0],host:null}]),/RECOVERY_PROJECTION_FIELD_DENIED/);
assert.throws(()=>project(snapshots,restoredBranch,endpoints,[databases[0],{...databases[1],id:1.25}]),/RECOVERY_PROJECTION_FIELD_DENIED/);
console.log("HF100_DIRECT_RECOVERY_01_PROJECTION_PASS");

/* HF100-DIRECT-KEYPIN-02: fail CI on malformed or divergent owner trust pin.
 * This is the public-key SHA256 from accepted independent key-policy evidence;
 * no private authorization, receipt key, signature, or business data in CI.
 */
const enrolledKeyringSha256='c63b4eb76777addb7404bc4cb0a98e6620dacc4629f3b2eb3561dd58311842be';
const coreSource=readFileSync('tools/hf100-native-transport/direct-connector-core.js','utf8');
const core=new Function('tools',coreSource)(denied);
const standaloneSource=readFileSync('tools/hf100-native-transport/direct-connector-signature.js','utf8');
const standalone=new Function('core',standaloneSource)(core);
const integrated=new Function('tools',source.slice(0,source.indexOf('\nfunction sqlModule('))+'\nreturn signatureModule(core(tools));')(denied);
for(const verifier of [standalone,integrated]){
 assert.match(verifier.KEY_PIN,/^[0-9a-f]{64}$/);
 assert.equal(verifier.KEY_PIN,enrolledKeyringSha256);
 assert.equal(verifier.OWNER,'7C2FED6F5C4288AB5BA2662BC26C479D6885C73C');
 verifier.selftest();
}
const oldMalformed=standaloneSource.replace(enrolledKeyringSha256,'c63b4eb76777addb7404bc0a98e6620dacc4629f3b2eb3561dd58311842be');
assert.throws(()=>new Function('core',oldMalformed)(core).selftest(),/OWNER_KEY_PIN_FORMAT_DENIED/);
console.log('HF100_DIRECT_KEYPIN_02_EXACT_ENROLLED_PIN_PASS');
