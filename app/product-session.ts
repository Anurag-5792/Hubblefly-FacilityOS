/** Presentation context only. All protected operations recheck server authority. */
export type ProductContext={employeeId:string;fullName?:string;email?:string;legalEntityId:string;siteId:string;expiresAt:number;registrationWarehouses:string[];scopes:{warehouseId:string;permissions:string[]}[];masterReadEnabled?:boolean;employeeMasterEnabled?:boolean;governedMastersEnabled?:boolean;qrMediaEnabled?:boolean;grnWorkflowAvailable?:boolean;stockReadEnabled?:boolean;employeeCountEnabled?:boolean;manufacturingVersionsEnabled?:boolean;phase1DirectEnabled?:boolean;phase1InventoryEnabled?:boolean;state?:string};
export async function loadProductContext(signal?:AbortSignal):Promise<ProductContext|null>{
 const r=await fetch('/api/hft/employee-account',{method:'POST',credentials:'same-origin',cache:'no-store',headers:{'Content-Type':'application/json'},body:JSON.stringify({action:'CONTEXT'}),signal});
 if(r.status===401||r.status===403)return null;
 if(!r.ok)throw Error('Workspace unavailable');
 const a=await r.json() as ProductContext;
 if(!a||typeof a.employeeId!=='string'||typeof a.legalEntityId!=='string'||typeof a.siteId!=='string'||!Number.isFinite(a.expiresAt)||a.expiresAt<=Date.now()/1000||!Array.isArray(a.registrationWarehouses)||!Array.isArray(a.scopes)||a.scopes.some(s=>typeof s.warehouseId!=='string'||!Array.isArray(s.permissions)))throw Error('Workspace unavailable');
 return a;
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
 case '/stores/identity':return a.qrMediaEnabled===true&&a.scopes.some(s=>s.permissions.length>0);
 case '/stores/receiving':case '/stores/grn':return a.grnWorkflowAvailable===true&&a.scopes.some(s=>s.permissions.length>0);
 case '/stores/inventory':return a.stockReadEnabled===true&&permits(a,'stock.read');
 case '/stores/direct':return a.phase1InventoryEnabled===true;
 case '/mis':return admin&&a.phase1DirectEnabled===true;
 case '/masters/direct':return a.phase1DirectEnabled===true;
 case '/stores/count':return a.employeeCountEnabled===true&&permits(a,'stock.read');
 default:return false;
 }
}
