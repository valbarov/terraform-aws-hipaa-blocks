# dynamodb

A DynamoDB table hardened for PHI items: encrypted with your CMK, continuously backed up,
and hard to delete.

- **Encryption with your data CMK** is hardcoded. DynamoDB's default is an AWS-owned key,
  whose use you can neither audit nor revoke.
- **Point-in-time recovery is always on** (7–35 day window, default 35), and the table is
  tagged `backup = "true"` so the [`backup`](../backup/) block's daily and weekly plans
  cover it as well.
- **Deletion protection is on**; `test_mode` (ADR-0005) is the single exception.
- **On-demand capacity only.** Sizing is operational, not compliance, and a provisioned
  table that throttles drops writes the application may not retry.
- Attribute declarations are derived from the table and index keys, so there is no second
  list to keep in step.
- Optional TTL, streams, and global secondary indexes (default projection `KEYS_ONLY`:
  every projected attribute is another copy of the data).

Turn on the network block's `enable_dynamodb_endpoint` alongside this block, so table
traffic stays on the AWS backbone and works without NAT.

## Usage

```hcl
module "table" {
  source        = "valbarov/hipaa-blocks/aws//modules/dynamodb"
  version       = "0.5.0"
  name_prefix   = "myapp"
  table_purpose = "documents"
  kms_key_arn   = module.kms.key_arns["data"]

  hash_key  = { name = "pk", type = "S" }
  range_key = { name = "sk", type = "S" }
}

# The block grants nothing. Scope your app's role to this table in your root module:
#   resources = [module.table.table_arn, "${module.table.table_arn}/index/*"]
```

Using global secondary indexes prints a provider deprecation warning (`hash_key` /
`range_key` inside an index): the replacement `key_schema` block does not exist in the
earlier 6.x provider releases this block supports.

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
| [aws_dynamodb_table.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/dynamodb_table) | resource |

## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| hash\_key | Partition key: attribute name and type (S, N, or B). Keep patient identifiers out of key design where you can — keys appear in CloudTrail data events and in error messages. | <pre>object({<br/>    name = string<br/>    type = string<br/>  })</pre> | n/a | yes |
| kms\_key\_arn | ARN of the data-purpose CMK (from the kms block) encrypting the table, its indexes, streams, and backups. | `string` | n/a | yes |
| name\_prefix | Prefix for all resource names. The table is named <name\_prefix>-<table\_purpose>. | `string` | n/a | yes |
| global\_secondary\_indexes | Global secondary indexes. projection\_type is ALL, KEYS\_ONLY, or INCLUDE (with non\_key\_attributes). Prefer KEYS\_ONLY or INCLUDE when the index is for lookup: every projected attribute is another copy of the data. | <pre>list(object({<br/>    name               = string<br/>    hash_key           = object({ name = string, type = string })<br/>    range_key          = optional(object({ name = string, type = string }))<br/>    projection_type    = optional(string, "KEYS_ONLY")<br/>    non_key_attributes = optional(list(string), [])<br/>  }))</pre> | `[]` | no |
| point\_in\_time\_recovery\_days | Point-in-time recovery window in days (7 to 35). PITR itself is always on; only the window varies. | `number` | `35` | no |
| range\_key | Optional sort key: attribute name and type (S, N, or B). | <pre>object({<br/>    name = string<br/>    type = string<br/>  })</pre> | `null` | no |
| stream\_view\_type | Enable a DynamoDB stream with this view type (KEYS\_ONLY, NEW\_IMAGE, OLD\_IMAGE, NEW\_AND\_OLD\_IMAGES). Null (default) disables streams. Images in a stream are copies of the item, PHI included; consumers of the stream are inside your PHI boundary. | `string` | `null` | no |
| table\_purpose | Short slug describing what lives in the table (e.g. "documents", "sessions"). Keep PHI out of the name; table names appear in ARNs, CloudTrail, and metrics. | `string` | `"data"` | no |
| tags | Tags merged into every taggable resource. Note: the table is tagged backup=true so the backup block's tag-based selection picks it up. | `map(string)` | `{}` | no |
| test\_mode | Ephemeral test stacks ONLY — never with real PHI. Turns deletion protection off so `terraform destroy` removes the table. In exchange the table and its point-in-time history are deleted with no recovery path except backup-vault recovery points (ADR-0005). | `bool` | `false` | no |
| ttl\_attribute | Attribute holding an expiry timestamp (epoch seconds); items expire automatically after it. Null disables TTL. Expiry is a retention decision: make sure it matches your documented retention schedule before turning it on for PHI. | `string` | `null` | no |

## Outputs

| Name | Description |
|------|-------------|
| stream\_arn | ARN of the table's stream, or null when streams are off. |
| table\_arn | ARN of the table — scope your application role's dynamodb:* grants to this (and "<arn>/index/*" for index queries). |
| table\_name | Name of the table. |
<!-- END_TF_DOCS -->

## HIPAA control mapping

| Citation | Safeguard | Type | How this module addresses it | What remains yours |
|---|---|---|---|---|
| 164.312(a)(2)(iv) | Encryption at rest | Addressable (treated as required) | Table, indexes, streams, and backups encrypted with your CMK; not a variable | Key governance (kms block); client-side encryption of fields if your threat model wants it |
| 164.308(a)(7)(ii)(A) | Data backup plan | Required | Point-in-time recovery hardcoded on with a 7-day floor; tagged for the backup block's vault | Restore testing; the written backup plan |
| 164.312(c)(1) | Integrity | Required | Deletion protection; PITR lets you restore to the second before an improper change | Monitoring `DeleteTable` / `UpdateTable` events; application-level change history if you need item audit trails |
| 164.312(a)(1) | Access control | Required | No grants are created; reachable privately through the network block's DynamoDB endpoint, which only admits this account's principals | The grants you write (table and index ARNs, `dynamodb:LeadingKeys` conditions for per-tenant access) |
| 164.312(b) | Audit controls | Required | Control-plane calls are in the baseline trail | Item-level audit: CloudTrail data events for DynamoDB are a separate, per-event-cost choice; reading them |
