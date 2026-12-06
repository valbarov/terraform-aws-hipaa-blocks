# secrets

Secrets Manager secrets for the credentials that open the door to PHI — API keys,
application database users, partner tokens — with the controls around them and none of
their values in Terraform.

- **Every secret is encrypted with your data CMK**, never the AWS-managed
  `aws/secretsmanager` key, so key access stays the auditable, revocable control.
- **No values in state.** The block creates the secret and its controls, not its value:
  a value set through Terraform sits in state in plaintext, and state is a copy of the
  credential that nobody rotates. Set the first value out of band (below) or let a
  rotation function generate it.
- **Rotation scaffolding.** Give a secret a `rotation_lambda_arn` (for example a function
  hosted by the [`lambda-app`](../lambda-app/) block, built from AWS's rotation templates)
  and the block wires the schedule (1–90 days, default 30), lets Secrets Manager invoke
  the function for that secret only, and renders the IAM policy the function's role needs
  (`rotation_function_policy_json`). Failed or abandoned rotations can be routed to the
  observability alert topic (`alert_topic_arn`).
- **Optional read restriction.** `reader_principal_arns` adds a resource policy that denies
  `GetSecretValue` to everyone else — including roles with broad `secretsmanager:*` IAM
  grants. Administration (describe, rotate, edit the policy) stays possible.
- **Optional replication** to other regions (`replica_kms_key_arns`), each replica under a
  CMK in its own region, so a recovery stack can start without re-issuing credentials.
- A 30-day recovery window by default (7-day floor): deleting the only copy of a
  credential is an outage, and the window is the undo.

The RDS master credential does not belong here: `rds-postgres` already keeps it in a
Secrets Manager secret that RDS generates and rotates. Use this block for everything else.

## Usage

```hcl
module "secrets" {
  source      = "valbarov/hipaa-blocks/aws//modules/secrets"
  version     = "0.5.0"
  name_prefix = "myapp"
  kms_key_arn = module.kms.key_arns["data"]

  secrets = {
    payments-api = { description = "Payment processor API key (rotated by the processor)" }
    app-db-user = {
      description         = "Application database user"
      rotation_lambda_arn = module.rotator.function_arn
    }
  }

  alert_topic_arn = var.alert_topic_arn # the observability block's sns_topic_arn
}

# The rotation function needs to read and write exactly the rotated secrets:
resource "aws_iam_role_policy" "rotator" {
  role   = module.rotator.role_name
  policy = module.secrets.rotation_function_policy_json
}

# Inject into a service without plaintext:
#   module "app" { secrets = { PAYMENTS_API_KEY = module.secrets.secret_arns["payments-api"] } ... }
```

Set a first value without it touching Terraform or shell history:

```bash
aws secretsmanager put-secret-value \
  --secret-id myapp/payments-api \
  --secret-string file://payments-api.json   # then delete the file
```

Until a secret has a value, services that inject it fail to start — which is the
correct failure.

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
| [aws_cloudwatch_event_rule.rotation_failures](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_event_rule) | resource |
| [aws_cloudwatch_event_target.rotation_failures](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_event_target) | resource |
| [aws_lambda_permission.rotation](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/lambda_permission) | resource |
| [aws_secretsmanager_secret.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/secretsmanager_secret) | resource |
| [aws_secretsmanager_secret_policy.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/secretsmanager_secret_policy) | resource |
| [aws_secretsmanager_secret_rotation.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/secretsmanager_secret_rotation) | resource |
| [aws_caller_identity.current](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/caller_identity) | data source |
| [aws_iam_policy_document.read_restriction](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/iam_policy_document) | data source |

## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| kms\_key\_arn | ARN of the data-purpose CMK (from the kms block) encrypting every secret. A secret that grants access to PHI is PHI-adjacent and gets the same key boundary as the data. | `string` | n/a | yes |
| name\_prefix | Prefix for all resource names. Secrets are named <name\_prefix>/<key>. | `string` | n/a | yes |
| secrets | Secrets to create, keyed by a short slug (the secret is named <name\_prefix>/<key>). Keep PHI out of the slug and the description: both are metadata visible to anyone with secretsmanager:ListSecrets.<br/><br/>rotation\_lambda\_arn: ARN of a rotation function (for example one hosted by the lambda-app block). When set, Secrets Manager rotates the secret every rotation\_days days and this block lets it invoke the function. Null means the secret is rotated by whoever issued it.<br/>rotation\_days: rotation interval, 1 to 90 days. Default 30. | <pre>map(object({<br/>    description         = string<br/>    rotation_lambda_arn = optional(string)<br/>    rotation_days       = optional(number, 30)<br/>  }))</pre> | n/a | yes |
| alert\_topic\_arn | SNS topic ARN (the observability block's sns\_topic\_arn) for failed or abandoned rotations. Only used when at least one secret has a rotation function. Relies on the CloudTrail trail from the baseline block. | `string` | `null` | no |
| reader\_principal\_arns | IAM role or user ARNs allowed to read secret values (for example the ecs-app execution role and a rotation function's role). When set, a resource policy on every secret denies secretsmanager:GetSecretValue to everyone else, including principals with broad IAM grants. Empty (default) leaves reading to IAM alone. | `list(string)` | `[]` | no |
| recovery\_window\_in\_days | Days a deleted secret stays recoverable. The 30-day maximum is the default: deleting the only copy of a database credential is an outage, and the window is the undo. | `number` | `30` | no |
| replica\_kms\_key\_arns | Map of region => CMK ARN in that region. Every secret is replicated to each region and encrypted there with the given key, so a regional recovery stack can start without re-issuing credentials (164.308(a)(7)(ii)(B)). Empty (default) keeps secrets in this region only. | `map(string)` | `{}` | no |
| tags | Tags merged into every taggable resource. | `map(string)` | `{}` | no |

## Outputs

| Name | Description |
|------|-------------|
| rotation\_function\_policy\_json | IAM policy JSON the rotation function's role needs: read, write, and restage exactly the rotated secrets, plus use of the secrets' key. Attach it to the function role in your root module (for a lambda-app function: aws\_iam\_role\_policy on its role\_name). Null when no secret has a rotation function. |
| secret\_arns | Map of key => secret ARN. Wire entries into ecs-app's secrets input (name => ARN) to inject values without plaintext. |
| secret\_names | Map of key => secret name (<name\_prefix>/<key>), for setting the first value out of band. |
<!-- END_TF_DOCS -->

## HIPAA control mapping

| Citation | Safeguard | Type | How this module addresses it | What remains yours |
|---|---|---|---|---|
| 164.312(d) | Person or entity authentication | Required | Machine credentials live in one managed place; rotation schedule, invoke permission, and rotation-role policy wired for any secret with a function; failed rotations routed to the alert topic | The rotation function's logic; rotating third-party credentials with their issuers; how your app authenticates its own users |
| 164.312(a)(1) | Access control | Required | Values are never in state or code; optional resource policy limits reads to named principals even against broad IAM grants; public policies blocked | Choosing the readers; the IAM grants themselves; access reviews |
| 164.312(a)(2)(iv) | Encryption at rest | Addressable (treated as required) | Every secret (and every replica) under your CMK | Key governance (kms block) |
| 164.312(b) | Audit controls | Required | Every read and rotation is a CloudTrail event (baseline trail); rotation failures raise an alert | Reviewing who reads which secret, and acting on the alerts |
| 164.308(a)(7)(ii)(B) | Disaster recovery plan | Required | 30-day recovery window on deletion; optional cross-region replicas | Including credentials in your DR runbook and testing them in the recovery region |
