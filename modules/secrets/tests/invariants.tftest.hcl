# Invariant tests for the secrets block.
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

# Secret ARNs are computed by AWS; pin them at plan time so the rendered
# policies below can be inspected.
override_resource {
  target          = aws_secretsmanager_secret.this
  override_during = plan
  values = {
    arn = "arn:aws:secretsmanager:us-east-1:123456789012:secret:test/example-AbCdEf"
  }
}

variables {
  name_prefix = "test"
  kms_key_arn = "arn:aws:kms:us-east-1:123456789012:key/11111111-1111-1111-1111-111111111111"
  secrets = {
    api-key = {
      description = "Third-party API key, rotated by the issuer"
    }
    db = {
      description         = "Application database user"
      rotation_lambda_arn = "arn:aws:lambda:us-east-1:123456789012:function:test-rotator"
    }
  }
}

run "every_secret_uses_the_callers_cmk" {
  command = plan

  assert {
    condition     = alltrue([for s in aws_secretsmanager_secret.this : s.kms_key_id == var.kms_key_arn])
    error_message = "Secrets must be encrypted with the caller's CMK (164.312(a)(2)(iv)), never the AWS-managed aws/secretsmanager key."
  }

  assert {
    condition     = alltrue([for s in aws_secretsmanager_secret.this : s.recovery_window_in_days >= 7])
    error_message = "A deleted secret must stay recoverable for at least 7 days; immediate deletion of a credential is an outage with no undo."
  }
}

run "rotation_is_wired_only_where_a_function_exists" {
  command = plan

  assert {
    condition     = keys(aws_secretsmanager_secret_rotation.this) == ["db"]
    error_message = "Rotation must be configured exactly for the secrets that name a rotation function."
  }

  assert {
    condition     = aws_secretsmanager_secret_rotation.this["db"].rotation_rules[0].automatically_after_days == 30
    error_message = "The default rotation interval is 30 days."
  }
}

# The invoke permission is the confused-deputy guard: Secrets Manager may call
# the function for these secrets, in this account, and nothing else.
run "rotation_invoke_permission_is_scoped_to_the_secret" {
  command = plan

  assert {
    condition = alltrue([
      for k, p in aws_lambda_permission.rotation :
      p.principal == "secretsmanager.amazonaws.com" &&
      p.source_account == "123456789012" &&
      p.source_arn == aws_secretsmanager_secret.this[k].arn
    ])
    error_message = "The rotation invoke permission must carry source_arn (the secret) and source_account."
  }
}

run "rotation_function_policy_touches_only_rotated_secrets" {
  command = plan

  assert {
    condition     = output.rotation_function_policy_json != null
    error_message = "A rotated secret must come with the policy its rotation function needs."
  }

  assert {
    condition = alltrue([
      for st in jsondecode(output.rotation_function_policy_json).Statement :
      st.Resource != "*" if st.Sid != "GeneratePasswords"
    ])
    error_message = "Only GetRandomPassword (not resource-scoped by AWS) may use Resource \"*\"; secret and key actions must name their targets."
  }
}

run "no_rotation_means_no_rotation_policy" {
  command = plan

  variables {
    secrets = {
      api-key = { description = "Third-party API key" }
    }
  }

  assert {
    condition     = output.rotation_function_policy_json == null && length(aws_secretsmanager_secret_rotation.this) == 0
    error_message = "Without a rotation function there must be no rotation schedule and no rotation policy."
  }
}

run "read_restriction_cannot_be_made_public" {
  command = plan

  variables {
    reader_principal_arns = ["arn:aws:iam::123456789012:role/test-app-execution"]
  }

  assert {
    condition     = length(aws_secretsmanager_secret_policy.this) == 2 && alltrue([for p in aws_secretsmanager_secret_policy.this : p.block_public_policy])
    error_message = "Every secret gets the read restriction, and block_public_policy stays hardcoded on."
  }

  assert {
    condition = (
      strcontains(data.aws_iam_policy_document.read_restriction[0].json, "\"Effect\": \"Deny\"") &&
      strcontains(data.aws_iam_policy_document.read_restriction[0].json, "aws:PrincipalArn")
    )
    error_message = "The read restriction is a Deny on everyone outside reader_principal_arns."
  }
}

run "zero_day_recovery_window_is_refused" {
  command = plan

  variables {
    recovery_window_in_days = 0
  }

  expect_failures = [var.recovery_window_in_days]
}
