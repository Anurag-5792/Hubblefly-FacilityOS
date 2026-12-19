import {test} from 'node:test';
import assert from 'node:assert/strict';
import {loadProductContext,canOpenModule} from '../../app/product-session.ts';
const account={employeeId:'EMP1',legalEntityId:'HOME',siteId:'SITE',expiresAt:Math.floor(Date.now()/1000)+600,registrationWarehouses:[],scopes:[],phase1DirectEnabled:true,qrMediaEnabled:true};
const scope={legalEntityId:'HFT',siteId:'SITE',warehouseId:'WH1',role:'PLANNING_VIEWER',roles:['PLANNING_VIEWER','STORES_IN_CHARGE']};
test('verified combined context needs one HTTP request; unavailable shared scope is not granted',async()=>{
 const original=globalThis.fetch;let n=0;try{
 globalThis.fetch=async()=>{n++;return Response.json({...account,sharedScopeState:'VERIFIED',sharedScopes:[scope]});};
 const v=await loadProductContext();assert.equal(n,1);assert.deepEqual(v?.sharedScopes,[scope]);assert.equal(v?.planningReadEnabled,true);assert.equal(canOpenModule(v!,'/stores/identity'),true);
 globalThis.fetch=async()=>{n++;return Response.json({...account,sharedScopeState:'UNAVAILABLE',sharedScopes:[scope]});};
 const no=await loadProductContext();assert.equal(n,2);assert.equal(no?.sharedScopes,undefined);assert.equal(canOpenModule(no!,'/stores/identity'),false);
 }finally{globalThis.fetch=original;}
});
