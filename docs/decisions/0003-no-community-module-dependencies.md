# ADR-0003: No third-party Terraform module dependencies

**Status:** accepted · **Date:** 2026-08-06

## Context

The Terraform registry has excellent community modules (`terraform-aws-modules/*`) that
could implement most of these blocks in fewer lines. But this repository's product is not
resources — it is **auditable control implementations**. A consumer (or their assessor)
asking "where exactly is TLS forced on this database?" must get an answer that lives in this
repository, at a specific line, with a citation next to it — not "somewhere inside
terraform-aws-modules/rds v6.x, transitively." Community modules also churn: their surface
areas are enormous (hundreds of variables), their defaults change across majors, and each
upgrade would require re-auditing someone else's diff against the Security Rule.

## Decision

Every resource in `modules/*` is first-party HCL. No registry module dependencies,
transitive or direct. The rule applies to Terraform *code*, not development tooling —
pre-commit hooks, tflint rulesets, and checkov are dev-time dependencies that never touch
deployed infrastructure.

## Consequences

- ✚ Every control is readable in place; per-module READMEs can cite exact resources.
- ✚ Provider upgrades are audited once, here, against the compliance mapping.
- ✚ Small surface: blocks expose a dozen variables, not three hundred.
- ▬ We re-implement plumbing the community has solved (subnet math, endpoint boilerplate).
  Accepted: the plumbing is a one-time cost and small compared to the audit value.
- ▬ Fewer features than the community equivalents. Accepted by design — a block that does
  less, provably, beats a block that does everything, unverifiably.
