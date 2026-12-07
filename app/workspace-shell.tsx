import type {ReactNode} from 'react';
import Link from 'next/link';
import {CorporateBrand,Icon} from './masters/live/workspace-components';
import s from './masters/live/workspace.module.css';
import a from './administration.module.css';

export type WorkspaceNavigation={label:string;href:string|null;icon?:string};
export const accountNavigation=(roles:boolean,masters=false,employees=false,governed=false,qr=false,receiving=false,stockRead=false):WorkspaceNavigation[]=>[
 {label:'Employee account',href:'/employee/account',icon:'people'},
 ...(roles?[{label:'Users & Roles',href:'/settings/users-roles',icon:'lock'}]:[]),
 ...(employees?[{label:'Employee Master',href:'/masters/employees',icon:'people'}]:[]),
 ...(governed?[{label:'Governed masters',href:'/masters/governed',icon:'box'}]:[]),
 ...(stockRead?[{label:'Inventory & movements',href:'/stores/inventory',icon:'box'}]:[]),
 ...(receiving?[{label:'Procurement, GRN & QC',href:'/stores/receiving',icon:'box'},{label:'Goods receipt drafts',href:'/stores/grn',icon:'box'}]:[]),
 ...(qr?[{label:'Stores QR & photographs',href:'/stores/identity',icon:'box'}]:[]),
 ...(masters?[{label:'Master data',href:'/masters/catalog',icon:'box'}]:[])
];
/** Navigation is presentation only. API handlers continue to enforce actual access. */
export function WorkspaceShell({title,section,description,active,links,actions,children}:{title:string;section:string;description:string;active:string;links:readonly WorkspaceNavigation[];actions?:ReactNode;children:ReactNode}){
 const nav=[{label:'Dashboard',href:'/',icon:'box'},...links];
 return <div className={s.shell+' '+a.shell}>
  <aside className={s.sidebar+' '+a.sidebar}>
   <CorporateBrand/>
   <p className={s.sideCaption}>WORKSPACE</p>
   <nav className={s.navigation+' '+a.navigation} aria-label="Application navigation">
    {nav.map(n=>n.href?<Link key={n.label} href={n.href} aria-current={active===n.href?'page':undefined} className={active===n.href?s.navSelected:s.navButton}><Icon name={n.icon??'chevron'}/><span>{n.label}</span></Link>:<span key={n.label} className={a.unavailable}>{n.label} · Unavailable</span>)}
   </nav>
  </aside>
  <main className={s.main+' '+a.main} id="workspace-main">
   <header className={s.topbar}><div className={s.breadcrumb}><Link href="/">FacilityOS</Link><Icon name="chevron"/><strong>{section}</strong></div><span className={s.environment}>Stock posting not enabled</span></header>
   <div className={s.content+' '+a.content}>
    <header className={s.pageHeading}><div><p className={s.kicker}>{section}</p><h1>{title}</h1><p>{description}</p></div>{actions&&<div className={a.actions}>{actions}</div>}</header>
    {children}
   </div>
  </main>
 </div>;
}
