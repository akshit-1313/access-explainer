# 018. Restriction rules override UserRecordAccess

- **Status:** Accepted (amends ADR 001)
- **Date:** 2026-12-13

## Context

ADR 001 makes Salesforce's own verdict (`UserRecordAccess`) the answer. Restriction rules break
that. Measured in a scratch org on 2026-12-13, with a rule on Demo Project for Priya
(`OwnerId = $User.Id`): as Priya, SOQL returned none of the projects, not even by Id, while
`UserRecordAccess` still said she could read a project shared with her by a sharing rule. The
verdict ignores restriction rules, so for a restricted user it's simply wrong.

Further measurements in the same org:

- One rule hides exactly the records that don't match its filter.
- Two active rules for the same user on the same object hid every record, including one that
  matched both filters. Each rule alone behaved as expected.
- Scoping rules (`EnforcementType` Scoping) changed nothing: SOQL and `UserRecordAccess` were the
  same as without them; only `USING SCOPE scopingRule` narrowed the query. A scoping rule alongside a
  restriction rule didn't count as a second rule.
- A user with View All on the object, and an administrator with Modify All Data, saw every record
  despite a rule that should hide some.

Restriction rules can't be read with SOQL. The Tooling API exposes them (`RestrictionRule`), so
reading them from Apex needs a callout to the org itself.

## Options

1. **Leave them out.** No setup, but the tool would tell an admin that a restricted user can see a
   record they can't.
2. **Read them through the Tooling API, behind a Named Credential the admin creates.** One-time
   setup; the admin chooses how it authenticates; no session-Id tricks.
3. **Use the running user's session Id for the callout.** No setup, but Lightning and Agentforce
   sessions can't call the API, and passing session Ids around is the pattern security reviews
   reject.

## Decision

Option 2. With a Named Credential called `Access_Explainer_Tooling`, the engine reads the active
restriction rules, checks each one's user criteria against the user and its record filter against
the record (both as SOQL, with `$User` fields filled in), and applies the measured behaviour above.
Where a rule hides a record, the levels say "can't", the blocker names the rule and its filter, and a
note says that `UserRecordAccess` reported access. Without the Named Credential, nothing changes
except a note that restriction rules weren't checked.

## Consequences

- This is the one place the answer isn't Salesforce's verdict. The explanation marks it
  (`hiddenByRestrictionRule` on the level) so a reader can tell.
- The rule's criteria run as dynamic SOQL. They are the org's own metadata, written by an
  administrator, and the queries only read; `$User` values are inserted as escaped literals.
- A filter the engine can't run (an unusual syntax, a field it can't query) leaves the verdict alone
  and adds a note saying the rule couldn't be checked.
- View All Data and Modify All on the object are treated as exempt, like the measured View All and
  Modify All Data.
- Scripts that read rules another way (for example with the Salesforce CLI) can hand them in through
  `RecordAccessRestrictionRules.definitionsOverride`. That is how the behaviour was checked against
  each user's real visibility: 44 of 44 user and record pairs. On 2026-12-14 the same check ran through a
  real `Access_Explainer_Tooling` Named Credential, with the engine reading the rules itself: 44 of 44.
