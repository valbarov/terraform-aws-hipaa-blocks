# minimal-api-db example

Shape A from [common-shapes.md](../../docs/common-shapes.md): an API on ECS Fargate behind
a TLS-only ALB, PostgreSQL in the no-internet data tier, KMS everywhere, daily backups.
Six blocks, ~60 lines of wiring — this file *is* the composition documentation.

```bash
cp terraform.tfvars.example terraform.tfvars   # fill in your cert + image
terraform init
terraform plan
terraform apply
```

Prerequisites:

- The [account-baseline](../account-baseline/) stack already deployed in this account.
- The AWS BAA accepted in AWS Artifact ([shared responsibility](../../docs/shared-responsibility.md)).
- An ACM certificate for your domain, and a container image in ECR.

What you still owe after apply (the short list — the per-module READMEs carry the full
"What remains yours" columns): attach your app's IAM policies to `app_task_role_name`,
point DNS at `alb_dns_name`, schedule restore tests, and read the logs you're now
collecting.

To adapt: delete blocks your shape doesn't need (a worker service needs no `alb` — drop
it and the `target_group_arn`/`ingress_security_group_ids` lines), add blocks it does
(`s3-phi-bucket` for documents — see [full-stack](../full-stack/)).
