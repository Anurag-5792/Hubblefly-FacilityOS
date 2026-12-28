import {planningRelease} from '../../lib/hft/procurement/profile.ts';
import {WorkspaceShell} from '../workspace-shell';
import {DepartmentDesk} from './desk';
export const dynamic='force-dynamic';
export default function Procurement(){
 if(!planningRelease(process.env))return <p>Department planning is unavailable.</p>;
 return <WorkspaceShell title="Employee workspace" section="HFT-OS" description="Hubblefly Technologies"
  active="/procurement" session={null} links={[{label:'Home',href:'/'},{label:'Workspace',href:'/procurement'}]}>
  <DepartmentDesk/>
 </WorkspaceShell>;
}
