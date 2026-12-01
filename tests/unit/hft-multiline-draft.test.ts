import test from 'node:test';
import assert from 'node:assert/strict';
import {newLine,editLine,routeRegisteredScan,prepareLine,type Line,type Slot} from '../../lib/hft/stores/multiline-draft.ts';
import type {ScanMode} from '../../lib/hft/stores/registered-scan.ts';
const scope={legalEntityId:'HFT',siteId:'SITE',warehouseId:'WH'};
const a='11111111-1111-4111-8111-111111111111',b='22222222-2222-4222-8222-222222222222';
const r=(kind:string,fields:Record<string,unknown>)=>({...scope,state:'LABEL_RESOLVED',stockChanged:false,kind,fields,code:'HFTQ2-12345678-1234-4234-8234-123456789abc'});
const item=(code:string,controlType='NONE')=>r('ITEM',{itemCode:code,productVersion:'V1',uom:'EA',controlType});
const bin=r('LOCATION',{locationId:'BIN1',leaf:true});
const serial=(code:string)=>r('SERIAL',{itemCode:'PART1',productVersion:'V1',uom:'EA',controlType:'SERIAL',serialNo:code});
function apply(lines:readonly Line[],value:unknown,mode:ScanMode='IN',chosen?:string,slot?:Slot){const x=routeRegisteredScan(lines,value,scope,mode,slot,chosen);assert.equal(x.state,'APPLIED');if(x.state!=='APPLIED')throw Error('AMBIGUOUS');return x.lines;}
test('unique routing, conflicting line isolation, ambiguity without overwrite',()=>{
 let lines=newLine([],a);lines=apply(lines,item('PART1'));lines=newLine(lines,b);
 lines=apply(lines,item('PART2'));assert.equal(lines[0].resolved.itemCode,'PART1');assert.equal(lines[1].resolved.itemCode,'PART2');
 const old=lines,choice=routeRegisteredScan(lines,bin,scope,'IN');assert.equal(choice.state,'CHOOSE_LINE');assert.deepEqual(lines,old);
 lines=apply(lines,bin,'IN',b);assert.equal(lines[0].resolved.leafLocationId,undefined);assert.equal(lines[1].resolved.leafLocationId,'BIN1');
 assert.throws(()=>apply(lines,item('PART3')));
 assert.throws(()=>apply(lines,{...bin,warehouseId:'OTHER'}));
});
test('duplicate serial is not quantity or another line',()=>{
 let lines=apply(newLine([],a),serial('SER1'));lines=newLine(lines,b);
 lines=apply(lines,serial('SER1'));assert.equal(lines[1].resolved.serialNo,undefined);
 assert.throws(()=>apply(lines,serial('SER1'),'IN',b));lines=apply(lines,serial('SER2'));
 assert.equal(lines[1].resolved.serialNo,'SER2');assert.equal(lines[0].manual.quantity,undefined);
 assert.throws(()=>editLine(lines,a,'IN','itemCode','PART2'));
});
test('manual quantity and existing P0 validation, QR cannot approve or post',()=>{
 const grn=r('GRN',{grnId:'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',supplierId:'SUP1',invoiceNumber:'INV1'});
 for(const mode of ['GRN','QC','IN'] as ScanMode[]){
  let lines=newLine([],a);for(const code of [grn,bin,item('PART1')])lines=apply(lines,code,mode);
  assert.throws(()=>prepareLine(lines[0],scope,mode));
  for(const [key,v] of Object.entries({quantity:'2.5',receiptKey:'REC1',qcState:'PENDING'}))lines=editLine(lines,a,mode,key,v);
  const p=prepareLine(lines[0],scope,mode);assert.equal(p.state,'VALIDATED_NOT_POSTED');assert.equal(p.stockChanged,false);assert.equal(p.durable,false);assert.equal(p.request.quantity,'2.5');
  if('grnId' in p.request){assert.equal(p.request.grnId,'AAAAAAAA-AAAA-4AAA-8AAA-AAAAAAAAAAAA');assert.equal(p.request.qcState,'PENDING');}
 }
});
test('manual conflict and transfer ambiguity, independent line validation',()=>{
 let lines=newLine([],a);lines=editLine(lines,a,'QC','receiptKey','REC1');
 assert.throws(()=>apply(lines,r('QC',{grnId:'GRN1',receiptKey:'REC2'}),'QC'));
 let transfer=newLine([],b);assert.throws(()=>apply(transfer,bin,'TRANSFER'));
 transfer=apply(transfer,bin,'TRANSFER',b,'sourceLeafId');
 transfer=apply(transfer,r('LOCATION',{locationId:'BIN2',leaf:true}),'TRANSFER',b,'destinationLeafId');
 assert.equal(transfer[0].resolved.sourceLeafId,'BIN1');assert.equal(transfer[0].resolved.destinationLeafId,'BIN2');
 assert.throws(()=>prepareLine(transfer[0],scope,'TRANSFER'));
});

test('complete OUT, return, transfer and count requests reuse exact existing contracts',()=>{
 const employee=r('EMPLOYEE',{employeeId:'EMP1'});
 const issue=r('ISSUE',{issueDocumentId:'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',employeeId:'EMP1'});
 const ret=r('RETURN',{returnDocumentId:'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb',employeeId:'EMP1'});
 const transfer=r('TRANSFER',{transferDocumentId:'cccccccc-cccc-4ccc-8ccc-cccccccccccc',itemCode:'PART1',productVersion:'V1',sourceLeafId:'BIN1',destinationLeafId:'BIN2'});
 const count=r('COUNT',{sessionId:'dddddddd-dddd-4ddd-8ddd-dddddddddddd',stockEpoch:'EPOCH1'});
 const scenarios:{mode:ScanMode;scans:unknown[];manual:Record<string,string>}[]=[
  {mode:'OUT',scans:[issue,bin,employee,item('PART1')],manual:{quantity:'1',fragmentId:'FRAG1',purpose:'Fixture issue only'}},
  {mode:'RETURN',scans:[ret,bin,employee,item('PART1')],manual:{quantity:'1',returnLineKey:'RET1',originalIssueId:'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',inspectionEvidenceId:'INSPECT1',inspectedCondition:'GOOD'}},
  {mode:'TRANSFER',scans:[transfer,item('PART1')],manual:{quantity:'1',reason:'Fixture transfer only'}},
  {mode:'COUNT',scans:[count,item('PART1'),bin],manual:{quantity:'0',lineId:'LINE1',condition:'GOOD',inventoryState:'LOOSE',evidenceId:'COUNT1'}}
 ];
 for(const scenario of scenarios){
  let lines=newLine([],a);for(const v of scenario.scans)lines=apply(lines,v,scenario.mode);
  for(const [k,v] of Object.entries(scenario.manual))lines=editLine(lines,a,scenario.mode,k,v);
  const p=prepareLine(lines[0],scope,scenario.mode);
  assert.equal(p.request.kind,scenario.mode);assert.equal(p.stockChanged,false);assert.equal(p.durable,false);assert.equal(p.businessAuthorityVerified,false);
 }
});
