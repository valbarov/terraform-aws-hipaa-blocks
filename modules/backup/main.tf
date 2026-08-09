data "aws_partition" "current" {}
data "aws_caller_identity" "current" {}

locals {
  partition  = data.aws_partition.current.partition
  account_id = data.aws_caller_identity.current.account_id
}

resource "aws_backup_vault" "this" {
  name          = "${var.name_prefix}-vault"
  kms_key_arn   = var.kms_key_arn
  force_destroy = var.test_mode # ADR-0005: deletes recovery points with the vault; false outside ephemeral test stacks

  tags = merge(var.tags, { Name = "${var.name_prefix}-vault" })
}

# Vault Lock. Two genuinely different controls share this resource, and the
# difference matters to a risk analysis:
#
#   governance mode (vault_lock_changeable_for_days = null, the default)
#     Recovery points cannot be deleted before retention expires by anyone
#     acting through the normal path — but a principal holding
#     backup:DeleteBackupVaultLockConfiguration can remove the lock first and
#     then delete them. It stops accident and casual deletion, NOT a
#     compromised administrator credential.
#
#   compliance mode (vault_lock_changeable_for_days set)
#     After the cooling-off window elapses the lock is immutable — no principal,
#     including the account root and AWS Support, can remove it or shorten
#     retention. This is the control that actually survives ransomware and
#     insider deletion, and it is irreversible. See the variable's warning.
resource "aws_backup_vault_lock_configuration" "this" {
  count = var.enable_vault_lock ? 1 : 0

  backup_vault_name   = aws_backup_vault.this.name
  min_retention_days  = 7
  changeable_for_days = var.vault_lock_changeable_for_days
}

# aws:SourceAccount scopes the trust to AWS Backup acting on this account's
# behalf — the same confused-deputy guard the flow-logs and Config roles carry.
data "aws_iam_policy_document" "backup_assume" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["backup.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [local.account_id]
    }
  }
}

resource "aws_iam_role" "backup" {
  name               = "${var.name_prefix}-backup"
  assume_role_policy = data.aws_iam_policy_document.backup_assume.json

  tags = var.tags
}

resource "aws_iam_role_policy_attachment" "backup" {
  role       = aws_iam_role.backup.name
  policy_arn = "arn:${local.partition}:iam::aws:policy/service-role/AWSBackupServiceRolePolicyForBackup"
}

resource "aws_iam_role_policy_attachment" "restore" {
  role       = aws_iam_role.backup.name
  policy_arn = "arn:${local.partition}:iam::aws:policy/service-role/AWSBackupServiceRolePolicyForRestores"
}

# S3 is the one selected resource type the two policies above do not cover: AWS
# ships separate managed policies for it, and without them a tagged bucket is
# selected by the plan and then fails every job. The s3-phi-bucket block tags
# itself backup = "true", so this is load-bearing for that block's
# 164.308(a)(7)(ii)(A) coverage, not optional breadth.
#
# Note the ARN path: unlike the four policies above, the S3 pair lives at the
# policy root, NOT under service-role/.
resource "aws_iam_role_policy_attachment" "s3_backup" {
  role       = aws_iam_role.backup.name
  policy_arn = "arn:${local.partition}:iam::aws:policy/AWSBackupServiceRolePolicyForS3Backup"
}

resource "aws_iam_role_policy_attachment" "s3_restore" {
  role       = aws_iam_role.backup.name
  policy_arn = "arn:${local.partition}:iam::aws:policy/AWSBackupServiceRolePolicyForS3Restore"
}

resource "aws_backup_plan" "this" {
  name = "${var.name_prefix}-plan"

  rule {
    rule_name         = "daily"
    target_vault_name = aws_backup_vault.this.name
    schedule          = "cron(0 3 * * ? *)" # 03:00 UTC daily
    start_window      = 60
    completion_window = 360

    lifecycle {
      delete_after = var.daily_retention_days
    }

    dynamic "copy_action" {
      for_each = var.cross_region_destination_vault_arn != null ? [1] : []

      content {
        destination_vault_arn = var.cross_region_destination_vault_arn

        lifecycle {
          delete_after = var.daily_retention_days
        }
      }
    }
  }

  rule {
    rule_name         = "weekly"
    target_vault_name = aws_backup_vault.this.name
    schedule          = "cron(0 5 ? * SUN *)" # 05:00 UTC Sundays
    start_window      = 60
    completion_window = 720

    lifecycle {
      delete_after = var.weekly_retention_days
    }

    dynamic "copy_action" {
      for_each = var.cross_region_destination_vault_arn != null ? [1] : []

      content {
        destination_vault_arn = var.cross_region_destination_vault_arn

        lifecycle {
          delete_after = var.weekly_retention_days
        }
      }
    }
  }

  tags = var.tags
}

resource "aws_backup_selection" "by_tag" {
  name         = "${var.name_prefix}-by-tag"
  plan_id      = aws_backup_plan.this.id
  iam_role_arn = aws_iam_role.backup.arn

  selection_tag {
    type  = "STRINGEQUALS"
    key   = var.selection_tag.key
    value = var.selection_tag.value
  }
}

# ---------------------------------------------------------------------------
# Job failure routing. 164.308(a)(7)(ii)(A) asks for retrievable exact copies,
# not for a backup plan — and a plan that silently stops producing recovery
# points looks identical to a working one until the restore you need fails.
# Tag-based selection makes that failure especially quiet: a resource can drop
# out of coverage (an untagged replacement, or an S3 bucket with versioning
# turned off — see the s3-phi-bucket block) without anything changing here.
#
# Routed through EventBridge rather than aws_backup_vault_notifications so the
# observability block's topic policy and CMK need no new principal: events.
# amazonaws.com is already trusted on both, exactly as it is for the GuardDuty
# and Security Hub findings rules.
# ---------------------------------------------------------------------------

resource "aws_cloudwatch_event_rule" "job_failures" {
  count = var.alert_topic_arn != null ? 1 : 0

  name        = "${var.name_prefix}-backup-job-failures"
  description = "Failed, aborted, or expired AWS Backup jobs to the alert topic (164.308(a)(7)(ii)(A))"

  event_pattern = jsonencode({
    source = ["aws.backup"]
    detail-type = [
      "Backup Job State Change",
      "Copy Job State Change",
      "Restore Job State Change",
    ]
    detail = {
      state = ["FAILED", "ABORTED", "EXPIRED"]
    }
  })

  tags = var.tags
}

resource "aws_cloudwatch_event_target" "job_failures" {
  count = var.alert_topic_arn != null ? 1 : 0

  rule = aws_cloudwatch_event_rule.job_failures[0].name
  arn  = var.alert_topic_arn
}
