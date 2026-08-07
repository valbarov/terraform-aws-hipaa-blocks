# backup

The §164.308(a)(7) contingency block: an AWS Backup vault encrypted with its own
backup-purpose CMK, daily + weekly plans, and **tag-based selection** — any resource tagged
`backup = "true"` is covered, which the `rds-postgres` block (and anything else you tag)
opts into automatically. Cross-cutting by design: one plan covers resources from any block.

Two opt-in escalations:

- **Vault Lock** (`enable_vault_lock`) — governance-mode WORM on recovery points; the
  backup that survives ransomware is the one a compromised credential couldn't delete.
- **Cross-region copy** (`cross_region_destination_vault_arn`) — point at a second
  deployment of this block in another region for regional DR.

A separate backup key (not the data key) means a compromised data-key grant cannot also
read recovery points — blast-radius separation, same logic as the kms block's purpose split.

## Usage

```hcl
module "backup" {
  source      = "github.com/valbarov/hipaa-aws-blocks//modules/backup?ref=v0.1.0"
  name_prefix = "myapp"
  kms_key_arn = module.kms.key_arns["backup"]
}
```

<!-- BEGIN_TF_DOCS -->
<!-- END_TF_DOCS -->

## HIPAA control mapping

| Citation | Safeguard | Type | How this module addresses it | What remains yours |
|---|---|---|---|---|
| 164.308(a)(7)(ii)(A) | Data backup plan | Required | Daily + weekly recovery points, 7-day validated floor, tag-based coverage that new resources join by tagging | Verifying coverage (untagged = unprotected); the written plan naming what must be recoverable |
| 164.308(a)(7)(ii)(B) | Disaster recovery plan | Required | Optional cross-region copies; vault survives source-resource deletion | The plan itself: failover runbooks, RTO/RPO, and above all **restore testing on a schedule** |
| 164.312(a)(2)(iv) | Encryption at rest | Addressable (treated as required) | Vault encrypted with a dedicated backup CMK | Key governance; who may restore (IAM on the vault) |
| 164.312(c)(1) | Integrity | Required | Optional Vault Lock makes recovery points undeletable through retention | Choosing to enable it, and getting retention right before you do |
