# 003. Analyse in system mode, gate it with a custom permission, never leak record data

- **Status:** Accepted
- **Date:** 2026-12-07

## Context

Explaining another user's access means reading their group memberships, permission set
assignments, share rows and Salesforce's verdict for them. The person asking (the viewer) usually
can't see most of that, and may not be able to see the record either.

## Options

1. **Run everything as the viewer** (`WITH USER_MODE`). Safe, but the tool can't see the data it
   needs and explains nothing.
2. **Run in system mode, open to anyone.** Works, but any user could map the org's sharing setup
   and learn record names they can't see.
3. **Run the analysis in system mode, gate it, and filter what is shown.**

## Decision

Option 3:

- `RecordAccessSoqlFacts` runs `without sharing`, and every query states `WITH SYSTEM_MODE` (or
  `AccessLevel.SYSTEM_MODE` for dynamic SOQL) so the intent is explicit and checked by Code
  Analyzer.
- `RecordAccessExplainerService`, the only entry point for the UI and the Agentforce action,
  requires the `Access_Explainer_User` custom permission, granted by the permission set of the
  same name. The permission set also grants _View Setup and Configuration_ and _View Roles and Role
  Hierarchy_: some setup fields (such as `User.UserRoleId`) stay hidden from users without them,
  even in system mode.
- Reasons contain user, group, role and permission names, never record names. The record's own
  name is read in user mode; if the viewer can't read the record, only its Id is shown.

## Consequences

- Assigning the permission set is a deliberate decision: it shows the org's sharing design.
- A test checks that a viewer without access to the record never sees its name
  (`RecordAccessExplainerServiceTest`).
