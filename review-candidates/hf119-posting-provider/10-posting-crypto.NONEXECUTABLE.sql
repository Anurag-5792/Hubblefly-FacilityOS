-- Additive candidate only, original crypto adapter and key custody unchanged.
BEGIN;
DO $STOP_HF119_POSTING_CRYPTO$ BEGIN RAISE EXCEPTION 'HF119_POSTING_CRYPTO_INSTALLATION_NOT_ADMITTED'; END $STOP_HF119_POSTING_CRYPTO$;
DO $hf119_target$ BEGIN
 IF current_database()<>'hft_r1_retained_masters_np077' OR (SELECT oid FROM pg_database WHERE datname=current_database())<>16397
 OR session_user<>'hft_r1_retained_masters_np077_owner' OR current_user<>session_user OR current_setting('server_version_num')<>'180007'
 OR pg_is_in_recovery() OR current_setting('session_replication_role')<>'origin' THEN RAISE EXCEPTION 'HF119_POSTING_CRYPTO_TARGET_DENIED'; END IF;
END $hf119_target$;
DO $hf119_preflight$ BEGIN RAISE EXCEPTION 'HF119_EXACT_PREDECESSOR_CATALOG_PIN_REQUIRED'; END $hf119_preflight$;
GRANT hft_r1_crypto_adapter_owner TO hft_r1_retained_masters_np077_owner WITH ADMIN FALSE, INHERIT FALSE, SET TRUE GRANTED BY CURRENT_USER;
SET LOCAL ROLE hft_r1_crypto_adapter_owner;
GRANT USAGE ON SCHEMA hft_crypto TO hft_r1_posting_owner;
GRANT EXECUTE ON FUNCTION hft_crypto.digest(bytea,text),hft_crypto.hmac(bytea,bytea,text) TO hft_r1_posting_owner;
RESET ROLE;
REVOKE hft_r1_crypto_adapter_owner FROM hft_r1_retained_masters_np077_owner GRANTED BY CURRENT_USER;
DO $hf119_postflight$ BEGIN RAISE EXCEPTION 'HF119_EXACT_SUCCESSOR_CATALOG_PIN_REQUIRED'; END $hf119_postflight$;
COMMIT;
