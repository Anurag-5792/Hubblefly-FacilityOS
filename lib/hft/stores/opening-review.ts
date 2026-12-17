import {compareOpening,type Comparison} from './opening-comparison.ts';
import type {ReviewScope} from './count-review.ts';

// An observation is intentionally distinct from a stock account, pick or production input.
export type OpeningObservation={
 row:number;no:string;name:string;size:string;code:string;qty:string;unit:string;condition:string;
 location:string;date:string;tracking:string;batch:string;label:string;catalogueUnit:string;catalogueName:string;
 test:boolean;notes:string
};
export type MovementReference={sheet:'IN'|'Out'|'HFT';row:number;name:string;size:string;qty:string;unit:string;date:string;bin:string;possible:string;notes:string;
 ownerUnit?:true;separateFrom?:number;position?:string;binType?:string};
export type Variance={row:number;name:string;displayed:string;working:string;notes:string};
export type PackEstimate={packRow:number;looseRow:number;piecesPerPack:number;verified:false};
export type OpeningReview={schema:'OPENING_V1';opening:OpeningObservation[];movements:MovementReference[];variances:Variance[];comparableMatches:number;pack:PackEstimate|null;comparison?:Comparison};
export type VerifiedReview=OpeningReview&{revision:string;workbookHash:string;reviewHash:string};

export function observationStatus(o:OpeningObservation){
 const unit=o.unit.trim().toUpperCase(),master=o.catalogueUnit.trim().toUpperCase();
 const condition=o.condition.trim()||'Unclassified';
 const alias=Boolean(!o.test&&o.code&&o.catalogueName&&unit==='PCS'&&master==='NOS');
 const mismatch=Boolean(!o.test&&!alias&&master&&master!==unit);
 const description=o.test?'Test item excluded':alias?'1 Pcs = 1 Nos':mismatch?'Check unit':!o.code?'Code missing':!master?'Proposed code':'Same unit';
 return {condition,alias,mismatch,description,availableForBuild:false as const};
}

// A common label is a search aid. It can never establish interchangeability.
export function variantChecks(rows:OpeningObservation[]){
 const keys=new Map<string,Set<string>>();
 const count=new Map<string,number>();
 const normal=(v:string)=>v.trim().toLowerCase().replace(/\s+/g,' ');
 for(const x of rows){
  if(!x.code)continue;
  const names=keys.get(x.code)??new Set<string>();
  names.add(JSON.stringify([normal(x.name),normal(x.size)]));
  keys.set(x.code,names);
  count.set(x.code,(count.get(x.code)??0)+1);
 }
 const mixed=new Set([...keys].filter(([,names])=>names.size>1).map(([code])=>code));
 const repeated=new Set([...count].filter(([,n])=>n>1).map(([code])=>code));
 return {mixed,repeated};
}
export function packEstimate(v:OpeningReview){
 if(!v.pack)return null;
 const {packRow,looseRow,piecesPerPack,verified}=v.pack;
 const a=v.opening.find(o=>o.row===packRow),b=v.opening.find(o=>o.row===looseRow);
 if(!a||!b||!a.code||a.code!==b.code||a.size!==b.size||a.name!==b.name||a.unit!=='Pack'||b.unit!=='Pcs'||verified!==false||
  !Number.isSafeInteger(piecesPerPack)||piecesPerPack<1||!/^\d+$/.test(a.qty)||!/^\d+$/.test(b.qty))throw Error('Pack estimate requires two matching source lines.');
 return {name:a.name,packRow,looseRow,packs:a.qty,loose:b.qty,piecesPerPack,estimate:String(BigInt(a.qty)*BigInt(piecesPerPack)+BigInt(b.qty))};
}
const okRow=(n:number)=>Number.isSafeInteger(n)&&n>=2;
const validHash=(v:unknown)=>typeof v==='string'&&/^[a-f0-9]{64}$/.test(v);
function strings(r:object,keys:string[]){
 return keys.every(k=>{const v=(r as Record<string,unknown>)[k];return typeof v==='string'&&v.length<=2000;});
}
export function validateOpening(v:OpeningReview){
 if(!v||v.schema!=='OPENING_V1'||!Array.isArray(v.opening)||!v.opening.length||v.opening.length>10000||!Array.isArray(v.movements)||v.movements.length>10000||
    !Array.isArray(v.variances)||v.variances.length>10000||!Number.isSafeInteger(v.comparableMatches)||v.comparableMatches<0)throw Error('Incomplete count review.');
 const seen=new Set<string>();
 for(const r of v.opening){
  if(!r||!okRow(r.row)||seen.has('O'+r.row)||!strings(r,['no','name','size','code','qty','unit','condition','location','date','tracking','batch','label','catalogueUnit','catalogueName','notes'])||
     !r.name||!r.unit||!/^\d+(\.\d{1,6})?$/.test(r.qty)||typeof r.test!=='boolean')throw Error('Invalid count row.');
  seen.add('O'+r.row);
 }
 const moves=new Map<string,MovementReference>();
 for(const m of v.movements){
  if(!m||!okRow(m.row)||!['IN','Out','HFT'].includes(m.sheet)||seen.has(m.sheet+m.row)||!strings(m,['name','size','qty','unit','date','bin','possible','notes']))throw Error('Invalid movement reference.');
  if((m.ownerUnit!==undefined&&(m.ownerUnit!==true||!m.unit.trim()))||
    (m.position!==undefined&&!strings(m,['position']))||(m.binType!==undefined&&!strings(m,['binType'])))throw Error('Invalid movement evidence.');
  seen.add(m.sheet+m.row);
  moves.set(m.sheet+m.row,m);
 }
 for(const m of v.movements)if(m.separateFrom!==undefined){
  const peer=moves.get(m.sheet+m.separateFrom);
  if(!okRow(m.separateFrom)||m.sheet==='IN'||m.separateFrom===m.row||!peer||peer.separateFrom!==m.row||
    peer.name!==m.name||peer.size!==m.size||peer.unit!==m.unit)throw Error('Invalid confirmation of separate issues.');
 }
 for(const x of v.variances)if(!x||!okRow(x.row)||!strings(x,['name','displayed','working','notes']))throw Error('Invalid comparison row.');
 packEstimate(v);
 if(v.comparison)compareOpening(v);
 return v;
}
export async function readOpening(payload:unknown,scope:ReviewScope):Promise<VerifiedReview|null>{
 const p=payload as {state:string;scope:string[];revision:string;reviewHash:string;workbookHash:string;document:string};
 if(p?.state==='OPENING_REVIEW_EMPTY')return null;
 if(p?.state!=='OPENING_REVIEW_VERIFIED'||!validHash(p.reviewHash)||!validHash(p.workbookHash)||!Number.isFinite(Date.parse(p.revision))||
    typeof p.document!=='string'||p.document.length>1400000||JSON.stringify(p.scope)!==JSON.stringify([scope.legalEntityId,scope.siteId,scope.warehouseId]))throw Error('Unexpected count source.');
 const hash=await crypto.subtle.digest('SHA-256',new TextEncoder().encode(p.document));
 if(Array.from(new Uint8Array(hash),n=>n.toString(16).padStart(2,'0')).join('')!==p.reviewHash)throw Error('Count digest mismatch.');
 const reviewed=validateOpening(JSON.parse(p.document));
 return {...reviewed,revision:p.revision,workbookHash:p.workbookHash,reviewHash:p.reviewHash};
}
