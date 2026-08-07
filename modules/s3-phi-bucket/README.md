# s3-phi-bucket

An S3 bucket hardened for PHI objects, plus its access-log sibling.

The PHI bucket: SSE-KMS with *your provided* data CMK (bucket-key enabled), versioning,
BucketOwnerEnforced (ACLs disabled entirely), all four public-access blocks, server access
logging, lifecycle transitions, and a bucket policy that denies plaintext transport and any
upload that explicitly requests non-CMK encryption. Optional S3 Object Lock (governance
mode) for records that must be WORM-immutable.

The access-log bucket uses SSE-S3 (AES256) because S3 server-access-log delivery does not
support customer-managed KMS keys — the checkov suppression in `main.tf` documents this.
Access logs carry requester and key metadata, not object contents.

One deliberate non-feature: nothing in this module grants read/write access. Grant your
application role `s3:GetObject`/`s3:PutObject` scoped to `bucket_arn` in your root module —
minimum necessary is your call to make, per object prefix if warranted.

> Design note: keep patient identifiers out of object keys. Keys appear in access logs,
> CloudTrail data events, error messages, and URLs — surfaces you don't want PHI on.

## Usage

```hcl
module "documents" {
  source         = "github.com/valbarov/hipaa-aws-blocks//modules/s3-phi-bucket?ref=v0.1.0"
  name_prefix    = "myapp"
  bucket_purpose = "documents"
  kms_key_arn    = module.kms.key_arns["data"]
}
```

<!-- BEGIN_TF_DOCS -->
<!-- END_TF_DOCS -->

## HIPAA control mapping

| Citation | Safeguard | Type | How this module addresses it | What remains yours |
|---|---|---|---|---|
| 164.312(a)(1) | Access control | Required | Public access structurally blocked; ACLs disabled; no access granted by default — every grant is an explicit, reviewable policy you write | Those grants: least-privilege prefixes, presigned-URL discipline, who gets s3:Delete* |
| 164.312(a)(2)(iv) | Encryption at rest | Addressable (treated as required) | Default SSE-KMS with your CMK; explicit wrong-key/wrong-algorithm uploads denied by policy | Key governance (kms block); client-side encryption if your threat model wants it |
| 164.312(c)(1) | Integrity | Required | Versioning preserves overwritten/deleted objects; optional Object Lock for WORM retention | Deciding what warrants Object Lock; monitoring delete/version activity |
| 164.312(e)(1) | Transmission security | Required | aws:SecureTransport deny — plaintext requests rejected regardless of caller identity | TLS verification in clients; VPC endpoint policies if you restrict paths further |
| 164.312(b) | Audit controls | Required | Server access logging to the sibling bucket, six-year default retention | Enabling CloudTrail S3 data events if you need per-object API audit (cost decision); reviewing the logs |
