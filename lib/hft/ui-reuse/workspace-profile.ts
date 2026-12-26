/** Route hints only; independent handlers still verify identity and authority. */
import {hostedOperatorAttempt,hostedOperatorMode,type OperatorEnv} from '../roles/hosted-operator-profile.ts';
import {misRequirementsConfigured} from '../planning/mis-profile.ts';
import {identityProofModeAdmitted} from '../live/live-identity-mode.ts';
import {employeeLoginAttempt,employeeLoginProfileAdmitted,qrMediaProfileAdmitted,grnWorkflowProfileAdmitted,stockReadProfileAdmitted,employeeCountProfileAdmitted,phase1DirectProfileAdmitted,phase1InventoryProfileAdmitted,masterReadProfileAdmitted,employeeP3ProfileAdmitted,governedMastersProfileAdmitted} from '../live/employee-login-profile.ts';
export type LoginDestination='proof'|'masters'|'intake'|'roles'|'stores'|'employee';
export function liveWorkspaceRoutesAdmitted(e:OperatorEnv):boolean{
 return !hostedOperatorAttempt(e)&&e.HFT_LIVE_R1_IDENTITY_PROOF_MODE===undefined&&
 e.HFT_LIVE_R1_PROFILE==='HFT_R1_PRODUCTION_LIVE_MASTERS_V1'&&
 ['production','production-qualification'].includes(e.HFT_ENVIRONMENT??'')&&e.HFT_LIVE_POSTING_ENABLED==='false'&&
 (e.HFT_ENVIRONMENT!=='production'||e.VERCEL_ENV==='production')&&
 e.HFT_ROLE_ASSIGNMENT_RUNTIME_PROFILE===undefined&&e.HFT_DRAFT_RUNTIME_PROFILE===undefined&&
 e.HFT_STORES_RUNTIME_PROFILE===undefined&&e.HFT_MASTERS_RUNTIME_PROFILE===undefined;
}
/** Presentation only in the existing non-posting Masters qualification profile.
 * No session, reader, stock or data authority is inferred from this route.
 */
export function misPresentationAdmitted(e:OperatorEnv):boolean{
 return liveWorkspaceRoutesAdmitted(e)&&e.HFT_ENVIRONMENT==='production-qualification'&&
 e.VERCEL_ENV!=='production'&&e.HFT_AUTH_SOURCE==='verified'&&e.HFT_OPERATIONS_SOURCE==='database'&&
 e.HFT_MIS_REQUIREMENTS_PROFILE===undefined;
}
export function intakeWorkspaceRouteAdmitted(e:OperatorEnv):boolean{
 return liveWorkspaceRoutesAdmitted(e)&&e.HFT_INTAKE_PROFILE==='HFT_INTAKE_OWNER_REVIEW_V1'&&e.HFT_ENVIRONMENT==='production-qualification'&&e.VERCEL_ENV==='preview';
}
export function assertLoginDestination(e:OperatorEnv,d:LoginDestination):void{
 if(employeeLoginAttempt(e)){if((d==='employee'||d==='roles')&&employeeLoginProfileAdmitted(e))return;}
 else if(hostedOperatorAttempt(e)){
  const mode=hostedOperatorMode(e);
  if(d==='roles'||d==='stores'&&mode==='ROLES_RECEIVE')return;
 }else if(e.HFT_LIVE_R1_IDENTITY_PROOF_MODE!==undefined){
  if(d==='proof'&&identityProofModeAdmitted(e)&&e.HFT_INTAKE_PROFILE===undefined)return;
 }else if(liveWorkspaceRoutesAdmitted(e)){
  if(d==='masters'||d==='intake'&&intakeWorkspaceRouteAdmitted(e))return;
 }
 throw Error('WORKSPACE_LOGIN_DESTINATION_DENIED');
}
export function loginDestination(e:OperatorEnv,values:readonly string[]):LoginDestination{
 if(values.length>1)throw Error('WORKSPACE_LOGIN_DESTINATION_DENIED');
 const d=values[0]??(employeeLoginAttempt(e)?'employee':hostedOperatorAttempt(e)?'roles':e.HFT_LIVE_R1_IDENTITY_PROOF_MODE!==undefined?'proof':'masters');
 if(!['proof','masters','intake','roles','stores','employee'].includes(d)||values.length&&d==='proof')throw Error('WORKSPACE_LOGIN_DESTINATION_DENIED');
 assertLoginDestination(e,d as LoginDestination);return d as LoginDestination;
}
export const loginPath=(d:Exclude<LoginDestination,'proof'>)=>({masters:'/masters/live',intake:'/stores/intake',roles:'/settings/users-roles',stores:'/stores/operations',employee:'/employee/account'})[d];
export type ModuleLink={label:string;description:string;href:string|null;status:string};
export function workspaceModules(e:OperatorEnv):ModuleLink[]{
 if(employeeLoginAttempt(e))return employeeLoginProfileAdmitted(e)?[{label:'Employee account',description:'Sign in with your registered corporate email. Current role access is checked on the server.',href:'/employee/account',status:'Verified employee identity'},{label:'Users & Roles',description:'Manage saved employee roles.',href:'/settings/users-roles',status:'Access checked'},...(phase1InventoryProfileAdmitted(e)?[{label:'Inventory operations',description:'Opening stock, transfers, physical counts, reconciliation and transaction history.',href:'/stores/direct',status:'Direct scoped inventory'}]:[]),...(phase1DirectProfileAdmitted(e)?[{label:'Management MIS',description:'Drone Master, BOM and assemblies; active material demand and stock availability.',href:'/mis',status:'Direct planning'}, {label:'Employee & master administration',description:'Create and update employee, item and supplier records; manage shared access.',href:'/masters/direct',status:'Scoped direct access'}]:[]),...((phase1InventoryProfileAdmitted(e)||employeeCountProfileAdmitted(e))?[{label:'Physical count',description:'Record count evidence against an admitted snapshot. No variance posting.',href:'/stores/count',status:'Governed count observations'}]:[]),...((phase1InventoryProfileAdmitted(e)||stockReadProfileAdmitted(e))?[{label:'Inventory & movements',description:'Read authoritative versioned balances, ledger movements and employee custody.',href:'/stores/inventory',status:'Scoped signed ledger read'}]:[]),...((phase1InventoryProfileAdmitted(e)||grnWorkflowProfileAdmitted(e))?[{label:'Procurement, GRN & QC',description:'Admit supplier invoices, inspect and independently release physical receipt evidence.',href:'/stores/receiving',status:'Governed receiving · No stock posting'}]:[]),...(qrMediaProfileAdmitted(e)?[{label:'Stores QR & photographs',description:'Resolve registered labels, print canonical QR and manage version-specific photo evidence.',href:'/stores/identity',status:'Scoped identity and media only'}]:[]),...((governedMastersProfileAdmitted(e)||masterReadProfileAdmitted(e))?[{label:'Governed Item & Supplier Masters',description:governedMastersProfileAdmitted(e)?'Create and edit item descriptions and suppliers; independent review and supplier activation.':'View admitted items and suppliers using the existing canonical reader.',href:'/masters/governed',status:governedMastersProfileAdmitted(e)?'Scoped master requests':'Read only · Writes not activated'}]:[]),{label:'Employee Master',description:employeeP3ProfileAdmitted(e)?'Search, submit governed employee changes, independent review and onboarding.':'Search the existing authorized employee directory.',href:'/masters/employees',status:employeeP3ProfileAdmitted(e)?'Employee access checked':'Read only · Writes not activated'},...(masterReadProfileAdmitted(e)?[{label:'Item, Location & Supplier Masters',description:'Read and search canonical scoped records; stock and master writes remain separate.',href:'/masters/catalog',status:'Read-only · Owner Admin access checked'}]:[])]:[];
 let hosted:'ROLES_ONLY'|'ROLES_RECEIVE'|null=null;
 try{if(hostedOperatorAttempt(e))hosted=hostedOperatorMode(e);}catch{/* no eligible links */}
 const proof=e.HFT_LIVE_R1_IDENTITY_PROOF_MODE!==undefined,live=liveWorkspaceRoutesAdmitted(e),intake=intakeWorkspaceRouteAdmitted(e);
 const ordinary=!proof&&!hostedOperatorAttempt(e)&&e.HFT_LIVE_R1_PROFILE===undefined&&e.HFT_DRAFT_RUNTIME_PROFILE===undefined&&e.HFT_STORES_RUNTIME_PROFILE===undefined&&e.HFT_MASTERS_RUNTIME_PROFILE===undefined;
 const draft=!proof&&!hostedOperatorAttempt(e)&&e.HFT_LIVE_R1_PROFILE===undefined&&e.HFT_DRAFT_RUNTIME_PROFILE!==undefined;
 const retained=!proof&&!hostedOperatorAttempt(e)&&e.HFT_LIVE_R1_PROFILE===undefined&&e.HFT_STORES_RUNTIME_PROFILE!==undefined;
 const link=(label:string,description:string,path:string,ok:boolean,status='Separate admission required'):ModuleLink=>({label,description,href:ok?path:null,status:ok?'Open workspace · access checked':status});
 return [
  link('Live Masters','Recorded employees and master data, not stock approval.','/masters/live',live),
  link('Users & Roles','Canonical employee-based permissions.','/settings/users-roles',!proof&&(hosted!==null||ordinary)),
  link('Stores operations','Protected workflow; independent transaction controls remain.','/stores/operations',!proof&&(hosted==='ROLES_RECEIVE'||retained||ordinary)),
  link('Inventory intake','Owner-only source review, not admitted balances.','/stores/intake',intake),
  misPresentationAdmitted(e)?{label:'Management MIS',description:'Open management overview and Plan My Builds. Approved BOM, stock and procurement data are not admitted.',href:'/mis',status:'Presentation only · data unavailable'}:
  link('Management MIS','Read-only approved BOM requirements; stock readiness separately admitted.','/mis',ordinary||hosted!==null&&misRequirementsConfigured(e),'Awaiting authorized source'),
  link('Draft Masters','Provisional records, distinct from Live Masters.','/draft',draft||ordinary),
  link('Governed Masters','Protected P3 master workflow.','/stores/masters',ordinary)
 ];
}
