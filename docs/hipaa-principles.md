# HIPAA principles: the minimum bar

*Step 1 of the method: before writing any Terraform, establish what HIPAA actually requires
of infrastructure — no more, no less. Everything else in this repository traces back to this
document.*

> Not legal advice. This is an engineering reading of the regulation, written to make
> infrastructure decisions defensible in a risk analysis. Your compliance officer and counsel
> own the authoritative interpretation for your organization.

## 1. Scope: who and what

HIPAA obligations attach when two things are true:

- **You are a covered entity or a business associate.** Covered entities are health plans,
  clearinghouses, and providers who transmit health information electronically. A **business
  associate** is anyone who creates, receives, maintains, or transmits protected health
  information (PHI) on a covered entity's behalf — which is what almost every health-tech
  company building on AWS is. Business associates are directly liable under the Security Rule.
- **The data is PHI** — individually identifiable health information. In infrastructure terms,
  assume any datastore, log stream, queue, or backup that *can* contain patient data *does*
  contain PHI, and design for the electronic form (**ePHI**). Data de-identified per the
  §164.514 standard leaves HIPAA scope; everything short of that does not.

There is **no HIPAA certification**. No auditor, tool, or cloud provider can issue one — HHS
says so explicitly. "HIPAA compliant" is a claim you defend with a risk analysis, documented
policies, and evidence of implemented safeguards. That is why this repository maps every
resource to a citation instead of stamping a badge on itself.

## 2. The rules, and which ones infrastructure can address

| Rule | What it governs | Can Terraform address it? |
|---|---|---|
| Privacy Rule (§164.500–534) | Permitted uses and disclosures of PHI; minimum necessary; patient rights | Almost entirely organizational. Infrastructure contributes only *minimum necessary* enforcement via access scoping. |
| **Security Rule (§164.302–318)** | Safeguards for ePHI: administrative, physical, technical | **Partially — this is the rule this repository implements against.** |
| Breach Notification Rule (§164.400–414) | Duty to notify on breach of *unsecured* PHI | Indirectly: PHI encrypted per NIST guidance is "secured," which changes breach-notification exposure. Detection tooling shortens time-to-discovery. |

### The Security Rule's structure

- **§164.308 Administrative safeguards** — risk analysis, workforce security, training,
  incident response, **contingency planning**. Mostly organizational, but the contingency
  standard (§164.308(a)(7)) has directly technical implementables: data backup plan,
  disaster recovery plan. Same for information system activity review (§164.308(a)(1)(ii)(D)),
  which is pointless without the audit trails infrastructure produces.
- **§164.310 Physical safeguards** — facility access, workstation and media controls. In a
  cloud deployment these are **AWS's responsibility under the BAA** for everything inside the
  region; your remaining physical scope is your own workstations and offices.
- **§164.312 Technical safeguards** — the core of this repository. Five standards:

| Citation | Standard | R/A | Infrastructure meaning |
|---|---|---|---|
| 164.312(a)(1) | Access control | Required | Only authorized identities reach ePHI: IAM least privilege, network isolation, no public data paths |
| 164.312(a)(2)(i) | Unique user identification | Required | No shared credentials: unique IAM principals, per-service roles |
| 164.312(a)(2)(iv) | Encryption and decryption | Addressable | Encryption at rest (KMS) |
| 164.312(b) | Audit controls | Required | Record and be able to examine activity: CloudTrail, flow logs, DB/app/access logs, retained and tamper-evident |
| 164.312(c)(1) | Integrity | Required | ePHI not improperly altered or destroyed: versioning, log file validation, deletion protection |
| 164.312(d) | Person or entity authentication | Required | Verify identity before access: IAM auth, DB auth via managed secrets, TLS server identity |
| 164.312(e)(1) | Transmission security | Required | Guard ePHI in transit: TLS everywhere, private network paths |
| 164.312(e)(2)(ii) | Encryption (in transit) | Addressable | TLS 1.2+ enforced, not merely available |

- **§164.314 Organizational requirements** — the **business associate contract**. For AWS this
  is the **AWS BAA**, accepted in AWS Artifact. It is a precondition, not a control: no
  architecture is compliant without it, and it obligates you to use AWS services in their
  **HIPAA-eligible** configurations.
- **§164.316 Documentation** — policies and documentation retained **six years**. This is the
  origin of this repository's 6-year (2192-day) default retention convention; see the honesty
  note below.

### "Required" vs "Addressable"

Addressable does **not** mean optional. It means: implement it if reasonable and appropriate;
if not, document why and implement an equivalent alternative. For encryption at rest and in
transit on a modern cloud, there is no credible "not reasonable" argument — the cost is a
checkbox. **This repository therefore treats the addressable encryption specifications as
required and hardcodes them** (ADR-0002). If you need an unencrypted database, this is not
your repository.

## 3. The minimum principles, distilled

Every block in this repository exists to serve one or more of these eight principles. If a
proposed resource serves none of them, it doesn't belong here.

1. **BAA first.** Signed AWS BAA before any PHI lands; only HIPAA-eligible services in the
   PHI path. (§164.314(a))
2. **Encrypt at rest** with customer-managed keys, so key access is itself an auditable,
   revocable control. (§164.312(a)(2)(iv))
3. **Encrypt in transit** — enforced, not offered. TLS 1.2 minimum at every hop that can
   carry ePHI, including inside the VPC. (§164.312(e))
4. **Least-privilege, unique-identity access** — per-service IAM roles, no shared users, no
   public network path to data stores. (§164.312(a), (d))
5. **Audit everything, tamper-evidently** — API activity, network flows, data access; encrypted,
   integrity-validated, retention measured in years. (§164.312(b), §164.308(a)(1)(ii)(D))
6. **Preserve integrity** — versioning, deletion protection, backup immutability options.
   (§164.312(c))
7. **Be able to come back** — automated backups, tested restores, a disaster-recovery story.
   (§164.308(a)(7))
8. **Detect and respond** — continuous monitoring for misconfiguration and threats feeds the
   incident-response obligation. (§164.308(a)(1), (a)(6))

### Honesty notes on numbers this repo defaults

- **Log retention: HIPAA does not mandate a log-retention period.** §164.316(b)(2)(i)'s six
  years applies to *documentation* (policies, procedures, assessments). Six years is the
  defensible industry convention for audit logs because logs are evidence your safeguards
  operate, so this repo defaults `log_retention_days = 2192` — but it is a convention, and
  your risk analysis may justify a different number.
- **Backup retention:** HIPAA requires *retrievable exact copies* (§164.308(a)(7)(ii)(A)),
  not a number. This repo enforces a floor of 7 days and defaults to 30; your RPO/RTO
  definitions — an organizational artifact — set the real requirement.

## 4. What remains yours no matter what you deploy

Deploying every block in this repository leaves all of this on your desk:

- Risk analysis and risk management program (§164.308(a)(1)) — the foundational requirement
  OCR cites most in enforcement actions.
- Policies, procedures, sanctions, workforce training, access authorization workflows.
- The AWS BAA (and BAAs with every other vendor touching PHI).
- Incident response and breach notification procedures; restore testing on a schedule.
- Application-layer conduct: what your code logs, who it shows data to, minimum-necessary
  in queries and UIs. Infrastructure cannot see this layer.
- Reviewing the audit trails these blocks produce. An unread CloudTrail satisfies nothing.

The per-block "What remains yours" columns and [shared-responsibility.md](shared-responsibility.md)
carry this boundary down to individual controls.

---

*Next: [common-shapes.md](common-shapes.md) — the application architectures these principles
have to be applied to.*
