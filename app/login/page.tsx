import {redirect} from 'next/navigation';
import {employeeLoginProfileAdmitted} from '../../lib/hft/live/employee-login-profile';
export const dynamic='force-dynamic';
/** Compatibility entry point; normal employee sign-in starts in the dashboard header. */
export default async function LoginPage({searchParams}:{searchParams:Promise<{auth?:string}>}){
 if(!employeeLoginProfileAdmitted(process.env))redirect('/');
 const p=await searchParams;redirect(p.auth==='unavailable'?'/?auth=unavailable':'/');
}
