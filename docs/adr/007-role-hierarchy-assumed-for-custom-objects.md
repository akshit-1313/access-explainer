# 007. Assume "Grant Access Using Hierarchies" is on, and let the comparison catch exceptions

- **Status:** Accepted
- **Date:** 2026-12-07

## Context

Users above a record's owner in the role hierarchy get the owner's access, unless a custom
object's _Grant Access Using Hierarchies_ setting is turned off. Standard objects always grant it.
Apex can't read the setting: `EntityDefinition` has no field for it, and reading it from the
Metadata API would need a callout to the org itself.

## Decision

Assume the setting is on (the default, and always true for standard objects). For the rare custom
object where it is off, the engine will find a role-hierarchy reason that Salesforce doesn't honour;
the comparison with `UserRecordAccess` (ADR 001) reports that level as `UNEXPLAINED_DENIAL` instead
of showing a wrong answer.

## Consequences

- No callout, no Metadata API dependency.
- The README lists the setting among the known gaps.
