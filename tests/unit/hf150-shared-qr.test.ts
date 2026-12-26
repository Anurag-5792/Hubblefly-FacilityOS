import {test} from 'node:test';
import assert from 'node:assert/strict';
import {prepareQrMediaPayload} from '../../lib/hft/stores/qr-media-service.ts';
const p={warehouseId:'WH1',hostEntity:'HFT',hostSite:'SITE1',action:'ISSUE_LABEL',kind:'ITEM',identity:{itemCode:'ITEM1',productVersion:'STOCK'},alias:'',reason:'Verified item identity',confirmIdentity:true};
test('shared scope is validated separately and explicit attestation is digested',async()=>{
 const r=await prepareQrMediaPayload(p);assert.deepEqual(r.hostScope,{hostEntity:'HFT',hostSite:'SITE1'});assert.equal(r.warehouseId,'WH1');assert.match(String(r.payload.evidenceSha256),/^[a-f0-9]{64}$/);assert.equal('confirmIdentity' in r.payload,false);assert.equal('hostEntity' in r.payload,false);
 assert.equal((await prepareQrMediaPayload(p)).payload.evidenceSha256,r.payload.evidenceSha256);
 for(const bad of [{...p,confirmIdentity:false},{...p,hostSite:undefined},{...p,hostEntity:'INVALID SPACE'},{...p,evidenceSha256:'a'.repeat(64)}])await assert.rejects(()=>prepareQrMediaPayload(bad));
});
