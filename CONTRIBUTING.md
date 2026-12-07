# Contributing to Access Explainer

Thanks for your interest. Access Explainer is maintained by one person, so please read this before
opening a pull request.

## Scope comes first

The tool answers one question: why can (or can't) this user see or edit this record or field?
Every change must help answer it more completely or more clearly. Editing access, bulk reports,
permission-set management and org audits are out of scope. For anything bigger than a small fix,
open an issue first.

The most useful contributions are mechanisms the engine doesn't explain yet (see the roadmap in
the README), each checked against Salesforce's own verdict.

## Development setup

You need:

- Node.js at the version pinned in `package.json` (`volta.node`). [Volta](https://volta.sh)
  switches to it automatically.
- The Salesforce CLI (`sf`), at the version installed in `.github/workflows/ci.yml`.
- Java 11 or later, for Salesforce Code Analyzer.
- A Dev Hub org for scratch orgs. A free Developer Edition or Trailhead Playground works.

```sh
npm ci   # Prettier, the Apex plugin, LWC Jest and the pre-commit hook
sf org create scratch --definition-file config/project-scratch-def.json --alias dev \
  --duration-days 7 --target-dev-hub <your-dev-hub>
sf project deploy start --source-dir force-app --target-org dev
sf apex run test --code-coverage --wait 10 --target-org dev
npm run test:unit
npm run prettier:verify
sf code-analyzer run --workspace . --view table
```

To check the engine against real sharing rules, build the demo org (see
[docs/demo.md](docs/demo.md)) and run `scripts/demo/check-agreement.sh`.

## Conventions

- API version 67.0, in `sfdx-project.json` and every `-meta.xml`.
- There is no namespace, so every name must be specific to this tool (`RecordAccessExplainer`),
  never a generic word such as `Util` or `Service`.
- New sharing logic gets a scenario in `RecordAccessExplainerTest` (fixed answers, in-memory org)
  and, where Apex tests can create it, an agreement check in `RecordAccessSoqlFactsTest`.
- Reasons never contain record names (ADR 003).
- Every `Assert` call has a message. CI requires org-wide Apex coverage of at least 90%, and Jest
  coverage of at least 90%.
- Queries in `RecordAccessSoqlFacts` state `WITH SYSTEM_MODE` (or `AccessLevel.SYSTEM_MODE`), so
  the intent is explicit.
- No new dependency without agreeing it in an issue first.

## Pull requests

1. Branch from `main`, with one change per pull request.
2. Fill in the pull request template, and add a line under `Unreleased` in `CHANGELOG.md`.
3. Both CI checks must pass: `static-analysis` (Prettier, LWC Jest and Salesforce Code Analyzer)
   and `scratch-org-tests` (deploy and Apex tests in a fresh scratch org).
4. Pull requests are squash-merged. Write the title in
   [Conventional Commits](https://www.conventionalcommits.org) style, such as `feat: …` or `fix: …`.

## Pull requests from forks

The scratch-org job needs this repository's Dev Hub credential, which GitHub doesn't give to
workflows triggered from forks, so on a fork pull request that job is skipped. A maintainer pushes
the branch to this repository and runs the full workflow before merging. The workflow never uses
`pull_request_target`, which would hand the credential to untrusted code.

## Reporting security problems

Don't open a public issue. Follow [SECURITY.md](SECURITY.md) instead.
