variable "name_prefix" {
  description = "Prefix for all resource names. The PHI bucket is named <name_prefix>-<bucket_purpose>-<account_id>."
  type        = string
}

variable "bucket_purpose" {
  description = "Short slug describing what lives in the bucket (e.g. \"documents\", \"intake\"). Keep PHI out of the name itself — bucket names are public metadata (DNS, TLS certificates)."
  type        = string
  default     = "phi"
}

variable "kms_key_arn" {
  description = "ARN of the data-purpose CMK (from the kms block). Objects encrypted with anything else are rejected by bucket policy."
  type        = string
}

variable "versioning_enabled" {
  description = "Keep noncurrent object versions (164.312(c)(1) integrity — recover from improper alteration or deletion). Exposed only because versioning plus high object churn has real cost; disabling it moves the integrity burden to your documented backup strategy. Note that AWS Backup requires versioning for S3, so setting this false also removes the bucket from the backup block's vault coverage even though it stays tagged backup=true."
  type        = bool
  default     = true
}

variable "noncurrent_version_expiration_days" {
  description = "Days to retain noncurrent object versions before expiry."
  type        = number
  default     = 90

  validation {
    condition     = var.noncurrent_version_expiration_days >= 30
    error_message = "Noncurrent versions are the recovery path for improper alteration (164.312(c)(1)); keep at least 30 days."
  }
}

variable "transition_to_ia_days" {
  description = "Days before current objects transition to STANDARD_IA storage. Set 0 to disable the transition."
  type        = number
  default     = 90
}

variable "object_lock_enabled" {
  description = "Enable S3 Object Lock (governance mode default retention). WORM protection for records that must be immutable — e.g. designated record sets under legal hold. Only settable at bucket creation."
  type        = bool
  default     = false
}

variable "object_lock_retention_days" {
  description = "Default Object Lock retention period (governance mode), when object_lock_enabled = true."
  type        = number
  default     = 2192
}

variable "access_logs_expiration_days" {
  description = "Days before server-access-log objects expire. Defaults to six years — the documentation-retention convention (see docs/hipaa-principles.md §3)."
  type        = number
  default     = 2192

  validation {
    condition     = var.access_logs_expiration_days >= 365
    error_message = "Access logs are 164.312(b) audit evidence; retaining less than one year is not defensible."
  }
}

variable "test_mode" {
  description = "Ephemeral test stacks ONLY — never with real PHI. Sets force_destroy on both buckets so `terraform destroy` empties them (all versions and delete markers) and removes them cleanly. In exchange destroy erases every object and its version history unrecoverably (ADR-0005). Incompatible with object_lock_enabled: locked objects cannot be force-destroyed."
  type        = bool
  default     = false

  validation {
    condition     = !(var.test_mode && var.object_lock_enabled)
    error_message = "test_mode force-destroys the bucket; Object Lock exists to prevent exactly that deletion. Disable one of the two."
  }
}

variable "tags" {
  description = "Tags merged into every taggable resource."
  type        = map(string)
  default     = {}
}
