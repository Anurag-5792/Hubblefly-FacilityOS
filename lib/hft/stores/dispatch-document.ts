import {validDraftWayNumber,wayNumberLimit} from './eway-number.ts';
import {challanCheck} from './challan.ts';
import {object,exactKeys,identifier} from '../roles/role-assignment.ts';
import {literalUom} from '../domain/uom.ts';
import {parseQuantity} from '../domain/quantity.ts';
export const documentFields={"documentType":24,"documentNumber":32,"documentDate":10,"consignorName":160,"consignorAddress":300,"consignorGstin":15,"consigneeName":160,"consigneeAddress":300,"consigneeGstin":15,"placeOfSupply":100,"movementReason":160,"transportMode":20,"transporterName":120,"transporterId":32,"vehicleNo":32,"transportDocumentNo":48,"transportDocumentDate":10,"ewayBillNo":wayNumberLimit,"ewayBillDate":10,"ewayBillValidUntil":10,"movementReference":128,"remarks":240} as const;
export const lineFields={"itemCode":128,"productVersion":64,"uom":40,"quantity":32,"hsn":8,"taxableValue":24,"taxDetails":100,"batch":128,"serial":128} as const;
export type DraftField=keyof typeof documentFields;
export type LineField=keyof typeof lineFields;
export type DispatchLine=Record<LineField,string>;
export type DispatchDocument=Record<DraftField,string>&{freight?:string;lines:DispatchLine[]};
export const emptyDispatchLine=()=>Object.fromEntries(Object.keys(lineFields).map(k=>[k,''])) as DispatchLine;
export const emptyDispatchDocument=()=>({...Object.fromEntries(Object.keys(documentFields).map(k=>[k,''])),documentType:'DELIVERY_CHALLAN',transportMode:'NOT_DECIDED',lines:[emptyDispatchLine()]}) as DispatchDocument;
const required=new Set(["documentType","consignorName","consignorAddress","consigneeName","consigneeAddress","movementReason","transportMode"]);
const scalar=(v:unknown,max:number,needed=false)=>{if(typeof v!=='string'||v.length>max||/[\x00-\x1f\x7f]/.test(v)||needed&&!v.trim())throw Error('HF132_INPUT_DENIED');return v.trim();};
const date=(v:string)=>{if(!v)return;const d=new Date(v+'T00:00:00Z');if(!/^\d{4}-\d{2}-\d{2}$/.test(v)||!Number.isFinite(d.getTime())||d.toISOString().slice(0,10)!==v||v.startsWith('0000'))throw Error('HF132_INPUT_DENIED');};
export function parseDispatchDocument(raw:unknown):DispatchDocument{
 const p=object(raw);exactKeys(p,[...Object.keys(documentFields),'lines',...('freight'in p?['freight']:[])]);
 const d=Object.fromEntries(Object.entries(documentFields).map(([k,max])=>[k,scalar(p[k],max,required.has(k))])) as Record<DraftField,string>;
 if(!['DELIVERY_CHALLAN','TAX_INVOICE','OTHER'].includes(d.documentType)||!['ROAD','RAIL','AIR','SHIP','NOT_DECIDED'].includes(d.transportMode)||d.documentType==='DELIVERY_CHALLAN'&&d.documentNumber.length>16||[d.consignorGstin,d.consigneeGstin].some(x=>x&&!/^[0-9A-Z]{15}$/.test(x))||d.ewayBillNo&&(!validDraftWayNumber(d.ewayBillNo)||!d.ewayBillDate))throw Error('HF132_INPUT_DENIED');
 for(const k of ['documentDate','transportDocumentDate','ewayBillDate','ewayBillValidUntil'] as const)date(d[k]);
 if(d.ewayBillValidUntil&&(!d.ewayBillDate||d.ewayBillValidUntil<d.ewayBillDate)||!Array.isArray(p.lines)||!p.lines.length||p.lines.length>12)throw Error('HF132_INPUT_DENIED');
 const lines=p.lines.map(x=>{const q=object(x);exactKeys(q,Object.keys(lineFields));const l=Object.fromEntries(Object.entries(lineFields).map(([k,max])=>[k,scalar(q[k],max)])) as DispatchLine;identifier(l.itemCode);if(!/^[A-Z0-9][A-Z0-9._-]{0,63}$/.test(l.productVersion)||literalUom(l.uom,'HF132_INPUT_DENIED')!==l.uom||parseQuantity(l.quantity)<=0n||l.hsn&&!/^\d{4,8}$/.test(l.hsn)||l.taxableValue&&!/^(0|[1-9][0-9]{0,14})(\.[0-9]{1,2})?$/.test(l.taxableValue)||l.serial&&parseQuantity(l.quantity)!==1000000n)throw Error('HF132_INPUT_DENIED');return l;});
 const freight='freight'in p?scalar(p.freight,15,true):'';
 if(freight&&(d.documentType!=='TAX_INVOICE'||!/^(0|[1-9]\d{0,11})(\.\d{1,2})?$/.test(freight)))throw Error('HF132_INPUT_DENIED');
 const doc={...d,lines,...(freight?{freight}:{})};
 if(challanCheck(doc))throw Error('HF132_INPUT_DENIED');
 return doc;
}

// Never send document fields with a transition. The database reads the current scoped revision.
export function parseDispatchPayload(raw:unknown){
 const value=object(raw);
 if('transition' in value){
  exactKeys(value,['transition']);
  if(value.transition!=='LOCK_INVOICE'&&value.transition!=='CREATE_CHALLAN')throw Error('HF132_INPUT_DENIED');
  return {transition:value.transition};
 }
 return parseDispatchDocument(value);
}
