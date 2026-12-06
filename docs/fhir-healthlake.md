# FHIR and AWS HealthLake with these blocks

*Guidance, not a block. Shape E in [common-shapes.md](common-shapes.md) — FHIR APIs for
partners and EHR integrations — often starts with a question this page answers: run a
FHIR server yourself, or use AWS HealthLake?*

## Two ways to serve FHIR

| | Your own FHIR server | AWS HealthLake |
|---|---|---|
| What it is | An open-source or commercial FHIR server (HAPI FHIR, for example) on `ecs-app`, with `rds-postgres` as its store, behind `alb` | A managed FHIR R4 data store with a FHIR REST API, import and export jobs, and search |
| Built from these blocks | Entirely: Shape A with a FHIR server as the app | Partly: keys, network path, buckets for import/export, audit |
| You run | The server, its upgrades, its search indexes, its scaling | Nothing below the API |
| Encryption, TLS, private placement | Hardcoded by the blocks | Set by you when the data store is created (see below) |
| Fit | Full control of profiles, extensions, and FHIR versions; FHIR next to your existing relational data | You want a FHIR store and not a FHIR server project; FHIR R4 is enough |

Both are HIPAA-eligible paths: ECS, RDS, and HealthLake are all on the AWS
HIPAA-eligible services list. Check the list again before you deploy — it changes.

## Why HealthLake is not a block

The blocks use only the `hashicorp/aws` provider, and it has no HealthLake resource (checked
against provider 6.58.0). Managing a data store from Terraform takes the `awscc` provider
(Cloud Control, resource type `AWS::HealthLake::FHIRDatastore`), and a block would make
every consumer carry a second provider for one resource. The choices that matter are also
made once, at creation, and most cannot be changed afterwards — so this page lists them
instead.

## Setting up a HealthLake data store the way the blocks would

1. **Encrypt with your data key, not the AWS-owned key.** The encryption setting is fixed
   when the data store is created; changing it means a new data store and a migration.
   Use the `kms` block's data key:

   ```bash
   aws healthlake create-fhir-datastore \
     --datastore-name myapp-fhir \
     --datastore-type-version R4 \
     --sse-configuration '{"KmsEncryptionConfig":{"CmkType":"CUSTOMER_MANAGED_KMS_KEY","KmsKeyId":"<module.kms.key_arns[\"data\"]>"}}'
   ```

   The principal that creates the data store needs permissions on the key (create a grant,
   describe, generate data keys, decrypt). The "customer managed keys" section of the
   HealthLake developer guide lists them; grant them through IAM, which the `kms` block's
   key policy delegates to.

2. **Reach it privately.** HealthLake supports interface VPC endpoints (AWS PrivateLink).
   Add it to the `network` block so FHIR traffic from your tasks and functions stays on the
   AWS backbone, under the same this-account-only endpoint policy as the other endpoints:

   ```hcl
   module "network" {
     # ...
     interface_endpoints = ["ecr.api", "ecr.dkr", "logs", "secretsmanager", "kms", "ssm", "healthlake"]
   }
   ```

3. **Choose how clients authenticate.** The default is AWS SigV4 with IAM — right for your
   own services (`ecs-app` task roles, `lambda-app` function roles). Partner and app access
   with end-user context is what SMART on FHIR is for; HealthLake supports it through an
   identity provider configuration set at creation. Either way, grant each role only the
   HealthLake actions it uses (for example `healthlake:ReadResource` and
   `healthlake:SearchWithGet` for a read-only client) on the data store's ARN, never
   `healthlake:*` on `*` (§164.312(a)(1)).

4. **Keep import and export buckets inside the boundary.** Bulk import reads NDJSON from
   S3 and export writes to S3: use `s3-phi-bucket` buckets (CMK, TLS-only, access logs,
   versioning), and give the HealthLake data access role only those buckets and keys.

5. **Plan recovery explicitly.** A managed data store does not make a recovery plan.
   Decide how you would rebuild it — for example scheduled export jobs into an
   `s3-phi-bucket`, which the `backup` block's tag selection then covers — and test the
   rebuild (§164.308(a)(7)).

6. **Audit both planes.** The `baseline` trail records HealthLake management calls
   (create, delete, import, export). Check in the HealthLake and CloudTrail documentation
   which FHIR data operations are logged and whether they need data-event selectors; the
   `baseline` block configures data events for S3 only.

## HIPAA control mapping

| Citation | Safeguard | Type | How the blocks support it | What remains yours |
|---|---|---|---|---|
| 164.312(a)(2)(iv) | Encryption at rest | Addressable (treated as required) | The `kms` data key, used at data store creation | Choosing the customer managed key at creation — it cannot be added later |
| 164.312(e)(1) | Transmission security | Required | HealthLake interface endpoint through the `network` block; the FHIR API is TLS-only | Client TLS verification; partner connectivity |
| 164.312(a)(1) | Access control | Required | Per-role grants from `ecs-app` / `lambda-app` roles; endpoint policy limited to this account | IAM grants per data store; SMART on FHIR scopes; minimum necessary in what each client may read |
| 164.312(d) | Person or entity authentication | Required | SigV4 with per-service roles | End-user authentication through your identity provider (SMART on FHIR) |
| 164.312(b) | Audit controls | Required | `baseline` trail for management calls | Data-operation audit coverage; reading it |
| 164.308(a)(7)(ii)(A) | Data backup plan | Required | `s3-phi-bucket` + `backup` for export copies | The export schedule and a tested rebuild |
| 164.314(a) | Business associate contracts | Required | — | HealthLake is covered by the AWS BAA only once you have accepted it; every partner reading FHIR data needs its own agreement |
