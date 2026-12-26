import type {ReactNode} from 'react';
import {WorkspaceFrame} from './workspace-frame';
export type WorkspaceIdentity={employeeId?:string;fullName?:string;expiresAt:number};

export type WorkspaceNavigation={label:string;href:string|null;icon?:string};
export const accountNavigation=(roles:boolean,masters=false,employees=false,governed=false,qr=false,receiving=false,stockRead=false,count=false):WorkspaceNavigation[]=>[
 {label:'Employee account',href:'/employee/account',icon:'people'},
 ...(roles?[{label:'Users & Roles',href:'/settings/users-roles',icon:'lock'}]:[]),
 ...(employees?[{label:'Employee Master',href:'/masters/employees',icon:'people'}]:[]),
 ...(governed?[{label:'Governed masters',href:'/masters/governed',icon:'box'}]:[]),
 ...(count?[{label:'Physical count',href:'/stores/count',icon:'box'}]:[]),
 ...(stockRead?[{label:'Inventory & movements',href:'/stores/inventory',icon:'warehouse'}]:[]),
 ...(receiving?[{label:'Procurement, GRN & QC',href:'/stores/receiving',icon:'truck'},{label:'Goods receipt drafts',href:'/stores/grn',icon:'truck'}]:[]),
 ...(qr?[{label:'Stores QR & photographs',href:'/stores/identity',icon:'box'}]:[]),
 ...(masters?[{label:'Master data',href:'/masters/catalog',icon:'box'}]:[])
];
/** Navigation is presentation only; API authorization remains unchanged. */
export function WorkspaceShell(props:{title:string;section:string;description:string;active:string;links:readonly WorkspaceNavigation[];actions?:ReactNode;children:ReactNode;session?:WorkspaceIdentity|null;signInHref?:string}){
 return <WorkspaceFrame {...props}/>;
}
