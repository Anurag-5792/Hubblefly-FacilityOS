import ManagementWorkspace from './management-workspace';
import DirectPlanning from './direct-planning';
import {phase1DirectProfileAdmitted} from '../../lib/hft/live/employee-login-profile';
import {misRequirementsConfigured} from '../../lib/hft/planning/mis-profile';
import {misPresentationAdmitted} from '../../lib/hft/ui-reuse/workspace-profile';
export const dynamic='force-dynamic';
export default async function MISPage({searchParams}:{searchParams:Promise<{scope?:string|string[];view?:string}>}){const p=await searchParams;if(phase1DirectProfileAdmitted(process.env))return <DirectPlanning key={JSON.stringify([p.view,p.scope])} initialArea={p.view==='bom'?'BOM':p.view==='models'?'Models':p.view==='capacity'?'Demand':'MIS'} initialReview={p.view==='bom-review'} initialScope={typeof p.scope==='string'?p.scope:''}/>;return <ManagementWorkspace presentationOnly={misPresentationAdmitted(process.env)} requirementsOnly={misRequirementsConfigured(process.env)}/>;}
