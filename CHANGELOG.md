# Changelog

All notable changes to this project are documented here.
Format: [Keep a Changelog](https://keepachangelog.com/en/1.1.0/); versioning: [SemVer](https://semver.org/)
(single version for the whole repository, applied via git tags).

## [Unreleased]

## [0.4.0] - 2026-11-22

### Added
- `network`: `availability_zones` pins the exact zones the block spans, in the order
  given. Without it the block picks the first `az_count` zones the region reports as
  available, and makes that pick again on every plan - so a change in the region's
  list (a zone added, or one impaired at plan time) can move it and replan every
  subnet under a running stack. Pinned stacks do not read the region's list at all.
  The 2-zone floor applies to the new input as it does to `az_count`, and a repeated
  zone is rejected. Default behaviour is unchanged, and existing stacks see no
  resource changes; to pin one, set the input to the zones in its
  `availability_zones` output.
- `network`: invariant tests for the pin - zones used exactly as given, no way under
  the 2-zone floor, no repeated zone.

### Changed
- CI pins the checkov version (3.4.6). It was unpinned, and a check added in a patch
  release (`CKV_AWS_394`, unpinned `aws_availability_zones`) failed `main` with no
  change in this repository. The finding itself is answered by `availability_zones`
  above; the fallback data source carries an inline suppression with its reason.
- Documentation: the Terraform Registry (`valbarov/hipaa-blocks/aws`) is the
  documented install path; git sources remain as the alternative.

## [0.3.0] - 2026-08-09

### Fixed
- `ecs-app`: ECS Exec sessions are now logged and encrypted. Enabling
  `enable_execute_command` configures session I/O to a CMK-encrypted log group and
  encrypts the session channel; AWS's default does neither, leaving 164.312(b) with
  only the `ExecuteCommand` API call and no record of the session. The task role also
  gets the SSM messaging grants the feature needs, so the flag works instead of
  failing at connect time.
- `rds-postgres`: the `upgrade` log group is pre-created alongside `postgresql`.
  Previously RDS created it on first use with AWS-owned encryption and `Never expire`
  retention — outside the CMK boundary and the retention convention.
- `alb`: access-log delivery now grants the `logdelivery.elasticloadbalancing`
  service principal instead of the deprecated per-region ELB account
  (`aws_elb_service_account`), which errors in regions launched after August 2022.
- `backup`, `rds-postgres`: managed-policy ARNs are built from
  `data.aws_partition.current` rather than a hardcoded `arn:aws:` prefix (GovCloud).
- `ecs-app`, `backup`, `rds-postgres`: `aws:SourceAccount` conditions added to the
  ECS-tasks, AWS Backup, and RDS-monitoring assume-role policies, matching the
  confused-deputy guard the flow-logs and Config roles already carried.
- `backup`: Vault Lock documentation corrected. `enable_vault_lock` alone is
  **governance** mode, which a principal holding
  `backup:DeleteBackupVaultLockConfiguration` can lift — it stops accidents, not a
  compromised administrator. The docs previously claimed the stronger property.

### Added
- `test_mode` (default `false`) on every block whose invariants deliberately obstruct
  `terraform destroy`: `rds-postgres` (deletion protection, final snapshot, retained
  automated backups), `s3-phi-bucket`, `baseline`, and `alb` (bucket `force_destroy`,
  ALB deletion protection), and `backup` (vault `force_destroy`). One loudly named
  flag per block lifts the destroy friction — and nothing else — so an ephemeral test
  stack tears down cleanly with no manual steps. Refuses to combine with Object
  Lock / Vault Lock at plan time; pinned in both directions by the invariant tests;
  rationale in ADR-0005. Wired through all three examples as `test_mode`.
- `ecs-app`: the Container Insights performance log group
  (`/aws/ecs/containerinsights/<cluster>/performance`) is pre-created like the
  rds-postgres exported log groups. Previously CloudWatch created it on first
  delivery with AWS-owned encryption and service-default retention — outside the
  CMK boundary — and, being outside state, it survived destroy as a leftover.
- `backup`: `vault_lock_changeable_for_days` opts into Vault Lock **compliance** mode,
  which after the cooling-off window nothing can remove or shorten. Irreversible, so
  it is a separate deliberate step.
- `backup`: `alert_topic_arn` routes failed, aborted, and expired backup/copy/restore
  jobs to the alert topic via EventBridge. A plan that has quietly stopped producing
  recovery points is otherwise indistinguishable from a working one.
- `network`: VPC endpoint policies restricting every endpoint to this account's
  principals, plus opt-in `restrict_s3_endpoint_to_account_buckets` denying buckets
  outside the account (ECR's image-layer bucket carved out).
- `observability`: `enable_trail_delivery_alarm` (default on) and
  `trail_delivery_stall_hours`. Every alarm in the block reads the trail log group, so
  an unwired trail leaves them all green while covering nothing — this alarms on the
  absence of delivered events, which is the only way that miswiring can be detected.
- Invariant test suites (`terraform test`) for all nine blocks, asserting the
  ADR-0002 hardcodes stay hardcoded. Credential-free, wired into CI as a `test` job.

## [0.2.0] - 2026-08-07

### Added
- `observability` block: CloudTrail→CloudWatch delivery surface, ten CIS-style
  metric-filter alarms (each mapped to its citation), CMK-encrypted SNS alert topic,
  GuardDuty (severity-thresholded) and Security Hub (CRITICAL/HIGH) findings routing
  via EventBridge.
- `baseline`: `cloudtrail_cloudwatch_logs_group_arn`/`_role_arn` inputs to mirror trail
  events into the observability log group; `enable_s3_data_events` cost flag for
  object-level S3 audit across all buckets.
- `alb`: `end_to_end_tls` flag — HTTPS to targets so TLS covers the ALB→task hop
  (container terminates TLS; self-signed OK).
- `examples/account-baseline` now deploys observability wired into the trail.

## [0.1.0] - 2026-08-06

### Added
- Initial block set: `kms`, `baseline`, `network`, `s3-phi-bucket`, `rds-postgres`,
  `backup`, `ecs-app`, `alb`.
- Documentation set: HIPAA principles, common shapes, architecture, conventions,
  shared responsibility, compliance matrix, ADRs 0001–0004.
- Examples: `account-baseline`, `minimal-api-db`, `full-stack`.
- CI: fmt / validate / tflint / checkov (no AWS credentials required).
