-- HF121A: count evidence only. No stock adjustment, epoch creation, approval or direct table grant.
BEGIN;
DO $STOP_HF121$ BEGIN RAISE EXCEPTION 'HF121_COUNT_INSTALLATION_NOT_ADMITTED'; END $STOP_HF121$;
DO $preflight$ BEGIN
 IF to_regnamespace('hft_stores_command') IS NOT NULL
 OR NOT EXISTS(SELECT 1 FROM pg_roles WHERE rolname='hft_r1_stores_np_login' AND NOT(rolinherit OR rolsuper OR rolcreaterole OR rolcreatedb OR rolreplication OR rolbypassrls))
 OR NOT EXISTS(SELECT 1 FROM pg_roles WHERE rolname='hft_r1_posting_owner' AND NOT(rolcanlogin OR rolinherit OR rolsuper OR rolcreaterole OR rolcreatedb OR rolreplication OR rolbypassrls))
 OR (SELECT count(*) FROM pg_auth_members WHERE member='hft_r1_stores_np_login'::regrole)<>1
 OR NOT EXISTS(SELECT 1 FROM pg_auth_members WHERE member='hft_r1_stores_np_login'::regrole AND roleid='hft_r1_app_runtime'::regrole AND NOT(admin_option OR inherit_option OR set_option))
 OR (SELECT count(*) FROM pg_proc WHERE oid IN('hft.p0_append_count_observation_v1(jsonb,jsonb)'::regprocedure,'hft.p0_reconcile_count_observation_v1(jsonb,jsonb)'::regprocedure) AND proowner='hft_r1_posting_owner'::regrole AND prosecdef AND proconfig=ARRAY['search_path=pg_catalog, pg_temp'])<>2
 THEN RAISE EXCEPTION 'HF121_COUNT_PREFLIGHT_DENIED'; END IF;
END $preflight$;
GRANT USAGE ON SCHEMA hft_employee_login TO hft_r1_posting_owner;
GRANT EXECUTE ON FUNCTION hft_employee_login.employee_login_context_v1(text,text,text,text,bigint,bigint) TO hft_r1_posting_owner;
GRANT INSERT(session_id,actor_subject,expires_at) ON hft.posting_session TO hft_r1_posting_owner;
CREATE SCHEMA hft_stores_command;
REVOKE ALL ON SCHEMA hft_stores_command FROM PUBLIC;
CREATE FUNCTION hft_stores_command.count_v1(mode text,p jsonb,proof jsonb,a jsonb,mac text) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER VOLATILE SET search_path=pg_catalog,pg_temp AS $hf121$
DECLARE
 e text:=a->>'legalEntityId'; s text:=a->>'siteId'; w text:=p->>'warehouseId';
 actor text:=a->>'subject'; emp text:=a->>'employeeId'; person text:=a->>'personId';
 ctx jsonb; sk bytea; expected bytea; given bytea; digest text; keyver integer;
 now_epoch bigint; issued bigint; expires bigint; session_exp bigint; f text;
 i integer; diff integer:=0; sess text;
BEGIN
 IF session_user<>'hft_r1_stores_np_login'
 OR NOT pg_has_role(session_user,'hft_r1_app_runtime','MEMBER')
 OR pg_has_role(session_user,'hft_r1_app_runtime','SET') OR pg_has_role(session_user,'hft_r1_app_runtime','USAGE')
 OR pg_has_role(session_user,'hft_r1_posting_owner','MEMBER')
 OR mode IS NULL OR mode NOT IN('COUNT','RECONCILE')
 OR (mode='COUNT' AND (current_setting('transaction_read_only')<>'off' OR current_setting('transaction_isolation')<>'serializable'))
 OR (mode='RECONCILE' AND (current_setting('transaction_read_only')<>'on' OR current_setting('transaction_isolation')<>'repeatable read'))
 OR NOT EXISTS(SELECT 1 FROM pg_locks WHERE locktype='advisory' AND pid=pg_backend_pid() AND database=(SELECT oid FROM pg_database WHERE datname=current_database()) AND classid=1212568624::oid AND objid=77::oid AND objsubid=2 AND granted AND pg_locks.mode='ExclusiveLock')
 THEN RAISE EXCEPTION 'HF121_READ_FENCE_DENIED' USING ERRCODE='42501'; END IF;
 IF jsonb_typeof(a) IS DISTINCT FROM 'object' OR (SELECT count(*) FROM jsonb_object_keys(a))<>9
 OR jsonb_typeof(proof) IS DISTINCT FROM 'object' OR (SELECT count(*) FROM jsonb_object_keys(proof))<>9
 OR jsonb_typeof(p) IS DISTINCT FROM 'object' OR (SELECT count(*) FROM jsonb_object_keys(p))<>20
 OR mac IS NULL OR mac!~'^[0-9a-f]{64}$'
 THEN RAISE EXCEPTION 'HF121_ENVELOPE_DENIED'; END IF;
 FOREACH f IN ARRAY ARRAY['legalEntityId','siteId','employeeId','subject','personId','loginVersion','employeeVersion','sessionId','expiresAt'] LOOP
  IF jsonb_typeof(a->f) IS DISTINCT FROM 'string' THEN RAISE EXCEPTION 'HF121_ENVELOPE_DENIED'; END IF;
 END LOOP;
 FOREACH f IN ARRAY ARRAY['proofVersion','actorSubject','sessionId','payloadSha256','issuedAt','expiresAt','nonce','keyVersion','macSha256'] LOOP
  IF jsonb_typeof(proof->f) IS DISTINCT FROM 'string' THEN RAISE EXCEPTION 'HF121_ENVELOPE_DENIED'; END IF;
 END LOOP;
 IF p->>'kind' IS DISTINCT FROM 'COUNT' OR p->>'contractVersion' IS DISTINCT FROM 'HFT-R1-STORES-P0-PREPARE-V1'
 THEN RAISE EXCEPTION 'HF121_COUNT_ONLY_DENIED'; END IF;
 PERFORM hft.p0_stores_payload_fields_v1(p);
 FOREACH f IN ARRAY ARRAY['legalEntityId','siteId','employeeId','subject','personId'] LOOP
  IF a->>f!~'^[A-Za-z0-9][A-Za-z0-9._:-]{1,127}$' THEN RAISE EXCEPTION 'HF121_ENVELOPE_DENIED'; END IF;
 END LOOP;
 IF e IS DISTINCT FROM p->>'legalEntityId' OR s IS DISTINCT FROM p->>'siteId'
 OR w!~'^[A-Z0-9][A-Z0-9._:-]{1,63}$' OR a->>'loginVersion'!~'^[1-9][0-9]{0,15}$'
 OR a->>'employeeVersion'!~'^[1-9][0-9]{0,15}$' OR a->>'sessionId'!~'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'
 OR a->>'expiresAt'!~'^[1-9][0-9]{0,11}$' OR proof->>'issuedAt'!~'^[1-9][0-9]{0,11}$' OR proof->>'expiresAt'!~'^[1-9][0-9]{0,11}$'
 OR proof->>'keyVersion'!~'^[1-9][0-9]{0,8}$' OR proof->>'nonce'!~'^[0-9a-f]{48}$' OR proof->>'macSha256'!~'^[0-9a-f]{64}$'
 OR proof->>'proofVersion'<>'HFT-R1-P0-STORES-HMAC-V1' OR proof->>'actorSubject' IS DISTINCT FROM actor
 OR proof->>'sessionId' IS DISTINCT FROM 'HF121-COUNT-'||(a->>'sessionId')
 THEN RAISE EXCEPTION 'HF121_SCOPE_DENIED' USING ERRCODE='42501'; END IF;
 digest:=hft.p0_stores_payload_sha256_v1(p);
 IF proof->>'payloadSha256' IS DISTINCT FROM digest THEN RAISE EXCEPTION 'HF121_PROOF_BINDING_DENIED'; END IF;
 now_epoch:=floor(extract(epoch FROM clock_timestamp()))::bigint;issued:=(proof->>'issuedAt')::bigint;
 expires:=(proof->>'expiresAt')::bigint;session_exp:=(a->>'expiresAt')::bigint;keyver:=(proof->>'keyVersion')::integer;
 IF issued>now_epoch+30 OR expires<=now_epoch OR expires<=issued OR expires-issued>35 OR expires>session_exp OR session_exp>now_epoch+630
 THEN RAISE EXCEPTION 'HF121_PROOF_EXPIRED'; END IF;
 SELECT key_bytes INTO sk FROM hft_secret.p0_stores_proof_key k WHERE k.key_version=keyver AND k.revoked_at IS NULL AND clock_timestamp()>=k.not_before AND clock_timestamp()<k.not_after;
 IF sk IS NULL THEN RAISE EXCEPTION 'HF121_SIGNER_DENIED'; END IF;
 expected:=hft_crypto.hmac(hft.p2_length_prefixed_v1(ARRAY[proof->>'proofVersion',actor,proof->>'sessionId',digest,proof->>'issuedAt',proof->>'expiresAt',proof->>'nonce',proof->>'keyVersion']),sk,'sha256');
 given:=decode(proof->>'macSha256','hex');
 FOR i IN 0..31 LOOP diff:=diff|(get_byte(expected,i)#get_byte(given,i)); END LOOP;
 expected:=hft_crypto.hmac(hft.p2_length_prefixed_v1(ARRAY['HFT-R1-HF121-EMPLOYEE-COUNT-V1',e,s,emp,actor,person,a->>'loginVersion',a->>'employeeVersion',a->>'sessionId',a->>'expiresAt',
 proof->>'proofVersion',actor,proof->>'sessionId',digest,proof->>'issuedAt',proof->>'expiresAt',proof->>'nonce',proof->>'keyVersion',proof->>'macSha256']),sk,'sha256');
 given:=decode(mac,'hex');
 FOR i IN 0..31 LOOP diff:=diff|(get_byte(expected,i)#get_byte(given,i)); END LOOP;
 IF diff<>0 THEN RAISE EXCEPTION 'HF121_SESSION_MAC_DENIED' USING ERRCODE='42501'; END IF;
 ctx:=hft_employee_login.employee_login_context_v1(e,emp,actor,person,(a->>'loginVersion')::bigint,(a->>'employeeVersion')::bigint);
 IF ctx->>'siteId' IS DISTINCT FROM s OR NOT EXISTS(
  SELECT 1 FROM jsonb_array_elements(ctx->'assignments') ass CROSS JOIN LATERAL jsonb_array_elements(ass->'periods') period
  WHERE ass->>'employeeId'=emp AND ass->'scope'->>'legalEntityId'=e AND ass->'scope'->>'siteId'=s AND ass->'scope'->>'warehouseId'=w
  AND (period->>'from')::timestamptz<=clock_timestamp() AND (period->>'to' IS NULL OR (period->>'to')::timestamptz>clock_timestamp())
  AND (period->'roles' ?| ARRAY['STORES_IN_CHARGE','STORES_OPERATOR','INVENTORY_AUDITOR']))
 THEN RAISE EXCEPTION 'HF121_CURRENT_COUNT_ROLE_DENIED' USING ERRCODE='42501'; END IF;
 IF NOT EXISTS(SELECT 1 FROM hft.approval_human_login l JOIN hft.approval_human h USING(legal_entity_id,person_id)
  JOIN hft.employee_person_link link USING(legal_entity_id,person_id)
  WHERE l.legal_entity_id=e AND l.actor_subject=actor AND l.person_id=person AND link.employee_id=emp
  AND h.revoked_at IS NULL AND clock_timestamp()>=h.valid_from AND clock_timestamp()<h.valid_until
  AND clock_timestamp()>=link.valid_from AND clock_timestamp()<link.valid_until
  AND NOT EXISTS(SELECT 1 FROM hft.approval_human_revocation rev WHERE rev.legal_entity_id=e AND rev.person_id=person)
  AND NOT EXISTS(SELECT 1 FROM hft.employee_person_link_revocation rev WHERE rev.legal_entity_id=e AND rev.employee_id=emp))
 OR NOT EXISTS(SELECT 1 FROM hft.actor_warehouse_grant g WHERE g.legal_entity_id=e AND g.site_id=s AND g.warehouse_id=w AND g.actor_subject=actor AND g.active)
 THEN RAISE EXCEPTION 'HF121_INDEPENDENT_PERSON_OR_SCOPE_DENIED' USING ERRCODE='42501'; END IF;
 sess:=proof->>'sessionId';
 IF mode='COUNT' THEN
  INSERT INTO hft.posting_session(session_id,actor_subject,expires_at) VALUES(sess,actor,to_timestamp(session_exp)) ON CONFLICT(session_id) DO NOTHING;
 END IF;
 IF NOT EXISTS(SELECT 1 FROM hft.posting_session ps WHERE ps.session_id=sess AND ps.actor_subject=actor AND ps.expires_at=to_timestamp(session_exp) AND ps.revoked_at IS NULL AND ps.expires_at>clock_timestamp())
 THEN RAISE EXCEPTION 'HF121_SESSION_REVOKED_OR_CONFLICT' USING ERRCODE='42501'; END IF;
 -- Only count evidence is appended; the original stock writer is not reachable.
 IF mode='COUNT' THEN RETURN hft.p0_append_count_observation_v1(p,proof); END IF;
 RETURN hft.p0_reconcile_count_observation_v1(p,proof);
END $hf121$;
GRANT CREATE ON SCHEMA hft_stores_command TO hft_r1_posting_owner;
ALTER FUNCTION hft_stores_command.count_v1(text,jsonb,jsonb,jsonb,text) OWNER TO hft_r1_posting_owner;
ALTER SCHEMA hft_stores_command OWNER TO hft_r1_posting_owner;
SET LOCAL ROLE hft_r1_posting_owner;
REVOKE ALL ON FUNCTION hft_stores_command.count_v1(text,jsonb,jsonb,jsonb,text) FROM PUBLIC,hft_r1_app_runtime;
GRANT USAGE ON SCHEMA hft_stores_command TO hft_r1_stores_np_login;
GRANT EXECUTE ON FUNCTION hft_stores_command.count_v1(text,jsonb,jsonb,jsonb,text) TO hft_r1_stores_np_login;
RESET ROLE;
COMMIT;
