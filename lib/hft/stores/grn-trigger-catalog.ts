import type {RoleSqlClient} from '../roles/role-postgres.ts';

/** Exact installed HF108 catalog. Names resolve through the system catalogs,
 * not through the caller's search_path or a potentially ambiguous proname.
 * Ordinary triggers were installed in origin mode; constraint triggers are
 * user-defined, deferrable and initially deferred. No column/WHEN filter.
 */
export const canonicalGrnTriggerQuery=`
WITH expected(relation_name,trigger_name,function_name,event_mask,is_constraint) AS (VALUES
 ('material_issue','p2_issue_revision','p2_bump_source_revision_v1',19,false),
 ('material_return','p2_return_revision','p2_bump_source_revision_v1',19,false),
 ('material_issue_line','p2_issue_line_revision','p2_bump_line_revision_v1',29,false),
 ('material_return_line','p2_return_line_revision','p2_bump_line_revision_v1',29,false),
 ('grn_partial_receipt','posted_receipt_immutable_v1','deny_posted_receipt_mutation_v1',27,false),
 ('grn','p2_grn_revision','p2_bump_source_revision_v1',19,false),
 ('grn_partial_receipt','p2_grn_receipt_revision','p2_bump_unposted_receipt_revision_v1',29,false),
 ('grn_line','p2_grn_line_revision','p2_bump_line_revision_v1',29,false),
 ('grn_partial_receipt','physical_receipt_requires_posting_consistency_v2','enforce_grn_cumulative_trigger_v2',29,true),
 ('grn','grn_header_requires_posted_receipts_v2','enforce_grn_cumulative_trigger_v2',21,true)
)
SELECT e.trigger_name AS trigger_name,
 COALESCE(
  t.tgrelid=canonical_rel.oid AND t.tgfoid=canonical_fn.oid
  AND t.tgtype::int=e.event_mask AND t.tgenabled='O'
  AND NOT t.tgisinternal AND t.tgparentid=0
  AND t.tgnargs=0 AND pg_catalog.octet_length(t.tgargs)=0
  AND t.tgattr::text='' AND t.tgqual IS NULL
  AND t.tgoldtable IS NULL AND t.tgnewtable IS NULL
  AND t.tgconstrrelid=0 AND t.tgconstrindid=0
  AND CASE WHEN e.is_constraint THEN
    t.tgconstraint<>0 AND t.tgdeferrable AND t.tginitdeferred
    AND k.contype='t' AND k.conrelid=t.tgrelid AND k.conname=t.tgname
    AND k.condeferrable AND k.condeferred AND k.convalidated
    AND k.conindid=0 AND k.confrelid=0 AND k.conparentid=0
   ELSE t.tgconstraint=0 AND NOT t.tgdeferrable AND NOT t.tginitdeferred
   END,false) AS valid
FROM expected e
JOIN pg_catalog.pg_namespace ns ON ns.nspname='hft'
LEFT JOIN pg_catalog.pg_class canonical_rel ON canonical_rel.relnamespace=ns.oid AND canonical_rel.relname=e.relation_name AND canonical_rel.relkind='r'
LEFT JOIN pg_catalog.pg_proc canonical_fn ON canonical_fn.pronamespace=ns.oid AND canonical_fn.proname=e.function_name
 AND canonical_fn.pronargs=0 AND canonical_fn.proargtypes=''::pg_catalog.oidvector
 AND canonical_fn.prokind='f' AND canonical_fn.prorettype='pg_catalog.trigger'::pg_catalog.regtype
LEFT JOIN (
 pg_catalog.pg_trigger t JOIN pg_catalog.pg_class actual_rel ON actual_rel.oid=t.tgrelid
) ON actual_rel.relnamespace=ns.oid AND t.tgname=e.trigger_name
LEFT JOIN pg_catalog.pg_constraint k ON k.oid=t.tgconstraint
`;
const names=new Set(['p2_issue_revision','p2_return_revision','p2_issue_line_revision','p2_return_line_revision','posted_receipt_immutable_v1','p2_grn_revision','p2_grn_receipt_revision','p2_grn_line_revision','physical_receipt_requires_posting_consistency_v2','grn_header_requires_posted_receipts_v2']);
export async function admitCanonicalGrnTriggers(c:Pick<RoleSqlClient,'query'>):Promise<void>{
 const {rows}=await c.query<{trigger_name:string;valid:boolean}>(canonicalGrnTriggerQuery);
 if(rows.length!==names.size||new Set(rows.map(r=>r.trigger_name)).size!==names.size||rows.some(r=>!names.has(r.trigger_name)||r.valid!==true))throw Error('HF107_CANONICAL_TRIGGER_DENIED');
}
