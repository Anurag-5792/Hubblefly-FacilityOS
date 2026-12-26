'use client';
import {scheduleSessionExpiry} from './session-expiry';
import {useEffect,useLayoutEffect,useRef,useState,type ReactNode} from 'react';
import Link from 'next/link';
import {Icon} from './masters/live/workspace-components';
import {ProductBrand} from './product-brand';
import {loadProductContext} from './product-session';
import {isProductContext,moduleDetails,productNavigation,navigationGroups,type NavigationEntry} from './product-navigation';
import type {WorkspaceNavigation,WorkspaceIdentity} from './workspace-shell';
import s from './product-shell.module.css';
import old from './masters/live/workspace.module.css';
import a from './administration.module.css';
const preference='facilityos.sidebar.hidden';
const railScrollPreference='hftos.sidebar.scroll';
export function WorkspaceFrame({title,section,description,active,links,actions,children,session,signInHref}:{title:string;section:string;description:string;active:string;links:readonly WorkspaceNavigation[];actions?:ReactNode;children:ReactNode;session?:WorkspaceIdentity|null;signInHref?:string}){
 const [hidden,setHidden]=useState(false),[identity,setIdentity]=useState<WorkspaceIdentity|null>(session??null),[busy,setBusy]=useState(false),[signoutError,setSignoutError]=useState(false);
 const rail=useRef<HTMLElement|null>(null);
 useLayoutEffect(()=>{try{const v=localStorage.getItem(preference);setHidden(v===null?window.matchMedia('(max-width: 720px)').matches:v==='1');}catch{setHidden(window.matchMedia('(max-width: 720px)').matches);}},[]);
 useLayoutEffect(()=>{if(!hidden&&rail.current)try{rail.current.scrollTop=Number(sessionStorage.getItem(railScrollPreference)||0);}catch{/* UI preference only */}},[hidden]);
 function rememberRail(){if(rail.current&&!hidden)try{sessionStorage.setItem(railScrollPreference,String(rail.current.scrollTop));}catch{/* UI preference only */}}
 function closeMobile(){if(window.matchMedia('(max-width: 720px)').matches){setHidden(true);try{localStorage.setItem(preference,'1');}catch{/* UI preference only */}}}
 useEffect(()=>{if(session!==undefined){setIdentity(null);return;}const c=new AbortController();loadProductContext(c.signal).then(x=>{if(!c.signal.aborted)setIdentity(x);}).catch(()=>{if(!c.signal.aborted)setIdentity(null);});return()=>c.abort();},[session]);
 useEffect(()=>{if(!identity)return;return scheduleSessionExpiry(identity.expiresAt,()=>setIdentity(null));},[identity]);
 function toggle(){setHidden(v=>{const next=!v;try{localStorage.setItem(preference,next?'1':'0');}catch{/* preference only */}return next;});}
 async function signOut(){if(busy)return;setBusy(true);setSignoutError(false);try{const r=await fetch('/api/hft/live-masters/signout',{method:'POST',credentials:'same-origin',cache:'no-store'});if(!r.ok)throw Error('Sign out');window.location.assign('/');}catch{setSignoutError(true);setBusy(false);}}
 const current=session===undefined?identity:session;
 const profileName=current?.fullName||current?.employeeId||'My account';
 const product=isProductContext(current)?current:null;
 const employeeMenu=!!product||!!signInHref||Object.hasOwn(moduleDetails,active);
 const eligible:readonly NavigationEntry[]=employeeMenu?productNavigation(product):links;
 const nav=navigationGroups<NavigationEntry>([{label:'Dashboard',href:'/',icon:'home',available:true},...eligible.filter(x=>x.href!=='/')]);
 return <div className={old.shell+' '+a.shell+' '+s.shell} data-sidebar-hidden={hidden?'true':'false'}>
  <a className={s.skipLink} href="#workspace-main">Skip to workspace</a>
  {!hidden&&<button type="button" className={s.railScrim} aria-label="Close navigation drawer" onClick={toggle}/>}
  <aside id="facilityos-sidebar" className={s.sidebar} hidden={hidden}>
   <div className={s.railBrand}><Link href="/" className={s.brandLink} aria-label="HFT-OS dashboard" onClick={closeMobile}><ProductBrand/></Link><button type="button" className={s.railClose} aria-label="Close navigation" onClick={toggle}><Icon name="close"/></button></div>
   <nav ref={rail} onScroll={rememberRail} aria-label="Application navigation" className={s.nav}>
    {nav.map(group=><div key={group.title} className={s.navGroup}><p className={s.navTitle}>{group.title}</p>{group.links.map(n=>n.href&&n.available!==false?<Link key={n.href} data-nav-path={n.href} href={n.href} onClick={closeMobile} aria-current={active===n.href?'page':undefined} className={active===n.href?s.navActive:s.navLink}><Icon name={n.icon??'chevron'}/><span>{n.label}</span></Link>:<span key={n.href??n.label} data-nav-path={n.href??undefined} className={s.navUnavailable} aria-disabled="true" title="Unavailable or access not yet verified"><Icon name={n.icon??'chevron'}/><span>{n.label}</span></span>)}</div>)}
   </nav>
   <div className={s.railFooter}><Icon name="lock"/><span>{current?'Access follows your assigned roles':'Sign in to access your workspace'}</span></div>
  </aside>
  <main id="workspace-main" tabIndex={-1} className={old.main+' '+a.main+' '+s.main}>
   <header className={s.topbar}>
    <div className={s.headerStart}>{hidden&&<Link href="/" className={s.collapsedBrand} aria-label="HFT-OS dashboard"><ProductBrand/></Link>}<button type="button" className={s.menuButton} aria-controls="facilityos-sidebar" aria-expanded={!hidden} aria-label={hidden?'Show sidebar':'Hide sidebar'} title={hidden?'Show sidebar':'Hide sidebar'} onClick={toggle}><Icon name="sidebar"/></button><div className={s.breadcrumb}><Link href="/">HFT-OS</Link><Icon name="chevron"/><strong>{section}</strong></div></div>
    <div className={s.account}>{current?<><Link href="/employee/account" className={s.profile} title={profileName}><span className={s.avatar}>{profileName.slice(0,1).toUpperCase()}</span><span>{profileName}<small>{product?product.legalEntityId+' · Employee account':'Employee account'}</small></span></Link><button type="button" className={s.logout} disabled={busy} onClick={()=>void signOut()} aria-label="Sign out of HFT-OS"><Icon name="logout"/><span>{busy?'Signing out…':'Sign out'}</span></button></>:signInHref?<a className={s.googleButton+' '+s.headerSignIn} href={signInHref} aria-label="Sign in with Google"><span aria-hidden="true" className={s.googleMark}>G</span>Sign in</a>:<Link className={s.signinLink} href="/">Home</Link>}</div>
   </header>
   <div className={s.content+' '+a.content}>
    {signoutError&&<p role="alert" className={s.feedback}>Sign-out could not be confirmed. Try again.</p>}
    <header className={s.heading}><div><h1>{title}</h1><p>{description}</p></div>{actions&&<div className={a.actions}>{actions}</div>}</header>
    {children}
    <footer className={s.loginFooter}><Link href="/about">About</Link> · <Link href="/privacy">Privacy policy</Link> · <Link href="/terms">Terms of use</Link></footer>
   </div>
  </main>
 </div>;
}
