# 006. Unlocked package, no namespace, specific names

- **Status:** Accepted
- **Date:** 2026-12-07

## Context

Admins must trust a tool that reads their whole sharing setup, so they need to read its code.

## Decision

Ship as an unlocked package with no namespace and an MIT licence, the same model as
apex-resilience and Nebula Logger. With no namespace the subscriber's org is the namespace, so
every name is specific to this tool (`RecordAccessExplainer`, `Access_Explainer_User`), never a
generic word.

## Consequences

- Subscribers can read and debug every class.
- Names must be checked for collisions before they are added.
- The demo metadata (`demo/`) is a separate package directory without a package key, so it is
  never part of a version.
