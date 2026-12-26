// A custody key links issue and return records. This helper controls presentation only.
export function custodyRecipient(id:string,department?:string|null,designation?:string|null){
 return /^CUST-[0-9A-F]{32}$/i.test(id)&&department==='Stores custody'&&designation==='Recipient only';
}
