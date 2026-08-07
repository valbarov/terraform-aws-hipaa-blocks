resource "aws_backup_vault" "this" {
  name        = "${var.name_prefix}-vault"
  kms_key_arn = var.kms_key_arn

  tags = merge(var.tags, { Name = "${var.name_prefix}-vault" })
}

# Governance-mode lock: recovery points become undeletable until retention
# expires — the backup you need after ransomware is the one the attacker
# (or a compromised admin credential) couldn't delete.
resource "aws_backup_vault_lock_configuration" "this" {
  count = var.enable_vault_lock ? 1 : 0

  backup_vault_name  = aws_backup_vault.this.name
  min_retention_days = 7
}

data "aws_iam_policy_document" "backup_assume" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["backup.amazonaws.com"]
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
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSBackupServiceRolePolicyForBackup"
}

resource "aws_iam_role_policy_attachment" "restore" {
  role       = aws_iam_role.backup.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSBackupServiceRolePolicyForRestores"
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
