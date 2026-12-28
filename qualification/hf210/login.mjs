// Isolated process only. All provider traffic is replaced by in-memory test responses.
import assert from 'node:assert/strict';
import {rootCertificates} from 'node:tls';
import {generateKeyPairSync,randomBytes,sign,X509Certificate} from 'node:crypto';
import {GET as start} from '../../app/api/hft/live-masters/auth/start/route.ts';
import {GET as callback} from '../../app/api/hft/live-masters/auth/callback/route.ts';
import {POST as api} from '../../app/api/hft/procurement/route.ts';
import {POST as signout} from '../../app/api/hft/live-masters/signout/route.ts';
import {oidcConfig} from '../../lib/hft/live/live-oidc.ts';
const issuer=generateKeyPairSync('ed25519'),google=generateKeyPairSync('rsa',{modulusLength:2048});
const origin='https://work.hubblefly.com',sha='c'.repeat(40),email='operator@example.invalid';
const random=()=>randomBytes(32).toString('base64');
const actor={subject:'pilot-user',providerSubject:'test-person',legalEntityId:'org',siteId:'site',warehouseIds:['test-store']};
const profile={
 NODE_ENV:'production',VERCEL_ENV:'production',HFT_ENVIRONMENT:'production',HFT_LIVE_POSTING_ENABLED:'false',
 HFT_AUTH_SOURCE:'verified',HFT_OPERATIONS_SOURCE:'database',HFT_PROCUREMENT_PROFILE:'HFT_NAVIGATION_PILOT_V1',
 VERCEL_GIT_COMMIT_SHA:sha,HFT_PROCUREMENT_SOURCE_COMMIT:sha,HFT_PROCUREMENT_ADMISSION_SHA256:'2'.repeat(64),
 HFT_SESSION_ED25519_PUBLIC_KEY_PEM:issuer.publicKey.export({format:'pem',type:'spki'}),
 HFT_SESSION_ISSUER:'fixture',HFT_SESSION_AUDIENCE:'test',HFT_PUBLIC_ORIGIN:origin
};
const live={PROFILE:'HFT_R1_PRODUCTION_LIVE_MASTERS_V1',PROJECT:'synthetic',BRANCH:'isolated',DATABASE:'hft_r1_live_synthetic',
 DATABASE_OID:'12345',PG_VERSION:'180007',HOST:'db.example.invalid',PORT:'5432',APPROVED_HOST:'db.example.invalid',
 LOGIN:'hft_r1_live_api_login',PASSWORD:random(),CA_PEM:rootCertificates.find(x=>{
  const c=new X509Certificate(x);return c.ca&&Date.parse(c.validFrom)<Date.now()&&Date.now()<Date.parse(c.validTo);
 }),OIDC_ISSUER:'https://accounts.google.com',OIDC_AUTHORIZE_URL:'https://accounts.google.com/o/oauth2/v2/auth',
 OIDC_TOKEN_URL:'https://oauth2.googleapis.com/token',OIDC_JWKS_URL:'https://www.googleapis.com/oauth2/v3/certs',
 OIDC_CLIENT_ID:'test-client',OIDC_CLIENT_SECRET:random(),OIDC_STATE_KEY_BASE64:random(),
 SESSION_ED25519_PRIVATE_KEY_PEM:issuer.privateKey.export({format:'pem',type:'pkcs8'}),
 OIDC_APPROVED_ACTORS_JSON:JSON.stringify({[email]:actor})};
for(const k of ['TARGET_ADMISSION','INSTALLER','MIGRATION_0001','MIGRATION_0002','OIDC_ADMISSION','BACKUP_RESTORE','RELEASE'])
 live[k+'_SHA256']=randomBytes(32).toString('hex');
const original=process.env;
const oldFetch=globalThis.fetch;
try{
 process.env={...profile,...Object.fromEntries(Object.entries(live).map(([k,v])=>['HFT_LIVE_R1_'+k,v]))};
 oidcConfig(process.env);
 const base=origin+'/api/hft/live-masters/auth/';
 const first=await start(new Request(base+'start'));
 assert.equal(first.status,302);
 const params=new URL(first.headers.get('Location')).searchParams;
 const headers={cookie:first.headers.getSetCookie()[0].split(';')[0]};
 const cb=state=>callback(new Request(base+'callback?code=test-code&state='+state,{headers}));
 const encode=x=>Buffer.from(JSON.stringify(x)).toString('base64url');
 let subject='unregistered';
 globalThis.fetch=async url=>{
  if(url===live.OIDC_JWKS_URL)return Response.json({keys:[{...google.publicKey.export({format:'jwk'}),kid:'fixture'}]});
  assert.equal(url,live.OIDC_TOKEN_URL);
  const iat=Math.floor(Date.now()/1000);
  const unsigned=encode({alg:'RS256',kid:'fixture'})+'.'+encode({iss:live.OIDC_ISSUER,aud:live.OIDC_CLIENT_ID,
   sub:subject,email,email_verified:true,iat,exp:iat+300,nonce:params.get('nonce')});
  return Response.json({id_token:unsigned+'.'+sign('RSA-SHA256',Buffer.from(unsigned),google.privateKey).toString('base64url')});
 };
 assert.equal((await cb('bad')).headers.get('location'),origin+'/?auth=unavailable');
 assert.equal((await cb(params.get('state'))).headers.get('location'),origin+'/?auth=unavailable');
 subject=actor.providerSubject;
 const response=await cb(params.get('state'));
 assert.equal(response.headers.get('location'),origin+'/procurement');
 const cookie=response.headers.getSetCookie().find(x=>x.startsWith('__Host-hft_session=')&&!x.startsWith('__Host-hft_session=;')).split(';')[0];
 const invoke=(action,c=cookie)=>api(new Request(origin+'/api/hft/procurement',{method:'POST',
  headers:{origin,cookie:c,'content-type':'application/json'},body:JSON.stringify({action})}));
 assert.equal((await invoke('ACCESS','')).status,401);
 assert.equal((await (await invoke('ACCESS')).json()).pilot,true);
 for(const action of ['READ','DEMAND','SUBMIT','APPROVED','REJECTED'])assert.equal((await invoke(action)).status,403);
 const out=await signout(new Request(origin+'/api/hft/live-masters/signout',{method:'POST',headers:{origin,cookie}}));
 assert.equal(out.status,200);
 assert.ok(out.headers.getSetCookie().some(x=>x.includes('__Host-hft_session=;')&&x.includes('Max-Age=0')));
 console.log('Login, callback, pilot session, access denial and sign-out passed');
}finally{process.env=original;globalThis.fetch=oldFetch;}
