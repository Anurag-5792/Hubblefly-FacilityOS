-- Exact additive read-only ledger bridge. No stock writer or approval authority.
BEGIN;
DO $STOP_HF120$ BEGIN RAISE EXCEPTION 'HF120_READ_INSTALLATION_NOT_ADMITTED'; END $STOP_HF120$;
DO $preflight$ BEGIN
 IF NOT EXISTS(SELECT 1 FROM pg_roles WHERE rolname='hft_r1_stores_read_np_login' AND NOT(rolinherit OR rolsuper OR rolcreatedb OR rolcreaterole OR rolreplication OR rolbypassrls))
 OR NOT EXISTS(SELECT 1 FROM pg_roles WHERE rolname='hft_r1_posting_owner' AND NOT(rolcanlogin OR rolinherit OR rolsuper OR rolcreatedb OR rolcreaterole OR rolreplication OR rolbypassrls))
 OR to_regnamespace('hft_stores_employee') IS NOT NULL
 THEN RAISE EXCEPTION 'HF120_READ_ROLE_PREFLIGHT_DENIED'; END IF;
END $preflight$;
GRANT USAGE ON SCHEMA hft_employee_login TO hft_r1_posting_owner;
GRANT EXECUTE ON FUNCTION hft_employee_login.employee_login_context_v1(text,text,text,text,bigint,bigint) TO hft_r1_posting_owner;
GRANT INSERT(session_id,actor_subject,expires_at) ON hft.posting_session TO hft_r1_posting_owner;
CREATE SCHEMA hft_stores_employee;
REVOKE ALL ON SCHEMA hft_stores_employee FROM PUBLIC;
CREATE FUNCTION hft_stores_employee.read_v1(mode text,p jsonb,proof jsonb,a jsonb,mac text) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER VOLATILE SET search_path=pg_catalog,pg_temp AS $hf120$
DECLARE
 e text:=a->>'legalEntityId'; s text:=a->>'siteId'; w text:=p->>'warehouseId';
 actor text:=a->>'subject'; emp text:=a->>'employeeId'; person text:=a->>'personId';
 ctx jsonb; sk bytea; expected bytea; given bytea; digest text; keyver integer;
 now_epoch bigint; issued bigint; expires bigint; session_exp bigint; f text;
 i integer; diff integer:=0; sess text; result jsonb; enriched jsonb; n bigint;
BEGIN
 IF session_user<>'hft_r1_stores_read_np_login'
 OR pg_has_role(session_user,'hft_r1_app_runtime','MEMBER')
 OR pg_has_role(session_user,'hft_r1_posting_owner','MEMBER')
 OR mode NOT IN('OPEN_READ','READ')
 OR (mode='OPEN_READ' AND (current_setting('transaction_read_only')<>'off' OR current_setting('transaction_isolation')<>'serializable'))
 OR (mode='READ' AND (current_setting('transaction_read_only')<>'on' OR current_setting('transaction_isolation')<>'repeatable read'))
 OR NOT EXISTS(SELECT 1 FROM pg_locks WHERE locktype='advisory' AND pid=pg_backend_pid() AND database=(SELECT oid FROM pg_database WHERE datname=current_database()) AND classid=1212568624::oid AND objid=77::oid AND objsubid=2 AND granted AND pg_locks.mode='ExclusiveLock')
 THEN RAISE EXCEPTION 'HF120_READ_FENCE_DENIED' USING ERRCODE='42501'; END IF;
 IF jsonb_typeof(a) IS DISTINCT FROM 'object' OR (SELECT count(*) FROM jsonb_object_keys(a))<>9
 OR jsonb_typeof(proof) IS DISTINCT FROM 'object' OR (SELECT count(*) FROM jsonb_object_keys(proof))<>9
 OR jsonb_typeof(p) IS DISTINCT FROM 'object' OR (SELECT count(*) FROM jsonb_object_keys(p))<>11
 OR mac IS NULL OR mac!~'^[0-9a-f]{64}$'
 THEN RAISE EXCEPTION 'HF120_ENVELOPE_DENIED'; END IF;
 FOREACH f IN ARRAY ARRAY['legalEntityId','siteId','employeeId','subject','personId','loginVersion','employeeVersion','sessionId','expiresAt'] LOOP
  IF jsonb_typeof(a->f) IS DISTINCT FROM 'string' THEN RAISE EXCEPTION 'HF120_ENVELOPE_DENIED'; END IF;
 END LOOP;
 FOREACH f IN ARRAY ARRAY['proofVersion','actorSubject','sessionId','payloadSha256','issuedAt','expiresAt','nonce','keyVersion','macSha256'] LOOP
  IF jsonb_typeof(proof->f) IS DISTINCT FROM 'string' THEN RAISE EXCEPTION 'HF120_ENVELOPE_DENIED'; END IF;
 END LOOP;
 FOREACH f IN ARRAY ARRAY['contractVersion','intent','legalEntityId','siteId','warehouseId','itemCode','productVersion','leafLocationId','employeeId','cursor'] LOOP
  IF jsonb_typeof(p->f) IS DISTINCT FROM 'string' THEN RAISE EXCEPTION 'HF120_QUERY_DENIED'; END IF;
 END LOOP;
 IF jsonb_typeof(p->'limit') IS DISTINCT FROM 'number' OR p->>'limit'!~'^[1-9][0-9]{0,2}$' OR (p->>'limit')::integer>100
 OR p->>'contractVersion'<>'HFT-R1-P0-READ-V1' OR p->>'intent' NOT IN('BALANCES','MOVEMENTS','CUSTODY')
 OR p->>'cursor'<>'' OR (p->>'intent'='CUSTODY' AND p->>'employeeId'='')
 THEN RAISE EXCEPTION 'HF120_QUERY_DENIED'; END IF;
 FOREACH f IN ARRAY ARRAY['legalEntityId','siteId','employeeId','subject','personId'] LOOP
  IF a->>f!~'^[A-Za-z0-9][A-Za-z0-9._:-]{1,127}$' THEN RAISE EXCEPTION 'HF120_ENVELOPE_DENIED'; END IF;
 END LOOP;
 IF e IS DISTINCT FROM p->>'legalEntityId' OR s IS DISTINCT FROM p->>'siteId'
 OR w!~'^[A-Z0-9][A-Z0-9._:-]{1,63}$' OR a->>'loginVersion'!~'^[1-9][0-9]{0,15}$'
 OR a->>'employeeVersion'!~'^[1-9][0-9]{0,15}$' OR a->>'sessionId'!~'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'
 OR a->>'expiresAt'!~'^[1-9][0-9]{0,11}$' OR proof->>'issuedAt'!~'^[1-9][0-9]{0,11}$' OR proof->>'expiresAt'!~'^[1-9][0-9]{0,11}$'
 OR proof->>'keyVersion'!~'^[1-9][0-9]{0,8}$' OR proof->>'nonce'!~'^[0-9a-f]{48}$' OR proof->>'macSha256'!~'^[0-9a-f]{64}$'
 OR proof->>'proofVersion'<>'HFT-R1-P0-STORES-READ-HMAC-V1' OR proof->>'actorSubject' IS DISTINCT FROM actor
 OR proof->>'sessionId' IS DISTINCT FROM 'HF120-STORES-'||(a->>'sessionId')
 THEN RAISE EXCEPTION 'HF120_SCOPE_DENIED' USING ERRCODE='42501'; END IF;
 digest:=encode(hft_crypto.digest(hft.p2_length_prefixed_v1(ARRAY[p->>'contractVersion',p->>'intent',e,s,w,p->>'itemCode',p->>'productVersion',p->>'leafLocationId',p->>'employeeId',p->>'cursor',p->>'limit']),'sha256'),'hex');
 IF proof->>'payloadSha256' IS DISTINCT FROM digest THEN RAISE EXCEPTION 'HF120_PROOF_BINDING_DENIED'; END IF;
 now_epoch:=floor(extract(epoch FROM clock_timestamp()))::bigint;issued:=(proof->>'issuedAt')::bigint;
 expires:=(proof->>'expiresAt')::bigint;session_exp:=(a->>'expiresAt')::bigint;keyver:=(proof->>'keyVersion')::integer;
 IF issued>now_epoch+30 OR expires<=now_epoch OR expires<=issued OR expires-issued>35 OR expires>session_exp OR session_exp>now_epoch+630
 THEN RAISE EXCEPTION 'HF120_PROOF_EXPIRED'; END IF;
 SELECT key_bytes INTO sk FROM hft_secret.p0_stores_proof_key k WHERE k.key_version=keyver AND k.revoked_at IS NULL AND clock_timestamp()>=k.not_before AND clock_timestamp()<k.not_after;
 IF sk IS NULL THEN RAISE EXCEPTION 'HF120_SIGNER_DENIED'; END IF;
 expected:=hft_crypto.hmac(hft.p2_length_prefixed_v1(ARRAY[proof->>'proofVersion',actor,proof->>'sessionId',digest,proof->>'issuedAt',proof->>'expiresAt',proof->>'nonce',proof->>'keyVersion']),sk,'sha256');
 given:=decode(proof->>'macSha256','hex');
 FOR i IN 0..31 LOOP diff:=diff|(get_byte(expected,i)#get_byte(given,i)); END LOOP;
 expected:=hft_crypto.hmac(hft.p2_length_prefixed_v1(ARRAY['HFT-R1-HF120-EMPLOYEE-STOCK-READ-V1',e,s,emp,actor,person,a->>'loginVersion',a->>'employeeVersion',a->>'sessionId',a->>'expiresAt',
 proof->>'proofVersion',actor,proof->>'sessionId',digest,proof->>'issuedAt',proof->>'expiresAt',proof->>'nonce',proof->>'keyVersion',proof->>'macSha256']),sk,'sha256');
 given:=decode(mac,'hex');
 FOR i IN 0..31 LOOP diff:=diff|(get_byte(expected,i)#get_byte(given,i)); END LOOP;
 IF diff<>0 THEN RAISE EXCEPTION 'HF120_SESSION_MAC_DENIED' USING ERRCODE='42501'; END IF;
 ctx:=hft_employee_login.employee_login_context_v1(e,emp,actor,person,(a->>'loginVersion')::bigint,(a->>'employeeVersion')::bigint);
 IF ctx->>'siteId' IS DISTINCT FROM s OR NOT EXISTS(
  SELECT 1 FROM jsonb_array_elements(ctx->'assignments') ass CROSS JOIN LATERAL jsonb_array_elements(ass->'periods') period
  WHERE ass->>'employeeId'=emp AND ass->'scope'->>'legalEntityId'=e AND ass->'scope'->>'siteId'=s AND ass->'scope'->>'warehouseId'=w
  AND (period->>'from')::timestamptz<=clock_timestamp() AND (period->>'to' IS NULL OR (period->>'to')::timestamptz>clock_timestamp())
  AND (period->'roles' ?| ARRAY['STORES_IN_CHARGE','STORES_OPERATOR','STORES_CHECKER','QC_INSPECTOR','PROCUREMENT','INVENTORY_AUDITOR','VIEWER']))
 THEN RAISE EXCEPTION 'HF120_CURRENT_STOCK_READ_ROLE_DENIED' USING ERRCODE='42501'; END IF;
 IF NOT EXISTS(SELECT 1 FROM hft.approval_human_login l JOIN hft.approval_human h USING(legal_entity_id,person_id)
  JOIN hft.employee_person_link link USING(legal_entity_id,person_id)
  WHERE l.legal_entity_id=e AND l.actor_subject=actor AND l.person_id=person AND link.employee_id=emp
  AND h.revoked_at IS NULL AND clock_timestamp()>=h.valid_from AND clock_timestamp()<h.valid_until
  AND clock_timestamp()>=link.valid_from AND clock_timestamp()<link.valid_until
  AND NOT EXISTS(SELECT 1 FROM hft.approval_human_revocation rev WHERE rev.legal_entity_id=e AND rev.person_id=person)
  AND NOT EXISTS(SELECT 1 FROM hft.employee_person_link_revocation rev WHERE rev.legal_entity_id=e AND rev.employee_id=emp))
 OR NOT EXISTS(SELECT 1 FROM hft.actor_warehouse_grant g WHERE g.legal_entity_id=e AND g.site_id=s AND g.warehouse_id=w AND g.actor_subject=actor AND g.active)
 THEN RAISE EXCEPTION 'HF120_INDEPENDENT_PERSON_OR_SCOPE_DENIED' USING ERRCODE='42501'; END IF;
 sess:=proof->>'sessionId';
 IF mode='OPEN_READ' THEN
  INSERT INTO hft.posting_session(session_id,actor_subject,expires_at) VALUES(sess,actor,to_timestamp(session_exp)) ON CONFLICT(session_id) DO NOTHING;
 END IF;
 IF NOT EXISTS(SELECT 1 FROM hft.posting_session ps WHERE ps.session_id=sess AND ps.actor_subject=actor AND ps.expires_at=to_timestamp(session_exp) AND ps.revoked_at IS NULL AND ps.expires_at>clock_timestamp())
 THEN RAISE EXCEPTION 'HF120_SESSION_REVOKED_OR_CONFLICT' USING ERRCODE='42501'; END IF;
 IF mode='OPEN_READ' THEN RETURN jsonb_build_object('state','SESSION_ADMITTED'); END IF;
 result:=hft.ops_a2_read_authoritative_v2(p,proof);
 SELECT coalesce(jsonb_agg(row_value||jsonb_build_object('uom',item.uom) ORDER BY ord),'[]'::jsonb),count(*)
 INTO enriched,n FROM jsonb_array_elements(result->'rows') WITH ORDINALITY AS x(row_value,ord)
 JOIN hft.item item ON item.legal_entity_id=e AND item.item_code=row_value->>'itemCode'
 WHERE row_value->>'legalEntityId'=e AND row_value->>'siteId'=s AND row_value->>'warehouseId'=w;
 IF n<>jsonb_array_length(result->'rows') THEN RAISE EXCEPTION 'HF120_LITERAL_UOM_READBACK_DENIED'; END IF;
 RETURN jsonb_set(result,'{rows}',enriched);
END $hf120$;
GRANT CREATE ON SCHEMA hft_stores_employee TO hft_r1_posting_owner;
ALTER FUNCTION hft_stores_employee.read_v1(text,jsonb,jsonb,jsonb,text) OWNER TO hft_r1_posting_owner;
ALTER SCHEMA hft_stores_employee OWNER TO hft_r1_posting_owner;
SET LOCAL ROLE hft_r1_posting_owner;
REVOKE ALL ON FUNCTION hft_stores_employee.read_v1(text,jsonb,jsonb,jsonb,text) FROM PUBLIC,hft_r1_app_runtime;
GRANT USAGE ON SCHEMA hft_stores_employee TO hft_r1_stores_read_np_login;
GRANT EXECUTE ON FUNCTION hft_stores_employee.read_v1(text,jsonb,jsonb,jsonb,text) TO hft_r1_stores_read_np_login;
RESET ROLE;
COMMIT;
