data "aws_region" "current" {}
data "aws_caller_identity" "current" {}

locals {
  account_id = data.aws_caller_identity.current.account_id
}

resource "aws_ecs_cluster" "this" {
  name = "${var.name_prefix}-cluster"

  setting {
    name  = "containerInsights"
    value = "enabled"
  }

  # An interactive shell into a PHI-handling container is an access event, so it
  # is recorded like one: session I/O to a CMK-encrypted log group, and the
  # session channel itself encrypted under the same key. AWS's default for
  # ECS Exec is logging = "DEFAULT" with no channel encryption, which leaves
  # 164.312(b) with only the ExecuteCommand API call in CloudTrail and no record
  # of what the operator actually did once inside.
  dynamic "configuration" {
    for_each = var.enable_execute_command ? [1] : []

    content {
      execute_command_configuration {
        kms_key_id = var.logs_kms_key_arn
        logging    = "OVERRIDE"

        log_configuration {
          cloud_watch_encryption_enabled = true
          cloud_watch_log_group_name     = aws_cloudwatch_log_group.exec[0].name
        }
      }
    }
  }

  tags = merge(var.tags, { Name = "${var.name_prefix}-cluster" })

  depends_on = [aws_cloudwatch_log_group.container_insights]
}

# Container Insights (enabled on the cluster above) writes performance events
# to a log group it otherwise creates for itself — with AWS-owned encryption
# and its own retention, outside the CMK boundary 164.312(a)(2)(iv) draws, and
# left behind by destroy because it never enters state. Pre-created for the
# same reason as the rds-postgres block's exported log groups: encryption,
# retention, and lifecycle stay Terraform-owned. The name is AWS's fixed
# convention for the feature and must track the cluster name above.
resource "aws_cloudwatch_log_group" "container_insights" {
  name              = "/aws/ecs/containerinsights/${var.name_prefix}-cluster/performance"
  retention_in_days = var.log_retention_days
  kms_key_id        = var.logs_kms_key_arn

  tags = var.tags
}

resource "aws_cloudwatch_log_group" "app" {
  name              = "/ecs/${var.name_prefix}/app"
  retention_in_days = var.log_retention_days
  kms_key_id        = var.logs_kms_key_arn

  tags = var.tags
}

resource "aws_cloudwatch_log_group" "exec" {
  count = var.enable_execute_command ? 1 : 0

  name              = "/ecs/${var.name_prefix}/exec"
  retention_in_days = var.log_retention_days
  kms_key_id        = var.logs_kms_key_arn

  tags = var.tags
}

# ---------------------------------------------------------------------------
# Two roles on purpose (164.312(a)(2)(i) unique identification):
# the EXECUTION role is ECS-the-service pulling images and injecting secrets;
# the TASK role is your application. The app can never read its own injected
# secrets from Secrets Manager, and ECS never holds app permissions.
# ---------------------------------------------------------------------------

# aws:SourceAccount scopes the trust to ECS acting on this account's behalf.
# Without it the role is assumable by the ECS service principal on behalf of
# any account that can name the role ARN — the confused-deputy shape the
# flow-logs and Config roles already guard against elsewhere in this repo.
data "aws_iam_policy_document" "tasks_assume" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["ecs-tasks.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [local.account_id]
    }
  }
}

resource "aws_iam_role" "execution" {
  name               = "${var.name_prefix}-app-execution"
  assume_role_policy = data.aws_iam_policy_document.tasks_assume.json

  tags = var.tags
}

data "aws_iam_policy_document" "execution" {
  #checkov:skip=CKV_AWS_356: ECR pull actions scope poorly across accounts and GetAuthorizationToken is account-wide by API design; logs/secrets statements below are tightly scoped
  statement {
    sid = "PullImage"
    actions = [
      "ecr:BatchCheckLayerAvailability",
      "ecr:BatchGetImage",
      "ecr:GetDownloadUrlForLayer",
    ]
    # ECR pull actions scope poorly to a single image URI across accounts;
    # GetAuthorizationToken below is account-wide by API design.
    resources = ["*"]
  }

  statement {
    sid       = "EcrAuth"
    actions   = ["ecr:GetAuthorizationToken"]
    resources = ["*"]
  }

  statement {
    sid = "ShipLogs"
    actions = [
      "logs:CreateLogStream",
      "logs:PutLogEvents",
    ]
    resources = ["${aws_cloudwatch_log_group.app.arn}:*"]
  }

  dynamic "statement" {
    for_each = length(var.secrets) > 0 ? [1] : []

    content {
      sid       = "InjectSecrets"
      actions   = ["secretsmanager:GetSecretValue"]
      resources = values(var.secrets)
    }
  }

  dynamic "statement" {
    for_each = length(var.secrets) > 0 && var.secrets_kms_key_arn != null ? [1] : []

    content {
      sid       = "DecryptSecrets"
      actions   = ["kms:Decrypt"]
      resources = [var.secrets_kms_key_arn]
    }
  }
}

resource "aws_iam_role_policy" "execution" {
  name   = "execution"
  role   = aws_iam_role.execution.id
  policy = data.aws_iam_policy_document.execution.json
}

# The task role starts with NO permissions. Attach your application's policies
# to task_role_name in your root module — least privilege means this module
# cannot guess what your app needs.
resource "aws_iam_role" "task" {
  name               = "${var.name_prefix}-app-task"
  assume_role_policy = data.aws_iam_policy_document.tasks_assume.json

  tags = var.tags
}

# ECS Exec runs over SSM messaging channels opened by the TASK role, and the
# session is encrypted with the logs CMK (cluster configuration above). Without
# both grants the feature fails at connect time rather than degrading to an
# unlogged session — but the flag alone would otherwise look enabled and never
# work. Attached only when the feature is on, so the task role stays empty by
# default and least privilege survives.
data "aws_iam_policy_document" "task_exec" {
  #checkov:skip=CKV_AWS_356: SSM session channels are ephemeral and not addressable as ARNs; AWS's documented ECS Exec policy uses "*" here. The KMS statement below is key-scoped.
  count = var.enable_execute_command ? 1 : 0

  statement {
    sid = "SsmSessionChannel"
    actions = [
      "ssmmessages:CreateControlChannel",
      "ssmmessages:CreateDataChannel",
      "ssmmessages:OpenControlChannel",
      "ssmmessages:OpenDataChannel",
    ]
    resources = ["*"]
  }

  statement {
    sid = "SessionKeyUse"
    actions = [
      "kms:Decrypt",
      "kms:GenerateDataKey",
    ]
    resources = [var.logs_kms_key_arn]
  }
}

resource "aws_iam_role_policy" "task_exec" {
  count = var.enable_execute_command ? 1 : 0

  name   = "execute-command"
  role   = aws_iam_role.task.id
  policy = data.aws_iam_policy_document.task_exec[0].json
}

# ---------------------------------------------------------------------------
# Task definition and service
# ---------------------------------------------------------------------------

resource "aws_ecs_task_definition" "this" {
  family                   = "${var.name_prefix}-app"
  requires_compatibilities = ["FARGATE"]
  network_mode             = "awsvpc"
  cpu                      = var.cpu
  memory                   = var.memory
  execution_role_arn       = aws_iam_role.execution.arn
  task_role_arn            = aws_iam_role.task.arn

  runtime_platform {
    operating_system_family = "LINUX"
    cpu_architecture        = "X86_64"
  }

  container_definitions = jsonencode([
    {
      name      = "app"
      image     = var.container_image
      essential = true

      portMappings = [
        {
          containerPort = var.container_port
          protocol      = "tcp"
        }
      ]

      environment = [
        for name, value in var.environment : { name = name, value = value }
      ]

      secrets = [
        for name, arn in var.secrets : { name = name, valueFrom = arn }
      ]

      readonlyRootFilesystem = var.read_only_root_filesystem

      logConfiguration = {
        logDriver = "awslogs"
        options = {
          "awslogs-group"         = aws_cloudwatch_log_group.app.name
          "awslogs-region"        = data.aws_region.current.region
          "awslogs-stream-prefix" = "app"
        }
      }
    }
  ])

  tags = var.tags
}

resource "aws_security_group" "service" {
  #checkov:skip=CKV_AWS_382: app egress needs (third-party APIs, package mirrors) are unknowable here; the network block's tier routing and endpoints constrain the actual paths, and workers can run NAT-less
  name        = "${var.name_prefix}-app"
  description = "Service SG for ${var.name_prefix} - inbound only from the designated edge SG, if any"
  vpc_id      = var.vpc_id

  egress {
    description = "Outbound (endpoints, NAT, database)"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = merge(var.tags, { Name = "${var.name_prefix}-app" })
}

# The rule count comes from the length of a list, which Terraform knows at
# plan time even when the security group IDs inside it are not yet created.
# A "!= null" test on a single ID is unknown until apply when that SG is
# created in the same run (the alb block's, in every example), and count
# refuses unknown values.
locals {
  ingress_security_group_ids = concat(
    var.ingress_security_group_ids,
    var.ingress_security_group_id != null ? [var.ingress_security_group_id] : [],
  )
}

resource "aws_vpc_security_group_ingress_rule" "edge" {
  count = length(local.ingress_security_group_ids)

  security_group_id            = aws_security_group.service.id
  description                  = "App port from the edge SG"
  from_port                    = var.container_port
  to_port                      = var.container_port
  ip_protocol                  = "tcp"
  referenced_security_group_id = local.ingress_security_group_ids[count.index]

  tags = merge(var.tags, { Name = "${var.name_prefix}-app" })
}

resource "aws_ecs_service" "this" {
  name            = "${var.name_prefix}-app"
  cluster         = aws_ecs_cluster.this.id
  task_definition = aws_ecs_task_definition.this.arn
  desired_count   = var.desired_count
  launch_type     = "FARGATE"

  enable_execute_command = var.enable_execute_command

  network_configuration {
    subnets          = var.private_subnet_ids
    security_groups  = [aws_security_group.service.id]
    assign_public_ip = false # not a variable: tasks live behind the edge, never on it
  }

  dynamic "load_balancer" {
    for_each = var.target_group_arn != null ? [1] : []

    content {
      target_group_arn = var.target_group_arn
      container_name   = "app"
      container_port   = var.container_port
    }
  }

  health_check_grace_period_seconds = var.target_group_arn != null ? 60 : null

  deployment_circuit_breaker {
    enable   = true
    rollback = true # a bad deploy self-reverts instead of taking PHI access down
  }

  tags = var.tags
}
