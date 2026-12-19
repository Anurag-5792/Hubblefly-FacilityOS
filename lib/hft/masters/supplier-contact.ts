export type SupplierContact={contactPerson:string;mobile:string;email:string;address:string;gstNumber:string};
export const emptySupplierContact:SupplierContact={contactPerson:'',mobile:'',email:'',address:'',gstNumber:''};
export function parseSupplierContact(input:unknown):SupplierContact{
 if(!input||typeof input!=='object'||Array.isArray(input))throw Error('HF158_CONTACT_DENIED');
 const p=input as Record<string,unknown>,keys=Object.keys(emptySupplierContact);
 if(Object.keys(p).length!==keys.length||!keys.every(k=>Object.hasOwn(p,k)))throw Error('HF158_CONTACT_DENIED');
 const read=(key:string,max:number,multiline=false)=>{const v=p[key];if(typeof v!=='string')throw Error('HF158_CONTACT_DENIED');const normalized=multiline?v.replace(/\r\n?/g,'\n').trim():v.trim();if(normalized.length>max||/[\x00-\x1f\x7f]/.test(multiline?normalized.replaceAll('\n',''):normalized))throw Error('HF158_CONTACT_DENIED');return normalized;};
 const c={contactPerson:read('contactPerson',160),mobile:read('mobile',32),email:read('email',254),address:read('address',500,true),gstNumber:read('gstNumber',15).toUpperCase()};
 if(c.email&&!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(c.email)||c.mobile&&!/^[+0-9() .-]{7,32}$/.test(c.mobile)||c.gstNumber&&!/^[0-9]{2}[A-Z]{5}[0-9]{4}[A-Z][1-9A-Z]Z[0-9A-Z]$/.test(c.gstNumber))throw Error('HF158_CONTACT_DENIED');
 return c;
}
export function sameSupplierContact(a:unknown,b:unknown){try{const x=parseSupplierContact(a),y=parseSupplierContact(b);return (Object.keys(emptySupplierContact) as (keyof SupplierContact)[]).every(k=>x[k]===y[k]);}catch{return false;}}
