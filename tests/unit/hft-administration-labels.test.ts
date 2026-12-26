import test from 'node:test';
import assert from 'node:assert/strict';
import {ROLE_CATALOG,CRUD_MODULES,CRUD_ACTIONS,modulePermission} from '../../lib/hft/roles/role-assignment.ts';
import {permissionLabel,roleDescription} from '../../lib/hft/ui-reuse/access-labels.ts';
test('Every role and permission has a presentation label without changing canonical codes',()=>{
 const codes=ROLE_CATALOG.flatMap(r=>[...r.permissions]);
 for(const r of ROLE_CATALOG)assert.ok(roleDescription[r.id].length>15);
 for(const p of [...codes,...CRUD_MODULES.flatMap(m=>CRUD_ACTIONS.map(a=>modulePermission(m.id,a)))]){assert.notEqual(permissionLabel(p),p);assert.notEqual(permissionLabel(p),'Unrecognized permission');}
 assert.equal(permissionLabel('unknown'),'Unrecognized permission');
 assert.match(roleDescription.ROLE_ADMINISTRATOR,/explicit Owner Admin delegation/);
});
