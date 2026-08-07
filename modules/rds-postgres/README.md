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
  source                     = "github.com/valbarov/hipaa-aws-blocks//modules/rds-postgres?ref=v0.1.0"
  name_prefix                = "myapp"
  vpc_id                     = module.network.vpc_id
  data_subnet_ids            = module.network.data_subnet_ids
  allowed_security_group_ids = [module.app.service_security_group_id]
  kms_key_arn                = module.kms.key_arns["data"]
  logs_kms_key_arn           = module.kms.key_arns["logs"]
}
```

<!-- BEGIN_TF_DOCS -->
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
