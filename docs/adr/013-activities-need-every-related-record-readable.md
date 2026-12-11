# 013. An activity opens through its related records only when every one is readable

- **Status:** Accepted. Supersedes the read rule of [ADR 010](010-activities-follow-their-related-record-for-reading.md).
- **Date:** 2026-12-11

## Context

ADR 010 let a user read a Task or Event when they could reach its related record (`WhatId`) _or_
its related person (`WhoId`), and it checked only sharing on that record. Testing v0.2.0 in a
Developer Edition with standard objects and every user in the org found two kinds of Task the engine
said were readable and Salesforce said were not (`UserRecordAccess`):

- a Task on an Opportunity, seen by a Standard Platform user with no permission on Opportunity at
  all, though the Opportunity's org-wide default is Public Read/Write; the same happened to the
  Einstein Agent users on Tasks related to Accounts and Contacts, which they have no permission on;
- a Task related to a contact the user can read and an Opportunity they can't, and a Task related
  to an account the user can read and a private contact (no account) they can't.

The same tests showed that the owner of a Task, and users above the owner in the role hierarchy,
keep their access whatever the related records are.

## Decision

- Access through the related records needs every related record readable: Read permission on its
  object, plus sharing, View All or Modify All (View All Data or Modify All Data is enough alone).
- If one isn't readable, no access comes through the related records, and the Read blocker names the
  relation and why: _"they can't read the related record (Opportunity): no Read permission on
  Opportunity"_, or _"no sharing reaches it"_.
- Ownership and the role hierarchy above the owner are unchanged: they don't depend on the related
  records.
- The rest of ADR 010 stands: access through the related records is capped at Read, and editing or
  deleting someone else's activity needs a role above its owner or Modify All on the related
  record's object.

## Consequences

- `scripts/demo/seed-standard-records.apex` seeds both kinds of Task, and
  `scripts/demo/check-standard.sh` compares the engine with Salesforce for every active user.
- Shared activities (one Task related to several contacts through `TaskRelation`) are not read: only
  `WhoId`. If Salesforce weighs the other contacts differently, the comparison shows it (ADR 001).
