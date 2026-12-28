import {planningRelease} from '../lib/hft/procurement/profile.ts';
import Link from 'next/link';
import {employeeLoginAttempt,employeeLoginProfileAdmitted} from '../lib/hft/live/employee-login-profile';
import {ProductLanding} from './product-landing';
import {WorkspaceShell} from './workspace-shell';
import {workspaceModules} from '../lib/hft/ui-reuse/workspace-profile';
export const dynamic='force-dynamic';
/** Navigation only. No business data or authority is inferred from a route hint. */
export default async function HomePage({searchParams}:{searchParams:Promise<{auth?:string}>}){
 if(planningRelease(process.env))return <WorkspaceShell title="HFT-OS" section="Dashboard"
  description="Sign in with your registered work account." active="/" session={null} links={[{label:'Workspace',href:'/procurement'}]} signInHref="/login">
  <article className="panel"><h2>Employee workspace</h2>
   {(await searchParams).auth==='unavailable'&&<p role="alert">Sign-in unavailable. Check your registered account and try again.</p>}
   <p>Access depends on your assignment and the current release.</p>
   <Link className="mis-link" href="/procurement">Open workspace</Link></article>
 </WorkspaceShell>;
 const modules=workspaceModules(process.env);
 if(employeeLoginAttempt(process.env)&&employeeLoginProfileAdmitted(process.env)){const p=await searchParams;return <ProductLanding modules={modules} authUnavailable={p.auth==='unavailable'}/>;}
 return <WorkspaceShell title="HFT-OS workspace" section="Dashboard" description="Choose a configured module. Identity, permissions and data admission are checked independently." active="/" links={modules}>
  <div className="content-grid">{modules.map(m=><article className="panel" key={m.label}><h2>{m.label}</h2><p className="masters-help">{m.description}</p><p className="status">{m.status}</p>{m.href&&<Link className="mis-link" href={m.href}>Open {m.label}</Link>}</article>)}</div>
 </WorkspaceShell>;
}
