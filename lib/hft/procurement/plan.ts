export type Department='PRODUCTION'|'RD';
export type Supply={item:string;name:string;unit:string;available:string;incoming:string|null;revision:string;asOf:string;location:string;eta:string|null};
export type Line={project:string;item:string;needBy:string;demand:string;supplier:string;quote:string;
 rate:string;gst:string;freight:string;duePercent:string;dueDate:string};
export type Plan=Line&{supply:Supply;buy:string;totalPaise:number;duePaise:number};
export type Entry={id:string;plan:Plan;requester:string;submitted:string;status:'PENDING'|'APPROVED'|'REJECTED';reviewer?:string;reason?:string;reviewed?:string;canDecide:boolean};
export type Access={warehouse:string;department:Department;request:boolean;review:boolean};
export type Demand={project:string;item:string;unit:string;quantity:string;needBy:string};
export type Board={needs:Demand[];inventory:Supply[];requests:Entry[];subject:string};
export function field(x:unknown,n=120){
 if(typeof x!=='string'||!x.trim()||x.length>n||/[\x00-\x1f]/.test(x))throw Error('INPUT');
 return x.trim();
}
export function day(x:unknown){
 const d=field(x,10);
 if(!/^\d{4}-\d\d-\d\d$/.test(d)||!Number.isFinite(Date.parse(d))||new Date(d).toISOString().slice(0,10)!==d)throw Error('DATE');
 return d;
}
function scaled(v:unknown,p:number){
 const x=field(v,18),[a,b='']=x.split('.');
 if(!/^\d+(\.\d+)?$/.test(x)||b.length>p)throw Error('AMOUNT');
 return BigInt(a+b.padEnd(p,'0'));
}
function hundredths(x:unknown){return scaled(x,2);}
const rounded=(v:bigint,d:bigint)=>(v+d/2n)/d;
export function price(line:Line,s:Supply):Plan{
 const item=field(line.item),project=field(line.project),supplier=field(line.supplier),quote=field(line.quote);
 const needBy=day(line.needBy),dueDate=day(line.dueDate);
 const demand=scaled(line.demand,3),rate=hundredths(line.rate),gst=hundredths(line.gst);
 const freight=hundredths(line.freight),share=hundredths(line.duePercent);
 if(s.incoming===null)throw Error("SUPPLY");
 if(item!==s.item||!rate||!demand||gst>10000n||!share||share>10000n)throw Error('AMOUNT');
 const buy=demand-scaled(s.available,3)-(s.eta&&s.eta<=needBy?scaled(s.incoming,3):0n);
 if(buy<=0n)throw Error('COVERED');
 const total=rounded(buy*rate*(10000n+gst),10000000n)+freight;
 const due=rounded(total*share,10000n);
 if(!due||total>BigInt(Number.MAX_SAFE_INTEGER))throw Error('AMOUNT');
 return {item,project,supplier,quote,needBy,dueDate,demand:line.demand,rate:line.rate,gst:line.gst,
  freight:line.freight,duePercent:line.duePercent,supply:s,buy:String(buy/1000n)+'.'+String(buy%1000n).padStart(3,'0'),
  totalPaise:Number(total),duePaise:Number(due)};
}
