# Invariant tests for the dynamodb block.
# See modules/kms/tests/invariants.tftest.hcl for why these exist.

provider "aws" {
  region                      = "us-east-1"
  access_key                  = "mock"
  secret_key                  = "mock"
  skip_credentials_validation = true
  skip_requesting_account_id  = true
  skip_metadata_api_check     = true
}

variables {
  name_prefix = "test"
  kms_key_arn = "arn:aws:kms:us-east-1:123456789012:key/11111111-1111-1111-1111-111111111111"
  hash_key    = { name = "pk", type = "S" }
  range_key   = { name = "sk", type = "S" }
}

run "encryption_uses_the_callers_cmk" {
  command = plan

  assert {
    condition     = aws_dynamodb_table.this.server_side_encryption[0].enabled && aws_dynamodb_table.this.server_side_encryption[0].kms_key_arn == var.kms_key_arn
    error_message = "Table encryption with the caller's CMK is a hardcoded invariant (164.312(a)(2)(iv)); DynamoDB's default AWS-owned key is neither auditable nor revocable."
  }
}

run "point_in_time_recovery_is_not_optional" {
  command = plan

  assert {
    condition     = aws_dynamodb_table.this.point_in_time_recovery[0].enabled
    error_message = "PITR is a hardcoded invariant (164.308(a)(7)(ii)(A), 164.312(c)(1))."
  }

  assert {
    condition     = aws_dynamodb_table.this.point_in_time_recovery[0].recovery_period_in_days >= 7
    error_message = "The PITR window must stay at or above the 7-day floor."
  }
}

run "deletion_takes_two_deliberate_steps" {
  command = plan

  assert {
    condition     = aws_dynamodb_table.this.deletion_protection_enabled
    error_message = "Deletion protection is on outside test_mode (164.312(c)(1))."
  }

  assert {
    condition     = var.test_mode == false
    error_message = "test_mode must default to false (ADR-0005)."
  }
}

run "test_mode_makes_destroy_clean" {
  command = plan

  variables {
    test_mode = true
  }

  assert {
    condition     = aws_dynamodb_table.this.deletion_protection_enabled == false
    error_message = "test_mode must lift deletion protection (ADR-0005)."
  }

  assert {
    condition     = aws_dynamodb_table.this.server_side_encryption[0].enabled && aws_dynamodb_table.this.point_in_time_recovery[0].enabled
    error_message = "test_mode lifts destroy friction only; encryption and PITR stay on."
  }
}

run "table_is_selected_by_the_backup_block" {
  command = plan

  assert {
    condition     = aws_dynamodb_table.this.tags["backup"] == "true"
    error_message = "The table must carry backup=true for the backup block's tag-based selection."
  }
}

run "index_key_attributes_are_declared_once" {
  command = plan

  variables {
    global_secondary_indexes = [
      { name = "by-status", hash_key = { name = "status", type = "S" }, range_key = { name = "sk", type = "S" } },
    ]
  }

  assert {
    condition     = length(aws_dynamodb_table.this.attribute) == 3
    error_message = "Key attributes must be declared exactly once each (pk, sk, status)."
  }
}

run "short_recovery_window_is_refused" {
  command = plan

  variables {
    point_in_time_recovery_days = 3
  }

  expect_failures = [var.point_in_time_recovery_days]
}
