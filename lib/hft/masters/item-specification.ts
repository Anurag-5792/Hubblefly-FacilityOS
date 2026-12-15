export type Measurement={parameter:string;value:string;unit:string};
export type Specification={make:string;model:string;partNumber:string;dimensions:Measurement[];ratings:Measurement[]};
export const emptySpecifications=():Specification=>({make:'',model:'',partNumber:'',dimensions:[],ratings:[]});
export const hasSpecifications=(s:Specification)=>!!(s.make||s.model||s.partNumber||s.dimensions.length||s.ratings.length);
const fail=():never=>{throw Error('HF170_SPEC_DENIED');};
function fields(value:unknown,keys:string[]){
 if(!value||typeof value!=='object'||Array.isArray(value)||Object.keys(value).length!==keys.length||keys.some(k=>!Object.hasOwn(value,k)))return fail();
 return value as Record<string,unknown>;
}
function clean(x:unknown,n:number,optional=false){
 if(typeof x!=='string'||x.length>n||/[\x00-\x1f\x7f]/.test(x)||(!optional&&!x.trim()))return fail();
 return x.trim();
}
function measures(v:unknown):Measurement[]{
 if(!Array.isArray(v)||v.length>16)return fail();
 const names=new Set<string>();
 return v.map(x=>{
  const row=fields(x,['parameter','value','unit']);
  const parameter=clean(row.parameter,48),value=clean(row.value,40).replace(/[–—]/g,'-'),unit=clean(row.unit,16);
  const name=parameter.toLowerCase().replace(/\s+/g,' ');
  if(names.has(name)||/[=|]/.test(parameter)||!/^[-+]?\d+(?:\.\d+)?(?:\s*-\s*[-+]?\d+(?:\.\d+)?)?$/.test(value)||/[=|\s]/.test(unit))return fail();
  names.add(name);
  return {parameter,value,unit};
 });
}
export function parseSpecifications(input:unknown):Specification{
 const f=fields(input,['make','model','partNumber','dimensions','ratings']);
 const s={make:clean(f.make,100,true),model:clean(f.model,120,true),partNumber:clean(f.partNumber,120,true),dimensions:measures(f.dimensions),ratings:measures(f.ratings)};
 if(new TextEncoder().encode(JSON.stringify(s)).byteLength>4600)return fail();
 return s;
}
export function workbookMeasures(raw:string){
 if(!raw.trim())return [];
 return raw.split('|').map(cell=>{
  const m=cell.trim().match(/^([^=]+?)\s*=\s*(.+)\s+(\S+)$/);
  if(!m)throw Error('Use Parameter = value unit, with | between entries. Example  Current = 40 A | Voltage = 24 V');
  return {parameter:m[1],value:m[2],unit:m[3]};
 });
}
export function measureText(entries?:Measurement[]){
 return (entries??[]).map(x=>x.parameter+' = '+x.value+' '+x.unit).join(' | ');
}
export const specColumns=['make','model','partNumber','dimensions','ratings'];
export const specCells=(v?:Specification|null)=>[v?.make??'',v?.model??'',v?.partNumber??'',measureText(v?.dimensions),measureText(v?.ratings)];
