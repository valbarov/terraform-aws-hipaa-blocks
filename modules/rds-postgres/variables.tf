variable "name_prefix" {
  description = "Prefix for all resource names."
  type        = string
}

variable "vpc_id" {
  description = "VPC to place the instance in (from the network block)."
  type        = string
}

variable "data_subnet_ids" {
  description = "Data-tier subnet IDs (from the network block). The subnet group is built from these; placing the instance anywhere with an internet route defeats the tier design."
  type        = list(string)

  validation {
    condition     = length(var.data_subnet_ids) >= 2
    error_message = "RDS subnet groups require subnets in at least two AZs — also the 164.308(a)(7) DR floor."
  }
}

variable "allowed_security_group_ids" {
  description = "Security groups permitted to reach PostgreSQL (e.g. the ecs-app service security group). Access is deny-by-default; there is no CIDR-based option on purpose — identity-attached groups beat address ranges for 164.312(a)(1)."
  type        = list(string)

  validation {
    condition     = length(var.allowed_security_group_ids) > 0
    error_message = "Provide at least one client security group; a database nothing can reach is likely a wiring mistake."
  }
}

variable "kms_key_arn" {
  description = "ARN of the data-purpose CMK (from the kms block) encrypting storage, Performance Insights, and the managed master secret."
  type        = string
}

variable "logs_kms_key_arn" {
  description = "ARN of the logs-purpose CMK (from the kms block) encrypting the exported PostgreSQL log group."
  type        = string
}

variable "log_retention_days" {
  description = "Retention for exported PostgreSQL logs. Defaults to six years — the documentation-retention convention (see docs/hipaa-principles.md §3)."
  type        = number
  default     = 2192

  validation {
    condition     = contains([365, 400, 545, 731, 1096, 1827, 2192, 2557, 2922, 3288, 3653], var.log_retention_days)
    error_message = "Database logs are 164.312(b) audit evidence; retention below one year is not defensible, and CloudWatch only accepts specific values. Use one of: 365, 400, 545, 731, 1096, 1827, 2192, 2557, 2922, 3288, 3653."
  }
}

variable "engine_version" {
  description = "PostgreSQL major.minor version."
  type        = string
  default     = "16.8"
}

variable "instance_class" {
  description = "Instance class. Sizing is operational, not compliance."
  type        = string
  default     = "db.t4g.medium"
}

variable "allocated_storage" {
  description = "Initial storage in GiB."
  type        = number
  default     = 50
}

variable "max_allocated_storage" {
  description = "Storage autoscaling ceiling in GiB. A full disk is an availability incident (164.308(a)(7)); autoscaling headroom is the cheap insurance."
  type        = number
  default     = 200
}

variable "db_name" {
  description = "Name of the initial database."
  type        = string
  default     = "app"
}

variable "master_username" {
  description = "Master username. The password is generated and stored by RDS in Secrets Manager, encrypted with your CMK — it never exists in Terraform state or tfvars."
  type        = string
  default     = "app_admin"
}

variable "multi_az" {
  description = "Synchronous standby in a second AZ. The default is true because 164.308(a)(7)(ii) contingency expects it of production PHI; setting false for a dev/staging instance is a legitimate, documentable saving."
  type        = bool
  default     = true
}

variable "backup_retention_period" {
  description = "Days of automated backups."
  type        = number
  default     = 30

  validation {
    condition     = var.backup_retention_period >= 7
    error_message = "Automated backup retention below 7 days undermines the 164.308(a)(7)(ii)(A) data backup plan; raise the value."
  }
}

variable "iam_database_authentication" {
  description = "Additionally allow IAM-token database authentication (164.312(d) — per-identity, short-lived credentials instead of shared passwords)."
  type        = bool
  default     = false
}

variable "test_mode" {
  description = "Ephemeral test stacks ONLY — never with real PHI. Inverts the deliberate destroy friction (deletion protection off, no final snapshot, automated backups deleted with the instance) so `terraform destroy` removes everything cleanly. In exchange the instance has NO recovery path after deletion, which is why this is one loudly named flag rather than three separate toggles (ADR-0005)."
  type        = bool
  default     = false
}

variable "tags" {
  description = "Tags merged into every taggable resource. Note: the instance is tagged backup=true so the backup block's tag-based selection picks it up."
  type        = map(string)
  default     = {}
}
