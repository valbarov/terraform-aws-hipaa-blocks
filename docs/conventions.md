# Conventions: the block contract

*Step 4 of the method. Every module in `modules/` obeys this contract; it is what makes the
blocks composable instead of merely adjacent. It fits on one page on purpose.*

## 1. Standard inputs

| Input | Type | Applies to | Notes |
|---|---|---|---|
| `name_prefix` | `string` | every block | All resource names start with it: `<name_prefix>-<block>-<purpose>` |
| `tags` | `map(string)` | every block | Merged into every taggable resource |
| `kms_key_arn` | `string` | every block encrypting data at rest | Always a *provided* key from the `kms` block — blocks never create their own data keys |
| `logs_kms_key_arn` | `string` | every block that emits logs | Logs are encrypted with the logs-purpose key, not the data key |
| `log_retention_days` | `number` | every block that emits logs | Default `2192` (six years — a convention mirroring §164.316(b)(2)(i), not a literal HIPAA log mandate; see [hipaa-principles.md §3](hipaa-principles.md)) |

## 2. Compliance invariants are not variables

If the Security Rule requires a control, the module hardcodes it. There is no
`storage_encrypted` variable, no `publicly_accessible` variable, no
`enable_log_file_validation` variable — those attributes are set to their compliant values
and cannot be unset without editing the module, which is exactly the friction intended.

Where a value may legitimately vary *above a compliance floor*, it is a variable **with a
`validation` block enforcing the floor**:

```hcl
variable "backup_retention_period" {
  type    = number
  default = 30
  validation {
    condition     = var.backup_retention_period >= 7
    error_message = "Automated backup retention below 7 days undermines the §164.308(a)(7) data backup plan; raise the value."
  }
}
```

Rationale and objection-handling: [ADR-0002](decisions/0002-hardcoded-compliance-invariants.md).

One sanctioned exception: blocks whose invariants deliberately obstruct `terraform destroy`
(deletion protection, final snapshots, non-force-destroyable buckets and vaults) carry a
single `test_mode` flag, default `false`, that lifts the destroy friction — and only the
destroy friction — for ephemeral test stacks. It never touches encryption, TLS, public-access
or audit controls, it refuses to combine with Object Lock / Vault Lock, and the invariant
tests pin both its default and its effect. Rationale: [ADR-0005](decisions/0005-test-mode.md).

## 3. Flat wiring

- Blocks never call other blocks (`module` blocks inside `modules/*` are forbidden).
- Blocks never discover each other's resources via data sources.
- All composition is explicit `output → input` in **your** root module.

One documented exception: `baseline` creates its own audit-log bucket internally instead of
consuming `s3-phi-bucket`, because audit-log buckets and PHI buckets need different policies
(service-principal writes, different lifecycle) and foundation blocks must stand alone.

## 4. Assembly is copy, not configuration

To build your stack: copy the closest `examples/*` directory into your repository as your
root module, delete the blocks your shape doesn't need, and pin the module sources:

```hcl
source = "valbarov/hipaa-blocks/aws//modules/network"
version = "0.4.0"
```

No wrapper module, no Terragrunt, no generator. The examples are the composition
documentation, and your root module remains yours to evolve.

## 5. Module anatomy

Every block is exactly:

```
modules/<block>/
├── main.tf         # resources
├── variables.tf    # inputs, validation floors
├── outputs.tf      # the wiring surface
├── versions.tf     # terraform >= 1.9, aws ~> 6.0
└── README.md       # what it builds + HIPAA control mapping table (required)
```

The README's control mapping table is part of the contract — fixed columns:

```
| Citation | Safeguard | Type | How this module addresses it | What remains yours |
```

No row may claim a safeguard is fully satisfied by code; the last column is never empty.

## 6. Versioning

One semver for the whole repository via git tags (`v0.1.0`). Consumers pin a registry
`version` (or `?ref=` on git sources).
Breaking a module's input/output surface is a major bump even if only one block changed.
