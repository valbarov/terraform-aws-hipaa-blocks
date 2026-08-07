# ADR-0002: Compliance invariants are hardcoded, not variables

**Status:** accepted · **Date:** 2026-08-06

## Context

Terraform module culture defaults to exposing everything as a variable — flexibility reads
as quality. For compliance infrastructure this is backwards: every toggle on a required
control is a misconfiguration waiting for a hurried Friday `tfvars` edit, and every default
that *can* be overridden eventually is. The breach reports that begin "the bucket was
temporarily made public" and "encryption was disabled in staging and staging had production
data" are this failure mode.

## Decision

Attributes the Security Rule requires are set to their compliant values with **no variable**:

- `storage_encrypted = true`, KMS key always customer-managed and always required
- `publicly_accessible = false` on data stores; no public-IP option on tasks
- `rds.force_ssl = 1`; TLS-only bucket policies; HTTPS-only listeners with a TLS 1.2+ floor
- `enable_log_file_validation = true`; log encryption always on
- deletion protection and versioning on by default where the resource supports them

Where a compliant deployment may legitimately vary a value above a floor, the variable
carries a `validation` block enforcing the floor (e.g. `backup_retention_period >= 7`,
`az_count >= 2`), with the citation in the error message.

Addressable specifications (encryption at rest/in transit) are treated as required — on a
modern cloud there is no credible "not reasonable and appropriate" argument
([hipaa-principles.md §2](../hipaa-principles.md)).

## Consequences

- ✚ A resource deployed from these blocks cannot be quietly degraded below the bar; drifting
  it requires editing module source, which is visible in review.
- ✚ Reviewers audit *absence*: no toggle means nothing to check on every deployment.
- ▬ Genuinely exotic setups (e.g. an intentionally public dataset bucket) are simply not
  served by these blocks. Accepted — use a different tool for non-PHI resources; this
  repository's narrow scope is its value.
- ▬ Some checkov/tflint findings can't be "fixed" by exposing a variable and must be
  suppressed with inline justification. Accepted: documented suppressions are better audit
  evidence than configurable controls.
