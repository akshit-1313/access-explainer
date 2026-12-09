# Changelog

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project
adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added

- `agent/main/default/genAiFunctions/Explain_Record_Access`: the agent action definition for
  `ExplainRecordAccessAction`, tested live in a Developer Edition with Agentforce (2026-12-10).
- `docs/agentforce.md`: the tested setup and a real agent transcript.

### Fixed

- `scripts/demo/seed-users.apex` failed in Developer Edition orgs with `LICENSE_LIMIT_EXCEEDED`:
  demo users no longer take a Salesforce CRM Content feature licence.

## [0.1.1] - 2026-12-08

### Added

- Permission set **Access Explainer Agent Runner** for the Einstein Agent user an agent runs as.
  Salesforce won't assign Access Explainer User to that licence, because it grants View Setup
  (ADR 008).
- `agent/`: an Agent Script authoring bundle with a Record Access subagent wired to the Explain
  Record Access action. It compiles with `sf agent validate authoring-bundle`.

### Fixed

- `docs/agentforce.md` told admins to assign Access Explainer User to the agent's user, which
  Salesforce rejects.

## [0.1.0] - 2026-12-07

The first released unlocked package version (`04tNS000000e5SPYAY`).

### Added

- `RecordAccessExplainer`: explains why a user can or can't read, edit or delete a record, from
  object permissions (including View All, Modify All, View All Data and Modify All Data),
  ownership, queue ownership, org-wide defaults, the role hierarchy, share rows (manual, sharing
  rule, team, territory, Apex sharing reasons), Account sharing for Cases, Contacts and
  Opportunities, and parent records (Controlled by Parent and master-detail).
- Field-level security for one field, with the profiles and permission sets that grant it.
- Every verdict is Salesforce's own (`UserRecordAccess`, `UserFieldAccess`); each level reports
  whether the engine's reasons agree with it.
- `RecordAccessSoqlFacts` reads the org; `RecordAccessFacts` lets tests use an in-memory org.
- `RecordAccessExplainerService`: requires the `Access_Explainer_User` custom permission and never
  shows record names the viewer can't see.
- Lightning web components: `accessExplainer` for record pages and `accessExplainerApp` for the
  Access Explainer app page and tab.
- `ExplainRecordAccessAction`: an invocable action for Agentforce and Flow that answers in plain
  English (`RecordAccessNarrator`).
- Permission set `Access_Explainer_User`.
- Demo metadata and scripts (`demo/`, `scripts/demo/`) that build a private object with sharing
  rules, a queue, roles and users, and check the engine against Salesforce for every pair.
- CI: Prettier, LWC Jest, Salesforce Code Analyzer, and Apex tests in a fresh scratch org with a
  90% coverage gate.
- Architecture decision records 001 to 007.

[Unreleased]: https://github.com/akshit-1313/access-explainer/compare/v0.1.1...HEAD
[0.1.1]: https://github.com/akshit-1313/access-explainer/compare/v0.1.0...v0.1.1
[0.1.0]: https://github.com/akshit-1313/access-explainer/releases/tag/v0.1.0
