# network

A VPC whose *structure* is the access control: three subnet tiers where the routing table,
not policy, decides what can ever reach the internet.

- **public** — load balancers and NAT gateways only; the only tier with an IGW route.
- **private** — application compute; outbound-only internet via NAT (or none at all with
  `enable_nat_gateway = false`, the strongest posture for endpoint-served workloads).
- **data** — databases and caches; a route table with only the local route. A database
  here cannot reach or be reached from the internet even if its security group is wrong —
  defense in depth against the misconfiguration class, not just the misconfiguration.

Plus: interface endpoints (ECR, CloudWatch Logs, Secrets Manager, KMS, SSM by default), an
S3 gateway endpoint, and an opt-in DynamoDB gateway endpoint (`enable_dynamodb_endpoint`)
so PHI flowing to AWS services rides the AWS backbone rather than public internet paths;
VPC flow logs (`ALL` traffic, hardcoded) to a KMS-encrypted log group; and the default
security group stripped of every rule.

Every endpoint carries a policy limiting it to **this account's principals**. An
endpoint left at its default policy is open to any principal, any action, any resource,
which matters more than it looks: endpoint traffic never crosses NAT, and flow logs
record a connection to the service's prefix list rather than the bucket or key it
touched — so a stolen credential exfiltrating over an open endpoint is not
distinguishable from ordinary use. `restrict_s3_endpoint_to_account_buckets` goes
further and denies buckets outside the account outright (ECR's image-layer bucket is
carved out so pulls still work); it is opt-in because other AWS- and vendor-owned
buckets may need carve-outs of their own.

## Usage

```hcl
module "network" {
  source                = "valbarov/hipaa-blocks/aws//modules/network"
  version               = "0.5.1"
  name_prefix           = "myapp"
  vpc_cidr              = "10.20.0.0/16"
  az_count              = 2
  flow_logs_kms_key_arn = module.kms.key_arns["logs"]
}
```

Wire `private_subnet_ids` into `ecs-app`, `data_subnet_ids` into `rds-postgres`, and
`public_subnet_ids` into `alb`.

### Pin the zones before PHI lands

By default the block spans the first `az_count` zones the region reports as available.
That is convenient for a first deploy, but the pick is made again on every plan: if the
region's list changes - a zone is added, or one is impaired when you plan - the pick can
move, and a moved pick replans every subnet under the running stack. Set
`availability_zones` to the exact zone names and the block uses those, in that order,
and stops reading the region's list:

```hcl
  availability_zones = ["us-east-1a", "us-east-1b"]
```

The number of names is then the AZ count (`az_count` is ignored), and the same 2-zone
floor applies. To pin an existing stack without changing it, set the input to the zones
it already spans, in the order of the `availability_zones` output.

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
| [aws_cloudwatch_log_group.flow_logs](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_log_group) | resource |
| [aws_default_security_group.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/default_security_group) | resource |
| [aws_eip.nat](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/eip) | resource |
| [aws_flow_log.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/flow_log) | resource |
| [aws_iam_role.flow_logs](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role) | resource |
| [aws_iam_role_policy.flow_logs](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role_policy) | resource |
| [aws_internet_gateway.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/internet_gateway) | resource |
| [aws_nat_gateway.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/nat_gateway) | resource |
| [aws_route.private_nat](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/route) | resource |
| [aws_route.public_internet](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/route) | resource |
| [aws_route_table.data](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/route_table) | resource |
| [aws_route_table.private](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/route_table) | resource |
| [aws_route_table.public](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/route_table) | resource |
| [aws_route_table_association.data](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/route_table_association) | resource |
| [aws_route_table_association.private](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/route_table_association) | resource |
| [aws_route_table_association.public](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/route_table_association) | resource |
| [aws_security_group.vpc_endpoints](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/security_group) | resource |
| [aws_subnet.data](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/subnet) | resource |
| [aws_subnet.private](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/subnet) | resource |
| [aws_subnet.public](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/subnet) | resource |
| [aws_vpc.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/vpc) | resource |
| [aws_vpc_endpoint.dynamodb_gateway](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/vpc_endpoint) | resource |
| [aws_vpc_endpoint.interface](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/vpc_endpoint) | resource |
| [aws_vpc_endpoint.s3_gateway](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/vpc_endpoint) | resource |
| [aws_availability_zones.available](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/availability_zones) | data source |
| [aws_caller_identity.current](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/caller_identity) | data source |
| [aws_iam_policy_document.endpoint](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/iam_policy_document) | data source |
| [aws_iam_policy_document.flow_logs](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/iam_policy_document) | data source |
| [aws_iam_policy_document.flow_logs_assume](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/iam_policy_document) | data source |
| [aws_iam_policy_document.s3_endpoint](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/iam_policy_document) | data source |
| [aws_partition.current](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/partition) | data source |
| [aws_region.current](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/region) | data source |

## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| flow\_logs\_kms\_key\_arn | ARN of the logs-purpose CMK (from the kms block) encrypting the flow-log group. | `string` | n/a | yes |
| name\_prefix | Prefix for all resource names. | `string` | n/a | yes |
| availability\_zones | Exact availability zone names to span, in order (e.g. ["us-east-1a", "us-east-1b"]). When set, these zones are used as given, their number is the AZ count, and az\_count is ignored. Empty (the default) picks the first az\_count zones the region reports as available - convenient for a first deploy, but that pick can move when the list changes (a zone added, or one impaired at plan time), and a moved pick replans every subnet. Pin the zones for any stack that will hold PHI. | `list(string)` | `[]` | no |
| az\_count | Number of availability zones to span when availability\_zones is not set. The floor of 2 exists because a single-AZ deployment cannot honor the 164.308(a)(7)(ii)(B) disaster recovery expectation for infrastructure that is trivially multi-AZ-able. | `number` | `2` | no |
| enable\_dynamodb\_endpoint | Add a DynamoDB gateway endpoint (no charge) on the private and data route tables, with the same this-account-only policy as the other endpoints. Turn it on when you use the dynamodb block, so table traffic stays on the AWS backbone and works without NAT. | `bool` | `false` | no |
| enable\_nat\_gateway | Provision NAT for private-subnet egress. Disable only for fully endpoint-served workloads with no internet egress at all — which is also the strongest posture. | `bool` | `true` | no |
| interface\_endpoints | AWS services to reach via private interface endpoints instead of public endpoints over NAT. The default set covers what the other blocks need; add e.g. "sqs" or "events" as your app requires. | `set(string)` | <pre>[<br/>  "ecr.api",<br/>  "ecr.dkr",<br/>  "logs",<br/>  "secretsmanager",<br/>  "kms",<br/>  "ssm"<br/>]</pre> | no |
| log\_retention\_days | Retention for VPC flow logs. Defaults to six years — the documentation-retention convention, not a literal HIPAA log mandate (see docs/hipaa-principles.md §3). | `number` | `2192` | no |
| nat\_gateway\_per\_az | One NAT gateway per AZ (higher availability) instead of a single shared one (lower cost). Egress availability is an operational choice, not a compliance one. | `bool` | `false` | no |
| restrict\_s3\_endpoint\_to\_account\_buckets | Additionally deny, at the S3 gateway endpoint, any request for a bucket outside this account — closing the private-path exfiltration route a compromised task would otherwise have (164.312(a)(1)). Off by default because it can break legitimate reads of AWS- or vendor-owned buckets: ECR's image-layer bucket is carved out automatically, but package mirrors, SSM agent downloads, or third-party data feeds served from S3 are not. Turn it on, then add carve-outs as your image needs them. | `bool` | `false` | no |
| tags | Tags merged into every taggable resource. | `map(string)` | `{}` | no |
| vpc\_cidr | CIDR block for the VPC. Must be at least a /20 so the three subnet tiers can be carved. | `string` | `"10.0.0.0/16"` | no |

## Outputs

| Name | Description |
|------|-------------|
| availability\_zones | Availability zones the tiers span. |
| data\_subnet\_ids | Data-tier subnet IDs — databases live here; no route to the internet in either direction. |
| dynamodb\_endpoint\_id | ID of the DynamoDB gateway endpoint, or null when enable\_dynamodb\_endpoint is off. |
| nat\_public\_ips | Public IPs of the NAT gateways (empty when NAT is disabled) — for allowlisting with third parties. |
| private\_subnet\_ids | Private-tier subnet IDs — compute lives here (outbound-only internet via NAT). |
| public\_subnet\_ids | Public-tier subnet IDs — load balancers and NAT only. |
| vpc\_cidr | CIDR block of the VPC. |
| vpc\_endpoint\_sg\_id | Security group attached to the interface endpoints. |
| vpc\_id | ID of the VPC. |
<!-- END_TF_DOCS -->

## HIPAA control mapping

| Citation | Safeguard | Type | How this module addresses it | What remains yours |
|---|---|---|---|---|
| 164.312(a)(1) | Access control | Required | Tiered routing makes "database reachable from internet" structurally impossible; default SG stripped so nothing launches into allow-all; endpoint policies restrict every endpoint to this account's principals, with optional bucket-account scoping on S3 | Security groups on your workloads (the workload blocks manage theirs); human network access (VPN/SSM) policy; carve-outs if you enable `restrict_s3_endpoint_to_account_buckets` |
| 164.312(e)(1) | Transmission security | Required | Interface + gateway endpoints keep AWS-API traffic (S3, KMS, secrets) off public internet paths; endpoint SG admits TLS only | TLS *inside* connections (the data/edge blocks enforce their own); any non-AWS egress destinations you allow via NAT |
| 164.312(b) | Audit controls | Required | Flow logs capture ALL traffic verdicts to a KMS-encrypted group, six-year default retention | Reviewing flow logs / wiring them into detection (GuardDuty consumes them automatically when enabled) |
| 164.308(a)(7)(ii)(B) | Disaster recovery plan | Required | Two-AZ floor is enforced by validation, on `az_count` and on pinned `availability_zones` alike — a single-AZ network cannot honor multi-AZ recovery. `availability_zones` fixes the zones so the span cannot move under a running stack | Pinning the zones once the stack holds PHI; the actual DR plan: RTO/RPO targets, failover procedures, restore testing |
