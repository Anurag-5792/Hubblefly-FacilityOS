/** HF101 is a distinct nonproduction identity/role profile, never a stock profile. */
type Env=Readonly<Record<string,string|undefined>>;
export const EMPLOYEE_LOGIN_PROFILE='HFT_R1_CANONICAL_EMPLOYEE_LOGIN_V1';
export const EMPLOYEE_LOGIN_ISSUER='hft-r1-employee-v1';
export const EMPLOYEE_LOGIN_AUDIENCE='hft-r1-canonical-employee-v1';
export const employeeLoginAttempt=(e:Env)=>e.HFT_EMPLOYEE_LOGIN_PROFILE!==undefined;
const conflicts=['HFT_LIVE_R1_PROFILE','HFT_LIVE_R1_IDENTITY_PROOF_MODE','HFT_HOSTED_OPERATOR_PROFILE','HFT_HOSTED_OPERATOR_MODE',
 'HFT_HOSTED_OPERATOR_ACTORS_JSON','HFT_LIVE_R1_OIDC_APPROVED_ACTORS_JSON','HFT_INTAKE_PROFILE','HFT_STORES_RUNTIME_PROFILE',
 'HFT_MASTERS_RUNTIME_PROFILE','HFT_DRAFT_RUNTIME_PROFILE','HFT_MIS_REQUIREMENTS_PROFILE','HFT_LIVE_R1_PASSWORD'];
const pin=(s:string|undefined)=>!!s&&/^[0-9a-f]{64}$/.test(s)&&s!=='0'.repeat(64);
export function employeeLoginProfileAdmitted(e:Env):boolean{
 return e.HFT_EMPLOYEE_LOGIN_PROFILE===EMPLOYEE_LOGIN_PROFILE&&e.NODE_ENV==='production'&&e.VERCEL_ENV==='preview'&&
 e.HFT_ENVIRONMENT==='retained-stores-nonproduction'&&e.HFT_AUTH_SOURCE==='verified'&&e.HFT_OPERATIONS_SOURCE==='database'&&e.HFT_LIVE_POSTING_ENABLED==='false'&&
 e.HFT_ROLE_ASSIGNMENT_RUNTIME_PROFILE==='HFT_R1_APP_ROLES_RETAINED_NP_077_V1'&&e.HFT_ROLE_RESOURCE_PROJECT==='wandering-cake-50222227'&&
 e.HFT_ROLE_RESOURCE_BRANCH==='br-shiny-night-b3qgsj8t'&&e.HFT_ROLE_PG_DATABASE==='hft_r1_retained_masters_np077'&&e.HFT_ROLE_PG_SERVER_VERSION_NUM==='180007'&&
 e.HFT_SESSION_ISSUER===EMPLOYEE_LOGIN_ISSUER&&e.HFT_SESSION_AUDIENCE===EMPLOYEE_LOGIN_AUDIENCE&&
 /^[0-9a-f]{40}$/.test(e.HFT_EMPLOYEE_LOGIN_SOURCE_COMMIT??'')&&e.HFT_EMPLOYEE_LOGIN_SOURCE_COMMIT===e.VERCEL_GIT_COMMIT_SHA&&
 pin(e.HFT_EMPLOYEE_LOGIN_ADMISSION_SHA256)&&conflicts.every(k=>e[k]===undefined);
}
export const MASTER_READ_PROFILE='HFT_R1_EMPLOYEE_SCOPED_MASTER_READ_V1';
export const masterReadProfileAdmitted=(e:Env)=>employeeLoginProfileAdmitted(e)&&e.HFT_EMPLOYEE_MASTER_READ_PROFILE===MASTER_READ_PROFILE;
export const EMPLOYEE_P3_PROFILE='HFT_R1_CANONICAL_EMPLOYEE_P3_V1';
export function employeeP3ProfileAdmitted(e:Env):boolean{
 return employeeLoginProfileAdmitted(e)&&e.HFT_EMPLOYEE_P3_PROFILE===EMPLOYEE_P3_PROFILE&&pin(e.HFT_EMPLOYEE_P3_ADMISSION_SHA256);
}
export const GOVERNED_MASTERS_PROFILE='HFT_R1_CANONICAL_EMPLOYEE_NONEMPLOYEE_P3_V1';
export function governedMastersProfileAdmitted(e:Env):boolean{
 return employeeP3ProfileAdmitted(e)&&e.HFT_EMPLOYEE_GOVERNED_MASTERS_PROFILE===GOVERNED_MASTERS_PROFILE&&pin(e.HFT_EMPLOYEE_GOVERNED_MASTERS_ADMISSION_SHA256);
}
export const MANUFACTURING_VERSIONS_PROFILE='HFT_R1_CANONICAL_MANUFACTURING_VERSIONS_V1';
export function manufacturingVersionsProfileAdmitted(e:Env):boolean{
 return governedMastersProfileAdmitted(e)&&e.HFT_EMPLOYEE_MANUFACTURING_VERSIONS_PROFILE===MANUFACTURING_VERSIONS_PROFILE&&pin(e.HFT_EMPLOYEE_MANUFACTURING_VERSIONS_ADMISSION_SHA256);
}
export function qrMediaProfileAdmitted(e:Env):boolean{
 return employeeLoginProfileAdmitted(e)&&e.HFT_HF102_QR_MEDIA_PROFILE==='HFT_R1_QR_MEDIA_RETAINED_V1'&&
 e.HFT_HF102_QR_MEDIA_PG_LOGIN==='hft_r1_qr_media_np_login'&&pin(e.HFT_HF102_QR_MEDIA_ADMISSION_SHA256);
}
export function grnWorkflowProfileAdmitted(e:Env):boolean{
 return employeeLoginProfileAdmitted(e)&&e.HFT_HF105_GRN_PROFILE==='HFT_R1_GRN_QC_RETAINED_V1'&&e.HFT_HF105_GRN_PG_LOGIN==='hft_r1_grn_workflow_np_login'&&/^[0-9a-f]{64}$/.test(e.HFT_HF105_GRN_ADMISSION_SHA256??'')&&e.HFT_HF105_GRN_ADMISSION_SHA256!=='0'.repeat(64)&&e.HFT_HF106_RECEIVING_PROFILE==='HFT_R1_RECEIVING_FRAGMENTS_V1'&&/^[0-9a-f]{64}$/.test(e.HFT_HF106_RECEIVING_ADMISSION_SHA256??'')&&e.HFT_HF106_RECEIVING_ADMISSION_SHA256!=='0'.repeat(64)&&e.HFT_HF107_RECEIPT_SOURCE_PROFILE==='HFT_R1_TYPED_RECEIPT_SOURCE_V1'&&/^[0-9a-f]{64}$/.test(e.HFT_HF107_RECEIPT_SOURCE_ADMISSION_SHA256??'')&&e.HFT_HF107_RECEIPT_SOURCE_ADMISSION_SHA256!=='0'.repeat(64)&&e.HFT_HF108_RECEIPT_EVOLUTION_PROFILE==='HFT_R1_RECEIPT_EVOLUTION_V1'&&/^[0-9a-f]{64}$/.test(e.HFT_HF108_RECEIPT_EVOLUTION_ADMISSION_SHA256??'')&&e.HFT_HF108_RECEIPT_EVOLUTION_ADMISSION_SHA256!=='0'.repeat(64);
}
export function stockReadProfileAdmitted(e:Env):boolean{
 return employeeLoginProfileAdmitted(e)&&e.HFT_EMPLOYEE_STOCK_READ_PROFILE==='HFT_R1_EMPLOYEE_STOCK_READ_V1'&&
 e.HFT_PROVIDER_POSTING_CATALOG_PROFILE==='HFT_R1_POSTING_CATALOG_V1'&&pin(e.HFT_PROVIDER_POSTING_SECRET_CATALOG_SHA256)&&
 e.HFT_EMPLOYEE_STOCK_READ_PG_LOGIN==='hft_r1_stores_read_np_login'&&pin(e.HFT_EMPLOYEE_STOCK_READ_ADMISSION_SHA256)&&pin(e.HFT_EMPLOYEE_STOCK_READ_DEPENDENCY_SHA256);
}
export function employeeCountProfileAdmitted(e:Env):boolean{
 return employeeLoginProfileAdmitted(e)&&e.HFT_EMPLOYEE_COUNT_PROFILE==='HFT_R1_EMPLOYEE_COUNT_V1'&&
 e.HFT_PROVIDER_POSTING_CATALOG_PROFILE==='HFT_R1_POSTING_CATALOG_V1'&&pin(e.HFT_PROVIDER_POSTING_SECRET_CATALOG_SHA256)&&
 e.HFT_EMPLOYEE_COUNT_PG_LOGIN==='hft_r1_stores_np_login'&&pin(e.HFT_EMPLOYEE_COUNT_ADMISSION_SHA256)&&pin(e.HFT_EMPLOYEE_COUNT_DEPENDENCY_SHA256);
}
export function phase1DirectProfileAdmitted(e:Env):boolean{
 return employeeLoginProfileAdmitted(e)&&e.HFT_PHASE1_DIRECT_PROFILE==='HFT_R1_PHASE1_DIRECT_V1'&&e.HFT_PHASE1_DIRECT_PG_LOGIN==='hft_r1_phase1_np_login'&&pin(e.HFT_PHASE1_DIRECT_ADMISSION_SHA256);
}
export function phase1InventoryProfileAdmitted(e:Env):boolean{
 return phase1DirectProfileAdmitted(e)&&e.HFT_PHASE1_INVENTORY_PROFILE==='HFT_R1_PHASE1_INVENTORY_V1'&&e.HFT_PHASE1_INVENTORY_PG_LOGIN==='hft_r1_phase1_inventory_np_login'&&pin(e.HFT_PHASE1_INVENTORY_ADMISSION_SHA256);
}
export function employeeLoginPathAdmitted(path:string,method:string,e:Env):boolean{
 if(!employeeLoginProfileAdmitted(e))return false;
 if(phase1InventoryProfileAdmitted(e)&&((path==='/stores/direct'&&['GET','HEAD'].includes(method))||(path==='/api/hft/phase1-inventory'&&method==='POST')))return true;
 if(phase1DirectProfileAdmitted(e)&&(((path==='/masters/direct'||path==='/mis'||path==='/sfg'||path==='/sfg/definitions'||path==='/stores/dispatch')&&['GET','HEAD'].includes(method))||((path==='/api/hft/phase1-direct'||path==='/api/hft/eway-trial')&&method==='POST')))return true;
 if(employeeCountProfileAdmitted(e)&&((path==='/stores/count'&&['GET','HEAD'].includes(method))||(path==='/api/hft/employee-count'&&method==='POST')))return true;
 if(stockReadProfileAdmitted(e)&&((path==='/stores/inventory'&&['GET','HEAD'].includes(method))||(path==='/api/hft/employee-stock-read'&&method==='POST')))return true;
 if(grnWorkflowProfileAdmitted(e)&&((['/stores/grn','/stores/receiving'].includes(path)&&['GET','HEAD'].includes(method))||(path==='/api/hft/grn-workflow'&&method==='POST')))return true;
 if((method==='GET'||method==='HEAD')&&(path==='/masters/employees'||path==='/masters/governed'&&masterReadProfileAdmitted(e)))return true;
 if(qrMediaProfileAdmitted(e)&&((path==='/stores/identity'&&(method==='GET'||method==='HEAD'))||(path==='/api/hft/qr-media'&&method==='POST')))return true;
 if(governedMastersProfileAdmitted(e)&&((path==='/masters/governed'&&(method==='GET'||method==='HEAD'))||(path==='/api/hft/governed-masters'&&method==='POST')))return true;
 if(employeeP3ProfileAdmitted(e)&&((path==='/masters/employees'&&(method==='GET'||method==='HEAD'))||(path==='/api/hft/employee-master'&&method==='POST')))return true;
 if(masterReadProfileAdmitted(e)&&((path==='/masters/catalog'&&(method==='GET'||method==='HEAD'))||(path==='/api/hft/masters/catalog'&&method==='POST')))return true;
 if(method==='GET'||method==='HEAD')return ['/','/login','/employee/account','/settings','/settings/users-roles','/api/hft/live-masters/auth/start','/api/hft/live-masters/auth/callback'].includes(path);
 return method==='POST'&&['/api/hft/employee-account','/api/hft/settings/roles','/api/hft/live-masters/signout'].includes(path);
}

/** Additive remembered-device release; enabled only after exact retained admission. */
export const REMEMBERED_DEVICE_PROFILE='HFT_R1_EMPLOYEE_REMEMBERED_DEVICE_V1';
export function rememberedDeviceProfileAdmitted(e:Env):boolean{
 return employeeLoginProfileAdmitted(e)&&e.HFT_EMPLOYEE_REMEMBERED_DEVICE_PROFILE===REMEMBERED_DEVICE_PROFILE&&pin(e.HFT_EMPLOYEE_REMEMBERED_DEVICE_ADMISSION_SHA256);
}
