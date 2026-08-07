# account-baseline example

The once-per-account stack: audit trail, Config recording with HIPAA-mapped rules,
GuardDuty, Security Hub, and account hardening. Deploy this before any workload stack,
and never twice in the same account.

```bash
terraform init
terraform plan
terraform apply
```

Then deploy your applications from `minimal-api-db` or `full-stack` — per app, in the
same or other accounts.

Prerequisite reminder ([shared responsibility](../../docs/shared-responsibility.md)):
the AWS BAA must be accepted in AWS Artifact before PHI enters the account. This stack
doesn't touch PHI itself, but it is the audit fabric everything else assumes.
