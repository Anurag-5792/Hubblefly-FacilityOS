'use client';
import {useState} from 'react';
import PriorityCoverage from './priority-coverage';
import {formatQuantity} from '../../lib/hft/domain/quantity';
import s from '../administration.module.css';

const materials=[
 ['Motor',88,4,6,4],['Frame A',12,1,0,0],['Frame B',8,0,1,0],
 ['Frame C',9,0,0,1],['Tape',2,0.5,0,0],['Cable',35,1,2,1]
] as const;
const scope={legalEntityId:'SIMULATION',siteId:'SIMULATION',warehouseId:'SIMULATION'};

export default function MixExample(){
 const [units,setUnits]=useState([10,5,5]);
 const models=units.map((n,i)=>({model:{id:String(i),name:'Model '+String.fromCharCode(65+i),variant:'Example',revision:1},units:n})).filter(x=>x.units>0);
 const components=materials.map(([itemCode,available,...rates])=>{
  const contributions=rates.map((n,i)=>({modelId:String(i),required:formatQuantity(BigInt(n*1000000)*BigInt(units[i]))})).filter(c=>c.required!=='0');
  const required=rates.reduce<number>((sum,n,i)=>sum+n*units[i],0);
  return {itemCode,productVersion:'Example',uom:itemCode==='Tape'?'m':'Nos',childRevisionId:null,required:String(required),contributions,available:String(available),shortage:String(Math.max(0,required-available))};
 }).filter(p=>p.contributions.length);
 const grossLeaf=components.map(p=>({...p,available:null,shortage:null}));
 return <details><summary>Try a sample mix · simulation only</summary>
  <p>Example parts and stock only. Mark Tape as a consumable to compare both scenarios. Enter zero to omit a model.</p>
  <div className={s.actions}>{units.map((n,i)=><label key={i}>Model {String.fromCharCode(65+i)}<input type="number" min={0} max={100000} value={n||''} onChange={e=>{const v=Math.min(100000,Math.max(0,Math.floor(Number(e.target.value)||0)));setUnits(units.map((old,j)=>i===j?v:old));}}/></label>)}</div>
  {models.length>0&&<PriorityCoverage example key={units.join(',')} portfolio={{scope,models,grossLeaf,asOf:'Simulation'}} stock={components}/>}
 </details>;
}
