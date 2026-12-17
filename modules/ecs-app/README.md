# ecs-app

An ECS Fargate service shaped for PHI-handling workloads — API and worker alike (omit
`target_group_arn`/`ingress_security_group_ids` for a worker; it then accepts no inbound
traffic at all).

- **No nodes**: Fargate means no AMIs, kernels, or SSH — that entire §164.308(a)(5) patch
  surface shifts to AWS under the BAA (ADR-0004).
- **Private by construction**: tasks run in the private tier with `assign_public_ip`
  hardcoded false.
- **Secrets are injected, never configured**: `secrets` takes Secrets Manager ARNs
  (e.g. `rds-postgres`'s `master_user_secret_arn`); values never appear in the task
  definition, Terraform state, or console. Plain `environment` is for non-secrets only.
- **Two identities** (§164.312(a)(2)(i)): the execution role (ECS pulling images and
  injecting secrets) is not the task role (your app). The task role ships **empty** —
  attach your app's least-privilege policies to `task_role_name` yourself; this module
  cannot guess them and refuses to over-grant.
- **Hardened defaults**: read-only root filesystem, ECS Exec off, deployment circuit
  breaker with auto-rollback, Container Insights on, logs CMK-encrypted with six-year
  default retention.
- **ECS Exec is audited when you turn it on** (§164.312(b)): an interactive shell in a
  PHI container is an access event, so `enable_execute_command = true` also configures
  session I/O logging to a CMK-encrypted group and encrypts the session channel under the
  same key — AWS's default does neither, leaving only the `ExecuteCommand` API call in
  CloudTrail and no record of what happened inside. The task role gets the SSM messaging
  grants the feature needs at the same time, so the flag works rather than failing at
  connect time. Who may use it (an IAM condition on `ecs:ExecuteCommand`) stays yours.

## Usage

```hcl
module "app" {
  source             = "valbarov/hipaa-blocks/aws//modules/ecs-app"
  version            = "0.5.1"
  name_prefix        = "myapp"
  vpc_id             = module.network.vpc_id
  private_subnet_ids = module.network.private_subnet_ids
  container_image    = "123456789012.dkr.ecr.us-east-1.amazonaws.com/myapp:1.4.2"

  target_group_arn           = module.alb.target_group_arn
  ingress_security_group_ids = [module.alb.alb_security_group_id]

  secrets = {
    DATABASE_SECRET = module.db.master_user_secret_arn
  }
  secrets_kms_key_arn = module.kms.key_arns["data"]
  logs_kms_key_arn    = module.kms.key_arns["logs"]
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
| [aws_cloudwatch_log_group.app](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_log_group) | resource |
| [aws_cloudwatch_log_group.container_insights](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_log_group) | resource |
| [aws_cloudwatch_log_group.exec](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_log_group) | resource |
| [aws_ecs_cluster.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/ecs_cluster) | resource |
| [aws_ecs_service.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/ecs_service) | resource |
| [aws_ecs_task_definition.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/ecs_task_definition) | resource |
| [aws_iam_role.execution](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role) | resource |
| [aws_iam_role.task](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role) | resource |
| [aws_iam_role_policy.execution](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role_policy) | resource |
| [aws_iam_role_policy.task_exec](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role_policy) | resource |
| [aws_security_group.service](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/security_group) | resource |
| [aws_vpc_security_group_ingress_rule.edge](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/vpc_security_group_ingress_rule) | resource |
| [aws_caller_identity.current](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/caller_identity) | data source |
| [aws_iam_policy_document.execution](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/iam_policy_document) | data source |
| [aws_iam_policy_document.task_exec](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/iam_policy_document) | data source |
| [aws_iam_policy_document.tasks_assume](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/iam_policy_document) | data source |
| [aws_region.current](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/region) | data source |

## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| container\_image | Container image URI (ECR recommended — the network block's ecr.* endpoints keep pulls private). | `string` | n/a | yes |
| logs\_kms\_key\_arn | ARN of the logs-purpose CMK (from the kms block) encrypting the container log group. | `string` | n/a | yes |
| name\_prefix | Prefix for all resource names. | `string` | n/a | yes |
| private\_subnet\_ids | Private-tier subnet IDs (from the network block). Tasks get no public IP — that is not a variable. | `list(string)` | n/a | yes |
| vpc\_id | VPC to place the service in (from the network block). | `string` | n/a | yes |
| container\_port | Port the application listens on. | `number` | `8080` | no |
| cpu | Task CPU units (Fargate sizes: 256, 512, 1024, ...). | `number` | `512` | no |
| desired\_count | Number of task replicas. The floor of 2 keeps the service alive through single-AZ impairment and deployments. | `number` | `2` | no |
| enable\_execute\_command | Allow `aws ecs execute-command` shells into tasks. Off by default: an interactive shell in a PHI-handling container is an access event. When enabled, this block records it — session I/O goes to a CMK-encrypted log group (/ecs/<name\_prefix>/exec) and the session channel is encrypted under the same key — and grants the task role the SSM messaging permissions the feature needs. What remains yours: deciding who may use it (an IAM condition on ecs:ExecuteCommand) and reading the sessions. | `bool` | `false` | no |
| environment | Plain environment variables (name => value). NEVER put secrets here — env vars appear in DescribeTaskDefinition output and console; use `secrets` instead. | `map(string)` | `{}` | no |
| ingress\_security\_group\_id | Deprecated: use ingress\_security\_group\_ids. Works only when the security group already exists at plan time; an ID created in the same apply (the alb block's) fails with "Invalid count argument". | `string` | `null` | no |
| ingress\_security\_group\_ids | Security groups allowed to reach container\_port (e.g. [module.alb.alb\_security\_group\_id]). Empty for workers, which accept no inbound traffic at all. | `list(string)` | `[]` | no |
| log\_retention\_days | Retention for container logs. Defaults to six years — the documentation-retention convention (see docs/hipaa-principles.md §3). | `number` | `2192` | no |
| memory | Task memory in MiB (must pair with a valid Fargate CPU size). | `number` | `1024` | no |
| read\_only\_root\_filesystem | Mount the container root filesystem read-only. Strong hardening default; disable only if the app must write outside a mounted volume, and prefer fixing the app. | `bool` | `true` | no |
| secrets | Secret environment variables (name => Secrets Manager secret ARN). Injected by ECS at start; values never appear in the task definition, state, or console. Wire rds-postgres's master\_user\_secret\_arn here. | `map(string)` | `{}` | no |
| secrets\_kms\_key\_arn | ARN of the CMK encrypting the referenced secrets (the data key, for RDS-managed secrets), so the execution role can decrypt them. Required when `secrets` is non-empty. | `string` | `null` | no |
| tags | Tags merged into every taggable resource. | `map(string)` | `{}` | no |
| target\_group\_arn | ALB target group to register tasks with (from the alb block). Null for services without an edge (workers). | `string` | `null` | no |

## Outputs

| Name | Description |
|------|-------------|
| cluster\_arn | ARN of the ECS cluster. |
| cluster\_name | Name of the ECS cluster. |
| log\_group\_name | Container log group name. |
| service\_name | Name of the ECS service. |
| service\_security\_group\_id | Security group of the tasks — wire into rds-postgres's allowed\_security\_group\_ids. |
| task\_role\_arn | ARN of the application task role. |
| task\_role\_name | Name of the application task role — attach your app's least-privilege policies to it in your root module. |
<!-- END_TF_DOCS -->

## HIPAA control mapping

| Citation | Safeguard | Type | How this module addresses it | What remains yours |
|---|---|---|---|---|
| 164.312(a)(1) | Access control | Required | Private-tier placement, no public IP (hardcoded), inbound only from the designated edge SG or nothing | The task role's policies — the app's own access scope is yours to write minimally |
| 164.312(a)(2)(i) | Unique user identification | Required | Distinct execution and task roles; per-service identity, no shared instance profile | Human access identities (SSO), and app-internal user identity |
| 164.312(d) | Authentication | Required | Secrets injected at start from Secrets Manager; credentials never in env-var plaintext, state, or console | Secret rotation cadence; how the app authenticates its own users |
| 164.312(b) | Audit controls | Required | Container stdout/stderr to a CMK-encrypted group, six-year default retention; Container Insights metrics; ECS Exec session I/O logged and channel-encrypted when enabled | **What the app logs** — PHI leaking into application logs is the classic violation this module cannot prevent; reading exec sessions and scoping who may open one |
| 164.308(a)(5)(ii)(B) | Protection from malicious software | Required | No consumer-managed nodes to patch (Fargate); read-only root filesystem resists runtime tampering | Image hygiene: base image updates, vulnerability scanning (ECR scan-on-push), dependency patching |
