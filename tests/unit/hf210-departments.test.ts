import {test} from 'node:test';
import assert from 'node:assert/strict';
import {price} from '../../lib/hft/procurement/plan.ts';
import {planningRelease,releaseRoute} from '../../lib/hft/procurement/profile.ts';

const item={item:'part',name:'Part',unit:'m',location:'lab',revision:'one',available:'1',incoming:'1',eta:'2027-01-01',asOf:'2026-12-28'};
const line={project:'prototype',item:'part',needBy:'2027-01-02',demand:'4',supplier:'vendor',quote:'quote',
 rate:'100',gst:'18',freight:'10',duePercent:'50',dueDate:'2026-12-29'};
test('department shortage, final freight, tax and payment share',()=>{
 const p=price(line,item);
 assert.equal(p.buy,'2.000');assert.equal(p.totalPaise,24600);assert.equal(p.duePaise,12300);
 assert.equal(price(line,{...item,eta:'2027-01-03'}).buy,'3.000');
 assert.equal(price({...line,demand:'2.125'},item).buy,'0.125');
 assert.equal(price({...line,demand:'3',gst:'0',freight:'0',rate:'1.01'},item).duePaise,51);
});
test('unknown supply, covered items, malformed prices and invalid dates stop payment',()=>{
 assert.throws(()=>price(line,{...item,incoming:null}));
 assert.throws(()=>price(line,{...item,available:'3'}));
 for(const patch of [{gst:'-1'},{rate:'-10'},{duePercent:'100.01'},{rate:'1e4'},{demand:'2.4444'},{needBy:'2027-02-29'}])
  assert.throws(()=>price({...line,...patch},item));
});
test('only the pinned navigation pilot is eligible on the production hostname',()=>{
 const env={HFT_PROCUREMENT_PROFILE:'HFT_NAVIGATION_PILOT_V1',HFT_LIVE_R1_PROFILE:'HFT_R1_PRODUCTION_LIVE_MASTERS_V1',
  VERCEL_GIT_COMMIT_SHA:'a'.repeat(40),HFT_PROCUREMENT_SOURCE_COMMIT:'a'.repeat(40),HFT_PROCUREMENT_ADMISSION_SHA256:'1'.repeat(64),
  VERCEL_ENV:'production',NODE_ENV:'production',HFT_ENVIRONMENT:'production',HFT_PUBLIC_ORIGIN:'https://work.hubblefly.com',
  HFT_LIVE_POSTING_ENABLED:'false',HFT_AUTH_SOURCE:'verified',HFT_OPERATIONS_SOURCE:'database'};
 assert.ok(releaseRoute('/login','GET',env));
 for(const path of ['/stores/direct','/mis','/api/hft/phase1-inventory','/api/hft/live-masters','/masters/live'])
  for(const method of ['GET','POST'])assert.equal(releaseRoute(path,method,env),false);
 for(const patch of [{HFT_PUBLIC_ORIGIN:'https://other.invalid'},{HFT_PROCUREMENT_PROFILE:'HFT_DEPARTMENTS_V1'},
  {HFT_LIVE_POSTING_ENABLED:'true'},{HFT_PROCUREMENT_SOURCE_COMMIT:'b'.repeat(40)},{HFT_EMPLOYEE_LOGIN_PROFILE:'preview'}])
  assert.equal(planningRelease({...env,...patch}),false);
});
