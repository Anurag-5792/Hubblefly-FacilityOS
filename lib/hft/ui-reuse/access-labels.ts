import {CRUD_MODULES,CRUD_ACTIONS,modulePermission,type RoleId,type Permission} from '../roles/role-assignment.ts';

/** Display only: no role inference, permission expansion or authorization decisions. */
const labels:Record<Permission,string>={
 'roles.read':'View role assignments','roles.manage':'Manage employee role assignments','roles.manage-admin':'Manage administrative roles',
 'planning.read':'View planning and Management MIS','audit.read':'View audit history','stock.read':'View stock records','stores.receive':'Receive materials','stores.issue':'Issue materials',
 'stores.return':'Return materials','stores.transfer':'Transfer materials','stores.check':'Check Stores transactions',
 'qc.inspect':'Inspect material quality','procurement.manage':'Manage procurement','grn.prepare':'Prepare goods receipt notes'
};
const verbs={create:'Create',read:'View',update:'Update',delete:'Retire / delete'};
export function permissionLabel(value:string):string{
 if(Object.hasOwn(labels,value))return labels[value as Permission];
 for(const m of CRUD_MODULES)for(const a of CRUD_ACTIONS)if(value===modulePermission(m.id,a))return verbs[a]+' '+m.label.toLowerCase();
 return 'Unrecognized permission';
}
export const roleDescription:Record<RoleId,string>={
 OWNER_ADMIN:'Administer scoped employee roles and audit access. Administrative delegation remains an explicit decision.',
 ROLE_ADMINISTRATOR:'View roles and audit history. Managing roles requires explicit Owner Admin delegation.',
 STORES_IN_CHARGE:'Receive, issue, return and transfer materials under separate protected transaction controls.',
 STORES_OPERATOR:'Receive, issue and return materials under separate protected transaction controls.',
 STORES_CHECKER:'Check Stores transactions; independent duties remain enforced.',
 QC_INSPECTOR:'Inspect material quality; independent duties remain enforced.',
 PROCUREMENT:'Manage procurement and prepare goods receipt notes.',
 INVENTORY_AUDITOR:'View stock records and audit history.',
 VIEWER:'View stock records only.',
 PLANNING_VIEWER:'View scoped drone and BOM records, requirements and stock shortage reports. Cannot edit planning or post inventory.'
};
