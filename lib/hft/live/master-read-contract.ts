export type MasterReadKind='ITEM'|'LOCATION'|'SUPPLIER';
export type MasterReadRequest={kind:MasterReadKind;warehouseId:string;query:string;after:string;recordId:string};
export type MasterReadRow={code:string;name:string|null;uom:string|null;tracking:string|null;parent:string|null;active:boolean;revision:string};
export type MasterReadResult={kind:MasterReadKind;legalEntityId:string;siteId:string;warehouseId:string;rows:MasterReadRow[];nextAfter:string|null};
const bounded=(x:unknown,n:number):x is string=>typeof x==='string'&&x.length<=n&&!/[\x00-\x1f\x7f]/.test(x);
export function validateMasterRead(v:unknown):MasterReadRequest{
 if(!v||typeof v!=='object'||Array.isArray(v))throw Error('HF110_READ_INPUT_DENIED');
 const x=v as Record<string,unknown>,keys=['kind','warehouseId','query','after','recordId'];
 if(Object.keys(x).length!==keys.length||keys.some(k=>!Object.hasOwn(x,k))||
 typeof x.kind!=='string'||!['ITEM','LOCATION','SUPPLIER'].includes(x.kind)||
 typeof x.warehouseId!=='string'||! /^[A-Za-z0-9][A-Za-z0-9._:-]{1,127}$/.test(x.warehouseId)||
 !bounded(x.query,80)||!bounded(x.after,256)||!bounded(x.recordId,256)||
 (x.recordId!==''&&(x.query!==''||x.after!=='')))throw Error('HF110_READ_INPUT_DENIED');
 return x as MasterReadRequest;
}
export function validateMasterReadResult(raw:unknown,req:MasterReadRequest,entity:string,site:string):MasterReadResult{
 if(!raw||typeof raw!=='object'||Array.isArray(raw))throw Error('HF110_READBACK_DENIED');
 const v=raw as Omit<MasterReadResult,'nextAfter'>;
 const nullable=(x:unknown)=>x===null||typeof x==='string';
 if(v.kind!==req.kind||v.legalEntityId!==entity||v.siteId!==site||v.warehouseId!==req.warehouseId||
 !Array.isArray(v.rows)||v.rows.length>101||req.recordId&&v.rows.length>1||
 v.rows.some(x=>!x||typeof x.code!=='string'||!x.code||x.code.length>256||
 (req.recordId&&x.code!==req.recordId)||typeof x.active!=='boolean'||typeof x.revision!=='string'||! /^(0|[1-9][0-9]*)$/.test(x.revision)||
 ![x.name,x.uom,x.tracking,x.parent].every(nullable))||
 new Set(v.rows.map(x=>x.code)).size!==v.rows.length)throw Error('HF110_READBACK_DENIED');
 return {...v,rows:v.rows.slice(0,100),nextAfter:v.rows.length===101?v.rows[99].code:null};
}
