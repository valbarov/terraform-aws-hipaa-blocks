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
  description = "Enable Backup Vault Lock in governance mode: recovery points cannot be deleted before their retention expires, even by administrators. Strong ransomware/insider posture; make sure retention values are right first — locked mistakes are expensive."
  type        = bool
  default     = false
}

variable "cross_region_destination_vault_arn" {
  description = "ARN of a vault in another region to copy recovery points to (164.308(a)(7)(ii)(B) disaster recovery across regions). Null disables the copy."
  type        = string
  default     = null
}

variable "tags" {
  description = "Tags merged into every taggable resource."
  type        = map(string)
  default     = {}
}
