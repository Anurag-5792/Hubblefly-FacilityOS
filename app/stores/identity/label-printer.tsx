'use client';
/* eslint-disable @next/next/no-img-element -- local label drawn from the existing registered QR only. */
import {useEffect,useRef,useState} from 'react';
import {createPortal} from 'react-dom';
import {sizes,printLayout,validSize,readPresets,type Preset} from '../../../lib/hft/stores/label-size';
import css from './identity.module.css';
type Label={code:string;image:string;kind:string;caption:string};
const storage='hft.label.paper.v1';
const resolution=12; // Pixels per millimetre
async function render(p:Preset,label:Label|null){
 const {edge,side,text}=printLayout(p);
 const canvas=document.createElement('canvas'),r=resolution;
 const w=canvas.width=Math.round(r*p.width),h=canvas.height=Math.round(r*p.height),m=Math.ceil(r*p.margin);
 const c=canvas.getContext('2d');if(!c)throw Error();
 c.fillStyle='white';c.fillRect(0,0,w,h);c.fillStyle='black';
 if(!label){
  c.lineWidth=2;c.strokeRect(m+1,m+1,w-2*m-2,h-2*m-2);
  c.fillRect((w-10*r)/2,h/2,10*r,4);
  c.font='bold 22px Arial';c.textAlign='center';c.fillText('10 mm',w/2,h/2+34);c.fillText('TEST',w/2,h/2-20);
  return {url:canvas.toDataURL(),compact:false};
 }
 const qr=new Image();qr.src=label.image;await qr.decode();
 if(!qr.naturalWidth||qr.naturalWidth!==qr.naturalHeight)throw Error();
 const size=Math.floor(edge*r),space=side?w-size-2*m-r:w-2*m,room=side?h-2*m:h-size-2*m-r;
 const lines:string[]=[];
 c.font='bold 26px monospace';
 if(text){
  for(const value of ['HFT-OS · '+label.kind,label.caption,label.code]){
   let line='';
   for(const character of value){
    if(c.measureText(line+character).width>space){lines.push(line);line='';}
    line+=character;
   }
   if(line)lines.push(line);
  }
 }
 const fit=text&&lines.length*31<=room;
 if(fit){
  const start=side?Math.floor((h-lines.length*31)/2):m+size+r;
  c.textBaseline='top';
  lines.forEach((line,i)=>c.fillText(line,side?m+size+r:m,start+31*i));
 }
 const square=fit?size:Math.min(w-2*m,h-2*m,60*r);
 c.imageSmoothingEnabled=false;
 c.drawImage(qr,fit&&side?m:Math.floor((w-square)/2),fit&&!side?m:Math.floor((h-square)/2),square,square);
 return {url:canvas.toDataURL(),compact:p.text&&!fit};
}
export default function LabelPrinter({label,disabled}:{label:Label|null;disabled:boolean}){
 const [paper,set]=useState<Preset>({...sizes[0],name:''}),[profiles,save]=useState<Preset[]>([]);
 const [msg,notice]=useState(''),[result,show]=useState<{url:string;compact:boolean;paper:Preset;label:Label|null}|null>(null);
 const img=useRef<HTMLImageElement>(null);
 useEffect(()=>{try{const values=readPresets(localStorage.getItem(storage));save(values);if(values[0])set(values[0]);}catch{notice('Use temporary settings on this browser.');}},[]);
 useEffect(()=>{
  let active=true;
  show(null);
  if(validSize(paper))void render(paper,label).then(v=>{if(active)show({...v,paper,label});}).catch(()=>{if(active)notice('Preview unavailable. Check the QR and size.');});
  return()=>{active=false;};
 },[paper,label]);
 const current=result?.paper===paper&&result.label===label?result:null;
 function remember(){
  if(!validSize(paper)||!paper.name.trim())return;
  const name=paper.name.trim(),next=[{...paper,name},...profiles.filter(p=>p.name!==name)].slice(0,16);
  try{localStorage.setItem(storage,JSON.stringify(next));save(next);notice('Saved on this device. The last saved profile opens first.');}
  catch{notice('Settings are temporary. Local storage is unavailable.');}
 }
 function dimension(key:'width'|'height'|'margin',title:string){
  return <label>{title} (mm)<input type="number" min={key==='margin'?0:16} max={key==='margin'?20:300} step="0.1" value={Number.isFinite(paper[key])?paper[key]:''}
   onChange={e=>{set({...paper,[key]:e.target.valueAsNumber});notice('');}}/></label>;
 }
 const layout=current?printLayout(paper):null;
 return <section className={css.printer} aria-label="Label printer">
  <h3>Label printer</h3>
  <p>Choose any installed printer in the print dialog. Match the paper size and use 100% scale with no margins or headers.</p>
  <div className={css.fields}>
   <label>Load size or printer<select value="" onChange={e=>{const p=[...profiles,...sizes][Number(e.target.value)];if(p)set({...p,name:profiles.includes(p)?p.name:''});notice('');}}>
    <option value="" disabled>Choose a saved or common size</option>
    {[...profiles,...sizes].map((p,i)=><option key={i} value={i}>{i<profiles.length?'Saved · ':''}{p.name}</option>)}
   </select></label>
   <label>Paper type<select value={paper.format} onChange={e=>set({...paper,format:e.target.value==='A4'?'A4':'roll'})}>
    <option value="roll">One label per page / roll</option><option value="A4">A4 · one label at 10 mm inset</option></select></label>
   {dimension('width','Label width')}{dimension('height','Label height')}{dimension('margin','Inner margin')}
   <label>Printer profile name<input maxLength={40} placeholder="Stores thermal" value={paper.name} onChange={e=>{set({...paper,name:e.target.value});notice('');}}/></label>
  </div>
  <label><input type="checkbox" checked={paper.text} onChange={e=>set({...paper,text:e.target.checked})}/> Include full identity text when it fits</label>
  <div><button type="button" onClick={()=>set({...paper,height:paper.width,width:paper.height})}>Swap width and height</button>{' '}
  <button type="button" disabled={!validSize(paper)||!paper.name.trim()} onClick={remember}>Save printer profile</button></div>
  {!validSize(paper)&&<p role="alert">Allow at least 16 mm inside the margins. Use up to 300 mm, or 190 × 277 mm on A4, in 0.1 mm steps.</p>}
  {msg&&<p role="status">{msg}</p>}
  {label&&<p><b>{label.kind}</b> · {label.caption} <code>{label.code}</code></p>}
  {current&&layout&&<>
   <img className={css.proof} src={current.url} alt={label?'Registered QR label':'Calibration label with a 10 mm line'}/>
   <small>{paper.width} × {paper.height} mm · {label?'Preview':'Measure the test line before printing registered labels.'}</small>
   {current.compact&&<p>Only the QR fits. Enlarge the label to include the full identity.</p>}
   <div><button type="button" disabled={disabled} onClick={async()=>{
    const node=img.current;if(!node)return;
    try{await node.decode();if(node===img.current&&node.isConnected&&node.src===current.url)window.print();}
    catch{notice('Print image unavailable. Check the preview.');}
   }}>{label?'Print label':'Print size test'}</button>{' '}
   {label&&<a href={label.image} download={label.code+'.png'}>Download printable QR PNG</a>}</div>
   {createPortal(<div data-hft-print="label" className={css.output}>
    <style>{'@media print{@page{size:'+layout.page+';margin:0}html,body{margin:0!important;padding:0!important;height:auto!important;min-height:0!important;overflow:visible!important}body>*:not([data-hft-print]){display:none!important}}'}</style>
    <img ref={img} src={current.url} alt="" style={{position:'fixed',left:layout.inset+'mm',top:layout.inset+'mm',width:paper.width+'mm',height:paper.height+'mm',maxWidth:'none'}}/>
   </div>,document.body)}
  </>}
 </section>;
}
