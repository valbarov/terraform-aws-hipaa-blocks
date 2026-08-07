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

# Account-level controls: deploy ONCE PER AWS ACCOUNT, separately from any
# application stack. A second copy in the same account will fail (duplicate
# Config recorder) or double your CloudTrail bill.
#
# In-repo examples use relative sources so they validate offline; in your
# copy, pin instead:
#   source = "github.com/valbarov/hipaa-aws-blocks//modules/kms?ref=v0.1.0"

module "kms" {
  source = "../../modules/kms"

  name_prefix  = var.name_prefix
  key_purposes = ["logs"] # foundation needs only the logs key; workload stacks bring their own data/backup keys

  tags = var.tags
}

module "baseline" {
  source = "../../modules/baseline"

  name_prefix      = var.name_prefix
  logs_kms_key_arn = module.kms.key_arns["logs"]

  tags = var.tags
}
