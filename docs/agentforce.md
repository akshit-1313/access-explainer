# Using Access Explainer with Agentforce

The package includes an invocable Apex action, **Explain Record Access**
(`ExplainRecordAccessAction`), that answers in plain English. Agentforce can call it, so an admin or
support lead can ask an agent questions like:

- "Why can't Priya edit case 00001042?"
- "Who gave Rahul access to this account?" (with the record open)
- "Can Arjun see the Budget field on project a01…?"

The action takes a user (Id, username or full name), a record Id and, optionally, a field API name.
It refuses ambiguous names instead of guessing, and says when reasons are incomplete.

## The agent's user needs its own permission set

An agent runs its actions as its **agent user**, a user with the _Einstein Agent_ licence. That
licence can't have _View Setup and Configuration_, so the **Access Explainer User** permission set
can't be assigned to it (Salesforce rejects the assignment). Assign **Access Explainer Agent
Runner** instead: it grants only the custom permission and the action's Apex class. See
[ADR 008](adr/008-agent-user-permission-set.md).

This was checked on 2026-12-08 in an Agentforce-enabled scratch org: running as an Einstein Agent
user with only that permission set, the action returned the same explanation as the UI. Because the
agent user usually can't read the records it explains, answers show record Ids instead of names
(ADR 003).

## Option 1: Agent Script (Agentforce DX)

`agent/` holds an authoring bundle, `Access_Explainer_Agent`, with a **Record Access** subagent
wired to the action. It compiles: `sf agent validate authoring-bundle` passed against Salesforce's
compiler.

1. Install the package. Assign **Access Explainer User** to yourself.
2. Create the agent user (Setup > Users, profile _Einstein Agent User_) and assign it **Access
   Explainer Agent Runner**, plus read access to the objects it should explain.
3. In `agent/main/default/aiAuthoringBundles/Access_Explainer_Agent/Access_Explainer_Agent.agent`,
   set `default_agent_user` to that user's username.
4. Validate and publish. `agent publish` looks in the default package directory, so publish with
   `agent` set as the default in `sfdx-project.json` (and set it back afterwards):

   ```sh
   sf agent validate authoring-bundle --api-name Access_Explainer_Agent --target-org <org>
   sf agent publish authoring-bundle --api-name Access_Explainer_Agent --target-org <org>
   sf agent activate --api-name Access_Explainer_Agent --target-org <org>
   sf agent preview --api-name Access_Explainer_Agent --target-org <org>
   ```

Publishing needs an org where Agentforce authoring is enabled, such as the free
[Developer Edition with Agentforce](https://developer.salesforce.com/signup). In a scratch org with
the `Einstein1AIPlatform` feature, the script compiled but publishing returned 404 from the
authoring API, and the older `sf agent create` refused with "User doesn't have access to agent",
even with the Agentforce permission sets and licences assigned.

## Option 2: Agentforce Builder

1. Steps 1 and 2 above.
2. **Setup > Agentforce Assets > Topics > New Topic.** Name it `Record access questions`, with the
   classification description _"Questions about why a user can or can't see, edit or delete a
   record or field."_ and the instruction _"Always use the Explain Record Access action and repeat
   its explanation; never guess about access."_
3. On the topic's **This Topic's Actions** tab, add the **Explain Record Access** Apex action. Show
   **Explanation** in the conversation.
4. Add the topic to your agent in Agentforce Builder, set its agent user, and activate it.

## What the agent says

The answer comes from `RecordAccessNarrator`. Called with the user's name in the demo org
(`docs/demo.md`):

> Priya Demo can read Demo Project "Rahul - private roadmap", can't edit it, and can't delete it.
> Can read because: Read permission on Demo Project comes from permission set Demo Project Access.
> A sharing rule gives the public group Demo Support Team Read access, and Priya Demo is in it
> (a direct member).
> Can't edit: Edit needs Edit sharing access. Sharing gives only Read access.
> Can't delete: Deleting a Demo Project needs full access: ownership, a role above the owner,
> membership of the owning queue, or Modify All. Sharing gives only Read access.
> Priya Demo can see the Budget field and can't edit it. Read access comes from permission set
> Demo Project Access.

When some access can't be explained (for example a territory), the answer says so rather than
inventing a reason.
