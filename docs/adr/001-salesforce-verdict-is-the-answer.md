# 001. Salesforce's verdict is the answer; the engine explains it

- **Status:** Accepted
- **Date:** 2026-12-07

## Context

Record access in Salesforce comes from many mechanisms: object permissions, org-wide defaults,
ownership, the role hierarchy, sharing rules, manual shares, teams, territories, queues, implicit
Account sharing, restriction rules, Experience Cloud sharing sets and more. An explainer that
re-implements all of them will be wrong somewhere, and a wrong reason is worse than no reason: an
admin acts on it.

Salesforce exposes its own answer: `UserRecordAccess` gives HasReadAccess, HasEditAccess,
HasDeleteAccess and MaxAccessLevel for a user and a record, and `UserFieldAccess` does the same for
a field.

## Options

1. **Compute the verdict.** Show what the engine thinks. Simple, but every gap in the engine
   becomes a wrong answer.
2. **Show Salesforce's verdict only.** Always right, but explains nothing; the "View Sharing
   Hierarchy" button already does this.
3. **Show Salesforce's verdict, explain it with the engine's reasons, and compare.** The engine
   computes its own verdict from its reasons. When the two agree the explanation is complete;
   when they don't, say so.

## Decision

Option 3. The verdict shown is always Salesforce's. Each level carries a status: `EXPLAINED`,
`UNEXPLAINED_GRANT` (Salesforce allows it, no reason found) or `UNEXPLAINED_DENIAL` (Salesforce
denies it although reasons were found). The UI, the plain-English narrator and the Agentforce
action all say when reasons are incomplete.

## Consequences

- The tool is never wrong about whether a user has access, only possibly incomplete about why.
- Every unsupported mechanism (territory details, restriction rules, sharing sets) shows up as a
  flagged gap, not a silent error, which also tells us what to build next.
- The same comparison is the correctness test: `scripts/demo/check-agreement.sh` and
  `RecordAccessSoqlFactsTest` assert agreement for every user and record they set up.
