variable "name_prefix" {
  description = "Prefix for all resource names. The table is named <name_prefix>-<table_purpose>."
  type        = string
}

variable "table_purpose" {
  description = "Short slug describing what lives in the table (e.g. \"documents\", \"sessions\"). Keep PHI out of the name; table names appear in ARNs, CloudTrail, and metrics."
  type        = string
  default     = "data"
}

variable "kms_key_arn" {
  description = "ARN of the data-purpose CMK (from the kms block) encrypting the table, its indexes, streams, and backups."
  type        = string
}

variable "hash_key" {
  description = "Partition key: attribute name and type (S, N, or B). Keep patient identifiers out of key design where you can — keys appear in CloudTrail data events and in error messages."
  type = object({
    name = string
    type = string
  })

  validation {
    condition     = contains(["S", "N", "B"], var.hash_key.type)
    error_message = "Key attribute type must be S, N, or B."
  }
}

variable "range_key" {
  description = "Optional sort key: attribute name and type (S, N, or B)."
  type = object({
    name = string
    type = string
  })
  default = null

  validation {
    condition     = var.range_key == null || try(contains(["S", "N", "B"], var.range_key.type), false)
    error_message = "Key attribute type must be S, N, or B."
  }
}

variable "global_secondary_indexes" {
  description = "Global secondary indexes. projection_type is ALL, KEYS_ONLY, or INCLUDE (with non_key_attributes). Prefer KEYS_ONLY or INCLUDE when the index is for lookup: every projected attribute is another copy of the data."
  type = list(object({
    name               = string
    hash_key           = object({ name = string, type = string })
    range_key          = optional(object({ name = string, type = string }))
    projection_type    = optional(string, "KEYS_ONLY")
    non_key_attributes = optional(list(string), [])
  }))
  default = []

  validation {
    condition     = alltrue([for g in var.global_secondary_indexes : contains(["ALL", "KEYS_ONLY", "INCLUDE"], g.projection_type)])
    error_message = "projection_type must be ALL, KEYS_ONLY, or INCLUDE."
  }

  validation {
    condition = alltrue(flatten([
      for g in var.global_secondary_indexes : [
        contains(["S", "N", "B"], g.hash_key.type),
        g.range_key == null || try(contains(["S", "N", "B"], g.range_key.type), false),
      ]
    ]))
    error_message = "Key attribute type must be S, N, or B."
  }
}

variable "point_in_time_recovery_days" {
  description = "Point-in-time recovery window in days (7 to 35). PITR itself is always on; only the window varies."
  type        = number
  default     = 35

  validation {
    condition     = var.point_in_time_recovery_days >= 7 && var.point_in_time_recovery_days <= 35
    error_message = "A recovery window below 7 days undermines the 164.308(a)(7)(ii)(A) data backup plan, and DynamoDB allows at most 35. Use 7 to 35."
  }
}

variable "ttl_attribute" {
  description = "Attribute holding an expiry timestamp (epoch seconds); items expire automatically after it. Null disables TTL. Expiry is a retention decision: make sure it matches your documented retention schedule before turning it on for PHI."
  type        = string
  default     = null
}

variable "stream_view_type" {
  description = "Enable a DynamoDB stream with this view type (KEYS_ONLY, NEW_IMAGE, OLD_IMAGE, NEW_AND_OLD_IMAGES). Null (default) disables streams. Images in a stream are copies of the item, PHI included; consumers of the stream are inside your PHI boundary."
  type        = string
  default     = null

  validation {
    condition     = var.stream_view_type == null || try(contains(["KEYS_ONLY", "NEW_IMAGE", "OLD_IMAGE", "NEW_AND_OLD_IMAGES"], var.stream_view_type), false)
    error_message = "stream_view_type must be KEYS_ONLY, NEW_IMAGE, OLD_IMAGE, or NEW_AND_OLD_IMAGES."
  }
}

variable "test_mode" {
  description = "Ephemeral test stacks ONLY — never with real PHI. Turns deletion protection off so `terraform destroy` removes the table. In exchange the table and its point-in-time history are deleted with no recovery path except backup-vault recovery points (ADR-0005)."
  type        = bool
  default     = false
}

variable "tags" {
  description = "Tags merged into every taggable resource. Note: the table is tagged backup=true so the backup block's tag-based selection picks it up."
  type        = map(string)
  default     = {}
}
