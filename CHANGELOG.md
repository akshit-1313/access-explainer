# Changelog

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project
adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Changed

- `docs/restriction-rules.md`: the Named Credential setup, tested end to end in a scratch org (44 of
  44 user and record pairs through the live connection), with the steps that worked and two that
  didn't.

## [0.3.0] - 2026-12-13

Unlocked package version `04tNS000000exqzYAA`. The four gaps v0.2.2 listed as not explained yet, each measured in a scratch org with territories,
Experience Cloud and restriction rules before it was built (ADRs 017 to 019).

### Added

- **Groups, queues and territories that pass access up the role hierarchy.** A public group or queue
  with _Grant Access Using Hierarchies_ gives users above any member (nested groups and role groups
  included) its access; only the setting on the group the record is shared with counts (ADR 017).
- **Territories, traced.** Territory share rows are explained through the user's territory
  assignments in the active model, including assignments to a territory above the record's, and
  users above territory members in the role hierarchy (ADR 017).
- **Restriction rules.** With a Named Credential called `Access_Explainer_Tooling`, the engine reads
  the org's restriction rules through the Tooling API and applies them: Salesforce's own verdict
  (`UserRecordAccess`) ignores them, so a restricted user it calls able to read a record is shown as
  unable, with the rule and its filter. Two rules on one object hide every record; View All and
  Modify All Data exempt the user; scoping rules don't change access (ADR 018,
  [docs/restriction-rules.md](docs/restriction-rules.md)).
- **Partner and customer users.** They read their own Account and Contact. When Salesforce grants one
  access the engine can't explain and a lookup on the record points to their Account or Contact, a
  sharing set is named as the likely cause, with the lookup (ADR 019).
- `config/sharing-scratch-def.json`: a scratch org with territories and Experience Cloud turned on.
- The explanation has `notes` (shown on screen and in the agent's text) and
  `restrictionRulesChecked`; a level has `hiddenByRestrictionRule`.

### Fixed

- `scripts/demo/check-agreement.sh` checks records five at a time, so it runs in orgs with more than
  the demo's records, and stops with a message instead of a wrong total when a run fails.

### Changed

- Users and groups named in shares are read once per explanation run and cached, and only the User
  or Group query a set of Ids needs runs: a plain record costs 5 or 6 queries instead of 7.
- Tasks and Events no longer open to partner and customer users through their related records
  (measured: a Customer Community user who reads an Account can't read its Tasks) (ADR 019).

## [0.2.2] - 2026-12-11

Unlocked package version `04tNS000000etfJYAQ`. Fixes for the second round of testing in five real-world
orgs (v0.2.1 explained 1,620 of 1,638 user and record pairs there) and for the edge cases that
round tried through the agent action.

### Fixed

- **The action could explain the wrong person.** Asked about an inactive user by name, it searched
  active users only and explained an active namesake without saying so. It now searches inactive
  users too, and lists every match, marking inactive ones, when a name is ambiguous.
- View All and Modify All on Account were passed to Contacts controlled by their Account, which
  Salesforce doesn't do; the same wrong grant opened Tasks on those Contacts (ADR 015). A regression
  from 0.2.0.
- Modify All on an activity's related object opens the activity for reading only; editing or
  deleting someone else's Task or Event needs a role above its owner (ADR 015, superseding that part
  of ADR 010).
- Converted Leads: reading and editing need View and Edit Converted Leads, even with Modify All Data
  (ADR 016).
- Campaigns: where Salesforce denies an edit or delete that the user's permissions should allow, and
  the user isn't a Marketing User (a checkbox on the user record), the blocker says so (ADR 016).
  Automated Process users follow this rule and the converted-Lead rule too.
- Reports, Dashboards, Documents, files, Attachments, Notes, Email Messages, Campaign Members and
  Price Books are refused with where their access comes from, instead of being explained with a
  made-up org-wide default or called setup objects.
- Narration: a denial the engine can't explain now lists the reasons it found, so the reader can see
  which one Salesforce doesn't honour (in the agent's text and on screen). "Full access access" is
  gone, and the Read/Write/Transfer default is offered only for Leads and Cases.
- Wording for activities: the read reason no longer says a Task's read permission "comes from every
  user" (an agent repeated it as "Tasks can be read by all users"), and an activity's blocker no
  longer mentions an org-wide default, which activities don't have.
- The action's description says it answers a handful of records per call (about 6 to 9).

## [0.2.1] - 2026-12-11

Unlocked package version `04tNS000000esCzYAI`. Fixes for what testing 0.2.0 in a Developer Edition found,
with standard objects and every active user in the org, Salesforce's own system users included.

### Fixed

- A Task or Event opens through its related records only when the user can read every one of them:
  Read permission on the related object, plus sharing. 0.2.0 credited access through any one related
  record, by sharing alone, so a user with no permission on Opportunity was told they could read a
  Task on an Opportunity (ADR 013, superseding the read rule of ADR 010). The Read blocker now names
  the related record the user can't read, and why.
- Salesforce's Automated Process users (_Automated Process_, _Data.com Clean_) have full access to
  every record; 0.2.0 reported all of it as unexplained (ADR 014).
- Object labels take the right article: "an Account", "an Event", not "a Account".
- The note on incomplete reasons named v0.1 and said "this access comes from" even when Salesforce
  was denying access.

### Added

- `scripts/demo/seed-standard-records.apex` and `scripts/demo/check-standard.sh`: standard-object
  records owned by the demo users, and a comparison with Salesforce for every active user in the org.

## [0.2.0] - 2026-12-10

Unlocked package version `04tNS000000eqfpYAA`. Fixes for the gaps found by testing 0.1 in five
real-world orgs. 280 of 280 demo verdicts agree, in a scratch org and in a Developer Edition
with this version installed.

### Added

- Partner and customer users get the external org-wide default, guests none (ADR 009).
- Tasks and Events: read through the related record (`WhatId`) or person (`WhoId`); edit and
  delete as owner, above the owner, or with Modify All on the related object; Edit Tasks and Edit
  Events permissions (ADR 010).
- Master-detail children: edit and delete with Edit on the master, or Read when the relationship
  allows writes with Read on the master; View All and Modify All on the master's object (ADR 011).
- Read/Write/Transfer is its own level; a Public Read/Write/Transfer default allows deleting.
- Groups: manager groups, roles and internal subordinates, All Partner Users, All Customer Portal
  Users.
- `salesforceMaxAccess`: Salesforce's maximum access in words.
- A field's verdict says when the object permission, not field-level security, is what blocks it.
- A hint that _Grant Access Using Hierarchies_ is probably off, when that is the only explanation
  for a disagreement on a custom object.
- Demo: Demo Milestone and Demo Expense (master-detail children, one for each write setting) and two
  Tasks; the agreement check covers 280 verdicts.
- `agent/main/default/genAiFunctions/Explain_Record_Access`: the agent action definition for
  `ExplainRecordAccessAction`, tested live in a Developer Edition with Agentforce (2026-12-10).
- `docs/agentforce.md`: the tested setup and a real agent transcript.

### Fixed

- Inactive users were credited with their sharing; Salesforce gives them no access.
- Where Salesforce grants access the engine can't explain, other levels no longer say that no
  sharing reaches the user (ADR 012).
- Setup objects (User, Profile, PermissionSet and others), custom settings and custom metadata are
  refused with a clear message instead of explained with a made-up default.
- `ExplainRecordAccessAction` answers every request even when one fails, asks for a user and a
  record when either is blank, and reads roles, groups and permissions once per call.
- `scripts/demo/check-agreement.apex` runs one record type at a time, under the SOQL limit.
- `scripts/demo/seed-users.apex` failed in Developer Edition orgs with `LICENSE_LIMIT_EXCEEDED`:
  demo users no longer take a Salesforce CRM Content feature licence.

## [0.1.1] - 2026-12-08

### Added

- Permission set **Access Explainer Agent Runner** for the Einstein Agent user an agent runs as.
  Salesforce won't assign Access Explainer User to that licence, because it grants View Setup
  (ADR 008).
- `agent/`: an Agent Script authoring bundle with a Record Access subagent wired to the Explain
  Record Access action. It compiles with `sf agent validate authoring-bundle`.

### Fixed

- `docs/agentforce.md` told admins to assign Access Explainer User to the agent's user, which
  Salesforce rejects.

## [0.1.0] - 2026-12-07

The first released unlocked package version (`04tNS000000e5SPYAY`).

### Added

- `RecordAccessExplainer`: explains why a user can or can't read, edit or delete a record, from
  object permissions (including View All, Modify All, View All Data and Modify All Data),
  ownership, queue ownership, org-wide defaults, the role hierarchy, share rows (manual, sharing
  rule, team, territory, Apex sharing reasons), Account sharing for Cases, Contacts and
  Opportunities, and parent records (Controlled by Parent and master-detail).
- Field-level security for one field, with the profiles and permission sets that grant it.
- Every verdict is Salesforce's own (`UserRecordAccess`, `UserFieldAccess`); each level reports
  whether the engine's reasons agree with it.
- `RecordAccessSoqlFacts` reads the org; `RecordAccessFacts` lets tests use an in-memory org.
- `RecordAccessExplainerService`: requires the `Access_Explainer_User` custom permission and never
  shows record names the viewer can't see.
- Lightning web components: `accessExplainer` for record pages and `accessExplainerApp` for the
  Access Explainer app page and tab.
- `ExplainRecordAccessAction`: an invocable action for Agentforce and Flow that answers in plain
  English (`RecordAccessNarrator`).
- Permission set `Access_Explainer_User`.
- Demo metadata and scripts (`demo/`, `scripts/demo/`) that build a private object with sharing
  rules, a queue, roles and users, and check the engine against Salesforce for every pair.
- CI: Prettier, LWC Jest, Salesforce Code Analyzer, and Apex tests in a fresh scratch org with a
  90% coverage gate.
- Architecture decision records 001 to 007.

[Unreleased]: https://github.com/akshit-1313/access-explainer/compare/v0.3.0...HEAD
[0.3.0]: https://github.com/akshit-1313/access-explainer/compare/v0.2.2...v0.3.0
[0.2.2]: https://github.com/akshit-1313/access-explainer/compare/v0.2.1...v0.2.2
[0.2.1]: https://github.com/akshit-1313/access-explainer/compare/v0.2.0...v0.2.1
[0.2.0]: https://github.com/akshit-1313/access-explainer/compare/v0.1.1...v0.2.0
[0.1.1]: https://github.com/akshit-1313/access-explainer/compare/v0.1.0...v0.1.1
[0.1.0]: https://github.com/akshit-1313/access-explainer/releases/tag/v0.1.0
