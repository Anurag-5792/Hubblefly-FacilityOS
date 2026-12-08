-- Disposable test-only exact native key-table shapes; no key values.
CREATE TABLE hft_secret.invocation_key (
 key_version integer PRIMARY KEY CHECK(key_version>0),
 key_bytes bytea NOT NULL CHECK(octet_length(key_bytes)>=32),
 not_before timestamptz NOT NULL,
 not_after timestamptz NOT NULL,
 revoked_at timestamptz,
 recorded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 CHECK(not_before<not_after)
);
CREATE TABLE hft_secret.governance_evidence_key (
 purpose text NOT NULL CHECK(purpose IN ('RETURN_INSPECTION','EMPLOYEE_ACK','PARENT_HOLD_CLEARANCE')),
 key_version integer NOT NULL CHECK(key_version>0),
 key_bytes bytea NOT NULL CHECK(pg_catalog.octet_length(key_bytes)>=32),
 not_before timestamptz NOT NULL,not_after timestamptz NOT NULL,
 revoked_at timestamptz,PRIMARY KEY(purpose,key_version),CHECK(not_before<not_after)
);
CREATE TABLE hft_secret.p0_stores_proof_key (
 key_version integer PRIMARY KEY CHECK(key_version>0),
 key_bytes bytea NOT NULL CHECK(octet_length(key_bytes)>=32),
 not_before timestamptz NOT NULL,not_after timestamptz NOT NULL,
 revoked_at timestamptz,CHECK(not_before<not_after)
);
CREATE TABLE hft_secret.ops_a2_scope_key_v1(
 purpose text NOT NULL CHECK(purpose IN('ACCOUNT_ZERO','TRANSFER_ISSUE','RECOVERY_REVIEW')),
 key_version integer NOT NULL CHECK(key_version>0),
 key_bytes bytea NOT NULL CHECK(pg_catalog.octet_length(key_bytes)>=32),
 not_before timestamptz NOT NULL,not_after timestamptz NOT NULL,
 revoked_at timestamptz,
 PRIMARY KEY(purpose,key_version),CHECK(not_before<not_after)
);
