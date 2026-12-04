-- HF111 prospective closure of inherited pgcrypto default PUBLIC EXECUTE.
-- No retained authorization. Existing explicit owner grants remain unchanged.
-- Run only as extension owner after independent effective privilege review.
BEGIN;
DO $STOP_HF111_CRYPTO$ BEGIN RAISE EXCEPTION 'HF111_CRYPTO_ACL_INSTALLATION_NOT_ADMITTED'; END $STOP_HF111_CRYPTO$;
DO $crypto_acl$
DECLARE x record; ns oid; ext oid;
BEGIN
 SELECT e.oid,e.extnamespace INTO ext,ns FROM pg_catalog.pg_extension e
 JOIN pg_catalog.pg_namespace n ON n.oid=e.extnamespace
 WHERE e.extname='pgcrypto' AND n.nspname='hft_crypto';
 IF ext IS NULL OR EXISTS(SELECT 1 FROM pg_catalog.pg_proc f WHERE f.pronamespace=ns
 AND NOT EXISTS(SELECT 1 FROM pg_catalog.pg_depend d WHERE d.classid='pg_catalog.pg_proc'::regclass
 AND d.objid=f.oid AND d.refclassid='pg_catalog.pg_extension'::regclass AND d.refobjid=ext AND d.deptype='e'))
 THEN RAISE EXCEPTION 'HF111_CRYPTO_EXTENSION_CENSUS_DENIED'; END IF;
 FOR x IN SELECT f.oid::regprocedure AS fn FROM pg_catalog.pg_proc f WHERE f.pronamespace=ns
 LOOP EXECUTE format('REVOKE EXECUTE ON FUNCTION %s FROM PUBLIC',x.fn); END LOOP;
 IF EXISTS(SELECT 1 FROM pg_catalog.pg_proc f CROSS JOIN LATERAL aclexplode(COALESCE(f.proacl,acldefault('f',f.proowner))) a
 WHERE f.pronamespace=ns AND a.grantee=0 AND a.privilege_type='EXECUTE')
 THEN RAISE EXCEPTION 'HF111_CRYPTO_PUBLIC_EXECUTE_REMAINS'; END IF;
END $crypto_acl$;
COMMIT;
