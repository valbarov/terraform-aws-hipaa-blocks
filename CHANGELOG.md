# Changelog

All notable changes to this project are documented here.
Format: [Keep a Changelog](https://keepachangelog.com/en/1.1.0/); versioning: [SemVer](https://semver.org/)
(single version for the whole repository, applied via git tags).

## [0.1.0] - 2026-08-06

### Added
- Initial block set: `kms`, `baseline`, `network`, `s3-phi-bucket`, `rds-postgres`,
  `backup`, `ecs-app`, `alb`.
- Documentation set: HIPAA principles, common shapes, architecture, conventions,
  shared responsibility, compliance matrix, ADRs 0001–0004.
- Examples: `account-baseline`, `minimal-api-db`, `full-stack`.
- CI: fmt / validate / tflint / checkov (no AWS credentials required).
