# ecs-app

An ECS Fargate service shaped for PHI-handling workloads — API and worker alike (omit
`target_group_arn`/`ingress_security_group_id` for a worker; it then accepts no inbound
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
- **Hardened defaults**: read-only root filesystem, ECS Exec off (an interactive shell in
  a PHI container is an auditable access event — the variable description tells you what
  turning it on obligates), deployment circuit breaker with auto-rollback, Container
  Insights on, logs CMK-encrypted with six-year default retention.

## Usage

```hcl
module "app" {
  source             = "github.com/valbarov/hipaa-aws-blocks//modules/ecs-app?ref=v0.1.0"
  name_prefix        = "myapp"
  vpc_id             = module.network.vpc_id
  private_subnet_ids = module.network.private_subnet_ids
  container_image    = "123456789012.dkr.ecr.us-east-1.amazonaws.com/myapp:1.4.2"

  target_group_arn          = module.alb.target_group_arn
  ingress_security_group_id = module.alb.alb_security_group_id

  secrets = {
    DATABASE_SECRET = module.db.master_user_secret_arn
  }
  secrets_kms_key_arn = module.kms.key_arns["data"]
  logs_kms_key_arn    = module.kms.key_arns["logs"]
}
```

<!-- BEGIN_TF_DOCS -->
<!-- END_TF_DOCS -->

## HIPAA control mapping

| Citation | Safeguard | Type | How this module addresses it | What remains yours |
|---|---|---|---|---|
| 164.312(a)(1) | Access control | Required | Private-tier placement, no public IP (hardcoded), inbound only from the designated edge SG or nothing | The task role's policies — the app's own access scope is yours to write minimally |
| 164.312(a)(2)(i) | Unique user identification | Required | Distinct execution and task roles; per-service identity, no shared instance profile | Human access identities (SSO), and app-internal user identity |
| 164.312(d) | Authentication | Required | Secrets injected at start from Secrets Manager; credentials never in env-var plaintext, state, or console | Secret rotation cadence; how the app authenticates its own users |
| 164.312(b) | Audit controls | Required | Container stdout/stderr to a CMK-encrypted group, six-year default retention; Container Insights metrics | **What the app logs** — PHI leaking into application logs is the classic violation this module cannot prevent |
| 164.308(a)(5)(ii)(B) | Protection from malicious software | Required | No consumer-managed nodes to patch (Fargate); read-only root filesystem resists runtime tampering | Image hygiene: base image updates, vulnerability scanning (ECR scan-on-push), dependency patching |
