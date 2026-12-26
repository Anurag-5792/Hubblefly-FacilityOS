import DirectPlanning from '../../mis/direct-planning';
export const dynamic='force-dynamic';
export default async function SfgDefinitions({searchParams}:{searchParams:Promise<{item?:string|string[];scope?:string|string[]}>}){
 const p=await searchParams;const code=typeof p.item==='string'&&/^[A-Za-z0-9][A-Za-z0-9._:-]{1,127}$/.test(p.item)?p.item:'';
 const scope=typeof p.scope==='string'?p.scope:'';return <DirectPlanning key={scope+':'+code} sfgOnly initialSfgCode={code} initialScope={scope}/>;
}
