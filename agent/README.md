# agent/

Agentforce metadata. Not part of the package. Setup: [docs/agentforce.md](../docs/agentforce.md).

- `genAiFunctions/Explain_Record_Access`: the agent action for `ExplainRecordAccessAction`, with
  plain input and output schemas. Deployed and tested live in a Developer Edition on 2026-12-10.
- `aiAuthoringBundles/Access_Explainer_Agent`: an Agent Script version of the agent. It compiles,
  but publishing returned 404 from the beta authoring API; set `default_agent_user` before
  publishing.
