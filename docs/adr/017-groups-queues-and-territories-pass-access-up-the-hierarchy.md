# 017. Groups, queues and territories pass access up the role hierarchy

- **Status:** Accepted
- **Date:** 2026-12-13

## Context

A public group or queue has a _Grant Access Using Hierarchies_ setting (`Group.DoesIncludeBosses`).
Until v0.2.2 the engine credited access only to a group's members, so users above them got
unexplained grants. Territories (Enterprise Territory Management) were worse: their share rows go to
a group of type `Territory`, whose members aren't in `GroupMember` at all, so every territory grant
was unexplained.

Measured in a scratch org on 2026-12-13, with a manager above two reps, records owned by the CEO and
shared with Edit:

| Shared with                                                         | Manager gets Edit? |
| ------------------------------------------------------------------- | ------------------ |
| A public group with the setting on, a rep as member                 | yes                |
| The same group with the setting off                                 | no                 |
| A group with the setting on, containing a group with it off (a rep) | yes                |
| A group with the setting off, containing a group with it on (a rep) | no                 |
| A group with the setting on, containing the rep role                | yes                |
| A group with the setting off, containing the rep role               | no                 |
| A record owned by a queue with the setting on, a rep as member      | full access        |

For territories, with an active model North > North East and an Account assigned to North East:
the rep assigned to North East reads it; the rep assigned to North (the parent) reads it; the
manager, assigned to no territory but above both reps in the role hierarchy, reads it too.

## Decision

- Only the setting on the group the record is shared with counts, and it covers every member,
  nested groups included. A user whose role is above a member's (or above a role group that's a
  member) gets the group's access, with the member named in the reason.
- A queue with the setting on gives users above a member the owner's full access to its records.
- A territory group's members are the users assigned to that territory or to any territory above it
  (`UserTerritory2Association`, active model only); a "territory and below" group's are the users
  assigned to it or below. Territory access always passes up the role hierarchy, as measured.
- The territory objects exist only in orgs with territories turned on, so they're read with dynamic
  SOQL behind a describe check, and the package still installs everywhere.

## Consequences

- Finding a member below the user is one or two queries per group, cached per group and role set.
  `Set<Id>.hashCode()` changes once a set has been a SOQL bind variable, so the cache key is the
  sorted Ids, not the hash.
- How an Account got into a territory is named by the share row's cause (a manual association or an
  assignment rule). Which assignment rule matched isn't read.
- Territory access for users above members was observed for Accounts with a Private default. If an
  org turns hierarchy access off somewhere Salesforce allows it, the comparison reports the
  disagreement (ADR 001).
