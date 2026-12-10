# 009. Choose the org-wide default and the implicit groups by user type

- **Status:** Accepted
- **Date:** 2026-12-10

## Context

Testing v0.1 in five real sandboxes showed partner and customer users credited with the internal
org-wide default. Salesforce gives them the separate external default, which is often stricter.
The same tests found two more user-type rules the engine ignored:

- users who aren't internal are never in a role's _internal subordinates_ group;
- partner users are in _All Partner Users_ and customer users in _All Customer Portal Users_, which
  sharing rules can target.

Guest users get no org-wide default at all.

## Decision

Read `User.UserType` and pick the default by it:

| User type                                                         | Default applied |
| ----------------------------------------------------------------- | --------------- |
| `Standard`                                                        | internal        |
| `PowerPartner`, `PowerCustomerSuccess`, `CustomerSuccess`, others | external        |
| `Guest`                                                           | none            |

The external default comes from `EntityDefinition.ExternalSharingModel`. Group membership follows the
same types: `RoleAndSubordinatesInternal` only for `Standard` users, `PRMOrganization` for partner
users, `AllCustomerPortal` for customer users.

## Consequences

- The org-wide default shown says which one applies, for example _External: Private_.
- Sharing sets, which give customer users most of their access in many orgs, are still not read;
  their access shows as found by Salesforce but not explained (ADR 001), never as a wrong reason.
