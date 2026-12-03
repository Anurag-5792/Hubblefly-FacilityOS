import Link from 'next/link';
import {WorkspaceShell,accountNavigation} from '../workspace-shell';
export default function SettingsPage(){return <WorkspaceShell title="Settings" section="Administration" description="Employee identity and scoped access administration." active="/settings" links={accountNavigation(true)}>
 <div className="content-grid"><section className="panel"><h2>Employee account</h2><p className="masters-help">Review your registered identity and current access.</p><p><Link className="mis-link" href="/employee/account">Open Employee account</Link></p></section>
 <section className="panel"><h2>Users &amp; Roles</h2><p className="masters-help">Assign application roles to existing active employees. Review permissions, scope, dates and assignment history.</p><p><Link className="mis-link" href="/settings/users-roles">Open Role Assignment</Link></p></section></div>
 </WorkspaceShell>;}
