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
  Campaigns: none of them had the _Marketing User_ checkbox (`UserPermissionsMarketingUser`). In a
  2026 Developer Edition, `UserRecordAccess` gave an administrator without the checkbox full access
  to a Campaign someone else owned, although Apex there refused Campaign DML for that user. So
  whether the checkbox limits record access depends on the org.

## Decision

- A converted Lead's Read and Edit are blocked unless the user has View and Edit Converted Leads,
  whatever else they have; the blocker names the permission. Delete follows the usual rules.
- For a Campaign, when Salesforce denies Edit or Delete, the engine's reasons would allow it, and
  the user isn't a Marketing User, the blocker says so. Where Salesforce allows the action, nothing
  changes. The rule follows Salesforce's verdict, because the platform isn't consistent across
  orgs.

## Consequences

- Admins asking about Campaigns get the actual cause in the orgs that enforce it, instead of an
  unexplained denial.
- The Campaign rule can't predict a denial on its own; it only names the likely cause of one. That
  is the same stance as the hierarchy hint of ADR 012.
