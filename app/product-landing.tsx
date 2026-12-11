'use client';
import {useCallback,useEffect,useState} from 'react';
import Link from 'next/link';
import {WorkspaceShell} from './workspace-shell';
import {ProductLogin} from './product-login';
import {loadProductContext,canOpenModule,type ProductContext} from './product-session';
import {Icon} from './masters/live/workspace-components';
import type {ModuleLink} from '../lib/hft/ui-reuse/workspace-profile';
import s from './product-shell.module.css';
const labels:Record<string,{name:string;icon:string;description:string}>={
 '/employee/account':{name:'My account',icon:'people',description:'Profile and registered account details.'},
 '/settings/users-roles':{name:'Users & Roles',icon:'lock',description:'Manage employee access and assigned roles.'},
 '/masters/employees':{name:'Employee Master',icon:'people',description:'Search the employee directory.'},
 '/masters/governed':{name:'Item & Supplier Masters',icon:'box',description:'Browse and manage governed records.'},
 '/masters/catalog':{name:'Master catalogue',icon:'warehouse',description:'Browse items, suppliers and storage locations.'},
 '/stores/identity':{name:'QR & photographs',icon:'box',description:'Scan registered labels and manage item identity.'},
 '/stores/receiving':{name:'Procurement & receiving',icon:'truck',description:'Supplier invoices, GRN and quality checks.'},
 '/stores/grn':{name:'Goods receipts',icon:'truck',description:'Review receiving preparation.'},
 '/stores/inventory':{name:'Inventory & movements',icon:'warehouse',description:'View stock and custody records.'},
 '/stores/direct':{name:'Inventory operations',icon:'warehouse',description:'Opening stock, transfers, counts and movement history.'},
 '/mis':{name:'Management MIS',icon:'site',description:'Drone models, BOMs, assemblies and material requirements.'},
 '/masters/direct':{name:'Employee & master administration',icon:'people',description:'Direct employee, item and supplier management; shared access.'},
 '/stores/count':{name:'Physical count',icon:'check',description:'Record physical count observations.'},
};
export function ProductLanding({modules,authUnavailable=false}:{modules:readonly ModuleLink[];authUnavailable?:boolean}){
 const [context,setContext]=useState<ProductContext|null>(null),[checking,setChecking]=useState(true),[error,setError]=useState(false),[generation,setGeneration]=useState(0);
 const retry=useCallback(()=>{setChecking(true);setGeneration(n=>n+1);},[]);
 useEffect(()=>{const c=new AbortController();loadProductContext(c.signal).then(a=>{if(!c.signal.aborted){setContext(a);setError(false);}}).catch(()=>{if(!c.signal.aborted){setContext(null);setError(true);}}).finally(()=>{if(!c.signal.aborted)setChecking(false);});return()=>c.abort();},[generation]);
 useEffect(()=>{if(!context)return;const timer=setTimeout(()=>{setContext(null);setError(false);},Math.max(0,context.expiresAt*1000-Date.now()));return()=>clearTimeout(timer);},[context]);
 if(!context)return <ProductLogin checking={checking} error={error||authUnavailable} onRetry={retry}/>;
 const visible=modules.filter(m=>m.href&&canOpenModule(context,m.href)).map(m=>{const details=labels[m.href!]??{name:m.label,description:m.description,icon:'box'};return {...m,label:details.name,description:details.description,icon:details.icon};});
 return <WorkspaceShell title="Dashboard" section="Overview" description="Your facility workspace" active="/" links={visible} session={context}>
  <section className={s.welcome}><div><p className={s.eyebrow}>YOUR WORKSPACE</p><h2>Welcome, {context.fullName||context.employeeId}</h2><p>{context.siteId} · {context.scopes.length?context.scopes.map(x=>x.warehouseId).join(', '):'Awaiting role assignment'}</p></div><span className={s.scopeBadge}><Icon name="check"/>Signed in</span></section>
  <div className={s.sectionTitle}><h2>Applications</h2><span>{visible.length} available to your account</span></div>
  <div className={s.appGrid}>{visible.map(m=><Link key={m.href} href={m.href!} className={s.appCard}><div className={s.appCardTop}><span className={s.appIcon}><Icon name={m.icon}/></span><Icon name="chevron"/></div><h3>{m.label}</h3><p>{m.description}</p><span className={s.moduleState}>{m.href==='/masters/employees'&&context.employeeMasterEnabled!==true||m.href==='/masters/governed'&&context.governedMastersEnabled!==true||m.href==='/masters/catalog'?'Read only':'Open workspace'}</span></Link>)}</div>
  {context.state==='PENDING_ROLE'&&<p className={s.feedback}>Your account is registered. Your administrator must assign access to additional modules.</p>}
 </WorkspaceShell>;
}
