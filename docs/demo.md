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

## Agreement check

`scripts/demo/check-agreement.sh` explains every demo user's access to every project, plus the
Budget field, and compares each verdict with Salesforce's own. The result recorded on 2026-12-07:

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

Agreement: 100 of 100 verdicts (record Read/Edit/Delete and the Budget field).
```

R, E and D are Salesforce's verdicts for read, edit and delete.

The same check on 2026-12-10, in a Developer Edition org with Agentforce and v0.1.1 installed from
its package link (not deployed from source), gave the same table: **100 of 100 verdicts agree**.
