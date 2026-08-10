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
#   source = "github.com/valbarov/terraform-aws-hipaa-blocks//modules/kms?ref=v0.3.0"

module "kms" {
  source = "../../modules/kms"

  name_prefix  = var.name_prefix
  key_purposes = ["logs"] # foundation needs only the logs key; workload stacks bring their own data/backup keys

  tags = var.tags
}

module "observability" {
  source = "../../modules/observability"

  name_prefix      = var.name_prefix
  logs_kms_key_arn = module.kms.key_arns["logs"]
  alert_email      = var.alert_email # confirm the subscription email, or wire your pager to sns_topic_arn

  tags = var.tags
}

module "baseline" {
  source = "../../modules/baseline"

  name_prefix      = var.name_prefix
  logs_kms_key_arn = module.kms.key_arns["logs"]

  # Mirror trail events into the observability block's log group so its
  # metric-filter alarms see them.
  cloudtrail_cloudwatch_logs_group_arn = module.observability.trail_log_group_arn
  cloudtrail_cloudwatch_logs_role_arn  = module.observability.trail_logs_role_arn

  # enable_s3_data_events = true # object-level PHI access audit; per-event cost

  test_mode = var.test_mode

  tags = var.tags
}
