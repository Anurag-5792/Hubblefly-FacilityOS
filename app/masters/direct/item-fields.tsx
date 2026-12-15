'use client';
import {type Specification,type Measurement} from '../../../lib/hft/masters/item-specification';
import s from './item-fields.module.css';

const common={
 ratings:['Current','Continuous current','Peak current','Input voltage','Output voltage','Voltage','Power','Peak power','Capacity','Speed','Frequency','Temperature'],
 dimensions:['Length','Width','Height','Diameter','Outer diameter','Inner diameter','Thickness','Pitch','Hole spacing','Weight']
};
const units={ratings:['A','mA','V','mV','W','kW','Ah','mAh','S','RPM','KV','Hz','kHz','°C','Ω'],dimensions:['mm','cm','m','µm','in','g','kg']};
export function ItemFields({value,onChange,disabled}:{value:Specification;onChange:(v:Specification)=>void;disabled:boolean}){
 const block=(key:'ratings'|'dimensions')=>{
  const rows=value[key],rating=key==='ratings',label=rating?'rating':'dimension';
  const update=(i:number,patch:Partial<Measurement>)=>onChange({...value,[key]:rows.map((row,n)=>n===i?{...row,...patch}:row)});
  return <section className={s.group}>
   <div className={s.top}><strong>{rating?'Ratings':'Dimensions'}</strong>
    <button type="button" disabled={disabled||rows.length>=16} onClick={()=>onChange({...value,[key]:[...rows,{parameter:'',value:'',unit:''}]})}>+ Add {label}</button>
   </div>
   <datalist id={key+'-parameters'}>{common[key].map(v=><option key={v} value={v}/>)}</datalist>
   <datalist id={key+'-units'}>{units[key].map(v=><option key={v} value={v}/>)}</datalist>
   {!rows.length&&<small>{rating?'Add current, voltage, power and other ratings individually.':'Add length, width, diameter or any other measurement.'}</small>}
   {rows.map((r,i)=><div key={i} className={s.line}>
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
  {block('ratings')}{block('dimensions')}
 </fieldset>;
}
function Values({entries}:{entries?:Measurement[]}){
 return entries?.length?<div className={s.values}>{entries.map(x=><div key={x.parameter}><span>{x.parameter}</span> <strong>{x.value} {x.unit}</strong></div>)}</div>:<>—</>;
}
export function ItemCells({value}:{value?:Specification|null}){
 return <><td>{value?.make||'—'}</td><td>{value?.model||'—'}{value?.partNumber&&<small className={s.part}>MPN {value.partNumber}</small>}</td><td><Values entries={value?.ratings}/></td><td><Values entries={value?.dimensions}/></td></>;
}
