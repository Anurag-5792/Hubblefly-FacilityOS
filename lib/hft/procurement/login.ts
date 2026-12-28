import {pilotOnly,planningRelease} from './profile.ts';
import type {OidcConfig} from '../live/live-oidc.ts';
export function verifyPlanningLogin(e:Readonly<Record<string,string|undefined>>,c:OidcConfig){
 if(!planningRelease(e)||c.employee||c.hosted||c.proofBinding||
  c.issuer!=='https://accounts.google.com'||c.authorize!=='https://accounts.google.com/o/oauth2/v2/auth'||
  c.token!=='https://oauth2.googleapis.com/token'||c.jwks!=='https://www.googleapis.com/oauth2/v3/certs')
  throw Error('PLANNING_LOGIN_DENIED');
 const roster=Object.values(c.actors);
 if(pilotOnly(e)&&roster.length>2)throw Error('PILOT_ROSTER_LIMIT');
 if(!roster.length||new Set(roster.map(a=>a.subject)).size!==roster.length||
  new Set(roster.map(a=>a.providerSubject)).size!==roster.length)throw Error('PLANNING_ROSTER_DENIED');
}
