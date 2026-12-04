import test from 'node:test';
import assert from 'node:assert/strict';
import {validateP0Operation} from '../../lib/hft/stores/p0-operations.ts';
import {canonicalStoresFields,storesPayloadSha256} from '../../lib/hft/stores/p0-persistence.ts';
import {validateOpsA2ReturnRequest} from '../../lib/hft/stores/ops-a2-return-preparation.ts';
import {returnPayloadFields,returnPayloadSha256} from '../../lib/hft/security/ops-a2-return-proof.ts';
import {validateMasterChange,masterPayloadSha256} from '../../lib/hft/masters/p3-contract.ts';
import {validLiteralUom} from '../../lib/hft/domain/uom.ts';
const common={requestId:'11111111-1111-4111-8111-111111111111',legalEntityId:'FIX109',siteId:'SITE1',warehouseId:'WH1',itemCode:'ITEM109',productVersion:'V1',controlType:'NONE',quantity:'1',uom:'mL',serialNo:'',batchNo:''};
const base={...common,contractVersion:'HFT-R1-STORES-P0-PREPARE-V1'};
const ops=[
 {...base,kind:'IN',leafLocationId:'BIN1',grnId:'GRN1',receiptKey:'REC1',supplierId:'SUP1',invoiceNumber:'INV1',qcState:'ACCEPTED',qcEvidenceId:'EVID1'},
 {...base,kind:'OUT',leafLocationId:'BIN1',employeeId:'EMP1',workOrderId:'',issueDocumentId:'ISSUE1',fragmentId:'FRAG1',purpose:'Synthetic fixture purpose'},
 {...base,kind:'TRANSFER',sourceLeafId:'BIN1',destinationLeafId:'BIN2',transferDocumentId:'MOVE1',reason:'Synthetic fixture movement'},
 {...base,kind:'COUNT',leafLocationId:'BIN1',sessionId:'COUNT1',stockEpoch:'EPOCH1',lineId:'LINE1',condition:'GOOD',inventoryState:'LOOSE',evidenceId:'EVID1'}];
const ret={...common,contractVersion:'HFT-R1-OPS-A2-RETURN-PREPARE-V1',kind:'RETURN',leafLocationId:'BIN1',employeeId:'EMP1',returnDocumentId:'AAAAAAAA-AAAA-4AAA-8AAA-AAAAAAAAAAAA',returnLineKey:'LINE1',originalIssueId:'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb',inspectionEvidenceId:'EVID1',inspectedCondition:'GOOD'};
test('P0 and RETURN preserve case through signed fields and digest; IDs remain strict',()=>{
 for(const op of ops){assert.equal(validateP0Operation(op).uom,'mL');assert.equal(canonicalStoresFields(op)[10],'mL');assert.notEqual(storesPayloadSha256(op),storesPayloadSha256({...op,uom:'ML'}));assert.throws(()=>validateP0Operation({...op,itemCode:'item109'}),/P0_ITEM_INVALID/);}
 assert.equal(validateOpsA2ReturnRequest(ret).uom,'mL');assert.equal(returnPayloadFields(ret)[10],'mL');assert.notEqual(returnPayloadSha256(ret),returnPayloadSha256({...ret,uom:'ML'}));assert.throws(()=>validateOpsA2ReturnRequest({...ret,itemCode:'item109'}),/OPS_A2_RETURN_ITEMCODE_INVALID/);
 for(const v of ['',' mL','mL ','m L','../mL','mL\n']){assert.equal(validLiteralUom(v),false);assert.throws(()=>validateP0Operation({...ops[0],uom:v}),/P0_UOM_INVALID/);assert.throws(()=>validateOpsA2ReturnRequest({...ret,uom:v}),/OPS_A2_RETURN_UOM_INVALID/);}
});
test('P3 item UOM is a signed literal, not a scope identifier',()=>{
 const p={contractVersion:'HFT-R1-P3-MASTER-V1',requestId:common.requestId,kind:'ITEM',operation:'CREATE',legalEntityId:common.legalEntityId,siteId:common.siteId,warehouseId:common.warehouseId,recordId:common.itemCode,expectedVersion:'0',reason:'Synthetic fixture only',values:{uom:'mL',controlType:'NONE'}};
 const a=validateMasterChange(p),b=validateMasterChange({...p,values:{...p.values,uom:'ML'}});
 assert.equal(a.values.uom,'mL');assert.notEqual(masterPayloadSha256(a),masterPayloadSha256(b));assert.throws(()=>validateMasterChange({...p,recordId:'item109'}),/P3_RECORD_ID_INVALID/);
});

test('Versioned item description binds exact text; legacy request format remains distinct',()=>{
 const p={contractVersion:'HFT-R1-P3-ITEM-DESCRIPTION-V2',requestId:common.requestId,kind:'ITEM',operation:'CREATE',legalEntityId:common.legalEntityId,siteId:common.siteId,warehouseId:common.warehouseId,recordId:common.itemCode,expectedVersion:'0',reason:'Synthetic fixture only',values:{uom:'mL',controlType:'NONE',description:'Synthetic part name'}};
 const a=validateMasterChange(p);
 assert.equal(a.values.description,'Synthetic part name');
 assert.notEqual(masterPayloadSha256(a),masterPayloadSha256(validateMasterChange({...p,values:{...p.values,description:'Synthetic changed name'}})));
 assert.throws(()=>validateMasterChange({...p,contractVersion:'HFT-R1-P3-MASTER-V1'}),/P3_UNEXPECTED_OR_MISSING_FIELD/);
 assert.throws(()=>validateMasterChange({...p,kind:'SUPPLIER'}),/P3_DESCRIPTION_CONTRACT_DENIED/);
 assert.throws(()=>validateMasterChange({...p,values:{...p.values,description:'Invalid\nname'}}),/P3_ITEM_DESCRIPTION_INVALID/);
});
