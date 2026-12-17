# alb

The TLS edge: an internet-facing Application Load Balancer where the TLS 1.2 floor
(1.3 preferred, `ELBSecurityPolicy-TLS13-1-2-2021-06`) is hardcoded, port 80 exists only
to 301 clients to 443, invalid headers are dropped, and every request lands in an
access-log bucket with six-year default retention. Optional WAFv2 with the AWS Common and
KnownBadInputs managed rule groups (`enable_waf` — defense-in-depth, not a Security Rule
requirement; the mapping table is honest about that).

The access-log bucket uses SSE-S3 because ELB log delivery does not support customer-managed
KMS keys — documented in the checkov suppression. Access logs carry client IPs/paths/user
agents (audit metadata); request payloads never leave TLS.

**Termination note, honestly:** by default TLS terminates here and ALB→task traffic is
HTTP inside the private tier — a common, defensible posture within a VPC. If your risk
analysis requires encryption on every internal hop, set `end_to_end_tls = true`: the
target group and health checks switch to HTTPS, and your container terminates TLS on
`target_port` (a self-signed certificate works; ALB doesn't validate target certs). The
flag exists rather than a hardcode because it imposes a requirement on the application
image that infrastructure cannot meet for it.

## Usage

```hcl
module "alb" {
  source            = "valbarov/hipaa-blocks/aws//modules/alb"
  version           = "0.5.0"
  name_prefix       = "myapp"
  vpc_id            = module.network.vpc_id
  vpc_cidr          = module.network.vpc_cidr
  public_subnet_ids = module.network.public_subnet_ids
  certificate_arn   = "arn:aws:acm:us-east-1:123456789012:certificate/..."
  target_port       = 8080
  enable_waf        = true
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
| [aws_cloudwatch_log_group.waf](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_log_group) | resource |
| [aws_lb.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/lb) | resource |
| [aws_lb_listener.http_redirect](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/lb_listener) | resource |
| [aws_lb_listener.https](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/lb_listener) | resource |
| [aws_lb_target_group.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/lb_target_group) | resource |
| [aws_s3_bucket.access_logs](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/s3_bucket) | resource |
| [aws_s3_bucket_lifecycle_configuration.access_logs](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/s3_bucket_lifecycle_configuration) | resource |
| [aws_s3_bucket_ownership_controls.access_logs](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/s3_bucket_ownership_controls) | resource |
| [aws_s3_bucket_policy.access_logs](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/s3_bucket_policy) | resource |
| [aws_s3_bucket_public_access_block.access_logs](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/s3_bucket_public_access_block) | resource |
| [aws_s3_bucket_server_side_encryption_configuration.access_logs](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/s3_bucket_server_side_encryption_configuration) | resource |
| [aws_s3_bucket_versioning.access_logs](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/s3_bucket_versioning) | resource |
| [aws_security_group.alb](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/security_group) | resource |
| [aws_wafv2_web_acl.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/wafv2_web_acl) | resource |
| [aws_wafv2_web_acl_association.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/wafv2_web_acl_association) | resource |
| [aws_wafv2_web_acl_logging_configuration.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/wafv2_web_acl_logging_configuration) | resource |
| [aws_caller_identity.current](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/caller_identity) | data source |
| [aws_iam_policy_document.access_logs](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/iam_policy_document) | data source |

## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| certificate\_arn | ACM certificate ARN for the HTTPS listener. Certificate issuance/DNS validation is deliberately outside this module — it belongs to your domain, not your stack. | `string` | n/a | yes |
| name\_prefix | Prefix for all resource names. | `string` | n/a | yes |
| public\_subnet\_ids | Public-tier subnet IDs (from the network block). | `list(string)` | n/a | yes |
| vpc\_cidr | VPC CIDR (from the network block) — scopes the ALB's egress to targets inside the VPC only. | `string` | n/a | yes |
| vpc\_id | VPC to place the load balancer in (from the network block). | `string` | n/a | yes |
| access\_logs\_expiration\_days | Days before ALB access-log objects expire. Defaults to six years — the documentation-retention convention (see docs/hipaa-principles.md §3). | `number` | `2192` | no |
| enable\_deletion\_protection | Protect the ALB from deletion. Default true: deleting the edge of a PHI service should take two steps. Set false for disposable environments. | `bool` | `true` | no |
| enable\_waf | Attach a WAFv2 web ACL with the AWS Common and KnownBadInputs managed rule groups. Not a Security Rule requirement — defense-in-depth for internet-facing PHI APIs, recommended and ~$10+/mo. | `bool` | `false` | no |
| end\_to\_end\_tls | Speak HTTPS to targets as well, so TLS covers the ALB->task hop inside the private tier. Requires the application container to terminate TLS on target\_port (a self-signed certificate works — ALB does not validate target certificates). Off by default because it imposes a requirement on the app image the infrastructure cannot meet for it. | `bool` | `false` | no |
| health\_check\_path | HTTP path for target health checks. Make sure it needs no auth and touches no PHI. | `string` | `"/health"` | no |
| tags | Tags merged into every taggable resource. | `map(string)` | `{}` | no |
| target\_port | Port the target application listens on (ecs-app's container\_port). | `number` | `8080` | no |
| test\_mode | Ephemeral test stacks ONLY — never production. Turns deletion protection off regardless of enable\_deletion\_protection and sets force\_destroy on the access-log bucket, so `terraform destroy` removes the edge and its 164.312(b) access logs cleanly and unrecoverably (ADR-0005). | `bool` | `false` | no |
| waf\_log\_retention\_days | Retention for WAF logs (used only when enable\_waf = true). Defaults to six years — the documentation-retention convention (see docs/hipaa-principles.md §3). | `number` | `2192` | no |
| waf\_logs\_kms\_key\_arn | ARN of the logs-purpose CMK encrypting the WAF log group (used only when enable\_waf = true). Null leaves the group CloudWatch-default encrypted. | `string` | `null` | no |

## Outputs

| Name | Description |
|------|-------------|
| alb\_arn | ARN of the load balancer. |
| alb\_dns\_name | DNS name of the load balancer — point your domain's alias record here. |
| alb\_security\_group\_id | Security group of the ALB — wire into ecs-app's ingress\_security\_group\_ids. |
| alb\_zone\_id | Route 53 zone ID of the load balancer, for alias records. |
| target\_group\_arn | Target group ARN — wire into ecs-app's target\_group\_arn. |
| waf\_web\_acl\_arn | ARN of the WAF web ACL, or null when enable\_waf = false. |
<!-- END_TF_DOCS -->

## HIPAA control mapping

| Citation | Safeguard | Type | How this module addresses it | What remains yours |
|---|---|---|---|---|
| 164.312(e)(1) | Transmission security | Required | HTTPS-only service (80 is a 301), TLS 1.2 floor hardcoded, egress scoped to in-VPC targets; `end_to_end_tls` extends TLS to the ALB→task hop | If end_to_end_tls is off, the internal hop rides the private tier unencrypted — your risk analysis's call; when on, the container must terminate TLS; certificate lifecycle (ACM renewal is automatic, but the domain is yours) |
| 164.312(e)(2)(ii) | Encryption in transit | Addressable (treated as required) | Modern cipher policy; no downgrade path exposed as a variable | Client-side TLS verification; HSTS headers are an application concern |
| 164.312(b) | Audit controls | Required | Access logging always on, six-year default retention, TLS-only log bucket | Reviewing the logs; shipping them into your SIEM if you have one |
| 164.312(a)(1) | Access control | Required | Only 443/80 admitted; egress only to the target port inside the VPC; drop_invalid_header_fields hardcoded | AuthN/AuthZ of requests is the application's job (or add OIDC listener auth in a fork of this block) |
