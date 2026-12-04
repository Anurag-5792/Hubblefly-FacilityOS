import type {RoleSqlClient} from '../roles/role-postgres.ts';
export const MASTER_READ_BODY="\nDECLARE actor jsonb; result jsonb; checked_at timestamptz;\nBEGIN\n IF p_entity IS NULL OR p_site IS NULL OR p_warehouse IS NULL OR p_kind IS NULL\n OR p_query IS NULL OR p_after IS NULL OR p_record IS NULL\n OR p_kind NOT IN ('ITEM','LOCATION','SUPPLIER')\n OR length(p_query)>80 OR length(p_after)>256 OR length(p_record)>256\n OR p_query~'[[:cntrl:]]' OR p_after~'[[:cntrl:]]' OR p_record~'[[:cntrl:]]'\n OR (p_record<>'' AND (p_query<>'' OR p_after<>'')) THEN\n  RAISE EXCEPTION 'HF110_READ_INPUT_DENIED' USING ERRCODE='22023';\n END IF;\n actor:=hft_employee_login.employee_login_context_v1(p_entity,p_employee,p_subject,p_person,p_version,p_employee_version);\n checked_at:=clock_timestamp();\n IF actor->>'siteId' IS DISTINCT FROM p_site OR NOT EXISTS(\n SELECT 1 FROM jsonb_array_elements(actor->'assignments') a\n CROSS JOIN LATERAL jsonb_array_elements(a->'periods') period\n WHERE a->>'employeeId'=p_employee AND a->'scope'->>'legalEntityId'=p_entity\n AND a->'scope'->>'siteId'=p_site AND a->'scope'->>'warehouseId'=p_warehouse\n AND (period->>'from')::timestamptz<=checked_at\n AND (period->>'to' IS NULL OR (period->>'to')::timestamptz>checked_at)\n AND period->'roles' @> '[\"OWNER_ADMIN\"]'::jsonb)\n THEN RAISE EXCEPTION 'HF110_READ_SCOPE_DENIED' USING ERRCODE='42501'; END IF;\n IF p_kind='ITEM' THEN\n SELECT COALESCE(jsonb_agg(to_jsonb(x) ORDER BY x.code COLLATE \"C\"),'[]'::jsonb) INTO result FROM (\n SELECT item_code AS code,NULL::text AS name,uom,control_type AS tracking,NULL::text AS parent,active,version::text AS revision\n FROM hft.item WHERE legal_entity_id=p_entity\n AND (p_record='' OR item_code=p_record)\n AND (p_after='' OR item_code COLLATE \"C\">p_after COLLATE \"C\")\n AND position(lower(p_query) in lower(item_code))>0\n ORDER BY item_code COLLATE \"C\" LIMIT 101) x;\n ELSIF p_kind='LOCATION' THEN\n SELECT COALESCE(jsonb_agg(to_jsonb(x) ORDER BY x.code COLLATE \"C\"),'[]'::jsonb) INTO result FROM (\n SELECT location_id AS code,NULL::text AS name,NULL::text AS uom,NULL::text AS tracking,parent_location_id AS parent,active,version::text AS revision\n FROM hft.location WHERE legal_entity_id=p_entity AND warehouse_id=p_warehouse\n AND (p_record='' OR location_id=p_record)\n AND (p_after='' OR location_id COLLATE \"C\">p_after COLLATE \"C\")\n AND position(lower(p_query) in lower(location_id))>0\n ORDER BY location_id COLLATE \"C\" LIMIT 101) x;\n ELSE\n SELECT COALESCE(jsonb_agg(to_jsonb(x) ORDER BY x.code COLLATE \"C\"),'[]'::jsonb) INTO result FROM (\n SELECT supplier_id AS code,legal_name AS name,NULL::text AS uom,NULL::text AS tracking,NULL::text AS parent,active,version::text AS revision\n FROM hft.supplier WHERE legal_entity_id=p_entity\n AND (p_record='' OR supplier_id=p_record)\n AND (p_after='' OR supplier_id COLLATE \"C\">p_after COLLATE \"C\")\n AND (position(lower(p_query) in lower(supplier_id))>0 OR position(lower(p_query) in lower(legal_name))>0)\n ORDER BY supplier_id COLLATE \"C\" LIMIT 101) x;\n END IF;\n RETURN jsonb_build_object('kind',p_kind,'legalEntityId',p_entity,'siteId',p_site,'warehouseId',p_warehouse,'rows',result);\nEND ";
export const masterReadCatalogSql=`SELECT p.prosrc AS body,
 (p.prosecdef AND p.prokind='f' AND p.provolatile='v' AND p.prorettype='pg_catalog.jsonb'::regtype
 AND oidvectortypes(p.proargtypes)='text, text, text, text, bigint, bigint, text, text, text, text, text, text'
 AND p.proconfig=ARRAY['search_path=pg_catalog, pg_temp'] AND n.nspowner=r.oid
 AND r.rolname='hft_r1_master_reader_owner'
 AND NOT(r.rolcanlogin OR r.rolinherit OR r.rolsuper OR r.rolcreatedb OR r.rolcreaterole OR r.rolreplication OR r.rolbypassrls)
 AND NOT EXISTS(SELECT 1 FROM pg_auth_members m WHERE m.member=r.oid OR m.grantor=r.oid)
 AND (SELECT count(*) FROM pg_auth_members m WHERE m.roleid=r.oid)<=1
 AND NOT EXISTS(SELECT 1 FROM pg_auth_members m JOIN pg_roles mem ON mem.oid=m.member JOIN pg_roles g ON g.oid=m.grantor
  WHERE m.roleid=r.oid AND NOT(mem.rolname='hft_r1_retained_masters_np077_owner' AND NOT mem.rolsuper
   AND g.rolname='cloud_admin' AND g.rolsuper AND m.admin_option AND NOT m.inherit_option AND NOT m.set_option))
 AND NOT EXISTS(SELECT 1 FROM pg_roles rr WHERE rr.oid<>r.oid AND NOT rr.rolsuper
  AND (pg_has_role(rr.oid,r.oid,'SET') OR pg_has_role(rr.oid,r.oid,'USAGE')
   OR (rr.rolname<>'hft_r1_retained_masters_np077_owner' AND pg_has_role(rr.oid,r.oid,'MEMBER'))))
 AND NOT has_database_privilege(r.oid,current_database(),'CREATE')
 AND NOT EXISTS(SELECT 1 FROM pg_namespace sn WHERE sn.nspname NOT IN ('pg_catalog','information_schema','hft_master_read') AND left(sn.nspname,3)<>'pg_' AND has_schema_privilege(r.oid,sn.oid,'CREATE'))
 AND NOT EXISTS(SELECT 1 FROM aclexplode(COALESCE(p.proacl,acldefault('f',p.proowner))) a WHERE a.grantee=0 AND a.privilege_type='EXECUTE')
 AND NOT EXISTS(SELECT 1 FROM aclexplode(COALESCE(n.nspacl,acldefault('n',n.nspowner))) a WHERE a.grantee=0)
 AND NOT EXISTS(SELECT 1 FROM aclexplode(COALESCE(p.proacl,acldefault('f',p.proowner))) a WHERE a.grantee<>r.oid AND a.is_grantable)
 AND NOT EXISTS(SELECT 1 FROM aclexplode(COALESCE(n.nspacl,acldefault('n',n.nspowner))) a WHERE a.grantee<>r.oid AND a.is_grantable)
 AND NOT has_function_privilege(r.oid,'hft_employee_login.employee_login_context_v1(text,text,text,text,bigint,bigint)'::regprocedure,'EXECUTE WITH GRANT OPTION')
 AND NOT EXISTS(SELECT 1 FROM pg_namespace sn WHERE sn.nspname IN ('hft','hft_employee_login') AND has_schema_privilege(r.oid,sn.oid,'USAGE WITH GRANT OPTION'))
 AND (SELECT count(*) FROM pg_proc f WHERE f.pronamespace=n.oid)=1
 AND NOT EXISTS(SELECT 1 FROM pg_class c WHERE c.relnamespace=n.oid)
 AND (SELECT count(*) FROM pg_class c JOIN pg_namespace s ON s.oid=c.relnamespace WHERE s.nspname='hft' AND c.relname IN ('item','location','supplier') AND has_table_privilege(r.oid,c.oid,'SELECT'))=3
 AND NOT EXISTS(SELECT 1 FROM pg_class c JOIN pg_namespace s ON s.oid=c.relnamespace WHERE left(s.nspname,3)<>'pg_' AND s.nspname<>'information_schema'
 AND ((c.relkind IN ('r','p','v','m','f') AND (has_table_privilege(r.oid,c.oid,'INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER,MAINTAIN,SELECT WITH GRANT OPTION') OR (has_table_privilege(r.oid,c.oid,'SELECT') AND NOT(s.nspname='hft' AND c.relname IN ('item','location','supplier'))))) OR (c.relkind='S' AND has_sequence_privilege(r.oid,c.oid,'SELECT,USAGE,UPDATE'))))
 AND NOT EXISTS(SELECT 1 FROM pg_attribute a JOIN pg_class c ON c.oid=a.attrelid JOIN pg_namespace s ON s.oid=c.relnamespace WHERE left(s.nspname,3)<>'pg_' AND s.nspname<>'information_schema' AND c.relkind IN ('r','p','v','m','f') AND a.attnum>0 AND NOT a.attisdropped AND (has_column_privilege(r.oid,c.oid,a.attnum,'INSERT,UPDATE,REFERENCES,SELECT WITH GRANT OPTION') OR (has_column_privilege(r.oid,c.oid,a.attnum,'SELECT') AND NOT(s.nspname='hft' AND c.relname IN ('item','location','supplier')))))
 AND has_function_privilege(r.oid,'hft_employee_login.employee_login_context_v1(text,text,text,text,bigint,bigint)'::regprocedure,'EXECUTE')
 AND NOT EXISTS(SELECT 1 FROM pg_proc f JOIN pg_namespace s ON s.oid=f.pronamespace WHERE left(s.nspname,3)<>'pg_' AND s.nspname<>'information_schema' AND f.oid<>p.oid AND f.oid<>'hft_employee_login.employee_login_context_v1(text,text,text,text,bigint,bigint)'::regprocedure AND has_function_privilege(r.oid,f.oid,'EXECUTE'))
 ) AS safe,has_function_privilege(current_user,p.oid,'EXECUTE') AS executable,
 has_function_privilege(current_user,p.oid,'EXECUTE WITH GRANT OPTION') AS grantable
 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace JOIN pg_roles r ON r.oid=p.proowner
 WHERE n.nspname='hft_master_read' AND p.proname='master_list_v1'`;
export async function assertMasterReadCatalog(c:RoleSqlClient,employeeGateway:boolean){
 const rows=(await c.query<{body:string;safe:boolean;executable:boolean;grantable:boolean}>(masterReadCatalogSql)).rows;
 if(rows.length!==1||rows[0].body!==MASTER_READ_BODY||rows[0].safe!==true||
 rows[0].executable!==employeeGateway||rows[0].grantable!==false)throw Error('HF110_READ_CATALOG_DENIED');
}
