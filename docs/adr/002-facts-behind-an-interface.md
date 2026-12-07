# 002. Read the org through an interface, and test the logic against an in-memory org

- **Status:** Accepted
- **Date:** 2026-12-07

## Context

The explainer's logic has to be tested against sharing setups that Apex tests can't create: share
rows with `RowCause = 'Rule'` come only from sharing-rule metadata, territory shares only from
territory management, and many orgs run Public Read/Write defaults where Salesforce writes no share
rows at all (so even manual shares can't be inserted). Tests that build real data can only cover
what the test org happens to allow.

## Options

1. **Real data only.** Honest, but most of the logic (sharing rules, account child access,
   hierarchy inheritance of shares) would go untested, and results would vary by org.
2. **Facts behind an interface.** `RecordAccessFacts` declares everything the explainer reads.
   `RecordAccessSoqlFacts` reads the org; `RecordAccessFakeFacts` (test only) is an in-memory org
   described in a few lines.

## Decision

Option 2. `RecordAccessExplainerTest` runs a scenario matrix against `RecordAccessFakeFacts`, with
fixed expected answers. `RecordAccessSoqlFactsTest` builds real users, roles, groups, a queue and
records, and asserts that the engine agrees with `UserRecordAccess` for every pair, whatever the
org's defaults are. The demo org adds real sharing rules (`scripts/demo/`).

## Consequences

- Logic tests are fast and deterministic, and cover mechanisms tests can't create.
- The fake can drift from reality; the real-data tests and the demo agreement check are what keep
  it honest, so both must keep passing.
- `RecordAccessSoqlFacts` caches what doesn't depend on the record (roles, defaults, a user's
  groups and permissions), so explaining many records for one user stays within SOQL limits.
