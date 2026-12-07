# 005. Look up UserFieldAccess by the field's FieldDefinition DurableId

- **Status:** Accepted
- **Date:** 2026-12-07

## Context

`UserFieldAccess` is Salesforce's own field-level answer for a user. Two platform behaviours shape
how it can be read:

- Filtered queries (`WHERE User.Id = … AND FieldDefinition.QualifiedApiName = …`) fail with
  `QUERY_TOO_COMPLICATED`. Only a lookup by `DurableId` works.
- The `DurableId` is the field's `FieldDefinition.DurableId` followed by the user Id. For standard
  fields that is readable (`Account.Industry.005…`), but for custom fields it is made of Ids
  (`01I….00N….005…`). Building it from API names silently returns no rows for every custom
  field, which first showed up as 25 disagreements in the demo agreement check.

## Decision

Read `FieldDefinition.DurableId` for the object and field first, then look up `UserFieldAccess`
by that Id plus the user Id.

## Consequences

- One extra query per field explanation.
- Field verdicts agree with Salesforce for standard and custom fields (the demo checks a custom
  currency field for every user).
