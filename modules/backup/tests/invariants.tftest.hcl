# Invariant tests for the backup block.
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

variables {
  name_prefix = "test"
  kms_key_arn = "arn:aws:kms:us-east-1:123456789012:key/11111111-1111-1111-1111-111111111111"
}

run "the_vault_is_encrypted_with_the_dedicated_backup_key" {
  command = plan

  assert {
    condition     = aws_backup_vault.this.kms_key_arn == var.kms_key_arn
    error_message = "The vault must use the backup-purpose CMK; a compromised data-key grant must not also read recovery points."
  }
}

run "retention_floors_hold" {
  command = plan

  assert {
    condition     = var.daily_retention_days >= 7
    error_message = "Daily recovery points below 7 days undermine the 164.308(a)(7)(ii)(A) data backup plan."
  }

  assert {
    condition     = var.weekly_retention_days >= 90
    error_message = "Weekly recovery points exist for the long tail (corruption discovered late); keep at least 90 days."
  }
}

# Governance mode by default; compliance mode only when the operator sets the
# cooling-off window deliberately. Silently defaulting to an irreversible lock
# would be worse than not having one.
run "vault_lock_defaults_to_governance_mode" {
  command = plan

  assert {
    condition     = var.vault_lock_changeable_for_days == null
    error_message = "Compliance mode is irreversible and must stay opt-in; the default is governance mode."
  }

  assert {
    condition     = length(aws_backup_vault_lock_configuration.this) == 0
    error_message = "No vault lock should exist unless enable_vault_lock is set."
  }
}

run "compliance_mode_is_reachable_when_asked_for" {
  command = plan

  variables {
    enable_vault_lock              = true
    vault_lock_changeable_for_days = 3
  }

  assert {
    condition     = aws_backup_vault_lock_configuration.this[0].changeable_for_days == 3
    error_message = "Setting vault_lock_changeable_for_days must produce a compliance-mode lock; without it the lock is removable by an administrator."
  }

  assert {
    condition     = aws_backup_vault_lock_configuration.this[0].min_retention_days >= 7
    error_message = "The locked minimum retention must not drop below the 7-day floor."
  }
}

# S3 needs its own pair of managed policies, at the policy root rather than
# under service-role/. Without them a tagged bucket is selected by the plan and
# then fails every job — silently losing the s3-phi-bucket block's coverage.
# ADR-0005: destroy friction is the default; test_mode is the single sanctioned
# escape hatch, and it must refuse to combine with the lock built to stop it.
run "destroy_friction_holds_by_default_and_test_mode_lifts_it" {
  command = plan

  assert {
    condition     = var.test_mode == false && !aws_backup_vault.this.force_destroy
    error_message = "force_destroy must stay off outside test_mode: recovery points must never be deletable as a side effect of destroy (ADR-0005)."
  }
}

run "test_mode_makes_destroy_clean" {
  command = plan

  variables {
    test_mode = true
  }

  assert {
    condition     = aws_backup_vault.this.force_destroy
    error_message = "test_mode must force-destroy the vault, or destroy blocks on any recovery point the schedules produced (ADR-0005)."
  }
}

run "test_mode_refuses_vault_lock" {
  command = plan

  variables {
    test_mode         = true
    enable_vault_lock = true
  }

  expect_failures = [var.test_mode]
}

run "the_backup_role_can_actually_back_up_s3" {
  command = plan

  assert {
    condition = alltrue([
      for a in [aws_iam_role_policy_attachment.s3_backup, aws_iam_role_policy_attachment.s3_restore] :
      strcontains(a.policy_arn, ":iam::aws:policy/AWSBackupServiceRolePolicyForS3")
    ])
    error_message = "The S3 backup/restore managed policies must stay attached and must NOT be under service-role/; without them tagged buckets fail every job."
  }
}

# GovCloud and other partitions: managed-policy ARNs must be built from the
# current partition, not the hardcoded commercial one.
run "managed_policy_arns_are_partition_aware" {
  command = plan

  assert {
    condition = alltrue([
      for a in [
        aws_iam_role_policy_attachment.backup,
        aws_iam_role_policy_attachment.restore,
        aws_iam_role_policy_attachment.s3_backup,
        aws_iam_role_policy_attachment.s3_restore,
      ] : startswith(a.policy_arn, "arn:${data.aws_partition.current.partition}:iam::aws:policy/")
    ])
    error_message = "Managed-policy ARNs must use data.aws_partition.current, not a hardcoded arn:aws: prefix."
  }
}

run "backup_role_trust_is_scoped_to_this_account" {
  command = plan

  assert {
    condition     = strcontains(data.aws_iam_policy_document.backup_assume.json, "aws:SourceAccount")
    error_message = "The AWS Backup role's trust policy needs an aws:SourceAccount condition (confused-deputy guard)."
  }
}

# A plan that stops producing recovery points looks identical to a working one
# until a restore fails. Wiring the topic must actually create the routing.
run "job_failures_route_to_the_alert_topic_when_wired" {
  command = plan

  variables {
    alert_topic_arn = "arn:aws:sns:us-east-1:123456789012:test-security-alerts"
  }

  assert {
    condition     = length(aws_cloudwatch_event_rule.job_failures) == 1
    error_message = "Supplying alert_topic_arn must create the job-failure EventBridge rule (164.308(a)(7)(ii)(A))."
  }

  assert {
    condition = alltrue([
      for state in ["FAILED", "ABORTED", "EXPIRED"] :
      strcontains(aws_cloudwatch_event_rule.job_failures[0].event_pattern, state)
    ])
    error_message = "The failure rule must match FAILED, ABORTED, and EXPIRED job states."
  }

  assert {
    condition     = aws_cloudwatch_event_target.job_failures[0].arn == "arn:aws:sns:us-east-1:123456789012:test-security-alerts"
    error_message = "The rule must target the supplied alert topic."
  }
}
