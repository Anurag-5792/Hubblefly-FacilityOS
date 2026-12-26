import type {OpeningReview} from './opening-review.ts';
import {formatSignedQuantity,parseQuantity} from '../domain/quantity.ts';

type Display = {row:number;name:string;size:string;displayed:string};
export type Comparison = {
  current:Display[];
  // These are signed-off business facts for this snapshot only.
  zeroBeforeReceipt:number[];
  packRule?:{packRow:number;looseRow:number;piecesPerPack:number;confirmedBy:'OWNER'};
};
type Group = {
  name:string;size:string;source?:Display;refs:string[];codes:Set<string>;units:Set<string>;
  open:bigint;received:bigint;out:bigint;hft:bigint;hasStart:boolean;converted:boolean;
};
const clean=(s:string)=>s.trim().toLowerCase().replace(/\s+/g,' ');
const key=(r:{name:string;size:string})=>JSON.stringify([clean(r.name),['na','n/a'].includes(clean(r.size))?'':clean(r.size)]);
const fmt=formatSignedQuantity;
const magnitude=(s:string)=>s.startsWith('-')?-parseQuantity(s.slice(1)):parseQuantity(s);

// Name and dimensions are arithmetic controls, never an issueable stock key.
export function compareOpening(review:OpeningReview){
  const c=review.comparison;
  if(!c)return [];
  if(!Array.isArray(c.current)||!c.current.length||c.current.length>10000||!Array.isArray(c.zeroBeforeReceipt))throw Error('Incomplete balance controls.');
  const byKey=new Map<string,Group>(),ids=new Set<number>();
  function group(r:{name:string;size:string}){
    if(typeof r.name!=='string'||!clean(r.name)||typeof r.size!=='string')throw Error('Missing identity.');
    const id=key(r);
    let g=byKey.get(id);
    if(!g){
      g={name:r.name,size:r.size,refs:[],codes:new Set(),units:new Set(),open:0n,received:0n,out:0n,hft:0n,hasStart:false,converted:false};
      byKey.set(id,g);
    }
    return g;
  }
  for(const d of c.current){
    const g=group(d);
    if(g.source||!Number.isSafeInteger(d.row)||d.row<2||ids.has(d.row)||typeof d.displayed!=='string')throw Error('Conflicting balance reference.');
    magnitude(d.displayed);
    g.source=d;ids.add(d.row);
  }
  const rule=c.packRule;
  if(rule){
    const a=review.opening.find(o=>o.row===rule.packRow),b=review.opening.find(o=>o.row===rule.looseRow);
    if(review.pack||rule.confirmedBy!=='OWNER'||!a||!b||!a.code||a.code!==b.code||key(a)!==key(b)||a.unit!=='Pack'||b.unit!=='Pcs'||
      !Number.isSafeInteger(rule.piecesPerPack)||rule.piecesPerPack<1||!/^\d+$/.test(a.qty)||!/^\d+$/.test(b.qty))throw Error('Unverified pack conversion.');
  }
  for(const o of review.opening){
    const g=group(o),converted=rule&&rule.packRow===o.row;
    g.hasStart=true;
    g.open+=parseQuantity(o.qty)*BigInt(converted?rule.piecesPerPack:1);
    if(converted)g.converted=true;
    if(o.code)g.codes.add(o.code);
    g.refs.push('Opening '+o.row);
    g.units.add(converted?'Pcs':o.unit.trim());
  }
  const zeros=new Set(c.zeroBeforeReceipt);
  if(zeros.size!==c.zeroBeforeReceipt.length)throw Error('Repeated baseline.');
  for(const m of review.movements){
    const g=group(m);
    if(m.sheet==='IN'&&zeros.delete(m.row)){
      if(g.hasStart)throw Error('Conflicting opening evidence.');
      g.hasStart=true;
    }
    g.refs.push(m.sheet+' '+m.row);
    g.units.add(m.unit.trim());
    g[m.sheet==='IN'?'received':m.sheet==='HFT'?'hft':'out']+=parseQuantity(m.qty);
  }
  if(zeros.size)throw Error('Missing receipt for opening evidence.');
  return [...byKey.values()].map(g=>{
    const unit=g.units.size===1?[...g.units][0]:'';
    const total=g.open+g.received-g.out-g.hft;
    const source=g.source?.displayed;
    const delta=!g.hasStart||!unit||!g.source||g.converted?null:total-magnitude(g.source.displayed);
    const reason=!unit?'Check units':!g.hasStart?'Movement only · opening unknown':!g.source?'Absent from Current Stock':
      g.converted?'Owner-confirmed pack conversion':delta===0n?'Arithmetic matches':'Check difference';
    return {name:g.name,size:g.size,row:g.source?.row,displayed:source??'—',codes:[...g.codes].join(', '),refs:g.refs.join(', '),
      unit:unit||'Unverified',opening:g.hasStart&&unit?fmt(g.open):'—',received:unit?fmt(g.received):'—',out:unit?fmt(g.out):'—',hft:unit?fmt(g.hft):'—',
      working:unit?fmt(total):'—',delta:delta===null?'—':fmt(delta),reason,check:delta!==0n||total<0n};
  }).sort((a,b)=>Number(b.check)-Number(a.check));
}
