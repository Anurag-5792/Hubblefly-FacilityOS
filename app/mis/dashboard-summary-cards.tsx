'use client';
import {useEffect,useState} from 'react';
import {verified,fmt,quantity,timeLabel,type Warehouse,type Summary} from '../../lib/hft/planning/operations-dashboard';
import SummaryCards from '../summary-cards';
export default function DashboardSummaryCards({scope}:{scope:Warehouse}){
 const [snapshot,setSnapshot]=useState<Summary|null>(null),[failed,setFailed]=useState(false);
 const {legalEntityId,siteId,warehouseId}=scope;
 useEffect(()=>{
  const c=new AbortController();setSnapshot(null);setFailed(false);
  fetch('/api/hft/phase1-direct',{method:'POST',credentials:'same-origin',cache:'no-store',headers:{'Content-Type':'application/json'},body:JSON.stringify({action:'OPERATIONAL_MIS',hostEntity:legalEntityId,hostSite:siteId,hostWarehouse:warehouseId}),signal:c.signal}).then(async r=>{
   if(!r.ok)throw Error('Not available');const v=await r.json();
   if(!verified(v,{legalEntityId,siteId,warehouseId}))throw Error('Not verified');if(!c.signal.aborted)setSnapshot(v);
  }).catch(()=>{if(!c.signal.aborted)setFailed(true);});
  return()=>c.abort();
 },[legalEntityId,siteId,warehouseId]);
 if(failed)return null;
 if(!snapshot||!verified(snapshot,scope))return <p role="status">Loading verified warehouse summary…</p>;
 const d=snapshot,m=d.metrics,selected=encodeURIComponent(JSON.stringify([legalEntityId,siteId,warehouseId])),mis='/mis?scope='+selected,balances='/stores/direct?view=balances&scope='+selected;
 return <section aria-label="Warehouse operational summary"><p>{warehouseId} · {timeLabel(d.asOf)}</p><SummaryCards cards={[
  {label:'Available item codes',value:fmt(m.availableItems),href:balances},
  ...d.stockByUom.map(r=>({label:'Available '+r.uom,value:quantity(r.availableMicro),href:balances})),
  {label:'Active item masters',value:fmt(m.activeItems),note:'Company scope',href:mis},
  {label:'Material demand',value:m.bomActivations?'Assess':'Not assessed',note:m.bomActivations?'Use effective BOMs':'No BOM activation recorded',href:mis,critical:!m.bomActivations}
 ]}/></section>;
}
