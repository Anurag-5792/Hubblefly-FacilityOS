import {test} from 'node:test';
import assert from 'node:assert/strict';
import {randomUUID} from 'node:crypto';
import {ordinaryRoleSet,parsePhase1Command} from '../../lib/hft/live/phase1-direct-contract.ts';
const base={kind:'EMPLOYEE',action:'SHARE_ROLE',code:'EMP1',homeEntity:'HOME',hostEntity:'HOST',hostSite:'SITE',hostWarehouse:'WH',requestId:randomUUID(),expectedVersion:'1'};
test('compatible shared roles are canonicalized and legacy singleton requests still work',()=>{
 assert.deepEqual(ordinaryRoleSet(['STORES_IN_CHARGE','PLANNING_VIEWER','PROCUREMENT']),['PLANNING_VIEWER','PROCUREMENT','STORES_IN_CHARGE']);
 assert.equal(parsePhase1Command({...base,ordinaryRoles:'["STORES_IN_CHARGE","PLANNING_VIEWER"]'}).ordinaryRoles,'["PLANNING_VIEWER","STORES_IN_CHARGE"]');
 assert.equal(parsePhase1Command({...base,ordinaryRole:'STORES_OPERATOR'}).ordinaryRole,'STORES_OPERATOR');
});
test('empty, duplicate, unknown, administrative, incompatible and ambiguous role requests fail',()=>{
 for(const roles of [[],['VIEWER','VIEWER'],['OWNER_ADMIN'],['ROLE_ADMINISTRATOR'],['STORES_IN_CHARGE','QC_INSPECTOR'],['UNKNOWN'],[null],['VIEWER',2]])assert.throws(()=>ordinaryRoleSet(roles),/HF149_ROLE_SET_DENIED/);
 assert.throws(()=>parsePhase1Command({...base,ordinaryRoles:'["VIEWER"]',ordinaryRole:'STORES_IN_CHARGE'}));
 assert.throws(()=>parsePhase1Command({...base,ordinaryRoles:'{}'}));
});
