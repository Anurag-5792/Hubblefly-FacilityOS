import {test} from 'node:test';
import assert from 'node:assert/strict';
import {employeeKey,employeeLookupQr,exactEmployeeLookup,employeeSearch} from '../../lib/hft/stores/employee-lookup.ts';
import {sourceColumnLabels,sourceCell} from '../../lib/hft/stores/source-attributes.ts';
test('source columns preserve duplicates, unnamed columns and values',()=>{assert.deepEqual(sourceColumnLabels(['Name','Position','Position','',null]),['Name','Position (B)','Position (C)','Column D (unnamed)','Column E (unnamed)']);assert.equal(sourceCell(false),'false');assert.equal(sourceCell(0),'0');});
test('employee QR lookup uses exact existing authorized identity, rejects ambiguous and foreign codes',()=>{const a={homeEntity:'HFT',code:'EMP1',name:'Alice'},b={homeEntity:'DD',code:'EMP1',name:'Bob'};assert.equal(employeeKey(exactEmployeeLookup(employeeLookupQr(a),[a,b])!),employeeKey(a));assert.equal(exactEmployeeLookup('EMP1',[a,b]),null);assert.equal(exactEmployeeLookup('HFTEMP1:OTHER:EMP1',[a,b]),null);assert.deepEqual(employeeSearch([a,b],'bob'),[b]);assert.equal(exactEmployeeLookup('EMP1',[a]),a);});
