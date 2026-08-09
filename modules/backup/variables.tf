variable "name_prefix" {
  description = "Prefix for all resource names."
  type        = string
}

variable "kms_key_arn" {
  description = "ARN of the backup-purpose CMK (from the kms block) encrypting the vault. A separate backup key means a compromised data-key grant cannot also read recovery points."
  type        = string
}

variable "selection_tag" {
  description = "Resources carrying this tag key=value are backed up. The rds-postgres and s3-phi-bucket blocks tag themselves backup=true, so they are selected with the defaults."
  type = object({
    key   = string
    value = string
  })
  default = {
    key   = "backup"
    value = "true"
  }
}

variable "daily_retention_days" {
  description = "Days to keep daily recovery points."
  type        = number
  default     = 35

  validation {
    condition     = var.daily_retention_days >= 7
    error_message = "Daily recovery points below 7 days undermine the 164.308(a)(7)(ii)(A) data backup plan; raise the value."
  }
}

variable "weekly_retention_days" {
  description = "Days to keep weekly recovery points."
  type        = number
  default     = 365

  validation {
    condition     = var.weekly_retention_days >= 90
    error_message = "Weekly recovery points exist for the long tail (corruption discovered late); keep at least 90 days."
  }
}

variable "enable_vault_lock" {
  description = "Enable Backup Vault Lock. On its own this is GOVERNANCE mode: recovery points cannot be deleted before retention expires through the normal path, but a principal holding backup:DeleteBackupVaultLockConfiguration can remove the lock and then delete them — so it stops accidents, not a compromised administrator. Set vault_lock_changeable_for_days as well for compliance mode, which is the version that survives that threat. Make sure retention values are right first: locked mistakes are expensive."
  type        = bool
  default     = false
}

variable "vault_lock_changeable_for_days" {
  description = <<-EOT
    Cooling-off window, in days, before the vault lock becomes IMMUTABLE (compliance mode). Null (default) leaves the lock in governance mode.

    Read this before setting it. Once the window elapses, nothing can remove the lock or shorten retention — not your administrators, not the account root, not AWS Support. Recovery points are retained for the full retention period and you are billed for them for that period whatever happens. That permanence is the point (164.312(c)(1) integrity against ransomware and insider deletion), and it is also why it is opt-in rather than the default.

    While the window is open, the configuration can still be changed or deleted, so it is your chance to verify daily_retention_days and weekly_retention_days are what you actually want. AWS requires at least 3 days.
  EOT
  type        = number
  default     = null

  validation {
    condition     = var.vault_lock_changeable_for_days == null || try(var.vault_lock_changeable_for_days >= 3, false)
    error_message = "AWS requires a compliance-mode cooling-off window of at least 3 days; use null for governance mode."
  }
}

variable "alert_topic_arn" {
  description = "SNS topic ARN (the observability block's sns_topic_arn) to route failed, aborted, and expired backup/copy/restore jobs to. Null skips the routing — which leaves a plan that stops producing recovery points indistinguishable from a working one until a restore fails, so wire it in any stack where the backups are load-bearing for 164.308(a)(7)."
  type        = string
  default     = null
}

variable "cross_region_destination_vault_arn" {
  description = "ARN of a vault in another region to copy recovery points to (164.308(a)(7)(ii)(B) disaster recovery across regions). Null disables the copy."
  type        = string
  default     = null
}

variable "test_mode" {
  description = "Ephemeral test stacks ONLY — never production. Sets force_destroy on the vault so `terraform destroy` deletes any recovery points the schedules produced along with it. In exchange destroy erases every backup unrecoverably (ADR-0005). Incompatible with enable_vault_lock: a locked vault exists to prevent exactly that deletion."
  type        = bool
  default     = false

  validation {
    condition     = !(var.test_mode && var.enable_vault_lock)
    error_message = "test_mode force-destroys the vault and its recovery points; Vault Lock exists to prevent exactly that. Disable one of the two."
  }
}

variable "tags" {
  description = "Tags merged into every taggable resource."
  type        = map(string)
  default     = {}
}
