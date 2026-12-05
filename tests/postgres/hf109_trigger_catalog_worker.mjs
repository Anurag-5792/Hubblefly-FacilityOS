/** Actual installed-catalog witness using the application admission query.
 * Only the existing networkless HF108 disposable fixture is accepted.
 * Each hostile catalog mutation is transaction-local and rolled back.
 */
import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {admitCanonicalGrnTriggers} from '../../lib/hft/stores/grn-trigger-catalog.ts';
const [container,database]=process.argv.slice(2);
assert.match(container,/^hf108-[a-f0-9]{12}$/);
assert.equal(database,'hft_r1_disposable_hf108');
const meta=JSON.parse(execFileSync('docker',['inspect',container],{encoding:'utf8'}))[0];
assert.equal(meta.HostConfig.NetworkMode,'none');
assert.ok(!meta.HostConfig.PortBindings||Object.keys(meta.HostConfig.PortBindings).length===0);
function client(mutation=''){
 return {async query(sql){
  const script='BEGIN;\\n'+mutation+'\\nSET LOCAL ROLE hft_r1_grn_workflow_np_login;\\nSELECT COALESCE(json_agg(x),\'[]\'::json) FROM ('+sql+') x;\\nROLLBACK;';
  const out=execFileSync('docker',['exec','-i',container,'psql','-X','-Atq','-v','ON_ERROR_STOP=1','-U','postgres','-d',database],{input:script.replaceAll('\\n','\n'),encoding:'utf8'});
  return {rows:JSON.parse(out.trim())};
 }};
}
await admitCanonicalGrnTriggers(client());
const before='DROP TRIGGER p2_grn_revision ON hft.grn; ';
const create=(event,fn='hft.p2_bump_source_revision_v1',when='')=>'CREATE TRIGGER p2_grn_revision BEFORE '+event+' ON hft.grn FOR EACH ROW '+when+' EXECUTE FUNCTION '+fn+'();';
const cases=[
 ['wrong function identity','CREATE SCHEMA hf109_wrong; CREATE FUNCTION hf109_wrong.p2_bump_source_revision_v1() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RETURN NEW; END $$; '+before+create('UPDATE','hf109_wrong.p2_bump_source_revision_v1')],
 ['wrong event mask',before+create('INSERT OR UPDATE')],
 ['restricted update columns',before+create('UPDATE OF status')],
 ['conditional firing',before+create('UPDATE','hft.p2_bump_source_revision_v1','WHEN (NEW.status IS NOT NULL)')],
 ['replica-only firing','ALTER TABLE hft.grn ENABLE REPLICA TRIGGER p2_grn_revision;'],
 ['unexpected always firing','ALTER TABLE hft.grn ENABLE ALWAYS TRIGGER p2_grn_revision;'],
 ['disabled trigger','ALTER TABLE hft.grn DISABLE TRIGGER p2_grn_revision;']
];
for(const [name,sql] of cases){
 await assert.rejects(()=>admitCanonicalGrnTriggers(client(sql)),/HF107_CANONICAL_TRIGGER_DENIED/,name);
 await admitCanonicalGrnTriggers(client());
 console.log('HF109_TRIGGER_CATALOG_DENIED: '+name);
}
console.log('HF109_CANONICAL_TRIGGER_CATALOG=PASS; real PG catalog positive controls and seven negative cases; no retained changes');
