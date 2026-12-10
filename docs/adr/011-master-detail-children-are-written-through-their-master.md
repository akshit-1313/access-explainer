# 011. Edit and delete master-detail children through their master

- **Status:** Accepted
- **Date:** 2026-12-10

## Context

v0.1 asked for full access on a master-detail child before allowing delete, as for an owned record.
A detail record has no owner: Salesforce lets anyone with Edit access to the master edit **and
delete** it. If the relationship's _Sharing setting_ allows write with Read access on the master
(`writeRequiresMasterRead`), Read on the master is enough for both.

Tests in real orgs also showed View All and Modify All on the master's object being ignored for the
children, and Read/Write/Transfer treated as plain Read/Write.

## Decision

- For a detail record, Edit and Delete need the same sharing level: Edit on the master, or Read when
  `DescribeFieldResult.isWriteRequiresMasterRead()` is true.
- View All on the master's object gives Read on its children; Modify All gives full access.
- Transfer is its own level between Edit and full access; a Public Read/Write/Transfer default
  allows deleting, as Salesforce's `MaxAccessLevel` ordering (Delete below Transfer) implies.

## Consequences

- The demo has two children of Demo Project, one for each `writeRequiresMasterRead` setting.
- Blockers on a detail record name the master: _"Edit on a Demo Milestone needs Edit access to its
  master record."_
