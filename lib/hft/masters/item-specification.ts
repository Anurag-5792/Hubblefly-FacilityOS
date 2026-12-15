export type Measurement={parameter:string;value:string;unit:string};
export type Property={parameter:string;value:string};
export type Specification={componentType:string;properties:Property[];make:string;model:string;partNumber:string;dimensions:Measurement[];ratings:Measurement[]};
export const emptySpecifications=():Specification=>({componentType:'',properties:[],make:'',model:'',partNumber:'',dimensions:[],ratings:[]});
export const hasSpecifications=(s:Specification)=>!!(s.componentType||s.properties.length||s.make||s.model||s.partNumber||s.dimensions.length||s.ratings.length);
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
function properties(v:unknown):Property[]{
 if(!Array.isArray(v)||v.length>16)return fail();
 const names=new Set<string>();
 return v.map(x=>{
  const row=fields(x,['parameter','value']);
  const parameter=clean(row.parameter,48),value=clean(row.value,120);
  const name=parameter.toLowerCase().replace(/\s+/g,' ');
  if(names.has(name)||/[=|]/.test(parameter)||/[|]/.test(value))return fail();
  names.add(name);
  return {parameter,value};
 });
}
export function parseSpecifications(input:unknown):Specification{
 const f=fields(input,['componentType','properties','make','model','partNumber','dimensions','ratings']);
 const s={componentType:clean(f.componentType,60,true),properties:properties(f.properties),make:clean(f.make,100,true),model:clean(f.model,120,true),partNumber:clean(f.partNumber,120,true),dimensions:measures(f.dimensions),ratings:measures(f.ratings)};
 if(isBattery(s)){
  for(const rating of s.ratings){
   const known=batteryRatings.find(([param])=>keyName(param)===keyName(rating.parameter));
   if(known&&(!known[1].includes(rating.unit)||!/^\d+(\.\d+)?$/.test(rating.value)||Number(rating.value)<=0))return fail();
  }
 }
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
export const isBattery=(v:Specification)=>v.componentType.trim().toLowerCase()==='battery';
export const keyName=(label:string)=>label.toLowerCase().trim().replace(/\s+/g,' ');
export const batteryRatings:[string,string[]][]=[
 ['Nominal voltage',['V']],['Capacity',['mAh','Ah']],['Continuous C-rating',['C']],['Burst C-rating',['C']]
];
export const batteryProperties=['Chemistry','Cell configuration'];
export const findParam=<T extends {parameter:string}>(rows:T[],name:string)=>rows.find(x=>keyName(x.parameter)===keyName(name));
export const isBatteryRating=(n:string)=>batteryRatings.some(([p])=>keyName(n)===keyName(p));
export const isBatteryProperty=(n:string)=>batteryProperties.some(p=>keyName(n)===keyName(p));
export const specColumns=['make','model','partNumber','componentType','chemistry','cellConfiguration','nominalVoltageV','capacity','capacityUnit','continuousC','burstC','dimensions','ratings','otherProperties'];
export function specCells(s?:Specification|null){
 const v=s??emptySpecifications(),battery=isBattery(v),r=batteryRatings.map(([name])=>findParam(v.ratings,name));
 return [v.make,v.model,v.partNumber,v.componentType,
  ...(battery?[...batteryProperties.map(name=>findParam(v.properties,name)?.value??''),r[0]?.value??'',r[1]?.value??'',r[1]?.unit??'',r[2]?.value??'',r[3]?.value??'']:Array(7).fill('') as string[]),
  measureText(v.dimensions),measureText(v.ratings.filter(x=>!battery||!isBatteryRating(x.parameter))),
  v.properties.filter(x=>!battery||!isBatteryProperty(x.parameter)).map(x=>x.parameter+' = '+x.value).join(' | ')];
}
export function workbookSpecifications(f:Record<string,string>){
 const properties:Property[]=!f.otherProperties.trim()?[]:f.otherProperties.split('|').map(cell=>{
  const pos=cell.indexOf('=');
  if(pos<1)throw Error('Use Property = text. Separate entries with |');
  return {parameter:cell.slice(0,pos).trim(),value:cell.slice(pos+1).trim()};
 });
 const ratings=workbookMeasures(f.ratings);
 const any=[f.chemistry,f.cellConfiguration,f.nominalVoltageV,f.capacity,f.capacityUnit,f.continuousC,f.burstC].some(x=>x.trim());
 if(any){
  if(keyName(f.componentType)!=='battery')throw Error('Use Battery in componentType for the dedicated battery columns.');
  if(Boolean(f.capacity)!==Boolean(f.capacityUnit))throw Error('Specify capacity with Ah or mAh.');
  [f.chemistry,f.cellConfiguration].forEach((value,i)=>{if(value)properties.push({parameter:batteryProperties[i],value});});
  [f.nominalVoltageV,f.capacity,f.continuousC,f.burstC].forEach((value,i)=>{
   if(value)ratings.push({parameter:batteryRatings[i][0],value,unit:i===1?f.capacityUnit:batteryRatings[i][1][0]});
  });
 }
 return parseSpecifications({componentType:f.componentType,properties,make:f.make,model:f.model,partNumber:f.partNumber,dimensions:workbookMeasures(f.dimensions),ratings});
}
