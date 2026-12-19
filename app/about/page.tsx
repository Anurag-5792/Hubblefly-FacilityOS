import Link from 'next/link';
import {PublicInformation} from '../public-information';
export const metadata={title:'About HFT-OS'};
export default function AboutPage(){return <PublicInformation title="About HFT-OS">
 <p>HFT-OS is a workforce and facility operations application for authorized employees and participating companies. It brings employee access, item and supplier masters, warehouse locations, procurement, quality inspections, inventory movements, material custody, QR traceability, BOMs and material planning into a common workspace.</p>
 <h2>Why Google sign-in is used</h2><p>Google sign-in identifies an employee using their verified email and Google account identifier. It does not grant business permissions. The organization registers the employee and controls the roles and facility scopes that determine access. HFT-OS does not request access to Google mail, Drive files, contacts or calendars.</p>
 <h2>Access</h2><p>This is a restricted business application, not a public sign-up service. Ask your organization's HFT-OS administrator to register your account and assign the appropriate workplace access.</p>
 <p><Link href="/login">Sign in to the employee workspace</Link></p>
 <p>Read the <Link href="/privacy">privacy policy</Link> and <Link href="/terms">terms of use</Link> before signing in.</p>
 </PublicInformation>;}
