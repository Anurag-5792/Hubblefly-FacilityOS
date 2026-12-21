/** Presentation context only. All protected operations recheck server authority. */
export type SharedOperationalScope={legalEntityId:string;siteId:string;warehouseId:string;role:string;roles?:string[]};
export type ProductContext={employeeId:string;fullName?:string;email?:string;legalEntityId:string;siteId:string;expiresAt:number;registrationWarehouses:string[];scopes:{warehouseId:string;permissions:string[]}[];masterReadEnabled?:boolean;employeeMasterEnabled?:boolean;governedMastersEnabled?:boolean;qrMediaEnabled?:boolean;grnWorkflowAvailable?:boolean;stockReadEnabled?:boolean;employeeCountEnabled?:boolean;manufacturingVersionsEnabled?:boolean;phase1DirectEnabled?:boolean;phase1InventoryEnabled?:boolean;planningReadEnabled?:boolean;sharedScopes?:SharedOperationalScope[];sharedScopeState?:'VERIFIED'|'UNAVAILABLE'|'NOT_ENABLED';state?:string};
export class WorkspaceDenied extends Error {constructor(){super('Access denied. Check your warehouse assignment with the administrator.');}}
async function fetchProductContext():Promise<ProductContext|null>{
 const r=await fetch('/api/hft/employee-account',{method:'POST',credentials:'same-origin',cache:'no-store',headers:{'Content-Type':'application/json'},body:JSON.stringify({action:'CONTEXT'})});
 if(r.status===401)return null;
 if(r.status===403)throw new WorkspaceDenied();
 if(!r.ok)throw Error('Workspace unavailable');
 const a=await r.json() as ProductContext;
 if(!a||typeof a.employeeId!=='string'||typeof a.legalEntityId!=='string'||typeof a.siteId!=='string'||!Number.isFinite(a.expiresAt)||a.expiresAt<=Date.now()/1000||!Array.isArray(a.registrationWarehouses)||!Array.isArray(a.scopes)||a.scopes.some(s=>typeof s.warehouseId!=='string'||!Array.isArray(s.permissions)))throw Error('Workspace unavailable');
 // New server response contains freshly verified operational scopes. Older
 // deployments may omit the field; retain a compatibility read for those only.
 const isSharedList=(value:unknown):value is SharedOperationalScope[]=>Array.isArray(value)&&value.every((x:Partial<SharedOperationalScope>)=>x&&typeof x.legalEntityId==='string'&&typeof x.siteId==='string'&&typeof x.warehouseId==='string'&&typeof x.role==='string'&&(x.roles===undefined||Array.isArray(x.roles)&&x.roles.length>0&&x.roles.every(r=>typeof r==='string')&&x.roles.includes(x.role)));
 if(a.phase1DirectEnabled){
  if(a.sharedScopeState==='VERIFIED'&&isSharedList(a.sharedScopes))a.planningReadEnabled=a.sharedScopes.some(x=>(x.roles??[x.role]).includes('PLANNING_VIEWER'));
  else{
   delete a.sharedScopes;delete a.planningReadEnabled;
   if(a.sharedScopeState===undefined)try{const p=await fetch('/api/hft/phase1-direct',{method:'POST',credentials:'same-origin',cache:'no-store',headers:{'Content-Type':'application/json'},body:JSON.stringify({action:'CONTEXT'})});if(p.ok){const c=await p.json();if(c.state==='CONTEXT_VERIFIED'&&isSharedList(c.sharedScopes)){const verified=c.sharedScopes as SharedOperationalScope[];a.sharedScopes=verified;a.planningReadEnabled=verified.some(x=>(x.roles??[x.role]).includes('PLANNING_VIEWER'));}}}catch{/* no inferred authority */}
  }
 }
 return a;
}
let contextFlight:Promise<ProductContext|null>|undefined;
export async function loadProductContext(signal?:AbortSignal,distinguishDenied=false):Promise<ProductContext|null>{
 if(signal?.aborted)throw new DOMException('Aborted','AbortError');
 if(!contextFlight){const p=fetchProductContext();contextFlight=p;void p.finally(()=>{if(contextFlight===p)contextFlight=undefined;}).catch(()=>{});}
 const result=await contextFlight.catch(e=>{if(!distinguishDenied&&e instanceof WorkspaceDenied)return null;throw e;});if(signal?.aborted)throw new DOMException('Aborted','AbortError');return result;
}
export const permits=(a:ProductContext,p:string)=>a.scopes.some(s=>s.permissions.includes(p));
export function canOpenModule(a:ProductContext,path:string){
 const admin=a.registrationWarehouses.length>0;
 switch(path){
 case '/employee/account':return true;
 case '/settings/users-roles':return permits(a,'roles.read');
 case '/masters/employees':return admin||a.employeeMasterEnabled===true&&permits(a,'module.EMPLOYEES.read');
 case '/masters/governed':return admin&&(a.masterReadEnabled===true||a.governedMastersEnabled===true)||a.governedMastersEnabled===true&&(permits(a,'module.ITEMS.read')||permits(a,'module.SUPPLIERS.read'));
 case '/masters/catalog':return a.masterReadEnabled===true&&admin;
 case '/stores/identity':return a.qrMediaEnabled===true&&(a.scopes.some(s=>s.permissions.length>0)||a.sharedScopes?.some(s=>(s.roles??[s.role]).some(r=>['STORES_IN_CHARGE','STORES_OPERATOR','QC_INSPECTOR','PROCUREMENT','INVENTORY_AUDITOR','VIEWER'].includes(r)))===true);
 case '/stores/receiving':case '/stores/grn':return a.phase1InventoryEnabled===true||a.grnWorkflowAvailable===true&&a.scopes.some(s=>s.permissions.length>0);
 case '/stores/inventory':return a.phase1InventoryEnabled===true||a.stockReadEnabled===true&&permits(a,'stock.read');
 case '/stores/dispatch':return a.phase1DirectEnabled===true&&(admin||permits(a,'stores.transfer')||a.sharedScopes?.some(x=>(x.roles??[x.role]).includes('STORES_IN_CHARGE'))===true);
 case '/stores/issue':return a.phase1InventoryEnabled===true&&(admin||permits(a,'stores.issue')||a.sharedScopes?.some(x=>(x.roles??[x.role]).some(r=>['STORES_IN_CHARGE','STORES_OPERATOR'].includes(r)))===true);
 case '/stores/direct':return a.phase1InventoryEnabled===true;
 case '/sfg':return a.phase1DirectEnabled===true&&(admin||permits(a,'planning.read')||permits(a,'stock.read')||a.sharedScopes?.some(x=>(x.roles??[x.role]).some(r=>['STORES_IN_CHARGE','STORES_OPERATOR','INVENTORY_AUDITOR','VIEWER','PROCUREMENT','QC_INSPECTOR','PLANNING_VIEWER'].includes(r)))===true);
 case '/mis':return a.phase1DirectEnabled===true&&(admin||permits(a,'planning.read')||permits(a,'stores.transfer')||a.sharedScopes?.some(x=>(x.roles??[x.role]).some(r=>['PLANNING_VIEWER','STORES_IN_CHARGE'].includes(r)))===true);
 case '/masters/direct':return a.phase1DirectEnabled===true;
 case '/stores/count':return a.phase1InventoryEnabled===true||a.employeeCountEnabled===true&&permits(a,'stock.read');
 default:return false;
 }
}

export type OperationalScope={legalEntityId:string;siteId:string;warehouseId:string};
export function inventoryActionScope(a:ProductContext,action:'inward'|'outward'|'mis',preferred?:OperationalScope):OperationalScope|null{
 if(action==='mis'?a.phase1DirectEnabled!==true:a.phase1InventoryEnabled!==true)return null;
 const own=(warehouseId:string):OperationalScope=>({legalEntityId:a.legalEntityId,siteId:a.siteId,warehouseId});
 const scopes=[...a.registrationWarehouses.map(own),...a.scopes.filter(s=>action==='inward'?s.permissions.some(p=>['stores.receive','procurement.manage'].includes(p)):action==='outward'?s.permissions.includes('stores.issue'):s.permissions.some(p=>['planning.read','stores.transfer'].includes(p))).map(s=>own(s.warehouseId)),...(a.sharedScopes??[]).filter(s=>(s.roles??[s.role]).some(r=>(action==='inward'?['STORES_IN_CHARGE','STORES_OPERATOR','PROCUREMENT']:action==='outward'?['STORES_IN_CHARGE','STORES_OPERATOR']:['STORES_IN_CHARGE','PLANNING_VIEWER']).includes(r))).map(s=>({legalEntityId:s.legalEntityId,siteId:s.siteId,warehouseId:s.warehouseId}))];
 return (preferred?scopes.find(s=>s.legalEntityId===preferred.legalEntityId&&s.siteId===preferred.siteId&&s.warehouseId===preferred.warehouseId):scopes[0])??null;
}

