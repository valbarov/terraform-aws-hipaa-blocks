# Invariant tests for the baseline block.
# See modules/kms/tests/invariants.tftest.hcl for why these exist.

provider "aws" {
  region                      = "us-east-1"
  access_key                  = "mock"
  secret_key                  = "mock"
  skip_credentials_validation = true
  skip_requesting_account_id  = true
  skip_metadata_api_check     = true
}

override_data {
  target = data.aws_caller_identity.current
  values = {
    account_id = "123456789012"
  }
}

# Note: the audit bucket policy interpolates the bucket ARN, so Terraform
# defers that data-source read to apply and its JSON is unknowable at plan
# time. These tests stay credential-free, so the scoping conditions on
# CloudTrail/Config delivery are not asserted here — the curated Config rules
# below (cloudtrail-enabled, cloud-trail-encryption-enabled,
# s3-bucket-ssl-requests-only) evaluate the deployed result continuously.

variables {
  name_prefix      = "test"
  logs_kms_key_arn = "arn:aws:kms:us-east-1:123456789012:key/11111111-1111-1111-1111-111111111111"
}

run "the_trail_is_account_wide_encrypted_and_tamper_evident" {
  command = plan

  assert {
    condition     = aws_cloudtrail.this.is_multi_region_trail
    error_message = "is_multi_region_trail is hardcoded: a single-region trail misses cross-region activity (164.312(b))."
  }

  assert {
    condition     = aws_cloudtrail.this.include_global_service_events
    error_message = "Global service events (IAM, STS) belong in the trail."
  }

  assert {
    condition     = aws_cloudtrail.this.enable_log_file_validation
    error_message = "enable_log_file_validation is hardcoded: it is the 164.312(c)(1) tamper-evidence control."
  }

  assert {
    condition     = aws_cloudtrail.this.kms_key_id == var.logs_kms_key_arn
    error_message = "The trail must be CMK-encrypted."
  }
}

run "the_audit_bucket_has_no_public_path_and_no_plaintext_path" {
  command = plan

  assert {
    condition = (
      aws_s3_bucket_public_access_block.audit.block_public_acls &&
      aws_s3_bucket_public_access_block.audit.block_public_policy &&
      aws_s3_bucket_public_access_block.audit.ignore_public_acls &&
      aws_s3_bucket_public_access_block.audit.restrict_public_buckets
    )
    error_message = "All four public-access-block settings must be true on the audit bucket."
  }

  assert {
    condition     = one(aws_s3_bucket_versioning.audit.versioning_configuration).status == "Enabled"
    error_message = "Versioning on the audit bucket is part of 164.312(c)(1) integrity."
  }

  assert {
    condition     = var.test_mode == false && !aws_s3_bucket.audit.force_destroy
    error_message = "force_destroy must stay off outside test_mode: deleting the audit trail with the stack must never be the default (ADR-0005)."
  }
}

# ADR-0005: the single sanctioned escape hatch for ephemeral test accounts.
run "test_mode_makes_destroy_clean" {
  command = plan

  variables {
    test_mode = true
  }

  assert {
    condition     = aws_s3_bucket.audit.force_destroy
    error_message = "test_mode must set force_destroy on the audit bucket, or destroy blocks on the trail's delivered objects (ADR-0005)."
  }
}

run "account_wide_hardening_is_applied" {
  command = plan

  assert {
    condition = (
      aws_s3_account_public_access_block.this.block_public_acls &&
      aws_s3_account_public_access_block.this.block_public_policy &&
      aws_s3_account_public_access_block.this.ignore_public_acls &&
      aws_s3_account_public_access_block.this.restrict_public_buckets
    )
    error_message = "The account-level S3 public access block is the backstop for buckets this repo did not create."
  }

  assert {
    condition     = aws_ebs_encryption_by_default.this.enabled
    error_message = "EBS default encryption covers volumes created outside these blocks (164.312(a)(2)(iv))."
  }

  assert {
    condition = (
      aws_iam_account_password_policy.this.minimum_password_length >= 14 &&
      aws_iam_account_password_policy.this.require_symbols &&
      aws_iam_account_password_policy.this.require_numbers &&
      aws_iam_account_password_policy.this.require_uppercase_characters &&
      aws_iam_account_password_policy.this.require_lowercase_characters
    )
    error_message = "The IAM password policy floor (14 chars, all four character classes) must not weaken."
  }
}

# Config records everything, including global resources — a recorder scoped to
# a subset produces an evaluation with blind spots (164.308(a)(8)).
run "config_records_the_whole_account" {
  command = plan

  assert {
    condition = (
      one(aws_config_configuration_recorder.this.recording_group).all_supported &&
      one(aws_config_configuration_recorder.this.recording_group).include_global_resource_types
    )
    error_message = "The Config recorder must cover all supported and global resource types."
  }
}

run "the_curated_hipaa_config_rules_stay_present" {
  command = plan

  assert {
    condition = alltrue([
      for required in [
        "cloudtrail-enabled",
        "cloud-trail-encryption-enabled",
        "cloud-trail-log-file-validation-enabled",
        "encrypted-volumes",
        "rds-storage-encrypted",
        "rds-instance-public-access-check",
        "s3-bucket-public-read-prohibited",
        "s3-bucket-public-write-prohibited",
        "s3-bucket-ssl-requests-only",
        "vpc-flow-logs-enabled",
        "db-instance-backup-enabled",
        "iam-user-mfa-enabled",
        "root-account-mfa-enabled",
        "iam-root-access-key-check",
      ] : contains(keys(local.hipaa_config_rules), required)
    ])
    error_message = "A curated HIPAA Config rule was dropped. Each one is mapped to a citation in main.tf; removing one narrows continuous evaluation."
  }
}
