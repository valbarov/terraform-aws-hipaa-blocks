# backup

The §164.308(a)(7) contingency block: an AWS Backup vault encrypted with its own
backup-purpose CMK, daily + weekly plans, and **tag-based selection** — any resource tagged
`backup = "true"` is covered, which the `rds-postgres` and `s3-phi-bucket` blocks (and
anything else you tag) opt into automatically. Cross-cutting by design: one plan covers resources from any block.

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
  source      = "github.com/valbarov/hipaa-aws-blocks//modules/backup?ref=v0.2.0"
  name_prefix = "myapp"
  kms_key_arn = module.kms.key_arns["backup"]
}
```

<!-- BEGIN_TF_DOCS -->
## Requirements

| Name | Version |
|------|---------|
| terraform | >= 1.9 |
| aws | ~> 6.0 |

## Providers

| Name | Version |
|------|---------|
| aws | 6.58.0 |

## Resources

| Name | Type |
|------|------|
| [aws_backup_plan.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/backup_plan) | resource |
| [aws_backup_selection.by_tag](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/backup_selection) | resource |
| [aws_backup_vault.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/backup_vault) | resource |
| [aws_backup_vault_lock_configuration.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/backup_vault_lock_configuration) | resource |
| [aws_iam_role.backup](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role) | resource |
| [aws_iam_role_policy_attachment.backup](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role_policy_attachment) | resource |
| [aws_iam_role_policy_attachment.restore](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role_policy_attachment) | resource |
| [aws_iam_role_policy_attachment.s3_backup](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role_policy_attachment) | resource |
| [aws_iam_role_policy_attachment.s3_restore](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role_policy_attachment) | resource |
| [aws_iam_policy_document.backup_assume](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/iam_policy_document) | data source |

## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| kms\_key\_arn | ARN of the backup-purpose CMK (from the kms block) encrypting the vault. A separate backup key means a compromised data-key grant cannot also read recovery points. | `string` | n/a | yes |
| name\_prefix | Prefix for all resource names. | `string` | n/a | yes |
| cross\_region\_destination\_vault\_arn | ARN of a vault in another region to copy recovery points to (164.308(a)(7)(ii)(B) disaster recovery across regions). Null disables the copy. | `string` | `null` | no |
| daily\_retention\_days | Days to keep daily recovery points. | `number` | `35` | no |
| enable\_vault\_lock | Enable Backup Vault Lock in governance mode: recovery points cannot be deleted before their retention expires, even by administrators. Strong ransomware/insider posture; make sure retention values are right first — locked mistakes are expensive. | `bool` | `false` | no |
| selection\_tag | Resources carrying this tag key=value are backed up. The rds-postgres and s3-phi-bucket blocks tag themselves backup=true, so they are selected with the defaults. | <pre>object({<br/>    key   = string<br/>    value = string<br/>  })</pre> | <pre>{<br/>  "key": "backup",<br/>  "value": "true"<br/>}</pre> | no |
| tags | Tags merged into every taggable resource. | `map(string)` | `{}` | no |
| weekly\_retention\_days | Days to keep weekly recovery points. | `number` | `365` | no |

## Outputs

| Name | Description |
|------|-------------|
| backup\_role\_arn | ARN of the IAM role AWS Backup assumes. |
| plan\_id | ID of the backup plan. |
| vault\_arn | ARN of the backup vault — also usable as another region's cross\_region\_destination\_vault\_arn. |
| vault\_name | Name of the backup vault. |
<!-- END_TF_DOCS -->

## HIPAA control mapping

| Citation | Safeguard | Type | How this module addresses it | What remains yours |
|---|---|---|---|---|
| 164.308(a)(7)(ii)(A) | Data backup plan | Required | Daily + weekly recovery points, 7-day validated floor, tag-based coverage that new resources join by tagging | Verifying coverage (untagged = unprotected); the written plan naming what must be recoverable |
| 164.308(a)(7)(ii)(B) | Disaster recovery plan | Required | Optional cross-region copies; vault survives source-resource deletion | The plan itself: failover runbooks, RTO/RPO, and above all **restore testing on a schedule** |
| 164.312(a)(2)(iv) | Encryption at rest | Addressable (treated as required) | Vault encrypted with a dedicated backup CMK | Key governance; who may restore (IAM on the vault) |
| 164.312(c)(1) | Integrity | Required | Optional Vault Lock makes recovery points undeletable through retention | Choosing to enable it, and getting retention right before you do |
