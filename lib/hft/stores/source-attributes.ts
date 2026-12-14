export function columnLetter(index:number):string{let n=index+1,s='';for(;n>0;n=Math.floor((n-1)/26))s=String.fromCharCode(65+(n-1)%26)+s;return s;}
export function sourceColumnLabels(headers:readonly unknown[]):string[]{
 return headers.map((value,i)=>{const text=typeof value==='string'?value.trim():'';if(!text)return 'Column '+columnLetter(i)+' (unnamed)';const duplicates=headers.filter(x=>x===value).length;return duplicates>1?text+' ('+columnLetter(i)+')':text;});
}
export function sourceCell(value:unknown):string{if(value===null||value===undefined)return '';if(typeof value==='string'||typeof value==='number'||typeof value==='boolean')return String(value);return JSON.stringify(value);}
