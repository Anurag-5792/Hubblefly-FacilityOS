import test from 'node:test';
import assert from 'node:assert/strict';
import {newRememberedCredential,parseRememberedCredential,issueRememberedCookie,shortAuthorizationExpiry,clearRememberedCookie,REMEMBERED_DEVICE_COOKIE,REMEMBERED_DEVICE_SECONDS} from '../../lib/hft/live/employee-remembered-device.ts';
import {scheduleSessionExpiry} from '../../app/session-expiry.ts';
test('remembered credential is independent and hashed, cookie is protected and expires exactly after 30 days',()=>{
 const a=newRememberedCredential(),b=newRememberedCredential(),at=1234567890;
 assert.notEqual(a.raw,b.raw);assert.notEqual(a.credential.digest,b.credential.digest);
 assert.equal(a.credential.digest.length,64);assert.deepEqual(parseRememberedCredential(REMEMBERED_DEVICE_COOKIE+'='+a.raw),a.credential);
 assert.match(issueRememberedCookie(a.raw,at+REMEMBERED_DEVICE_SECONDS,at),/; Path=\/; Secure; HttpOnly; SameSite=Lax; Max-Age=2592000$/);
 assert.match(clearRememberedCookie,/Max-Age=0$/);
 assert.throws(()=>issueRememberedCookie(a.raw,at+REMEMBERED_DEVICE_SECONDS+1,at));
 assert.throws(()=>issueRememberedCookie(a.raw,at,at));
 assert.throws(()=>parseRememberedCredential(REMEMBERED_DEVICE_COOKIE+'='+a.raw+'; '+REMEMBERED_DEVICE_COOKIE+'='+b.raw));
 assert.throws(()=>parseRememberedCredential(REMEMBERED_DEVICE_COOKIE+'=broken'));
 assert.equal(parseRememberedCredential(null),undefined);
 assert.equal(shortAuthorizationExpiry(at+REMEMBERED_DEVICE_SECONDS,at),at+600);
 assert.equal(shortAuthorizationExpiry(at+20,at),at+20);assert.throws(()=>shortAuthorizationExpiry(at,at));
});
test('long presentation expiry uses bounded chunks and remains cancellable',t=>{
 t.mock.timers.enable({apis:['setTimeout','Date'],now:0});
 let expired=0;const cleanup=scheduleSessionExpiry(REMEMBERED_DEVICE_SECONDS,()=>expired++);
 assert.equal(expired,0);t.mock.timers.tick(12*60*60*1000);assert.equal(expired,0);
 cleanup();t.mock.timers.tick(REMEMBERED_DEVICE_SECONDS*1000);assert.equal(expired,0);
 const now=Math.floor(Date.now()/1000);scheduleSessionExpiry(now+3,()=>expired++);t.mock.timers.tick(3000);assert.equal(expired,1);
});
