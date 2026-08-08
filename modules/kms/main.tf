data "aws_caller_identity" "current" {}
data "aws_partition" "current" {}
data "aws_region" "current" {}

locals {
  account_id = data.aws_caller_identity.current.account_id
  partition  = data.aws_partition.current.partition
  region     = data.aws_region.current.region
}

data "aws_iam_policy_document" "key" {
  #checkov:skip=CKV_AWS_109: KMS key policies attach to the key itself; Resource "*" means "this key" and is the required form
  #checkov:skip=CKV_AWS_111: same — a key policy cannot name the key it creates; "*" is self-referential by design
  #checkov:skip=CKV_AWS_356: same self-referential key-policy form; principals and conditions carry the constraints
  for_each = var.key_purposes

  # Root account retains full control so the key can never become unmanageable,
  # and IAM policies (not key policies) govern day-to-day cryptographic use.
  statement {
    sid       = "EnableRootAccountAndIAM"
    actions   = ["kms:*"]
    resources = ["*"]

    principals {
      type        = "AWS"
      identifiers = ["arn:${local.partition}:iam::${local.account_id}:root"]
    }
  }

  # Key administrators may manage the key but hold no Encrypt/Decrypt/GenerateDataKey —
  # administration and use are separated identities.
  #
  # Actions are enumerated rather than globbed because two KMS actions are
  # administrative in name and cryptographic in effect:
  #
  #   kms:CreateGrant  (matched by kms:Create*) — an admin can grant *itself* Decrypt
  #   kms:PutKeyPolicy (matched by kms:Put*)    — an admin can rewrite this very statement
  #
  # Either one collapses the separation into a single API call, so neither is
  # granted here. Terraform manages the policy through the root/IAM statement above.
  # kms:DisableKeyRotation is likewise absent: rotation is a hardcoded invariant
  # (ADR-0002), and an invariant an administrator can switch off is a default.
  dynamic "statement" {
    for_each = length(var.key_admin_arns) > 0 ? [1] : []

    content {
      sid = "KeyAdministration"
      actions = [
        "kms:CancelKeyDeletion",
        "kms:CreateAlias",
        "kms:DeleteAlias",
        "kms:DescribeKey",
        "kms:DisableKey",
        "kms:EnableKey",
        "kms:EnableKeyRotation",
        "kms:GetKeyPolicy",
        "kms:GetKeyRotationStatus",
        "kms:ListAliases",
        "kms:ListGrants",
        "kms:ListKeyPolicies",
        "kms:ListKeyRotations",
        "kms:ListResourceTags",
        "kms:RevokeGrant",
        "kms:ScheduleKeyDeletion",
        "kms:TagResource",
        "kms:UntagResource",
        "kms:UpdateAlias",
        "kms:UpdateKeyDescription",
      ]
      resources = ["*"]

      principals {
        type        = "AWS"
        identifiers = var.key_admin_arns
      }
    }
  }

  # CloudWatch Logs encrypts log groups as a service principal; scoped to log groups
  # in this account and region via the encryption context.
  dynamic "statement" {
    for_each = each.key == "logs" ? [1] : []

    content {
      sid = "CloudWatchLogsUse"
      actions = [
        "kms:Decrypt",
        "kms:DescribeKey",
        "kms:Encrypt",
        "kms:GenerateDataKey*",
        "kms:ReEncrypt*",
      ]
      resources = ["*"]

      principals {
        type        = "Service"
        identifiers = ["logs.${local.region}.amazonaws.com"]
      }

      condition {
        test     = "ArnLike"
        variable = "kms:EncryptionContext:aws:logs:arn"
        values   = ["arn:${local.partition}:logs:${local.region}:${local.account_id}:log-group:*"]
      }
    }
  }

  # CloudTrail encrypts delivered log files as a service principal; constrained to
  # trails in this account.
  dynamic "statement" {
    for_each = each.key == "logs" ? [1] : []

    content {
      sid = "CloudTrailUse"
      actions = [
        "kms:DescribeKey",
        "kms:GenerateDataKey*",
      ]
      resources = ["*"]

      principals {
        type        = "Service"
        identifiers = ["cloudtrail.amazonaws.com"]
      }

      condition {
        test     = "StringEquals"
        variable = "aws:SourceAccount"
        values   = [local.account_id]
      }

      condition {
        test     = "StringLike"
        variable = "kms:EncryptionContext:aws:cloudtrail:arn"
        values   = ["arn:${local.partition}:cloudtrail:*:${local.account_id}:trail/*"]
      }
    }
  }

  # CloudWatch alarms and EventBridge rules publish to the observability block's
  # SNS alert topic, which this key encrypts. A KMS key policy is the *only* path
  # for a service principal — unlike SNS topic policies, it does not union with
  # IAM, and the root statement above delegates to IAM principals in the account,
  # which AWS service principals are not. Without this statement every alarm and
  # every routed GuardDuty/Security Hub finding fails to publish with
  # KMSAccessDeniedException, silently: the alarm still enters ALARM, nobody is
  # told. That is the exact failure 164.308(a)(1)(ii)(D) and 164.308(a)(6) exist
  # to prevent, so it is not left to the operator to discover.
  dynamic "statement" {
    for_each = each.key == "logs" ? [1] : []

    content {
      sid = "SnsPublishersUse"
      actions = [
        "kms:Decrypt",
        "kms:GenerateDataKey*",
      ]
      resources = ["*"]

      principals {
        type = "Service"
        identifiers = [
          "cloudwatch.amazonaws.com",
          "events.amazonaws.com",
        ]
      }

      # Deliberately unconditioned, unlike the two statements above. AWS's
      # documented key policy for encrypted-SNS publishers carries no condition,
      # and it is not guaranteed that these principals populate aws:SourceAccount
      # on the KMS call — a condition that fails to match would restore the silent
      # publish failure this statement exists to remove. The account scoping lives
      # where it is known to work: the SNS topic policy, which already requires
      # aws:SourceAccount on both principals (observability block).
    }
  }
}

resource "aws_kms_key" "this" {
  for_each = var.key_purposes

  description             = "${var.name_prefix}: customer-managed key for ${each.key} (ePHI-scope encryption at rest, 45 CFR 164.312(a)(2)(iv))"
  enable_key_rotation     = true # not a variable: annual rotation is the compliant floor
  deletion_window_in_days = var.deletion_window_in_days
  policy                  = data.aws_iam_policy_document.key[each.key].json

  tags = merge(var.tags, {
    Name    = "${var.name_prefix}-${each.key}"
    Purpose = each.key
  })
}

resource "aws_kms_alias" "this" {
  for_each = var.key_purposes

  name          = "alias/${var.name_prefix}-${each.key}"
  target_key_id = aws_kms_key.this[each.key].key_id
}
