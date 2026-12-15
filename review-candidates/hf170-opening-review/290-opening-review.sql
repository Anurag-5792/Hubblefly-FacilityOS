-- HF170 Isolated read-only opening count review for Singapore test. No ledger writes.
BEGIN;
SET LOCAL lock_timeout='5s';
SET LOCAL statement_timeout='20s';
DO $target$
BEGIN
 IF current_database()<>'hft_r1_retained_masters_np077' OR (SELECT oid::text FROM pg_database WHERE datname=current_database())<>'16397' OR current_setting('server_version_num')<>'180007' OR pg_is_in_recovery() OR session_user<>'hft_r1_retained_masters_np077_owner' THEN RAISE EXCEPTION 'HF170_TARGET_DENIED'; END IF;
END $target$;
SELECT pg_advisory_xact_lock(1212568624,77);
DO $permissions$ BEGIN
 IF session_user='hft_r1_retained_masters_np077_owner' THEN
  IF EXISTS(SELECT FROM pg_auth_members WHERE member=session_user::regrole AND grantor=session_user::regrole AND roleid IN('hft_r1_phase1_owner'::regrole)) THEN RAISE EXCEPTION 'HF170_ROLE_BASELINE'; END IF;
  GRANT hft_r1_phase1_owner TO hft_r1_retained_masters_np077_owner WITH SET TRUE, INHERIT FALSE, ADMIN FALSE;
 END IF;
END $permissions$;

SET LOCAL ROLE hft_r1_phase1_owner;
DO $patch$
DECLARE
 fn regprocedure:='hft_phase1.dispatch_v1(jsonb,jsonb)'::regprocedure;
 definition text;
BEGIN
 IF NOT EXISTS(SELECT FROM pg_proc WHERE oid=fn AND pg_get_userbyid(proowner)=current_user
 AND prosecdef=true AND encode(sha256(convert_to(prosrc,'UTF8')),'hex')='c3d2c63026a0ced28f656e61970c5791c30c84bd3631ce44783efb02d44a105b')
 THEN RAISE EXCEPTION 'HF170_BASELINE_DENIED'; END IF;
 CREATE TABLE hft_phase1.opening_review(
  host_entity text NOT NULL,host_site text NOT NULL,host_warehouse text NOT NULL,source_revision timestamptz NOT NULL,
  source_sha256 text NOT NULL CHECK(source_sha256~'^[0-9a-f]{64}$'),
  review_sha256 text NOT NULL CHECK(review_sha256~'^[0-9a-f]{64}$'),
  document text NOT NULL CHECK(octet_length(document) BETWEEN 2 AND 1400000),
  captured_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  PRIMARY KEY(host_entity,host_site,host_warehouse,source_revision),
  UNIQUE(host_entity,host_site,host_warehouse,source_sha256,review_sha256),
  CHECK(review_sha256=encode(sha256(convert_to(document,'UTF8')),'hex')),
  CHECK(((document::jsonb->>'schema')='OPENING_V1'
    AND jsonb_typeof(document::jsonb->'opening')='array'
    AND jsonb_typeof(document::jsonb->'movements')='array'
    AND jsonb_array_length(document::jsonb->'opening') BETWEEN 1 AND 10000) IS TRUE)
 );
 REVOKE ALL ON hft_phase1.opening_review FROM PUBLIC,hft_r1_phase1_np_login;
 CREATE TRIGGER hf170_review_immutable BEFORE UPDATE OR DELETE OR TRUNCATE ON hft_phase1.opening_review
  FOR EACH STATEMENT EXECUTE FUNCTION hft_phase1.deny_audit_change_v1();
 ALTER TABLE hft_phase1.opening_review ENABLE ALWAYS TRIGGER hf170_review_immutable;
 IF has_any_column_privilege('hft_r1_phase1_np_login','hft_phase1.opening_review','SELECT,INSERT,UPDATE,REFERENCES')
 THEN RAISE EXCEPTION 'HF170_ACCESS_DENIED'; END IF;
 CREATE TABLE hft_phase1.item_spec_revision(
  legal_entity_id text NOT NULL,item_code text NOT NULL,item_version bigint NOT NULL CHECK(item_version>0),
  request_id uuid UNIQUE REFERENCES hft_phase1.operation(request_id),catalogue_description text,
  spec jsonb NOT NULL CHECK(jsonb_typeof(spec)='object' AND spec ?& ARRAY['componentType','properties','make','model','partNumber','dimensions','ratings']
     AND jsonb_typeof(spec->'dimensions')='array' AND jsonb_typeof(spec->'ratings')='array'),
  component_type text GENERATED ALWAYS AS (spec->>'componentType') STORED,
  make text GENERATED ALWAYS AS (spec->>'make') STORED,
  model text GENERATED ALWAYS AS (spec->>'model') STORED,
  part_number text GENERATED ALWAYS AS (spec->>'partNumber') STORED,
  recorded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  PRIMARY KEY(legal_entity_id,item_code,item_version),
  CHECK((request_id IS NULL)=(catalogue_description IS NOT NULL))
 );
 REVOKE ALL ON hft_phase1.item_spec_revision FROM PUBLIC,hft_r1_phase1_np_login;
 CREATE TRIGGER hf170_spec_immutable BEFORE UPDATE OR DELETE OR TRUNCATE ON hft_phase1.item_spec_revision
  FOR EACH STATEMENT EXECUTE FUNCTION hft_phase1.deny_audit_change_v1();
 ALTER TABLE hft_phase1.item_spec_revision ENABLE ALWAYS TRIGGER hf170_spec_immutable;
 definition:=pg_get_functiondef(fn);
 definition:=replace(definition,$old$'SOURCE_RECONCILIATION','INVENTORY_REGISTER'$old$,$new$'SOURCE_RECONCILIATION','INVENTORY_REGISTER','OPENING_REVIEW'$new$);
 definition:=replace(definition,$old$ IF action='INVENTORY_REGISTER' THEN$old$,$new$ IF action='OPENING_REVIEW' THEN
  IF (SELECT count(*) FROM jsonb_object_keys(p))<>4 THEN RAISE EXCEPTION 'HF132_INPUT_DENIED'; END IF;
  SELECT jsonb_build_object('state','OPENING_REVIEW_VERIFIED','scope',jsonb_build_array(v.host_entity,v.host_site,v.host_warehouse),
    'revision',v.source_revision,'workbookHash',v.source_sha256,'reviewHash',v.review_sha256,'document',v.document)
    INTO result FROM hft_phase1.opening_review v
   WHERE (v.host_entity,v.host_site,v.host_warehouse)=(he,hs,hw) ORDER BY v.source_revision DESC LIMIT 1;
  IF NOT FOUND THEN RETURN jsonb_build_object('state','OPENING_REVIEW_EMPTY'); END IF;
  RETURN result;
 END IF;
 IF action='INVENTORY_REGISTER' THEN$new$);
 definition:=replace(definition,$old$prior_contact jsonb;$old$,$new$prior_contact jsonb; current_spec jsonb; prior_spec jsonb;$new$);
 definition:=replace(definition,$old$ ELSIF kind='ITEM' AND action IN('CREATE','EDIT') THEN$old$,$new$ ELSIF kind='ITEM' AND action IN('CREATE','EDIT') THEN
  SELECT sr.spec INTO prior_spec FROM hft_phase1.item_spec_revision sr WHERE sr.legal_entity_id=he AND sr.item_code=code ORDER BY sr.item_version DESC LIMIT 1;
  current_spec:=prior_spec;
  IF p ? 'specification' THEN
   IF jsonb_typeof(p->'specification') IS DISTINCT FROM 'string' OR octet_length(p->>'specification')>4600 THEN RAISE EXCEPTION 'HF170_SPEC_DENIED'; END IF;
   current_spec:=(p->>'specification')::jsonb;
   IF jsonb_typeof(current_spec) IS DISTINCT FROM 'object' OR (SELECT count(*) FROM jsonb_object_keys(current_spec))<>7
      OR NOT(current_spec ?& ARRAY['componentType','properties','make','model','partNumber','dimensions','ratings']) THEN RAISE EXCEPTION 'HF170_SPEC_DENIED'; END IF;
   FOREACH f IN ARRAY ARRAY['make','model','partNumber','componentType'] LOOP
    IF jsonb_typeof(current_spec->f)<>'string' OR length(current_spec->>f)>(CASE WHEN f='make' THEN 100 WHEN f='componentType' THEN 60 ELSE 120 END)
       OR current_spec->>f<>btrim(current_spec->>f) OR current_spec->>f~'[[:cntrl:]]' THEN RAISE EXCEPTION 'HF170_SPEC_DENIED'; END IF;
   END LOOP;
   IF jsonb_typeof(current_spec->'properties')<>'array' OR jsonb_array_length(current_spec->'properties')>16 OR EXISTS(
    SELECT FROM jsonb_array_elements(current_spec->'properties') j(val)
    WHERE jsonb_typeof(val)<>'object' OR (SELECT count(*) FROM jsonb_object_keys(val))<>2
      OR NOT(val ?& ARRAY['parameter','value']) OR jsonb_typeof(val->'parameter')<>'string' OR jsonb_typeof(val->'value')<>'string'
      OR length(btrim(val->>'parameter')) NOT BETWEEN 1 AND 48 OR val->>'parameter'~'[[:cntrl:]|=]'
      OR length(btrim(val->>'value')) NOT BETWEEN 1 AND 120 OR val->>'value'~'[[:cntrl:]|]'
   ) OR EXISTS(SELECT FROM jsonb_array_elements(current_spec->'properties') j(val)
     GROUP BY lower(regexp_replace(btrim(val->>'parameter'),' +',' ','g')) HAVING count(*)>1)
   THEN RAISE EXCEPTION 'HF170_SPEC_DENIED'; END IF;
   FOREACH f IN ARRAY ARRAY['dimensions','ratings'] LOOP
    IF jsonb_typeof(current_spec->f)<>'array' OR jsonb_array_length(current_spec->f)>16 OR EXISTS(
     SELECT FROM jsonb_array_elements(current_spec->f) j(val)
     WHERE jsonb_typeof(val)<>'object' OR (SELECT count(*) FROM jsonb_object_keys(val))<>3
        OR NOT(val ?& ARRAY['parameter','value','unit']) OR jsonb_typeof(val->'parameter')<>'string'
        OR jsonb_typeof(val->'value')<>'string' OR jsonb_typeof(val->'unit')<>'string'
        OR length(btrim(val->>'parameter')) NOT BETWEEN 1 AND 48 OR val->>'parameter'~'[[:cntrl:]|=]'
        OR length(val->>'value')>40 OR val->>'value'!~'^[-+]?[0-9]+([.][0-9]+)?( *- *[-+]?[0-9]+([.][0-9]+)?)?$'
        OR length(val->>'unit') NOT BETWEEN 1 AND 16 OR val->>'unit'~'[[:space:][:cntrl:]|=]'
    ) OR EXISTS(SELECT FROM jsonb_array_elements(current_spec->f) j(val)
      GROUP BY lower(regexp_replace(btrim(val->>'parameter'),' +',' ','g')) HAVING count(*)>1)
    THEN RAISE EXCEPTION 'HF170_SPEC_DENIED'; END IF;
   END LOOP;
   IF lower(current_spec->>'componentType')='battery' AND EXISTS(
    SELECT FROM jsonb_array_elements(current_spec->'ratings') j(val)
    CROSS JOIN LATERAL (SELECT lower(regexp_replace(btrim(val->>'parameter'),' +',' ','g')) AS param) key
    WHERE key.param IN ('nominal voltage','capacity','continuous c-rating','burst c-rating') AND
     (CASE WHEN val->>'value'~'^[0-9]+([.][0-9]+)?$' THEN (val->>'value')::numeric<=0 ELSE true END
      OR CASE key.param WHEN 'capacity' THEN val->>'unit' NOT IN ('mAh','Ah') WHEN 'nominal voltage' THEN val->>'unit'<>'V' ELSE val->>'unit'<>'C' END)
   ) THEN RAISE EXCEPTION 'HF170_SPEC_DENIED'; END IF;
  END IF;$new$);
 definition:=replace(definition,$old$ ELSIF kind='SUPPLIER' AND action IN('CREATE','EDIT') THEN$old$,$new$  IF before_row IS NOT NULL THEN before_row:=before_row||jsonb_build_object('specification',prior_spec); END IF;
  after_row:=after_row||jsonb_build_object('specification',current_spec);
 ELSIF kind='SUPPLIER' AND action IN('CREATE','EDIT') THEN$new$);
 definition:=replace(definition,$old$ IF kind='SUPPLIER' AND action IN('CREATE','EDIT') THEN
  INSERT INTO$old$,$new$ IF kind='ITEM' AND action IN('CREATE','EDIT') AND current_spec IS DISTINCT FROM prior_spec THEN
  INSERT INTO hft_phase1.item_spec_revision(legal_entity_id,item_code,item_version,request_id,spec)
   VALUES (he,code,(after_row->>'version')::bigint,rid,current_spec);
 END IF;
 IF kind='SUPPLIER' AND action IN('CREATE','EDIT') THEN
  INSERT INTO$new$);
 definition:=replace(definition,$old$SELECT i.*,coalesce(g.item_groups,ARRAY[]::text[]) item_groups FROM hft.item i LEFT JOIN source_groups g ON g.code=i.item_code WHERE i.legal_entity_id=he$old$,$new$SELECT i.*,coalesce(g.item_groups,ARRAY[]::text[]) item_groups,sp.spec AS specification,
     concat_ws(' ',i.item_code,i.description,sp.make,sp.model,sp.part_number,sp.spec->>'componentType',
       (SELECT string_agg(concat_ws(' ',val->>'parameter',val->>'value',val->>'unit'),' ')
        FROM jsonb_array_elements((sp.spec->'dimensions')||(sp.spec->'ratings')||(sp.spec->'properties')) j(val))) AS search_text
    FROM hft.item i LEFT JOIN source_groups g ON g.code=i.item_code
    LEFT JOIN LATERAL (SELECT sr.spec,sr.make,sr.model,sr.part_number FROM hft_phase1.item_spec_revision sr
      WHERE sr.legal_entity_id=i.legal_entity_id AND sr.item_code=i.item_code AND sr.item_version<=i.version
      ORDER BY sr.item_version DESC LIMIT 1) sp ON true WHERE i.legal_entity_id=he$new$);
 definition:=replace(definition,$old$i.item_groups AS "itemGroups",$old$,$new$i.item_groups AS "itemGroups",i.specification,$new$);
 definition:=replace(definition,$old$(position(lower(p->>'query') IN lower(i.item_code))>0 OR position(lower(p->>'query') IN lower(coalesce(i.description,'')))>0)$old$,$new$(p->>'query'='' OR lower(i.item_code)=lower(p->>'query') OR
     (p->>'query' !~ '[[:alnum:]]' AND (position(lower(p->>'query') IN lower(i.item_code))>0 OR position(lower(p->>'query') IN lower(coalesce(i.description,'')))>0)) OR
     (p->>'query' ~ '[[:alnum:]]' AND NOT EXISTS (
       SELECT 1 FROM regexp_split_to_table(regexp_replace(regexp_replace(regexp_replace(regexp_replace(regexp_replace(regexp_replace(regexp_replace(regexp_replace(regexp_replace(lower(p->>'query'),'[^[:alnum:].]+',' ','g'),'\mt +motor\M','tmotor','g'),'\mli +ion\M','liion','g'),'\mli +po\M','lipo','g'),'\mbatteries\M','battery','g'),'([0-9]) +(a|v|w|c|s|kw|ma|mv|mm|cm|m|kg|g|kv|ah|mah|mm2|hz|khz|rpm|amps?|amperes?|amphere|ampher|volts?|watts?)\M','\1\2','g'),'([0-9])(amps?|amperes?|amphere|ampher)\M','\1a','g'),'([0-9])volts?\M','\1v','g'),'([0-9])watts?\M','\1w','g'),' +') terms(token)
       CROSS JOIN LATERAL (SELECT regexp_replace(regexp_replace(regexp_replace(regexp_replace(regexp_replace(regexp_replace(regexp_replace(regexp_replace(regexp_replace(lower(i.search_text),'[^[:alnum:].]+',' ','g'),'\mt +motor\M','tmotor','g'),'\mli +ion\M','liion','g'),'\mli +po\M','lipo','g'),'\mbatteries\M','battery','g'),'([0-9]) +(a|v|w|c|s|kw|ma|mv|mm|cm|m|kg|g|kv|ah|mah|mm2|hz|khz|rpm|amps?|amperes?|amphere|ampher|volts?|watts?)\M','\1\2','g'),'([0-9])(amps?|amperes?|amphere|ampher)\M','\1a','g'),'([0-9])volts?\M','\1v','g'),'([0-9])watts?\M','\1w','g') AS hay OFFSET 0) normal
       WHERE token<>'' AND CASE WHEN token ~ '^[0-9]+([.][0-9]+)?[a-z]+[0-9]*$'
        THEN position(' '||token||' ' IN ' '||normal.hay||' ')=0
        ELSE position(token IN normal.hay)=0 END)))$new$);
 EXECUTE definition;
 IF NOT EXISTS(SELECT FROM pg_proc WHERE oid=fn AND pg_get_userbyid(proowner)=current_user
 AND prosecdef=true AND encode(sha256(convert_to(prosrc,'UTF8')),'hex')='767c4a2773c7c7e9a462d0c3009747de75ba24988d6088712a2063f5ac88a0fe')
 THEN RAISE EXCEPTION 'HF170_READBACK_DENIED'; END IF;
END $patch$;
RESET ROLE;
DO $cleanup$ BEGIN
 IF session_user='hft_r1_retained_masters_np077_owner' THEN
  REVOKE hft_r1_phase1_owner FROM hft_r1_retained_masters_np077_owner GRANTED BY CURRENT_USER;
  IF pg_has_role(session_user,'hft_r1_phase1_owner','SET') THEN RAISE EXCEPTION 'HF170_ROLE_RESTORE'; END IF;
 END IF;
END $cleanup$;
COMMIT;
