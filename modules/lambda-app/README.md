# lambda-app

A Lambda function for PHI-handling event work — document processing, queue consumers,
Secrets Manager rotation — placed in the private tier with the same logging and key
boundaries as `ecs-app`.

- **Always in the VPC's private subnets** (not a variable): that is how a function reaches
  the data tier, and it keeps its traffic under the VPC's flow logs and endpoint policies.
  Its security group takes no inbound traffic.
- **Environment variables are encrypted with your data CMK**, not Lambda's AWS-managed key.
  Secret *values* never go in them: list secret ARNs in `secret_arns` and the function
  reads them at runtime.
- **A CMK-encrypted dead-letter queue** catches failed asynchronous invocations, with a
  TLS-only queue policy and 14-day retention. PHI stuck in a DLQ is still PHI.
- **Logs go to a pre-created, CMK-encrypted log group** (JSON format, six-year default
  retention) — not one Lambda creates for itself with AWS-owned encryption and no expiry.
- **A least-privilege execution role**: logs, VPC network interfaces, the DLQ, the data
  key, and the listed secrets. Your function's own data access is added in your root
  module on `role_name`, where it is visible.
- Code from a container image, an S3 zip, or a local zip; optional code signing and
  reserved concurrency.

Lambda is on the AWS HIPAA-eligible services list; Fargate (`ecs-app`) remains the default
compute block for long-lived services ([ADR-0004](../../docs/decisions/0004-fargate-as-primary-compute.md)).
Use this block for event-driven and short work.

## Usage

```hcl
module "processor" {
  source             = "valbarov/hipaa-blocks/aws//modules/lambda-app"
  version            = "0.5.0"
  name_prefix        = "myapp"
  function_purpose   = "intake"
  vpc_id             = module.network.vpc_id
  private_subnet_ids = module.network.private_subnet_ids
  image_uri          = var.processor_image
  kms_key_arn        = module.kms.key_arns["data"]
  logs_kms_key_arn   = module.kms.key_arns["logs"]
}
```

The function reaches AWS APIs through the network block's endpoints or NAT. A function
that calls KMS, Secrets Manager, or Logs works on the default endpoint set; add `sqs` to
`interface_endpoints` if it reads queues without NAT, and turn on
`enable_dynamodb_endpoint` for DynamoDB.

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
| [aws_cloudwatch_log_group.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_log_group) | resource |
| [aws_iam_role.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role) | resource |
| [aws_iam_role_policy.execution](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role_policy) | resource |
| [aws_lambda_function.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/lambda_function) | resource |
| [aws_security_group.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/security_group) | resource |
| [aws_sqs_queue.dlq](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/sqs_queue) | resource |
| [aws_sqs_queue_policy.dlq](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/sqs_queue_policy) | resource |
| [aws_iam_policy_document.assume](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/iam_policy_document) | data source |
| [aws_iam_policy_document.dlq](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/iam_policy_document) | data source |

## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| kms\_key\_arn | ARN of the data-purpose CMK (from the kms block) encrypting environment variables and the dead-letter queue. | `string` | n/a | yes |
| logs\_kms\_key\_arn | ARN of the logs-purpose CMK (from the kms block) encrypting the function's log group. | `string` | n/a | yes |
| name\_prefix | Prefix for all resource names. The function is named <name\_prefix>-<function\_purpose>. | `string` | n/a | yes |
| private\_subnet\_ids | Private-tier subnet IDs (from the network block). VPC placement is not a variable: it is how the function reaches the data tier, and it keeps its traffic under flow logs and endpoint policies. | `list(string)` | n/a | yes |
| vpc\_id | VPC the function runs in (from the network block). | `string` | n/a | yes |
| architecture | Instruction set: x86\_64 or arm64. | `string` | `"x86_64"` | no |
| code\_signing\_config\_arn | Code signing configuration ARN. When set, Lambda refuses packages not signed by your trusted profiles (164.312(c)(1) integrity of the code that handles PHI). | `string` | `null` | no |
| description | Function description. | `string` | `null` | no |
| environment | Plain environment variables (name => value), encrypted at rest with kms\_key\_arn. NEVER put secret values here — they show in GetFunctionConfiguration output and the console; put the secret's ARN here and grant it through secret\_arns. | `map(string)` | `{}` | no |
| filename | Path to a local deployment zip. | `string` | `null` | no |
| function\_purpose | Short slug for what the function does (e.g. "intake", "rotator"). Keep PHI out of it. | `string` | `"fn"` | no |
| handler | Handler for zip packages (e.g. "app.handler"). Ignored for images. | `string` | `null` | no |
| image\_uri | Container image URI (ECR). Set exactly one of image\_uri, s3\_bucket + s3\_key, or filename. | `string` | `null` | no |
| log\_retention\_days | Retention for function logs. Defaults to six years — the documentation-retention convention (see docs/hipaa-principles.md §3). | `number` | `2192` | no |
| memory\_size | Memory in MB. Sizing is operational, not compliance. | `number` | `512` | no |
| reserved\_concurrent\_executions | Concurrency reserved for (and capping) the function. Null leaves it unreserved. | `number` | `null` | no |
| runtime | Runtime for zip packages (e.g. "python3.13"). Ignored for images. Pick a runtime with time left before its deprecation date: a deprecated runtime stops receiving security patches (164.308(a)(5)). | `string` | `null` | no |
| s3\_bucket | S3 bucket holding the deployment zip (with s3\_key). | `string` | `null` | no |
| s3\_key | S3 key of the deployment zip (with s3\_bucket). | `string` | `null` | no |
| secret\_arns | Secrets Manager secret ARNs the function may read at runtime (e.g. from the secrets or rds-postgres blocks). Lambda has no native secret injection, so the function fetches them itself. | `list(string)` | `[]` | no |
| secrets\_kms\_key\_arn | CMK encrypting the secrets in secret\_arns, when it is not kms\_key\_arn. | `string` | `null` | no |
| source\_code\_hash | Base64 SHA-256 of the package, so a changed zip redeploys (e.g. filebase64sha256("build/fn.zip")). Not needed for images. | `string` | `null` | no |
| tags | Tags merged into every taggable resource. | `map(string)` | `{}` | no |
| timeout | Timeout in seconds. | `number` | `30` | no |

## Outputs

| Name | Description |
|------|-------------|
| dead\_letter\_queue\_arn | ARN of the CMK-encrypted dead-letter queue for failed asynchronous invocations. |
| function\_arn | ARN of the function — e.g. a secrets block's rotation\_lambda\_arn, or the target of an S3 notification or event source mapping. |
| function\_name | Name of the function. |
| invoke\_arn | Invoke ARN, for API Gateway integrations. |
| role\_arn | ARN of the function's execution role (e.g. for a secrets block's reader\_principal\_arns). |
| role\_name | Name of the function's execution role. It carries only logging, VPC, DLQ, key, and listed-secret grants; attach your function's own data access here in your root module. |
| security\_group\_id | Security group of the function — list it in rds-postgres or elasticache-valkey allowed\_security\_group\_ids. |
<!-- END_TF_DOCS -->

## HIPAA control mapping

| Citation | Safeguard | Type | How this module addresses it | What remains yours |
|---|---|---|---|---|
| 164.312(a)(1) | Access control | Required | Private-tier placement hardcoded; no inbound; execution role carries no data access by default | The grants you add on `role_name`; who may invoke the function |
| 164.312(a)(2)(iv) | Encryption at rest | Addressable (treated as required) | Environment variables and the DLQ under your data CMK; logs under the logs CMK | Key governance (kms block); not writing secret values into environment variables |
| 164.312(b) | Audit controls | Required | Function logs to a CMK-encrypted group with six-year default retention; invocations and configuration changes in CloudTrail | **What the function logs** — event payloads printed to the log are PHI in the log; reading the logs |
| 164.312(c)(1) | Integrity | Required | Optional code signing refuses unsigned packages; failed async events are kept in the DLQ for 14 days instead of dropped | Setting up a signing profile; replaying or purging dead letters under a documented procedure |
| 164.312(d) | Person or entity authentication | Required | Secrets read at runtime from Secrets Manager, scoped to the listed ARNs | Caching secrets sensibly in the function; rotation (secrets block) |
| 164.308(a)(5)(ii)(B) | Protection from malicious software | Required | No servers to patch; runtime patches applied by AWS | Choosing a supported runtime and moving off it before deprecation; image and dependency hygiene |
