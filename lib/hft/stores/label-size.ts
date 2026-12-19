export type Paper={width:number;height:number;margin:number;format:'roll'|'A4';text:boolean};
export type Preset=Paper&{name:string};
export const sizes:Preset[]=[[50,30],[38,25],[40,30],[50,25],[75,50],[100,50],[100,150]].map(([width,height])=>({
 name:width+' × '+height+' mm',width,height,margin:2,format:'roll',text:true
}));
export function validSize(p:Paper){
 return !!p&&[p.width,p.height,p.margin].every(n=>Number.isFinite(n)&&Number.isInteger(n*10))
  &&p.width<=300&&p.height<=300&&p.margin>=0&&p.margin<=20&&Math.min(p.width,p.height)-p.margin*2>=16
  &&(p.format==='roll'||p.format==='A4'&&p.width<=190&&p.height<=277)&&typeof p.text==='boolean';
}
export function printLayout(p:Paper){
 if(!validSize(p))throw Error('Choose a label with at least 16 mm of usable space on both sides.');
 const w=p.width-p.margin*2,h=p.height-p.margin*2;
 const side=p.text&&w>=40&&w>=1.3*h;
 const below=!side&&p.text&&w>=25&&h>=32;
 const edge=Math.min(60,side?Math.min(w*0.5,h):below?Math.min(w,h-14):Math.min(w,h));
 const text=side||below;
 return {edge,text,side,page:p.format==='roll'?p.width+'mm '+p.height+'mm':'210mm 297mm',inset:p.format==='roll'?0:10};
}
export function readPresets(s:string|null):Preset[]{
 try{
  const data=JSON.parse(s||'[]');
  if(!Array.isArray(data))return [];
  return data.filter(x=>validSize(x)&&typeof x.name==='string'&&x.name.trim()&&x.name.length<=40).slice(0,16);
 }catch{return [];}
}
