export {qrMediaProfileAdmitted} from '../live/employee-login-profile.ts';
import {qrMediaProfileAdmitted} from '../live/employee-login-profile.ts';
type Env=Readonly<Record<string,string|undefined>>;
export function qrMediaPathAdmitted(path:string,method:string,e:Env):boolean{return qrMediaProfileAdmitted(e)&&((path==='/stores/identity'&&['GET','HEAD'].includes(method))||(path==='/api/hft/qr-media'&&method==='POST'));}
