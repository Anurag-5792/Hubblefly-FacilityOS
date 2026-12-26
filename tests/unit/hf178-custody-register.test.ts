import test from 'node:test';
import assert from 'node:assert/strict';
import {reconcileCustody,selectCustody,clearCustody,custodyTotals,custodyWorkbook,custodySheets,type CustodyEvent} from '../../lib/hft/stores/custody-register.ts';

const item={code:'ITEM',uom:'kg',productVersion:'V1',locationId:'BIN',batch:'B',serial:'',accountVersion:'3',description:'Synthetic'};
const employee={employeeHomeEntity:'OTHER',employeeId:'EMP1'};
const owner={custodianEmployeeId:'EMP1',custodianHomeEntity:'OTHER'},stock={custodianEmployeeId:'',custodianHomeEntity:null};
const accounts=[{...item,...stock,accountId:'A',bucket:'AVAILABLE',quantityMicro:'0'},{...item,...owner,accountId:'B',bucket:'CUSTODY',quantityMicro:'1'},{...item,...stock,accountId:'C',bucket:'QUARANTINE',quantityMicro:'2'}];
const outstanding={...item,...employee,issueCommandId:'Q1',employeeName:'Tester',accountId:'B',issuedMicro:'3',returnedMicro:'2',outstandingMicro:'1'};
const leg=(accountId:string,bucket:string,deltaMicro:string)=>({accountId,bucket,deltaMicro,location:'BIN'});
function entry(id:string,isIssue:boolean):CustodyEvent{
 const action=isIssue?'ISSUE':'RETURN';
 return {action,recordedAt:'2026-10-01T20:00:00Z',operatorId:'OP',requestId:id,result:{...item,...employee,action,state:'COMMITTED',requestId:id,commandId:id,stockChanged:true,
  condition:isIssue?undefined:'QUARANTINE',quantityMicro:isIssue?'3':'2',originalIssueId:isIssue?undefined:'Q1',movements:isIssue?[leg('A','AVAILABLE','-3'),leg('B','CUSTODY','3')]:[leg('B','CUSTODY','-2'),leg('C','QUARANTINE','2')]}};
}
const issue=entry('Q1',true),ret=entry('Q2',false),today='2026-11-01';
test('HF178 IST day boundary, exact micro quantities and open custody with a quarantined return',()=>{
 const rows=reconcileCustody([ret,issue],accounts,[outstanding],today);
 assert.equal(rows[0].days,30);assert.equal(rows[0].status,'Partial');assert.equal(rows[0].quarantine,2n);
 assert.equal(selectCustody(rows,{...clearCustody,age:30}).length,1);assert.equal(selectCustody(rows,{...clearCustody,age:31}).length,0);
 assert.equal(selectCustody(rows,{...clearCustody,by:'Employee ID',term:'EMP'}).length,0);
 assert.equal(selectCustody(rows,{...clearCustody,status:'Damage or quarantine'}).length,1);
 const scope={hostEntity:'COMPANY',hostSite:'SITE',hostWarehouse:'WH'};
 const tabs=custodySheets(rows,scope,today,clearCustody);assert.equal(tabs[1].rows[1][5],'0.000001');
 assert.equal(tabs[3].rows[1][9],'Q2');assert.ok(custodyWorkbook(rows,scope,today,clearCustody).length>2500);
});
test('HF178 mismatched register or employee totals excluded, duplicate and orphan links cannot be summed',()=>{
 for(const row of [{...outstanding,accountVersion:'7'},{...outstanding,employeeHomeEntity:'WRONG'}]){
  const report=reconcileCustody([issue,ret],accounts,[row],today);
  assert.equal(report[0].status,'Check');assert.deepEqual(custodyTotals(report),[]);
 }
 const report=reconcileCustody([issue,ret],accounts.map(a=>({...a,quantityMicro:'0'})),[outstanding],today);
 assert.deepEqual(custodyTotals(report),[]);
 for(const events of [[issue,issue],[ret],[issue,{...ret,result:{...ret.result,employeeId:'OTHER'}}]])assert.throws(()=>reconcileCustody(events,accounts,[outstanding],today));
});
