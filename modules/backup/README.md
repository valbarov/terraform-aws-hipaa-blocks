# backup

The §164.308(a)(7) contingency block: an AWS Backup vault encrypted with its own
backup-purpose CMK, daily + weekly plans, and **tag-based selection** — any resource tagged
`backup = "true"` is covered, which the `rds-postgres` and `s3-phi-bucket` blocks (and
anything else you tag) opt into automatically. Cross-cutting by design: one plan covers resources from any block.

Two opt-in escalations:

- **Vault Lock** (`enable_vault_lock`, and optionally `vault_lock_changeable_for_days`) —
  WORM on recovery points, in one of two modes that are worth telling apart before you
  cite either in a risk analysis. On its own the flag gives **governance mode**: deletion
  before retention expires is blocked on the normal path, but a principal holding
  `backup:DeleteBackupVaultLockConfiguration` can lift the lock and then delete — so it
  stops accidents, not a compromised administrator. Adding
  `vault_lock_changeable_for_days` upgrades it to **compliance mode**, which after the
  cooling-off window nothing can remove or shorten — not your admins, not root, not AWS
  Support. That is the one where "the backup a compromised credential couldn't delete"
  is literally true, and it is irreversible, which is why it is a separate deliberate step.
- **Cross-region copy** (`cross_region_destination_vault_arn`) — point at a second
  deployment of this block in another region for regional DR.

Wire `alert_topic_arn` to the observability block's `sns_topic_arn`. Failed, aborted, and
expired backup jobs then page someone: §164.308(a)(7)(ii)(A) asks for retrievable exact
copies, and a plan that has quietly stopped producing them looks exactly like a working
one until the restore you need fails.

A separate backup key (not the data key) means a compromised data-key grant cannot also
read recovery points — blast-radius separation, same logic as the kms block's purpose split.

## Usage

```hcl
module "backup" {
  source      = "valbarov/hipaa-blocks/aws//modules/backup"
  version     = "0.5.1"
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
| [aws_cloudwatch_event_rule.job_failures](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_event_rule) | resource |
| [aws_cloudwatch_event_target.job_failures](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_event_target) | resource |
| [aws_iam_role.backup](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role) | resource |
| [aws_iam_role_policy_attachment.backup](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role_policy_attachment) | resource |
| [aws_iam_role_policy_attachment.restore](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role_policy_attachment) | resource |
| [aws_iam_role_policy_attachment.s3_backup](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role_policy_attachment) | resource |
| [aws_iam_role_policy_attachment.s3_restore](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role_policy_attachment) | resource |
| [aws_caller_identity.current](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/caller_identity) | data source |
| [aws_iam_policy_document.backup_assume](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/iam_policy_document) | data source |
| [aws_partition.current](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/partition) | data source |

## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| kms\_key\_arn | ARN of the backup-purpose CMK (from the kms block) encrypting the vault. A separate backup key means a compromised data-key grant cannot also read recovery points. | `string` | n/a | yes |
| name\_prefix | Prefix for all resource names. | `string` | n/a | yes |
| alert\_topic\_arn | SNS topic ARN (the observability block's sns\_topic\_arn) to route failed, aborted, and expired backup/copy/restore jobs to. Null skips the routing — which leaves a plan that stops producing recovery points indistinguishable from a working one until a restore fails, so wire it in any stack where the backups are load-bearing for 164.308(a)(7). | `string` | `null` | no |
| cross\_region\_destination\_vault\_arn | ARN of a vault in another region to copy recovery points to (164.308(a)(7)(ii)(B) disaster recovery across regions). Null disables the copy. | `string` | `null` | no |
| daily\_retention\_days | Days to keep daily recovery points. | `number` | `35` | no |
| enable\_vault\_lock | Enable Backup Vault Lock. On its own this is GOVERNANCE mode: recovery points cannot be deleted before retention expires through the normal path, but a principal holding backup:DeleteBackupVaultLockConfiguration can remove the lock and then delete them — so it stops accidents, not a compromised administrator. Set vault\_lock\_changeable\_for\_days as well for compliance mode, which is the version that survives that threat. Make sure retention values are right first: locked mistakes are expensive. | `bool` | `false` | no |
| selection\_tag | Resources carrying this tag key=value are backed up. The rds-postgres and s3-phi-bucket blocks tag themselves backup=true, so they are selected with the defaults. | <pre>object({<br/>    key   = string<br/>    value = string<br/>  })</pre> | <pre>{<br/>  "key": "backup",<br/>  "value": "true"<br/>}</pre> | no |
| tags | Tags merged into every taggable resource. | `map(string)` | `{}` | no |
| test\_mode | Ephemeral test stacks ONLY — never production. Sets force\_destroy on the vault so `terraform destroy` deletes any recovery points the schedules produced along with it. In exchange destroy erases every backup unrecoverably (ADR-0005). Incompatible with enable\_vault\_lock: a locked vault exists to prevent exactly that deletion. | `bool` | `false` | no |
| vault\_lock\_changeable\_for\_days | Cooling-off window, in days, before the vault lock becomes IMMUTABLE (compliance mode). Null (default) leaves the lock in governance mode.<br/><br/>Read this before setting it. Once the window elapses, nothing can remove the lock or shorten retention — not your administrators, not the account root, not AWS Support. Recovery points are retained for the full retention period and you are billed for them for that period whatever happens. That permanence is the point (164.312(c)(1) integrity against ransomware and insider deletion), and it is also why it is opt-in rather than the default.<br/><br/>While the window is open, the configuration can still be changed or deleted, so it is your chance to verify daily\_retention\_days and weekly\_retention\_days are what you actually want. AWS requires at least 3 days. | `number` | `null` | no |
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
| 164.308(a)(7)(ii)(A) | Data backup plan | Required | Daily + weekly recovery points, 7-day validated floor, tag-based coverage that new resources join by tagging; failed/aborted/expired jobs routed to the alert topic when `alert_topic_arn` is wired | Verifying coverage (untagged = unprotected); the written plan naming what must be recoverable; answering the job-failure alert |
| 164.308(a)(7)(ii)(B) | Disaster recovery plan | Required | Optional cross-region copies; vault survives source-resource deletion | The plan itself: failover runbooks, RTO/RPO, and above all **restore testing on a schedule** |
| 164.312(a)(2)(iv) | Encryption at rest | Addressable (treated as required) | Vault encrypted with a dedicated backup CMK | Key governance; who may restore (IAM on the vault) |
| 164.312(c)(1) | Integrity | Required | Optional Vault Lock: governance mode blocks deletion through retention on the normal path; compliance mode (`vault_lock_changeable_for_days`) makes it immutable against every principal including root | Choosing a mode and defending it; getting retention right before the cooling-off window closes |
