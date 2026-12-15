import test from 'node:test';
import assert from 'node:assert/strict';
import {catalogueWorkbook,checkCatalogue,emptyCatalogueFilter,readCatalogue,selectCatalogue,type CatalogueItem} from '../../lib/hft/masters/catalogue-completeness.ts';
import {reviewWorkbookXml} from '../../lib/hft/masters/p3-xlsx-transfer.ts';

const scope={hostEntity:'H',hostSite:'S',hostWarehouse:'W'};
const item=(n:number,patch:Partial<CatalogueItem>={}):CatalogueItem=>({code:String(n).padStart(4,'0'),description:'Fixture item',uom:'Nos',tracking:'BATCH',active:true,version:'1',availableMicro:'1000000',itemGroups:['Electrical'],versions:[{version_code:'STOCK',identity_kind:'STOCK',state:'ACTIVE'}],specification:{componentType:'ESC',make:'T-Motor',model:'F40',partNumber:'PN-40',properties:[],dimensions:[],ratings:[{parameter:'Current',value:'40',unit:'A'},{parameter:'Voltage',value:'24',unit:'V'}]},...patch});

test('HF182 double scan crosses page boundaries without losing lookahead rows',async()=>{
 const source=Array.from({length:205},(_,i)=>item(i+1)),signal=new AbortController().signal;let calls=0;
 const rows=await readCatalogue(async body=>{calls++;const p=body as {after:string};assert.deepEqual({...p,after:undefined},{action:'LIST',...scope,kind:'ITEM',query:'',itemGroup:'',after:undefined});return {state:'LIST_VERIFIED',kind:'ITEM',rows:source.filter(x=>x.code>p.after).slice(0,101)};},scope,signal);
 assert.equal(calls,6);assert.equal(rows.length,205);assert.equal(rows.at(-1)?.code,'0205');
});

test('HF182 changed lookahead, duplicate identities and partial pages stop the report',async()=>{
 const source=Array.from({length:101},(_,i)=>item(i+1)),signal=new AbortController().signal;let calls=0;
 await assert.rejects(readCatalogue(async body=>{calls++;const p=body as {after:string};const rows=source.filter(x=>x.code>p.after).slice(0,101);if(calls===2)rows[0]={...rows[0],version:'2'};return {state:'LIST_VERIFIED',kind:'ITEM',rows};},scope,signal),/incomplete/);
 await assert.rejects(readCatalogue(async()=>({state:'LIST_VERIFIED',kind:'ITEM',rows:[item(1),item(1)]}),scope,signal));
 await assert.rejects(readCatalogue(async()=>({state:'DENIED',kind:'ITEM',rows:[]}),scope,signal));
 const c=new AbortController();c.abort();let sent=false;await assert.rejects(readCatalogue(async()=>{sent=true;},scope,c.signal));assert.equal(sent,false);
});

test('HF182 recorded facts and unverified prompts stay separate',()=>{
 const battery=item(1,{description:'Hubblefly LiPo battery',tracking:'BATCH_SERIAL',itemGroups:[],specification:{componentType:'Battery',make:'Hubblefly',model:'',partNumber:'',properties:[{parameter:'Chemistry',value:'LiPo'}],dimensions:[],ratings:[{parameter:'Capacity',value:'4500',unit:'mAh'}]}});
 const esc=item(2,{description:'T Motor 40A ESC',specification:null,versions:[]});
 const motor=item(3,{description:'350 KV motor',specification:{componentType:'Motor',make:'',model:'',partNumber:'',properties:[],dimensions:[],ratings:[{parameter:'KV',value:'350',unit:'KV'}]}});
 const complete=item(4),inactive=item(5,{active:false}),rows=checkCatalogue([battery,esc,motor,complete,inactive]);
 assert.deepEqual(rows[0].prompts,['Cell configuration','Nominal voltage','Continuous C-rating','Burst C-rating']);
 assert.ok(rows[0].issues.includes('Missing item category'));
 assert.deepEqual(rows[1].prompts,['Current','Voltage']);assert.ok(rows[1].issues.includes('No active stock identity'));
 assert.deepEqual(rows[2].prompts,['Voltage','Current','Power']);
 assert.equal(rows[3].status,'Complete');assert.equal(rows[4].status,'Inactive');
 assert.equal(selectCatalogue(rows,{...emptyCatalogueFilter,status:'Missing item category'}).length,1);
 assert.equal(selectCatalogue(rows,{...emptyCatalogueFilter,status:'No structured specifications'}).length,1);
 assert.equal(selectCatalogue(rows,{...emptyCatalogueFilter,status:'Unverified suggested fields'}).length,3);
 assert.equal(selectCatalogue(rows,{...emptyCatalogueFilter,status:'All items',query:'4500 lipo'}).length,1);
 assert.equal(selectCatalogue(rows,{...emptyCatalogueFilter,status:'All items',tracking:'BATCH_SERIAL'}).length,1);
 assert.throws(()=>checkCatalogue([complete,complete]));
});

test('HF182 full filtered report preserves exact rows and labels suggestions as verification prompts',async()=>{
 const rows=checkCatalogue([item(1),item(2,{description:'=1+1 battery',specification:null,availableMicro:'9223372036854775807'})]);
 const bytes=catalogueWorkbook(rows,scope,'2026-12-16 04:00',{...emptyCatalogueFilter,status:'All items'},5),files=await reviewWorkbookXml(bytes);
 const xml=[...files.values()].join('');
 for(const value of ['2 of 5 items','Suggested fields are review prompts only','=1+1 battery','9223372036854.775807','Chemistry','Unverified suggested fields'])assert.ok(xml.includes(value),value);
 assert.doesNotMatch(xml,/<f[ >]/);
});
