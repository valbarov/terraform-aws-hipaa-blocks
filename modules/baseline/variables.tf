variable "name_prefix" {
  description = "Prefix for all resource names."
  type        = string
}

variable "logs_kms_key_arn" {
  description = "ARN of the logs-purpose CMK (from the kms block). Encrypts the CloudTrail trail, the audit bucket, and Config delivery. The key policy must trust the CloudTrail service principal — the kms block's logs key does."
  type        = string
}

variable "audit_log_expiration_days" {
  description = "Days before audit objects (CloudTrail/Config) expire from the audit bucket. Defaults to six years — the documentation-retention convention (see docs/hipaa-principles.md); your risk analysis may justify a different value above the floor."
  type        = number
  default     = 2192

  validation {
    condition     = var.audit_log_expiration_days >= 365
    error_message = "Audit trails are the evidence your 164.312(b) audit controls operate; retaining less than one year is not defensible. Raise the value."
  }
}

variable "enable_guardduty" {
  description = "Enable the GuardDuty detector (threat detection feeding 164.308(a)(6) incident response). Disable only if GuardDuty is already enabled account-wide by an organization admin — enabling twice fails."
  type        = bool
  default     = true
}

variable "enable_security_hub" {
  description = "Enable Security Hub with the AWS Foundational Security Best Practices standard. Disable only if already enabled by an organization admin."
  type        = bool
  default     = true
}

variable "enable_hipaa_config_rules" {
  description = "Deploy the curated set of HIPAA-relevant AWS Config managed rules (see main.tf for the annotated list). Disable if you deploy the full AWS 'Operational Best Practices for HIPAA Security' conformance pack instead."
  type        = bool
  default     = true
}

variable "iam_password_max_age_days" {
  description = "Maximum IAM user password age. Floor of 1; NIST 800-63B has moved away from forced rotation, so long values with strong length requirements are defensible — document your choice."
  type        = number
  default     = 90

  validation {
    condition     = var.iam_password_max_age_days >= 1
    error_message = "Password max age must be at least 1 day."
  }
}

variable "tags" {
  description = "Tags merged into every taggable resource."
  type        = map(string)
  default     = {}
}
