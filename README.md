# terraform-aws-hipaa-blocks

[![ci](https://github.com/valbarov/terraform-aws-hipaa-blocks/actions/workflows/ci.yml/badge.svg)](https://github.com/valbarov/terraform-aws-hipaa-blocks/actions/workflows/ci.yml)

Composable Terraform blocks for building HIPAA-eligible application infrastructure on AWS.

Pick only the blocks your application needs, wire them together in your own root module,
and get infrastructure where every control traces back to the specific HIPAA Security Rule
citation it addresses — and where the things HIPAA requires are hardcoded, not toggles you
can forget to set.

> **This repository cannot make you HIPAA compliant.** HIPAA compliance is an organizational
> property: administrative safeguards, workforce training, risk analysis, documented policies,
> and a signed AWS Business Associate Addendum (BAA) are prerequisites no Terraform module can
> provide. What this repository provides is the *technical safeguards* — encryption, access
> control, audit logging, backup — implemented as auditable code, with the boundary between
> "the code does this" and "you still have to do this" stated explicitly on every block.
> See [shared responsibility](docs/shared-responsibility.md). This is not legal advice.

## The method

This repository is built in four steps, and the documentation reads in the same order:

1. **[HIPAA principles](docs/hipaa-principles.md)** — the minimum bar. What the Security Rule
   actually requires of infrastructure, safeguard by safeguard, and what "HIPAA compliant
   infrastructure" can and cannot mean.
2. **[Common shapes](docs/common-shapes.md)** — a survey of the application architectures that
   need this: the API + database core, async workers, document intake, analytics.
3. **[Architecture](docs/architecture.md)** — the extraction. What those shapes share, and why
   those common parts became the blocks below.
4. **[Conventions](docs/conventions.md)** — the block contract: standard inputs and outputs,
   hardcoded compliance invariants, and how blocks compose.

## Block catalog

| Block | What it is | Primary HIPAA citations |
|---|---|---|
| [`kms`](modules/kms/) | Purpose-scoped customer-managed encryption keys (data / logs / backup) | 164.312(a)(2)(iv), 164.312(e)(2)(ii) |
| [`baseline`](modules/baseline/) | Account-level guardrails: CloudTrail, AWS Config + HIPAA conformance pack, GuardDuty, Security Hub, IAM password policy | 164.312(b), 164.312(c)(1), 164.308(a)(1)(ii)(D) |
| [`observability`](modules/observability/) | The alerting half of audit: CIS metric filters + alarms over trail events, encrypted SNS topic, GuardDuty/Security Hub findings routing | 164.308(a)(1)(ii)(D), 164.308(a)(6), 164.312(b) |
| [`network`](modules/network/) | VPC with public/private/data subnet tiers, VPC endpoints, flow logs | 164.312(e)(1), 164.312(a)(1) |
| [`s3-phi-bucket`](modules/s3-phi-bucket/) | S3 bucket hardened for PHI objects: SSE-KMS, versioning, TLS-only policy, access logging | 164.312(a)(1), 164.312(c)(1), 164.312(e)(1) |
| [`rds-postgres`](modules/rds-postgres/) | Encrypted PostgreSQL with forced TLS, private placement, managed secrets | 164.312(a)(2)(iv), 164.312(e)(1), 164.308(a)(7)(ii)(A) |
| [`backup`](modules/backup/) | AWS Backup vault and plans with tag-based selection, optional cross-region copy | 164.308(a)(7)(ii)(A), 164.308(a)(7)(ii)(B) |
| [`ecs-app`](modules/ecs-app/) | ECS Fargate service in private subnets with least-privilege roles and secret injection | 164.312(a)(1), 164.312(d), 164.312(b) |
| [`alb`](modules/alb/) | TLS 1.2+/1.3 edge with HTTP→HTTPS redirect, access logs, optional WAF | 164.312(e)(1), 164.312(e)(2)(ii) |
| [`secrets`](modules/secrets/) | Secrets Manager secrets under your CMK with no values in state, rotation scaffolding, optional named-reader restriction and cross-region replicas | 164.312(d), 164.312(a)(1), 164.312(a)(2)(iv) |
| [`dynamodb`](modules/dynamodb/) | DynamoDB table with CMK encryption, point-in-time recovery, and deletion protection hardcoded | 164.312(a)(2)(iv), 164.308(a)(7)(ii)(A), 164.312(c)(1) |
| [`elasticache-valkey`](modules/elasticache-valkey/) | Valkey cache with CMK encryption, required TLS, IAM authentication instead of a shared password | 164.312(a)(2)(iv), 164.312(e)(1), 164.312(d) |
| [`lambda-app`](modules/lambda-app/) | Lambda function in the private tier with CMK-encrypted environment, logs, and dead-letter queue | 164.312(a)(1), 164.312(a)(2)(iv), 164.312(b) |

The full safeguard-to-block traceability matrix — including the safeguards **no code can
cover** — is in [docs/compliance-matrix.md](docs/compliance-matrix.md), generated from
[docs/compliance.yaml](docs/compliance.yaml) and checked against every module README in CI.

Serving FHIR? [docs/fhir-healthlake.md](docs/fhir-healthlake.md) compares running your own
FHIR server on these blocks with AWS HealthLake, and lists the settings HealthLake needs.

## Quickstart

Assembly is copy, not configuration. Pick the example closest to your application shape,
copy it into your own repository as your root module, and delete the blocks you don't need:

- [`examples/account-baseline`](examples/account-baseline/) — account-level controls,
  deployed **once per AWS account** (CloudTrail, Config, GuardDuty, Security Hub).
- [`examples/minimal-api-db`](examples/minimal-api-db/) — the most common PHI-handling shape:
  an API on ECS Fargate behind an ALB, PostgreSQL, backups. Deployed **once per application**.
- [`examples/full-stack`](examples/full-stack/) — minimal-api-db plus PHI object storage
  and WAF.
- [`examples/doc-intake`](examples/doc-intake/) — document intake (Shape C): uploads to a
  PHI bucket, a Lambda processor in a VPC with no internet path, metadata in DynamoDB.
- [`examples/cross-region-dr`](examples/cross-region-dr/) — the data tier with every
  recovery point copied to a locked vault in a second region, secrets replicated, and a
  restore runbook.

```hcl
module "kms" {
  source      = "valbarov/hipaa-blocks/aws//modules/kms"
  version     = "0.5.1"
  name_prefix = "myapp"
}

module "network" {
  source                = "valbarov/hipaa-blocks/aws//modules/network"
  version               = "0.5.1"
  name_prefix           = "myapp"
  flow_logs_kms_key_arn = module.kms.key_arns["logs"]
}
# ... continue wiring outputs to inputs; see examples/
```

All blocks are published on the
[Terraform Registry](https://registry.terraform.io/modules/valbarov/hipaa-blocks/aws/latest);
git sources (`github.com/valbarov/terraform-aws-hipaa-blocks//modules/<block>?ref=v0.5.1`)
work as well.

Before deploying anything that will touch PHI:

1. **Sign the AWS BAA** (AWS Artifact → Agreements). Without it, nothing else matters.
2. Read the [shared responsibility doc](docs/shared-responsibility.md) — it lists what
   remains your job after `terraform apply`.
3. Confirm every service you add on top is on the current
   [AWS HIPAA-eligible services list](https://aws.amazon.com/compliance/hipaa-eligible-services-reference/) —
   the list changes; this repo was last checked against it in August 2026.

## Design stance

- **Compliance invariants are not variables.** If the Security Rule requires it, there is no
  toggle: storage encryption, TLS enforcement, log file validation, and private placement are
  hardcoded. Variables exist only for things a compliant deployment may legitimately vary.
  ([ADR-0002](docs/decisions/0002-hardcoded-compliance-invariants.md))
- **Flat wiring.** Blocks never call each other; all composition is explicit output→input in
  *your* root module, so `terraform plan` shows the whole story.
  ([ADR-0001](docs/decisions/0001-pluggable-blocks-not-monolith.md))
- **No third-party module dependencies.** Every resource is first-party HCL you can read and
  audit. ([ADR-0003](docs/decisions/0003-no-community-module-dependencies.md))

## Testing on a real AWS account

Use a **dedicated sandbox account**: `account-baseline` claims one-per-account resources
(Config recorder, GuardDuty detector, Security Hub) and mutates account-wide settings, so
it collides with anything already living in the account.

1. **Create a scoped deployer identity.** [`docs/testing/`](docs/testing/) ships
   ready-to-attach IAM policies with the strict-minimal permissions the blocks need
   (resource-scoped to the `hipaa-test-*` name prefix where the service allows it —
   adjust if you deploy under another `name_prefix`). `test-user-policy-data.json` covers
   the `secrets`, `dynamodb`, `elasticache-valkey`, and `lambda-app` blocks; it has not
   yet been exercised against a live account.
2. **Deploy with `test_mode = true`** in your (gitignored) `terraform.tfvars`. The blocks
   deliberately obstruct `terraform destroy` — RDS and DynamoDB deletion protection,
   final snapshots, buckets and a backup vault that refuse to delete while non-empty. The
   `test_mode` flag ([ADR-0005](docs/decisions/0005-test-mode.md)) lifts exactly that
   friction and nothing else, so a test stack tears down cleanly with one
   `terraform destroy`. It defaults to `false`, is pinned there by tests, and must never
   be set on a stack holding real PHI.
3. Stacks deployed *without* `test_mode` need the manual teardown steps in
   [`docs/testing/destroy-cleanup.sh`](docs/testing/destroy-cleanup.sh).

Every block also carries offline invariant tests pinning its hardcoded controls — run
them with `terraform test` inside any `modules/*` directory; no credentials needed.

Every example is also applied and destroyed in CI against a local
[moto](https://github.com/getmoto/moto) server, which catches ordering, plan-time, and
teardown bugs without an AWS account. moto does not enforce IAM or KMS key policies, so a
pass does not prove AWS would accept the stack. The few resources moto cannot handle are
listed with the reason in [`tests/moto/unsupported.txt`](tests/moto/unsupported.txt). To
run it locally:

```sh
pip install "moto[server]==5.2.6"
MOTO_IAM_LOAD_MANAGED_POLICIES=true moto_server -p 5000 &
python tests/moto/smoke.py examples/doc-intake -var test_mode=true -var processor_image=123456789012.dkr.ecr.us-east-1.amazonaws.com/intake:1
```

## Requirements

- Terraform >= 1.9
- AWS provider ~> 6.0

## License

[Apache-2.0](LICENSE)
