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

provider "aws" {
  alias  = "dr"
  region = var.dr_region
}

# Cross-region disaster recovery for the data tier (164.308(a)(7)(ii)(B)):
# every recovery point the primary region's backup plans produce is copied to
# a vault in a second region, under a key that lives in that region; secrets
# are replicated the same way. Nothing runs in the DR region until you
# restore — a backup-and-restore posture, the cheapest DR tier. See README for
# the restore runbook and what this does NOT give you.
#
# The same blocks are called twice, once per provider. Flat wiring is
# unchanged: the DR vault ARN is an output of one call and an input of the
# other, visibly, here.
#
# In-repo examples use relative sources so they validate offline; in your
# copy, pin instead:
#   source = "valbarov/hipaa-blocks/aws//modules/kms"
#   version = "0.5.1"

# ---------------------------------------------------------------------------
# DR region: keys and the destination vault. Deploy these even if nothing
# else ever runs there — a recovery point can only be copied into a vault
# that already exists.
# ---------------------------------------------------------------------------

module "kms_dr" {
  source = "../../modules/kms"
  providers = {
    aws = aws.dr
  }

  name_prefix  = "${var.name_prefix}-dr"
  key_purposes = ["data", "backup"]
  tags         = var.tags
}

module "backup_dr" {
  source = "../../modules/backup"
  providers = {
    aws = aws.dr
  }

  # A different prefix, because IAM role names are global: the primary and
  # DR calls would otherwise both create "<name_prefix>-backup".
  name_prefix = "${var.name_prefix}-dr"
  kms_key_arn = module.kms_dr.key_arns["backup"]

  # The DR vault holds the only copy that survives a regional loss; lock it.
  # Governance mode here; see the backup README before choosing compliance
  # mode (vault_lock_changeable_for_days), which is irreversible.
  enable_vault_lock = !var.test_mode

  test_mode = var.test_mode

  tags = var.tags
}

# ---------------------------------------------------------------------------
# Primary region: the data tier being protected.
# ---------------------------------------------------------------------------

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

# Stand-in for your application's security group: the database admits only
# what carries it. In a real stack this is ecs-app's service_security_group_id.
resource "aws_security_group" "app" {
  #checkov:skip=CKV2_AWS_5: deliberately unattached in this example; it stands in for the application tier's security group, which your app attaches
  name        = "${var.name_prefix}-app-clients"
  description = "Attach to application tasks allowed to reach the database"
  vpc_id      = module.network.vpc_id

  tags = merge(var.tags, { Name = "${var.name_prefix}-app-clients" })
}

module "db" {
  source = "../../modules/rds-postgres"

  name_prefix                = var.name_prefix
  vpc_id                     = module.network.vpc_id
  data_subnet_ids            = module.network.data_subnet_ids
  allowed_security_group_ids = [aws_security_group.app.id]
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

module "secrets" {
  source = "../../modules/secrets"

  name_prefix = var.name_prefix
  kms_key_arn = module.kms.key_arns["data"]

  secrets = {
    partner-api = { description = "Partner API credential, rotated by the partner" }
  }

  # Replicated under the DR region's own data key, so a recovery stack starts
  # with its credentials already in place.
  replica_kms_key_arns = {
    (var.dr_region) = module.kms_dr.key_arns["data"]
  }

  tags = var.tags
}

module "backup" {
  source = "../../modules/backup"

  name_prefix = var.name_prefix
  kms_key_arn = module.kms.key_arns["backup"]

  # Every daily and weekly recovery point is copied to the DR vault, where
  # it is re-encrypted under the DR region's backup key.
  cross_region_destination_vault_arn = module.backup_dr.vault_arn

  # Point this at the account-baseline stack's observability topic: a failed
  # copy job is how a DR posture quietly stops existing.
  #   alert_topic_arn = data.terraform_remote_state.account.outputs.sns_topic_arn

  test_mode = var.test_mode

  tags = var.tags
}
