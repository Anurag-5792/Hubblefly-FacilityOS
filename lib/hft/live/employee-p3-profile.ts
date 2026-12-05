import {employeeLoginProfileAdmitted} from './employee-login-profile.ts';
export const EMPLOYEE_P3_PROFILE='HFT_R1_CANONICAL_EMPLOYEE_P3_V1';
type Env=Readonly<Record<string,string|undefined>>;
/** Independent, explicit nonposting HF101 extension. No legacy profile merging. */
export function employeeP3ProfileAdmitted(e:Env):boolean{
 return employeeLoginProfileAdmitted(e)&&e.HFT_EMPLOYEE_P3_PROFILE===EMPLOYEE_P3_PROFILE&&
 /^[0-9a-f]{64}$/.test(e.HFT_EMPLOYEE_P3_ADMISSION_SHA256??'')&&e.HFT_EMPLOYEE_P3_ADMISSION_SHA256!=='0'.repeat(64);
}
