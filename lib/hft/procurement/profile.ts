type Env=Readonly<Record<string,string|undefined>>;

// Additional gate only. The live profile, signed session and database admission
// remain mandatory. The employee preview cannot opt in to this route.
export function planningRelease(e:Env){
 return (pilotOnly(e)||e.HFT_PROCUREMENT_PROFILE==='HFT_DEPARTMENTS_V1') &&
  (e.VERCEL_ENV!=='production'||(pilotOnly(e)&&e.HFT_PUBLIC_ORIGIN==='https://work.hubblefly.com')) &&
  e.HFT_LIVE_R1_PROFILE==='HFT_R1_PRODUCTION_LIVE_MASTERS_V1' &&
  e.HFT_EMPLOYEE_LOGIN_PROFILE===undefined && e.HFT_INTAKE_PROFILE===undefined &&
  e.HFT_LIVE_POSTING_ENABLED==='false' && e.HFT_AUTH_SOURCE==='verified' &&
  e.HFT_OPERATIONS_SOURCE==='database' && e.NODE_ENV==='production' &&
  ((e.VERCEL_ENV==='production'&&e.HFT_ENVIRONMENT==='production')||
   (e.VERCEL_ENV==='preview'&&e.HFT_ENVIRONMENT==='production-qualification')) &&
  /^[a-f0-9]{40}$/.test(e.VERCEL_GIT_COMMIT_SHA??'') &&
  e.HFT_PROCUREMENT_SOURCE_COMMIT===e.VERCEL_GIT_COMMIT_SHA &&
  /^[a-f0-9]{64}$/.test(e.HFT_PROCUREMENT_ADMISSION_SHA256??'') &&
  e.HFT_PROCUREMENT_ADMISSION_SHA256!=='0'.repeat(64);
}

export function pilotOnly(e:Env){
 return e.HFT_PROCUREMENT_PROFILE==='HFT_NAVIGATION_PILOT_V1';
}
export function releaseRoute(path:string,method:string,e:Env){
 if(!planningRelease(e))return false;
 if(method==='POST')return ['/api/hft/live-masters/signout','/api/hft/procurement'].includes(path);
 return ['GET','HEAD'].includes(method)&&['/','/login','/procurement','/api/hft/live-masters/auth/start','/api/hft/live-masters/auth/callback'].includes(path);
}
