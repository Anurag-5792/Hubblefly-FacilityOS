import {employeeLoginProfileAdmitted} from '../live/employee-login-profile';
type Env=Readonly<Record<string,string|undefined>>;
export function qrMediaProfileAdmitted(e:Env):boolean{
 return employeeLoginProfileAdmitted(e)&&e.HFT_HF102_QR_MEDIA_PROFILE==='HFT_R1_QR_MEDIA_RETAINED_V1'&&
 e.HFT_HF102_QR_MEDIA_PG_LOGIN==='hft_r1_qr_media_np_login'&&
 /^[0-9a-f]{64}$/.test(e.HFT_HF102_QR_MEDIA_ADMISSION_SHA256??'')&&e.HFT_HF102_QR_MEDIA_ADMISSION_SHA256!=='0'.repeat(64);
}
export function qrMediaPathAdmitted(path:string,method:string,e:Env):boolean{
 return qrMediaProfileAdmitted(e)&&((path==='/stores/identity'&&['GET','HEAD'].includes(method))||(path==='/api/hft/qr-media'&&method==='POST'));
}
