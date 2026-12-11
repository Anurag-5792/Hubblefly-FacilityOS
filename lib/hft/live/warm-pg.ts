/** Bounded process-local pools. No session identity or admission cache. */
import {createRequire} from 'node:module';
import {createHash} from 'node:crypto';
import type {RoleSqlClient,RoleSqlPool} from '../roles/role-postgres.ts';
type Pool=RoleSqlPool&{end():Promise<void>;on(event:'error',listener:()=>void):unknown};
const slots=new Map<string,{key:string;pool:Pool}>();
export function warmPgPool(service:'direct'|'inventory'|'employee',options:Record<string,unknown>):Pool{
 const key=createHash('sha256').update(JSON.stringify(options)).digest('hex'),prior=slots.get(service);
 if(prior?.key===key)return prior.pool;
 const pg=createRequire(import.meta.url)('pg') as {Pool:new(o:Record<string,unknown>)=>Pool};
 const pool=new pg.Pool({...options,max:2,idleTimeoutMillis:15000,maxLifetimeSeconds:120,allowExitOnIdle:true});
 pool.on('error',()=>{/* pg removes the failed idle connection; no credential logging */});
 slots.set(service,{key,pool});if(prior)void prior.pool.end().catch(()=>{});
 return pool;
}
/** Only a successfully committed read is reusable. The caller discards any
 * connection with uncertain outcome, failed admission, or failed cleanup. */
export async function cleanReadConnection(c:RoleSqlClient,pid:number):Promise<boolean>{
 try{
  const r=await c.query<{ok:boolean}>('SELECT pg_backend_pid()=$1 AND pg_advisory_unlock_shared(1212568624,77) AS ok',[pid]);
  if(r.rows.length!==1||r.rows[0].ok!==true)return false;
  await c.query('DISCARD ALL');
  return true;
 }catch{return false;}
}
/** Each independent catalog SELECT keeps its original predicates. One statement,
 * one snapshot, no cached authorization. Only static authored SQL is accepted. */
export async function catalogSnapshot(c:RoleSqlClient,queries:readonly {sql:string;values?:unknown[]}[]):Promise<{rows:Record<string,unknown>[]}[]>{
 const values:unknown[]=[];
 const fields=queries.map((q,i)=>{
  const offset=values.length;values.push(...(q.values??[]));
  const sql=q.sql.replace(/\$(\d+)/g,(_,n:string)=>'$'+(Number(n)+offset));
  return "(SELECT coalesce(jsonb_agg(to_jsonb(q"+i+")),'[]'::jsonb) FROM ("+sql+") q"+i+") AS s"+i;
 });
 const r=await c.query('SELECT '+fields.join(','),values);
 if(r.rows.length!==1)throw Error('HFT_CATALOG_SNAPSHOT_DENIED');
 return queries.map((_,i)=>{const rows=r.rows[0]['s'+i];if(!Array.isArray(rows)||rows.some(x=>!x||typeof x!=='object'||Array.isArray(x)))throw Error('HFT_CATALOG_SNAPSHOT_DENIED');return {rows};});
}
