# Contributing

Thanks for your interest. A few ground rules keep this repository trustworthy as a
compliance reference:

## Non-negotiables

1. **Compliance invariants stay hardcoded.** PRs that turn a HIPAA-required control into a
   variable (e.g. making `storage_encrypted` a toggle) will be declined regardless of how
   reasonable the use case sounds — see
   [ADR-0002](docs/decisions/0002-hardcoded-compliance-invariants.md). If a control genuinely
   has a compliant variation, propose a `validation`-guarded variable with the compliance
   floor enforced.
2. **No third-party Terraform module dependencies**
   ([ADR-0003](docs/decisions/0003-no-community-module-dependencies.md)). Every resource in
   this repo must be readable and auditable in place.
3. **Every new resource updates the traceability.** If your change adds or alters a control,
   update the module README's HIPAA control mapping table and
   [docs/compliance-matrix.md](docs/compliance-matrix.md) in the same PR.
4. **Honesty over marketing.** Documentation never claims code alone achieves compliance.
   The "What remains yours" column is required in every control mapping row.

## Mechanics

- Run `pre-commit run --all-files` before pushing (installs: `pre-commit install`).
  CI runs the same checks: `terraform fmt`, `terraform validate`, `tflint`, `checkov`.
- Checkov suppressions must be inline with a justification:
  `#checkov:skip=CKV_AWS_xxx: <why this is acceptable here>`.
- New blocks follow the contract in [docs/conventions.md](docs/conventions.md):
  `name_prefix` + `tags` inputs, `kms_key_arn` for data at rest,
  `log_retention_days` + `logs_kms_key_arn` for anything that emits logs, flat wiring only.
- Keep examples deployable in a fresh account with nothing but valid credentials and
  (where noted) an ACM certificate ARN.
