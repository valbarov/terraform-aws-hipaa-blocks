# kms

Purpose-scoped customer-managed KMS keys — the root of every other block's encryption story.

Creates one CMK per purpose (default: `data`, `logs`, `backup`), each with annual rotation
(hardcoded), a 7–30 day deletion window, and a key policy that separates **administration**
(optional `key_admin_arns`, no cryptographic use) from **use** (governed by IAM). The `logs`
key additionally trusts the CloudWatch Logs and CloudTrail service principals, scoped to
this account.

Why purpose-scoping instead of one key: revoking or rotating access to PHI data can never
accidentally break log delivery or backups, and CloudTrail can be granted use of the logs
key without gaining any path to the data key. The split is a policy boundary, not naming
cosmetics.

## Usage

```hcl
module "kms" {
  source      = "github.com/valbarov/terraform-aws-hipaa-blocks//modules/kms?ref=v0.3.0"
  name_prefix = "myapp"

  key_admin_arns = ["arn:aws:iam::123456789012:role/security-admins"] # optional
  tags           = { app = "myapp" }
}

# Downstream wiring:
#   data stores        -> module.kms.key_arns["data"]
#   log-emitting blocks -> module.kms.key_arns["logs"]
#   backup block        -> module.kms.key_arns["backup"]
```

Deploy once per account (foundation layer) and share the outputs across workload stacks,
or once per workload if your organization prefers per-app key isolation — both are
compliant; the trade-off is governance overhead versus blast-radius.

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
| [aws_kms_alias.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/kms_alias) | resource |
| [aws_kms_key.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/kms_key) | resource |
| [aws_caller_identity.current](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/caller_identity) | data source |
| [aws_iam_policy_document.key](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/iam_policy_document) | data source |
| [aws_partition.current](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/partition) | data source |
| [aws_region.current](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/region) | data source |

## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| name\_prefix | Prefix for all resource names and key aliases. | `string` | n/a | yes |
| deletion\_window\_in\_days | Waiting period before a scheduled key deletion becomes final. The 30-day maximum is the default because deleting a key that ever encrypted PHI destroys the data with it. | `number` | `30` | no |
| key\_admin\_arns | IAM principal ARNs granted key administration (policy, rotation, deletion) but NOT cryptographic use. Separating administration from use means no single identity can both reconfigure and read; leave empty to manage administration purely via IAM on the account root statement. | `list(string)` | `[]` | no |
| key\_purposes | Purposes to create one customer-managed key for. Purpose-scoping is a policy boundary: revoking an identity's access to the 'data' key cannot accidentally break log delivery, and vice versa. | `set(string)` | <pre>[<br/>  "data",<br/>  "logs",<br/>  "backup"<br/>]</pre> | no |
| tags | Tags merged into every taggable resource. | `map(string)` | `{}` | no |

## Outputs

| Name | Description |
|------|-------------|
| alias\_names | Map of purpose => key alias name. |
| key\_arns | Map of purpose => key ARN. Wire these into every block that encrypts: data stores take key\_arns["data"], log-emitting blocks take key\_arns["logs"], the backup block takes key\_arns["backup"]. |
| key\_ids | Map of purpose => key ID. |
<!-- END_TF_DOCS -->

## HIPAA control mapping

| Citation | Safeguard | Type | How this module addresses it | What remains yours |
|---|---|---|---|---|
| 164.312(a)(2)(iv) | Encryption and decryption | Addressable (treated as required) | Customer-managed keys with rotation hardcoded on; every other block refuses to encrypt with anything else | Deciding which humans hold key administration vs use; reviewing key access in CloudTrail |
| 164.312(e)(2)(ii) | Encryption (transmission) | Addressable (treated as required) | Supplies the key material downstream blocks use for encrypted channels' at-rest ends (e.g. encrypted log delivery) | TLS configuration lives in the edge/data blocks; client-side enforcement in your apps |
| 164.312(a)(1) | Access control | Required | Key policy separates administration from use; use is deny-by-default absent an IAM grant | Writing the IAM policies that grant use; access reviews |
| 164.312(c)(1) | Integrity | Required | 7–30 day deletion window means no key (and thus no PHI encrypted under it) can be destroyed instantly | Monitoring `ScheduleKeyDeletion` events and having a response procedure |
