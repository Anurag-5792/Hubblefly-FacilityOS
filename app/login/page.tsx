import {redirect} from 'next/navigation';
import {employeeLoginProfileAdmitted} from '../../lib/hft/live/employee-login-profile';
import {ProductLogin} from '../product-login';
export const dynamic='force-dynamic';
export default async function LoginPage({searchParams}:{searchParams:Promise<{auth?:string}>}){
 if(!employeeLoginProfileAdmitted(process.env))redirect('/');
 const p=await searchParams;return <ProductLogin error={p.auth==='unavailable'}/>;
}
