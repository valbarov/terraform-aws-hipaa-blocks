variable "name_prefix" {
  description = "Prefix for all resource names and key aliases."
  type        = string
}

variable "key_purposes" {
  description = "Purposes to create one customer-managed key for. Purpose-scoping is a policy boundary: revoking an identity's access to the 'data' key cannot accidentally break log delivery, and vice versa."
  type        = set(string)
  default     = ["data", "logs", "backup"]

  validation {
    condition     = length(var.key_purposes) > 0
    error_message = "At least one key purpose is required."
  }
}

variable "key_admin_arns" {
  description = "IAM principal ARNs granted key administration (policy, rotation, deletion) but NOT cryptographic use. Separating administration from use means no single identity can both reconfigure and read; leave empty to manage administration purely via IAM on the account root statement."
  type        = list(string)
  default     = []
}

variable "deletion_window_in_days" {
  description = "Waiting period before a scheduled key deletion becomes final. The 30-day maximum is the default because deleting a key that ever encrypted PHI destroys the data with it."
  type        = number
  default     = 30

  validation {
    condition     = var.deletion_window_in_days >= 7 && var.deletion_window_in_days <= 30
    error_message = "AWS KMS requires a deletion window between 7 and 30 days."
  }
}

variable "tags" {
  description = "Tags merged into every taggable resource."
  type        = map(string)
  default     = {}
}
