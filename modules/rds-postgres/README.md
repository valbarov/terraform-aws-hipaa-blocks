# rds-postgres

Encrypted PostgreSQL for PHI, private by construction.

- **Storage, Performance Insights, and the master secret** are all encrypted with your
  provided data CMK; `storage_encrypted` and `publicly_accessible` are hardcoded, not
  variables.
- **TLS is forced at the engine** (`rds.force_ssl = 1`) — a client that forgets
  `sslmode=require` gets an error, not a plaintext session.
- **The master password never exists in Terraform state**: RDS generates and rotates it in
  Secrets Manager (`manage_master_user_password`), and `master_user_secret_arn` wires
  straight into `ecs-app`'s secret injection.
- **Network access is identity-attached**: only the security groups you list may connect;
  there is deliberately no CIDR allowlist option.
- **Deletion is a two-step act**: deletion protection on, final snapshot required,
  automated backups survive instance deletion.
- Connection/disconnection logging on, logs exported to a CMK-encrypted CloudWatch group
  created *before* the instance so retention applies from the first line.
- Tagged `backup = "true"` so the `backup` block's tag selection includes it automatically.

## Usage

```hcl
module "db" {
  source                     = "valbarov/hipaa-blocks/aws//modules/rds-postgres"
  version                    = "0.5.0"
  name_prefix                = "myapp"
  vpc_id                     = module.network.vpc_id
  data_subnet_ids            = module.network.data_subnet_ids
  allowed_security_group_ids = [module.app.service_security_group_id]
  kms_key_arn                = module.kms.key_arns["data"]
  logs_kms_key_arn           = module.kms.key_arns["logs"]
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
| [aws_cloudwatch_log_group.postgresql](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_log_group) | resource |
| [aws_cloudwatch_log_group.upgrade](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_log_group) | resource |
| [aws_db_instance.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/db_instance) | resource |
| [aws_db_parameter_group.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/db_parameter_group) | resource |
| [aws_db_subnet_group.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/db_subnet_group) | resource |
| [aws_iam_role.monitoring](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role) | resource |
| [aws_iam_role_policy_attachment.monitoring](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role_policy_attachment) | resource |
| [aws_security_group.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/security_group) | resource |
| [aws_vpc_security_group_ingress_rule.clients](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/vpc_security_group_ingress_rule) | resource |
| [aws_caller_identity.current](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/caller_identity) | data source |
| [aws_iam_policy_document.monitoring_assume](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/iam_policy_document) | data source |
| [aws_partition.current](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/partition) | data source |

## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| allowed\_security\_group\_ids | Security groups permitted to reach PostgreSQL (e.g. the ecs-app service security group). Access is deny-by-default; there is no CIDR-based option on purpose — identity-attached groups beat address ranges for 164.312(a)(1). | `list(string)` | n/a | yes |
| data\_subnet\_ids | Data-tier subnet IDs (from the network block). The subnet group is built from these; placing the instance anywhere with an internet route defeats the tier design. | `list(string)` | n/a | yes |
| kms\_key\_arn | ARN of the data-purpose CMK (from the kms block) encrypting storage, Performance Insights, and the managed master secret. | `string` | n/a | yes |
| logs\_kms\_key\_arn | ARN of the logs-purpose CMK (from the kms block) encrypting the exported PostgreSQL log group. | `string` | n/a | yes |
| name\_prefix | Prefix for all resource names. | `string` | n/a | yes |
| vpc\_id | VPC to place the instance in (from the network block). | `string` | n/a | yes |
| allocated\_storage | Initial storage in GiB. | `number` | `50` | no |
| backup\_retention\_period | Days of automated backups. | `number` | `30` | no |
| db\_name | Name of the initial database. | `string` | `"app"` | no |
| engine\_version | PostgreSQL major.minor version. | `string` | `"16.8"` | no |
| iam\_database\_authentication | Additionally allow IAM-token database authentication (164.312(d) — per-identity, short-lived credentials instead of shared passwords). | `bool` | `false` | no |
| instance\_class | Instance class. Sizing is operational, not compliance. | `string` | `"db.t4g.medium"` | no |
| log\_retention\_days | Retention for exported PostgreSQL logs. Defaults to six years — the documentation-retention convention (see docs/hipaa-principles.md §3). | `number` | `2192` | no |
| master\_username | Master username. The password is generated and stored by RDS in Secrets Manager, encrypted with your CMK — it never exists in Terraform state or tfvars. | `string` | `"app_admin"` | no |
| max\_allocated\_storage | Storage autoscaling ceiling in GiB. A full disk is an availability incident (164.308(a)(7)); autoscaling headroom is the cheap insurance. | `number` | `200` | no |
| multi\_az | Synchronous standby in a second AZ. The default is true because 164.308(a)(7)(ii) contingency expects it of production PHI; setting false for a dev/staging instance is a legitimate, documentable saving. | `bool` | `true` | no |
| tags | Tags merged into every taggable resource. Note: the instance is tagged backup=true so the backup block's tag-based selection picks it up. | `map(string)` | `{}` | no |
| test\_mode | Ephemeral test stacks ONLY — never with real PHI. Inverts the deliberate destroy friction (deletion protection off, no final snapshot, automated backups deleted with the instance) so `terraform destroy` removes everything cleanly. In exchange the instance has NO recovery path after deletion, which is why this is one loudly named flag rather than three separate toggles (ADR-0005). | `bool` | `false` | no |

## Outputs

| Name | Description |
|------|-------------|
| address | Hostname of the instance. |
| db\_instance\_arn | ARN of the instance (tagged backup=true for the backup block's selection). |
| db\_name | Name of the initial database. |
| endpoint | Connection endpoint (host:port). |
| master\_user\_secret\_arn | ARN of the RDS-managed master secret in Secrets Manager — wire into ecs-app's secrets to inject credentials without plaintext. |
| port | PostgreSQL port. |
| security\_group\_id | Security group protecting the instance. |
<!-- END_TF_DOCS -->

## HIPAA control mapping

| Citation | Safeguard | Type | How this module addresses it | What remains yours |
|---|---|---|---|---|
| 164.312(a)(2)(iv) | Encryption at rest | Addressable (treated as required) | Storage, PI, and master secret CMK-encrypted; no unencrypted variant exists | Key governance; column-level crypto if your threat model wants it |
| 164.312(e)(1) | Transmission security | Required | rds.force_ssl=1 rejects plaintext sessions at the engine | Certificate verification in clients (sslmode=verify-full for the strongest posture) |
| 164.312(a)(1) | Access control | Required | Data-tier placement (no internet route), publicly_accessible hardcoded false, SG-to-SG ingress only | Database-level grants/roles per app user; minimum-necessary in queries |
| 164.312(d) | Authentication | Required | Machine-generated rotated master secret; optional IAM token auth for per-identity credentials | App credential handling; enabling IAM auth and mapping DB users to it |
| 164.312(c)(1) | Integrity | Required | Deletion protection + mandatory final snapshot; Multi-AZ default | Monitoring for manual snapshot exfiltration (a classic insider path — watch CopyDBSnapshot/ShareDBSnapshot in CloudTrail) |
| 164.308(a)(7)(ii)(A) | Data backup plan | Required | Automated backups, 7-day validated floor, 30-day default; backups survive instance deletion | Restore testing on a schedule; RPO/RTO definitions |
| 164.312(b) | Audit controls | Required | Connection/disconnection logs exported, CMK-encrypted, six-year default retention | pgAudit for statement-level audit if required; reviewing the logs |
| 164.308(a)(7)(ii)(B) | Disaster recovery plan | Required | Multi-AZ synchronous standby by default; subnet group spans at least two AZs | RTO/RPO; failover runbooks; cross-region copies through the backup block (`examples/cross-region-dr`) |
