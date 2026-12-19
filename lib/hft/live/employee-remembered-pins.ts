/** Exact PostgreSQL prosrc pins for the guarded V13-021 candidate. */
export const REMEMBERED_FUNCTION_PINS:Readonly<Record<string,{args:string;sha256:string;definer:boolean}>>={
 "employee_remember_issue_v1":{"args":"uuid, text, text, text, text, text, text, bigint, bigint, uuid, text","sha256":"5145e0aa3956d077d9a0fb767ea1e178606d104a6f159ba1efce6d9430489838","definer":true},
 "employee_remember_assert_v1":{"args":"uuid, text","sha256":"c067138e3791dc3eb2d33a32fe17bc88f73a32533b0cea5a000dcf88e679f639","definer":true},
 "employee_remember_revoke_v1":{"args":"uuid, text","sha256":"442f50d03ba86758e032064ba3b692e1d1f861d7789fdb05c2e47ba7f920ae69","definer":true}
};
