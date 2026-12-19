'use client';
import {scheduleSessionExpiry} from './session-expiry';
import {useCallback,useEffect,useState} from 'react';
import Link from 'next/link';
import {WorkspaceShell} from './workspace-shell';
import {ProductLogin} from './product-login';
import {loadProductContext,canOpenModule,inventoryActionScope,type ProductContext} from './product-session';
import InventoryActions from './stores/inventory-actions';
import DashboardSummaryCards from './mis/dashboard-summary-cards';
import {Icon} from './masters/live/workspace-components';
import type {ModuleLink} from '../lib/hft/ui-reuse/workspace-profile';
import s from './product-shell.module.css';
import {moduleDetails,navigationGroups} from './product-navigation';
export function ProductLanding({modules,authUnavailable=false}:{modules:readonly ModuleLink[];authUnavailable?:boolean}){
 const [context,setContext]=useState<ProductContext|null>(null),[checking,setChecking]=useState(true),[error,setError]=useState(false),[generation,setGeneration]=useState(0);
 const retry=useCallback(()=>{setChecking(true);setGeneration(n=>n+1);},[]);
 useEffect(()=>{const c=new AbortController();loadProductContext(c.signal).then(a=>{if(!c.signal.aborted){setContext(a);setError(false);}}).catch(()=>{if(!c.signal.aborted){setContext(null);setError(true);}}).finally(()=>{if(!c.signal.aborted)setChecking(false);});return()=>c.abort();},[generation]);
 useEffect(()=>{if(!context)return;return scheduleSessionExpiry(context.expiresAt,()=>{setContext(null);setError(false);});},[context]);
 if(!context)return <ProductLogin checking={checking} error={error||authUnavailable} onRetry={retry}/>;
 const misScope=inventoryActionScope(context,'mis');
 const visible=modules.filter(m=>m.href&&canOpenModule(context,m.href)).map(m=>{const details=moduleDetails[m.href!]??{label:m.label,description:m.description,icon:'box'};return {...m,label:details.label,description:details.description,icon:details.icon};});
 return <WorkspaceShell title="Dashboard" section="Overview" description="Your facility workspace" active="/" links={visible} session={context}>
  <section className={s.welcome}><div><p className={s.eyebrow}>OPERATIONS WORKSPACE</p><h2>Welcome, {context.fullName||context.employeeId}</h2><p>{context.legalEntityId} · Home site: {context.siteId}</p></div><span className={s.scopeBadge}><Icon name="check"/>Signed in</span></section>
  {misScope&&<DashboardSummaryCards key={JSON.stringify(misScope)} scope={misScope}/>}
  <section className={s.dashboardSummary} aria-label="Your verified account context">
   <div><span>Accessible applications</span><strong>{visible.length}</strong><small>Based on your current access</small></div>
   <div><span>Employee code</span><strong className={s.summaryText}>{context.employeeId}</strong><small>Registered account</small></div>
   <div><span>Home company</span><strong className={s.summaryText}>{context.legalEntityId}</strong><small>Operational scope is selected in each workspace</small></div>
  </section>
  <InventoryActions inward={inventoryActionScope(context,'inward')} outward={inventoryActionScope(context,'outward')} mis={inventoryActionScope(context,'mis')}/>
  <div className={s.sectionTitle}><h2>Applications</h2><span>Choose a workspace</span></div>
  {navigationGroups(visible).map(group=><section className={s.appGroup} key={group.title}><h3>{group.title}</h3><div className={s.appGrid}>{group.links.map(m=><Link key={m.href} href={m.href!} className={s.appCard}><span className={s.appIcon}><Icon name={m.icon}/></span><div className={s.appCardBody}><h4>{m.label}</h4><p>{m.description}</p><span className={s.moduleState}>{m.href==='/masters/employees'&&context.employeeMasterEnabled!==true||m.href==='/masters/governed'&&context.governedMastersEnabled!==true||m.href==='/masters/catalog'?'Read only':'Open workspace'}</span></div><span className={s.cardArrow}><Icon name="chevron"/></span></Link>)}</div></section>)}
  {context.sharedScopes?.length? <section className={s.welcome}><div><h2>Assigned operational workspaces</h2>{context.sharedScopes.map(x=><p key={JSON.stringify([x.legalEntityId,x.siteId,x.warehouseId,x.role])}>{x.legalEntityId} / {x.siteId} / {x.warehouseId} · {(x.roles??[x.role]).map(r=>r.replaceAll('_',' ')).join(', ')}</p>)}</div></section>:context.state==='PENDING_ROLE'&&<p className={s.feedback}>{context.phase1DirectEnabled&&context.sharedScopes===undefined?'Home account verified. Shared-company access could not be verified; open the authorized workspace to retry.':'Your account is registered. No active operational assignment was returned.'}</p>}
 </WorkspaceShell>;
}
