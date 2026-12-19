export type IssueRecipient={code:string;name:string;homeEntity:string};
export const employeeKey=(r:IssueRecipient)=>JSON.stringify([r.homeEntity,r.code]);
const id=/^[A-Za-z0-9][A-Za-z0-9._:-]{1,127}$/;
export function employeeLookupQr(r:IssueRecipient):string{if(!id.test(r.homeEntity)||!id.test(r.code))throw Error('Invalid employee identity');return 'HFTEMP1:'+encodeURIComponent(r.homeEntity)+':'+encodeURIComponent(r.code);}
export function exactEmployeeLookup(raw:string,recipients:readonly IssueRecipient[]):IssueRecipient|null{
 const value=raw.trim();let matches:IssueRecipient[];
 if(value.startsWith('HFTEMP1:')){const parts=value.split(':');if(parts.length!==3)return null;try{const home=decodeURIComponent(parts[1]),code=decodeURIComponent(parts[2]);if(!id.test(home)||!id.test(code))return null;matches=recipients.filter(x=>x.homeEntity===home&&x.code===code);}catch{return null;}}
 else {if(!id.test(value))return null;matches=recipients.filter(x=>x.code===value);}
 return matches.length===1?matches[0]:null;
}
export function employeeSearch(recipients:readonly IssueRecipient[],query:string){const q=query.trim().toLowerCase();return recipients.filter(r=>!q||(r.name+' '+r.code+' '+r.homeEntity).toLowerCase().includes(q));}
