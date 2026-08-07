# Changelog

All notable changes to this project are documented here.
Format: [Keep a Changelog](https://keepachangelog.com/en/1.1.0/); versioning: [SemVer](https://semver.org/)
(single version for the whole repository, applied via git tags).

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
