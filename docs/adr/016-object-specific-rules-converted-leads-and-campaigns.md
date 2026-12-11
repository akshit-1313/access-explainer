# 016. Two object-specific rules: converted Leads and Campaigns

- **Status:** Accepted
- **Date:** 2026-12-11

## Context

Retesting v0.2.1 in five client sandboxes found two objects whose access doesn't follow the general
rules:

- **Converted Leads.** An administrator with Modify All Data couldn't read or edit a converted Lead,
  but could delete it. In a Developer Edition, a converted Lead gave the same answer for the admin,
  and assigning a permission set with _View and Edit Converted Leads_
  (`PermissionsAllowViewEditConvertedLeads`) opened reading and editing.
- **Campaigns.** In four of the five sandboxes, administrators with Modify All Data could only read
  Campaigns: none of them had the _Marketing User_ checkbox (`UserPermissionsMarketingUser`). A
  Developer Edition and a scratch org showed the same: of two System Administrators, the one with
  the checkbox had full access to a Campaign someone else owned, and the one without it could only
  read it. One earlier reading there had given the admin without the checkbox full access, but it
  came minutes after the checkbox had been ticked and unticked, and a later reading denied it, so
  `UserRecordAccess` probably still reflected the old setting.

## Decision

- A converted Lead's Read and Edit are blocked unless the user has View and Edit Converted Leads,
  whatever else they have; the blocker names the permission. Delete follows the usual rules.
- For a Campaign, when Salesforce denies Edit or Delete, the engine's reasons would allow it, and
  the user isn't a Marketing User, the blocker says so. Where Salesforce allows the action, nothing
  changes. The rule names the cause of a denial rather than predicting one: the checkbox's effect
  showed up late after a change, and the comparison with Salesforce stays the judge (ADR 001).

## Consequences

- Admins asking about Campaigns get the actual cause in the orgs that enforce it, instead of an
  unexplained denial.
- The Campaign rule only names the cause of a denial Salesforce reports, the same stance as the
  hierarchy hint of ADR 012.
- Salesforce's Automated Process users follow both rules too, so they are applied after the full
  access of ADR 014.
