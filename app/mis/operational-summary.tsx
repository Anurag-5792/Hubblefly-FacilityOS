'use client';
import {useEffect,useState,type ReactNode} from 'react';
import {verified,type Warehouse,type Summary} from '../../lib/hft/planning/operations-dashboard';
import OperationsDashboard from './operations-dashboard';

export default function OperationalSummary({scope,refresh,warehouse,planner,materialDemand}:{scope:Warehouse;refresh:number;warehouse:ReactNode;planner?:()=>void;materialDemand?:()=>void}){
 const [snapshot,setData]=useState<Summary|null>(null),[error,setError]=useState(''),[revision,setRevision]=useState(0),[loading,setLoading]=useState(true);
 const {legalEntityId,siteId,warehouseId}=scope;
 useEffect(()=>{
  const c=new AbortController();setLoading(true);setError('');setData(null);
  fetch('/api/hft/phase1-direct',{method:'POST',credentials:'same-origin',cache:'no-store',headers:{'Content-Type':'application/json'},body:JSON.stringify({action:'OPERATIONAL_MIS',hostEntity:legalEntityId,hostSite:siteId,hostWarehouse:warehouseId}),signal:c.signal}).then(async r=>{
   if(!r.ok)throw Error(r.status===403?'Your current assignment does not include this management report.':'MIS unavailable. Refresh to retry.');
   const v=await r.json();
   if(!verified(v,{legalEntityId,siteId,warehouseId}))throw Error('The report could not be verified for this warehouse.');
   if(!c.signal.aborted)setData(v);
  }).catch(e=>{if(!c.signal.aborted)setError(e instanceof Error?e.message:'Report unavailable.');}).finally(()=>{if(!c.signal.aborted)setLoading(false);});
  return()=>c.abort();
 },[legalEntityId,siteId,warehouseId,refresh,revision]);
 const reload=()=>setRevision(n=>n+1);
 const scopeValue=encodeURIComponent(JSON.stringify([legalEntityId,siteId,warehouseId]));
 if(!snapshot||loading||error||!verified(snapshot,scope))return <section className="panel">{warehouse}<p role={error?'alert':'status'}>{error||'Loading verified warehouse data…'}</p><button type="button" disabled={loading} onClick={reload}>Refresh MIS</button>{planner&&<button type="button" onClick={planner}>BOM planning</button>}</section>;
 return <OperationsDashboard data={snapshot} warehouse={warehouse} planner={planner} materialDemand={materialDemand} refresh={reload} inventory={'/stores/direct?view=balances&scope='+scopeValue}/>;
}
