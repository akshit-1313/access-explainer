# Architecture decision records

Each record explains one structural decision: the context, the options considered, what was
decided, and what follows from it. A decision that changes later gets a new record that supersedes
the old one; old records are never rewritten.

| Record                                                           | Decision                                                                   | Status   |
| ---------------------------------------------------------------- | -------------------------------------------------------------------------- | -------- |
| [001](001-salesforce-verdict-is-the-answer.md)                   | Salesforce's verdict is the answer; the engine explains it                 | Accepted |
| [002](002-facts-behind-an-interface.md)                          | Read the org through an interface; test the logic against an in-memory org | Accepted |
| [003](003-analysis-in-system-mode-behind-a-custom-permission.md) | Analyse in system mode, gate it, never leak record data                    | Accepted |
| [004](004-org-wide-defaults-from-organization.md)                | Standard objects' defaults come from Organization                          | Accepted |
| [005](005-field-ground-truth-by-durable-id.md)                   | Look up UserFieldAccess by FieldDefinition DurableId                       | Accepted |
| [006](006-unlocked-package-without-namespace.md)                 | Unlocked package, no namespace, specific names                             | Accepted |
| [007](007-role-hierarchy-assumed-for-custom-objects.md)          | Assume role-hierarchy access; let the comparison catch exceptions          | Accepted |

Template: [000-template.md](000-template.md).
