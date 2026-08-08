# Invariant tests for the observability block.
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
  name_prefix      = "test"
  logs_kms_key_arn = "arn:aws:kms:us-east-1:123456789012:key/11111111-1111-1111-1111-111111111111"
}

run "the_alert_topic_and_trail_group_are_cmk_encrypted" {
  command = plan

  assert {
    condition     = aws_sns_topic.alerts.kms_master_key_id == var.logs_kms_key_arn
    error_message = "The alert topic carries security findings and must be CMK-encrypted."
  }

  assert {
    condition     = aws_cloudwatch_log_group.trail.kms_key_id == var.logs_kms_key_arn
    error_message = "The trail log group must be CMK-encrypted."
  }
}

# Not asserted here: the SNS topic policy's two publisher statements and their
# aws:SourceAccount conditions. That policy document interpolates the topic
# ARN, so the read defers to apply and its JSON is unknowable at plan time.
# The other half of that control IS covered — the kms suite asserts the logs
# key policy trusts cloudwatch.amazonaws.com and events.amazonaws.com, which is
# the statement whose absence fails silently (alarms enter ALARM, nobody is
# told). A broken topic policy fails loudly at publish instead.

# Every metric filter needs a matching alarm. A filter without one produces a
# metric nobody watches: evidence generated, nobody told — the exact failure
# 164.308(a)(1)(ii)(D) exists to prevent.
run "every_metric_filter_has_an_alarm_that_pages" {
  command = plan

  assert {
    condition     = length(aws_cloudwatch_log_metric_filter.this) == length(aws_cloudwatch_metric_alarm.this)
    error_message = "Each metric filter must have a corresponding alarm."
  }

  # alarm_actions holds the topic ARN, unknown at plan, and a set containing an
  # unknown has an unknown length — so the sensitivity settings are asserted
  # instead. These are what make the alarms fire on the first occurrence rather
  # than averaging a security event away.
  assert {
    condition = alltrue([
      for a in aws_cloudwatch_metric_alarm.this :
      a.threshold == 1 && a.comparison_operator == "GreaterThanOrEqualToThreshold"
    ])
    error_message = "Each CIS alarm must fire on a single occurrence; raising the threshold hides one-off events like a root login."
  }

  assert {
    condition = alltrue([
      for a in aws_cloudwatch_metric_alarm.this : a.statistic == "Sum"
    ])
    error_message = "Sum is the correct statistic for count-based security metric filters; an average would dilute single events to zero."
  }

  assert {
    condition = alltrue([
      for required in [
        "root-account-usage",
        "unauthorized-api-calls",
        "console-signin-no-mfa",
        "iam-policy-changes",
        "cloudtrail-config-changes",
        "kms-key-changes",
        "s3-bucket-policy-changes",
        "security-group-changes",
      ] : contains(keys(local.metric_filters), required)
    ])
    error_message = "A CIS-style metric filter was dropped. Each maps to a citation in main.tf."
  }
}

# The watchdog on the watchdog. Every alarm above reads the trail log group, so
# if nothing delivers into it they all stay green while covering nothing --
# which is what happens when a root module forgets to wire baseline's
# cloudtrail_cloudwatch_logs_* inputs to this block's outputs.
run "a_dead_audit_pipeline_is_itself_alarmed" {
  command = plan

  assert {
    condition     = length(aws_cloudwatch_metric_alarm.trail_delivery_stalled) == 1
    error_message = "The trail-delivery alarm must exist by default; without it, an unwired trail leaves ten green alarms covering nothing."
  }

  assert {
    condition     = aws_cloudwatch_metric_alarm.trail_delivery_stalled[0].treat_missing_data == "breaching"
    error_message = "treat_missing_data must be 'breaching': 'no metric at all' is exactly the never-wired case this alarm exists to catch."
  }

  assert {
    condition     = aws_cloudwatch_metric_alarm.trail_delivery_stalled[0].comparison_operator == "LessThanThreshold"
    error_message = "The alarm fires on too FEW incoming log events, not too many."
  }

  assert {
    condition     = aws_cloudwatch_metric_alarm.trail_delivery_stalled[0].metric_name == "IncomingLogEvents"
    error_message = "The delivery alarm must watch IncomingLogEvents on the trail log group — that is the signal that distinguishes a live pipeline from a wired-but-empty one."
  }
}

run "findings_routing_is_on_by_default" {
  command = plan

  assert {
    condition     = length(aws_cloudwatch_event_rule.guardduty) == 1 && length(aws_cloudwatch_event_rule.securityhub) == 1
    error_message = "GuardDuty and Security Hub findings routing default on: detection without delivery satisfies nothing (164.308(a)(6))."
  }

  assert {
    condition     = var.guardduty_severity_threshold >= 4 && var.guardduty_severity_threshold <= 8
    error_message = "The GuardDuty severity threshold must stay between medium and critical."
  }
}
