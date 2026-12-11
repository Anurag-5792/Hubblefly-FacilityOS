import {test} from 'node:test';
import assert from 'node:assert/strict';
import {directImportTemplate,readDirectImportMatrix} from '../../lib/hft/masters/p3-xlsx-transfer.ts';
import {catalogSnapshot,cleanReadConnection} from '../../lib/hft/live/warm-pg.ts';
import type {RoleSqlClient} from '../../lib/hft/roles/role-postgres.ts';
test('literal ampersands and entity-like business names round trip exactly',async()=>{
 const rows=[['A & B','R&D &amp; literal','x < y > z','&#38;','A && B','Müller & Sons']];
 assert.deepEqual(await readDirectImportMatrix(directImportTemplate(['a','b','c','d','e','f'],rows)),[['a','b','c','d','e','f'],...rows]);
});
test('catalog bundle preserves independent parameters',async()=>{
 let calls=0;const c={query:async(sql:string,v?:unknown[])=>{calls++;assert.ok(sql.includes('SELECT $1')&&sql.includes('SELECT $2'));assert.deepEqual(v,['a','b']);return {rows:[{s0:[{x:'a'}],s1:[{x:'b'}]}]};}} as unknown as RoleSqlClient;
 assert.deepEqual(await catalogSnapshot(c,[{sql:'SELECT $1::text AS x',values:['a']},{sql:'SELECT $1::text AS x',values:['b']}]),[{rows:[{x:'a'}]},{rows:[{x:'b'}]}]);assert.equal(calls,1);
});
test('read connection requires confirmed unlock and clean reset',async()=>{
 const q:string[]=[];const c={query:async(sql:string)=>{q.push(sql);return {rows:[{ok:true}]};}} as unknown as RoleSqlClient;
 assert.equal(await cleanReadConnection(c,42),true);assert.equal(q[1],'DISCARD ALL');
 const bad={query:async()=>({rows:[{ok:false}]})} as unknown as RoleSqlClient;assert.equal(await cleanReadConnection(bad,42),false);
});
