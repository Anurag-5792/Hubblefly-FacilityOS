/* HF100 direct exact retained SQL assembly from pinned accepted source. No writes. */
function sqlModule(c){
"use strict";
const {need,sha,canonical,hex,utf8,lit,equal,T}=c;
const OWNER="hft_r1_hf100_control_owner",TABLE="public.hf100_install_receipt",FN="public.hf100_append_receipt",LOCK="HFT:HF100:RETAINED:OID16397:ROLES_ONLY",ACTION="retained-oid16397-canonical-roles-only",MARKER="HF094_ROLES_ONLY_CATALOG_ACL_PASS";
const orderFiles=["10-role-bootstrap.sql","20-role-assignment.sql","90-catalog-acl-postflight.sql"];
const allowed=new Set([T.installer,"neon_superuser","neon_service","cloud_admin","pg_read_all_data","pg_write_all_data","pg_maintain"]);
const lock=()=>"SELECT pg_advisory_xact_lock(hashtextextended("+lit(LOCK)+",0));\n";
const identity=()=>c.identity(T);
const eqGate=(q,v,label)=>"DO $hf100_gate$ BEGIN IF ("+q.trim().replace(/;+$/,"")+")::jsonb IS DISTINCT FROM convert_from(decode('"+hex(utf8(canonical(v)))+"','hex'),'UTF8')::jsonb THEN RAISE EXCEPTION "+lit(label)+"; END IF; END $hf100_gate$;\n";
// This is a restricted reader of exact pinned Python string-concatenation expressions,
// not a Python interpreter. Only listed expressions may be interpolated.
function concat(expr,bindings){
 let s=expr.trim(),out="";const ks=Object.keys(bindings).sort((a,b)=>b.length-a.length);
 while(s.length){s=s.trimStart();if(!s)break;
 if(s.startsWith('"""')){let j=s.indexOf('"""',3);need(j>=3,"PY_LITERAL_UNTERMINATED");out+=s.slice(3,j);s=s.slice(j+3);continue}
 if(s.startsWith('"')){let m=s.match(/^"(?:\\.|[^"\\])*"/);need(m,"PY_LITERAL_INVALID");out+=JSON.parse(m[0]);s=s.slice(m[0].length);continue}
 if(/^[+()]/.test(s)){s=s.slice(1);continue}
 let k=ks.find(k=>s.startsWith(k));need(k,"UNSUPPORTED_FROZEN_TEMPLATE_TOKEN");out+=bindings[k];s=s.slice(k.length);
 }return out;
}
function fun(reg,n){const i=reg.indexOf("\ndef "+n+"(");need(i>=0,"FROZEN_FUNCTION_MISSING");const s=reg.slice(i+1);const j=s.indexOf("\ndef ",1);return j<0?s:s.slice(0,j)}
function returnExpr(s){const i=s.indexOf("\n    return ");need(i>=0,"FROZEN_RETURN_MISSING");return s.slice(i+12).trim().replace(/\n#.*$/s,"")}
async function load(){
 const bundleFile=await c.file("tools/hf100-native-transport/direct-connector-frozen-bundle.json","2e9a5fc8bb1516faa8c8eb7f67cb6255e496a55b");
 need(sha(bundleFile.content)==="0b04abfcf281ca1343d0d885075ed5b5a6d7eea8db3a11a75b15f74ba0e896cc","FROZEN_BUNDLE_DRIFT");
 const bundle=c.strict(bundleFile.content);need(bundle.source===c.BASE&&bundle.tree===c.TREE,"FROZEN_BUNDLE_SOURCE_DRIFT");
 const read=(path,digest)=>{const f=bundle.files[path];need(f&&sha(f.content)===digest,"FROZEN_BUNDLE_FILE_DRIFT:"+path);return f.content};
 const reg=read("tools/hf100_registry.py","4a78215bcdd05bd19da4f88d3b9dcfa769b13c0826b21a2b62fcbed016e8db8d"),v2=read("tools/hft_roles_only_install_094_v2.py","8cc38390499f22319347d7fa3d665dba5e134afc8090e2d531e00e885da4c27a");
 const extract=(s,k)=>{const i=s.indexOf(k+'=r"""\n');need(i>=0,"FROZEN_QUERY_NOT_FOUND");const a=s.slice(i+k.length+6),j=a.indexOf('"""');need(j>=0,"FROZEN_QUERY_NOT_FOUND");return a.slice(0,j).trim()};
 const pm=reg.match(/^PRIVILEGES=r"""([\s\S]*?)"""/m);need(pm,"FROZEN_PRIVILEGES_MISSING");const pr=pm[1],cat=extract(v2,"CATALOG").replace(/;$/,""),queries={catalog:"SELECT (("+cat+")::jsonb || jsonb_build_object('registry_privileges',("+pr+")))::text",shape:extract(reg,"SHAPE"),privileges:pr};
 const rm=JSON.parse(read("review-candidates/hf094-roles-only/manifest.json","351ff5621e79bc7120ead7895cc2bc35e4403684ef36495999708f9e3b7ddd85")),m=JSON.parse(read("db/migrations/manifest.v1.json","ce51d77af4db16b8d97dcbcc10cd0472ef806f7c581b16982f95f21120fa7355"));
 need(equal(rm.target,T)&&rm.login_enabled===false&&rm.stock_posting===false&&rm.owner_bootstrap===false&&equal(rm.files.map(x=>x.path),orderFiles),"FROZEN_ROLE_MANIFEST_DENIED");
 need(m.migrations.length===6&&m.migrations.every((x,i)=>x.version===i+1&&new RegExp("^"+String(i+1).padStart(4,"0")+"_hft_[a-z0-9_]+\\.sql$").test(x.file)),"CANONICAL_SEQUENCE_DENIED");
 const roleParts=rm.files.map(x=>{const p="review-candidates/hf094-roles-only/"+x.path;need(bundle.files[p]?.sha===x.git_blob,"ROLE_SQL_GIT_BLOB_DRIFT");return read(p,x.sha256)});
 const plan=m.migrations.map(x=>{const f=read("db/migrations/"+x.file,x.sha256),w=f.match(/^(?:\s*--[^\n]*\n)*\s*BEGIN;\s*([\s\S]*?)\s*COMMIT;\s*$/);need(w,"MIGRATION_WRAPPER_DENIED");return {...x,ddl:w[1]}});
 need(Object.keys(bundle.files).length===13,"FROZEN_BUNDLE_CENSUS");
 const body=concat(returnExpr(fun(reg,"body")),{"literal(target[\"installer\"])":lit(T.installer),"literal(target[\"database\"])":lit(T.database),"str(int(target[\"database_oid\"]))":String(T.database_oid),"literal(str(target[\"server_version_num\"]))":lit(String(T.server_version_num)),LOCK,TARGET_ACTION:ACTION});
 function baseGate(p){const ids=p.roles.map(x=>{need(/^\d+$/.test(x.oid),"ROLE_OID_DENIED");return x.oid}).join(",");need(ids,"PRIVILEGE_BASELINE_REQUIRED");const s=fun(reg,"baseline_gate");const line=s.match(/^    q=(.*)$/m);need(line,"BASELINE_TEMPLATE_DENIED");const q=concat(line[1],{ids,PRIVILEGES:queries.privileges});return eqGate(q,p,"HF100_PRIVILEGE_BASELINE_DRIFT")}
 function privilege(p){return concat(returnExpr(fun(reg,"privilege_gate")),{"baseline_gate(p)":baseGate(p),o:lit(OWNER),i:lit(T.installer),allowed:p.roles.filter(x=>allowed.has(x.rolname)).map(x=>lit(x.rolname)).join(",")||"NULL"})}
 const expected={relations:[{name:"hf100_install_receipt",kind:"r",owner:OWNER,acl:[OWNER+"=arwdDxtm/"+OWNER,T.installer+"=r/"+OWNER].sort(),rls:false,force_rls:false},{name:"hf100_install_receipt_pkey",kind:"i",owner:OWNER,acl:[],rls:false,force_rls:false}],types:[{name:"_hf100_install_receipt",owner:OWNER},{name:"hf100_install_receipt",owner:OWNER}],functions:[{name:"hf100_append_receipt",owner:OWNER,definer:true,config:["search_path=pg_catalog, pg_temp"],body,acl:[OWNER+"=X/"+OWNER,T.installer+"=X/"+OWNER].sort()}],columns:[["seq","integer"],["raw","text"],["sha","text"]].map(([name,type])=>({name,type,notnull:true,acl:null})),constraints:["PRIMARY KEY (seq)","CHECK (((seq >= 0) AND (seq <= 2)))","CHECK ((octet_length(raw) <= 1048576))","CHECK ((sha ~ '^[0-9a-f]{64}$'::text))"].sort(),indexes:["CREATE UNIQUE INDEX hf100_install_receipt_pkey ON public.hf100_install_receipt USING btree (seq)"],triggers:0,rules:0};
 const shapeFun=fun(reg,"shape_gate"),qExpr=shapeFun.slice(shapeFun.indexOf("\n    q=")+7,shapeFun.indexOf("\n    # Exact key"));const q=concat(qExpr,{"SHAPE.strip()":queries.shape});const shapeGate=concat(returnExpr(shapeFun),{q,"canonical(expected).hex()":hex(utf8(canonical(expected)))});
 function append(raw){return "SELECT "+FN+"(convert_from(decode('"+hex(utf8(raw))+"','hex'),'UTF8'),"+lit(sha(raw))+");\n"}
 function bootstrap(base,claim){return concat(returnExpr(fun(reg,"bootstrap")),{"lock()":lock(),"identity_gate(target)":identity(),"equality_gate(baseline_query,baseline,\"HF100_PRECLAIM_BASELINE_DRIFT\")":eqGate(queries.catalog,base,"HF100_PRECLAIM_BASELINE_DRIFT"),installer:'"'+T.installer+'"',OWNER,TABLE,FN,"body(target)":body,"privilege_gate(target,baseline[\"registry_privileges\"])":privilege(base.registry_privileges),"shape_gate(target)":shapeGate,"append_sql(claim)":append(claim)})}
 function stripRegistry(p){const ids=new Set(p.roles.filter(x=>x.rolname===OWNER).map(x=>x.oid));return {roles:p.roles.filter(x=>!ids.has(x.oid)),memberships:p.memberships.filter(x=>![x.roleid,x.member,x.grantor].some(i=>ids.has(i)))}}
 function delta(base,after){need(equal(base,{...after,user_objects:after.user_objects-5,registry_privileges:stripRegistry(after.registry_privileges)}),"REGISTRY_BASELINE_DELTA_DENIED")}
 function appendEnvelope(base,raw){return "BEGIN ISOLATION LEVEL SERIALIZABLE;\nSET LOCAL search_path=pg_catalog,pg_temp;\n"+privilege(base.registry_privileges)+shapeGate+append(raw)+"COMMIT;\n"}
 function shapeEnvelope(base){return "BEGIN READ ONLY;\nSET LOCAL search_path=pg_catalog,pg_temp;\n"+privilege(base.registry_privileges)+shapeGate+queries.shape+";\nCOMMIT;"}
 function verifyShape(shape,raws){const actual={...shape,functions:shape.functions.map(({definition,...rest})=>rest),constraints:[...shape.constraints].sort()};delete actual.rows;need(equal(actual,expected)&&equal(shape.rows,raws.map((raw,seq)=>({seq,raw,sha:sha(raw)}))),"REGISTRY_SHAPE_OR_CHAIN_DENIED")}
 function install(o,cat,shape,preparedSha){need(/^[0-9a-f]{64}$/.test(o.owner_order_sha256)&&/^[0-9a-f]{64}$/.test(preparedSha)&&/^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ$/.test(o.expires_at),"ADMISSION_PIN_DENIED");
 const parts=["BEGIN ISOLATION LEVEL SERIALIZABLE;","SET LOCAL search_path=pg_catalog,pg_temp;","SET LOCAL lock_timeout='5s';","SET LOCAL statement_timeout='60s';","SELECT pg_advisory_xact_lock(hashtextextended('HFT:R1:MIGRATIONS',0));","SET LOCAL hft.hf094_admitted='roles-only-v1';","SET LOCAL hft.hf094_order_sha256="+lit(o.owner_order_sha256)+";","SET LOCAL hft.hf094_technical_sha256="+lit(preparedSha)+";","SET LOCAL hft.hf094_expires_at="+lit(o.expires_at)+";",eqGate(queries.catalog,cat,"HF100_PRE_DDL_BASELINE_DRIFT")+lock()+identity()+privilege(stripRegistry(cat.registry_privileges))+shapeGate+eqGate(queries.shape,shape,"HF100_PREPARED_REGISTRY_DRIFT")+roleParts[0]];
 for(const p of plan)parts.push(p.ddl,"INSERT INTO hft.schema_revision(version,sha256,applied_by) VALUES ("+p.version+","+lit(p.sha256)+",current_user);");
 parts.push(roleParts[1],roleParts[2],"DO $$ BEGIN IF clock_timestamp()>=current_setting('hft.hf094_expires_at')::timestamptz THEN RAISE EXCEPTION 'HF094_ADMISSION_EXPIRED_BEFORE_COMMIT'; END IF; END $$;","COMMIT;");return parts.join("\n")+"\n"}
 function postflight(){return "BEGIN READ ONLY;\nSET LOCAL search_path=pg_catalog,pg_temp;\n"+roleParts[2]+"\nCOMMIT;"}
 return {queries,body,shapeGate,expected,bootstrap,appendEnvelope,shapeEnvelope,verifyShape,delta,install,postflight,plan,MARKER};
}
return {load};
}
return sqlModule(core);
