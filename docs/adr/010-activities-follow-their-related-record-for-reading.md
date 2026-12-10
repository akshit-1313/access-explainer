# 010. Explain Tasks and Events through their related record, for reading only

- **Status:** Accepted
- **Date:** 2026-12-10

## Context

v0.1 treated Tasks and Events like any owned record. In real orgs this was wrong twice over:

- reading: with activity sharing _Controlled by Parent_, a user who can see the related record
  (`WhatId`, or the person in `WhoId`) can see the activity, and Salesforce needs no object
  permission to read activities;
- editing and deleting come from the _Edit Tasks_ and _Edit Events_ permissions, not object
  permissions.

Public sources disagree on whether edit access to the related record also lets a user edit someone
else's activity. The demo org settled it: a user who owns a project, and can edit it, can only read
a Task on it that someone else owns (`UserRecordAccess`: Read only).

## Decision

- Read: the activity's owner, a role above the owner, and anyone with access to the related record
  or person.
- Edit and delete: the owner, a role above the owner, or Modify All on the related record's object;
  in each case with _Edit Tasks_ or _Edit Events_.
- Access through the related record is capped at Read, and the reason says so.

## Consequences

- The org-wide default shown for an activity is _Controlled by the related record_.
- The demo seeds two Tasks on Demo Projects, so the agreement check covers both rules.
- If Salesforce lets a user edit an activity for a reason outside this list, the comparison reports
  it (ADR 001).
