# 015. View All and Modify All on a parent reach master-detail children only

- **Status:** Accepted. Supersedes the Modify All rule of
  [ADR 010](010-activities-follow-their-related-record-for-reading.md) and narrows how v0.2.0
  applied [ADR 011](011-master-detail-children-are-written-through-their-master.md).
- **Date:** 2026-12-11

## Context

v0.2.0 passed View All and Modify All on a parent's object down to the child for every kind of
parent. Retesting v0.2.1 in five client sandboxes found two places where Salesforce
(`UserRecordAccess`) disagrees:

- **Contacts controlled by their Account.** Users with Modify All, or View All, on Account and Read
  on Contact had no access to Contacts whose Account sharing didn't reach them. The engine credited
  them with full access, and the same wrong grant opened Tasks on those Contacts.
- **Activities.** Users with Modify All on the related Contact, Opportunity, Lead or Account, and
  Edit Tasks, could read someone else's Task or Event but not edit or delete it. ADR 010 had
  assumed Modify All on the related object opens editing. A Developer Edition test gave the same
  answer: a user given Modify All on Account through a permission set could only read Tasks on
  Accounts they didn't own.

## Decision

- View All and Modify All on the master's object pass to master-detail children, as ADR 011 says.
- For an activity, View All or Modify All on a related record's object opens it for reading only.
- They don't pass from an Account to a Contact it controls, or to any other non-detail child.
- Editing or deleting someone else's activity needs a role above its owner, or Modify All Data;
  the blocker no longer offers Modify All on the related object.

## Consequences

- Fewer reasons on Contacts and activities, and every one of the client-sandbox disagreements of
  this kind becomes explained.
- If another parent relationship does pass these permissions down, the comparison shows it as an
  unexplained grant (ADR 001).
