-- V13-021: guarded incremental remembered-device registry. No stock or role mutation.
-- Install only through qualified coordinated migration as the existing NOLOGIN identity owner.
BEGIN;
DO $STOP_V13021$ BEGIN
 RAISE EXCEPTION 'HFT_REMEMBERED_DEVICE_INSTALLATION_NOT_ADMITTED';
END $STOP_V13021$;
CREATE TABLE hft_employee_login.employee_remembered_device_v1(
 session_id uuid PRIMARY KEY,
 token_sha256 text NOT NULL UNIQUE CHECK(token_sha256~'^[0-9a-f]{64}$'),
 legal_entity_id text NOT NULL, employee_id text NOT NULL,
 subject text NOT NULL, person_id text NOT NULL, site_id text NOT NULL,
 employee_version bigint NOT NULL CHECK(employee_version>0),
 login_version bigint NOT NULL CHECK(login_version>0),
 issued_at timestamptz NOT NULL, expires_at timestamptz NOT NULL,
 revoked_at timestamptz,
 CHECK(expires_at=issued_at+interval '2592000 seconds'),
 CHECK(revoked_at IS NULL OR revoked_at>=issued_at),
 FOREIGN KEY(legal_entity_id,employee_id) REFERENCES hft_employee_login.employee_login_registration(legal_entity_id,employee_id)
);
REVOKE ALL ON hft_employee_login.employee_remembered_device_v1 FROM PUBLIC;
CREATE FUNCTION hft_employee_login.employee_remember_issue_v1(
 p_session uuid,p_digest text,p_entity text,p_employee text,p_subject text,p_person text,p_site text,
 p_login_version bigint,p_employee_version bigint,p_old_session uuid,p_old_digest text)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER VOLATILE SET search_path=pg_catalog,pg_temp AS $f$
DECLARE c jsonb; t timestamptz;
BEGIN
 PERFORM pg_advisory_xact_lock(1212568624,77);
 IF p_session IS NULL OR p_digest IS NULL OR p_digest!~'^[0-9a-f]{64}$'
 OR (p_old_session IS NULL)<>(p_old_digest IS NULL)
 OR (p_old_digest IS NOT NULL AND p_old_digest!~'^[0-9a-f]{64}$')
 OR p_session=p_old_session THEN RAISE EXCEPTION 'HFREMEMBER_INPUT_DENIED' USING ERRCODE='42501'; END IF;
 c:=hft_employee_login.employee_login_context_v1(p_entity,p_employee,p_subject,p_person,p_login_version,p_employee_version);
 IF c->>'siteId' IS DISTINCT FROM p_site THEN RAISE EXCEPTION 'HFREMEMBER_IDENTITY_DENIED' USING ERRCODE='42501'; END IF;
 t:=clock_timestamp();
 IF p_old_session IS NOT NULL THEN
  UPDATE hft_employee_login.employee_remembered_device_v1 SET revoked_at=t
  WHERE session_id=p_old_session AND token_sha256=p_old_digest AND revoked_at IS NULL;
 END IF;
 INSERT INTO hft_employee_login.employee_remembered_device_v1
 (session_id,token_sha256,legal_entity_id,employee_id,subject,person_id,site_id,employee_version,login_version,issued_at,expires_at)
 VALUES(p_session,p_digest,p_entity,p_employee,p_subject,p_person,p_site,p_employee_version,p_login_version,t,t+interval '2592000 seconds');
 RETURN jsonb_build_object('sessionId',p_session::text,'expiresAt',floor(extract(epoch FROM t+interval '2592000 seconds')),'context',c);
END $f$;
CREATE FUNCTION hft_employee_login.employee_remember_assert_v1(p_session uuid,p_digest text)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER VOLATILE SET search_path=pg_catalog,pg_temp AS $f$
DECLARE d hft_employee_login.employee_remembered_device_v1%ROWTYPE; c jsonb;
BEGIN
 PERFORM pg_advisory_xact_lock_shared(1212568624,77);
 IF p_session IS NULL OR p_digest IS NULL OR p_digest!~'^[0-9a-f]{64}$' THEN
  RAISE EXCEPTION 'HFREMEMBER_SESSION_DENIED' USING ERRCODE='42501'; END IF;
 SELECT * INTO d FROM hft_employee_login.employee_remembered_device_v1
 WHERE session_id=p_session AND token_sha256=p_digest AND revoked_at IS NULL AND expires_at>clock_timestamp();
 IF NOT FOUND THEN RAISE EXCEPTION 'HFREMEMBER_SESSION_DENIED' USING ERRCODE='42501'; END IF;
 c:=hft_employee_login.employee_login_context_v1(d.legal_entity_id,d.employee_id,d.subject,d.person_id,d.login_version,d.employee_version);
 IF c->>'siteId' IS DISTINCT FROM d.site_id THEN RAISE EXCEPTION 'HFREMEMBER_IDENTITY_DENIED' USING ERRCODE='42501'; END IF;
 RETURN jsonb_build_object('sessionId',d.session_id::text,'expiresAt',floor(extract(epoch FROM d.expires_at)),'context',c);
END $f$;
CREATE FUNCTION hft_employee_login.employee_remember_revoke_v1(p_session uuid,p_digest text)
 RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER VOLATILE SET search_path=pg_catalog,pg_temp AS $f$
BEGIN
 PERFORM pg_advisory_xact_lock(1212568624,77);
 IF p_session IS NULL OR p_digest IS NULL OR p_digest!~'^[0-9a-f]{64}$' THEN
  RAISE EXCEPTION 'HFREMEMBER_INPUT_DENIED' USING ERRCODE='42501'; END IF;
 UPDATE hft_employee_login.employee_remembered_device_v1 SET revoked_at=clock_timestamp()
 WHERE session_id=p_session AND token_sha256=p_digest AND revoked_at IS NULL;
 RETURN FOUND;
END $f$;
REVOKE ALL ON FUNCTION hft_employee_login.employee_remember_issue_v1(uuid,text,text,text,text,text,text,bigint,bigint,uuid,text),
 hft_employee_login.employee_remember_assert_v1(uuid,text),hft_employee_login.employee_remember_revoke_v1(uuid,text) FROM PUBLIC;
-- Runtime EXECUTE grants must be applied by qualified installer only to the existing employee gateway.
COMMIT;
