import assert from 'node:assert/strict';
import test from 'node:test';
import {assemblyChoices} from '../../lib/hft/planning/assembly-drafts.ts';

const part={itemCode:'SFG-ARM',versionCode:'V1',childRevisionId:'second'};
const draft={...part,subjectKind:'SFG' as const,revisionId:'second',revision:2,active:false,latest:true,modelIds:['A','B']};
const prior={...draft,revisionId:'first',revision:1,active:true,latest:false};
test('linked drafts use exact identity, version and every applicable model',()=>{
  const rows=[prior,draft,{...prior,active:false},{...draft,versionCode:'V2'},{...draft,itemCode:'SFG-WING'},
    {...draft,subjectKind:'DRONE' as const},{...draft,modelIds:['A']}];
  const c=assemblyChoices(rows,part,['A','B'],false);
  assert.deepEqual(c.options,[draft,prior]);
  assert.equal(c.selected,draft);
  assert.equal(c.problem,'');
  assert.equal(assemblyChoices(rows,{...part,childRevisionId:'first'},['A','B'],false).selected,prior);
});
test('a changed selection, self-link, or stale revision cannot silently become a leaf',()=>{
  for(const c of [
    assemblyChoices([draft],part,['C'],false),
    assemblyChoices([draft],part,[],false),
    assemblyChoices([draft],part,['A'],true),
    assemblyChoices([draft],{...part,childRevisionId:null},['A'],false),
    assemblyChoices([{...draft,modelIds:undefined}],part,['A'],false),
    assemblyChoices([{...draft,latest:false}],part,['A'],false),
    assemblyChoices([],part,['A'],false)
  ]){assert.ok(c.required);assert.ok(c.problem);assert.equal(c.selected,undefined);}
  const leaf=assemblyChoices([draft],{...part,itemCode:'PROP',childRevisionId:null},['A'],false);
  assert.equal(leaf.required,false);
  assert.equal(leaf.problem,'');
});
