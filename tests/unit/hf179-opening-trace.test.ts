import test from 'node:test';
import assert from 'node:assert/strict';
import type {VerifiedReview,MovementReference,OpeningObservation} from '../../lib/hft/stores/opening-review.ts';
import {traceOpening,traceFilter,traceSheets} from '../../lib/hft/stores/opening-trace.ts';
import {reportWorkbook,compactReview,reviewWorkbookXml} from '../../lib/hft/masters/p3-xlsx-transfer.ts';
const a:OpeningObservation={row:10,no:'8',name:'Assembly',size:'10 mm',code:'PART-A',qty:'5',unit:'Set',condition:'',location:'Shelf / Box / 201',date:'2026-09-01',tracking:'Serial',batch:'3',label:'A1–A5',catalogueUnit:'Nos',catalogueName:'Assembly',test:false,notes:''};
const m:MovementReference={sheet:'HFT',row:20,name:'Assembly',size:'10 mm',qty:'5',unit:'Set',date:'2026-09-10',bin:'201',possible:'10, 11',notes:''};
const source:VerifiedReview={schema:'OPENING_V1',workbookHash:'a'.repeat(64),reviewHash:'b'.repeat(64),revision:'2026-12-15T00:00:00Z',pack:null,
 opening:[a,{...a,row:11,location:'Shelf / Box / 202',unit:'Pack'}],movements:[m,{...m,sheet:'Out',row:31,qty:'2'},{...m,row:22,bin:'—',date:''},
 {...m,row:23,bin:'88'},{...m,sheet:'IN',row:3,possible:'No opening'}],variances:[],comparableMatches:0};
test('HF179 bin clues, other registers and date collisions never allocate a quantity',()=>{
 const frozen=JSON.stringify(source);
 const {counts,moves}=traceOpening(source);
 assert.equal(moves[0].focus?.row,10);assert.deepEqual(moves[0].related,['Out 31']);
 assert.deepEqual(moves[0].otherRegister,['Out 31']);assert.equal(moves[2].focus,undefined);
 assert.equal(moves[3].status,'Bin differs');assert.equal(moves[4].status,'No reliable link');
 assert.ok(counts[0].notes.includes('Condition missing.'));
 assert.equal(counts[1].suggestions.length,4);
 assert.equal(moves.filter(t=>traceFilter(t,'box 201','repeat')).length,2);
 assert.equal(moves.filter(t=>traceFilter(t,'Opening 10','HFT')).length,3);
 assert.equal(moves.filter(t=>traceFilter(t,'Out 31','cross')).length,1);
 assert.equal(moves.filter(t=>traceFilter(t,'','unclear')).length,3);
 assert.equal(JSON.stringify(source),frozen);
});
test('HF179 malformed candidate lists are never treated as single candidates',()=>{
 for(const possible of ['10, 10','10, 999','10?','10 - 11']){
  assert.equal(traceOpening({...source,movements:[{...m,possible}]}).moves[0].possible.length,0);
 }
});
test('HF179 preserve all source rows and units exactly once, exclude quantities from many-to-many links',()=>{
 const book=traceSheets(source,'Warehouse');
 assert.deepEqual(book.map(t=>t.rows.length),[15,1,6,3,9]);
 assert.deepEqual(book[3].rows.slice(1).map(r=>r[7]),['Set','Pack']);
 assert.equal(book[4].rows[0].includes('Source quantity'),false);
 const output=new TextDecoder().decode(reportWorkbook(book));
 assert.match(output,/autoFilter ref="A1:V6"/);assert.match(output,/r="P2" t="inlineStr" s="5"/);
 assert.match(output,/topLeftCell="B2"/);assert.match(output,/wrapText="1"/);
 assert.ok(!output.includes('<f>'));
 assert.throws(()=>reportWorkbook([{...book[0],review:{widths:[9]}}]),/LAYOUT/);
 const {moves}=traceOpening(source);
 assert.deepEqual(traceSheets(source,'Warehouse',[moves[4]]).map(t=>t.rows.length),[15,1,2,1,1]);
});

test('HF179 full review fits the protected reader without changing input limits',async()=>{
 const full={...source,opening:Array.from({length:800},(_,i)=>({...a,row:i+10,notes:'Check the original issue evidence. '.repeat(12)}))};
 const book=traceSheets(full,'Warehouse'),file=await compactReview(book);
 assert.ok(file.length<reportWorkbook(book).length&&file.length<2097152);
 const parts=await reviewWorkbookXml(file);
 assert.match(parts.get('xl/worksheets/sheet4.xml')!,/r="AA801"/);
});

test('HF179 returned evidence is read-only and bound to the original warehouse, identities and quantities',async()=>{
 const {checkResponses}=await import('../../lib/hft/stores/opening-answers.ts');
 const fresh=()=>traceSheets(source,'Warehouse').map(s=>({name:s.name,rows:s.rows.map(r=>[...r])}));
 const data=fresh();data[3].rows[1][22]='Good';data[3].rows[1][26]='Internal record 1';
 data[2].rows[1][15]='10';data[2].rows[1][21]='Record 2';
 const result=checkResponses(data,source,'Warehouse');
 assert.equal(result.replies.length,2);assert.equal(result.replies[0].source,'HFT 20');
 assert.ok(result.replies[0].checks[0].includes('separate'));
 assert.ok(result.replies[1].checks[0].includes('serials'));
 assert.equal(result.empty,5);
 assert.throws(()=>checkResponses(data,source,'Elsewhere'));
 for(const edit of [(x:typeof data)=>{x[3].rows[1][6]='100';},(x:typeof data)=>{x[2].rows.pop();},(x:typeof data)=>{x[3].rows[2]=x[3].rows[1];},(x:typeof data)=>{x[4].rows[0][1]='Changed';}]){
  const copy=fresh();edit(copy);assert.throws(()=>checkResponses(copy,source,'Warehouse'));
 }
 const subset=traceSheets(source,'Warehouse',traceOpening(source).moves.slice(0,1));
 assert.equal(checkResponses(subset,source,'Warehouse').selected,true);
});
