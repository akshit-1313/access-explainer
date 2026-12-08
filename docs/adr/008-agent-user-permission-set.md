# 008. A separate permission set for the agent user

- **Status:** Accepted
- **Date:** 2026-12-08

## Context

Agentforce runs an agent's actions as its agent user, which has the _Einstein Agent_ licence. The
v0.1.0 docs told admins to assign **Access Explainer User** to that user. Salesforce rejects the
assignment: _"The user license doesn't allow the permission: ViewSetup"_. Access Explainer User
grants _View Setup and Configuration_ and _View Roles and Role Hierarchy_ (ADR 003) because a
Minimum Access user couldn't read `User.UserRoleId` without them.

## Options

1. **Drop View Setup and View Roles from Access Explainer User.** Would break human users on
   restricted profiles, which ADR 003 fixed.
2. **A second, smaller permission set for agent users.** The custom permission and the action's
   class only.

## Decision

Option 2: **Access Explainer Agent Runner** (`Access_Explainer_Agent_Runner`), in the package from
v0.1.1. It was tested in an Agentforce-enabled scratch org: as an Einstein Agent user with only this
permission set, `ExplainRecordAccessAction` returned the same explanation as the UI, so the Einstein
Agent licence doesn't hide `User.UserRoleId` the way the Minimum Access profile does.

## Consequences

- Agent setup is one assignment that Salesforce accepts.
- The agent user usually can't read the records it explains, so its answers show record Ids rather
  than names (ADR 003 working as designed).
- If a future org hides role fields from agent users, the comparison with Salesforce's verdict
  (ADR 001) will surface it as unexplained access rather than a wrong answer.
