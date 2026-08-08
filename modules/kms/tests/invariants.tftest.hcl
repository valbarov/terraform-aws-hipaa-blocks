# Invariant tests for the kms block.
#
# ADR-0002 hardcodes the compliance-critical settings so no consumer can turn
# them off. Nothing enforced that they STAY hardcoded — converting one into a
# variable is a one-line change that reviews as a feature. These assertions are
# the tripwire: they fail the moment an invariant becomes optional.
#
# Runs credential-free, like the rest of CI. The provider is configured offline
# and only the data sources that would call AWS are overridden — note that
# aws_iam_policy_document is NOT mocked: it renders client-side, so the policy
# assertions below inspect the real JSON the module would apply.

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
}

run "key_rotation_is_not_optional" {
  command = plan

  assert {
    condition     = alltrue([for k in aws_kms_key.this : k.enable_key_rotation])
    error_message = "Annual key rotation is a hardcoded invariant (ADR-0002, 164.312(a)(2)(iv)). If this became a variable, revert it."
  }
}

run "deletion_window_cannot_be_shortened_past_the_floor" {
  command = plan

  assert {
    condition     = alltrue([for k in aws_kms_key.this : k.deletion_window_in_days >= 7])
    error_message = "Deleting a key that ever encrypted PHI destroys the data with it; AWS's 7-day minimum is the floor."
  }
}

# Administration and cryptographic use are separate identities. The two actions
# below collapse that separation into a single API call, so neither may ever
# appear in the key policy:
#   kms:CreateGrant  - an admin grants itself Decrypt
#   kms:PutKeyPolicy - an admin rewrites the statement constraining it
run "key_admins_cannot_grant_themselves_decrypt" {
  command = plan

  variables {
    key_admin_arns = ["arn:aws:iam::123456789012:role/example-admin"]
  }

  assert {
    condition = alltrue([
      for doc in data.aws_iam_policy_document.key :
      !strcontains(doc.json, "kms:CreateGrant") && !strcontains(doc.json, "kms:PutKeyPolicy")
    ])
    error_message = "kms:CreateGrant and kms:PutKeyPolicy collapse the admin/use separation into one call. Neither belongs in the key policy."
  }
}

# Rotation is an invariant; an invariant an administrator can switch off is a
# default. DisableKeyRotation must stay absent from the administration grant.
run "key_admins_cannot_disable_rotation" {
  command = plan

  variables {
    key_admin_arns = ["arn:aws:iam::123456789012:role/example-admin"]
  }

  assert {
    condition = alltrue([
      for doc in data.aws_iam_policy_document.key :
      !strcontains(doc.json, "kms:DisableKeyRotation")
    ])
    error_message = "kms:DisableKeyRotation in the admin grant would make the rotation invariant a default. Keep it out."
  }
}

# The logs key is the one CloudTrail, CloudWatch Logs, and the SNS alert topic
# depend on. Losing the SNS publisher statement fails silently: alarms enter
# ALARM and nobody is told (164.308(a)(1)(ii)(D), 164.308(a)(6)).
run "logs_key_trusts_the_log_and_alert_service_principals" {
  command = plan

  assert {
    condition = alltrue([
      for name in ["logs.us-east-1.amazonaws.com", "cloudtrail.amazonaws.com", "cloudwatch.amazonaws.com", "events.amazonaws.com"] :
      strcontains(data.aws_iam_policy_document.key["logs"].json, name)
    ])
    error_message = "The logs key policy must trust CloudWatch Logs, CloudTrail, and the SNS publishers (cloudwatch + events). Dropping the last of these breaks alert delivery silently."
  }
}
