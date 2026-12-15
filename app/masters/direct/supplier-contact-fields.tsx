'use client';
import type {SupplierContact} from '../../../lib/hft/masters/supplier-contact';
export default function SupplierContactFields({value,onChange,disabled}:{value:SupplierContact;onChange:(value:SupplierContact)=>void;disabled:boolean}){
 const change=(key:keyof SupplierContact,v:string)=>onChange({...value,[key]:v});
 return <>
 <label>Contact person<input maxLength={160} autoComplete="name" value={value.contactPerson} disabled={disabled} onChange={e=>change('contactPerson',e.target.value)}/></label>
 <label>Mobile number<input type="tel" maxLength={32} autoComplete="tel" value={value.mobile} disabled={disabled} onChange={e=>change('mobile',e.target.value)}/></label>
 <label>Email address<input type="email" maxLength={254} autoComplete="email" value={value.email} disabled={disabled} onChange={e=>change('email',e.target.value)}/></label>
 <label>Address<textarea rows={3} maxLength={500} autoComplete="street-address" value={value.address} disabled={disabled} onChange={e=>change('address',e.target.value)}/></label>
 <label>GST number<input maxLength={15} autoCapitalize="characters" placeholder="GSTIN, if registered" value={value.gstNumber} disabled={disabled} onChange={e=>change('gstNumber',e.target.value.toUpperCase())}/></label>
 </>;
}
