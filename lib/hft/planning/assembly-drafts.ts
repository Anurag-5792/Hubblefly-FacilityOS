type Revision = {
  subjectKind: 'DRONE' | 'SFG';
  itemCode: string | null;
  versionCode: string | null;
  revisionId: string;
  revision: number;
  latest: boolean;
  active: boolean;
  modelIds?: string[];
};

type Component = {
  itemCode: string;
  versionCode: string;
  childRevisionId: string | null;
};

// Only a saved, model-compatible revision can represent an assembly.
// Never turn an ineligible or missing child into a loose component.
export function assemblyChoices(revisions: readonly Revision[], part: Component, models: string[], self: boolean) {
  const matches = revisions.filter(r => r.subjectKind === 'SFG' &&
    r.itemCode === part.itemCode && r.versionCode === part.versionCode);
  const required = self || matches.length > 0 || part.childRevisionId !== null;
  const options = matches.filter(r => !self && (r.latest || r.active) &&
    models.length > 0 && models.every(m => !!m && r.modelIds?.includes(m)))
    .sort((a,b) => b.revision - a.revision);
  const selected = options.find(r => r.revisionId === part.childRevisionId);
  let problem = '';
  if (self) problem = 'An assembly cannot contain itself.';
  else if (required && !selected) {
    if (!models.length || models.some(m => !m)) problem = 'Select a drone model first.';
    else if (!options.length) problem = 'No compatible SFG revision. Save an SFG draft for this model first.';
    else problem = 'Choose the SFG revision for this model.';
  }
  return {required, options, selected, problem};
}
