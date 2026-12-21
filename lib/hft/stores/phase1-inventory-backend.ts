import {warmPgPool,cleanReadConnection,catalogSnapshot} from '../live/warm-pg.ts';
import {createHash} from 'node:crypto';
import {phase1InventoryProfileAdmitted} from '../live/employee-login-profile.ts';
import {assertEmployeeGatewayProfile} from '../live/employee-login-backend.ts';
import {assertVerifiedLiveTls} from '../live/live-tls.ts';
import {providerCompatibleCatalog,providerAdminOnly} from '../live/provider-crypto-admission.ts';
import {readEmployeeSession} from '../live/employee-login-session.ts';
import {EMPLOYEE_FUNCTION_PINS} from '../live/employee-login-pins.ts';
import {PHASE1_INVENTORY_PINS as pins} from './phase1-inventory-pins.ts';
import {inventoryReadActions,type InventoryCommand} from './phase1-inventory-contract.ts';
import type {RoleSqlPool,RoleSqlClient} from '../roles/role-postgres.ts';
type Env=Readonly<Record<string,string|undefined>>;
type Session=ReturnType<typeof readEmployeeSession>;
const login='hft_r1_phase1_inventory_np_login',owner='hft_r1_phase1_inventory_owner';
const ns='hft_phase1_inventory',dispatchSig=ns+'.dispatch_v1(jsonb,jsonb)';
const selects=['hft_phase1.dispatch_source_v1','hft.planning_bom_subject','hft.planning_bom_revision','hft.planning_bom_activation','hft.planning_bom_line','hft.employee','hft.legal_entity','hft.site','hft.warehouse','hft.item','hft.item_version_catalog','hft.location','hft.stock_hold','hft.stock_account','hft.stock_command','hft.stock_entry','hft.stock_command_seal','hft.stock_command_outcome','hft.audit_outbox','hft.audit_delivery','hft.serial_registry','hft.opening_count_session','hft.opening_count_line','hft_app_roles.scope_lock','hft_phase1.host_assignment','hft.supplier','hft.supplier_invoice','hft.supplier_invoice_line','hft.grn','hft.grn_line','hft.grn_partial_receipt','hft.invoice_line_receipt_reconstruction_v2','hft.material_issue','hft.material_issue_line','hft.material_return','hft.material_return_line','hft.employee_custody','hft_qr_media.label','hft_qr_media.label_event'];
const inserts=['hft.stock_command','hft.stock_entry','hft.stock_command_seal','hft.stock_command_outcome','hft.audit_outbox','hft.audit_delivery','hft.serial_registry','hft.opening_count_session','hft.opening_count_line','hft.supplier_invoice','hft.supplier_invoice_line','hft.grn','hft.grn_line','hft.grn_partial_receipt','hft.material_issue','hft.material_issue_line','hft.material_return','hft.material_return_line','hft.employee_custody'];
const accountInsert=['legal_entity_id','site_id','warehouse_id','item_code','product_version_code','location_key','batch_key','serial_key','condition','account_kind','custodian_employee_id','recipient_home_entity_id'];
const quote=(s:string)=>"'"+s+"'",list=(s:string[])=>s.map(quote).join(',');
const expected:Record<string,{sha256:string;args:string;definer:boolean;scoped:boolean}>={
 [ns+'.fulfil_v1']:{sha256:pins.fulfil,args:'jsonb, jsonb',definer:false,scoped:true},
 [ns+'.post_part_v1']:{sha256:pins.part,args:'jsonb, jsonb, jsonb',definer:false,scoped:true},
 [ns+'.dispatch_v1']:{sha256:pins.dispatch,args:'jsonb, jsonb',definer:true,scoped:true},
 [ns+'.assert_seal_v1']:{sha256:pins.seal,args:'uuid',definer:false,scoped:true},
 [ns+'.assert_account_version_v1']:{sha256:pins.account,args:'',definer:false,scoped:true},
 [ns+'.assert_leaf_v1']:{sha256:pins.leaf,args:'text, text, text',definer:false,scoped:true},
 [ns+'.freeze_opening_source_v1']:{sha256:pins.freeze,args:'',definer:false,scoped:true},
 [ns+'.assert_invoice_source_v1']:{sha256:pins.invoiceSource,args:'uuid',definer:false,scoped:true},
 [ns+'.assert_receipt_source_v1']:{sha256:pins.receiptSource,args:'uuid, integer',definer:false,scoped:true},
 [ns+'.freeze_receiving_v1']:{sha256:pins.freezeReceiving,args:'',definer:false,scoped:true},
 [ns+'.assert_custody_source_v1']:{sha256:pins.custodySource,args:'uuid',definer:false,scoped:true},
 [ns+'.freeze_custody_v1']:{sha256:pins.freezeCustody,args:'',definer:false,scoped:true},
 [ns+'.require_custody_reconstruction_v1']:{sha256:pins.custodyGate,args:'',definer:false,scoped:true},
 [ns+'.assert_serial_state_v1']:{sha256:pins.serialCheck,args:'text, text, text',definer:false,scoped:true},
 [ns+'.serial_state_gate_v1']:{sha256:pins.serialGate,args:'',definer:false,scoped:true},
 [ns+'.freeze_serial_identity_v1']:{sha256:pins.serialFreeze,args:'',definer:false,scoped:true},
 'hft.assert_grn_receipt_cumulative_v2':{sha256:pins.grnCumulative,args:'uuid',definer:false,scoped:false},
 [ns+'.deny_operation_change_v1']:{sha256:'602caae644ce9ea2c6df15e66f9fef011dd0d4e8aaf02bdb51bed5455146d75b',args:'',definer:false,scoped:true},
 'hft.enforce_stock_command_parent_v3':{sha256:pins.parent,args:'',definer:false,scoped:false},
 'hft.verify_stock_entry_account_v2':{sha256:pins.entry,args:'',definer:false,scoped:false},
 'hft.require_stock_command_seal_v1':{sha256:pins.requireSeal,args:'',definer:false,scoped:false},
 'hft.ops_a_assert_immutable_versioned_entry_v1':{sha256:pins.versionEntry,args:'',definer:false,scoped:true},
 'hft.ops_a_deny_versioned_account_identity_change_v1':{sha256:pins.versionAccount,args:'',definer:false,scoped:true},
 ...Object.fromEntries(Object.entries(pins.native).map(([n,sha256])=>['hft.'+n,{sha256,args:'',definer:false,scoped:false}]))
};
const inheritedContext="n.nspname='hft_employee_login' AND f.proname='employee_login_context_v1' AND oidvectortypes(f.proargtypes)='text, text, text, text, bigint, bigint'";
export function inventoryCatalogSql(e:Env,provider:boolean){
 const roleFence=provider?providerAdminOnly('r'):"NOT EXISTS(SELECT 1 FROM pg_auth_members m WHERE m.member=r.oid OR m.roleid=r.oid OR m.grantor=r.oid)";
 const sql="SELECT current_database() db,(SELECT oid::text FROM pg_database WHERE datname=current_database()) oid,current_user actor,session_user login,current_setting('server_version_num') version,pg_is_in_recovery() replica,current_setting('session_replication_role') replication,"+
 "(SELECT count(*)::int FROM pg_roles r WHERE r.rolname IN('"+owner+"','"+login+"') AND r.rolcanlogin=(r.rolname='"+login+"') AND NOT(r.rolinherit OR r.rolsuper OR r.rolcreatedb OR r.rolcreaterole OR r.rolreplication OR r.rolbypassrls) AND ("+roleFence+")) roles,"+
 "NOT has_database_privilege(current_user,current_database(),'CREATE') AND NOT has_database_privilege('"+owner+"',current_database(),'CREATE') AND has_schema_privilege(current_user,'"+ns+"','USAGE') AND NOT has_schema_privilege(current_user,'"+ns+"','CREATE,USAGE WITH GRANT OPTION') AND NOT EXISTS(SELECT 1 FROM pg_namespace n WHERE left(n.nspname,3)<>'pg_' AND n.nspname<>'information_schema' AND (has_schema_privilege(current_user,n.oid,'CREATE') OR n.nspname NOT IN('public','"+ns+"') AND has_schema_privilege(current_user,n.oid,'USAGE') OR n.nspname<>'"+ns+"' AND has_schema_privilege('"+owner+"',n.oid,'CREATE'))) schema_safe,"+
 "(SELECT count(*)::int FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace WHERE left(n.nspname,3)<>'pg_' AND n.nspname<>'information_schema' AND ((c.relkind IN('r','p','v','m','f') AND (has_table_privilege(current_user,c.oid,'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER,MAINTAIN') OR has_any_column_privilege(current_user,c.oid,'SELECT,INSERT,UPDATE,REFERENCES'))) OR (c.relkind='S' AND has_sequence_privilege(current_user,c.oid,'SELECT,USAGE,UPDATE')))) runtime_relations,"+
 "(SELECT count(*)::int FROM pg_proc f JOIN pg_namespace n ON n.oid=f.pronamespace WHERE left(n.nspname,3)<>'pg_' AND n.nspname<>'information_schema' AND f.oid<>to_regprocedure('"+dispatchSig+"') AND has_function_privilege(current_user,f.oid,'EXECUTE')) runtime_functions,"+
 "(SELECT count(*)::int FROM pg_proc f JOIN pg_namespace n ON n.oid=f.pronamespace WHERE left(n.nspname,3)<>'pg_' AND n.nspname NOT IN('information_schema','"+ns+"') AND NOT("+inheritedContext+") AND NOT(n.nspname='hft' AND f.proname='assert_grn_receipt_cumulative_v2' AND oidvectortypes(f.proargtypes)='uuid') AND has_function_privilege('"+owner+"',f.oid,'EXECUTE')) owner_functions,"+
 "(SELECT count(*)::int FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace WHERE left(n.nspname,3)<>'pg_' AND n.nspname NOT IN('information_schema','"+ns+"') AND ((c.relkind IN('r','p','v','m','f') AND (has_table_privilege('"+owner+"',c.oid,'UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER,MAINTAIN,SELECT WITH GRANT OPTION,INSERT WITH GRANT OPTION') OR has_table_privilege('"+owner+"',c.oid,'SELECT') AND n.nspname||'.'||c.relname NOT IN("+list(selects)+") OR has_table_privilege('"+owner+"',c.oid,'INSERT') AND n.nspname||'.'||c.relname NOT IN("+list(inserts)+"))) OR (c.relkind='S' AND (has_sequence_privilege('"+owner+"',c.oid,'SELECT,UPDATE,USAGE WITH GRANT OPTION') OR n.nspname||'.'||c.relname<>'hft.stock_entry_id_seq' AND has_sequence_privilege('"+owner+"',c.oid,'USAGE'))))) owner_tables,"+
 "(SELECT count(*)::int FROM pg_attribute a JOIN pg_class c ON c.oid=a.attrelid JOIN pg_namespace n ON n.oid=c.relnamespace WHERE a.attnum>0 AND NOT a.attisdropped AND c.relkind IN('r','p','v','m','f') AND left(n.nspname,3)<>'pg_' AND n.nspname NOT IN('information_schema','"+ns+"') AND (has_column_privilege('"+owner+"',c.oid,a.attnum,'REFERENCES,SELECT WITH GRANT OPTION,INSERT WITH GRANT OPTION,UPDATE WITH GRANT OPTION') OR has_column_privilege('"+owner+"',c.oid,a.attnum,'SELECT') AND n.nspname||'.'||c.relname NOT IN("+list(selects)+") OR has_column_privilege('"+owner+"',c.oid,a.attnum,'INSERT') AND n.nspname||'.'||c.relname NOT IN("+list(inserts)+") AND NOT(n.nspname||'.'||c.relname='hft.stock_account' AND a.attname IN("+list(accountInsert)+") OR n.nspname||'.'||c.relname='hft.employee' AND a.attname IN('legal_entity_id','employee_id','site_id','full_name','department','designation','active')) OR has_column_privilege('"+owner+"',c.oid,a.attnum,'UPDATE') AND NOT(n.nspname||'.'||c.relname='hft.stock_account' AND a.attname IN('qty_micro','version') OR n.nspname||'.'||c.relname='hft.stock_command' AND a.attname='id' OR n.nspname||'.'||c.relname='hft.supplier_invoice_line' AND a.attname='received_micro' OR n.nspname||'.'||c.relname='hft.grn' AND a.attname='status' OR n.nspname||'.'||c.relname='hft.grn_line' AND a.attname='accepted_micro' OR n.nspname||'.'||c.relname='hft.grn_partial_receipt' AND a.attname='id' OR n.nspname||'.'||c.relname IN('hft.material_issue','hft.material_return') AND a.attname='id' OR n.nspname||'.'||c.relname='hft.material_issue_line' AND a.attname='issue_id' OR n.nspname||'.'||c.relname='hft.material_return_line' AND a.attname='return_id' OR n.nspname||'.'||c.relname='hft.employee_custody' AND a.attname IN('returned_micro','version') OR n.nspname||'.'||c.relname='hft.serial_registry' AND a.attname IN('state','custodian_employee_id','version','warehouse_id','recipient_home_entity_id')))) owner_columns";
 return provider?providerCompatibleCatalog(sql,e,[{alias:'f',anchor:"has_function_privilege(current_user,f.oid,'EXECUTE')"},{alias:'f',anchor:"has_function_privilege('"+owner+"',f.oid,'EXECUTE')"}]):sql;
}
const triggers:ReadonlyArray<readonly[string,string,string,number,boolean]>= [
 ['hft_phase1_inventory.operation','phase1_inventory_immutable','deny_operation_change_v1',58,true],
 ['hft.stock_account','hf133_account_version_gate','assert_account_version_v1',21,false],
 ['hft.stock_entry','hf133_entry_version_gate','assert_account_version_v1',5,false],
 ['hft.opening_count_session','hf133_opening_session_immutable','freeze_opening_source_v1',27,true],
 ['hft.opening_count_line','hf133_opening_line_immutable','freeze_opening_source_v1',27,true],
 ['hft.stock_account','ops_a_account_identity_version_immutable_v1','ops_a_deny_versioned_account_identity_change_v1',27,false],
 ['hft.stock_entry','ops_a_entry_version_commit_gate_v1','ops_a_assert_immutable_versioned_entry_v1',5,false],
 ['hft.stock_command','stock_command_scoped_parent_v3','enforce_stock_command_parent_v3',7,false],
 ['hft.stock_entry','stock_entry_account_identity_v2','verify_stock_entry_account_v2',7,false],
 ['hft.stock_command','stock_command_requires_seal_v1','require_stock_command_seal_v1',5,false],
 ['hft.stock_entry','balanced_stock_command','require_balanced_command',5,false],
 ['hft.stock_command','command_requires_entries','require_command_entries',5,false],
 ['hft.stock_command','command_requires_completion','require_command_completion',5,false],
 ['hft.stock_account','stock_account_reconstruction_v2','assert_account_reconstruction_v2',17,false],
 ['hft.stock_account','stock_account_insert_reconstruction_v2','assert_account_reconstruction_v2',5,false],
 ['hft.stock_entry','stock_entry_reconstruction_v2','assert_account_reconstruction_v2',5,false],
 ['hft.stock_entry','block_stock_entry_after_seal_v1','block_postseal_entry_insert_v1',7,false],
 ['hft.stock_command','no_stock_command_change','deny_fact_mutation',27,false],
 ['hft.stock_entry','no_stock_entry_change','deny_fact_mutation',27,false],
 ['hft.stock_command_seal','immutable_stock_command_seal_v1','deny_fact_mutation',27,false],
 ['hft.stock_account','immutable_stock_account_identity_v1','deny_stock_account_identity_change_v1',27,false],
 ['hft.stock_command_outcome','no_stock_command_outcome_change','deny_fact_mutation',27,false],
 ['hft.audit_outbox','no_audit_outbox_change','deny_fact_mutation',27,false],
 ['hft.supplier_invoice','hf134_invoice_identity','freeze_receiving_v1',27,true],
 ['hft.supplier_invoice_line','hf134_invoice_line_identity','freeze_receiving_v1',27,true],
 ['hft.grn','hf134_grn_identity','freeze_receiving_v1',27,true],
 ['hft.grn_line','hf134_grn_line_identity','freeze_receiving_v1',27,true],
 ['hft.supplier_invoice_line','invoice_line_reconstruction_v2','verify_invoice_line_reconstruction_v2',17,false],
 ['hft.supplier_invoice_line','invoice_line_insert_reconstruction_v2','verify_invoice_line_reconstruction_v2',5,false],
 ['hft.stock_command','posted_receipt_reconstruction_v2','verify_posted_invoice_receipt_v2',5,false],
 ['hft.grn_line','grn_line_requires_posted_receipts_v2','enforce_grn_cumulative_trigger_v2',29,false],
 ['hft.grn','grn_header_requires_posted_receipts_v2','enforce_grn_cumulative_trigger_v2',21,false],
 ['hft.grn_partial_receipt','physical_receipt_requires_posting_consistency_v2','enforce_grn_cumulative_trigger_v2',29,false],
 ['hft.stock_command','stock_command_receipt_counter_v2','enforce_grn_cumulative_trigger_v2',5,false],
 ['hft.grn_partial_receipt','posted_receipt_immutable_v1','deny_posted_receipt_mutation_v1',27,false],
 ['hft.grn_line','posted_grn_line_immutable_v1','deny_posted_grn_line_rewrite_v1',27,false],
 ['hft.grn','posted_grn_header_immutable_v1','deny_posted_grn_header_rewrite_v1',27,false],
 ['hft.supplier_invoice_line','posted_invoice_line_immutable_v1','deny_posted_invoice_line_rewrite_v1',27,false],
 ['hft.supplier_invoice','posted_invoice_header_immutable_v1','deny_posted_invoice_header_rewrite_v1',27,false],
 ['hft.material_issue','hf135_issue_immutable','freeze_custody_v1',27,true],
 ['hft.material_issue_line','hf135_issue_line_immutable','freeze_custody_v1',27,true],
 ['hft.material_return','hf135_return_immutable','freeze_custody_v1',27,true],
 ['hft.material_return_line','hf135_return_line_immutable','freeze_custody_v1',27,true],
 ['hft.employee_custody','hf135_custody_identity','freeze_custody_v1',27,true],
 ['hft.employee_custody','hf135_custody_reconstruction','require_custody_reconstruction_v1',21,false],
 ['hft.serial_registry','hf137_serial_registry_reconstruction','serial_state_gate_v1',21,false],
 ['hft.stock_account','hf137_serial_account_reconstruction','serial_state_gate_v1',21,false],
 ['hft.serial_registry','hf137_serial_identity','freeze_serial_identity_v1',27,true],
 ['hft.material_return_line','material_return_line_origin_v3','enforce_original_issue_line_v3',23,false]
];
export async function admitInventoryCatalog(c:RoleSqlClient,e:Env,target:{db:string;oid:string;provider:boolean}){
 const [r,f,t]=await catalogSnapshot(c,[{sql:inventoryCatalogSql(e,target.provider)},
{sql:"SELECT n.nspname||'.'||p.proname AS name,p.prosrc body,oidvectortypes(p.proargtypes) args,pg_get_userbyid(p.proowner) owner,p.prosecdef definer,p.provolatile volatility,p.proconfig config,has_function_privilege(current_user,p.oid,'EXECUTE') executable,has_function_privilege(current_user,p.oid,'EXECUTE WITH GRANT OPTION') grantable,EXISTS(SELECT 1 FROM aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) a WHERE a.grantee=0) public_access FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname=$1 OR n.nspname||'.'||p.proname=ANY($2) OR (n.nspname='hft_employee_login' AND p.proname='employee_login_context_v1' AND oidvectortypes(p.proargtypes)='text, text, text, text, bigint, bigint') ORDER BY 1",values:[ns,Object.keys(expected)]},
{sql:"SELECT n.nspname||'.'||cl.relname AS relation,t.tgname name,t.tgenabled enabled,t.tgtype::int type,p.proname fn,t.tgqual IS NULL AND t.tgnargs=0 exact,t.tgdeferrable deferrable,t.tginitdeferred deferred FROM pg_trigger t JOIN pg_class cl ON cl.oid=t.tgrelid JOIN pg_namespace n ON n.oid=cl.relnamespace JOIN pg_proc p ON p.oid=t.tgfoid WHERE NOT t.tgisinternal AND n.nspname||'.'||cl.relname=ANY($1)",values:[[...new Set(triggers.map(x=>x[0]))]]}]);
 const x=r.rows[0];
 if(r.rows.length!==1||x.db!==target.db||x.oid!==target.oid||x.actor!==login||x.login!==login||x.version!=='180007'||x.replica!==false||x.replication!=='origin'||x.roles!==2||x.schema_safe!==true||x.runtime_relations!==0||x.runtime_functions!==0||x.owner_functions!==0||x.owner_tables!==0||x.owner_columns!==0||target.provider&&(x.crypto_safe!==true||x.crypto_present!==true||x.secret_safe!==true))throw Error('HF133_CATALOG_DENIED');
 
 if(f.rows.length!==Object.keys(expected).length+1)throw Error('HF133_FUNCTION_COUNT_DENIED');
 for(const v of f.rows){
  if(v.public_access!==false||v.grantable!==false||v.executable!==(v.name===ns+'.dispatch_v1'))throw Error('HF133_FUNCTION_ACL_DENIED');
  if(v.name==='hft_employee_login.employee_login_context_v1'){
   if(v.owner!=='hft_r1_employee_login_owner'||v.definer!==true||typeof v.body!=='string'||createHash('sha256').update(v.body).digest('hex')!==EMPLOYEE_FUNCTION_PINS.employee_login_context_v1.sha256)throw Error('HF133_IDENTITY_PIN_DENIED');
   continue;
  }
  const p=expected[String(v.name)];
  const digest=typeof v.body==='string'?createHash('sha256').update(v.body).digest('hex'):'';
  const named=v.name===ns+'.dispatch_v1'&&digest==='c93760a49b04403d9d5a66390827eeb5f75e045aeafe1039c91a0d3796aaaa20';
  const operational=v.name===ns+'.fulfil_v1'&&digest==='26b88952b45a54910af10d5321591e8028875aac95d0dd15dd46d6b6c6430ce6';
  if(!p||(!operational&&!named&&digest!==p.sha256)||v.args!==p.args||v.definer!==p.definer||v.volatility!=='v'||(p.scoped&&JSON.stringify(v.config)!=='["search_path=pg_catalog, pg_temp"]')||(String(v.name).startsWith(ns+'.')&&v.owner!==owner))throw Error('HF133_FUNCTION_PIN_DENIED:'+String(v.name));
 }
 
 for(const [relation,name,fn,type,always] of triggers){
  const v=t.rows.find(x=>x.relation===relation&&x.name===name);
  if(!v||v.fn!==fn||v.type!==type||v.exact!==true||v.enabled!==(always?'A':'O')||((type===5||type===17||type===21||type===29)&&(v.deferrable!==true||v.deferred!==true)))throw Error('HF133_TRIGGER_PIN_DENIED:'+name);
 }
}
function envelope(a:Session){return {legalEntityId:a.legalEntityId,employeeId:a.employeeId,subject:a.subject,personId:a.personId,siteId:a.siteId,employeeVersion:String(a.employeeVersion),loginVersion:String(a.loginVersion),sessionId:a.jti,expiresAt:String(a.exp)};}
const read=(p:InventoryCommand)=>inventoryReadActions.includes(p.action as typeof inventoryReadActions[number]);
export async function executeInventoryOnPool(pool:RoleSqlPool,a:Session,p:InventoryCommand,admit:(c:RoleSqlClient)=>Promise<void>){
 const actor=envelope(a);let committing=false;
 async function one(q:InventoryCommand){
  const reading=read(q),c=await pool.connect();let begun=false,commitStarted=false,reuse=false;
  try{
   await admit(c);await c.query("SET lock_timeout='2500ms'");
   const lock=await c.query<{pid:number}>((reading?'SELECT pg_advisory_lock_shared':'SELECT pg_advisory_lock')+'(1212568624,77),pg_backend_pid() AS pid');
   const pid=lock.rows[0]?.pid;if(lock.rows.length!==1||!Number.isSafeInteger(pid))throw Error('HF133_FENCE_DENIED');
   await c.query(reading?'BEGIN ISOLATION LEVEL REPEATABLE READ READ ONLY':'BEGIN ISOLATION LEVEL SERIALIZABLE');begun=true;await admit(c);
   const held=await c.query<{ok:boolean}>("SELECT pg_backend_pid()=$1 AND EXISTS(SELECT 1 FROM pg_locks WHERE locktype='advisory' AND pid=pg_backend_pid() AND database=(SELECT oid FROM pg_database WHERE datname=current_database()) AND classid=1212568624::oid AND objid=77::oid AND objsubid=2 AND mode=$2 AND granted) ok",[pid,reading?'ShareLock':'ExclusiveLock']);
   if(held.rows.length!==1||held.rows[0].ok!==true||a.exp<=Date.now()/1000)throw Error('HF133_FENCE_DENIED');
   const r=await c.query<{value:Record<string,unknown>}>('SELECT hft_phase1_inventory.dispatch_v1($1::jsonb,$2::jsonb) AS value',[JSON.stringify(actor),JSON.stringify(q)]);
   const v=r.rows[0]?.value;if(r.rows.length!==1||!v||typeof v!=='object')throw Error('HF133_RESULT_DENIED');
   if(!reading&&(v.state!=='COMMITTED'||v.requestId!==q.requestId||v.action!==q.action||v.code!==q.code||v.kind!=='INVENTORY'))throw Error('HF133_RESULT_DENIED');
   if(a.exp<=Date.now()/1000)throw Error('HF133_SESSION_DENIED');
   if(q.action==='SHIP'&&!/^HFTD\/\d{4}\/\d{6}$/.test(String(v.reference)))throw Error('HF198_NOT_READY');
   if(!reading){committing=true;commitStarted=true;}
   await c.query('COMMIT');begun=false;if(reading)reuse=await cleanReadConnection(c,pid);return v;
  }catch(err){if(begun&&!commitStarted)try{await c.query('ROLLBACK');}catch{/* discarded */}throw err;}
  finally{c.release(!reuse);}
 }
 if(read(p))return one(p);
 let result:Record<string,unknown>|undefined;
 try{result=await one(p);}catch(err){if(!committing)throw err;}
 try{
  const got=await one({action:'RECONCILE',hostEntity:p.hostEntity,hostSite:p.hostSite,hostWarehouse:p.hostWarehouse,requestId:p.requestId});
  if(got.state!=='COMMITTED'||got.requestId!==p.requestId||got.action!==p.action||got.code!==p.code||got.kind!=='INVENTORY'||result&&JSON.stringify(result)!==JSON.stringify(got))throw Error('HF133_READBACK_DENIED');
  return {...got,durable:true};
 }catch{throw Error('HF133_COMMIT_UNCONFIRMED_NO_RETRY');}
}
export async function phase1Inventory(req:Request,e:Env,p:InventoryCommand){
 if(!phase1InventoryProfileAdmitted(e))throw Error('HF133_PROFILE_DENIED');
 assertEmployeeGatewayProfile(e);const a=readEmployeeSession(req,e),pwd=e.HFT_PHASE1_INVENTORY_PG_PASSWORD??'';
 if(pwd.length<16||pwd.length>4096||[e.HFT_EMPLOYEE_LOGIN_PG_PASSWORD,e.HFT_ROLE_PG_PASSWORD,e.HFT_STORES_PG_PASSWORD,e.HFT_PHASE1_DIRECT_PG_PASSWORD].includes(pwd))throw Error('HF133_CREDENTIAL_DENIED');
 const pool=warmPgPool('inventory',{host:e.HFT_ROLE_PG_HOST,port:5432,database:e.HFT_ROLE_PG_DATABASE,user:login,password:pwd,ssl:{rejectUnauthorized:true,servername:e.HFT_ROLE_PG_HOST,ca:e.HFT_ROLE_PG_CA_PEM,minVersion:'TLSv1.2'},max:1,connectionTimeoutMillis:4000,statement_timeout:12000,allowExitOnIdle:true});
 return executeInventoryOnPool(pool,a,p,async c=>{assertVerifiedLiveTls(c,e.HFT_ROLE_PG_HOST!,5432);await admitInventoryCatalog(c,e,{db:e.HFT_ROLE_PG_DATABASE!,oid:'16397',provider:true});});
}

