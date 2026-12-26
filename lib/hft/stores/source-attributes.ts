export function columnLetter(index:number):string{let n=index+1,s='';for(;n>0;n=Math.floor((n-1)/26))s=String.fromCharCode(65+(n-1)%26)+s;return s;}
export function sourceColumnLabels(headers:readonly unknown[]):string[]{
 return headers.map((value,i)=>{const text=typeof value==='string'?value.trim():'';if(!text)return 'Column '+columnLetter(i)+' (unnamed)';const duplicates=headers.filter(x=>x===value).length;return duplicates>1?text+' ('+columnLetter(i)+')':text;});
}
export function sourceCell(value:unknown):string{if(value===null||value===undefined)return '';if(typeof value==='string'||typeof value==='number'||typeof value==='boolean')return String(value);return JSON.stringify(value);}

/** Retained attributes remain attached to the record that supplied them. */
export type InventoryAttribute={position:number;label:unknown;value:unknown};
export function inventoryAttributes(attributes:readonly InventoryAttribute[]){
 const labels=sourceColumnLabels(attributes.map(a=>a.label));
 return attributes.map((a,i)=>{const name=typeof a.label==='string'?a.label.trim().toLowerCase():'';
  const group=/drone|agristar|staredge|star-x|dd-400|dd-500|max drones/.test(name)?'Model applicability':/serial|batch|sticker|label assignment/.test(name)?'Traceability':/rack|shelve|shelf|position|bin|box|warehouse|location/.test(name)?'Storage location':/in date|out date|qty in|qty out|in by|out by|supplier|issued|collected|purpose|out for/.test(name)?'Movement details':/qty|quantity|stock|balance|count.date|item status|condition/.test(name)?'Stock and condition':/item|name|nomenclature|dimensions|dimesnions|type|tracking|group/.test(name)?'Item attributes':'Additional attributes';
  return {...a,label:labels[i],group};
 });
}
