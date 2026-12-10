# 012. Keep blockers truthful when Salesforce disagrees with the engine

- **Status:** Accepted
- **Date:** 2026-12-10

## Context

ADR 001 makes Salesforce's verdict the answer and flags levels where the engine's reasons don't add
up. In real orgs that still left wrong sentences on screen. When access came from something the
engine doesn't read (a sharing set, say), Read was correctly flagged as not explained. Edit, though,
was explained as denied with _"No sharing reaches the user"_, which Salesforce's own Read verdict
shows to be false.

## Decision

After comparing, rewrite what the engine can no longer stand behind:

- a level Salesforce grants but the engine can't explain gets one blocker that says exactly that,
  and names what it may come from;
- once any level is such a grant, the other levels' sharing blockers stop claiming that no sharing
  reaches the user; they say which access is missing only as far as the engine knows;
- a denial where the engine's only reason was the role hierarchy, on a custom object, gets a hint
  that _Grant Access Using Hierarchies_ is probably off (ADR 007);
- inactive users get one blocker per level, whatever their sharing, because Salesforce gives them no
  access.

## Consequences

- No sentence on screen contradicts Salesforce's verdict.
- The hint is worded as probable: Apex still can't read the setting.
