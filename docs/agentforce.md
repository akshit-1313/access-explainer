# Using Access Explainer with Agentforce

The package includes an invocable Apex action, **Explain Record Access**
(`ExplainRecordAccessAction`), that answers in plain English. Agentforce can call it, so an admin or
support lead can ask an agent questions like:

- "Why can't Priya edit case 00001042?"
- "Who gave Rahul access to this account?" (with the record open)
- "Can Arjun see the Budget field on project a01…?"

The action's label and descriptions tell the agent when to call it and what to pass: a user (Id,
username or full name), a record Id, and optionally a field API name. It refuses ambiguous names
instead of guessing, and needs the same `Access_Explainer_User` permission set as the UI.

## Set it up

You need an org with Agentforce, such as the free
[Developer Edition with Agentforce](https://developer.salesforce.com/signup). Setup labels below are
as of Winter '27; if a screen differs, follow its own wording.

1. Install the package and assign **Access Explainer User** to yourself and to the agent's running
   user (for an employee agent, the people who use it).
2. **Setup > Agentforce Assets > Topics > New Topic.** Name it `Record access questions`, with
   the classification description _"Questions about why a user can or can't see, edit or delete a
   record or field."_ and the instruction _"Always use the Explain Record Access action and repeat
   its explanation; never guess about access."_
3. On the topic's **This Topic's Actions** tab, add the **Explain Record Access** Apex action. Mark
   **Explanation** as an output to show in the conversation.
4. **Setup > Agentforce Agents**, open your employee agent in Agentforce Builder, add the topic,
   and activate the agent.
5. In the Builder's conversation preview, ask "Why can't Priya edit project a01…?" and check that the
   action runs and that its answer matches the **Access Explainer** tab for the same user and
   record.

## What the agent says

The answer comes from `RecordAccessNarrator`, for example:

> Priya Demo can read Demo Project "Rahul - private roadmap", can't edit it, and can't delete it.
> Can read because: Read permission on Demo Project comes from permission set Demo Project Access.
> A sharing rule gives the public group Demo Support Team Read access, and Priya Demo is in it
> (a direct member).
> Can't edit: Edit needs Edit sharing access. Sharing gives only Read access.
> Can't delete: Deleting a Demo Project needs full access: ownership, a role above the owner,
> membership of the owning queue, or Modify All. Sharing gives only Read access.
> Priya Demo can see the Budget field and can't edit it. Read access comes from permission set
> Demo Project Access.

This is the action's real output for the demo org (`docs/demo.md`), called with the user's name.

When some access can't be explained (for example a territory), the answer says so rather than
inventing a reason.
