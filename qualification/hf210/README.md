# HF210 qualification

The public hostname selected for the pilot is work.hubblefly.com. No alias switch, database changes, access grants, stock writes or payments are part of this candidate.

Use Node 22.23.4 and npm ci. Run the branch workflow, including the synthetic Google callback and PostgreSQL checks. Never run database.mjs against an existing database. It expects a new disposable cluster.

## Navigation pilot

Use a separate release target. Preserve the current production dashboard and the HF209 preview. The existing LIVE R1 Google profile remains mandatory, including target, installer, migration, issuer, restore and release evidence. Generic DATABASE_URL and retained preview bindings are incompatible. Do not remove them from the current project to force an admission.

Set HFT_PROCUREMENT_PROFILE to HFT_NAVIGATION_PILOT_V1 only on an independently approved pilot target. Bind HFT_PROCUREMENT_SOURCE_COMMIT to the exact qualified Git SHA and HFT_PROCUREMENT_ADMISSION_SHA256 to the approved admission record. Keep HFT_LIVE_POSTING_ENABLED false. Restrict the registered Google identities to the two approved employees using verified subject bindings. The redirect path is /api/hft/live-masters/auth/callback. No user is enrolled on sign-in.

Verify the host, certificate, deployed SHA and login on the target. Test both employees, a denied identity, sign-out and session expiry. Verify denial of /mis, /stores/direct, Masters and all departmental data actions. Preserve the existing dashboard until release review and rollback checks pass.

## Department qualification

HFT_DEPARTMENTS_V1 only works in the production-qualification preview profile. Use a separate qualified database. The planning.sql file defines empty relations and grants nothing. A reviewed installer must bind the release, map approved active people to department and warehouse scopes, and supply verified stock through a read-only projection. Require read-only access to supply, membership and release metadata and append-only access to demand, request and decision records. Reject wider privileges during installer review.

One warehouse item has one balance and two capped allocations. Null means unknown. A confirmed zero is required to plan a purchase with no stock. Each department has its own incoming quantity and arrival date. Consolidate requirements per item. Refresh the supply revision when Stores confirms a new allocation or an order. A decision records the amount requested against the exact stored offer. It neither pays nor creates a purchase order. Further payments against the same order require a separate settlement process.
