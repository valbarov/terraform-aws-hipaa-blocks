# Shared responsibility: what this code cannot do

Three parties hold pieces of HIPAA compliance in any deployment of these blocks. Confusing
their boundaries is the root cause of most "but we were compliant" incidents.

## The three-way split

| | AWS (under the BAA) | This repository | You |
|---|---|---|---|
| Physical safeguards (§164.310) | ● data centers, media disposal, hardware | | ○ your offices and workstations |
| Technical safeguards (§164.312) | ○ hypervisor, service internals | ● encryption, network isolation, audit trails, access scoping — as code | ● application-layer conduct, IAM for humans, key governance |
| Administrative safeguards (§164.308) | | ○ technical enablers: backups, activity logs, detection feeds | ● risk analysis, policies, training, incident response, restore testing, log review |
| Organizational (§164.314) | ● offers the BAA | ○ reminds you | ● **signs the BAA**, and BAAs with every other PHI-touching vendor |

● primary owner ○ contributes

## Before `terraform apply` means anything

1. **Sign the AWS BAA** in AWS Artifact (Agreements → AWS Business Associate Addendum).
   Deploying these blocks without it is non-compliance with excellent encryption.
2. **Run your risk analysis** (§164.308(a)(1)(ii)(A)). It is the requirement OCR enforcement
   actions cite most, and it is the document in which these blocks become *your* safeguards.
3. **Verify HIPAA eligibility** of every AWS service in your PHI path against the
   [current AWS list](https://aws.amazon.com/compliance/hipaa-eligible-services-reference/).
   Every service these blocks deploy was on that list when last checked (August 2026); the
   list changes, and services you add on top are your check to make.

## What stays on your desk after deploying every block

- **Reading the logs.** CloudTrail, flow logs, access logs, and GuardDuty findings satisfy
  §164.312(b) only when paired with §164.308(a)(1)(ii)(D) — a review procedure someone
  actually follows. Unread audit trails are decoration.
- **Human IAM.** These blocks scope *service* identities. Who in your workforce can assume
  what role, MFA enforcement, access reviews on departure — yours.
- **Key governance.** The `kms` block separates key administration from key use; deciding
  *which humans* hold each side is policy, not Terraform.
- **Application conduct.** What your code writes to logs (the classic PHI leak), what it
  shows to which user, minimum-necessary in queries — invisible to infrastructure.
- **Restore testing.** §164.308(a)(7)(ii) expects retrievable copies and tested procedures.
  The `backup` block schedules backups; scheduling restores is yours.
- **Incident response and breach notification.** Detection tooling shortens discovery;
  the procedures, decisions, and notifications are organizational.
- **De-identification decisions** (§164.514) for analytics tiers.

## A note on the word "compliant"

The README says it and it bears repeating: there is no HIPAA certification, for
infrastructure or anything else. If a vendor tells you a product *is* HIPAA compliant, they
are compressing "can be operated as part of a compliant program" into marketing. This
repository refuses that compression — hence the per-block "What remains yours" columns and
this document. Not legal advice; bring your compliance officer.
