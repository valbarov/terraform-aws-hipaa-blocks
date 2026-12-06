variable "name_prefix" {
  description = "Prefix for all resource names. The replication group is <name_prefix>-cache and the IAM-auth user is <name_prefix>-app."
  type        = string
}

variable "vpc_id" {
  description = "VPC to place the cache in (from the network block)."
  type        = string
}

variable "data_subnet_ids" {
  description = "Data-tier subnet IDs (from the network block). A cache holding PHI belongs in the tier with no route to the internet, like the database."
  type        = list(string)

  validation {
    condition     = length(var.data_subnet_ids) >= 2
    error_message = "Provide data subnets in at least two AZs so a replica can live apart from the primary (164.308(a)(7)(ii)(B))."
  }
}

variable "allowed_security_group_ids" {
  description = "Security groups permitted to reach the cache on 6379 (e.g. the ecs-app service security group). There is no CIDR option on purpose, as in rds-postgres."
  type        = list(string)

  validation {
    condition     = length(var.allowed_security_group_ids) > 0
    error_message = "Provide at least one client security group; a cache nothing can reach is likely a wiring mistake."
  }
}

variable "kms_key_arn" {
  description = "ARN of the data-purpose CMK (from the kms block) encrypting cache storage and snapshots."
  type        = string
}

variable "logs_kms_key_arn" {
  description = "ARN of the logs-purpose CMK (from the kms block) encrypting the slow-log and engine-log groups."
  type        = string
}

variable "log_retention_days" {
  description = "Retention for the slow and engine logs. Defaults to six years — the documentation-retention convention (see docs/hipaa-principles.md §3)."
  type        = number
  default     = 2192

  validation {
    condition     = contains([365, 400, 545, 731, 1096, 1827, 2192, 2557, 2922, 3288, 3653], var.log_retention_days)
    error_message = "Cache logs are 164.312(b) evidence; retention below one year is not defensible, and CloudWatch only accepts specific values. Use one of: 365, 400, 545, 731, 1096, 1827, 2192, 2557, 2922, 3288, 3653."
  }
}

variable "engine_version" {
  description = "Valkey major.minor version. IAM authentication needs 7.2 or later."
  type        = string
  default     = "8.0"

  validation {
    condition     = can(regex("^(7\\.2|[89]\\.[0-9]+)$", var.engine_version))
    error_message = "IAM authentication requires Valkey 7.2 or later (e.g. \"7.2\", \"8.0\")."
  }
}

variable "node_type" {
  description = "Node type. Sizing is operational, not compliance."
  type        = string
  default     = "cache.t4g.small"
}

variable "num_cache_clusters" {
  description = "Nodes in the group: one primary plus replicas. With 2 or more, automatic failover and Multi-AZ are on. 1 is a legitimate, documentable saving for dev/staging."
  type        = number
  default     = 2

  validation {
    condition     = var.num_cache_clusters >= 1 && var.num_cache_clusters <= 6
    error_message = "A replication group holds 1 to 6 nodes."
  }
}

variable "app_user_access_string" {
  description = "Valkey ACL for the IAM-authenticated application user. The default allows all keys and commands except the dangerous category (FLUSHALL, CONFIG, DEBUG, ...). Narrow it to key patterns your app uses where you can (minimum necessary, 164.312(a)(1))."
  type        = string
  default     = "on ~* +@all -@dangerous"

  validation {
    condition     = startswith(var.app_user_access_string, "on ")
    error_message = "The access string must start with \"on \" — a disabled user would leave the application with no identity to connect as."
  }
}

variable "snapshot_retention_days" {
  description = "Days of automatic snapshots (0 to 35). A cache is rarely the system of record, so 1 is the default; raise it if the cache is the only copy of something (sessions, queues)."
  type        = number
  default     = 1

  validation {
    condition     = var.snapshot_retention_days >= 0 && var.snapshot_retention_days <= 35
    error_message = "ElastiCache keeps 0 to 35 days of snapshots."
  }
}

variable "maintenance_window" {
  description = "Weekly maintenance window (UTC), when minor engine upgrades are applied."
  type        = string
  default     = "sun:05:00-sun:06:00"
}

variable "tags" {
  description = "Tags merged into every taggable resource."
  type        = map(string)
  default     = {}
}
