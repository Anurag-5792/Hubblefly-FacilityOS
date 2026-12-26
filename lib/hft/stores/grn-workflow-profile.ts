export {grnWorkflowProfileAdmitted} from '../live/employee-login-profile.ts';
import {grnWorkflowProfileAdmitted} from '../live/employee-login-profile.ts';
type Env=Readonly<Record<string,string|undefined>>;
export function grnWorkflowPathAdmitted(path:string,method:string,e:Env){return grnWorkflowProfileAdmitted(e)&&((['/stores/grn','/stores/receiving'].includes(path)&&['GET','HEAD'].includes(method))||(path==='/api/hft/grn-workflow'&&method==='POST'));}
