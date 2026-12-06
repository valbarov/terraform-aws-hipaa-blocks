data "aws_partition" "current" {}
data "aws_caller_identity" "current" {}
data "aws_region" "current" {}

locals {
  partition  = data.aws_partition.current.partition
  account_id = data.aws_caller_identity.current.account_id
  region     = data.aws_region.current.region

  replication_group_id = "${var.name_prefix}-cache"
  # IAM authentication requires user_id == user_name.
  app_user_id = "${var.name_prefix}-app"
}

resource "aws_elasticache_subnet_group" "this" {
  name       = "${var.name_prefix}-cache"
  subnet_ids = var.data_subnet_ids

  tags = merge(var.tags, { Name = "${var.name_prefix}-cache" })
}

resource "aws_security_group" "this" {
  name        = "${var.name_prefix}-cache"
  description = "Valkey access for ${var.name_prefix} - identity-attached client SGs only"
  vpc_id      = var.vpc_id

  tags = merge(var.tags, { Name = "${var.name_prefix}-cache" })
}

resource "aws_vpc_security_group_ingress_rule" "clients" {
  count = length(var.allowed_security_group_ids)

  security_group_id            = aws_security_group.this.id
  description                  = "Valkey from approved client SG"
  from_port                    = 6379
  to_port                      = 6379
  ip_protocol                  = "tcp"
  referenced_security_group_id = var.allowed_security_group_ids[count.index]

  tags = merge(var.tags, { Name = "${var.name_prefix}-cache" })
}

# No egress rules: the cache initiates nothing.

# ---------------------------------------------------------------------------
# 164.312(d): clients authenticate with short-lived IAM tokens, not a shared
# AUTH password. A password would have to be passed to Terraform and would sit
# in state; an IAM user has no password at all, and access is revocable per
# role. A Valkey user group needs no "default" user, so there is no
# passwordless fallback identity to disable.
# ---------------------------------------------------------------------------

resource "aws_elasticache_user" "app" {
  user_id       = local.app_user_id
  user_name     = local.app_user_id
  engine        = "valkey"
  access_string = var.app_user_access_string

  authentication_mode {
    type = "iam"
  }

  tags = var.tags
}

resource "aws_elasticache_user_group" "this" {
  user_group_id = "${var.name_prefix}-cache"
  engine        = "valkey"
  user_ids      = [aws_elasticache_user.app.user_id]

  tags = var.tags
}

# Both log streams land in CMK-encrypted groups created here, so retention and
# encryption apply from the first line (same reasoning as rds-postgres).
resource "aws_cloudwatch_log_group" "slow" {
  name              = "/aws/elasticache/${local.replication_group_id}/slow-log"
  retention_in_days = var.log_retention_days
  kms_key_id        = var.logs_kms_key_arn

  tags = var.tags
}

resource "aws_cloudwatch_log_group" "engine" {
  name              = "/aws/elasticache/${local.replication_group_id}/engine-log"
  retention_in_days = var.log_retention_days
  kms_key_id        = var.logs_kms_key_arn

  tags = var.tags
}

resource "aws_elasticache_replication_group" "this" {
  #checkov:skip=CKV2_AWS_50: automatic failover and Multi-AZ are on whenever the group has a replica (num_cache_clusters > 1, default 2, pinned by the invariant tests); checkov cannot evaluate the expression. A single-node dev cache cannot fail over by definition
  #checkov:skip=CKV_AWS_31: the AUTH token check predates RBAC; this group authenticates every client through an IAM-auth user group (user_group_ids), which is stronger than a shared token and keeps any credential out of state
  replication_group_id = local.replication_group_id
  description          = "Valkey cache for ${var.name_prefix}"

  engine         = "valkey"
  engine_version = var.engine_version
  node_type      = var.node_type
  port           = 6379

  num_cache_clusters         = var.num_cache_clusters
  automatic_failover_enabled = var.num_cache_clusters > 1
  multi_az_enabled           = var.num_cache_clusters > 1

  subnet_group_name  = aws_elasticache_subnet_group.this.name
  security_group_ids = [aws_security_group.this.id]

  # None of the next four lines is a variable:
  at_rest_encryption_enabled = true            # 164.312(a)(2)(iv)
  kms_key_id                 = var.kms_key_arn # the caller's CMK, also for snapshots
  transit_encryption_enabled = true            # 164.312(e)(1); IAM auth also requires it
  transit_encryption_mode    = "required"      # no plaintext fallback during migration
  user_group_ids             = [aws_elasticache_user_group.this.user_group_id]

  auto_minor_version_upgrade = true # not a variable: unpatched engines are 164.308(a)(5) findings

  snapshot_retention_limit = var.snapshot_retention_days
  snapshot_window          = "03:00-04:00"
  maintenance_window       = var.maintenance_window

  log_delivery_configuration {
    destination      = aws_cloudwatch_log_group.slow.name
    destination_type = "cloudwatch-logs"
    log_format       = "json"
    log_type         = "slow-log"
  }

  log_delivery_configuration {
    destination      = aws_cloudwatch_log_group.engine.name
    destination_type = "cloudwatch-logs"
    log_format       = "json"
    log_type         = "engine-log"
  }

  tags = merge(var.tags, { Name = local.replication_group_id })
}

# The grant the application needs to connect, rendered for the root module to
# attach (flat wiring: this block does not know the client's role). IAM auth
# checks elasticache:Connect on both the replication group and the user.
locals {
  connect_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "ConnectAsAppUser"
        Effect = "Allow"
        Action = ["elasticache:Connect"]
        Resource = [
          aws_elasticache_replication_group.this.arn,
          "arn:${local.partition}:elasticache:${local.region}:${local.account_id}:user:${local.app_user_id}",
        ]
      },
    ]
  })
}
