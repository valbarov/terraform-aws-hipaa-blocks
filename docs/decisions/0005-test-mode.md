# ADR-0005: `test_mode` — the single sanctioned escape hatch from destroy friction

**Status:** accepted · **Date:** 2026-08-09

## Context

ADR-0002 hardcodes the Security Rule's controls, and several of them are *destroy
friction* by design: RDS deletion protection and the mandatory final snapshot, versioned
buckets with no `force_destroy`, a backup vault that refuses deletion while it holds
recovery points. On a production PHI stack this friction is the point — deleting PHI
must take two deliberate steps and always leave a recovery path (164.312(c)(1)).

But the blocks also have to be *testable on real infrastructure*. Without an escape
hatch, tearing down a test deployment requires a manual sequence (disable deletion
protection via the CLI, empty four versioned buckets, purge recovery points, delete the
final snapshot afterwards). Experience with that sequence is how invariants actually
erode: people hand-edit state, script `aws` calls around Terraform, or fork the modules
and delete the hardcoded lines — and the fork drifts into production.

## Decision

Each block whose destroy is deliberately obstructed gains **one** boolean variable,
`test_mode`, default `false`:

| Block | What `test_mode = true` changes |
|---|---|
| `rds-postgres` | `deletion_protection = false`, `skip_final_snapshot = true`, `delete_automated_backups = true` |
| `s3-phi-bucket` | `force_destroy` on the PHI bucket and its access-log bucket |
| `baseline` | `force_destroy` on the audit bucket |
| `alb` | deletion protection forced off; `force_destroy` on the access-log bucket |
| `backup` | `force_destroy` on the vault (recovery points deleted with it) |
| `dynamodb` | deletion protection off (added after v0.4, same rules) |

Design rules, all load-bearing:

1. **One flag, loudly named.** Not per-control toggles: a name with `test` in it cannot
   be mistaken for tuning, and a single flag cannot be half-applied leaving destroy
   blocked anyway (which is what pushes people back to hand-editing).
2. **Default `false`, pinned by invariant tests** in both directions: the friction holds
   at defaults, and `test_mode` lifts all of it at once.
3. **Contradictions are refused at plan time.** `test_mode` with Object Lock or Vault
   Lock fails validation — a force-destroyable immutable store is a lie in one
   direction or the other.
4. **It removes friction, never protections that don't obstruct destroy.** Encryption,
   TLS floors, public-access blocks, audit logging and the rest are untouched: a
   test-mode stack is still a compliant-shaped stack, it is merely deletable.

## Consequences

- ✚ `terraform destroy` on a test stack completes with no manual steps and no orphaned
  billable resources (what remains: KMS keys in their mandatory pending-deletion window,
  service-linked roles, and the account-wide `RDSOSMetrics` group — all free or shared).
- ✚ The forbidden path (forking modules to delete hardcoded lines) loses its motivation.
- ▬ A production stack *could* be deployed with `test_mode = true`. Mitigations: the
  default, the name, the description on every variable, and the fact that review of a
  root module diff shows `test_mode = true` in plain text. This is the same residual
  risk ADR-0002 accepts for module-source edits, moved somewhere more visible.
- ▬ Flipping `test_mode` on an *existing* stack is itself a change to production-grade
  protections and must be treated as one; the variable descriptions say so.
