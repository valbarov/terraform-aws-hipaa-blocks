locals {
  function_name = "${var.name_prefix}-${var.function_purpose}"
  is_image      = var.image_uri != null
}

# Pre-created so encryption and retention apply from the first invocation:
# a group Lambda creates for itself has AWS-owned encryption and never expires
# (same reasoning as the rds-postgres and ecs-app log groups).
resource "aws_cloudwatch_log_group" "this" {
  name              = "/aws/lambda/${local.function_name}"
  retention_in_days = var.log_retention_days
  kms_key_id        = var.logs_kms_key_arn

  tags = var.tags
}

# ---------------------------------------------------------------------------
# Dead-letter queue. Failed asynchronous invocations carry their event payload,
# and PHI stuck in a DLQ is still PHI: it gets the data CMK, a TLS-only queue
# policy, and the longest retention SQS allows so a failure can be replayed.
# ---------------------------------------------------------------------------

resource "aws_sqs_queue" "dlq" {
  name                              = "${local.function_name}-dlq"
  kms_master_key_id                 = var.kms_key_arn
  kms_data_key_reuse_period_seconds = 300
  message_retention_seconds         = 1209600 # 14 days, the SQS maximum

  tags = merge(var.tags, { Name = "${local.function_name}-dlq" })
}

data "aws_iam_policy_document" "dlq" {
  statement {
    sid       = "DenyInsecureTransport"
    effect    = "Deny"
    actions   = ["sqs:*"]
    resources = [aws_sqs_queue.dlq.arn]

    principals {
      type        = "AWS"
      identifiers = ["*"]
    }

    condition {
      test     = "Bool"
      variable = "aws:SecureTransport"
      values   = ["false"]
    }
  }
}

resource "aws_sqs_queue_policy" "dlq" {
  queue_url = aws_sqs_queue.dlq.id
  policy    = data.aws_iam_policy_document.dlq.json
}

# ---------------------------------------------------------------------------
# Execution role. No aws:SourceAccount condition on the trust, unlike the
# ecs-app and backup roles: Lambda does not document the key for execution-role
# trust, and users report it breaking VPC configuration updates. The guard here
# is iam:PassRole — only a principal in this account allowed to pass the role
# can attach it to a function.
# ---------------------------------------------------------------------------

data "aws_iam_policy_document" "assume" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["lambda.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "this" {
  name               = "${local.function_name}-function"
  assume_role_policy = data.aws_iam_policy_document.assume.json

  tags = var.tags
}

# Rendered with jsonencode rather than an aws_iam_policy_document data source:
# the data source would be deferred to apply (it reads the ARNs of the log
# group and queue created in the same plan), and the invariant tests could not
# inspect it.
locals {
  read_secrets    = length(var.secret_arns) > 0
  separate_secret = local.read_secrets && var.secrets_kms_key_arn != null && var.secrets_kms_key_arn != var.kms_key_arn

  execution_policy = jsonencode({
    Version = "2012-10-17"
    Statement = concat(
      [
        {
          Sid      = "ShipLogs"
          Effect   = "Allow"
          Action   = ["logs:CreateLogStream", "logs:PutLogEvents"]
          Resource = "${aws_cloudwatch_log_group.this.arn}:*"
        },
        # Lambda's VPC attachment manages ENIs; AWS does not scope these actions
        # to resources (its own AWSLambdaVPCAccessExecutionRole uses "*"), and
        # none of them reaches data.
        {
          Sid    = "VpcNetworkInterfaces"
          Effect = "Allow"
          Action = [
            "ec2:AssignPrivateIpAddresses",
            "ec2:CreateNetworkInterface",
            "ec2:DeleteNetworkInterface",
            "ec2:DescribeNetworkInterfaces",
            "ec2:DescribeSubnets",
            "ec2:UnassignPrivateIpAddresses",
          ]
          Resource = "*"
        },
        {
          Sid      = "DeadLetter"
          Effect   = "Allow"
          Action   = ["sqs:SendMessage"]
          Resource = aws_sqs_queue.dlq.arn
        },
        # Environment variables and the DLQ are both under the data CMK.
        {
          Sid      = "DataKeyUse"
          Effect   = "Allow"
          Action   = ["kms:Decrypt", "kms:GenerateDataKey"]
          Resource = var.kms_key_arn
        },
      ],
      local.read_secrets ? [{
        Sid      = "ReadSecrets"
        Effect   = "Allow"
        Action   = ["secretsmanager:GetSecretValue"]
        Resource = var.secret_arns
      }] : [],
      local.separate_secret ? [{
        Sid      = "DecryptSecrets"
        Effect   = "Allow"
        Action   = ["kms:Decrypt"]
        Resource = var.secrets_kms_key_arn
      }] : [],
    )
  })
}

resource "aws_iam_role_policy" "execution" {
  #checkov:skip=CKV_AWS_290: the only "*" is the ENI statement Lambda needs for VPC placement (not resource-scoped by AWS); every data-plane statement names its resource
  #checkov:skip=CKV_AWS_355: same — "*" is limited to the ENI actions
  name   = "execution"
  role   = aws_iam_role.this.id
  policy = local.execution_policy
}

# ---------------------------------------------------------------------------
# Network placement. The function always runs inside the VPC's private tier:
# that is the only way it reaches the data tier, and it puts its traffic under
# the VPC's flow logs and endpoint policies.
# ---------------------------------------------------------------------------

resource "aws_security_group" "this" {
  #checkov:skip=CKV_AWS_382: function egress needs (AWS APIs, third-party APIs) are unknowable here; the network block's tier routing and endpoints constrain the actual paths, and the function can run NAT-less
  name        = local.function_name
  description = "Lambda function ${local.function_name} - no inbound, egress through the private tier"
  vpc_id      = var.vpc_id

  # Explicitly empty: nothing calls into a Lambda function over the network,
  # and an inbound rule added by hand is removed on the next apply.
  ingress = []

  egress {
    description = "Outbound (endpoints, NAT, data tier)"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = merge(var.tags, { Name = local.function_name })
}

resource "aws_lambda_function" "this" {
  #checkov:skip=CKV_AWS_50: X-Ray tracing is an observability choice, not a safeguard; trace segments can carry request metadata, so turning it on is left to a deliberate decision in the root module
  #checkov:skip=CKV_AWS_272: code signing is supported (code_signing_config_arn) but needs a signing profile this block cannot assume exists
  #checkov:skip=CKV_AWS_115: reserved concurrency is supported (reserved_concurrent_executions); a default cap would throttle real workloads unpredictably
  function_name = local.function_name
  description   = var.description
  role          = aws_iam_role.this.arn

  package_type = local.is_image ? "Image" : "Zip"
  image_uri    = var.image_uri
  s3_bucket    = var.s3_bucket
  s3_key       = var.s3_key
  filename     = var.filename
  handler      = local.is_image ? null : var.handler
  runtime      = local.is_image ? null : var.runtime

  source_code_hash = var.source_code_hash

  architectures                  = [var.architecture]
  memory_size                    = var.memory_size
  timeout                        = var.timeout
  reserved_concurrent_executions = var.reserved_concurrent_executions
  code_signing_config_arn        = var.code_signing_config_arn

  # 164.312(a)(2)(iv): environment variables are encrypted with the caller's
  # CMK, not Lambda's AWS-managed key. Not a variable.
  kms_key_arn = var.kms_key_arn

  dynamic "environment" {
    for_each = length(var.environment) > 0 ? [1] : []

    content {
      variables = var.environment
    }
  }

  vpc_config {
    subnet_ids         = var.private_subnet_ids
    security_group_ids = [aws_security_group.this.id]
  }

  dead_letter_config {
    target_arn = aws_sqs_queue.dlq.arn
  }

  logging_config {
    log_format = "JSON"
    log_group  = aws_cloudwatch_log_group.this.name
  }

  tags = merge(var.tags, { Name = local.function_name })

  depends_on = [
    aws_cloudwatch_log_group.this,
    aws_iam_role_policy.execution,
  ]
}
