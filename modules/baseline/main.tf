data "aws_caller_identity" "current" {}
data "aws_partition" "current" {}
data "aws_region" "current" {}

locals {
  account_id = data.aws_caller_identity.current.account_id
  partition  = data.aws_partition.current.partition
  region     = data.aws_region.current.region

  # Built by hand instead of referenced, so the bucket policy can trust the trail
  # before the trail exists (the trail depends on the bucket policy, not vice versa).
  trail_name = "${var.name_prefix}-trail"
  trail_arn  = "arn:${local.partition}:cloudtrail:${local.region}:${local.account_id}:trail/${local.trail_name}"
}

# ---------------------------------------------------------------------------
# Audit bucket — self-contained on purpose (not the s3-phi-bucket block):
# audit-log buckets take service-principal writes and a different lifecycle
# than PHI buckets, and foundation blocks must stand alone (docs/conventions.md §3).
# ---------------------------------------------------------------------------

resource "aws_s3_bucket" "audit" {
  #checkov:skip=CKV_AWS_18: this IS the audit destination; access-logging it into itself (or a third bucket, recursively) adds no control — object-level audit comes via CloudTrail
  #checkov:skip=CKV_AWS_144: cross-region replication of the trail is a multi-account/organization pattern; log-file validation covers integrity here
  #checkov:skip=CKV2_AWS_62: no event consumers exist; a notification without a subscriber is not a control
  bucket        = "${var.name_prefix}-audit-${local.account_id}"
  force_destroy = var.test_mode # ADR-0005: false outside ephemeral test stacks

  tags = merge(var.tags, { Name = "${var.name_prefix}-audit" })
}

resource "aws_s3_bucket_ownership_controls" "audit" {
  bucket = aws_s3_bucket.audit.id

  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

resource "aws_s3_bucket_public_access_block" "audit" {
  bucket = aws_s3_bucket.audit.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_versioning" "audit" {
  bucket = aws_s3_bucket.audit.id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "audit" {
  bucket = aws_s3_bucket.audit.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm     = "aws:kms"
      kms_master_key_id = var.logs_kms_key_arn
    }
    bucket_key_enabled = true
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "audit" {
  bucket = aws_s3_bucket.audit.id

  rule {
    id     = "expire-audit-objects"
    status = "Enabled"

    filter {}

    expiration {
      days = var.audit_log_expiration_days
    }

    noncurrent_version_expiration {
      noncurrent_days = 90
    }

    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }
  }
}

data "aws_iam_policy_document" "audit_bucket" {
  statement {
    sid       = "CloudTrailAclCheck"
    actions   = ["s3:GetBucketAcl"]
    resources = [aws_s3_bucket.audit.arn]

    principals {
      type        = "Service"
      identifiers = ["cloudtrail.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "aws:SourceArn"
      values   = [local.trail_arn]
    }
  }

  statement {
    sid       = "CloudTrailWrite"
    actions   = ["s3:PutObject"]
    resources = ["${aws_s3_bucket.audit.arn}/AWSLogs/${local.account_id}/*"]

    principals {
      type        = "Service"
      identifiers = ["cloudtrail.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "s3:x-amz-acl"
      values   = ["bucket-owner-full-control"]
    }

    condition {
      test     = "StringEquals"
      variable = "aws:SourceArn"
      values   = [local.trail_arn]
    }
  }

  statement {
    sid       = "ConfigBucketPermissionsCheck"
    actions   = ["s3:GetBucketAcl", "s3:ListBucket"]
    resources = [aws_s3_bucket.audit.arn]

    principals {
      type        = "Service"
      identifiers = ["config.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [local.account_id]
    }
  }

  statement {
    sid       = "ConfigBucketDelivery"
    actions   = ["s3:PutObject"]
    resources = ["${aws_s3_bucket.audit.arn}/AWSLogs/${local.account_id}/Config/*"]

    principals {
      type        = "Service"
      identifiers = ["config.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "s3:x-amz-acl"
      values   = ["bucket-owner-full-control"]
    }

    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [local.account_id]
    }
  }

  # 164.312(e)(1): plaintext access to the audit trail is denied outright.
  statement {
    sid     = "DenyInsecureTransport"
    effect  = "Deny"
    actions = ["s3:*"]
    resources = [
      aws_s3_bucket.audit.arn,
      "${aws_s3_bucket.audit.arn}/*",
    ]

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

resource "aws_s3_bucket_policy" "audit" {
  bucket = aws_s3_bucket.audit.id
  policy = data.aws_iam_policy_document.audit_bucket.json

  depends_on = [aws_s3_bucket_public_access_block.audit]
}

# ---------------------------------------------------------------------------
# CloudTrail — the account's 164.312(b) audit trail. Multi-region, encrypted,
# integrity-validated; none of those three is a variable.
# ---------------------------------------------------------------------------

resource "aws_cloudtrail" "this" {
  #checkov:skip=CKV2_AWS_10: CloudWatch delivery is available via the cloudtrail_cloudwatch_logs_* inputs (wired from the observability block); the default stays S3-only so baseline stands alone
  #checkov:skip=CKV_AWS_252: alerting flows through the observability block's SNS topic (alarms + findings routing), not a raw trail SNS notification per delivery
  name                          = local.trail_name
  s3_bucket_name                = aws_s3_bucket.audit.id
  kms_key_id                    = var.logs_kms_key_arn
  is_multi_region_trail         = true # not a variable: single-region trails miss cross-region activity
  include_global_service_events = true
  enable_log_file_validation    = true # not a variable: 164.312(c)(1) tamper evidence

  # CloudTrail requires the :* suffix on the group ARN.
  cloud_watch_logs_group_arn = var.cloudtrail_cloudwatch_logs_group_arn != null ? "${var.cloudtrail_cloudwatch_logs_group_arn}:*" : null
  cloud_watch_logs_role_arn  = var.cloudtrail_cloudwatch_logs_role_arn

  # Object-level S3 audit for all buckets, current and future ("arn:<p>:s3"
  # is CloudTrail's match-everything form). Cost flag — see the variable.
  dynamic "event_selector" {
    for_each = var.enable_s3_data_events ? [1] : []

    content {
      read_write_type           = "All"
      include_management_events = true

      data_resource {
        type   = "AWS::S3::Object"
        values = ["arn:${local.partition}:s3"]
      }
    }
  }

  tags = merge(var.tags, { Name = local.trail_name })

  depends_on = [aws_s3_bucket_policy.audit]
}

# ---------------------------------------------------------------------------
# AWS Config — records configuration state so drift from the baseline is
# evidence, not anecdote. Feeds 164.308(a)(1)(ii)(D) activity review.
# ---------------------------------------------------------------------------

data "aws_iam_policy_document" "config_assume" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["config.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [local.account_id]
    }
  }
}

resource "aws_iam_role" "config" {
  name               = "${var.name_prefix}-config"
  assume_role_policy = data.aws_iam_policy_document.config_assume.json

  tags = var.tags
}

resource "aws_iam_role_policy_attachment" "config_managed" {
  role       = aws_iam_role.config.name
  policy_arn = "arn:${local.partition}:iam::aws:policy/service-role/AWS_ConfigRole"
}

data "aws_iam_policy_document" "config_delivery" {
  statement {
    sid       = "AuditBucketDelivery"
    actions   = ["s3:PutObject"]
    resources = ["${aws_s3_bucket.audit.arn}/AWSLogs/${local.account_id}/Config/*"]

    condition {
      test     = "StringEquals"
      variable = "s3:x-amz-acl"
      values   = ["bucket-owner-full-control"]
    }
  }

  statement {
    sid       = "AuditBucketAcl"
    actions   = ["s3:GetBucketAcl", "s3:ListBucket"]
    resources = [aws_s3_bucket.audit.arn]
  }

  statement {
    sid       = "EncryptDelivery"
    actions   = ["kms:GenerateDataKey*", "kms:Decrypt"]
    resources = [var.logs_kms_key_arn]
  }
}

resource "aws_iam_role_policy" "config_delivery" {
  name   = "audit-delivery"
  role   = aws_iam_role.config.id
  policy = data.aws_iam_policy_document.config_delivery.json
}

resource "aws_config_configuration_recorder" "this" {
  name     = "${var.name_prefix}-config"
  role_arn = aws_iam_role.config.arn

  recording_group {
    all_supported                 = true
    include_global_resource_types = true
  }
}

resource "aws_config_delivery_channel" "this" {
  name           = "${var.name_prefix}-config"
  s3_bucket_name = aws_s3_bucket.audit.id
  s3_kms_key_arn = var.logs_kms_key_arn

  depends_on = [aws_config_configuration_recorder.this, aws_s3_bucket_policy.audit]
}

resource "aws_config_configuration_recorder_status" "this" {
  name       = aws_config_configuration_recorder.this.name
  is_enabled = true

  depends_on = [aws_config_delivery_channel.this]
}

# Curated HIPAA-relevant managed rules instead of the 200-rule AWS conformance pack:
# every rule here is readable, justified, and mapped — consistent with ADR-0003's
# "auditable in place" stance. Deploy AWS's full 'Operational Best Practices for
# HIPAA Security' pack alongside if you want breadth; disable this set if you do.
locals {
  hipaa_config_rules = var.enable_hipaa_config_rules ? {
    # 164.312(b) — the audit trail itself must stay healthy and tamper-evident
    cloudtrail-enabled                      = { source = "CLOUD_TRAIL_ENABLED" }
    cloud-trail-encryption-enabled          = { source = "CLOUD_TRAIL_ENCRYPTION_ENABLED" }
    cloud-trail-log-file-validation-enabled = { source = "CLOUD_TRAIL_LOG_FILE_VALIDATION_ENABLED" }

    # 164.312(a)(2)(iv) — encryption at rest across the estate
    encrypted-volumes     = { source = "ENCRYPTED_VOLUMES" }
    rds-storage-encrypted = { source = "RDS_STORAGE_ENCRYPTED" }

    # 164.312(a)(1) — no public paths to data
    rds-instance-public-access-check  = { source = "RDS_INSTANCE_PUBLIC_ACCESS_CHECK" }
    s3-bucket-public-read-prohibited  = { source = "S3_BUCKET_PUBLIC_READ_PROHIBITED" }
    s3-bucket-public-write-prohibited = { source = "S3_BUCKET_PUBLIC_WRITE_PROHIBITED" }

    # 164.312(e)(1) — transmission security
    s3-bucket-ssl-requests-only = { source = "S3_BUCKET_SSL_REQUESTS_ONLY" }

    # 164.312(b) — network-level audit
    vpc-flow-logs-enabled = { source = "VPC_FLOW_LOGS_ENABLED" }

    # 164.308(a)(7) — retrievable exact copies
    db-instance-backup-enabled = { source = "DB_INSTANCE_BACKUP_ENABLED" }

    # 164.312(d) — authentication hygiene for human identities
    iam-user-mfa-enabled      = { source = "IAM_USER_MFA_ENABLED" }
    root-account-mfa-enabled  = { source = "ROOT_ACCOUNT_MFA_ENABLED" }
    iam-root-access-key-check = { source = "IAM_ROOT_ACCESS_KEY_CHECK" }
  } : {}
}

resource "aws_config_config_rule" "hipaa" {
  for_each = local.hipaa_config_rules

  name = "${var.name_prefix}-${each.key}"

  source {
    owner             = "AWS"
    source_identifier = each.value.source
  }

  tags = var.tags

  depends_on = [aws_config_configuration_recorder_status.this]
}

# ---------------------------------------------------------------------------
# Threat detection and posture — feeds 164.308(a)(1) risk management and
# 164.308(a)(6) incident response with signals worth responding to.
# ---------------------------------------------------------------------------

resource "aws_guardduty_detector" "this" {
  #checkov:skip=CKV2_AWS_3: the detector IS enabled; org-wide delegated-admin enablement is an AWS Organizations concern outside a single-account block
  count = var.enable_guardduty ? 1 : 0

  enable                       = true
  finding_publishing_frequency = "FIFTEEN_MINUTES"

  tags = var.tags
}

resource "aws_securityhub_account" "this" {
  count = var.enable_security_hub ? 1 : 0

  enable_default_standards = false # standards are subscribed explicitly below
}

resource "aws_securityhub_standards_subscription" "fsbp" {
  count = var.enable_security_hub ? 1 : 0

  standards_arn = "arn:${local.partition}:securityhub:${local.region}::standards/aws-foundational-security-best-practices/v/1.0.0"

  depends_on = [aws_securityhub_account.this]
}

# ---------------------------------------------------------------------------
# Account-wide hardening
# ---------------------------------------------------------------------------

resource "aws_iam_account_password_policy" "this" {
  minimum_password_length        = 14
  require_lowercase_characters   = true
  require_uppercase_characters   = true
  require_numbers                = true
  require_symbols                = true
  password_reuse_prevention      = 24
  max_password_age               = var.iam_password_max_age_days
  allow_users_to_change_password = true
  hard_expiry                    = false
}

resource "aws_s3_account_public_access_block" "this" {
  account_id = local.account_id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_ebs_encryption_by_default" "this" {
  enabled = true
}
