# baseline

Account-level guardrails: the audit trail, configuration recording, threat detection, and
account hardening every PHI-bearing AWS account needs exactly once.

Deploys:

- **CloudTrail** — multi-region, KMS-encrypted, log-file-validated (all three hardcoded),
  delivered to a self-contained audit bucket with TLS-only access and six-year default
  retention.
- **AWS Config** — recorder over all supported resource types plus a **curated, annotated
  set of 14 HIPAA-relevant managed rules** (see `main.tf`), each mapped to its citation.
  We ship a curated set rather than the 200-rule AWS HIPAA conformance pack so every active
  rule is readable and justified in place; the full pack can be deployed alongside, and
  `enable_hipaa_config_rules = false` avoids duplication if you do.
- **GuardDuty** and **Security Hub** (AWS Foundational Security Best Practices standard) —
  the detection feed your §164.308(a)(6) incident-response procedures consume.
- **Account hardening** — IAM password policy (14+ chars, complexity, reuse prevention),
  account-wide S3 public access block, EBS encryption-by-default.

Two opt-ins worth knowing: the `cloudtrail_cloudwatch_logs_*` inputs mirror trail events
into the `observability` block's log group so its metric-filter alarms see them (wired in
`examples/account-baseline`), and `enable_s3_data_events` adds object-level S3 API audit
for all buckets — per-event cost, hence a visible flag.

Deploy **once per AWS account** (`examples/account-baseline`), not per application —
duplicate trails cost money and duplicate recorders fail outright. In an AWS Organizations
estate where CloudTrail/GuardDuty/Security Hub are delegated-administrator managed, use the
`enable_*` flags to deploy only what this account still lacks.

## Usage

```hcl
module "kms" {
  source       = "valbarov/hipaa-blocks/aws//modules/kms"
  version      = "0.5.0"
  name_prefix  = "acme"
  key_purposes = ["logs"]
}

module "baseline" {
  source           = "valbarov/hipaa-blocks/aws//modules/baseline"
  version          = "0.5.0"
  name_prefix      = "acme"
  logs_kms_key_arn = module.kms.key_arns["logs"]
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
| [aws_cloudtrail.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudtrail) | resource |
| [aws_config_config_rule.hipaa](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/config_config_rule) | resource |
| [aws_config_configuration_recorder.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/config_configuration_recorder) | resource |
| [aws_config_configuration_recorder_status.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/config_configuration_recorder_status) | resource |
| [aws_config_delivery_channel.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/config_delivery_channel) | resource |
| [aws_ebs_encryption_by_default.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/ebs_encryption_by_default) | resource |
| [aws_guardduty_detector.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/guardduty_detector) | resource |
| [aws_iam_account_password_policy.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_account_password_policy) | resource |
| [aws_iam_role.config](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role) | resource |
| [aws_iam_role_policy.config_delivery](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role_policy) | resource |
| [aws_iam_role_policy_attachment.config_managed](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role_policy_attachment) | resource |
| [aws_s3_account_public_access_block.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/s3_account_public_access_block) | resource |
| [aws_s3_bucket.audit](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/s3_bucket) | resource |
| [aws_s3_bucket_lifecycle_configuration.audit](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/s3_bucket_lifecycle_configuration) | resource |
| [aws_s3_bucket_ownership_controls.audit](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/s3_bucket_ownership_controls) | resource |
| [aws_s3_bucket_policy.audit](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/s3_bucket_policy) | resource |
| [aws_s3_bucket_public_access_block.audit](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/s3_bucket_public_access_block) | resource |
| [aws_s3_bucket_server_side_encryption_configuration.audit](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/s3_bucket_server_side_encryption_configuration) | resource |
| [aws_s3_bucket_versioning.audit](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/s3_bucket_versioning) | resource |
| [aws_securityhub_account.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/securityhub_account) | resource |
| [aws_securityhub_standards_subscription.fsbp](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/securityhub_standards_subscription) | resource |
| [aws_caller_identity.current](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/caller_identity) | data source |
| [aws_iam_policy_document.audit_bucket](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/iam_policy_document) | data source |
| [aws_iam_policy_document.config_assume](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/iam_policy_document) | data source |
| [aws_iam_policy_document.config_delivery](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/iam_policy_document) | data source |
| [aws_partition.current](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/partition) | data source |
| [aws_region.current](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/region) | data source |

## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| logs\_kms\_key\_arn | ARN of the logs-purpose CMK (from the kms block). Encrypts the CloudTrail trail, the audit bucket, and Config delivery. The key policy must trust the CloudTrail service principal — the kms block's logs key does. | `string` | n/a | yes |
| name\_prefix | Prefix for all resource names. | `string` | n/a | yes |
| audit\_log\_expiration\_days | Days before audit objects (CloudTrail/Config) expire from the audit bucket. Defaults to six years — the documentation-retention convention (see docs/hipaa-principles.md); your risk analysis may justify a different value above the floor. | `number` | `2192` | no |
| cloudtrail\_cloudwatch\_logs\_group\_arn | ARN of a CloudWatch log group to mirror trail events into (the observability block's trail\_log\_group\_arn). Null delivers to S3 only; set both cloudtrail\_cloudwatch\_* inputs together. | `string` | `null` | no |
| cloudtrail\_cloudwatch\_logs\_role\_arn | ARN of the IAM role CloudTrail assumes for CloudWatch delivery (the observability block's trail\_logs\_role\_arn). | `string` | `null` | no |
| enable\_guardduty | Enable the GuardDuty detector (threat detection feeding 164.308(a)(6) incident response). Disable only if GuardDuty is already enabled account-wide by an organization admin — enabling twice fails. | `bool` | `true` | no |
| enable\_hipaa\_config\_rules | Deploy the curated set of HIPAA-relevant AWS Config managed rules (see main.tf for the annotated list). Disable if you deploy the full AWS 'Operational Best Practices for HIPAA Security' conformance pack instead. | `bool` | `true` | no |
| enable\_s3\_data\_events | Record object-level S3 API calls (Get/Put/DeleteObject) for ALL buckets on the trail — per-object PHI access audit (164.312(b)). Off by default because data events bill per event and can dominate CloudTrail cost on busy buckets; turn it on when your risk analysis wants object-level trails. | `bool` | `false` | no |
| enable\_security\_hub | Enable Security Hub with the AWS Foundational Security Best Practices standard. Disable only if already enabled by an organization admin. | `bool` | `true` | no |
| iam\_password\_max\_age\_days | Maximum IAM user password age. Floor of 1; NIST 800-63B has moved away from forced rotation, so long values with strong length requirements are defensible — document your choice. | `number` | `90` | no |
| tags | Tags merged into every taggable resource. | `map(string)` | `{}` | no |
| test\_mode | Ephemeral test stacks ONLY — never on a production account. Sets force\_destroy on the audit bucket so `terraform destroy` removes the trail's and Config's delivered objects with it. In exchange destroy erases the account's 164.312(b) audit trail unrecoverably (ADR-0005). | `bool` | `false` | no |

## Outputs

| Name | Description |
|------|-------------|
| audit\_bucket\_arn | ARN of the audit-log bucket. |
| audit\_bucket\_id | Name of the audit-log bucket (CloudTrail + Config delivery). |
| cloudtrail\_arn | ARN of the account audit trail. |
| config\_recorder\_id | ID of the AWS Config configuration recorder. |
| guardduty\_detector\_id | ID of the GuardDuty detector, or null when enable\_guardduty = false. |
<!-- END_TF_DOCS -->

## HIPAA control mapping

| Citation | Safeguard | Type | How this module addresses it | What remains yours |
|---|---|---|---|---|
| 164.312(b) | Audit controls | Required | Multi-region CloudTrail records all API activity, encrypted and retained for six years by default | A written review procedure and humans who follow it — an unread trail satisfies nothing |
| 164.312(c)(1) | Integrity | Required | Log file validation makes trail tampering detectable; audit bucket versioning preserves overwritten objects | Periodically running `validate-logs` and acting on mismatches |
| 164.308(a)(1)(ii)(D) | Information system activity review | Required | Config rules, GuardDuty findings, and Security Hub scores generate the reviewable signal | The review itself: triage cadence, ownership, and documented outcomes |
| 164.308(a)(6) | Security incident procedures | Required | GuardDuty and Security Hub provide detection; findings are the input to your procedures | The procedures: escalation, containment, post-incident documentation |
| 164.312(d) | Person or entity authentication | Required | Password policy floor; Config rules alert on missing MFA and live root access keys | Actually enforcing MFA (SSO/identity-provider config) and removing root keys |
| 164.312(a)(2)(iv) | Encryption at rest | Addressable (treated as required) | EBS encryption-by-default; Config rules surface unencrypted volumes/RDS across the account | Remediating what the rules find |
| 164.312(a)(2)(i) | Unique user identification | Required | Config rules flag IAM users without MFA, a root user without MFA, and root access keys — the patterns that let one credential stand for many people | Unique human identities in your IdP; no shared accounts or shared root credentials |
| 164.308(a)(8) | Evaluation | Required | Partial: Config rules and Security Hub score the account continuously against the curated rules and the Foundational Security Best Practices standard | The periodic technical and nontechnical evaluation itself, and its documentation |
