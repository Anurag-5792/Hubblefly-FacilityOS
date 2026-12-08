import ManagementWorkspace from './management-workspace';
import {misRequirementsConfigured} from '../../lib/hft/planning/mis-profile';
import {misPresentationAdmitted,workspaceModules} from '../../lib/hft/ui-reuse/workspace-profile';
import {employeeMisRequirementsProfileAdmitted} from '../../lib/hft/live/employee-login-profile';
export const dynamic='force-dynamic';
export default function MISPage(){const employee=employeeMisRequirementsProfileAdmitted(process.env);return <ManagementWorkspace employeeModules={employee?workspaceModules(process.env):undefined} presentationOnly={misPresentationAdmitted(process.env)} requirementsOnly={employee||misRequirementsConfigured(process.env)}/>;}
