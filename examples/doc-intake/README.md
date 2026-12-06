# doc-intake example

Shape C from [common-shapes.md](../../docs/common-shapes.md): document intake. Your API
hands out presigned upload URLs, documents land in a hardened PHI bucket, and a Lambda
function processes each one and records its metadata in DynamoDB.

```
your API (presigned PUT) -> s3-phi-bucket "intake" -> lambda-app processor -> dynamodb
```

- **No internet path at all.** The VPC has no NAT gateway. The processor reaches S3 and
  DynamoDB through gateway endpoints, which carry the this-account-only endpoint policy.
- **Failed processing is kept, encrypted.** S3 invokes the function asynchronously, so
  an event that fails all retries lands in the processor's CMK-encrypted dead-letter
  queue instead of disappearing.
- **The grants are in this file.** The processor may read `uploads/*` and write metadata
  items, and nothing else; the uploader policy (output `uploader_policy_json`) lets the
  role that issues presigned URLs write under `uploads/` and nothing else.
- Bucket and table are tagged for the `backup` block's plans.

```bash
cp terraform.tfvars.example terraform.tfvars   # fill in the processor image
terraform init
terraform plan
terraform apply
```

Prerequisites:

- The [account-baseline](../account-baseline/) stack already deployed in this account.
- The AWS BAA accepted in AWS Artifact ([shared responsibility](../../docs/shared-responsibility.md)).
- A container image for the processor in ECR. It receives standard S3 event
  notifications and needs `DOCUMENTS_TABLE` from its environment.

What you still owe after apply:

- **Object keys.** Generate them (a UUID) instead of using file names: names like
  `smith-john-mri.pdf` put PHI into the key, and keys appear in access logs, events, and
  the metadata table.
- **Presigned URL discipline.** Short expiry, one object per URL, and the content type
  you expect.
- **Malware scanning** of uploads before anything opens them (for example GuardDuty
  Malware Protection for S3, configured in the account-baseline stack).
- Attach `uploader_policy_json` to your API's role, wire `alert_topic_arn` on the backup
  block, and alarm on the processor's dead-letter queue depth.

To adapt: a heavy or long-running processor belongs on `ecs-app` (Fargate) reading from
an SQS queue instead of Lambda; the bucket, table, and grants stay the same.
