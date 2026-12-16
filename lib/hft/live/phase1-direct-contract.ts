import {validWayNumber} from '../stores/eway-number.ts';
import {parseSpecifications} from '../masters/item-specification.ts';
import {object,exactKeys,identifier} from '../roles/role-assignment.ts';
import {parseQuantity} from '../domain/quantity.ts';
import {literalUom} from '../domain/uom.ts';
import {parsePortfolioSelection} from '../planning/portfolio-demand.ts';
import {parseDispatchPayload} from '../stores/dispatch-document.ts';
import {parseSupplierContact} from '../masters/supplier-contact.ts';
import {BOM_LINE_LIMIT,largePlanningRequest} from '../planning/bom-limits.ts';
export const ordinaryRoles=['STORES_OPERATOR','STORES_IN_CHARGE','VIEWER','PROCUREMENT','QC_INSPECTOR','INVENTORY_AUDITOR','PLANNING_VIEWER'] as const;
export type OrdinaryRole=typeof ordinaryRoles[number];
/** Canonical shared-company role sets. No administrative role is admissible. */
export function ordinaryRoleSet(value:unknown):OrdinaryRole[]{
 if(!Array.isArray(value)||value.length<1||value.length>ordinaryRoles.length||value.some(x=>typeof x!=='string'||!ordinaryRoles.includes(x as OrdinaryRole))||new Set(value).size!==value.length)throw Error('HF149_ROLE_SET_DENIED');
 const roles=[...value].sort() as OrdinaryRole[];
 if(roles.includes('QC_INSPECTOR')&&(roles.includes('STORES_IN_CHARGE')||roles.includes('STORES_OPERATOR')))throw Error('HF149_ROLE_SET_DENIED');
 return roles;
}
export type DirectKind='EMPLOYEE'|'ITEM'|'SUPPLIER'|'LOCATION'|'WAREHOUSE';
export type DirectCommand=Record<string,string>;
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/;
const nativeUuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const text=(v:unknown,n:number,empty=false)=>{if(typeof v!=='string'||v.length>n||(!empty&&!v.trim())||/[\x00-\x1f\x7f]/.test(v))throw Error('HF132_INPUT_DENIED');return v;};
const planningActions=['DRONE_CREATE','DRONE_EDIT','BOM_CREATE','BOM_REVISE','BOM_ACTIVATE'];
function planUuid(v:unknown,nullable=false){if(nullable&&v===null)return null;if(typeof v!=='string'||!nativeUuid.test(v))throw Error('HF132_INPUT_DENIED');return v;}
function planPayload(act:string,raw:unknown){
 if(typeof raw!=='string'||raw.length>(largePlanningRequest(act)?100000:6500))throw Error('HF132_INPUT_DENIED');
 const p=object(JSON.parse(raw));
 if(act==='DRONE_CREATE'||act==='DRONE_EDIT'){exactKeys(p,['name','variant']);return {name:text(p.name,160).trim(),variant:text(p.variant,160).trim()};}
 if(act==='BOM_ACTIVATE'){exactKeys(p,[]);return {};}
 exactKeys(p,['subjectKind','droneModelId','itemCode','versionCode','priorRevisionId','modelIds','lines']);
 if(!['DRONE','SFG'].includes(String(p.subjectKind))||!Array.isArray(p.modelIds)||p.modelIds.length<1||p.modelIds.length>100||!Array.isArray(p.lines)||p.lines.length<1||p.lines.length>BOM_LINE_LIMIT)throw Error('HF132_INPUT_DENIED');
 const subjectKind=String(p.subjectKind),droneModelId=planUuid(p.droneModelId,true),priorRevisionId=planUuid(p.priorRevisionId,true);
 const version=(v:unknown)=>{const s=text(v,64);if(!/^[A-Z0-9][A-Z0-9._-]{0,63}$/.test(s))throw Error('HF132_INPUT_DENIED');return s;};
 if((subjectKind==='DRONE'&&(droneModelId===null||p.itemCode!==null||p.versionCode!==null))||(subjectKind==='SFG'&&droneModelId!==null)||(act==='BOM_CREATE')!==(priorRevisionId===null))throw Error('HF132_INPUT_DENIED');
 const itemCode=subjectKind==='SFG'?identifier(p.itemCode):null,versionCode=subjectKind==='SFG'?version(p.versionCode):null;
 const modelIds=p.modelIds.map(v=>planUuid(v));if(new Set(modelIds).size!==modelIds.length)throw Error('HF132_INPUT_DENIED');
 const lines=p.lines.map(v=>{const l=object(v);exactKeys(l,['itemCode','versionCode','uom','quantity','childRevisionId']);const quantity=text(l.quantity,32);if(parseQuantity(quantity)<=0n)throw Error('HF132_INPUT_DENIED');return {itemCode:identifier(l.itemCode),versionCode:version(l.versionCode),uom:literalUom(l.uom,'HF132_INPUT_DENIED'),quantity,childRevisionId:planUuid(l.childRevisionId,true)};});
 return {subjectKind,droneModelId,itemCode,versionCode,priorRevisionId,modelIds,lines};
}
export function parsePhase1Command(raw:unknown):DirectCommand{
 const p=object(raw),action=p.action;
 if(action==='CONTEXT'){exactKeys(p,['action']);return {action};}
 const scope={hostEntity:identifier(p.hostEntity),hostSite:identifier(p.hostSite),hostWarehouse:identifier(p.hostWarehouse)};
 const common=['action','hostEntity','hostSite','hostWarehouse'];
 if(action==='OPERATIONAL_MIS'){exactKeys(p,common);return {action,...scope};}
 if(action==='RECONCILE'){exactKeys(p,[...common,'requestId']);if(typeof p.requestId!=='string'||!uuid.test(p.requestId))throw Error('HF132_INPUT_DENIED');return {action,...scope,requestId:p.requestId};}
 if(action==='DISPATCH_SOURCE'){
  exactKeys(p,[...common,'code','requestId']);
  if(typeof p.requestId!=='string'||!uuid.test(p.requestId))throw Error('HF132_INPUT_DENIED');
  return {action,...scope,requestId:p.requestId,code:identifier(p.code)};
 }
 if(action==='DISPATCH_DRAFT_LIST'){exactKeys(p,[...common,'query','offset']);if(typeof p.offset!=='string'||!/^(0|[1-9][0-9]{0,3})$/.test(p.offset))throw Error('HF132_INPUT_DENIED');return {action,...scope,query:text(p.query,80,true),offset:p.offset};}
 if(action==='DISPATCH_EWAY_EVENT'){
  const fields=['kind','requestId','expectedVersion','code','lockId','previousId','event','reason','reference','number','issuedAt','validUntil'];
  exactKeys(p,[...common,...fields]);
  const x:DirectCommand={action,...scope};
  for(const key of fields)x[key]=text(p[key],key==='code'?128:key==='reason'?300:key==='reference'?120:64);
  const stamp=/^20\d{2}-\d\d-\d\dT(?:[01]\d|2[0-3]):[0-5]\d:[0-5]\d$/;
  if(x.kind!==action||!uuid.test(x.requestId)||!uuid.test(x.lockId)||!uuid.test(x.previousId)||identifier(x.code)!==x.code||
     !/^[1-9]\d{0,6}$/.test(x.expectedVersion)||!['CORRECT','EXTEND','CANCEL'].includes(x.event)||
     x.reason.trim().length<5||x.reference.trim().length<2||!validWayNumber(x.number)||!stamp.test(x.issuedAt)||!stamp.test(x.validUntil))
    throw Error('HF132_INPUT_DENIED');
  return x;
 }
 if(action==='DISPATCH_EWAY_LINK'){
  const fields=['kind','requestId','expectedVersion','code','lockId','irn','invoiceNumber','invoiceDate','number','issuedAt','validUntil','method'];
  exactKeys(p,[...common,...fields]);
  const x:DirectCommand={action,...scope};
  for(const key of fields)x[key]=text(p[key],key==='code'?128:64,key==='irn');
  const stamp=/^20\d{2}-\d\d-\d\dT(?:[01]\d|2[0-3]):[0-5]\d:[0-5]\d$/;
  if(x.kind!=='DISPATCH_EWAY'||!uuid.test(x.requestId)||!uuid.test(x.lockId)||identifier(x.code)!==x.code||
    !/^[1-9]\d{0,6}$/.test(x.expectedVersion)||!/^(?:[\da-f]{64})?$/.test(x.irn)||
    !/^[A-Za-z0-9][A-Za-z0-9/-]{0,15}$/.test(x.invoiceNumber)||!/^20\d\d-\d\d-\d\d$/.test(x.invoiceDate)||
    !validWayNumber(x.number)||!stamp.test(x.issuedAt)||!stamp.test(x.validUntil)||
    !['JSON','ENTRY'].includes(x.method))throw Error('HF132_INPUT_DENIED');
  return x;
 }
 if(action==='DISPATCH_DRAFT_SAVE'){
  const extra:DirectCommand={};
  exactKeys(p,[...common,'kind','code','requestId','expectedVersion','payload',...('source'in p?['source']:[])]);
  if(p.kind!=='DISPATCH_DOCUMENT'||typeof p.requestId!=='string'||!uuid.test(p.requestId)||typeof p.expectedVersion!=='string'||!/^(0|[1-9][0-9]{0,6})$/.test(p.expectedVersion)||Number(p.expectedVersion)>1000000||typeof p.payload!=='string'||p.payload.length>6500)throw Error('HF132_INPUT_DENIED');
  const doc=parseDispatchPayload(JSON.parse(p.payload));
  if('source'in p){
   if(p.expectedVersion!=='0'||typeof p.source!=='string'||p.source.length>4196000||!('documentType'in doc)||doc.documentType!=='TAX_INVOICE')throw Error('HF132_INPUT_DENIED');
   const meta=object(JSON.parse(p.source));
   const keys=['kind','body','sha256','irn','count','total','number','date','seller','buyer'];
   exactKeys(meta,keys);
   for(const k of keys)if(typeof meta[k]!=='string'||(k!=='body'&&(meta[k] as string).length>64))throw Error('HF132_INPUT_DENIED');
   if(typeof meta.body!=='string'||meta.body.length>4194304||meta.body.length%4!==0||/[^A-Za-z0-9+/=]/.test(meta.body)||
      !['PNG','JPG','PDF','QR','JSON'].includes(String(meta.kind))||!/^[a-f0-9]{64}$/.test(String(meta.sha256)))throw Error('HF132_INPUT_DENIED');
   extra.source=JSON.stringify(meta);
  }
  const payload=JSON.stringify(doc);
  if(payload.length>6500)throw Error('HF132_INPUT_DENIED');return {action,...scope,kind:'DISPATCH_DOCUMENT',code:identifier(p.code),requestId:p.requestId,expectedVersion:p.expectedVersion,payload,...extra};
 }
 if(action==='SFG_DIRECTORY'){exactKeys(p,[...common,'query','offset']);if(typeof p.offset!=='string'||!/^(0|[1-9][0-9]{0,3})$/.test(p.offset))throw Error('HF132_INPUT_DENIED');return {action,...scope,query:text(p.query,80,true),offset:p.offset};}
 if(action==='OPENING_REVIEW'){exactKeys(p,common);return {action,...scope};}
 if(action==='INVENTORY_REGISTER'){exactKeys(p,[...common,'recordType','query','itemCode','offset']);if(!['ALL','ITEM','OPENING','BALANCE','RECEIPT','ISSUE','INTERNAL_ISSUE','SERIAL_REFERENCE','BATCH_REFERENCE','LEGACY_STICKER'].includes(String(p.recordType))||typeof p.offset!=='string'||!/^(0|[1-9][0-9]{0,5})$/.test(p.offset))throw Error('HF132_INPUT_DENIED');return {action,...scope,recordType:String(p.recordType),query:text(p.query,80,true),itemCode:p.itemCode===''?'':identifier(p.itemCode),offset:p.offset};}
 if(action==='SOURCE_RECONCILIATION'){exactKeys(p,[...common,'sheet','query','offset']);if(!['Candidates','Opening','IN','Out','Current Stock','HFT'].includes(String(p.sheet))||typeof p.offset!=='string'||!/^(0|[1-9][0-9]{0,3})$/.test(p.offset))throw Error('HF132_INPUT_DENIED');return {action,...scope,sheet:p.sheet as string,query:text(p.query,80,true),offset:p.offset};}
 if(action==='PLAN_DIRECTORY'&&Object.hasOwn(p,'codes')){
  exactKeys(p,[...common,'query','codes']);
  const codes:unknown=JSON.parse(text(p.codes,27000));
  if(p.query!==''||!Array.isArray(codes)||codes.length>BOM_LINE_LIMIT||new Set(codes).size!==codes.length)throw Error('HF132_INPUT_DENIED');
  return {action,...scope,query:'',codes:JSON.stringify(codes.map(identifier))};
 }
 if(action==='PLAN_DIRECTORY'){exactKeys(p,[...common,'query']);return {action,...scope,query:text(p.query,80,true)};}
 if(action==='PLAN_DETAIL'){exactKeys(p,[...common,'revisionId']);return {action,...scope,revisionId:planUuid(p.revisionId)!};}
 if(action==='PLAN_SOURCE'){
  exactKeys(p,[...common,'selection']);if(typeof p.selection!=='string'||p.selection.length>2048)throw Error('HF132_INPUT_DENIED');
  const selection=JSON.parse(p.selection);return {action,...scope,selection:JSON.stringify(Array.isArray(selection)&&selection.length===0?[]:parsePortfolioSelection(selection))};
 }
 if(p.kind==='PLANNING'){
  if(typeof action!=='string'||!planningActions.includes(action)||typeof p.requestId!=='string'||!uuid.test(p.requestId)||typeof p.expectedVersion!=='string'||!/^(0|[1-9][0-9]{0,9})$/.test(p.expectedVersion))throw Error('HF132_INPUT_DENIED');
  exactKeys(p,[...common,'kind','code','requestId','expectedVersion','payload']);
  const code=identifier(p.code);if(['DRONE_EDIT','BOM_REVISE','BOM_ACTIVATE'].includes(action)&&!nativeUuid.test(code))throw Error('HF132_INPUT_DENIED');
  return {action,...scope,kind:'PLANNING',code,requestId:p.requestId,expectedVersion:p.expectedVersion,payload:JSON.stringify(planPayload(action,p.payload))};
 }
 if(!['EMPLOYEE','ITEM','SUPPLIER','LOCATION','WAREHOUSE'].includes(String(p.kind)))throw Error('HF132_KIND_DENIED');
 const kind=p.kind as DirectKind;
 if(action==='LIST'){const withGroup=kind==='ITEM'&&Object.hasOwn(p,'itemGroup');exactKeys(p,[...common,'kind','query','after',...(withGroup?['itemGroup']:[])]);return {action,...scope,kind,query:text(p.query,80,true),after:text(p.after,128,true),...(withGroup?{itemGroup:text(p.itemGroup,128,true)}:{})};}
 if(typeof action!=='string'||!['CREATE','EDIT','DEACTIVATE','CREATE_SHARED','SHARE_ROLE','REVOKE_SHARED','CREATE_VERSION','ACTIVATE_VERSION','RETIRE_VERSION','LOCATION_MOVE','LOCATION_DEACTIVATE','LOCATION_REACTIVATE'].includes(action)||typeof p.requestId!=='string'||!uuid.test(p.requestId)||typeof p.expectedVersion!=='string'||!/^(0|[1-9][0-9]{0,15})$/.test(p.expectedVersion)||!Number.isSafeInteger(Number(p.expectedVersion)))throw Error('HF132_INPUT_DENIED');
 const keys=[...common,'kind','code','requestId','expectedVersion'],r:DirectCommand={action,...scope,kind,code:identifier(p.code),requestId:p.requestId,expectedVersion:p.expectedVersion};
 const add=(name:string,max:number)=>{keys.push(name);r[name]=text(p[name],max);};
 if(action==='CREATE_VERSION'||action==='ACTIVATE_VERSION'||action==='RETIRE_VERSION'){
  if(kind!=='ITEM')throw Error('HF132_ACTION_DENIED');
  add('productVersion',64);if(!/^[A-Z0-9][A-Z0-9._-]{0,63}$/.test(r.productVersion))throw Error('HF132_INPUT_DENIED');
  if(action==='CREATE_VERSION'){add('identityKind',24);add('versionState',8);if(!['STOCK','STOCK_REVISION'].includes(r.identityKind)||(r.identityKind==='STOCK')!==(r.productVersion==='STOCK')||!['DRAFT','ACTIVE'].includes(r.versionState))throw Error('HF132_INPUT_DENIED');}
 }else if(kind==='LOCATION'){
  if(!['CREATE','EDIT','LOCATION_MOVE','LOCATION_DEACTIVATE','LOCATION_REACTIVATE'].includes(action))throw Error('HF132_ACTION_DENIED');
  if(['CREATE','EDIT'].includes(action))add('displayName',240);
  if(['CREATE','LOCATION_MOVE'].includes(action)){keys.push('parentLocation');r.parentLocation=p.parentLocation===''?'':identifier(p.parentLocation);}
 }else if(kind==='WAREHOUSE'){
  if(!['CREATE','EDIT'].includes(action))throw Error('HF132_ACTION_DENIED');
  add('displayName',240);
  if(action==='CREATE'){add('grantCreatorOwner',3);if(r.grantCreatorOwner!=='YES')throw Error('HF132_INPUT_DENIED');}
 }else if(kind==='EMPLOYEE'){
  if(['CREATE','CREATE_SHARED','EDIT'].includes(action)){add('fullName',254);add('department',254);add('designation',254);}
  if(['CREATE','CREATE_SHARED'].includes(action)){add('email',254);if(r.email!==r.email.toLowerCase().trim()||!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(r.email))throw Error('HF132_EMAIL_DENIED');}
  if(['CREATE_SHARED','SHARE_ROLE','REVOKE_SHARED'].includes(action)){keys.push('homeEntity');r.homeEntity=identifier(p.homeEntity);if(r.homeEntity===scope.hostEntity)throw Error('HF132_SHARED_ROLE_DENIED');}
  if(action==='CREATE_SHARED'){keys.push('homeSite');r.homeSite=identifier(p.homeSite);add('homeLegalName',254);}
  if(action==='CREATE_SHARED'||action==='SHARE_ROLE'){
   if(Object.hasOwn(p,'ordinaryRoles')){
    keys.push('ordinaryRoles');if(typeof p.ordinaryRoles!=='string'||p.ordinaryRoles.length>512)throw Error('HF149_ROLE_SET_DENIED');
    r.ordinaryRoles=JSON.stringify(ordinaryRoleSet(JSON.parse(p.ordinaryRoles)));
   }else{keys.push('ordinaryRole');if(!ordinaryRoles.includes(p.ordinaryRole as OrdinaryRole))throw Error('HF132_SHARED_ROLE_DENIED');r.ordinaryRole=p.ordinaryRole as string;}
  }
 }else{
  if(!['CREATE','EDIT'].includes(action))throw Error('HF132_ACTION_DENIED');
  if(kind==='ITEM'){add('description',500);
   if(Object.hasOwn(p,'specification')){
    keys.push('specification');
    if(typeof p.specification!=='string'||p.specification.length>4600)throw Error('HF170_SPEC_DENIED');
    r.specification=JSON.stringify(parseSpecifications(JSON.parse(p.specification)));
   }
   if(action==='CREATE'){add('uom',40);keys.push('tracking');if(!['NONE','BATCH','SERIAL','BATCH_SERIAL'].includes(String(p.tracking))||r.uom!==r.uom.trim())throw Error('HF132_INPUT_DENIED');r.tracking=p.tracking as string;}}
  else {add('legalName',500);if(Object.hasOwn(p,'supplierContact')){keys.push('supplierContact');if(typeof p.supplierContact!=='string'||p.supplierContact.length>2000)throw Error('HF158_CONTACT_DENIED');r.supplierContact=JSON.stringify(parseSupplierContact(JSON.parse(p.supplierContact)));}}
 }
 exactKeys(p,keys);return r;
}
