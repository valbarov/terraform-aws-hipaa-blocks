terraform {
  required_version = ">= 1.9"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}

provider "aws" {
  region = var.region
}

# Shape C from docs/common-shapes.md: document intake.
#
#   your API (presigned PUT) -> s3-phi-bucket "intake" -> lambda-app processor
#                                                          -> dynamodb (metadata)
#
# The processor runs in a VPC with no NAT gateway at all: what it calls (S3,
# DynamoDB) is reached through the network block's gateway endpoints, so the
# function has no path to the internet.
#
# In-repo examples use relative sources so they validate offline; in your
# copy, pin instead:
#   source = "valbarov/hipaa-blocks/aws//modules/kms"
#   version = "0.5.0"

locals {
  upload_prefix = "uploads/"
}

module "kms" {
  source = "../../modules/kms"

  name_prefix = var.name_prefix
  tags        = var.tags
}

module "network" {
  source = "../../modules/network"

  name_prefix           = var.name_prefix
  vpc_cidr              = var.vpc_cidr
  az_count              = 2
  flow_logs_kms_key_arn = module.kms.key_arns["logs"]

  # Endpoint-served only, the strongest posture. The processor talks to S3
  # and DynamoDB, both reached through free gateway endpoints; Lambda ships
  # its logs and pulls its image outside the VPC, and S3 calls KMS on the
  # function's behalf. Add "secretsmanager" or "kms" here if your processor
  # calls those APIs itself.
  enable_nat_gateway       = false
  enable_dynamodb_endpoint = true
  interface_endpoints      = []

  tags = var.tags
}

module "intake" {
  source = "../../modules/s3-phi-bucket"

  name_prefix    = var.name_prefix
  bucket_purpose = "intake"
  kms_key_arn    = module.kms.key_arns["data"]

  test_mode = var.test_mode

  tags = var.tags
}

module "documents" {
  source = "../../modules/dynamodb"

  name_prefix   = var.name_prefix
  table_purpose = "documents"
  kms_key_arn   = module.kms.key_arns["data"]

  hash_key = { name = "document_id", type = "S" }

  test_mode = var.test_mode

  tags = var.tags
}

module "processor" {
  source = "../../modules/lambda-app"

  name_prefix        = var.name_prefix
  function_purpose   = "intake"
  description        = "Processes uploaded documents and records their metadata"
  vpc_id             = module.network.vpc_id
  private_subnet_ids = module.network.private_subnet_ids
  image_uri          = var.processor_image
  timeout            = 120
  memory_size        = 1024

  environment = {
    DOCUMENTS_TABLE = module.documents.table_name
  }

  kms_key_arn      = module.kms.key_arns["data"]
  logs_kms_key_arn = module.kms.key_arns["logs"]

  tags = var.tags
}

module "backup" {
  source = "../../modules/backup"

  name_prefix = var.name_prefix
  kms_key_arn = module.kms.key_arns["backup"]

  # Point this at the account-baseline stack's observability topic (see the
  # full-stack example for the remote-state form).

  test_mode = var.test_mode

  tags = var.tags
}

# ---------------------------------------------------------------------------
# Event wiring: a new object under uploads/ invokes the processor. S3 invokes
# asynchronously, so a failed run lands in the processor's encrypted DLQ
# instead of disappearing.
# ---------------------------------------------------------------------------

data "aws_caller_identity" "current" {}

resource "aws_lambda_permission" "intake" {
  statement_id   = "AllowIntakeBucket"
  action         = "lambda:InvokeFunction"
  function_name  = module.processor.function_name
  principal      = "s3.amazonaws.com"
  source_arn     = module.intake.bucket_arn
  source_account = data.aws_caller_identity.current.account_id
}

resource "aws_s3_bucket_notification" "intake" {
  bucket = module.intake.bucket_id

  lambda_function {
    lambda_function_arn = module.processor.function_arn
    events              = ["s3:ObjectCreated:*"]
    filter_prefix       = local.upload_prefix
  }

  depends_on = [aws_lambda_permission.intake]
}

# ---------------------------------------------------------------------------
# The grants the blocks won't write for you, both scoped to the minimum
# (164.312(a)(1)).
# ---------------------------------------------------------------------------

# The processor reads uploads and records metadata. It already holds use of
# the data key (lambda-app: environment variables and DLQ share it), which is
# also what decrypts the objects.
data "aws_iam_policy_document" "processor" {
  statement {
    sid       = "ReadUploads"
    actions   = ["s3:GetObject"]
    resources = ["${module.intake.bucket_arn}/${local.upload_prefix}*"]
  }

  statement {
    sid = "RecordMetadata"
    actions = [
      "dynamodb:GetItem",
      "dynamodb:PutItem",
      "dynamodb:UpdateItem",
    ]
    resources = [module.documents.table_arn]
  }
}

resource "aws_iam_role_policy" "processor" {
  name   = "intake-processing"
  role   = module.processor.role_name
  policy = data.aws_iam_policy_document.processor.json
}

# Whatever issues presigned upload URLs (your API's task role) needs exactly
# this: write under uploads/ and encrypt with the data key. Rendered as an
# output so the API stack can attach it to its own role.
data "aws_iam_policy_document" "uploader" {
  statement {
    sid       = "WriteUploads"
    actions   = ["s3:PutObject"]
    resources = ["${module.intake.bucket_arn}/${local.upload_prefix}*"]
  }

  statement {
    sid       = "EncryptUploads"
    actions   = ["kms:GenerateDataKey"]
    resources = [module.kms.key_arns["data"]]
  }
}
