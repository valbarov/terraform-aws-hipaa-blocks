# baseline

Account-level guardrails: the audit trail, configuration recording, threat detection, and
account hardening every PHI-bearing AWS account needs exactly once.

Deploys:

- **CloudTrail** — multi-region, KMS-encrypted, log-file-validated (all three hardcoded),
  delivered to a self-contained audit bucket with TLS-only access and six-year default
  retention.
- **AWS Config** — recorder over all supported resource types plus a **curated, annotated
  set of 14 HIPAA-relevant managed rules** (see `main.tf`), each mapped to its citation.
  We ship a curated set rather than the 200-rule AWS HIPAA conformance pack so every active
  rule is readable and justified in place; the full pack can be deployed alongside, and
  `enable_hipaa_config_rules = false` avoids duplication if you do.
- **GuardDuty** and **Security Hub** (AWS Foundational Security Best Practices standard) —
  the detection feed your §164.308(a)(6) incident-response procedures consume.
- **Account hardening** — IAM password policy (14+ chars, complexity, reuse prevention),
  account-wide S3 public access block, EBS encryption-by-default.

Deploy **once per AWS account** (`examples/account-baseline`), not per application —
duplicate trails cost money and duplicate recorders fail outright. In an AWS Organizations
estate where CloudTrail/GuardDuty/Security Hub are delegated-administrator managed, use the
`enable_*` flags to deploy only what this account still lacks.

## Usage

```hcl
module "kms" {
  source       = "github.com/valbarov/hipaa-aws-blocks//modules/kms?ref=v0.1.0"
  name_prefix  = "acme"
  key_purposes = ["logs"]
}

module "baseline" {
  source           = "github.com/valbarov/hipaa-aws-blocks//modules/baseline?ref=v0.1.0"
  name_prefix      = "acme"
  logs_kms_key_arn = module.kms.key_arns["logs"]
}
```

<!-- BEGIN_TF_DOCS -->
<!-- END_TF_DOCS -->

## HIPAA control mapping

| Citation | Safeguard | Type | How this module addresses it | What remains yours |
|---|---|---|---|---|
| 164.312(b) | Audit controls | Required | Multi-region CloudTrail records all API activity, encrypted and retained for six years by default | A written review procedure and humans who follow it — an unread trail satisfies nothing |
| 164.312(c)(1) | Integrity | Required | Log file validation makes trail tampering detectable; audit bucket versioning preserves overwritten objects | Periodically running `validate-logs` and acting on mismatches |
| 164.308(a)(1)(ii)(D) | Information system activity review | Required | Config rules, GuardDuty findings, and Security Hub scores generate the reviewable signal | The review itself: triage cadence, ownership, and documented outcomes |
| 164.308(a)(6) | Security incident procedures | Required | GuardDuty and Security Hub provide detection; findings are the input to your procedures | The procedures: escalation, containment, post-incident documentation |
| 164.312(d) | Person or entity authentication | Required | Password policy floor; Config rules alert on missing MFA and live root access keys | Actually enforcing MFA (SSO/identity-provider config) and removing root keys |
| 164.312(a)(2)(iv) | Encryption at rest | Addressable (treated as required) | EBS encryption-by-default; Config rules surface unencrypted volumes/RDS across the account | Remediating what the rules find |
