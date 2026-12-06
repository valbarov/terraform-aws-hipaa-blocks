data "aws_caller_identity" "current" {}

locals {
  account_id = data.aws_caller_identity.current.account_id
  rotated    = { for k, s in var.secrets : k => s if s.rotation_lambda_arn != null }
}

# ---------------------------------------------------------------------------
# The secret containers. This block creates the secret and its controls, never
# its value: a value set through Terraform lands in state in plaintext, and
# state is a copy of the credential that nobody rotates. Set the first value
# out of band (see README) or let a rotation function generate it.
# ---------------------------------------------------------------------------

resource "aws_secretsmanager_secret" "this" {
  #checkov:skip=CKV2_AWS_57: rotation is configured per secret when a rotation function is supplied (rotation_lambda_arn). A secret issued by a third party (an API key) is rotated by its issuer, and a rotation schedule with no function behind it would be a control that only looks enabled.
  for_each = var.secrets

  name        = "${var.name_prefix}/${each.key}"
  description = each.value.description

  # 164.312(a)(2)(iv): always the caller's CMK, never the AWS-managed
  # aws/secretsmanager key, so key access stays the auditable, revocable control.
  kms_key_id = var.kms_key_arn

  recovery_window_in_days = var.recovery_window_in_days

  dynamic "replica" {
    for_each = var.replica_kms_key_arns

    content {
      region     = replica.key
      kms_key_id = replica.value
    }
  }

  tags = merge(var.tags, { Name = "${var.name_prefix}/${each.key}" })
}

# ---------------------------------------------------------------------------
# Optional read restriction. IAM decides who may read a secret; this resource
# policy adds a second wall so that an over-broad IAM grant (secretsmanager:*
# on "*", common in admin and CI roles) still cannot read PHI-granting
# credentials. Only GetSecretValue is denied, so administrators can still
# describe, rotate, and repair the secret — and edit this policy.
# ---------------------------------------------------------------------------

data "aws_iam_policy_document" "read_restriction" {
  count = length(var.reader_principal_arns) > 0 ? 1 : 0

  statement {
    sid       = "OnlyNamedReaders"
    effect    = "Deny"
    actions   = ["secretsmanager:GetSecretValue"]
    resources = ["*"]

    principals {
      type        = "AWS"
      identifiers = ["*"]
    }

    condition {
      test     = "StringNotEquals"
      variable = "aws:PrincipalArn"
      values   = var.reader_principal_arns
    }
  }
}

resource "aws_secretsmanager_secret_policy" "this" {
  for_each = length(var.reader_principal_arns) > 0 ? var.secrets : {}

  secret_arn          = aws_secretsmanager_secret.this[each.key].arn
  policy              = data.aws_iam_policy_document.read_restriction[0].json
  block_public_policy = true # not a variable: a secret policy can never grant public access
}

# ---------------------------------------------------------------------------
# Rotation scaffolding (164.312(d)). The rotation function itself is yours —
# AWS publishes templates per database engine, and the lambda-app block can
# host one. This block wires the schedule, lets Secrets Manager invoke the
# function for these secrets only, and renders the policy the function's role
# needs (output rotation_function_policy_json).
# ---------------------------------------------------------------------------

resource "aws_lambda_permission" "rotation" {
  for_each = local.rotated

  statement_id   = "${var.name_prefix}-${each.key}-rotation"
  action         = "lambda:InvokeFunction"
  function_name  = each.value.rotation_lambda_arn
  principal      = "secretsmanager.amazonaws.com"
  source_arn     = aws_secretsmanager_secret.this[each.key].arn
  source_account = local.account_id
}

resource "aws_secretsmanager_secret_rotation" "this" {
  #checkov:skip=CKV_AWS_304: the interval comes from each secret's rotation_days, which variable validation caps at 90 days; checkov cannot evaluate the per-secret value
  for_each = local.rotated

  secret_id           = aws_secretsmanager_secret.this[each.key].id
  rotation_lambda_arn = each.value.rotation_lambda_arn

  rotation_rules {
    automatically_after_days = each.value.rotation_days
  }

  depends_on = [aws_lambda_permission.rotation]
}

# Rendered with jsonencode rather than an aws_iam_policy_document data source:
# the data source would be deferred to apply (it reads the ARNs of secrets
# created in the same plan), and the invariant tests could not inspect it.
# GetRandomPassword is the one action on "*": it is not resource-scoped by AWS,
# generates a value, and touches no secret.
locals {
  rotation_function_policy = length(local.rotated) == 0 ? null : jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "RotateTheseSecrets"
        Effect = "Allow"
        Action = [
          "secretsmanager:DescribeSecret",
          "secretsmanager:GetSecretValue",
          "secretsmanager:PutSecretValue",
          "secretsmanager:UpdateSecretVersionStage",
        ]
        Resource = [for k in sort(keys(local.rotated)) : aws_secretsmanager_secret.this[k].arn]
      },
      {
        Sid      = "GeneratePasswords"
        Effect   = "Allow"
        Action   = ["secretsmanager:GetRandomPassword"]
        Resource = "*"
      },
      {
        Sid    = "SecretKeyUse"
        Effect = "Allow"
        Action = [
          "kms:Decrypt",
          "kms:GenerateDataKey",
        ]
        Resource = [var.kms_key_arn]
      },
    ]
  })
}

# ---------------------------------------------------------------------------
# Rotation failure routing. A rotation that fails leaves the old credential in
# place and says so only in CloudTrail; nothing else changes. Routed through
# EventBridge to the observability block's topic, which already trusts
# events.amazonaws.com — the same path the backup block uses.
#
# The pattern matches every failed rotation in the account and region, not
# only this block's secrets: a filter on a field whose shape is not pinned
# down would fail by never matching, which is the silent failure this rule
# exists to remove. A page about another stack's secret is the cheaper error.
# ---------------------------------------------------------------------------

resource "aws_cloudwatch_event_rule" "rotation_failures" {
  count = var.alert_topic_arn != null && length(local.rotated) > 0 ? 1 : 0

  name        = "${var.name_prefix}-secret-rotation-failures"
  description = "Failed Secrets Manager rotations for ${var.name_prefix} to the alert topic (164.312(d))"

  event_pattern = jsonencode({
    source      = ["aws.secretsmanager"]
    detail-type = ["AWS Service Event via CloudTrail"]
    detail = {
      eventName = ["RotationFailed", "RotationAbandoned"]
    }
  })

  tags = var.tags
}

resource "aws_cloudwatch_event_target" "rotation_failures" {
  count = var.alert_topic_arn != null && length(local.rotated) > 0 ? 1 : 0

  rule = aws_cloudwatch_event_rule.rotation_failures[0].name
  arn  = var.alert_topic_arn
}
