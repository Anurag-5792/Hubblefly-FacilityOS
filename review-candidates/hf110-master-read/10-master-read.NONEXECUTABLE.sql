-- Bounded read-only candidate; no installation authority. Original HF101 functions unchanged.
-- Installer must independently verify exact provider target, current baseline,
-- least privilege, temporary owner membership removal and explicit source admission.
-- Rollback: revoke the one gateway EXECUTE grant first, restore original runtime
-- source/profile. Do not drop or alter corporate data or any HF101 functions.
BEGIN;
DO $STOP_HF110$ BEGIN
 RAISE EXCEPTION 'HF110_MASTER_READ_INSTALLATION_NOT_ADMITTED';
END $STOP_HF110$;
CREATE ROLE hft_r1_master_reader_owner NOLOGIN NOINHERIT NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS;
CREATE SCHEMA hft_master_read AUTHORIZATION hft_r1_master_reader_owner;
REVOKE ALL ON SCHEMA hft_master_read FROM PUBLIC;
GRANT USAGE ON SCHEMA hft,hft_employee_login TO hft_r1_master_reader_owner;
GRANT SELECT ON hft.item,hft.location,hft.supplier TO hft_r1_master_reader_owner;
GRANT EXECUTE ON FUNCTION hft_employee_login.employee_login_context_v1(text,text,text,text,bigint,bigint) TO hft_r1_master_reader_owner;
CREATE FUNCTION hft_master_read.master_list_v1(p_entity text,p_employee text,p_subject text,p_person text,p_version bigint,p_employee_version bigint,p_site text,p_warehouse text,p_kind text,p_query text,p_after text,p_record text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER VOLATILE SET search_path=pg_catalog,pg_temp AS $master_read$
DECLARE actor jsonb; result jsonb; checked_at timestamptz;
BEGIN
 IF p_entity IS NULL OR p_site IS NULL OR p_warehouse IS NULL OR p_kind IS NULL
 OR p_query IS NULL OR p_after IS NULL OR p_record IS NULL
 OR p_kind NOT IN ('ITEM','LOCATION','SUPPLIER')
 OR length(p_query)>80 OR length(p_after)>256 OR length(p_record)>256
 OR p_query~'[[:cntrl:]]' OR p_after~'[[:cntrl:]]' OR p_record~'[[:cntrl:]]'
 OR (p_record<>'' AND (p_query<>'' OR p_after<>'')) THEN
  RAISE EXCEPTION 'HF110_READ_INPUT_DENIED' USING ERRCODE='22023';
 END IF;
 actor:=hft_employee_login.employee_login_context_v1(p_entity,p_employee,p_subject,p_person,p_version,p_employee_version);
 checked_at:=clock_timestamp();
 IF actor->>'siteId' IS DISTINCT FROM p_site OR NOT EXISTS(
 SELECT 1 FROM jsonb_array_elements(actor->'assignments') a
 CROSS JOIN LATERAL jsonb_array_elements(a->'periods') period
 WHERE a->>'employeeId'=p_employee AND a->'scope'->>'legalEntityId'=p_entity
 AND a->'scope'->>'siteId'=p_site AND a->'scope'->>'warehouseId'=p_warehouse
 AND (period->>'from')::timestamptz<=checked_at
 AND (period->>'to' IS NULL OR (period->>'to')::timestamptz>checked_at)
 AND period->'roles' @> '["OWNER_ADMIN"]'::jsonb)
 THEN RAISE EXCEPTION 'HF110_READ_SCOPE_DENIED' USING ERRCODE='42501'; END IF;
 IF p_kind='ITEM' THEN
 SELECT COALESCE(jsonb_agg(to_jsonb(x) ORDER BY x.code COLLATE "C"),'[]'::jsonb) INTO result FROM (
 SELECT item_code AS code,NULL::text AS name,uom,control_type AS tracking,NULL::text AS parent,active,version::text AS revision
 FROM hft.item WHERE legal_entity_id=p_entity
 AND (p_record='' OR item_code=p_record)
 AND (p_after='' OR item_code COLLATE "C">p_after COLLATE "C")
 AND position(lower(p_query) in lower(item_code))>0
 ORDER BY item_code COLLATE "C" LIMIT 101) x;
 ELSIF p_kind='LOCATION' THEN
 SELECT COALESCE(jsonb_agg(to_jsonb(x) ORDER BY x.code COLLATE "C"),'[]'::jsonb) INTO result FROM (
 SELECT location_id AS code,NULL::text AS name,NULL::text AS uom,NULL::text AS tracking,parent_location_id AS parent,active,version::text AS revision
 FROM hft.location WHERE legal_entity_id=p_entity AND warehouse_id=p_warehouse
 AND (p_record='' OR location_id=p_record)
 AND (p_after='' OR location_id COLLATE "C">p_after COLLATE "C")
 AND position(lower(p_query) in lower(location_id))>0
 ORDER BY location_id COLLATE "C" LIMIT 101) x;
 ELSE
 SELECT COALESCE(jsonb_agg(to_jsonb(x) ORDER BY x.code COLLATE "C"),'[]'::jsonb) INTO result FROM (
 SELECT supplier_id AS code,legal_name AS name,NULL::text AS uom,NULL::text AS tracking,NULL::text AS parent,active,version::text AS revision
 FROM hft.supplier WHERE legal_entity_id=p_entity
 AND (p_record='' OR supplier_id=p_record)
 AND (p_after='' OR supplier_id COLLATE "C">p_after COLLATE "C")
 AND (position(lower(p_query) in lower(supplier_id))>0 OR position(lower(p_query) in lower(legal_name))>0)
 ORDER BY supplier_id COLLATE "C" LIMIT 101) x;
 END IF;
 RETURN jsonb_build_object('kind',p_kind,'legalEntityId',p_entity,'siteId',p_site,'warehouseId',p_warehouse,'rows',result);
END $master_read$;
ALTER FUNCTION hft_master_read.master_list_v1(text,text,text,text,bigint,bigint,text,text,text,text,text,text) OWNER TO hft_r1_master_reader_owner;
REVOKE ALL ON FUNCTION hft_master_read.master_list_v1(text,text,text,text,bigint,bigint,text,text,text,text,text,text) FROM PUBLIC;
GRANT USAGE ON SCHEMA hft_master_read TO hft_r1_employee_login_np_login;
GRANT EXECUTE ON FUNCTION hft_master_read.master_list_v1(text,text,text,text,bigint,bigint,text,text,text,text,text,text) TO hft_r1_employee_login_np_login;
COMMIT;
