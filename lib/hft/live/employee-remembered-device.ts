import {createHash,randomBytes,randomUUID} from 'node:crypto';
/** 30 days is an absolute remembered-device lifetime, not a 30-day stock authorization. */
export const REMEMBERED_DEVICE_SECONDS=30*24*60*60;
export const REMEMBERED_DEVICE_COOKIE='__Host-hft_remembered_device';
const common='Path=/; Secure; HttpOnly; SameSite=Lax';
export const clearRememberedCookie=REMEMBERED_DEVICE_COOKIE+'=; '+common+'; Max-Age=0';
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/;
export type DeviceCredential=Readonly<{sessionId:string;digest:string}>;
export function parseRememberedCredential(raw:string|null):DeviceCredential|undefined{
 const matches=(raw??'').split(';').map(x=>x.trim()).filter(x=>x.startsWith(REMEMBERED_DEVICE_COOKIE+'='));
 if(matches.length===0)return undefined;
 if(matches.length!==1)throw Error('HFREMEMBER_COOKIE_DENIED');
 const value=matches[0].slice(REMEMBERED_DEVICE_COOKIE.length+1),parts=value.split('.');
 if(parts.length!==2||!uuid.test(parts[0])||!/^[A-Za-z0-9_-]{43}$/.test(parts[1]))throw Error('HFREMEMBER_COOKIE_DENIED');
 const secret=Buffer.from(parts[1],'base64url');
 if(secret.length!==32||secret.toString('base64url')!==parts[1])throw Error('HFREMEMBER_COOKIE_DENIED');
 return {sessionId:parts[0],digest:createHash('sha256').update(secret).digest('hex')};
}
export function newRememberedCredential(){
 const sessionId=randomUUID(),secret=randomBytes(32).toString('base64url'),raw=sessionId+'.'+secret;
 const credential=parseRememberedCredential(REMEMBERED_DEVICE_COOKIE+'='+raw)!;
 return {raw,credential};
}
export function issueRememberedCookie(raw:string,expiresAt:number,now=Math.floor(Date.now()/1000)){
 if(!parseRememberedCredential(REMEMBERED_DEVICE_COOKIE+'='+raw)||!Number.isSafeInteger(expiresAt)||
    !Number.isSafeInteger(now)||expiresAt<=now||expiresAt>now+REMEMBERED_DEVICE_SECONDS)
  throw Error('HFREMEMBER_COOKIE_EXPIRY_DENIED');
 return REMEMBERED_DEVICE_COOKIE+'='+raw+'; '+common+'; Max-Age='+(expiresAt-now);
}
/** Every resolved request receives a short window, capped by the stored device expiry. */
export function shortAuthorizationExpiry(expiresAt:number,now=Math.floor(Date.now()/1000)){
 if(!Number.isSafeInteger(now)||!Number.isSafeInteger(expiresAt)||expiresAt<=now||expiresAt>now+REMEMBERED_DEVICE_SECONDS)
  throw Error('HFREMEMBER_SESSION_EXPIRED');
 return Math.min(now+600,expiresAt);
}
