variable "name_prefix" {
  description = "Prefix for all resource names. Secrets are named <name_prefix>/<key>."
  type        = string
}

variable "kms_key_arn" {
  description = "ARN of the data-purpose CMK (from the kms block) encrypting every secret. A secret that grants access to PHI is PHI-adjacent and gets the same key boundary as the data."
  type        = string
}

variable "secrets" {
  description = <<-EOT
    Secrets to create, keyed by a short slug (the secret is named <name_prefix>/<key>). Keep PHI out of the slug and the description: both are metadata visible to anyone with secretsmanager:ListSecrets.

    rotation_lambda_arn: ARN of a rotation function (for example one hosted by the lambda-app block). When set, Secrets Manager rotates the secret every rotation_days days and this block lets it invoke the function. Null means the secret is rotated by whoever issued it.
    rotation_days: rotation interval, 1 to 90 days. Default 30.
  EOT
  type = map(object({
    description         = string
    rotation_lambda_arn = optional(string)
    rotation_days       = optional(number, 30)
  }))

  validation {
    condition     = length(var.secrets) > 0
    error_message = "Declare at least one secret."
  }

  validation {
    condition     = alltrue([for k in keys(var.secrets) : can(regex("^[a-z0-9][a-z0-9-_]*$", k))])
    error_message = "Secret keys must be lowercase slugs (a-z, 0-9, '-', '_'); they become part of the secret name and the Lambda permission statement id."
  }

  validation {
    condition     = alltrue([for s in values(var.secrets) : s.rotation_days >= 1 && s.rotation_days <= 90])
    error_message = "rotation_days must be between 1 and 90. A machine credential with a rotation function behind it has no reason to live longer than a quarter (164.312(d))."
  }
}

variable "recovery_window_in_days" {
  description = "Days a deleted secret stays recoverable. The 30-day maximum is the default: deleting the only copy of a database credential is an outage, and the window is the undo."
  type        = number
  default     = 30

  validation {
    condition     = var.recovery_window_in_days >= 7 && var.recovery_window_in_days <= 30
    error_message = "Secrets Manager accepts 7 to 30 days (0 forces immediate deletion, which this block does not allow). Use 7 or more."
  }
}

variable "reader_principal_arns" {
  description = "IAM role or user ARNs allowed to read secret values (for example the ecs-app execution role and a rotation function's role). When set, a resource policy on every secret denies secretsmanager:GetSecretValue to everyone else, including principals with broad IAM grants. Empty (default) leaves reading to IAM alone."
  type        = list(string)
  default     = []
}

variable "replica_kms_key_arns" {
  description = "Map of region => CMK ARN in that region. Every secret is replicated to each region and encrypted there with the given key, so a regional recovery stack can start without re-issuing credentials (164.308(a)(7)(ii)(B)). Empty (default) keeps secrets in this region only."
  type        = map(string)
  default     = {}
}

variable "alert_topic_arn" {
  description = "SNS topic ARN (the observability block's sns_topic_arn) for failed or abandoned rotations. Only used when at least one secret has a rotation function. Relies on the CloudTrail trail from the baseline block."
  type        = string
  default     = null
}

variable "tags" {
  description = "Tags merged into every taggable resource."
  type        = map(string)
  default     = {}
}
