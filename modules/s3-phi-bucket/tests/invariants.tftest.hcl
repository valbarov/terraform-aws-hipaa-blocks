# Invariant tests for the s3-phi-bucket block.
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

# Note on what is NOT asserted here: the bucket policies (DenyInsecureTransport,
# DenyWrongEncryption, DenyWrongKey) interpolate bucket ARNs, so Terraform
# defers those data-source reads to apply and their rendered JSON is unknowable
# at plan time — these tests stay credential-free, so there is no apply to read.
# Those three denies are not unguarded, though: baseline's curated Config rules
# include s3-bucket-ssl-requests-only, s3-bucket-public-read-prohibited, and
# s3-bucket-public-write-prohibited, which evaluate the deployed bucket
# continuously. Plan-time assertions cover the settings; Config covers the
# policy. Policy-document assertions that depend only on variables and data
# sources DO work — see the kms and network suites.

variables {
  name_prefix = "test"
  kms_key_arn = "arn:aws:kms:us-east-1:123456789012:key/11111111-1111-1111-1111-111111111111"
}

# Both buckets, not just the PHI one: an access-log bucket that leaks is still
# a disclosure of who touched what and when.
run "no_bucket_has_a_public_path" {
  command = plan

  assert {
    condition = alltrue([
      for b in [aws_s3_bucket_public_access_block.this, aws_s3_bucket_public_access_block.access_logs] :
      b.block_public_acls && b.block_public_policy && b.ignore_public_acls && b.restrict_public_buckets
    ])
    error_message = "All four public-access-block settings must be true on both the PHI bucket and its access-log bucket (164.312(a)(1))."
  }
}

run "acls_are_disabled_so_policy_is_the_only_access_mechanism" {
  command = plan

  assert {
    condition = alltrue([
      for o in [aws_s3_bucket_ownership_controls.this, aws_s3_bucket_ownership_controls.access_logs] :
      one(o.rule).object_ownership == "BucketOwnerEnforced"
    ])
    error_message = "BucketOwnerEnforced disables ACLs, leaving bucket policy as the single access mechanism to reason about."
  }
}

run "phi_objects_are_cmk_encrypted" {
  command = plan

  assert {
    condition = alltrue([
      for r in aws_s3_bucket_server_side_encryption_configuration.this.rule :
      one(r.apply_server_side_encryption_by_default).sse_algorithm == "aws:kms" &&
      one(r.apply_server_side_encryption_by_default).kms_master_key_id == var.kms_key_arn
    ])
    error_message = "The PHI bucket must default to SSE-KMS with the caller's CMK (164.312(a)(2)(iv))."
  }
}

# The access-log bucket is AES256 on purpose: S3 server-access-log delivery
# does not support SSE-KMS with a customer-managed key. "Hardening" it to
# aws:kms to match the PHI bucket looks like an improvement and silently stops
# access-log delivery — losing a 164.312(b) audit surface. Pin it.
run "the_access_log_bucket_stays_sse_s3" {
  command = plan

  assert {
    condition = alltrue([
      for r in aws_s3_bucket_server_side_encryption_configuration.access_logs.rule :
      one(r.apply_server_side_encryption_by_default).sse_algorithm == "AES256"
    ])
    error_message = "The access-log target bucket must stay AES256; S3 log delivery cannot write to a CMK-encrypted bucket, so changing this silently stops access logging."
  }
}

run "noncurrent_versions_survive_long_enough_to_recover_from" {
  command = plan

  assert {
    condition     = var.noncurrent_version_expiration_days >= 30
    error_message = "Noncurrent versions are the recovery path for improper alteration (164.312(c)(1)); the 30-day floor is validated in variables.tf and must stay."
  }
}

run "versioning_and_logging_are_on_by_default" {
  command = plan

  assert {
    condition     = one(aws_s3_bucket_versioning.this.versioning_configuration).status == "Enabled"
    error_message = "Versioning is the recovery path for improper alteration (164.312(c)(1)) and an AWS Backup prerequisite for S3."
  }

  # Bucket IDs are unknown at plan, so this pins the prefix, which is derived
  # from the same local the target bucket is named from.
  assert {
    condition     = aws_s3_bucket_logging.this.target_prefix == "${local.bucket_name}/"
    error_message = "Server access logging must be configured against the module's log bucket (164.312(b))."
  }
}

# ADR-0005: destroy friction is the default; test_mode is the single sanctioned
# escape hatch and must cover both buckets, or destroy still blocks on one.
run "destroy_friction_holds_by_default_and_test_mode_lifts_it" {
  command = plan

  assert {
    condition     = var.test_mode == false && !aws_s3_bucket.this.force_destroy && !aws_s3_bucket.access_logs.force_destroy
    error_message = "force_destroy must stay off outside test_mode: emptying a PHI bucket on destroy must never be the default (ADR-0005)."
  }
}

run "test_mode_makes_destroy_clean" {
  command = plan

  variables {
    test_mode = true
  }

  assert {
    condition     = aws_s3_bucket.this.force_destroy && aws_s3_bucket.access_logs.force_destroy
    error_message = "test_mode must set force_destroy on both buckets; a partial unlock still blocks destroy (ADR-0005)."
  }
}

# A force-destroyable bucket with Object Lock is a contradiction; the module
# must refuse the combination at plan time rather than fail at destroy time.
run "test_mode_refuses_object_lock" {
  command = plan

  variables {
    test_mode           = true
    object_lock_enabled = true
  }

  expect_failures = [var.test_mode]
}

run "the_bucket_opts_into_backup_coverage" {
  command = plan

  assert {
    condition     = try(aws_s3_bucket.this.tags["backup"], null) == "true"
    error_message = "The PHI bucket must stay tagged backup=true or it silently drops out of the backup block's tag-based selection."
  }
}
