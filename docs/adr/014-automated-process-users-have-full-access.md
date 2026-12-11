# 014. Salesforce's Automated Process users have full access

- **Status:** Accepted
- **Date:** 2026-12-11

## Context

Every org has system users of user type `AutomatedProcess` (_Automated Process_, _Data.com Clean_)
that run platform automation. In a Developer Edition, `UserRecordAccess` gave both of them full
access to every record checked: Accounts, a Contact, an Opportunity, a Case, a Lead, Tasks, an Event
and five Demo Projects with a Private default. They have no permission sets, and no sharing reaches
them, so the engine reported every one of those verdicts as unexplained.

## Decision

A user of type `AutomatedProcess` gets full access on every level and edit on every field, with one
reason: the user type, _"which Salesforce gives full access to every Account, with no sharing or
object permission behind it."_ An inactive one still gets no access.

## Consequences

- The reason states what Salesforce does, not why: Salesforce documents these users as system users
  but not their record access. The verdict still comes from Salesforce, so if an org restricts one,
  the comparison reports it (ADR 001).
- Other Salesforce-managed users are not special-cased. The _Platform Integration User_ (type
  `CloudIntegrationUser`) has View All on Case from a Salesforce-managed permission set, yet
  Salesforce denies it Case records; the engine reports that one as an unexplained denial rather than
  guess at a rule.
