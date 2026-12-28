import {day,field,price,type Demand,type Access,type Department,type Entry,type Line,type Supply} from './plan.ts';
type Query={query<T>(sql:string,params?:unknown[]):Promise<{rows:T[]}>};
type Identity={entity:string;site:string;warehouses:readonly string[];subject:string};
type Membership=Access&{person:string};
type Input={action:string;warehouse:string;department:Department;line:Line;need:Demand;revision:string;id:string;reason:string};
export async function transact(db:Query,user:Identity,input:Input){
 const prefix=[user.entity,user.site];
 const membership=await db.query<Membership>(`SELECT warehouse,department,person,can_request AS request,can_review AS review
 FROM hft_plan.membership WHERE entity=$1 AND site=$2 AND subject=$3 AND active AND (can_request OR can_review)
 ORDER BY warehouse,department`,[...prefix,user.subject]);
 const access=membership.rows.filter(a=>user.warehouses.includes(a.warehouse));
 if(input.action==='ACCESS')return access.map(a=>({warehouse:a.warehouse,department:a.department,request:a.request,review:a.review}));
 const {department,warehouse,action}=input;
 const who=access.find(a=>a.department===department&&a.warehouse===warehouse);
 if(!who||!who.person||!['PRODUCTION','RD'].includes(department))throw Error('DENIED');
 const scope=[...prefix,warehouse,department];
 const supplySQL=`SELECT item,name,unit,location,revision,as_of::text AS "asOf",
  (CASE WHEN $4='RD' THEN rd ELSE production END)::text AS available,
  (CASE WHEN $4='RD' THEN rd_po ELSE production_po END)::text AS incoming,
  (CASE WHEN $4='RD' THEN rd_eta ELSE production_eta END)::text AS eta
  FROM hft_plan.supply WHERE entity=$1 AND site=$2 AND warehouse=$3
  AND (CASE WHEN $4='RD' THEN rd ELSE production END) IS NOT NULL`;
 const requestSQL=`SELECT r.id,r.plan,r.requester,r.person,r.submitted,
  coalesce(d.status,'PENDING') AS status,d.reviewer,d.reason,d.reviewed
  FROM hft_plan.request r LEFT JOIN hft_plan.decision d USING(entity,site,warehouse,department,id)
  WHERE r.entity=$1 AND r.site=$2 AND r.warehouse=$3 AND r.department=$4`;
 if(action==='READ'){
  const inventory=(await db.query<Supply>(supplySQL+' ORDER BY name,item',scope)).rows;
  const requests=(await db.query<Entry&{person:string}>(requestSQL+' ORDER BY r.submitted DESC',scope)).rows;
  const needs=(await db.query<Demand>(`SELECT project,item,unit,quantity::text,need_by::text AS "needBy"
   FROM hft_plan.demand WHERE entity=$1 AND site=$2 AND warehouse=$3 AND department=$4 ORDER BY need_by,item`,scope)).rows;
  return {inventory,needs,subject:user.subject,requests:requests.map(r=>({...r,person:undefined,canDecide:who.review&&r.person!==who.person&&r.requester!==user.subject}))};
 }
 const id=field(input.id,36);
 if(!/^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$/.test(id))throw Error('INPUT');
 // Serialize review and submission for a department. The caller owns the transaction.
 await db.query('SELECT pg_advisory_xact_lock(hashtextextended($1,0))',[JSON.stringify(scope)]);
 const supply=async(item:string)=>{
  const s=(await db.query<Supply>(supplySQL+' AND item=$5',[...scope,item])).rows[0];
  if(!s||s.incoming==null)throw Error('SUPPLY');
  return s;
 };
 if(action==='DEMAND'){
  if(!who.request)throw Error('DENIED');
  const need=input.need;
  if(!need||!/^\d{1,12}(\.\d{1,3})?$/.test(field(need.quantity))||Number(need.quantity)<=0)throw Error('INPUT');
  await db.query(`INSERT INTO hft_plan.demand(entity,site,warehouse,department,id,project,item,unit,quantity,need_by,author)
   VALUES($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11)`,[...scope,id,field(need.project),field(need.item),field(need.unit,20),need.quantity,day(need.needBy),user.subject]);
  return {id};
 }
 if(action==='SUBMIT'){
  if(!who.request)throw Error('DENIED');
  const s=await supply(field(input.line?.item));
  if(s.revision!==input.revision)throw Error('STALE');
  const plan=price(input.line,s);
  const active=await db.query(requestSQL+" AND r.item=$5 AND (d.id IS NULL OR (d.status='APPROVED' AND r.plan->'supply'->>'revision'=$6))",[...scope,s.item,s.revision]);
  if(active.rows.length)throw Error('DUPLICATE');
  await db.query('INSERT INTO hft_plan.request(entity,site,warehouse,department,id,item,requester,person,plan) VALUES($1,$2,$3,$4,$5,$6,$7,$8,$9)',[...scope,id,s.item,user.subject,who.person,JSON.stringify(plan)]);
  return {id};
 }
 if(!who.review||!['APPROVED','REJECTED'].includes(action))throw Error('DENIED');
 const request=(await db.query<Entry&{person:string}>(requestSQL+' AND r.id=$5',[...scope,id])).rows[0];
 if(!request||request.person===who.person||request.requester===user.subject)throw Error('DENIED');
 if(request.status!=='PENDING'||request.plan.supply.revision!==input.revision)throw Error('STALE');
 if(action==='APPROVED'){
  const s=await supply(request.plan.item),old=request.plan.supply;
  if(Object.keys(s).some(k=>s[k as keyof Supply]!==old[k as keyof Supply]))throw Error('STALE');
  const current=price(request.plan,s);
  if(current.duePaise!==request.plan.duePaise||current.totalPaise!==request.plan.totalPaise)throw Error('STALE');
 }
 await db.query('INSERT INTO hft_plan.decision(entity,site,warehouse,department,id,status,reviewer,reason) VALUES($1,$2,$3,$4,$5,$6,$7,$8)',[...scope,id,action,user.subject,field(input.reason,300)]);
 return {id};
}
