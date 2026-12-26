export const BOM_LINE_LIMIT=200;
export function largePlanningRequest(action:unknown,codes?:unknown){
 return action==='BOM_CREATE'||action==='BOM_REVISE'||(action==='PLAN_DIRECTORY'&&typeof codes==='string');
}
