import {object,exactKeys,identifier} from '../roles/role-assignment.ts';
import {parseQuantity} from '../domain/quantity.ts';
import {literalUom} from '../domain/uom.ts';
export type InventoryCommand=Record<string,string>;
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const requestUuid=/^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/;
const text=(v:unknown,n:number,empty=false)=>{if(typeof v!=='string'||v.length>n||(!empty&&!v.trim())||/[\x00-\x1f\x7f]/.test(v))throw Error('HF133_INPUT_DENIED');return v;};
function id(v:unknown,request=false){if(typeof v!=='string'||!(request?requestUuid:uuid).test(v))throw Error('HF133_UUID_DENIED');return v;}
function cursor(v:unknown){return v===''?'':id(v);}
function lot(v:unknown){if(typeof v!=='string'||v!==''&&!/^[A-Za-z0-9][A-Za-z0-9._:-]{0,127}$/.test(v))throw Error('HF133_TRACKING_DENIED');return v;}
function version(v:unknown){if(typeof v!=='string'||!/^(0|[1-9][0-9]{0,18})$/.test(v)||BigInt(v)>9223372036854775807n)throw Error('HF133_ACCOUNT_VERSION_DENIED');return v;}
export const inventoryReadActions=['CONTEXT','CATALOG','BALANCES','HISTORY','RECONCILE'] as const;
export function parseInventoryCommand(raw:unknown):InventoryCommand{
 const p=object(raw),action=p.action;
 if(action==='CONTEXT'){exactKeys(p,['action']);return {action};}
 const scope={hostEntity:identifier(p.hostEntity),hostSite:identifier(p.hostSite),hostWarehouse:identifier(p.hostWarehouse)};
 const common=['action','hostEntity','hostSite','hostWarehouse'];
 if(action==='CATALOG'){exactKeys(p,[...common,'query']);return {action,...scope,query:text(p.query,80,true)};}
 if(action==='BALANCES'){exactKeys(p,[...common,'query','locationId','after']);return {action,...scope,query:text(p.query,80,true),locationId:p.locationId===''?'':identifier(p.locationId),after:cursor(p.after)};}
 if(action==='HISTORY'){exactKeys(p,[...common,'query','after']);return {action,...scope,query:text(p.query,80,true),after:cursor(p.after)};}
 if(action==='RECONCILE'){exactKeys(p,[...common,'requestId']);return {action,...scope,requestId:id(p.requestId,true)};}
 if(typeof action!=='string'||!['OPENING','TRANSFER','COUNT','RECONCILE_COUNT'].includes(action))throw Error('HF133_ACTION_DENIED');
 const b={...scope,action,kind:'INVENTORY',code:identifier(p.code),requestId:id(p.requestId,true)};
 const keys=[...common,'kind','code','requestId'];
 if(p.kind!=='INVENTORY')throw Error('HF133_KIND_DENIED');
 if(action==='RECONCILE_COUNT'){exactKeys(p,[...keys,'countRequestId']);return {...b,countRequestId:id(p.countRequestId,true)};}
 if(typeof p.quantity!=='string')throw Error('HF133_QUANTITY_DENIED');
 const micro=parseQuantity(p.quantity);
 if(micro<0n||micro>9223372036854775807n||action!=='COUNT'&&micro===0n)throw Error('HF133_QUANTITY_DENIED');
 const q={...b,quantityMicro:micro.toString(),uom:literalUom(p.uom,'HF133_UOM_DENIED')};
 if(action==='OPENING'){
  exactKeys(p,[...keys,'quantity','uom','productVersion','locationId','batch','serial']);
  if(typeof p.productVersion!=='string'||!/^[A-Z0-9][A-Z0-9._-]{0,63}$/.test(p.productVersion))throw Error('HF133_PRODUCT_VERSION_DENIED');
  return {...q,productVersion:p.productVersion,locationId:identifier(p.locationId),batch:lot(p.batch),serial:lot(p.serial)};
 }
 const pos={...q,sourceAccountId:id(p.sourceAccountId),expectedVersion:version(p.expectedVersion)};
 if(action==='COUNT'){exactKeys(p,[...keys,'quantity','uom','sourceAccountId','expectedVersion']);return pos;}
 exactKeys(p,[...keys,'quantity','uom','sourceAccountId','expectedVersion','destinationLocation']);
 return {...pos,destinationLocation:identifier(p.destinationLocation)};
}
