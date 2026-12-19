import type {Specification} from '../masters/item-specification.ts';
import type {ReviewSheet} from './bom-review.ts';

type Source=ReviewSheet['rows'][number];
export type Candidate={code:string;description:string;versions:string[];shared:string;verify:string;details:string};
export type DirectoryItem={code:string;description:string|null;uom:string;active:boolean;tracking:string;specification?:Specification|null;versions?:{state:string;version_code:string}[]};
type Finding={suggestions:Candidate[];conflicts:string[]};
export type Comparisons=Map<number,Finding>;
const compact=(value:string)=>value.toLowerCase().replace(/[^a-z0-9+]/g,'');
const plain=(value:string)=>value.toLowerCase().normalize('NFKC')
 .replace(/(\d+)\.0+(?=\s*(?:mah|ah|mm|in|kv|a|v|w|s|c)\b)/g,'$1')
 .replace(/\bstar[ -]?x\b/g,'starx').replace(/\bsky[ -]?master\b/g,'skymaster')
 .replace(/\bt[\s-]*motor\b/g,'tmotor').replace(/\bli[\s-]*ion\b/g,'liion').replace(/\bli[\s-]*po\b/g,'lipo')
 .replace(/\belectronic speed controller\b/g,'esc').replace(/\bpower distribution board\b/g,'pdb')
 .replace(/\bflight controller\b/g,'fc').replace(/\bbatteries\b/g,'battery')
 .replace(/\b(?:props?|propellers)\b/g,'propeller').replace(/\bmotors\b/g,'motor')
 .replace(/(\d)\s*[- ]?\s*(?:inches|inch|in)\b/g,'$1in').replace(/(\d)\s*(?:amph?er(?:e)?s?|amps?)\b/g,'$1a')
 .replace(/(\d)\s*(?:×|x|\*)\s*(?=\d)/g,'$1x').replace(/(\d)\s+(?=(?:mah|ah|a|s|v|w|c|mm|kv)\b)/g,'$1');
const tokens=(s:string)=>new Set((plain(s).match(/[a-z0-9+]+(?:\.[0-9]+)?/g)??[]).filter(x=>!['for','of','and','with','the','or','to','+'].includes(x)));
export function matchesCatalogueSearch(needle:string,text:string){
 const parts=tokens(needle);
 if(!parts.size)return text.toLowerCase().includes(needle.toLowerCase());
 const terms=[...tokens(text)];
 return [...parts].every(w=>terms.some(key=>key===w||(!/\d/.test(w)&&key.includes(w))));
}
const opposite=[['cw','ccw'],['male','female'],['top','bottom'],['upper','lower'],['vertical','horizontal'],['left','right'],['staredge','starx','agristar','skymaster','vtol'],['lipo','liion','lifepo4']];
const accessories=['bag','mount','guard','guards','holder','stand','cable','kit','screw','rod','joint','tube','plate','wire','assembly','adapter','blade','antenna','charger','nut','key','washer','battery','power','module','lens','brush','motor','pump','tank','gear','connector'];
const valueKey=(v:string,u:string)=>u==='ah'?String(Math.round(Number(v)*1e6)/1000):String(Number(v));
function facts(text:string,fields:Record<string,string>){
 const result=new Map<string,Set<string>>();
 const put=(key:string,v:string)=>{
  if(!v)return;
  const set=result.get(key)??new Set<string>();set.add(v);result.set(key,set);
 };
 for(const [key,v] of Object.entries(fields))put(key,(/^\d+(?:\.\d+)?$/.test(v)?String(Number(v)):compact(v)));
 if(fields.current)put('a',valueKey(fields.current,'a'));
 if(fields.continuous)put('c',valueKey(fields.continuous,'c'));
 for(const [,n,u] of plain(text).matchAll(/\b(\d+(?:\.\d+)?)(mah|ah|mm|in|kv|a|v|w|s|c)\b/g)){
  const key=u==='ah'?'mah':u;
  // When both continuous and peak ratings exist, compare each against its own field.
  if((key==='a'&&fields.peak)||(key==='c'&&fields.burst))continue;
  put(key,valueKey(n,u));
 }
 for(const [,size] of plain(text).matchAll(/\b(\d+(?:\.\d+)?(?:x\d+(?:\.\d+)?)+)(?:mm)?\b/g))put('dimensions',size);
 for(const word of tokens(text))if(/^(?:xt|mk|z|tf)\d+[a-z]*$/.test(word))put('series',word);
 const words=tokens(text);
 for(const choices of opposite)for(const x of choices)if(words.has(x))put(choices.join('/'),x);
 return result;
}
function fromSheet(r:Source){
 const [type,make,model,part,dimensions,chemistry,cells,v,cap,c,b,a,p,w,other]=r.attributes;
 const text=[r.name,r.size,type,make,model,part,dimensions,chemistry,cells,v&&v+'V',cap&&cap+'mAh',c&&c+'C',b&&b+'C',a&&a+'A',p&&p+'A',w&&w+'W',other].join(' ');
 return {text,fields:{make,model,part,chemistry,current:a,peak:p,continuous:c,burst:b}};
}
function index(item:DirectoryItem){
 const s=item.specification;
 const details=s?[s.componentType,s.make,s.model,s.partNumber,...s.properties.map(x=>x.value),...[...s.ratings,...s.dimensions].map(x=>x.parameter+' '+x.value+x.unit)].filter(Boolean).join(' · '):'';
 const text=[item.description,details].join(' ');
 const fields:Record<string,string>={make:s?.make??'',model:s?.model??'',part:s?.partNumber??'',chemistry:s?.properties.find(p=>compact(p.parameter)==='chemistry')?.value??''};
 for(const r of s?.ratings??[]){
  const param=compact(r.parameter);
  if(r.unit.toLowerCase()==='a'&&/current/.test(param))fields[/peak|burst/.test(param)?'peak':'current']=r.value;
  if(r.unit.toLowerCase()==='c'&&/continuous|burst|peak/.test(param))fields[/peak|burst/.test(param)?'burst':'continuous']=r.value;
 }
 const versions=(item.versions??[]).filter(v=>v.state==='ACTIVE'&&v.version_code).map(v=>v.version_code);
 return {item,details,fields,versions,words:tokens(text),values:facts(text,fields)};
}
function modelNumberPresent(name:Set<string>,target:Set<string>){
 return [...name].every(term=>!/[0-9]/.test(term)||target.has(term)||/^\d+(?:\.\d+)?(?:mm|mah|ah|a|v|w|s|c)$/.test(term));
}
function compare(row:Source,directory:ReturnType<typeof index>[]):Finding{
 const input=fromSheet(row),values=facts(input.text,input.fields),words=tokens(input.text),name=tokens(row.name);
 const suggestions:(Candidate&{score:number})[]=[],conflicts:string[]=[];
 for(const other of directory){
  const {item,words:target,details,versions}=other;
  const mismatch:string[]=[];
  for(const [key,requested] of values){
   const offered=other.values.get(key);
   if(offered&&![...requested].some(v=>offered.has(v)))mismatch.push(key+' ('+[...requested].join('/')+' vs '+[...offered].join('/')+')');
  }
  if(item.code===row.code){
   if(mismatch.length)conflicts.push('Check the item variant against '+item.code+' · '+mismatch.join(', ')+'. Correct the code or the specifications before saving.');
   continue;
  }
  if(!row.uom||item.uom!==row.uom||mismatch.length||!versions.length)continue;
  const part=!!input.fields.part&&compact(input.fields.part)===compact(other.fields.part);
  if(!part&&accessories.some(k=>target.has(k)!==words.has(k)))continue;
  if(!part&&!modelNumberPresent(name,target))continue;
  if(words.has('lens')&&target.has('alpha')&&!words.has('alpha'))continue;
  if(words.has('plate')&&['side','base','top','bottom'].some(k=>words.has(k)!==target.has(k)))continue;
  const shared=[...words].filter(w=>target.has(w));
  const overlap=[...name].filter(w=>target.has(w));
  const model=!!input.fields.model&&compact(input.fields.model)===compact(other.fields.model);
  const enough=overlap.some(w=>/[a-z]/.test(w)&&!/^(\d+(\.\d+)?)(a|v|w|mah|ah|in|s|mm|c)$/.test(w))&&overlap.length>=name.size*0.5;
  if(!part&&(!enough||(!model&&shared.length<2&&!['esc','pdb','pump','tank'].includes(shared[0]))))continue;
  const unconfirmed=[...words].filter(w=>!target.has(w)).map(w=>w==='cw'||w==='ccw'?w.toUpperCase():w.replace(/^(\d+(?:\.\d+)?)(a|w|v|s|c|mm|mah|ah)$/,(_,n,u)=>n+' '+(u==='mm'?'mm':u==='mah'?'mAh':u==='ah'?'Ah':u.toUpperCase())));
  const verify=unconfirmed.length?'Confirm '+unconfirmed.join(', ')+' and the exact variant.':'Confirm the exact make, model and ratings.';
  const score=Number(part)*10+Number(model)*5+overlap.length/(name.size||1)+shared.length/(words.size||1)+shared.length/(target.size||1);
  suggestions.push({code:item.code,description:item.description??'',versions,shared:shared.join(', '),verify,details,score});
 }
 suggestions.sort((a,b)=>b.score-a.score||a.code.localeCompare(b.code));
 return {suggestions:suggestions.slice(0,3),conflicts};
}
export function compareCatalogue(sheet:ReviewSheet,items:DirectoryItem[],exact:Set<string>){
 const directory=items.filter(i=>i.active===true).map(index);
 const result:Comparisons=new Map();
 for(const row of sheet.rows){
  if(row.decision==='Exclude')continue;
  const check=compare(row,exact.has(row.code)?directory.filter(x=>x.item.code===row.code):directory);
  if(check.suggestions.length||check.conflicts.length)result.set(row.row,check);
 }
 const uses=new Map<string,Set<number>>();
 for(const row of sheet.rows){
  if(row.decision==='Exclude')continue;
  const codes=[...result.get(row.row)?.suggestions.map(s=>s.code)??[],...(exact.has(row.code)?[row.code]:[])];
  for(const code of codes){
   const set=uses.get(code)??new Set<number>();set.add(row.row);uses.set(code,set);
  }
 }
 for(const [id,check] of result)for(const x of check.suggestions){
  const also=[...uses.get(x.code)??[]].filter(n=>n!==id);
  if(also.length)x.verify+=' Also linked or suggested on row '+also.join(', ')+'. Verify each variant separately.';
 }
 return result;
}
export async function readCatalogue(read:(payload:unknown,signal:AbortSignal)=>Promise<unknown>,scope:object,signal:AbortSignal){
 const items:DirectoryItem[]=[];
 let after='';
 for(let page=0;page<50;page++){
  signal.throwIfAborted();
  const v=await read({action:'LIST',...scope,kind:'ITEM',query:'',after},signal) as {state:string;kind:string;rows:DirectoryItem[]};
  if(v.state!=='LIST_VERIFIED'||v.kind!=='ITEM'||!Array.isArray(v.rows)||v.rows.length>101)throw Error('Catalogue unavailable.');
  for(const row of v.rows.slice(0,100)){
   if(typeof row.code!=='string'||row.code<=after)throw Error('Inconsistent catalogue page.');
   items.push(row);after=row.code;
  }
  if(v.rows.length<101)return items;
 }
 throw Error('Catalogue paging limit.');
}
