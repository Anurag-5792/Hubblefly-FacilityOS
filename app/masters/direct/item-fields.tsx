'use client';
import {useState} from 'react';
import {isBattery,batteryProperties,batteryRatings,isBatteryProperty,isBatteryRating,findParam,type Specification,type Measurement,type Property} from '../../../lib/hft/masters/item-specification';
import s from './item-fields.module.css';

const common={
 ratings:['Current','Continuous current','Peak current','Input voltage','Output voltage','Voltage','Power','Peak power','Capacity','Speed','Frequency','Temperature'],
 dimensions:['Length','Width','Height','Diameter','Outer diameter','Inner diameter','Thickness','Pitch','Hole spacing','Weight']
};
const units={ratings:['C','A','mA','V','mV','W','kW','Ah','mAh','S','RPM','KV','Hz','kHz','°C','Ω'],dimensions:['mm','cm','m','µm','in','g','kg']};
export function ItemFields({value,onChange,disabled}:{value:Specification;onChange:(v:Specification)=>void;disabled:boolean}){
 const battery=isBattery(value);
 const [capacityUnit,setCapacityUnit]=useState('');
 const property=(name:string,next:string)=>{
  const items=value.properties,old=findParam(items,name);
  onChange({...value,properties:next?old?items.map(x=>x===old?{...x,value:next}:x):[...items,{parameter:name,value:next}]:items.filter(x=>x!==old)});
 };
 const measure=(name:string,next:string,unit:string)=>{
  const items=value.ratings,old=findParam(items,name);
  const record={parameter:name,value:next,unit};
  onChange({...value,ratings:next?old?items.map(x=>x===old?record:x):[...items,record]:items.filter(x=>x!==old)});
 };
 const reviseProperty=(i:number,patch:Partial<Property>)=>onChange({...value,properties:value.properties.map((row,n)=>n===i?{...row,...patch}:row)});
 const preset=battery&&<section className={s.group} aria-label="Battery specifications">
  <strong>Battery specifications</strong>
  <small>Enter only what the label or datasheet confirms. Keep nominal voltage separate from cell configuration. Capacity needs a unit.</small>
  <datalist id="chemistries">{['LiPo','Li-ion','LiFePO4','LiHV','NiMH','Lead acid'].map(n=><option key={n} value={n}/>)}</datalist>
  <div className={s.identity}>
   {batteryProperties.map((name,i)=><label key={name}>{name}<input maxLength={120} list={i===0?'chemistries':undefined} placeholder={i===0?'LiPo, Li-ion or other':'6S or 6S2P'} value={findParam(value.properties,name)?.value??''} onChange={e=>property(name,e.target.value)}/></label>)}
   {batteryRatings.map(([name,choices])=>{
    const row=findParam(value.ratings,name);
    const pick=choices.length>1,unit=pick?row?.unit??capacityUnit:choices[0];
    return <div key={name} className={pick?s.pair:undefined}>
     <label>{name}{pick?'':' ('+unit+')'}<input inputMode="decimal" maxLength={40} value={row?.value??''} onChange={e=>measure(name,e.target.value,unit)}/></label>
     {pick&&<label>Unit<select aria-label="Capacity unit" required={!!row} value={unit} onChange={e=>{setCapacityUnit(e.target.value);if(row)measure(name,row.value,e.target.value);}}>
      <option value="">Choose</option>{choices.map(u=><option key={u} value={u}>{u}</option>)}
     </select></label>}
    </div>;
   })}
  </div>
 </section>;
 const block=(key:'ratings'|'dimensions')=>{
  const rows=value[key],rating=key==='ratings',label=rating?'rating':'dimension';
  const update=(i:number,patch:Partial<Measurement>)=>onChange({...value,[key]:rows.map((row,n)=>n===i?{...row,...patch}:row)});
  return <section className={s.group}>
   <div className={s.top}><strong>{rating?battery?'Other ratings':'Ratings':'Dimensions'}</strong>
    <button type="button" disabled={disabled||rows.length>=16} onClick={()=>onChange({...value,[key]:[...rows,{parameter:'',value:'',unit:''}]})}>+ Add {label}</button>
   </div>
   <datalist id={key+'-parameters'}>{common[key].map(v=><option key={v} value={v}/>)}</datalist>
   <datalist id={key+'-units'}>{units[key].map(v=><option key={v} value={v}/>)}</datalist>
   {!rows.length&&<small>{rating?'Add current, voltage, power and other ratings individually.':'Add length, width, diameter or any other measurement.'}</small>}
   {rows.map((r,i)=>rating&&battery&&isBatteryRating(r.parameter)?null:<div key={i} className={s.line}>
    <label>Parameter<input list={key+'-parameters'} required maxLength={48} value={r.parameter} onChange={e=>update(i,{parameter:e.target.value})} placeholder={rating?'Continuous current':'Length'}/></label>
    <label>Value or range<input required maxLength={40} value={r.value} onChange={e=>update(i,{value:e.target.value})} placeholder={rating?'40 or 12-24':'33.5'}/></label>
    <label>Unit<input required list={key+'-units'} maxLength={16} value={r.unit} onChange={e=>update(i,{unit:e.target.value})} placeholder={rating?'A':'mm'}/></label>
    <button type="button" aria-label={'Remove '+label+' '+(i+1)} onClick={()=>onChange({...value,[key]:rows.filter((_,n)=>n!==i)})}>Remove</button>
   </div>)}
  </section>;
 };
 return <fieldset className={s.spec} disabled={disabled}>
  <legend>Component specifications</legend>
  <p>Leave unknown details blank. Use a separate code for each different make, model or specification. The same component can have several ratings.</p>
  <div className={s.identity}>
   <label>Make<input maxLength={100} placeholder="Manufacturer" value={value.make} onChange={e=>onChange({...value,make:e.target.value})}/></label>
   <label>Model<input maxLength={120} value={value.model} onChange={e=>onChange({...value,model:e.target.value})}/></label>
   <label>Manufacturer part number<input maxLength={120} value={value.partNumber} onChange={e=>onChange({...value,partNumber:e.target.value})}/></label>
  </div>
  <div className={s.kind}>
   <label>Component type<input list="component-types" maxLength={60} value={value.componentType} placeholder="Battery, ESC or other" onChange={e=>onChange({...value,componentType:e.target.value})}/></label>
   <datalist id="component-types"><option value="Battery"/><option value="ESC"/><option value="Motor"/></datalist>
   <button type="button" aria-pressed={battery} onClick={()=>onChange({...value,componentType:battery?'':'Battery'})}>{battery?'Use general fields':'Battery preset'}</button>
  </div>
  {preset}
  {block('ratings')}{block('dimensions')}
  <section className={s.group}>
   <div className={s.top}><strong>Other properties</strong><button type="button" disabled={disabled||value.properties.length>=16} onClick={()=>onChange({...value,properties:[...value.properties,{parameter:'',value:''}]})}>+ Add property</button></div>
   <small>Use for text details such as connector type or material.</small>
   {value.properties.map((r,i)=>battery&&isBatteryProperty(r.parameter)?null:<div className={s.property} key={i}>
    <label>Property<input required maxLength={48} value={r.parameter} placeholder="Connector" onChange={e=>reviseProperty(i,{parameter:e.target.value})}/></label>
    <label>Detail<input required maxLength={120} value={r.value} onChange={e=>reviseProperty(i,{value:e.target.value})}/></label>
    <button type="button" aria-label={'Remove property '+(i+1)} onClick={()=>onChange({...value,properties:value.properties.filter((_,n)=>n!==i)})}>Remove</button>
   </div>)}
  </section>
 </fieldset>;
}
function Values({entries}:{entries?:Measurement[]}){
 return entries?.length?<div className={s.values}>{entries.map(x=><div key={x.parameter}><span>{x.parameter}</span> <strong>{x.value} {x.unit}</strong></div>)}</div>:<>—</>;
}
export function ItemCells({value}:{value?:Specification|null}){
 return <><td>{value?.make||'—'}</td><td>{value?.model||'—'}{value?.partNumber&&<small className={s.part}>MPN {value.partNumber}</small>}</td>
  <td>{value?.componentType&&<strong>{value.componentType}</strong>}{value?.properties?.map(p=><div key={p.parameter}>{p.parameter} <b>{p.value}</b></div>)}{!value?.componentType&&!value?.properties?.length&&'—'}</td><td><Values entries={value?.ratings}/></td><td><Values entries={value?.dimensions}/></td></>;
}
