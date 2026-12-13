# Demo org

`demo/` holds metadata that is never packaged: a private custom object with real sharing rules,
which Apex tests can't create. With the seed scripts it builds an org that shows every mechanism the
engine explains, and lets you check the engine against Salesforce for every user and record.

## Build it

```sh
sf org create scratch --definition-file config/project-scratch-def.json --alias demo \
  --duration-days 7 --target-dev-hub <your-dev-hub>
sf project deploy start --source-dir force-app --source-dir demo --target-org demo
sf apex run --file scripts/demo/seed-users.apex --target-org demo
sf apex run --file scripts/demo/seed-records.apex --target-org demo
scripts/demo/check-agreement.sh demo
```

A new Developer Edition scratch org has the licences the demo users need (1 Salesforce, 3
Salesforce Platform). The demo also runs in a Developer Edition org with the package installed
from its link: `sf project deploy start --source-dir demo`, then the two seed scripts. The seed
script turns off the Salesforce CRM Content feature licence for the demo users, because a
Developer Edition has only a few and the fourth user otherwise fails with
`LICENSE_LIMIT_EXCEEDED`.

## What's in it

| Setup                                                | Shows                                    |
| ---------------------------------------------------- | ---------------------------------------- |
| Demo Project, org-wide default Private               | Access only through the mechanisms below |
| Roles Demo CEO > Demo Manager > Demo Rep             | The role hierarchy                       |
| Maya (CEO), Arjun (Manager), Priya and Rahul (Reps)  | Four users at different levels           |
| Criteria rule: Status = Public, Edit to Support Team | A criteria-based sharing rule            |
| Owner rule: owned by Demo Rep, Read to Support Team  | An owner-based sharing rule              |
| Demo Support Team (Priya)                            | Public group membership                  |
| Demo Review Queue (Priya) owns "Review backlog"      | Queue ownership                          |
| Manual share of "Arjun - shared plan" to Rahul       | A manual share                           |
| Demo Project Auditor on Arjun                        | View All on an object                    |
| Budget: read for everyone, edit for Rahul            | Field-level security on a custom field   |
| Demo Milestone under each project (master-detail)    | Edit and delete need Edit on the project |
| Demo Expense under each project (master-detail)      | Writes need only Read on the project     |
| Tasks on two projects, owned by Rahul and Priya      | Activities: read through the project     |

## Agreement check

`scripts/demo/check-agreement.sh` explains every demo user's access to every demo record (projects
with their Budget field, milestones, expenses and Tasks) and compares each verdict with Salesforce's
own. The project rows, as first recorded on 2026-12-07:

```text
User         Project                  Access Budget  Engine vs Salesforce
Maya Demo    Arjun - shared plan      RED    read    agrees
Maya Demo    Maya - strategy          RED    read    agrees
Maya Demo    Rahul - private roadmap  RED    read    agrees
Maya Demo    Rahul - public launch    RED    read    agrees
Maya Demo    Review backlog           ---    read    agrees
Arjun Demo   Arjun - shared plan      RED    read    agrees
Arjun Demo   Maya - strategy          R--    read    agrees
Arjun Demo   Rahul - private roadmap  RED    read    agrees
Arjun Demo   Rahul - public launch    RED    read    agrees
Arjun Demo   Review backlog           R--    read    agrees
Priya Demo   Arjun - shared plan      ---    read    agrees
Priya Demo   Maya - strategy          ---    read    agrees
Priya Demo   Rahul - private roadmap  R--    read    agrees
Priya Demo   Rahul - public launch    RE-    read    agrees
Priya Demo   Review backlog           RED    read    agrees
Rahul Demo   Arjun - shared plan      R--    edit    agrees
Rahul Demo   Maya - strategy          ---    edit    agrees
Rahul Demo   Rahul - private roadmap  RED    edit    agrees
Rahul Demo   Rahul - public launch    RED    edit    agrees
Rahul Demo   Review backlog           ---    edit    agrees
(admin)      every project            RED    edit    agrees
```

The children and Tasks, added in v0.2.0, for the two reps (2026-12-10):

```text
User         Record                              Access Engine vs Salesforce
Priya Demo   Milestone: Rahul - private roadmap  R--    agrees  (Read on the project, so no edit)
Priya Demo   Milestone: Rahul - public launch    RED    agrees  (Edit on the project)
Priya Demo   Expense: Rahul - private roadmap    RED    agrees  (Read on the project is enough)
Priya Demo   Task: prepare launch                RED    agrees  (her own Task)
Priya Demo   Task: review roadmap                R--    agrees  (read through the project)
Rahul Demo   Milestone: Arjun - shared plan      R--    agrees  (manual Read share on the project)
Rahul Demo   Expense: Arjun - shared plan        RED    agrees  (Read on the project is enough)
Rahul Demo   Task: prepare launch                R--    agrees  (his project, Priya's Task)
Rahul Demo   Task: review roadmap                RED    agrees  (his own Task)

Agreement: 280 of 280 verdicts (record Read/Edit/Delete, and the Budget field on projects).
```

R, E and D are Salesforce's verdicts for read, edit and delete. Each user and record type runs as
its own anonymous Apex call, to stay under the SOQL limit. The same 280 of 280 came out in a
Developer Edition with v0.2.0 installed from its package (2026-12-10), and again with v0.2.1 (2026-12-11).

The same check on 2026-12-10, in a Developer Edition org with Agentforce and v0.1.1 installed from
its package link (not deployed from source), gave the same table: **100 of 100 verdicts agree** (the v0.1 demo, projects only).

## Standard objects and every user

`scripts/demo/seed-standard-records.apex` adds Accounts, Contacts (one private), an Opportunity, a
Case, a Lead, six Tasks and an Event, owned by the demo users. `scripts/demo/check-standard.sh`
then compares the engine with Salesforce for **every active user in the org**: the demo users, the
admins, and Salesforce's own Einstein Agent, integration and Automated Process users.

```sh
sf apex run --file scripts/demo/seed-standard-records.apex --target-org demo
scripts/demo/check-standard.sh demo          # add --why to print every reason
```

Run on 2026-12-11 with v0.2.1 installed from its package:

| Org                                            | Users | Agreement                         |
| ---------------------------------------------- | ----- | --------------------------------- |
| Developer Edition with Agentforce              | 15    | 674 of 675                        |
| Developer Edition scratch org                  | 11    | 494 of 495                        |
| Developer Edition, one user then made inactive | 1     | 65 of 65 (with the demo projects) |

The one disagreement in each org is Salesforce's _Platform Integration User_, which a
Salesforce-managed permission set gives View All on Case, but which Salesforce denies Case records.
The engine reports it as an unexplained denial rather than guess
([ADR 014](adr/014-automated-process-users-have-full-access.md)).

With v0.2.2 (2026-12-11), after the seed script gained a converted Lead and a Campaign: **783 of
784** in the Developer Edition with Agentforce (15 users), **615 of 616** in the scratch org, and 280
of 280 on the demo objects in both. The one disagreement is still the Platform Integration User.

This run is what found the Task rule in [ADR 013](adr/013-activities-need-every-related-record-readable.md):
v0.2.0 agreed on 529 of 630 verdicts in the same Developer Edition, and every disagreement was a Task
or Event read through a related record the user couldn't read, or an Automated Process user.

## Territories, groups, restriction rules and Experience Cloud

`config/sharing-scratch-def.json` builds a scratch org with territories and Experience Cloud turned
on. On 2026-12-13, on top of the demo above, it held:

- Account, Opportunity and Case defaults set to Private, internal and external
- a territory model (North > North East), activated from Apex by setting `Territory2Model.State`
  to `Activating`; Priya assigned to North East, Rahul to North; one Account in each territory
- six public groups with and without _Grant Access Using Hierarchies_, nested both ways and with
  the rep role as a member, each given Edit on a project of Maya's
- a Customer Community user on an Account, and a sharing set giving Edit on Cases whose Account is
  the user's Account
- restriction rules on Demo Project for Priya and Rahul, and a scoping rule for Rahul

Results with this version:

| Check                                                                                                                | Agreement  |
| -------------------------------------------------------------------------------------------------------------------- | ---------- |
| `check-agreement.sh` (demo objects, including the group experiments)                                                 | 400 of 400 |
| `check-standard.sh` (every active user, including the customer user)                                                 | 671 of 672 |
| Restriction rules: the engine's Read verdict against what each demo user could query (as that user, in an Apex test) | 44 of 44   |

The one standard-object disagreement is still the Platform Integration User. The restriction rules
were read with the Salesforce CLI and handed to the engine through
`RecordAccessRestrictionRules.definitionsOverride`, because the org had no `Access_Explainer_Tooling`
Named Credential. The original demo org still agrees on 280 of 280 and 615 of 616.

The customer user's two Cases stay unexplained by design: the engine names the sharing set as the
likely cause but can't read it to confirm (ADR 019).
