import {qrMediaProfileAdmitted} from './qr-media-profile';
type Env=Readonly<Record<string,string|undefined>>;
export function grnWorkflowProfileAdmitted(e:Env):boolean{
 return qrMediaProfileAdmitted(e)&&e.HFT_HF105_GRN_PROFILE==='HFT_R1_GRN_QC_RETAINED_V1'&&e.HFT_HF105_GRN_PG_LOGIN==='hft_r1_grn_workflow_np_login'&&/^[0-9a-f]{64}$/.test(e.HFT_HF105_GRN_ADMISSION_SHA256??'')&&e.HFT_HF105_GRN_ADMISSION_SHA256!=='0'.repeat(64);
}
export function grnWorkflowPathAdmitted(path:string,method:string,e:Env){return grnWorkflowProfileAdmitted(e)&&((path==='/stores/grn'&&['GET','HEAD'].includes(method))||(path==='/api/hft/grn-workflow'&&method==='POST'));}
