import {WorkspaceShell} from './workspace-shell';
import s from './product-shell.module.css';
/** Public dashboard shell only. No employee, stock or permission data is exposed. */
export function ProductLogin({checking=false,error=false,onRetry}:{checking?:boolean;error?:boolean;onRetry?:()=>void}){
 return <WorkspaceShell title="Dashboard" section="Overview" description="Inventory and operational workspace" active="/" links={[]} session={null} signInHref="/api/hft/live-masters/auth/start?return=employee">
  <section className={s.welcome}>
   <div><h2>Welcome to HFT-OS</h2><p>Use Sign in in the top-right corner to open your assigned workspace with your registered Google account.</p></div>
  </section>
  {checking&&<p role="status" className={s.feedback}>Checking your session…</p>}
  {!checking&&error&&<div role="alert" className={s.feedback}>Unable to verify your session. Sign in again or contact your administrator.{onRetry&&<button type="button" onClick={onRetry}>Try again</button>}</div>}
 </WorkspaceShell>;
}
