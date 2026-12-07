# 004. Read standard objects' org-wide defaults from Organization, not EntityDefinition

- **Status:** Accepted
- **Date:** 2026-12-07

## Context

`EntityDefinition.InternalSharingModel` gives an object's internal org-wide default and works for
custom objects. For standard objects it can be wrong: in a new Developer Edition org it reports
Contact as `ReadWrite` while the org's real default (and `Organization.DefaultContactAccess`) is
`ControlledByParent`. The two sources also spell values differently (`Edit` against `ReadWrite`,
`ReadEditTransfer` against `ReadWriteTransfer`, `None` against `Private`).

## Decision

Account, Case, Contact, Opportunity, Lead and Campaign read their default from the `Organization`
fields (`DefaultAccountAccess` and so on); every other object reads `EntityDefinition`. Both are
normalised to one vocabulary (`RecordAccessSoqlFacts.normaliseSharingModel`).

## Consequences

- Contacts are correctly explained through their parent Account.
- If Salesforce adds an org-wide default for another standard object, it needs a line in
  `ORGANIZATION_DEFAULT_FIELDS`.
