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

# The most common PHI-handling shape (docs/common-shapes.md, Shape A):
# an API on Fargate behind a TLS edge, PostgreSQL in the data tier, backups.
# Deploy once per application. Assumes the account-baseline stack already ran.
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

  # The DB credential flows Secrets Manager -> ECS injection; it exists in no
  # file, state, or console view along the way.
  secrets = {
    DATABASE_SECRET = module.db.master_user_secret_arn
  }
  secrets_kms_key_arn = module.kms.key_arns["data"]

  environment = {
    DATABASE_HOST = module.db.address
    DATABASE_PORT = tostring(module.db.port)
    DATABASE_NAME = module.db.db_name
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

module "backup" {
  source = "../../modules/backup"

  name_prefix = var.name_prefix
  kms_key_arn = module.kms.key_arns["backup"]
  test_mode   = var.test_mode

  # Point this at the account-baseline stack's observability topic so failed
  # backup jobs page someone. The topic lives in that stack (deployed once per
  # account), so pass its ARN in as a variable or read it from remote state:
  #   alert_topic_arn = data.terraform_remote_state.account.outputs.sns_topic_arn
  # Left unset here only because the examples deploy independently.

  tags = var.tags
}
