import {object,exactKeys,identifier} from '../roles/role-assignment.ts';
export const ordinaryRoles=['STORES_OPERATOR','STORES_IN_CHARGE','VIEWER','PROCUREMENT','QC_INSPECTOR','INVENTORY_AUDITOR'] as const;
export type OrdinaryRole=typeof ordinaryRoles[number];
export type DirectKind='EMPLOYEE'|'ITEM'|'SUPPLIER'|'LOCATION'|'WAREHOUSE';
export type DirectCommand=Record<string,string>;
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/;
const text=(v:unknown,n:number,empty=false)=>{if(typeof v!=='string'||v.length>n||(!empty&&!v.trim())||/[\x00-\x1f\x7f]/.test(v))throw Error('HF132_INPUT_DENIED');return v;};
export function parsePhase1Command(raw:unknown):DirectCommand{
 const p=object(raw),action=p.action;
 if(action==='CONTEXT'){exactKeys(p,['action']);return {action};}
 const scope={hostEntity:identifier(p.hostEntity),hostSite:identifier(p.hostSite),hostWarehouse:identifier(p.hostWarehouse)};
 const common=['action','hostEntity','hostSite','hostWarehouse'];
 if(action==='RECONCILE'){exactKeys(p,[...common,'requestId']);if(typeof p.requestId!=='string'||!uuid.test(p.requestId))throw Error('HF132_INPUT_DENIED');return {action,...scope,requestId:p.requestId};}
 if(!['EMPLOYEE','ITEM','SUPPLIER','LOCATION','WAREHOUSE'].includes(String(p.kind)))throw Error('HF132_KIND_DENIED');
 const kind=p.kind as DirectKind;
 if(action==='LIST'){exactKeys(p,[...common,'kind','query','after']);return {action,...scope,kind,query:text(p.query,80,true),after:text(p.after,128,true)};}
 if(typeof action!=='string'||!['CREATE','EDIT','DEACTIVATE','CREATE_SHARED','SHARE_ROLE','REVOKE_SHARED','CREATE_VERSION','ACTIVATE_VERSION'].includes(action)||typeof p.requestId!=='string'||!uuid.test(p.requestId)||typeof p.expectedVersion!=='string'||!/^(0|[1-9][0-9]{0,15})$/.test(p.expectedVersion)||!Number.isSafeInteger(Number(p.expectedVersion)))throw Error('HF132_INPUT_DENIED');
 const keys=[...common,'kind','code','requestId','expectedVersion'],r:DirectCommand={action,...scope,kind,code:identifier(p.code),requestId:p.requestId,expectedVersion:p.expectedVersion};
 const add=(name:string,max:number)=>{keys.push(name);r[name]=text(p[name],max);};
 if(action==='CREATE_VERSION'||action==='ACTIVATE_VERSION'){
  if(kind!=='ITEM')throw Error('HF132_ACTION_DENIED');
  add('productVersion',64);if(!/^[A-Z0-9][A-Z0-9._-]{0,63}$/.test(r.productVersion))throw Error('HF132_INPUT_DENIED');
  if(action==='CREATE_VERSION'){add('identityKind',24);add('versionState',8);if(!['STOCK','STOCK_REVISION'].includes(r.identityKind)||(r.identityKind==='STOCK')!==(r.productVersion==='STOCK')||!['DRAFT','ACTIVE'].includes(r.versionState))throw Error('HF132_INPUT_DENIED');}
 }else if(kind==='LOCATION'||kind==='WAREHOUSE'){
  if(!['CREATE','EDIT'].includes(action)||kind==='WAREHOUSE'&&action!=='EDIT')throw Error('HF132_ACTION_DENIED');
  add('displayName',240);
  if(action==='CREATE'){keys.push('parentLocation');r.parentLocation=p.parentLocation===''?'':identifier(p.parentLocation);}
 }else if(kind==='EMPLOYEE'){
  if(['CREATE','CREATE_SHARED','EDIT'].includes(action)){add('fullName',254);add('department',254);add('designation',254);}
  if(['CREATE','CREATE_SHARED'].includes(action)){add('email',254);if(r.email!==r.email.toLowerCase().trim()||!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(r.email))throw Error('HF132_EMAIL_DENIED');}
  if(['CREATE_SHARED','SHARE_ROLE','REVOKE_SHARED'].includes(action)){keys.push('homeEntity');r.homeEntity=identifier(p.homeEntity);if(r.homeEntity===scope.hostEntity)throw Error('HF132_SHARED_ROLE_DENIED');}
  if(action==='CREATE_SHARED'){keys.push('homeSite');r.homeSite=identifier(p.homeSite);add('homeLegalName',254);}
  if(action==='CREATE_SHARED'||action==='SHARE_ROLE'){keys.push('ordinaryRole');if(!ordinaryRoles.includes(p.ordinaryRole as OrdinaryRole))throw Error('HF132_SHARED_ROLE_DENIED');r.ordinaryRole=p.ordinaryRole as string;}
 }else{
  if(!['CREATE','EDIT'].includes(action))throw Error('HF132_ACTION_DENIED');
  if(kind==='ITEM'){add('description',500);if(action==='CREATE'){add('uom',40);keys.push('tracking');if(!['NONE','BATCH','SERIAL'].includes(String(p.tracking))||r.uom!==r.uom.trim())throw Error('HF132_INPUT_DENIED');r.tracking=p.tracking as string;}}
  else add('legalName',500);
 }
 exactKeys(p,keys);return r;
}
