# Access Explainer

[![CI](https://github.com/akshit-1313/access-explainer/actions/workflows/ci.yml/badge.svg?branch=main&event=push)](https://github.com/akshit-1313/access-explainer/actions/workflows/ci.yml?query=branch%3Amain+event%3Apush)

_Why can (or can't) this user see this record?_

A free, open-source Salesforce tool that answers the question admins debug every day. Pick a user
and a record, optionally a field, and it shows whether the user can read, edit and delete it, and
**every reason why**: ownership, the org-wide default, the role hierarchy, sharing rules, manual
shares, queues, Account sharing, parent records, permission sets, profiles and field-level
security. Territories, groups that pass access up the role hierarchy, restriction rules and
partner and customer users are covered too. Ask it from a record page, from its own tab, or in plain
English through Agentforce.

> [!NOTE]
> **Status: v0.3.0 released** as an unlocked package. The API may still change before 1.0.

![Access Explainer explaining why Priya can read a private project through a sharing rule, but can't edit or delete it](docs/images/access-explainer.png)

## Why

Salesforce answers _whether_ a user has access (the Sharing Hierarchy button, `UserRecordAccess`),
but not _why_. Finding out means checking the owner, the role tree, every sharing rule, group and
queue membership, and every permission set, by hand. Commercial tools do this; the free one, Who
Sees What, is closed source.

## Honest by design

Access Explainer never decides the answer itself. Every verdict it shows is Salesforce's own
(`UserRecordAccess` for records, `UserFieldAccess` for fields). The engine works out the reasons
separately and compares: if they add up to Salesforce's verdict, the explanation is complete; if
not, it says so (for example, access through a territory it doesn't read yet) instead of inventing
a reason. See [ADR 001](docs/adr/001-salesforce-verdict-is-the-answer.md).

That comparison is also how it's tested. In the [demo org](docs/demo.md), with real sharing rules,
a queue, a manual share, a role hierarchy, View All, master-detail children and Tasks, the engine
agrees with Salesforce on **280 of 280** verdicts:

```text
User         Record                              Access Budget  Engine vs Salesforce
Arjun Demo   Maya - strategy                     R--    read    agrees  (View All permission set)
Priya Demo   Rahul - private roadmap             R--    read    agrees  (owner-based sharing rule)
Priya Demo   Rahul - public launch               RE-    read    agrees  (criteria-based sharing rule)
Priya Demo   Review backlog                      RED    read    agrees  (member of the owning queue)
Rahul Demo   Arjun - shared plan                 R--    edit    agrees  (manual share)
Priya Demo   Milestone: Rahul - private roadmap  R--            agrees  (Read on the master: no edit)
Arjun Demo   Expense: Maya - strategy            RED            agrees  (writes need only Read on the master)
Rahul Demo   Task: prepare launch                R--            agrees  (his project, someone else's Task)
...
Agreement: 280 of 280 verdicts (record Read/Edit/Delete, and the Budget field on projects).
```

Version 0.2.0 came out of testing 0.1 in five real-world orgs, where the comparison
flagged every place the engine was wrong: external users, activities, master-detail deletes,
inactive users and more. Each fix has a scenario test and, where the demo can show it, a row above.

Version 0.2.1 came out of testing 0.2.0 in a Developer Edition with standard objects (Accounts,
Contacts, Opportunities, Cases, Leads, Tasks, an Event) and every active user in the org, including
Salesforce's own Einstein Agent, integration and Automated Process users. That run found a wrong
rule for Tasks ([ADR 013](docs/adr/013-activities-need-every-related-record-readable.md)) and
unexplained access for Automated Process users ([ADR 014](docs/adr/014-automated-process-users-have-full-access.md)).
With 0.2.1 installed, `scripts/demo/check-standard.sh` agrees with Salesforce on **674 of 675**
verdicts there; the one exception is listed under [Not explained yet](#not-explained-yet).

Version 0.2.2 came out of a second round in the five real-world orgs, where 0.2.1 explained
1,620 of 1,638 user and record pairs (98.9%, up from 92.6% for 0.1.1). The 18 left came from four
wrong or missing rules: View All and Modify All on Account passed to Contacts, Modify All on an
activity's related object treated as opening editing
([ADR 015](docs/adr/015-parent-overrides-reach-detail-records-only.md)), converted Leads and the
Marketing User checkbox on Campaigns ([ADR 016](docs/adr/016-object-specific-rules-converted-leads-and-campaigns.md));
three more were the hierarchy hint working as designed. The same round found the agent action
explaining an active namesake when asked about an inactive user by name, which 0.2.2 fixes.

## What it explains

Record access needs two layers to agree: **object permissions** (may this user read, edit or delete
this kind of record at all?) and **sharing** (does this record reach them?).

| Layer              | Explained                                                                                                                                                                                                |
| ------------------ | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Object permissions | Read, Edit, Delete from the profile, permission sets and permission set groups; View All, Modify All                                                                                                     |
| System permissions | View All Data, Modify All Data                                                                                                                                                                           |
| Ownership          | Owner, queue owner (with how the user is in the queue), users above a queue member when the queue grants access up the hierarchy; inactive users get no access; Automated Process users get full access  |
| Org-wide default   | Private, Public Read Only, Public Read/Write, Read/Write/Transfer, Full Access, Controlled by Parent; the external default for partner and customer users, none for guests                               |
| Role hierarchy     | Above the owner; above a user, or a role, that a record was shared with; above a member of a group, queue or territory that passes access up the hierarchy (ADR 017)                                     |
| Share rows         | Manual shares, sharing rules (criteria and owner based), teams, territories (manual and rule-based associations), Apex sharing reasons                                                                   |
| Groups             | Public groups (nested), roles, roles and (internal) subordinates, queues, manager groups, territories and territories-and-below, All Internal Users, All Partner Users, All Customer Portal Users        |
| Parent records     | Contacts controlled by their Account, Account sharing for Cases, Contacts and Opportunities; master-detail children (edit and delete through the master, View All and Modify All on the master's object) |
| Activities         | Tasks and Events: read through the related record and person when the user can read every one of them; edit and delete as owner or above the owner                                                       |
| Partner, customer  | Their own Account and Contact; a sharing set named as the likely cause when a lookup points to their Account or Contact (ADR 019)                                                                        |
| Restriction rules  | Applied when the Tooling API is connected, because Salesforce's own verdict ignores them; two rules on one object hide every record; View All and Modify All Data exempt (ADR 018)                       |
| Special cases      | Converted Leads (View and Edit Converted Leads); Campaigns, which only Marketing Users (a checkbox on the user record) may edit; Salesforce's Automated Process users                                    |
| Fields             | Field-level security for one field, with the profiles and permission sets that grant read or edit, and the object permission it needs                                                                    |

Every reason names its source, for example _"A sharing rule gives the public group Demo Support
Team Read access, and Priya Demo is in it (a direct member)"_ or _"Edit permission on Case comes from
profile Standard User"_. When access is denied, it names what's missing instead.

## Install

Install the unlocked package, v0.3.0, from
[this link](https://login.salesforce.com/packaging/installPackage.apexp?p0=04tNS000000exqzYAA)
(use `test.salesforce.com` in place of `login.salesforce.com` for a sandbox), or with the CLI:

```sh
sf package install --package 04tNS000000exqzYAA --target-org <your-org> --wait 15
sf org assign permset --name Access_Explainer_User --target-org <your-org>
```

Then open the **Access Explainer** tab from the App Launcher. The package holds `force-app` only;
the demo org metadata in `demo/` is not part of it. [docs/releasing.md](docs/releasing.md)
describes how versions are built.

## Use it

Assign the **Access Explainer User** permission set to the people who should use it. It shows the
org's sharing design, so give it to admins and support leads, not everyone.

- **Access Explainer tab:** pick any user, paste a record Id, optionally name a field.
- **Record pages:** in Lightning App Builder, drag the **Access Explainer** component onto any
  record page; pick a user and, optionally, one of the record's fields.
- **Agentforce:** add the **Explain Record Access** action to an agent topic and ask _"Why can't
  Priya edit case 00001042?"_. Assign **Access Explainer Agent Runner** to the agent's user (the
  Einstein Agent licence can't take Access Explainer User). Tested live in a Developer Edition with
  Agentforce; the action definition is in `agent/`, and the setup and a real transcript are in
  [docs/agentforce.md](docs/agentforce.md).
- **Restriction rules (optional):** Salesforce's own verdict ignores restriction rules, and only the
  Tooling API can read them. Create a Named Credential called `Access_Explainer_Tooling` that points
  at your org, and the engine applies them; without it, the explanation says they weren't checked.
  See [docs/restriction-rules.md](docs/restriction-rules.md).
- **Flow and Apex:** the same action works in Flow. From Apex:

  ```apex
  RecordAccessExplanation explanation = RecordAccessExplainerService.explain(userId, recordId, 'Industry');
  String text = RecordAccessNarrator.narrate(explanation);
  ```

## Security

- Only users with the `Access_Explainer_User` custom permission can run an explanation; the
  permission set grants it.
- The analysis runs in system mode, because it has to read other users' sharing; every such query
  says `WITH SYSTEM_MODE`.
- Reasons never contain record names. The record's own name is read as the viewer, so someone who
  can't see the record sees only its Id.
- It only reads. Nothing in the package changes data.

See [ADR 003](docs/adr/003-analysis-in-system-mode-behind-a-custom-permission.md) and
[SECURITY.md](SECURITY.md).

## Not explained yet

These show up as _"Salesforce allows this, but no reason was found"_ (or the reverse), never as a
wrong reason:

- Experience Cloud sharing sets: named as the likely cause when a lookup points to the user's own
  Account or Contact, but never confirmed, because Salesforce doesn't let Apex read them
  ([ADR 019](docs/adr/019-partner-and-customer-users.md)); share groups aren't read at all
- Restriction rules, unless the Tooling API is connected
  ([docs/restriction-rules.md](docs/restriction-rules.md)); scoping rules don't change access, so
  there's nothing to explain
- Tasks and Events that Salesforce shows to partner and customer users: none are credited through
  their related records ([ADR 019](docs/adr/019-partner-and-customer-users.md))
- Which territory assignment rule put an Account in a territory (the share row says a rule did)
- In one real-world org, an administrator could edit two managed-package fields that field-level
  security gives them only Read on; the cause isn't known yet, and the field verdict shows the
  disagreement
- Shared activities: a Task related to several contacts is read through its main contact (`WhoId`)
  only
- Salesforce's _Platform Integration User_: Salesforce denies it Case records although a
  Salesforce-managed permission set gives it View All on Case
  ([ADR 014](docs/adr/014-automated-process-users-have-full-access.md))
- Custom objects with _Grant Access Using Hierarchies_ turned off: shown as a disagreement, with a
  hint that the setting is probably off ([ADR 007](docs/adr/007-role-hierarchy-assumed-for-custom-objects.md),
  [ADR 012](docs/adr/012-blockers-stay-truthful-when-salesforce-disagrees.md))

Setup objects without record sharing (users, profiles, permission sets, custom settings and
metadata) are refused with a message, not explained. So are objects whose access comes from
something the engine doesn't read yet, with where it comes from: Reports, Dashboards and Documents
(folder sharing), files (libraries and file sharing), Attachments, Notes and Email Messages (the
record they belong to), Campaign Members (their Campaign) and Price Books.

## How it's built

- **Engine:** `RecordAccessExplainer` combines the two layers from `RecordAccessFacts`, an
  interface with a real implementation (`RecordAccessSoqlFacts`) and an in-memory one for tests
  ([ADR 002](docs/adr/002-facts-behind-an-interface.md)).
- **Platform quirks it handles:** standard objects' defaults come from `Organization`, because
  `EntityDefinition` reports Contact wrongly ([ADR 004](docs/adr/004-org-wide-defaults-from-organization.md));
  `UserFieldAccess` is looked up by the field's `FieldDefinition` DurableId, because custom fields
  use Ids there ([ADR 005](docs/adr/005-field-ground-truth-by-durable-id.md)); Public Read/Write
  objects have no share rows, so ownership comes from `OwnerId`.
- **Tests:** 137 Apex tests (a scenario matrix against an in-memory org, real-data agreement tests,
  restriction rules against real records, and security tests), 94% coverage; 21 Jest tests for the
  components.
- **CI:** Prettier, LWC Jest and Salesforce Code Analyzer on every push and pull request; Apex tests
  in a fresh scratch org behind a 90% coverage gate.
- **Decisions:** [docs/adr](docs/adr/README.md).

## Prior art

- **Who Sees What** (AppExchange): free, read-only, traces the same mechanisms for a user. Closed
  source.
- **Salesforce's Sharing Hierarchy and "Why?" buttons**: show who has access, partly why, one
  record at a time, with no field-level security and no permission-set detail.
- [PSLab](https://github.com/OumArbani/PSLab): open-source permission analysis.
- [Salesforce Inspector Reloaded](https://github.com/tprouvot/Salesforce-Inspector-reloaded):
  developer tool for data and metadata, not access explanations.

What's different here: open source, record and field level in one answer, Salesforce's verdict as
the ground truth with gaps reported rather than guessed, and a plain-English Agentforce action.

## Contributing and security

See [CONTRIBUTING.md](CONTRIBUTING.md). Please report vulnerabilities privately, as described in
[SECURITY.md](SECURITY.md).

## Licence

[MIT](LICENSE)
