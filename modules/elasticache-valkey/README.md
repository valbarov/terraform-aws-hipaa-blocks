# elasticache-valkey

An ElastiCache for Valkey replication group for caches that hold PHI — sessions, hot
lookups, rate-limit state with identifiers in the keys. Valkey is the open-source,
Redis-protocol-compatible engine; existing Redis clients connect unchanged.

- **Encrypted at rest with your data CMK and in transit with TLS in `required` mode** —
  none of it a variable, and no plaintext fallback.
- **IAM authentication instead of a shared AUTH password.** A password would have to be
  given to Terraform and would sit in state; the IAM-authenticated user has no password at
  all, clients sign short-lived tokens with their own role, and access is revoked by
  removing a policy. A Valkey user group needs no `default` user, so there is no
  passwordless fallback identity.
- **Private by construction**: data-tier subnets, a security group that admits only the
  client security groups you list (no CIDR option), no egress.
- **Slow and engine logs** go to CMK-encrypted log groups created before the cache, with
  the six-year retention default.
- Two nodes by default, with automatic failover and Multi-AZ; minor engine upgrades are
  automatic (hardcoded).

Why Valkey only: IAM authentication needs Valkey 7.2+ (or Redis OSS 7+), and only Valkey
user groups work without a `default` user — which for Redis OSS must exist and needs a
password or the no-password mode this block exists to avoid.

## Usage

```hcl
module "cache" {
  source                     = "valbarov/hipaa-blocks/aws//modules/elasticache-valkey"
  version                    = "0.5.0"
  name_prefix                = "myapp"
  vpc_id                     = module.network.vpc_id
  data_subnet_ids            = module.network.data_subnet_ids
  allowed_security_group_ids = [module.app.service_security_group_id]
  kms_key_arn                = module.kms.key_arns["data"]
  logs_kms_key_arn           = module.kms.key_arns["logs"]
}

# The client's role needs elasticache:Connect; the block renders the policy:
resource "aws_iam_role_policy" "app_cache" {
  role   = module.app.task_role_name
  policy = module.cache.connect_policy_json
}
```

The application connects with TLS to `primary_endpoint_address:6379` as `app_user_name`,
using an IAM auth token (a SigV4-signed request for the replication group) as the
password. A token is good for opening connections for 15 minutes, and ElastiCache closes
IAM-authenticated connections after 12 hours, so the client must reconnect with a fresh
token. AWS's "Authenticating with IAM" page for ElastiCache has client examples.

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
| [aws_cloudwatch_log_group.engine](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_log_group) | resource |
| [aws_cloudwatch_log_group.slow](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_log_group) | resource |
| [aws_elasticache_replication_group.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/elasticache_replication_group) | resource |
| [aws_elasticache_subnet_group.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/elasticache_subnet_group) | resource |
| [aws_elasticache_user.app](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/elasticache_user) | resource |
| [aws_elasticache_user_group.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/elasticache_user_group) | resource |
| [aws_security_group.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/security_group) | resource |
| [aws_vpc_security_group_ingress_rule.clients](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/vpc_security_group_ingress_rule) | resource |
| [aws_caller_identity.current](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/caller_identity) | data source |
| [aws_partition.current](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/partition) | data source |
| [aws_region.current](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/region) | data source |

## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| allowed\_security\_group\_ids | Security groups permitted to reach the cache on 6379 (e.g. the ecs-app service security group). There is no CIDR option on purpose, as in rds-postgres. | `list(string)` | n/a | yes |
| data\_subnet\_ids | Data-tier subnet IDs (from the network block). A cache holding PHI belongs in the tier with no route to the internet, like the database. | `list(string)` | n/a | yes |
| kms\_key\_arn | ARN of the data-purpose CMK (from the kms block) encrypting cache storage and snapshots. | `string` | n/a | yes |
| logs\_kms\_key\_arn | ARN of the logs-purpose CMK (from the kms block) encrypting the slow-log and engine-log groups. | `string` | n/a | yes |
| name\_prefix | Prefix for all resource names. The replication group is <name\_prefix>-cache and the IAM-auth user is <name\_prefix>-app. | `string` | n/a | yes |
| vpc\_id | VPC to place the cache in (from the network block). | `string` | n/a | yes |
| app\_user\_access\_string | Valkey ACL for the IAM-authenticated application user. The default allows all keys and commands except the dangerous category (FLUSHALL, CONFIG, DEBUG, ...). Narrow it to key patterns your app uses where you can (minimum necessary, 164.312(a)(1)). | `string` | `"on ~* +@all -@dangerous"` | no |
| engine\_version | Valkey major.minor version. IAM authentication needs 7.2 or later. | `string` | `"8.0"` | no |
| log\_retention\_days | Retention for the slow and engine logs. Defaults to six years — the documentation-retention convention (see docs/hipaa-principles.md §3). | `number` | `2192` | no |
| maintenance\_window | Weekly maintenance window (UTC), when minor engine upgrades are applied. | `string` | `"sun:05:00-sun:06:00"` | no |
| node\_type | Node type. Sizing is operational, not compliance. | `string` | `"cache.t4g.small"` | no |
| num\_cache\_clusters | Nodes in the group: one primary plus replicas. With 2 or more, automatic failover and Multi-AZ are on. 1 is a legitimate, documentable saving for dev/staging. | `number` | `2` | no |
| snapshot\_retention\_days | Days of automatic snapshots (0 to 35). A cache is rarely the system of record, so 1 is the default; raise it if the cache is the only copy of something (sessions, queues). | `number` | `1` | no |
| tags | Tags merged into every taggable resource. | `map(string)` | `{}` | no |

## Outputs

| Name | Description |
|------|-------------|
| app\_user\_name | Name of the IAM-authenticated user the application connects as. |
| connect\_policy\_json | IAM policy JSON allowing elasticache:Connect as the app user. Attach it to the client's role in your root module (e.g. aws\_iam\_role\_policy on ecs-app's task\_role\_name). |
| port | Port the cache listens on. |
| primary\_endpoint\_address | Primary endpoint hostname. Connect with TLS on port 6379 as app\_user\_name, using an IAM auth token as the password. |
| reader\_endpoint\_address | Reader endpoint hostname (spreads reads across replicas). |
| replication\_group\_id | Replication group ID (the IAM auth token is signed for this name). |
| security\_group\_id | Security group protecting the cache. |
<!-- END_TF_DOCS -->

## HIPAA control mapping

| Citation | Safeguard | Type | How this module addresses it | What remains yours |
|---|---|---|---|---|
| 164.312(a)(2)(iv) | Encryption at rest | Addressable (treated as required) | Storage and snapshots encrypted with your CMK; not a variable | Key governance (kms block); keeping cache contents to what the app actually needs |
| 164.312(e)(1) | Transmission security | Required | TLS hardcoded in `required` mode; no plaintext fallback | TLS verification in your client library |
| 164.312(d) | Person or entity authentication | Required | IAM-authenticated user, no shared password, nothing in state | Token refresh in the client; which roles get `elasticache:Connect` |
| 164.312(a)(1) | Access control | Required | Data-tier placement; SG-to-SG ingress on 6379 only; ACL excludes dangerous commands by default | Narrowing the ACL to your key patterns; the IAM grants |
| 164.312(b) | Audit controls | Required | Slow and engine logs to CMK-encrypted groups with six-year default retention; `Connect` authorization in CloudTrail | Reading them; what your app writes into keys and values |
| 164.308(a)(7)(ii)(B) | Disaster recovery plan | Required | Replica with automatic failover across AZs by default; daily snapshots (1 day by default) | Snapshot retention if the cache is the only copy of anything; warming the cache after recovery |
