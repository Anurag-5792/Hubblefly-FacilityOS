// Run only on a fresh disposable PostgreSQL database. No provider or live credentials.
import {readFile} from 'node:fs/promises';
import assert from 'node:assert/strict';
import {randomUUID} from 'node:crypto';
import {transact} from '../../lib/hft/procurement/store.ts';
export async function qualify(db){
 await db.query(await readFile(new URL('./planning.sql',import.meta.url),'utf8'));
 const revision=randomUUID(),id=randomUUID();
 await db.query(`INSERT INTO hft_plan.membership VALUES
 ('unit','site','store','RD','engineer','p1',true,true,true),
 ('unit','site','store','RD','alias','p1',false,true,true),
 ('unit','site','store','RD','manager','p2',false,true,true),
 ('unit','site','store','PRODUCTION','builder','p3',true,false,true)`);
 await db.query("INSERT INTO hft_plan.supply VALUES ('unit','site','store','part','Part','m','rack',$1,'2026-12-28',10,8,2,0,1,null,'2027-01-01')",[revision]);
 await assert.rejects(db.query('UPDATE hft_plan.supply SET rd=3'));
 const line={project:'prototype',item:'part',needBy:'2027-01-02',demand:'5',supplier:'vendor',quote:'quote',rate:'100',gst:'18',freight:'10',duePercent:'50',dueDate:'2026-12-29'};
 const call=(subject,action,extra={})=>transact(db,{entity:'unit',site:'site',warehouses:['store'],subject},
  {id,action,warehouse:'store',department:'RD',line,revision,reason:'reviewed',...extra});
 assert.equal((await call('engineer','READ')).inventory[0].available,'2.000');
 assert.equal((await call('builder','READ',{department:'PRODUCTION'})).inventory[0].available,'8.000');
 await assert.rejects(call('engineer','READ',{warehouse:'other'}),/DENIED/);
 await assert.rejects(call('builder','READ'),/DENIED/);
 await call('engineer','DEMAND',{id:randomUUID(),need:{project:'new build',item:'unknown',unit:'m',quantity:'2',needBy:'2027-01-01'}});
 assert.equal((await call('builder','READ',{department:'PRODUCTION'})).needs.length,0);
 await assert.rejects(call('manager','SUBMIT'),/DENIED/);
 await call('engineer','SUBMIT',{duePaise:1});
 assert.equal((await call('manager','READ')).requests[0].plan.duePaise,12300);
 assert.equal((await call('builder','READ',{department:'PRODUCTION'})).requests.length,0);
 await assert.rejects(call('engineer','SUBMIT',{id:randomUUID()}),/DUPLICATE/);
 for(const subject of ['engineer','alias','builder'])await assert.rejects(call(subject,'APPROVED'),/DENIED/);
 await assert.rejects(call('manager','APPROVED',{revision:randomUUID()}),/STALE/);
 await db.query('UPDATE hft_plan.supply SET rd=1');
 await assert.rejects(call('manager','APPROVED'),/STALE/);
 await call('manager','REJECTED');
 await assert.rejects(call('manager','APPROVED'),/STALE/);
 const second=randomUUID();
 await call('engineer','SUBMIT',{id:second});
 await call('manager','APPROVED',{id:second});
 await assert.rejects(call('manager','APPROVED',{id:second}),/STALE/);
 assert.equal((await call('manager','READ')).requests.find(x=>x.id===second).status,'APPROVED');
}
