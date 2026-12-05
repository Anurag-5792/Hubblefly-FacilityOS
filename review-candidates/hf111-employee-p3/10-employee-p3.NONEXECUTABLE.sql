-- HF111 canonical Employee P3 bridge. Guarded source only; no retained installation.
-- Pre-provision exact restricted gateway and NOLOGIN owner independently.
-- No new identity, P3 approval, credential, stock or scope authority.
BEGIN;
DO $STOP_HF111$ BEGIN RAISE EXCEPTION 'HF111_EMPLOYEE_P3_INSTALLATION_NOT_ADMITTED'; END $STOP_HF111$;
CREATE SCHEMA hft_p3_employee AUTHORIZATION hft_r1_p3_employee_bridge_owner;
REVOKE ALL ON SCHEMA hft_p3_employee FROM PUBLIC;
CREATE TABLE hft_p3_employee.binding_event(
 request_id uuid PRIMARY KEY,legal_entity_id text NOT NULL,employee_id text NOT NULL,employee_version bigint NOT NULL,
 person_id text NOT NULL,subject text NOT NULL,actor_subject text NOT NULL,actor_person_id text NOT NULL,
 source_evidence_sha256 text NOT NULL CHECK(source_evidence_sha256~'^[0-9a-f]{64}$'),
 request_sha256 text NOT NULL CHECK(request_sha256~'^[0-9a-f]{64}$'),reason text NOT NULL,recorded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 UNIQUE(legal_entity_id,employee_id));
ALTER TABLE hft_p3_employee.binding_event OWNER TO hft_r1_p3_employee_bridge_owner;
REVOKE ALL ON hft_p3_employee.binding_event FROM PUBLIC;
CREATE FUNCTION hft_p3_employee.deny_binding_event_change_v1() RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $audit$
BEGIN RAISE EXCEPTION 'HF111_BINDING_AUDIT_IMMUTABLE'; END $audit$;
ALTER FUNCTION hft_p3_employee.deny_binding_event_change_v1() OWNER TO hft_r1_p3_employee_bridge_owner;
REVOKE ALL ON FUNCTION hft_p3_employee.deny_binding_event_change_v1() FROM PUBLIC;
CREATE TRIGGER immutable_binding_event BEFORE UPDATE OR DELETE OR TRUNCATE ON hft_p3_employee.binding_event FOR EACH STATEMENT EXECUTE FUNCTION hft_p3_employee.deny_binding_event_change_v1();
ALTER TABLE hft_p3_employee.binding_event ENABLE ALWAYS TRIGGER immutable_binding_event;
CREATE FUNCTION hft_p3_employee.execute_v1(mode text,p jsonb,proof jsonb,a jsonb,mac text) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER VOLATILE SET search_path=pg_catalog,pg_temp AS $bridge$
DECLARE
 action text:=CASE WHEN mode='OPEN_READ' THEN 'READ' ELSE mode END;
 e text:=a->>'legalEntityId';s text:=a->>'siteId';w text:=p->>'warehouseId';
 actor text:=a->>'subject';employee text:=a->>'employeeId';person text:=a->>'personId';
 sk bytea;expected bytea;given bytea;digest text;protocol text;field text;
 issued bigint;expires bigint;session_exp bigint;now_epoch bigint;keyver integer;i integer;diff integer:=0;
 ctx jsonb;required_perm text;session_key text;target hft.employee%ROWTYPE;mapping record;n integer;
BEGIN
 IF session_user<>'hft_r1_p3_employee_np_login' OR NOT pg_has_role(session_user,'hft_r1_p3_master_runtime','MEMBER')
 OR pg_has_role(session_user,'hft_r1_p3_master_runtime','SET') OR pg_has_role(session_user,'hft_r1_p3_master_runtime','USAGE')
 OR mode NOT IN('READ','OPEN_READ','SUBMIT','DECIDE','BIND')
 OR (mode='READ' AND (current_setting('transaction_read_only')<>'on' OR current_setting('transaction_isolation')<>'repeatable read'))
 OR (mode<>'READ' AND (current_setting('transaction_read_only')<>'off' OR current_setting('transaction_isolation')<>'serializable'))
 OR NOT EXISTS(SELECT 1 FROM pg_locks WHERE locktype='advisory' AND pid=pg_backend_pid() AND database=(SELECT oid FROM pg_database WHERE datname=current_database())
  AND classid=1212568624::oid AND objid=77::oid AND objsubid=2 AND granted AND (CASE WHEN execute_v1.mode='READ' THEN pg_locks.mode IN('ShareLock','ExclusiveLock') ELSE pg_locks.mode='ExclusiveLock' END))
 THEN RAISE EXCEPTION 'HF111_RUNTIME_FENCE_DENIED' USING ERRCODE='42501'; END IF;
 IF jsonb_typeof(a) IS DISTINCT FROM 'object' OR (SELECT count(*) FROM jsonb_object_keys(a))<>9
 OR jsonb_typeof(proof) IS DISTINCT FROM 'object' OR (SELECT count(*) FROM jsonb_object_keys(proof))<>9
 OR jsonb_typeof(p) IS DISTINCT FROM 'object' OR mac IS NULL OR mac!~'^[0-9a-f]{64}$'
 THEN RAISE EXCEPTION 'HF111_ENVELOPE_DENIED'; END IF;
 FOREACH field IN ARRAY ARRAY['legalEntityId','siteId','employeeId','subject','personId','loginVersion','employeeVersion','sessionId','expiresAt'] LOOP
  IF jsonb_typeof(a->field) IS DISTINCT FROM 'string' THEN RAISE EXCEPTION 'HF111_ENVELOPE_DENIED'; END IF;
 END LOOP;
 FOREACH field IN ARRAY ARRAY['proofVersion','actorSubject','sessionId','payloadSha256','issuedAt','expiresAt','nonce','keyVersion','macSha256'] LOOP
  IF jsonb_typeof(proof->field) IS DISTINCT FROM 'string' THEN RAISE EXCEPTION 'HF111_ENVELOPE_DENIED'; END IF;
 END LOOP;
 FOREACH field IN ARRAY ARRAY['legalEntityId','siteId','employeeId','subject','personId'] LOOP
  IF a->>field!~'^[A-Za-z0-9][A-Za-z0-9._:-]{1,127}$' THEN RAISE EXCEPTION 'HF111_ENVELOPE_DENIED'; END IF;
 END LOOP;
 IF e IS DISTINCT FROM p->>'legalEntityId' OR s IS DISTINCT FROM p->>'siteId' OR w IS NULL
 OR a->>'loginVersion'!~'^[1-9][0-9]{0,15}$' OR a->>'employeeVersion'!~'^[1-9][0-9]{0,15}$'
 OR a->>'sessionId'!~'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'
 OR a->>'expiresAt'!~'^[1-9][0-9]{0,11}$' OR proof->>'issuedAt'!~'^[1-9][0-9]{0,11}$' OR proof->>'expiresAt'!~'^[1-9][0-9]{0,11}$'
 OR proof->>'keyVersion'!~'^[1-9][0-9]{0,8}$' OR proof->>'nonce'!~'^[0-9a-f]{48}$'
 OR proof->>'macSha256'!~'^[0-9a-f]{64}$' OR proof->>'payloadSha256'!~'^[0-9a-f]{64}$'
 OR proof->>'actorSubject' IS DISTINCT FROM actor OR proof->>'sessionId' IS DISTINCT FROM 'HF111-P3-'||(a->>'sessionId')
 OR (action<>'READ' AND p->>'recordId'=employee)
 THEN RAISE EXCEPTION 'HF111_SCOPE_OR_SELF_CHANGE_DENIED' USING ERRCODE='42501'; END IF;
 IF action='SUBMIT' THEN
  IF p->>'kind'<>'EMPLOYEE' OR p->>'operation' NOT IN('CREATE','EDIT','ACTIVATE') THEN RAISE EXCEPTION 'HF111_EMPLOYEE_ACTION_DENIED'; END IF;
  digest:=hft.p3_master_digest_v1(p);protocol:='HFT-R1-P3-MASTER-HMAC-V1';
  required_perm:=CASE WHEN p->>'operation'='CREATE' THEN 'module.EMPLOYEES.create' ELSE 'module.EMPLOYEES.update' END;
 ELSIF action='DECIDE' THEN
  digest:=hft.p3_employee_decision_digest_v1(p);protocol:='HFT-R1-P3-EMPLOYEE-DECISION-HMAC-V1';required_perm:='module.EMPLOYEES.update';
 ELSIF action='READ' THEN
  IF p->>'kind'<>'EMPLOYEE' OR p->>'intent' NOT IN('LIST','GET','REQUESTS','REVIEW_QUEUE') THEN RAISE EXCEPTION 'HF111_EMPLOYEE_ACTION_DENIED'; END IF;
  digest:=hft.p3_master_read_digest_v1(p);protocol:='HFT-R1-P3-MASTER-READ-HMAC-V1';required_perm:='module.EMPLOYEES.read';
 ELSE
  IF (SELECT count(*) FROM jsonb_object_keys(p))<>8 THEN RAISE EXCEPTION 'HF111_INPUT_DENIED'; END IF;
  FOREACH field IN ARRAY ARRAY['requestId','kind','legalEntityId','siteId','warehouseId','recordId','expectedVersion','reason'] LOOP
   IF jsonb_typeof(p->field) IS DISTINCT FROM 'string' THEN RAISE EXCEPTION 'HF111_INPUT_DENIED'; END IF;
  END LOOP;
  IF p->>'kind'<>'EMPLOYEE' OR p->>'requestId'!~'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'
  OR p->>'recordId'!~'^[A-Z0-9][A-Z0-9._-]{1,63}$' OR p->>'expectedVersion'!~'^[1-9][0-9]{0,14}$'
  OR length(p->>'reason') NOT BETWEEN 8 AND 300 OR p->>'reason'<>btrim(p->>'reason') OR p->>'reason'~'[[:cntrl:]]'
  THEN RAISE EXCEPTION 'HF111_INPUT_DENIED'; END IF;
  digest:=encode(hft_crypto.digest(hft.p2_length_prefixed_v1(ARRAY['HFT-R1-P3-EMPLOYEE-BIND-V1',p->>'requestId',p->>'kind',e,s,w,p->>'recordId',p->>'expectedVersion',p->>'reason']),'sha256'),'hex');
  protocol:='HFT-R1-P3-EMPLOYEE-BIND-HMAC-V1';required_perm:='module.EMPLOYEES.update';
 END IF;
 IF proof->>'proofVersion' IS DISTINCT FROM protocol OR proof->>'payloadSha256' IS DISTINCT FROM digest THEN RAISE EXCEPTION 'HF111_PROOF_BINDING_DENIED'; END IF;
 now_epoch:=floor(extract(epoch FROM clock_timestamp()))::bigint;
 issued:=(proof->>'issuedAt')::bigint;expires:=(proof->>'expiresAt')::bigint;session_exp:=(a->>'expiresAt')::bigint;keyver:=(proof->>'keyVersion')::integer;
 IF issued>now_epoch+30 OR expires<=now_epoch OR expires<=issued OR expires-issued>35 OR expires>session_exp OR session_exp>now_epoch+630
 THEN RAISE EXCEPTION 'HF111_PROOF_EXPIRED'; END IF;
 IF action='DECIDE' THEN
  SELECT key_bytes INTO sk FROM hft_secret.p3_master_decision_key k WHERE k.key_version=keyver AND k.revoked_at IS NULL AND clock_timestamp()>=k.not_before AND clock_timestamp()<k.not_after;
 ELSE
  SELECT key_bytes INTO sk FROM hft_secret.p3_master_invocation_key k WHERE k.key_version=keyver AND k.revoked_at IS NULL AND clock_timestamp()>=k.not_before AND clock_timestamp()<k.not_after;
 END IF;
 IF sk IS NULL THEN RAISE EXCEPTION 'HF111_SIGNER_DENIED'; END IF;
 expected:=hft_crypto.hmac(hft.p2_length_prefixed_v1(ARRAY[protocol,actor,proof->>'sessionId',digest,proof->>'issuedAt',proof->>'expiresAt',proof->>'nonce',proof->>'keyVersion']),sk,'sha256');
 given:=decode(proof->>'macSha256','hex');
 FOR i IN 0..31 LOOP diff:=diff|(get_byte(expected,i)#get_byte(given,i)); END LOOP;
 expected:=hft_crypto.hmac(hft.p2_length_prefixed_v1(ARRAY['HFT-R1-HF111-EMPLOYEE-P3-SESSION-V1',action,e,s,employee,actor,person,a->>'loginVersion',a->>'employeeVersion',a->>'sessionId',a->>'expiresAt',
 protocol,actor,proof->>'sessionId',digest,proof->>'issuedAt',proof->>'expiresAt',proof->>'nonce',proof->>'keyVersion',proof->>'macSha256']),sk,'sha256');
 given:=decode(mac,'hex');
 FOR i IN 0..31 LOOP diff:=diff|(get_byte(expected,i)#get_byte(given,i)); END LOOP;
 IF diff<>0 THEN RAISE EXCEPTION 'HF111_SESSION_MAC_DENIED' USING ERRCODE='42501'; END IF;
 ctx:=hft_employee_login.employee_login_context_v1(e,employee,actor,person,(a->>'loginVersion')::bigint,(a->>'employeeVersion')::bigint);
 IF ctx->>'siteId' IS DISTINCT FROM s OR NOT EXISTS(
  SELECT 1 FROM jsonb_array_elements(ctx->'assignments') AS ass CROSS JOIN LATERAL jsonb_array_elements(ass->'periods') AS period
  WHERE ass->>'employeeId'=employee AND ass->'scope'->>'legalEntityId'=e AND ass->'scope'->>'siteId'=s AND ass->'scope'->>'warehouseId'=w
  AND (period->>'from')::timestamptz<=clock_timestamp() AND (period->>'to' IS NULL OR (period->>'to')::timestamptz>clock_timestamp())
  AND (period->'roles' @> '["OWNER_ADMIN"]'::jsonb OR (action<>'BIND' AND period->'modulePermissions' @> jsonb_build_array(required_perm) AND period->'modulePermissions' @> '["module.EMPLOYEES.read"]'::jsonb)))
 THEN RAISE EXCEPTION 'HF111_CURRENT_ROLE_SCOPE_DENIED' USING ERRCODE='42501'; END IF;
 IF NOT EXISTS(SELECT 1 FROM hft.approval_human_login l JOIN hft.approval_human h USING(legal_entity_id,person_id)
  JOIN hft.employee_person_link link USING(legal_entity_id,person_id)
  WHERE l.legal_entity_id=e AND l.actor_subject=actor AND l.person_id=person AND link.employee_id=employee
  AND h.revoked_at IS NULL AND clock_timestamp()>=h.valid_from AND clock_timestamp()<h.valid_until AND clock_timestamp()>=link.valid_from AND clock_timestamp()<link.valid_until
  AND NOT EXISTS(SELECT 1 FROM hft.approval_human_revocation rev WHERE rev.legal_entity_id=e AND rev.person_id=person)
  AND NOT EXISTS(SELECT 1 FROM hft.employee_person_link_revocation rev WHERE rev.legal_entity_id=e AND rev.employee_id=employee))
 THEN RAISE EXCEPTION 'HF111_CANONICAL_PERSON_NOT_ADMITTED' USING ERRCODE='42501'; END IF;
 IF NOT EXISTS(SELECT 1 FROM hft.p3_master_actor_grant g WHERE g.legal_entity_id=e AND g.site_id=s AND g.warehouse_id=w AND g.actor_subject=actor AND g.active AND g.may_read
  AND (action NOT IN('SUBMIT','BIND') OR g.may_submit)
  AND NOT EXISTS(SELECT 1 FROM hft.p3_master_actor_grant_revocation rev WHERE rev.legal_entity_id=e AND rev.site_id=s AND rev.warehouse_id=w AND rev.actor_subject=actor))
 THEN RAISE EXCEPTION 'HF111_P3_SCOPE_DENIED' USING ERRCODE='42501'; END IF;
 session_key:=proof->>'sessionId';
 IF mode<>'READ' THEN
  INSERT INTO hft.posting_session(session_id,actor_subject,expires_at) VALUES(session_key,actor,to_timestamp(session_exp)) ON CONFLICT(session_id) DO NOTHING;
 END IF;
 IF NOT EXISTS(SELECT 1 FROM hft.posting_session ps WHERE ps.session_id=session_key AND ps.actor_subject=actor AND ps.expires_at=to_timestamp(session_exp) AND ps.revoked_at IS NULL AND ps.expires_at>clock_timestamp())
 THEN RAISE EXCEPTION 'HF111_SESSION_REVOKED_OR_CONFLICT' USING ERRCODE='42501'; END IF;
 IF mode='OPEN_READ' THEN RETURN jsonb_build_object('state','SESSION_ADMITTED'); END IF;
 IF action='READ' THEN RETURN hft.p3_read_masters_v1(p,proof); END IF;
 IF action='SUBMIT' THEN RETURN jsonb_build_object('state','PENDING_APPROVAL','requestId',hft.p3_submit_master_change_v1(p,proof)::text); END IF;
 IF action='DECIDE' THEN RETURN hft.p3_decide_apply_employee_v1(p,proof); END IF;
 -- Bind only already independently enrolled person evidence to an active,
 -- exact-revision employee. No subject/person/email/roles supplied by caller.
 SELECT * INTO target FROM hft.employee t WHERE t.legal_entity_id=e AND t.site_id=s AND t.employee_id=p->>'recordId' AND t.active AND t.version::text=p->>'expectedVersion';
 IF target.employee_id IS NULL OR NOT EXISTS(SELECT 1 FROM hft.employee_revision rev WHERE rev.legal_entity_id=e AND rev.employee_id=target.employee_id AND rev.version=target.version)
 THEN RAISE EXCEPTION 'HF111_TARGET_REVISION_DENIED'; END IF;
 SELECT count(*) INTO n FROM hft.employee_person_link link JOIN hft.approval_human h USING(legal_entity_id,person_id) JOIN hft.approval_human_login l USING(legal_entity_id,person_id)
 WHERE link.legal_entity_id=e AND link.employee_id=target.employee_id AND clock_timestamp()>=link.valid_from AND clock_timestamp()<link.valid_until
 AND h.revoked_at IS NULL AND clock_timestamp()>=h.valid_from AND clock_timestamp()<h.valid_until
 AND NOT EXISTS(SELECT 1 FROM hft.employee_person_link_revocation rev WHERE rev.legal_entity_id=e AND rev.employee_id=target.employee_id)
 AND NOT EXISTS(SELECT 1 FROM hft.approval_human_revocation rev WHERE rev.legal_entity_id=e AND rev.person_id=link.person_id);
 IF n<>1 THEN RAISE EXCEPTION 'HF111_TARGET_PERSON_EVIDENCE_REQUIRED'; END IF;
 SELECT link.person_id,l.actor_subject,link.identity_evidence_sha256 INTO STRICT mapping FROM hft.employee_person_link link JOIN hft.approval_human_login l USING(legal_entity_id,person_id)
 WHERE link.legal_entity_id=e AND link.employee_id=target.employee_id;
 IF mapping.person_id=person OR mapping.actor_subject=actor OR mapping.identity_evidence_sha256=repeat('0',64)
 OR EXISTS(SELECT 1 FROM hft_app_roles.identity_binding b WHERE b.person_id=mapping.person_id OR (b.legal_entity_id=e AND (b.employee_id=target.employee_id OR b.subject=mapping.actor_subject)))
 THEN RAISE EXCEPTION 'HF111_DUPLICATE_OR_SELF_BINDING_DENIED'; END IF;
 INSERT INTO hft_app_roles.identity_binding(subject,legal_entity_id,employee_id,person_id,active) VALUES(mapping.actor_subject,e,target.employee_id,mapping.person_id,true);
 INSERT INTO hft_p3_employee.binding_event(request_id,legal_entity_id,employee_id,employee_version,person_id,subject,actor_subject,actor_person_id,source_evidence_sha256,request_sha256,reason)
 VALUES((p->>'requestId')::uuid,e,target.employee_id,target.version,mapping.person_id,mapping.actor_subject,actor,person,mapping.identity_evidence_sha256,digest,p->>'reason');
 RETURN jsonb_build_object('state','BINDING_VERIFIED','employeeId',target.employee_id,'version',target.version::text,'emailRegistrationRequired',true,'rolesGranted',false);
END $bridge$;
ALTER FUNCTION hft_p3_employee.execute_v1(text,jsonb,jsonb,jsonb,text) OWNER TO hft_r1_p3_employee_bridge_owner;
REVOKE ALL ON FUNCTION hft_p3_employee.execute_v1(text,jsonb,jsonb,jsonb,text) FROM PUBLIC;
GRANT USAGE ON SCHEMA hft,hft_employee_login,hft_app_roles,hft_crypto TO hft_r1_p3_employee_bridge_owner;
SET LOCAL ROLE hft_r1_posting_owner;
GRANT USAGE ON SCHEMA hft_secret TO hft_r1_p3_employee_bridge_owner;
RESET ROLE;
GRANT SELECT ON hft_secret.p3_master_invocation_key,hft_secret.p3_master_decision_key TO hft_r1_p3_employee_bridge_owner;
GRANT SELECT ON hft.posting_session,hft.approval_human,hft.approval_human_login,hft.approval_human_revocation,
 hft.employee_person_link,hft.employee_person_link_revocation,hft.p3_master_actor_grant,hft.p3_master_actor_grant_revocation,
 hft.employee,hft.employee_revision,hft_app_roles.identity_binding TO hft_r1_p3_employee_bridge_owner;
GRANT INSERT(session_id,actor_subject,expires_at) ON hft.posting_session TO hft_r1_p3_employee_bridge_owner;
GRANT INSERT(subject,legal_entity_id,employee_id,person_id,active) ON hft_app_roles.identity_binding TO hft_r1_p3_employee_bridge_owner;
GRANT EXECUTE ON FUNCTION hft_crypto.hmac(bytea,bytea,text),hft_crypto.digest(bytea,text),
 hft.p2_length_prefixed_v1(text[]),hft.p3_master_digest_v1(jsonb),hft.p3_master_fields_v1(jsonb),hft.p3_employee_decision_digest_v1(jsonb),hft.p3_employee_decision_fields_v1(jsonb),
 hft.p3_master_read_digest_v1(jsonb),hft.p3_master_read_fields_v1(jsonb),
 hft.p3_submit_master_change_v1(jsonb,jsonb),hft.p3_decide_apply_employee_v1(jsonb,jsonb),hft.p3_read_masters_v1(jsonb,jsonb),
 hft_employee_login.employee_login_context_v1(text,text,text,text,bigint,bigint) TO hft_r1_p3_employee_bridge_owner;
GRANT USAGE ON SCHEMA hft_p3_employee TO hft_r1_p3_employee_np_login;
GRANT EXECUTE ON FUNCTION hft_p3_employee.execute_v1(text,jsonb,jsonb,jsonb,text) TO hft_r1_p3_employee_np_login;
COMMIT;
