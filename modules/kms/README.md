# kms

Purpose-scoped customer-managed KMS keys — the root of every other block's encryption story.

Creates one CMK per purpose (default: `data`, `logs`, `backup`), each with annual rotation
(hardcoded), a 7–30 day deletion window, and a key policy that separates **administration**
(optional `key_admin_arns`, no cryptographic use) from **use** (governed by IAM). The `logs`
key additionally trusts the CloudWatch Logs and CloudTrail service principals, scoped to
this account.

Why purpose-scoping instead of one key: revoking or rotating access to PHI data can never
accidentally break log delivery or backups, and CloudTrail can be granted use of the logs
key without gaining any path to the data key. The split is a policy boundary, not naming
cosmetics.

## Usage

```hcl
module "kms" {
  source      = "github.com/valbarov/hipaa-aws-blocks//modules/kms?ref=v0.1.0"
  name_prefix = "myapp"

  key_admin_arns = ["arn:aws:iam::123456789012:role/security-admins"] # optional
  tags           = { app = "myapp" }
}

# Downstream wiring:
#   data stores        -> module.kms.key_arns["data"]
#   log-emitting blocks -> module.kms.key_arns["logs"]
#   backup block        -> module.kms.key_arns["backup"]
```

Deploy once per account (foundation layer) and share the outputs across workload stacks,
or once per workload if your organization prefers per-app key isolation — both are
compliant; the trade-off is governance overhead versus blast-radius.

<!-- BEGIN_TF_DOCS -->
<!-- END_TF_DOCS -->

## HIPAA control mapping

| Citation | Safeguard | Type | How this module addresses it | What remains yours |
|---|---|---|---|---|
| 164.312(a)(2)(iv) | Encryption and decryption | Addressable (treated as required) | Customer-managed keys with rotation hardcoded on; every other block refuses to encrypt with anything else | Deciding which humans hold key administration vs use; reviewing key access in CloudTrail |
| 164.312(e)(2)(ii) | Encryption (transmission) | Addressable (treated as required) | Supplies the key material downstream blocks use for encrypted channels' at-rest ends (e.g. encrypted log delivery) | TLS configuration lives in the edge/data blocks; client-side enforcement in your apps |
| 164.312(a)(1) | Access control | Required | Key policy separates administration from use; use is deny-by-default absent an IAM grant | Writing the IAM policies that grant use; access reviews |
| 164.312(c)(1) | Integrity | Required | 7–30 day deletion window means no key (and thus no PHI encrypted under it) can be destroyed instantly | Monitoring `ScheduleKeyDeletion` events and having a response procedure |
