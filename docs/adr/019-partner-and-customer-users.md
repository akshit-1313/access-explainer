# 019. Partner and customer users: own records, sharing sets and activities

- **Status:** Accepted
- **Date:** 2026-12-13

## Context

Measured in a scratch org on 2026-12-13 with a Customer Community user (user type `CspLitePortal`)
on an Account with a Private external default, and a sharing set giving Edit on Cases whose Account
is the user's Account:

- The user read their own Account and Contact, with no share row behind either.
- They read and edited both Cases on their Account (one linked through its Contact, which Salesforce
  fills the Account in from), and nothing else.
- They couldn't read a Task on their own Account, although they could read the Account.

Salesforce doesn't expose sharing sets to Apex: `SharingSet` isn't a SOQL object, and the Tooling
API refuses it too. Only the Metadata API reads them.

## Decision

- A partner or customer user reads their own Account and Contact, as a stated reason.
- When Salesforce grants such a user access the engine can't explain, and one of the record's
  lookups points to the user's own Account or Contact, the explanation names a sharing set as the
  likely cause and names the lookup. It stays unexplained: the engine can't read the sharing set to
  confirm it, and says so.
- Tasks and Events don't open to partner and customer users through their related records. Any
  activity Salesforce does show them is reported as unexplained, not given a guessed reason.

## Consequences

- The sharing-set hint is a likely cause, like the hierarchy hint in ADR 012, never a reason, so a
  fully explained verdict still means every reason was read from the org.
- Share groups (access to records owned by high-volume users) are still unread and fall back to
  the generic "couldn't find what gives the access".
- The activity rule rests on one Customer Community user. Partner and Customer Community Plus users
  may see more activities; if so, they show as unexplained grants until measured.
