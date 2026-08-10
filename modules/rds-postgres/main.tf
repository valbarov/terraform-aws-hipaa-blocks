data "aws_partition" "current" {}
data "aws_caller_identity" "current" {}

locals {
  engine_major = split(".", var.engine_version)[0]
  partition    = data.aws_partition.current.partition
  account_id   = data.aws_caller_identity.current.account_id
}

resource "aws_db_subnet_group" "this" {
  name       = "${var.name_prefix}-db"
  subnet_ids = var.data_subnet_ids

  tags = merge(var.tags, { Name = "${var.name_prefix}-db" })
}

resource "aws_security_group" "this" {
  name        = "${var.name_prefix}-db"
  description = "PostgreSQL access for ${var.name_prefix} - identity-attached client SGs only"
  vpc_id      = var.vpc_id

  tags = merge(var.tags, { Name = "${var.name_prefix}-db" })
}

resource "aws_vpc_security_group_ingress_rule" "clients" {
  count = length(var.allowed_security_group_ids)

  security_group_id            = aws_security_group.this.id
  description                  = "PostgreSQL from approved client SG"
  from_port                    = 5432
  to_port                      = 5432
  ip_protocol                  = "tcp"
  referenced_security_group_id = var.allowed_security_group_ids[count.index]

  tags = merge(var.tags, { Name = "${var.name_prefix}-db" })
}

# No egress rules: the database initiates nothing. Statefulness covers replies.

resource "aws_db_parameter_group" "this" {
  name   = "${var.name_prefix}-pg${local.engine_major}"
  family = "postgres${local.engine_major}"

  # 164.312(e)(1): plaintext connections are rejected at the engine, so transmission
  # security does not depend on every client remembering sslmode=require.
  parameter {
    name  = "rds.force_ssl"
    value = "1"
  }

  # 164.312(b): connection-level audit trail in the exported logs.
  parameter {
    name  = "log_connections"
    value = "1"
  }

  parameter {
    name  = "log_disconnections"
    value = "1"
  }

  tags = var.tags
}

# aws:SourceAccount scopes the trust to RDS enhanced monitoring acting on this
# account's behalf — the same confused-deputy guard used elsewhere in this repo.
data "aws_iam_policy_document" "monitoring_assume" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["monitoring.rds.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [local.account_id]
    }
  }
}

resource "aws_iam_role" "monitoring" {
  name               = "${var.name_prefix}-db-monitoring"
  assume_role_policy = data.aws_iam_policy_document.monitoring_assume.json

  tags = var.tags
}

resource "aws_iam_role_policy_attachment" "monitoring" {
  role       = aws_iam_role.monitoring.name
  policy_arn = "arn:${local.partition}:iam::aws:policy/service-role/AmazonRDSEnhancedMonitoringRole"
}

# Both exported log groups are created ahead of the instance so retention and
# encryption apply from the first log line, not from a later adoption. Every
# stream named in enabled_cloudwatch_logs_exports below needs a group here:
# any that RDS has to create for itself lands with AWS-owned encryption and
# "Never expire" retention, i.e. outside the CMK boundary 164.312(a)(2)(iv)
# draws and outside the retention convention.
resource "aws_cloudwatch_log_group" "postgresql" {
  name              = "/aws/rds/instance/${var.name_prefix}-db/postgresql"
  retention_in_days = var.log_retention_days
  kms_key_id        = var.logs_kms_key_arn

  tags = var.tags
}

resource "aws_cloudwatch_log_group" "upgrade" {
  name              = "/aws/rds/instance/${var.name_prefix}-db/upgrade"
  retention_in_days = var.log_retention_days
  kms_key_id        = var.logs_kms_key_arn

  tags = var.tags
}

resource "aws_db_instance" "this" {
  #checkov:skip=CKV_AWS_161: IAM DB auth is an opt-in variable; the baseline is a managed rotated secret plus forced TLS, and IAM auth requires app-side token support
  #checkov:skip=CKV_AWS_293: deletion protection IS on — checkov cannot evaluate !var.test_mode. It is false only under the ADR-0005 test-mode flag (default false, pinned by the invariant tests)
  identifier = "${var.name_prefix}-db"

  engine         = "postgres"
  engine_version = var.engine_version
  instance_class = var.instance_class

  db_name  = var.db_name
  username = var.master_username

  # 164.312(d): the master credential is machine-generated, CMK-encrypted, rotated by
  # RDS, and never present in state, code, or tfvars.
  manage_master_user_password   = true
  master_user_secret_kms_key_id = var.kms_key_arn

  allocated_storage     = var.allocated_storage
  max_allocated_storage = var.max_allocated_storage
  storage_type          = "gp3"
  storage_encrypted     = true # not a variable: 164.312(a)(2)(iv)
  kms_key_id            = var.kms_key_arn

  db_subnet_group_name   = aws_db_subnet_group.this.name
  vpc_security_group_ids = [aws_security_group.this.id]
  publicly_accessible    = false # not a variable: no public path to PHI, ever
  multi_az               = var.multi_az

  parameter_group_name = aws_db_parameter_group.this.name

  backup_retention_period = var.backup_retention_period

  # The next three lines are 164.312(c)(1): deleting PHI takes two deliberate
  # steps and always leaves a recovery path. They are not individual variables
  # (ADR-0002); test_mode is the single sanctioned exception (ADR-0005) and
  # inverts all three at once, loudly.
  delete_automated_backups  = var.test_mode
  deletion_protection       = !var.test_mode
  skip_final_snapshot       = var.test_mode
  final_snapshot_identifier = "${var.name_prefix}-db-final"
  copy_tags_to_snapshot     = true

  enabled_cloudwatch_logs_exports = ["postgresql", "upgrade"]

  performance_insights_enabled          = true
  performance_insights_kms_key_id       = var.kms_key_arn
  performance_insights_retention_period = 7

  monitoring_interval = 60
  monitoring_role_arn = aws_iam_role.monitoring.arn

  iam_database_authentication_enabled = var.iam_database_authentication
  auto_minor_version_upgrade          = true # not a variable: unpatched engines are 164.308(a)(5) findings

  tags = merge(var.tags, {
    Name   = "${var.name_prefix}-db"
    backup = "true" # picked up by the backup block's tag-based selection
  })

  depends_on = [
    aws_cloudwatch_log_group.postgresql,
    aws_cloudwatch_log_group.upgrade,
  ]
}
