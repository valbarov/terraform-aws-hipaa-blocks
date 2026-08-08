data "aws_caller_identity" "current" {}

locals {
  account_id = data.aws_caller_identity.current.account_id
}

# ---------------------------------------------------------------------------
# CloudTrail -> CloudWatch Logs delivery surface. This module owns the log
# group and delivery role; the baseline block's trail consumes both via its
# cloudtrail_cloudwatch_logs_* inputs (wired in your root module — flat
# wiring, docs/conventions.md §3).
# ---------------------------------------------------------------------------

resource "aws_cloudwatch_log_group" "trail" {
  name              = "/cloudtrail/${var.name_prefix}"
  retention_in_days = var.log_retention_days
  kms_key_id        = var.logs_kms_key_arn

  tags = var.tags
}

data "aws_iam_policy_document" "trail_assume" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["cloudtrail.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [local.account_id]
    }
  }
}

resource "aws_iam_role" "trail" {
  name               = "${var.name_prefix}-trail-to-logs"
  assume_role_policy = data.aws_iam_policy_document.trail_assume.json

  tags = var.tags
}

data "aws_iam_policy_document" "trail" {
  statement {
    actions = [
      "logs:CreateLogStream",
      "logs:PutLogEvents",
    ]
    resources = ["${aws_cloudwatch_log_group.trail.arn}:*"]
  }
}

resource "aws_iam_role_policy" "trail" {
  name   = "deliver-trail-events"
  role   = aws_iam_role.trail.id
  policy = data.aws_iam_policy_document.trail.json
}

# ---------------------------------------------------------------------------
# The alert topic. Encrypted with the logs CMK; CloudWatch alarms and
# EventBridge rules publish, nothing else.
# ---------------------------------------------------------------------------

resource "aws_sns_topic" "alerts" {
  name              = "${var.name_prefix}-security-alerts"
  kms_master_key_id = var.logs_kms_key_arn

  tags = merge(var.tags, { Name = "${var.name_prefix}-security-alerts" })
}

data "aws_iam_policy_document" "alerts" {
  statement {
    sid       = "CloudWatchAlarms"
    actions   = ["sns:Publish"]
    resources = [aws_sns_topic.alerts.arn]

    principals {
      type        = "Service"
      identifiers = ["cloudwatch.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [local.account_id]
    }
  }

  statement {
    sid       = "EventBridgeRules"
    actions   = ["sns:Publish"]
    resources = [aws_sns_topic.alerts.arn]

    principals {
      type        = "Service"
      identifiers = ["events.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [local.account_id]
    }
  }
}

resource "aws_sns_topic_policy" "alerts" {
  arn    = aws_sns_topic.alerts.arn
  policy = data.aws_iam_policy_document.alerts.json
}

resource "aws_sns_topic_subscription" "email" {
  count = var.alert_email != null ? 1 : 0

  topic_arn = aws_sns_topic.alerts.arn
  protocol  = "email"
  endpoint  = var.alert_email
}

# ---------------------------------------------------------------------------
# CIS-style metric filters + alarms over the trail events. Each one turns a
# should-never-happen (or should-be-rare) API pattern into a page, closing the
# loop 164.308(a)(1)(ii)(D) requires: evidence is produced AND someone is told.
# ---------------------------------------------------------------------------

locals {
  metric_filters = {
    unauthorized-api-calls = {
      description = "Denied or unauthorized API calls - credential probing or an over-eager script"
      pattern     = "{ ($.errorCode = \"*UnauthorizedOperation\") || ($.errorCode = \"AccessDenied*\") }"
    }
    root-account-usage = {
      description = "Root account activity - the account's break-glass identity in routine use is an incident"
      pattern     = "{ $.userIdentity.type = \"Root\" && $.userIdentity.invokedBy NOT EXISTS && $.eventType != \"AwsServiceEvent\" }"
    }
    console-signin-no-mfa = {
      description = "Console sign-in without MFA (164.312(d))"
      pattern     = "{ ($.eventName = \"ConsoleLogin\") && ($.additionalEventData.MFAUsed != \"Yes\") && ($.userIdentity.type = \"IAMUser\") }"
    }
    console-auth-failures = {
      description = "Failed console authentication attempts"
      pattern     = "{ ($.eventName = \"ConsoleLogin\") && ($.errorMessage = \"Failed authentication\") }"
    }
    iam-policy-changes = {
      description = "IAM policy mutations - the access-control surface itself changed (164.312(a)(1))"
      pattern     = "{ ($.eventName = DeleteGroupPolicy) || ($.eventName = DeleteRolePolicy) || ($.eventName = DeleteUserPolicy) || ($.eventName = PutGroupPolicy) || ($.eventName = PutRolePolicy) || ($.eventName = PutUserPolicy) || ($.eventName = CreatePolicy) || ($.eventName = DeletePolicy) || ($.eventName = CreatePolicyVersion) || ($.eventName = DeletePolicyVersion) || ($.eventName = AttachRolePolicy) || ($.eventName = DetachRolePolicy) || ($.eventName = AttachUserPolicy) || ($.eventName = DetachUserPolicy) || ($.eventName = AttachGroupPolicy) || ($.eventName = DetachGroupPolicy) }"
    }
    cloudtrail-config-changes = {
      description = "Trail tampering - stopping or altering the audit trail is the first move of a cover-up (164.312(b))"
      pattern     = "{ ($.eventName = CreateTrail) || ($.eventName = UpdateTrail) || ($.eventName = DeleteTrail) || ($.eventName = StartLogging) || ($.eventName = StopLogging) }"
    }
    kms-key-changes = {
      description = "CMK disabling or scheduled deletion - PHI encrypted under that key is at stake (164.312(a)(2)(iv))"
      pattern     = "{ ($.eventSource = kms.amazonaws.com) && (($.eventName = DisableKey) || ($.eventName = ScheduleKeyDeletion)) }"
    }
    s3-bucket-policy-changes = {
      description = "Bucket policy/ACL mutations on any bucket - the PHI perimeter changed"
      pattern     = "{ ($.eventSource = s3.amazonaws.com) && (($.eventName = PutBucketAcl) || ($.eventName = PutBucketPolicy) || ($.eventName = PutBucketCors) || ($.eventName = PutBucketLifecycle) || ($.eventName = PutBucketReplication) || ($.eventName = DeleteBucketPolicy) || ($.eventName = DeleteBucketCors) || ($.eventName = DeleteBucketLifecycle) || ($.eventName = DeleteBucketReplication)) }"
    }
    security-group-changes = {
      description = "Security group mutations - network access control changed (164.312(a)(1))"
      pattern     = "{ ($.eventName = AuthorizeSecurityGroupIngress) || ($.eventName = AuthorizeSecurityGroupEgress) || ($.eventName = RevokeSecurityGroupIngress) || ($.eventName = RevokeSecurityGroupEgress) || ($.eventName = CreateSecurityGroup) || ($.eventName = DeleteSecurityGroup) }"
    }
    network-changes = {
      description = "Route table / VPC mutations - the tier structure the network block guarantees changed (164.312(e)(1))"
      pattern     = "{ ($.eventName = CreateRoute) || ($.eventName = CreateRouteTable) || ($.eventName = ReplaceRoute) || ($.eventName = ReplaceRouteTableAssociation) || ($.eventName = DeleteRouteTable) || ($.eventName = DeleteRoute) || ($.eventName = DisassociateRouteTable) || ($.eventName = CreateVpc) || ($.eventName = DeleteVpc) || ($.eventName = ModifyVpcAttribute) }"
    }
  }

  metric_namespace = "${var.name_prefix}/security"
}

resource "aws_cloudwatch_log_metric_filter" "this" {
  for_each = local.metric_filters

  name           = "${var.name_prefix}-${each.key}"
  log_group_name = aws_cloudwatch_log_group.trail.name
  pattern        = each.value.pattern

  metric_transformation {
    name          = each.key
    namespace     = local.metric_namespace
    value         = "1"
    default_value = "0"
  }
}

resource "aws_cloudwatch_metric_alarm" "this" {
  for_each = local.metric_filters

  alarm_name        = "${var.name_prefix}-${each.key}"
  alarm_description = each.value.description

  namespace   = local.metric_namespace
  metric_name = each.key
  statistic   = "Sum"

  period              = 300
  evaluation_periods  = 1
  threshold           = 1
  comparison_operator = "GreaterThanOrEqualToThreshold"
  treat_missing_data  = "notBreaching"

  alarm_actions = [aws_sns_topic.alerts.arn]

  tags = var.tags
}

# ---------------------------------------------------------------------------
# Is the audit pipeline alive at all?
#
# Every metric filter above reads from this log group, so if nothing is
# delivering into it they all sit silently at zero and the ten alarms stay
# green forever — the worst failure mode available here, because the stack
# reports coverage of 164.308(a)(1)(ii)(D) it does not have. Three real causes:
# the root module never wired baseline's cloudtrail_cloudwatch_logs_* inputs to
# this block's outputs (nothing else can detect that — this module cannot see
# the trail); someone called StopLogging; or the delivery role broke.
#
# An account with CloudTrail on is never genuinely silent for hours — Config,
# GuardDuty, and the console alone keep management events flowing — so absence
# of events is a fault signal, not quiet. treat_missing_data = "breaching" is
# the point: "no metric at all" is exactly the never-wired case.
# ---------------------------------------------------------------------------

resource "aws_cloudwatch_metric_alarm" "trail_delivery_stalled" {
  count = var.enable_trail_delivery_alarm ? 1 : 0

  alarm_name        = "${var.name_prefix}-trail-delivery-stalled"
  alarm_description = "No CloudTrail events reached the log group in ${var.trail_delivery_stall_hours}h - the audit trail feeding every alarm in this block is not arriving (164.312(b)). Check that baseline's cloudtrail_cloudwatch_logs_* inputs are wired to this block's outputs, and that the trail is still logging."

  namespace   = "AWS/Logs"
  metric_name = "IncomingLogEvents"
  statistic   = "Sum"

  dimensions = {
    LogGroupName = aws_cloudwatch_log_group.trail.name
  }

  period              = var.trail_delivery_stall_hours * 3600
  evaluation_periods  = 1
  threshold           = 1
  comparison_operator = "LessThanThreshold"
  treat_missing_data  = "breaching"

  alarm_actions = [aws_sns_topic.alerts.arn]
  ok_actions    = [aws_sns_topic.alerts.arn]

  tags = var.tags
}

# ---------------------------------------------------------------------------
# Findings routing: GuardDuty and Security Hub detect; this is the "and then
# a human hears about it" half they don't ship with.
# ---------------------------------------------------------------------------

resource "aws_cloudwatch_event_rule" "guardduty" {
  count = var.enable_guardduty_alerts ? 1 : 0

  name        = "${var.name_prefix}-guardduty-findings"
  description = "GuardDuty findings at severity >= ${var.guardduty_severity_threshold} to the alert topic"

  event_pattern = jsonencode({
    source      = ["aws.guardduty"]
    detail-type = ["GuardDuty Finding"]
    detail = {
      severity = [{ numeric = [">=", var.guardduty_severity_threshold] }]
    }
  })

  tags = var.tags
}

resource "aws_cloudwatch_event_target" "guardduty" {
  count = var.enable_guardduty_alerts ? 1 : 0

  rule = aws_cloudwatch_event_rule.guardduty[0].name
  arn  = aws_sns_topic.alerts.arn
}

resource "aws_cloudwatch_event_rule" "securityhub" {
  count = var.enable_securityhub_alerts ? 1 : 0

  name        = "${var.name_prefix}-securityhub-findings"
  description = "CRITICAL/HIGH active Security Hub findings to the alert topic"

  event_pattern = jsonencode({
    source      = ["aws.securityhub"]
    detail-type = ["Security Hub Findings - Imported"]
    detail = {
      findings = {
        Severity    = { Label = ["CRITICAL", "HIGH"] }
        RecordState = ["ACTIVE"]
      }
    }
  })

  tags = var.tags
}

resource "aws_cloudwatch_event_target" "securityhub" {
  count = var.enable_securityhub_alerts ? 1 : 0

  rule = aws_cloudwatch_event_rule.securityhub[0].name
  arn  = aws_sns_topic.alerts.arn
}
