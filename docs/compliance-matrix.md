# Compliance matrix: Security Rule citation → blocks

The inverse of the per-module mapping tables: for each safeguard, which blocks contribute,
and what no code can contribute. **Rows with an empty Blocks column are kept deliberately** —
knowing what the code cannot cover is half the value of tracing it. R = Required,
A = Addressable (this repo treats the encryption specifications as required — ADR-0002).

Per-block detail, including the "What remains yours" column at control granularity, lives
in each module README.

The tables below are generated from [compliance.yaml](compliance.yaml) by
`python scripts/compliance_matrix.py`; edit the YAML, not the tables. CI checks that the
tables are current and that every module README's mapping table and the matrix credit
the same citations.

<!-- BEGIN_COMPLIANCE_MATRIX: generated from docs/compliance.yaml by scripts/compliance_matrix.py; do not edit by hand -->

## §164.308 — Administrative safeguards

| Citation | Safeguard | R/A | Blocks | Coverage |
|---|---|---|---|---|
| 164.308(a)(1)(ii)(A) | Risk analysis | R | — | Organizational. The foundational requirement; these blocks are inputs to it, not a substitute |
| 164.308(a)(1)(ii)(D) | Information system activity review | R | `baseline`, `observability` | Technical: CloudTrail, Config rules, GuardDuty findings, Security Hub scores — with metric-filter alarms and findings routing so review is prompted, not remembered, plus a delivery alarm that fires if the trail feeding those alarms was never wired. Organizational: answering the page; the review procedure and its cadence |
| 164.308(a)(3), (a)(4) | Workforce security; access management | R | — | Organizational: authorization workflows, clearance, termination procedures. Human IAM/SSO is configured outside these blocks |
| 164.308(a)(5) | Security awareness and training | R | `ecs-app`, `lambda-app` (partial) | Training is organizational. The malicious-software portion shrinks technically: Fargate and Lambda leave no consumer-managed nodes to patch (ADR-0004); image, runtime, and dependency hygiene remain yours |
| 164.308(a)(6) | Security incident procedures | R | `baseline`, `observability` | Technical: GuardDuty + Security Hub detection, routed to an alert topic a human actually receives. Organizational: response procedures, escalation, documentation |
| 164.308(a)(7)(ii)(A) | Data backup plan | R | `backup`, `rds-postgres`, `dynamodb` | Technical: automated backups (7-day validated floors), DynamoDB point-in-time recovery, tag-based coverage, CMK-encrypted vault, failed/aborted/expired jobs routed to the alert topic. Organizational: the written plan, coverage verification, restore testing |
| 164.308(a)(7)(ii)(B) | Disaster recovery plan | R | `backup`, `network`, `rds-postgres`, `secrets`, `elasticache-valkey` | Technical: cross-region copy option (worked example: `examples/cross-region-dr`), cross-region secret replicas, 2-AZ floor, Multi-AZ defaults. Organizational: RTO/RPO, failover runbooks, rehearsals |
| 164.308(a)(8) | Evaluation | R | `baseline` (partial) | Config rules and Security Hub give continuous technical evaluation; periodic programmatic + nontechnical evaluation is organizational |

## §164.310 — Physical safeguards

| Citation | Safeguard | R/A | Blocks | Coverage |
|---|---|---|---|---|
| 164.310 (all standards) | Facility access, workstation use/security, device and media controls | R | — | **AWS's responsibility under the BAA** for everything in-region ([shared responsibility](shared-responsibility.md)). Your offices, laptops, and any local media remain yours |

## §164.312 — Technical safeguards

| Citation | Safeguard | R/A | Blocks | Coverage |
|---|---|---|---|---|
| 164.312(a)(1) | Access control | R | `network`, `rds-postgres`, `s3-phi-bucket`, `ecs-app`, `alb`, `kms`, `dynamodb`, `elasticache-valkey`, `lambda-app`, `secrets` | Technical: tiered routing, no-public-path hardcodes, deny-by-default grants, SG-to-SG ingress, VPC endpoint policies scoped to the account (optional bucket-account scoping on S3), optional named-reader restriction on secrets. Organizational: the grants you write (task-role and function-role policies, human IAM), minimum-necessary in app logic |
| 164.312(a)(2)(i) | Unique user identification | R | `ecs-app`, `baseline` | Technical: per-service roles, execution/task split, MFA/root Config rules. Organizational: unique human identities in your IdP |
| 164.312(a)(2)(iv) | Encryption at rest | A | `kms`, `rds-postgres`, `s3-phi-bucket`, `backup`, `baseline`, `dynamodb`, `elasticache-valkey`, `lambda-app`, `secrets` | Technical: CMK encryption hardcoded on every data surface — database, buckets, tables, cache, secrets, function environment, dead-letter queues, vaults; EBS default encryption. Organizational: key governance |
| 164.312(b) | Audit controls | R | `baseline`, `observability`, `network`, `rds-postgres`, `s3-phi-bucket`, `ecs-app`, `alb`, `dynamodb`, `elasticache-valkey`, `lambda-app`, `secrets` | Technical: API, flow, connection, access, container, function, and cache logs — encrypted, six-year default retention; ECS Exec session I/O captured when that feature is on; optional object-level S3 data events (baseline's `enable_s3_data_events` cost flag); tamper alarms on the trail itself. Organizational: reading them; what your app writes into its logs |
| 164.312(c)(1) | Integrity | R | `baseline`, `s3-phi-bucket`, `rds-postgres`, `backup`, `kms`, `observability`, `dynamodb`, `lambda-app` | Technical: log file validation, versioning, deletion protections, point-in-time recovery, Object Lock and Vault Lock options (governance by default; Vault Lock compliance mode via `vault_lock_changeable_for_days` is the one that holds against a compromised administrator), key deletion windows and alarms on trail tampering and key deletion, optional Lambda code signing |
| 164.312(d) | Person or entity authentication | R | `rds-postgres`, `ecs-app`, `baseline`, `secrets`, `elasticache-valkey`, `lambda-app` | Technical: managed rotated secrets and rotation scaffolding for the rest, injection without plaintext, IAM authentication for the cache and optionally the database, MFA rules. Organizational: your app's user authentication; enforcing MFA in your IdP; rotating third-party credentials with their issuers |
| 164.312(e)(1), (e)(2)(ii) | Transmission security; encryption in transit | R / A | `alb`, `rds-postgres`, `s3-phi-bucket`, `network`, `elasticache-valkey` | Technical: TLS 1.2+ floor at the edge, rds.force_ssl, TLS required on the cache, TLS-only bucket and queue policies, private AWS-API paths. Organizational/app: client cert verification; the ALB→task hop if your risk analysis demands every-hop TLS (alb README) |

## §164.314 / §164.316 — Organizational requirements and documentation

| Citation | Safeguard | R/A | Blocks | Coverage |
|---|---|---|---|---|
| 164.314(a) | Business associate contracts | R | — | **Sign the AWS BAA in AWS Artifact before PHI lands. No code can do this.** Same for every other vendor touching PHI |
| 164.316(a), (b) | Policies; documentation, 6-year retention | R | all (partial) | This repo's citations, ADRs, and mapping tables are documentation *inputs*; the six-year default retention convention mirrors (b)(2)(i). Your policies and their retention are organizational |

<!-- END_COMPLIANCE_MATRIX -->

## Reading an omission

If your root module omits a block, its rows lose that contributor — visibly. A stack
without `baseline` has no 164.312(b) API audit trail; a stack without `backup` leans
entirely on RDS automated backups for 164.308(a)(7). The matrix is the checklist for that
conversation with your compliance officer.
