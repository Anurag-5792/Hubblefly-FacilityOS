type Scope={legalEntityId:string;siteId:string;warehouseId:string;roles:string[]};
const manages=(scope:Scope)=>scope.roles.some(r=>r==='STORES_IN_CHARGE'||r==='OWNER_ADMIN');

export function transferDestinations(scopes:Scope[],source:Scope|undefined){
 if(!source||!manages(source))return [];
 return scopes.filter(x=>x.legalEntityId===source.legalEntityId&&x.warehouseId!==source.warehouseId&&manages(x));
}

export function countMatches(row:{row:number;code:string;name:string;size:string;catalogueName:string;label:string;location:string;batch:string},query:string){
 const fields=[row.row,row.code,row.name,row.size,row.catalogueName,row.label,row.location,row.batch].join(' ').toLowerCase();
 return query.toLowerCase().trim().split(/\s+/).every(part=>fields.includes(part));
}

// Use the committed entries only. Never calculate an apparent balance from the requested quantity.
export function transferSnapshot(entries:unknown,sourceId:string,destination:string){
 if(!Array.isArray(entries)||entries.length!==2)return null;
 const source=entries.find(x=>x?.accountId===sourceId);
 const target=entries.find(x=>x?.accountId&&x.accountId!==sourceId&&x.location===destination);
 if(!source||!target||typeof source.location!=='string'||!source.location||
    ![source.afterMicro,target.afterMicro,target.deltaMicro].every(v=>typeof v==='string'&&/^\d{1,19}$/.test(v))||
    target.deltaMicro==='0'||source.deltaMicro!=='-'+target.deltaMicro)return null;
 return {from:source.location as string,fromQty:source.afterMicro as string,to:destination,toQty:target.afterMicro as string};
}
