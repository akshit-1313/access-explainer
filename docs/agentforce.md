# Using Access Explainer with Agentforce

The package includes an invocable Apex action, **Explain Record Access**
(`ExplainRecordAccessAction`), that answers in plain English. It takes a user (Id, username or full
name), a record Id and, optionally, a field API name; it refuses ambiguous names instead of
guessing, and says when reasons are incomplete.

**Tested live on 2026-12-10** in a free Developer Edition org with Agentforce, with v0.1.1 installed
from its package link. The agent called the action and answered correctly (transcript below).

## Set it up (the path that was tested)

1. Install the package and assign **Access Explainer User** to yourself. Assign **Agent Platform
   Builder** to yourself too, if you don't have it.
2. Create an agent. In Agentforce Builder, or from the CLI:

   ```sh
   sf agent generate agent-spec --type internal --role "Explain why a user can or can't read, edit or delete a record or field." \
     --company-name "<your company>" --company-description "<one line>" --max-topics 1 \
     --output-file specs/accessExplainerAgent.yaml --target-org <org>
   sf agent create --spec specs/accessExplainerAgent.yaml --name "Access Explainer" \
     --api-name Access_Explainer --target-org <org>
   ```

   Salesforce generates one topic and an agent user (`access_explainer@….ext`, profile _Einstein
   Agent User_).

3. Deploy the action definition in `agent/main/default/genAiFunctions/Explain_Record_Access`:

   ```sh
   sf project deploy start --source-dir agent/main/default/genAiFunctions --target-org <org>
   ```

4. Make that action the topic's only action, with instructions such as _"For any question about
   whether or why a user can or can't see, edit or delete a record or field, call Explain Record
   Access with the user's name or Id and the record Id. If either is missing, ask for it. Never
   guess about access."_ and _"Repeat the action's Explanation in full; don't add reasons it didn't
   give."_ In Agentforce Builder: open the topic, replace its actions. As metadata: retrieve the
   topic's `GenAiPlugin`, replace its `genAiFunctions` and `genAiPluginInstructions`, deploy it.
5. Assign **Access Explainer Agent Runner** to the agent user, plus read access to the objects it
   should explain. The Einstein Agent licence can't take Access Explainer User (it grants View
   Setup), see [ADR 008](adr/008-agent-user-permission-set.md).
6. Activate and try it:

   ```sh
   sf agent activate --api-name Access_Explainer --target-org <org>
   sf agent preview start --api-name Access_Explainer --target-org <org>   # prints a session Id
   sf agent preview send --api-name Access_Explainer --session-id <id> \
     --utterance "Why can't Priya Demo edit the project a00…?" --target-org <org>
   ```

## What the agent said

In the Developer Edition, with the demo data (`docs/demo.md`):

> **Why can't Priya Demo edit the project a00…CnQAO?**
>
> Priya Demo can read the Demo Project (a00…CnQAO) but cannot edit or delete it. Can Read: Priya
> has Read permission on the Demo Project because of a permission set called "Demo Project
> Access." Additionally, a sharing rule grants the public group "Demo Support Team" Read access,
> and Priya is a direct member of this group. Cannot Edit: Editing the record requires Edit
> sharing access, but the sharing rule only provides Read access. Cannot Delete: Deleting the
> record requires full access, such as ownership, being in a role above the owner, membership in
> the owning queue, or having the "Modify All" permission.

> **How can Maya Demo delete project a00…CoQAO? She doesn't own it.**
>
> Maya Demo can delete the Demo Project … her role, "Demo CEO," is above the owner's role, "Demo
> Rep" (Rahul Demo), in the role hierarchy. This gives her full access to the record.

> **Can Rahul Demo edit the Budget\_\_c field on project a00…CqQAO?**
>
> Rahul Demo can edit the Budget\_\_c field … through the "Demo Project Budget Editor" permission
> set. However, Rahul cannot edit the Demo Project record itself … Rahul only has Read access
> through a manual share.

Each answer matches the engine's verdicts in the demo agreement check. Records appear as Ids
because the agent user can't read them, which is ADR 003 working as designed.

## What didn't work, and why

- **Action schemas with extra annotations.** Input or output schemas carrying
  `lightning:isPersonalInformation`, `unevaluatedProperties` or `copilotAction:*` keys failed to
  deploy with "An unexpected error occurred". Plain JSON schemas (`title`, `description`,
  `lightning:type`, `required`) deploy and work; that's what `agent/` holds.
- **Agent Script publishing.** The bundle in `agent/main/default/aiAuthoringBundles` compiles
  (`sf agent validate authoring-bundle` passes), but `sf agent publish authoring-bundle` got HTTP
  404 from the Agent Script authoring API, both in an Agentforce scratch org and in this Developer
  Edition. Agent Script is beta; the bundle is kept for when the API is available to the org. Its
  template also compiles to a service agent (`EinsteinServiceAgent`).
