# Architecture decision records

Each record explains one structural decision: the context, the options considered, what was
decided, and what follows from it. A decision that changes later gets a new record that supersedes
the old one; old records are never rewritten.

| Record                                                                   | Decision                                                                   | Status                    |
| ------------------------------------------------------------------------ | -------------------------------------------------------------------------- | ------------------------- |
| [001](001-salesforce-verdict-is-the-answer.md)                           | Salesforce's verdict is the answer; the engine explains it                 | Accepted                  |
| [002](002-facts-behind-an-interface.md)                                  | Read the org through an interface; test the logic against an in-memory org | Accepted                  |
| [003](003-analysis-in-system-mode-behind-a-custom-permission.md)         | Analyse in system mode, gate it, never leak record data                    | Accepted                  |
| [004](004-org-wide-defaults-from-organization.md)                        | Standard objects' defaults come from Organization                          | Accepted                  |
| [005](005-field-ground-truth-by-durable-id.md)                           | Look up UserFieldAccess by FieldDefinition DurableId                       | Accepted                  |
| [006](006-unlocked-package-without-namespace.md)                         | Unlocked package, no namespace, specific names                             | Accepted                  |
| [007](007-role-hierarchy-assumed-for-custom-objects.md)                  | Assume role-hierarchy access; let the comparison catch exceptions          | Accepted                  |
| [008](008-agent-user-permission-set.md)                                  | A separate permission set for the agent user                               | Accepted                  |
| [009](009-org-wide-default-by-user-type.md)                              | Choose the org-wide default and implicit groups by user type               | Accepted                  |
| [010](010-activities-follow-their-related-record-for-reading.md)         | Tasks and Events follow their related record, for reading only             | Superseded by 013 and 015 |
| [011](011-master-detail-children-are-written-through-their-master.md)    | Edit and delete master-detail children through their master                | Accepted                  |
| [012](012-blockers-stay-truthful-when-salesforce-disagrees.md)           | Keep blockers truthful when Salesforce disagrees                           | Accepted                  |
| [013](013-activities-need-every-related-record-readable.md)              | An activity opens through its related records only if all are readable     | Accepted                  |
| [014](014-automated-process-users-have-full-access.md)                   | Salesforce's Automated Process users have full access                      | Accepted                  |
| [015](015-parent-overrides-reach-detail-records-only.md)                 | View All and Modify All on a parent reach master-detail children only      | Accepted                  |
| [016](016-object-specific-rules-converted-leads-and-campaigns.md)        | Two object-specific rules: converted Leads and Campaigns                   | Accepted                  |
| [017](017-groups-queues-and-territories-pass-access-up-the-hierarchy.md) | Groups, queues and territories pass access up the role hierarchy           | Accepted                  |
| [018](018-restriction-rules-override-userrecordaccess.md)                | Restriction rules override UserRecordAccess                                | Accepted (amends 001)     |
| [019](019-partner-and-customer-users.md)                                 | Partner and customer users: own records, sharing sets and activities       | Accepted                  |

Template: [000-template.md](000-template.md).
