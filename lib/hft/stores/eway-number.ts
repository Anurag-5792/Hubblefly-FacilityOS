// GSTN advisory of 4 November 2026. Keep old references intact across the format change.
// https://docs.ewaybillgst.gov.in/Documents/ewb_no_14digits_advisory.pdf
export const wayNumberLimit=14;
export function validWayNumber(value:unknown):value is string {
 return typeof value==='string' && /^[1-9]\d{11}(?:\d{2})?$/.test(value);
}
// Older paper drafts accepted all 12 digits, including leading zeroes.
// They can still be reopened. A bill link always requires a valid reference.
export function validDraftWayNumber(value:string){
 return /^\d{12}$/.test(value)||validWayNumber(value);
}
