# s3-phi-bucket

An S3 bucket hardened for PHI objects, plus its access-log sibling.

The PHI bucket: SSE-KMS with *your provided* data CMK (bucket-key enabled), versioning,
BucketOwnerEnforced (ACLs disabled entirely), all four public-access blocks, server access
logging, lifecycle transitions, and a bucket policy that denies plaintext transport and any
upload that explicitly requests non-CMK encryption. Optional S3 Object Lock (governance
mode) for records that must be WORM-immutable.

The access-log bucket uses SSE-S3 (AES256) because S3 server-access-log delivery does not
support customer-managed KMS keys — the checkov suppression in `main.tf` documents this.
Access logs carry requester and key metadata, not object contents.

One deliberate non-feature: nothing in this module grants read/write access. Grant your
application role `s3:GetObject`/`s3:PutObject` scoped to `bucket_arn` in your root module —
minimum necessary is your call to make, per object prefix if warranted.

> Design note: keep patient identifiers out of object keys. Keys appear in access logs,
> CloudTrail data events, error messages, and URLs — surfaces you don't want PHI on.

## Usage

```hcl
module "documents" {
  source         = "valbarov/hipaa-blocks/aws//modules/s3-phi-bucket"
  version        = "0.5.1"
  name_prefix    = "myapp"
  bucket_purpose = "documents"
  kms_key_arn    = module.kms.key_arns["data"]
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
| [aws_s3_bucket.access_logs](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/s3_bucket) | resource |
| [aws_s3_bucket.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/s3_bucket) | resource |
| [aws_s3_bucket_lifecycle_configuration.access_logs](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/s3_bucket_lifecycle_configuration) | resource |
| [aws_s3_bucket_lifecycle_configuration.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/s3_bucket_lifecycle_configuration) | resource |
| [aws_s3_bucket_logging.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/s3_bucket_logging) | resource |
| [aws_s3_bucket_object_lock_configuration.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/s3_bucket_object_lock_configuration) | resource |
| [aws_s3_bucket_ownership_controls.access_logs](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/s3_bucket_ownership_controls) | resource |
| [aws_s3_bucket_ownership_controls.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/s3_bucket_ownership_controls) | resource |
| [aws_s3_bucket_policy.access_logs](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/s3_bucket_policy) | resource |
| [aws_s3_bucket_policy.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/s3_bucket_policy) | resource |
| [aws_s3_bucket_public_access_block.access_logs](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/s3_bucket_public_access_block) | resource |
| [aws_s3_bucket_public_access_block.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/s3_bucket_public_access_block) | resource |
| [aws_s3_bucket_server_side_encryption_configuration.access_logs](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/s3_bucket_server_side_encryption_configuration) | resource |
| [aws_s3_bucket_server_side_encryption_configuration.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/s3_bucket_server_side_encryption_configuration) | resource |
| [aws_s3_bucket_versioning.access_logs](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/s3_bucket_versioning) | resource |
| [aws_s3_bucket_versioning.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/s3_bucket_versioning) | resource |
| [aws_caller_identity.current](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/caller_identity) | data source |
| [aws_iam_policy_document.access_logs](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/iam_policy_document) | data source |
| [aws_iam_policy_document.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/iam_policy_document) | data source |

## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| kms\_key\_arn | ARN of the data-purpose CMK (from the kms block). Objects encrypted with anything else are rejected by bucket policy. | `string` | n/a | yes |
| name\_prefix | Prefix for all resource names. The PHI bucket is named <name\_prefix>-<bucket\_purpose>-<account\_id>. | `string` | n/a | yes |
| access\_logs\_expiration\_days | Days before server-access-log objects expire. Defaults to six years — the documentation-retention convention (see docs/hipaa-principles.md §3). | `number` | `2192` | no |
| bucket\_purpose | Short slug describing what lives in the bucket (e.g. "documents", "intake"). Keep PHI out of the name itself — bucket names are public metadata (DNS, TLS certificates). | `string` | `"phi"` | no |
| noncurrent\_version\_expiration\_days | Days to retain noncurrent object versions before expiry. | `number` | `90` | no |
| object\_lock\_enabled | Enable S3 Object Lock (governance mode default retention). WORM protection for records that must be immutable — e.g. designated record sets under legal hold. Only settable at bucket creation. | `bool` | `false` | no |
| object\_lock\_retention\_days | Default Object Lock retention period (governance mode), when object\_lock\_enabled = true. | `number` | `2192` | no |
| tags | Tags merged into every taggable resource. | `map(string)` | `{}` | no |
| test\_mode | Ephemeral test stacks ONLY — never with real PHI. Sets force\_destroy on both buckets so `terraform destroy` empties them (all versions and delete markers) and removes them cleanly. In exchange destroy erases every object and its version history unrecoverably (ADR-0005). Incompatible with object\_lock\_enabled: locked objects cannot be force-destroyed. | `bool` | `false` | no |
| transition\_to\_ia\_days | Days before current objects transition to STANDARD\_IA storage. Set 0 to disable the transition. | `number` | `90` | no |
| versioning\_enabled | Keep noncurrent object versions (164.312(c)(1) integrity — recover from improper alteration or deletion). Exposed only because versioning plus high object churn has real cost; disabling it moves the integrity burden to your documented backup strategy. Note that AWS Backup requires versioning for S3, so setting this false also removes the bucket from the backup block's vault coverage even though it stays tagged backup=true. | `bool` | `true` | no |

## Outputs

| Name | Description |
|------|-------------|
| access\_logs\_bucket\_id | Name of the server-access-log bucket. |
| bucket\_arn | ARN of the PHI bucket — scope your application role's s3:GetObject/PutObject to this. |
| bucket\_domain\_name | Regional domain name of the PHI bucket. |
| bucket\_id | Name of the PHI bucket. |
<!-- END_TF_DOCS -->

## HIPAA control mapping

| Citation | Safeguard | Type | How this module addresses it | What remains yours |
|---|---|---|---|---|
| 164.312(a)(1) | Access control | Required | Public access structurally blocked; ACLs disabled; no access granted by default — every grant is an explicit, reviewable policy you write | Those grants: least-privilege prefixes, presigned-URL discipline, who gets s3:Delete* |
| 164.312(a)(2)(iv) | Encryption at rest | Addressable (treated as required) | Default SSE-KMS with your CMK; explicit wrong-key/wrong-algorithm uploads denied by policy | Key governance (kms block); client-side encryption if your threat model wants it |
| 164.312(c)(1) | Integrity | Required | Versioning preserves overwritten/deleted objects; optional Object Lock for WORM retention | Deciding what warrants Object Lock; monitoring delete/version activity |
| 164.312(e)(1) | Transmission security | Required | aws:SecureTransport deny — plaintext requests rejected regardless of caller identity | TLS verification in clients; VPC endpoint policies if you restrict paths further |
| 164.312(b) | Audit controls | Required | Server access logging to the sibling bucket, six-year default retention | Per-object API audit is one flag away — baseline's `enable_s3_data_events` (per-event cost, hence opt-in); reviewing the logs |
