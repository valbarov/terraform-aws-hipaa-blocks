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

# minimal-api-db plus PHI object storage and WAF: Shapes A + C combined
# (API, database, document intake). Also demonstrates the one thing the
# blocks refuse to do for you — granting the app access to its bucket.
#
# In-repo examples use relative sources so they validate offline; in your
# copy, pin instead:
#   source = "github.com/valbarov/terraform-aws-hipaa-blocks//modules/kms?ref=v0.3.0"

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

  tags = var.tags
}

module "alb" {
  source = "../../modules/alb"

  name_prefix       = var.name_prefix
  vpc_id            = module.network.vpc_id
  vpc_cidr          = module.network.vpc_cidr
  public_subnet_ids = module.network.public_subnet_ids
  certificate_arn   = var.certificate_arn
  target_port       = var.container_port

  enable_waf           = true # internet-facing PHI API: managed WAF rules on
  waf_logs_kms_key_arn = module.kms.key_arns["logs"]

  test_mode = var.test_mode

  tags = var.tags
}

module "app" {
  source = "../../modules/ecs-app"

  name_prefix        = var.name_prefix
  vpc_id             = module.network.vpc_id
  private_subnet_ids = module.network.private_subnet_ids
  container_image    = var.container_image
  container_port     = var.container_port

  target_group_arn          = module.alb.target_group_arn
  ingress_security_group_id = module.alb.alb_security_group_id

  secrets = {
    DATABASE_SECRET = module.db.master_user_secret_arn
  }
  secrets_kms_key_arn = module.kms.key_arns["data"]

  environment = {
    DATABASE_HOST    = module.db.address
    DATABASE_PORT    = tostring(module.db.port)
    DATABASE_NAME    = module.db.db_name
    DOCUMENTS_BUCKET = module.documents.bucket_id
  }

  logs_kms_key_arn = module.kms.key_arns["logs"]

  tags = var.tags
}

module "db" {
  source = "../../modules/rds-postgres"

  name_prefix                = var.name_prefix
  vpc_id                     = module.network.vpc_id
  data_subnet_ids            = module.network.data_subnet_ids
  allowed_security_group_ids = [module.app.service_security_group_id]
  kms_key_arn                = module.kms.key_arns["data"]
  logs_kms_key_arn           = module.kms.key_arns["logs"]

  test_mode = var.test_mode

  tags = var.tags
}

module "documents" {
  source = "../../modules/s3-phi-bucket"

  name_prefix    = var.name_prefix
  bucket_purpose = "documents"
  kms_key_arn    = module.kms.key_arns["data"]

  test_mode = var.test_mode

  tags = var.tags
}

module "backup" {
  source = "../../modules/backup"

  name_prefix = var.name_prefix
  kms_key_arn = module.kms.key_arns["backup"]

  # Point this at the account-baseline stack's observability topic so failed
  # backup jobs page someone. The topic lives in that stack (deployed once per
  # account), so pass its ARN in as a variable or read it from remote state:
  #   alert_topic_arn = data.terraform_remote_state.account.outputs.sns_topic_arn
  # Left unset here only because the examples deploy independently.

  test_mode = var.test_mode

  tags = var.tags
}

# ---------------------------------------------------------------------------
# The grant the blocks won't write for you: this stack's app may read and
# write its documents bucket — scoped to exactly that, plus the key use the
# objects require. Minimum necessary (164.312(a)(1)) is a root-module
# decision, made visibly here.
# ---------------------------------------------------------------------------

data "aws_iam_policy_document" "app_documents" {
  statement {
    sid = "DocumentObjects"
    actions = [
      "s3:DeleteObject",
      "s3:GetObject",
      "s3:PutObject",
    ]
    resources = ["${module.documents.bucket_arn}/*"]
  }

  statement {
    sid       = "DocumentList"
    actions   = ["s3:ListBucket"]
    resources = [module.documents.bucket_arn]
  }

  statement {
    sid = "DocumentKeyUse"
    actions = [
      "kms:Decrypt",
      "kms:GenerateDataKey",
    ]
    resources = [module.kms.key_arns["data"]]
  }
}

resource "aws_iam_role_policy" "app_documents" {
  name   = "documents-access"
  role   = module.app.task_role_name
  policy = data.aws_iam_policy_document.app_documents.json
}
