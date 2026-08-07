# ADR-0001: Pluggable blocks, not a monolithic HIPAA stack

**Status:** accepted · **Date:** 2026-08-06

## Context

Most public "HIPAA on AWS" references ship a single root module or CloudFormation stack that
deploys one opinionated architecture. Real applications vary by shape
([common-shapes.md](../common-shapes.md)): a document-intake system has no relational
database; a worker fleet has no load balancer; every team already owns account-level tooling
or doesn't. A monolith forces consumers to either deploy resources they don't need (cost,
attack surface, audit noise) or fork and gut the template (losing upgradability — the usual
outcome).

## Decision

Ship independent modules ("blocks") with a shared contract ([conventions.md](../conventions.md)),
composed by the **consumer's** root module through explicit output→input wiring. Blocks never
call each other and never discover each other via data sources. Examples demonstrate
composition; consumers copy an example and delete what they don't need.

## Consequences

- ✚ Consumers deploy exactly the controls their shape requires; unused blocks cost nothing.
- ✚ `terraform plan` in the consumer's root module shows the entire architecture — no wiring
  hidden inside nested module calls. For infrastructure whose purpose is auditability, this
  transparency is itself a feature.
- ✚ Blocks version and evolve independently behind stable interfaces.
- ▬ Consumers write more explicit wiring than a monolith would require. Accepted: the wiring
  *is* the architecture documentation, and the examples make the cost a copy-paste.
- ▬ Nothing prevents a consumer from omitting a block they genuinely need (e.g. skipping
  `baseline`). Mitigated by the compliance matrix showing which citations each block covers —
  an omission is visible as an uncovered row, not silent.
