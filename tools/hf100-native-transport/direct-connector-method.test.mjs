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
