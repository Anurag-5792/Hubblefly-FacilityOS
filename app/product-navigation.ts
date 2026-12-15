import {canOpenModule,type ProductContext} from './product-session';
import type {WorkspaceNavigation,WorkspaceIdentity} from './workspace-shell';
export const moduleDetails:Record<string,{label:string;icon:string;description:string}>={
 '/stores/direct':{label:'Inventory & Stores',icon:'warehouse',description:'Opening stock, receipts, issues, returns, transfers, balances and counts.'},
 '/stores/issue':{label:'Issue Material / SFG',icon:'box',description:'Issue available items and assemblies to an authorized employee, with exact batch, serial and storage position.'},
 '/stores/dispatch':{label:'Dispatch documents',icon:'truck',description:'Delivery challan preparation and external e-way bill references.'},
 '/stores/receiving':{label:'Procurement & receiving',icon:'truck',description:'Supplier invoices and receiving records.'},
 '/stores/grn':{label:'Goods receipts',icon:'truck',description:'Invoice-linked receiving and QC.'},
 '/stores/inventory':{label:'Inventory & movements',icon:'history',description:'View recorded inventory operations.'},
 '/stores/count':{label:'Physical count',icon:'check',description:'Record count observations.'},
 '/stores/identity':{label:'QR & photographs',icon:'box',description:'Scan and print registered QR labels.'},
 '/masters/direct':{label:'Master data',icon:'box',description:'Employees, items, suppliers, stock identities, locations and warehouses.'},
 '/masters/employees':{label:'Employee Master',icon:'people',description:'Search the employee directory.'},
 '/masters/governed':{label:'Item & Supplier Masters',icon:'box',description:'Browse governed master records.'},
 '/masters/catalog':{label:'Master catalogue',icon:'warehouse',description:'Read items, suppliers and storage locations.'},
 '/settings/users-roles':{label:'Users & Roles',icon:'lock',description:'Manage employee access and assigned roles.'},
 '/sfg':{label:'SFG Management',icon:'boxes',description:'Assembly master, actual available stock, custody, design references and BOM revisions.'},
 '/mis':{label:'Management MIS',icon:'site',description:'Live inventory and stock movements, migration coverage, drone models and BOM planning.'},
 '/employee/account':{label:'My account',icon:'people',description:'Profile and registered account details.'}
};
export function isProductContext(value:WorkspaceIdentity|null):value is ProductContext{
 if(!value)return false;
 const c=value as Partial<ProductContext>;
 return typeof c.employeeId==='string'&&typeof c.legalEntityId==='string'&&typeof c.siteId==='string'&&Array.isArray(c.registrationWarehouses)&&Array.isArray(c.scopes)&&typeof c.expiresAt==='number'&&c.expiresAt>Date.now()/1000;
}
/** Presentation-only navigation; every data request still checks server authority. */
export type NavigationEntry=WorkspaceNavigation&{available?:boolean};
/** Stable ordered menu topology; only the enabled state follows fresh authorization.
 * Disabled rows are presentation only and never contain a navigation link. */
export function productNavigation(c:ProductContext|null):NavigationEntry[]{
 return Object.entries(moduleDetails).map(([href,m])=>({href,label:m.label,icon:m.icon,available:c!==null&&canOpenModule(c,href)}));
}
const groups=[
 {title:'Overview',matches:(p:string)=>p==='/'},
 {title:'Operations',matches:(p:string)=>['/stores/direct','/stores/issue','/stores/dispatch','/stores/inventory','/stores/receiving','/stores/grn','/stores/count','/stores/identity'].includes(p)},
 {title:'Master data & access',matches:(p:string)=>p==='/masters/direct'||p.startsWith('/settings')},
 {title:'Planning',matches:(p:string)=>p==='/mis'||p==='/sfg'},
 {title:'Reference views',matches:(p:string)=>p.startsWith('/stores/')||p.startsWith('/masters/')},
 {title:'Account',matches:(p:string)=>p==='/employee/account'}
];
export function navigationGroups<T extends WorkspaceNavigation>(links:readonly T[]){
 const unique=links.filter((n,i)=>links.findIndex(x=>n.href?x.href===n.href:!x.href&&x.label===n.label)===i);
 const matched=new Set<T>();
 const result=groups.map(g=>({title:g.title,links:unique.filter(n=>{if(matched.has(n)||!n.href||!g.matches(n.href))return false;matched.add(n);return true;})})).filter(g=>g.links.length);
 const other=unique.filter(n=>!matched.has(n));if(other.length)result.push({title:'Other workspaces',links:other});
 return result;
}
