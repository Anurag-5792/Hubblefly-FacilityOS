-- Separate, empty planning schema for isolated qualification. No runtime grants,
-- employee provisioning, inventory imports, stock posting or payments.
BEGIN;
CREATE SCHEMA hft_plan;
CREATE TABLE hft_plan.release_binding (
 singleton boolean PRIMARY KEY CHECK(singleton),
 admission text NOT NULL CHECK(admission ~ '^[0-9a-f]{64}$'),
 commit_sha text NOT NULL CHECK(commit_sha ~ '^[0-9a-f]{40}$')
);
CREATE TABLE hft_plan.membership (
 entity text NOT NULL, site text NOT NULL, warehouse text NOT NULL,
 department text NOT NULL CHECK(department IN ('PRODUCTION','RD')),
 subject text NOT NULL, person text NOT NULL, can_request boolean NOT NULL, can_review boolean NOT NULL,
 active boolean NOT NULL, PRIMARY KEY(entity,site,warehouse,department,subject)
);
-- Read-only to the application. One verified Stores allocation per item and warehouse.
-- Incoming quantities must already be confirmed by the department's need date.
CREATE TABLE hft_plan.supply (
 entity text NOT NULL, site text NOT NULL, warehouse text NOT NULL, item text NOT NULL,
 name text NOT NULL, unit text NOT NULL, location text NOT NULL, revision uuid NOT NULL UNIQUE,
 as_of date NOT NULL, balance numeric(15,3) NOT NULL CHECK(balance>=0),
 production numeric(15,3) CHECK(production>=0), rd numeric(15,3) CHECK(rd>=0),
 production_po numeric(15,3) CHECK(production_po>=0), rd_po numeric(15,3) CHECK(rd_po>=0),
 production_eta date, rd_eta date,
 CHECK(coalesce(production,0)+coalesce(rd,0)<=balance),
 CHECK(production_po=0 OR production_eta IS NOT NULL OR production_po IS NULL),
 CHECK(rd_po=0 OR rd_eta IS NOT NULL OR rd_po IS NULL),
 PRIMARY KEY(entity,site,warehouse,item)
);
CREATE TABLE hft_plan.request (
 id uuid PRIMARY KEY, entity text NOT NULL, site text NOT NULL, warehouse text NOT NULL,
 department text NOT NULL CHECK(department IN ('PRODUCTION','RD')),
 item text NOT NULL, requester text NOT NULL, person text NOT NULL,
 plan jsonb NOT NULL CHECK(jsonb_typeof(plan)='object' AND plan->>'item'=item),
 submitted timestamptz NOT NULL DEFAULT clock_timestamp(),
 UNIQUE(entity,site,warehouse,department,id)
);
CREATE TABLE hft_plan.decision (
 id uuid PRIMARY KEY,entity text NOT NULL,site text NOT NULL,warehouse text NOT NULL,department text NOT NULL,
 status text NOT NULL CHECK(status IN ('APPROVED','REJECTED')), reviewer text NOT NULL,
 reason text NOT NULL CHECK(length(trim(reason)) BETWEEN 1 AND 300),
 reviewed timestamptz NOT NULL DEFAULT clock_timestamp(),
 FOREIGN KEY(entity,site,warehouse,department,id) REFERENCES hft_plan.request(entity,site,warehouse,department,id)
);
CREATE TABLE hft_plan.demand (
 id uuid PRIMARY KEY, entity text NOT NULL, site text NOT NULL, warehouse text NOT NULL,
 department text NOT NULL CHECK(department IN ('PRODUCTION','RD')),
 project text NOT NULL, item text NOT NULL, unit text NOT NULL, quantity numeric(15,3) NOT NULL CHECK(quantity>0),
 need_by date NOT NULL, author text NOT NULL, recorded timestamptz NOT NULL DEFAULT clock_timestamp(),
 UNIQUE(entity,site,warehouse,department,project,item,need_by)
);
COMMIT;
