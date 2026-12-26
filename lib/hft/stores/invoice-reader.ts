import {combine,readPage,readStructured,type Word,type Reading,type Original} from './accounts-invoice.ts';
export type Scan={pages:Reading[];kind:Original['kind'];bytes:Uint8Array<ArrayBuffer>};
export async function hash(bytes:Uint8Array<ArrayBuffer>){
 const data=new Uint8Array(await crypto.subtle.digest('SHA-256',bytes));
 return Array.from(data,x=>x.toString(16).padStart(2,'0')).join('');
}
export async function original(scan:Scan,r:Reading):Promise<Original>{
 const {bytes,kind}=scan;
 let s='';
 for(let i=0;i<bytes.length;i+=24576)s+=btoa(String.fromCharCode(...bytes.subarray(i,i+24576)));
 return {...r.facts,kind,body:s,sha256:await hash(bytes)};
}
export async function findCode(canvas:HTMLCanvasElement){
 const {default:jsQR}=await import('jsqr');
 const ctx=canvas.getContext('2d',{willReadFrequently:true})!;
 const image=ctx.getImageData(0,0,canvas.width,canvas.height);
 return jsQR(image.data,image.width,image.height,{inversionAttempts:'dontInvert'})?.data;
}
export function codeScan(text:string):Scan{
 const bytes=new Uint8Array(new TextEncoder().encode(text.trim()));
 if(bytes.length>32768)throw Error('Choose the invoice JSON file for a longer message.');
 return {kind:'QR',bytes,pages:[readStructured(text)]};
}
function embedded(code:string|undefined,page:Reading){
 if(!code){page.warnings.push('No readable invoice QR. Check the document itself.');return page;}
 if(/^(?:upi:|https?:|000201)/i.test(code)){
  page.warnings.push('Payment or web code ignored. Use invoice details only.');return page;
 }
 const r=readStructured(code);
 if(!page.facts.number&&!page.lines.length)return {...r,page:page.page};
 if(!r.lines.length&&page.lines.length&&page.direction!=='inward')return combine(r,page);
 for(const k of ['number','date','total','seller','buyer','irn'] as const){
  if(r.facts[k]&&page.facts[k]&&r.facts[k]!==page.facts[k])throw Error('The invoice QR differs from the printed details. Check with Accounts.');
 }
 if(r.lines.length)return {...r,page:page.page};
 return {...page,facts:{...page.facts,irn:r.facts.irn},warnings:[...page.warnings,'Check the QR and scanned details against the original.']};
}
export async function readFile(file:File):Promise<Scan>{
 if(file.size<8||file.size>3145728)throw Error('Choose a non-empty invoice of up to 3 MB.');
 const bytes=new Uint8Array(await file.arrayBuffer()),magic=String.fromCharCode(...bytes.subarray(0,5)),canvas=document.createElement('canvas');
 if(magic==='%PDF-'){
  const pdf=await import('pdfjs-dist');
  pdf.GlobalWorkerOptions.workerSrc=new URL('pdfjs-dist/build/pdf.worker.min.mjs',import.meta.url).toString();
  const task=pdf.getDocument({data:bytes.slice(),isEvalSupported:false,useWorkerFetch:false,maxImageSize:16000000,stopAtErrors:true});
  try{
   const doc=await task.promise;
   if(doc.numPages>6)throw Error('Use a PDF of up to six pages.');
   const pages:Reading[]=[];
   for(let n=1;n<=doc.numPages;n++){
    const pg=await doc.getPage(n),unit=pg.getViewport({scale:1}),viewport=pg.getViewport({scale:2200/Math.max(unit.height,unit.width)});
    const {items}=await pg.getTextContent();
    const words:Word[]=[];
    for(const item of items){
     if(!('str'in item)||!item.str.trim())continue;
     const [x,y]=unit.convertToViewportPoint(item.transform[4],item.transform[5]);
     words.push([Math.round(1000*x/unit.width),Math.round(1000*y/unit.height),item.str.trim()]);
    }
    const text=readPage(words,n);
    canvas.width=Math.floor(viewport.width);canvas.height=Math.floor(viewport.height);
    let code;
    try{await pg.render({canvas,viewport,annotationMode:pdf.AnnotationMode.DISABLE}).promise;code=await findCode(canvas);}
    catch{if(!words.length)throw Error('Unable to read this PDF page. Choose a clear image or Accounts JSON.');}
    pages.push(embedded(code,text));pg.cleanup();
   }
   return {kind:'PDF',bytes,pages};
  }finally{await task.destroy();canvas.width=canvas.height=0;}
 }
 if(magic.startsWith('\x89PNG')||magic.startsWith('\xff\xd8\xff')){
  const img=await createImageBitmap(file);
  const ratio=Math.min(1,2200/Math.max(img.width,img.height));
  canvas.width=img.width*ratio;canvas.height=img.height*ratio;
  canvas.getContext('2d')!.drawImage(img,0,0,canvas.width,canvas.height);img.close();
  const code=await findCode(canvas);
  return {kind:bytes[0]===137?'PNG':'JPG',bytes,pages:[code?readStructured(code):embedded(undefined,readPage([],1))]};
 }
 const raw=new TextDecoder('utf-8',{fatal:true}).decode(bytes).trim();
 if(!/^[\[{]/.test(raw))throw Error('Choose a PDF, PNG, JPG or invoice JSON file.');
 return {kind:'JSON',bytes,pages:[readStructured(raw)]};
}
