variable "region" {
  description = "AWS region."
  type        = string
  default     = "us-east-1"
}

variable "name_prefix" {
  description = "Prefix for all resource names, e.g. your org slug."
  type        = string
  default     = "acme"
}

variable "alert_email" {
  description = "Email for security alerts (null skips the subscription; wire a pager/chat integration to the topic instead)."
  type        = string
  default     = null
}

variable "test_mode" {
  description = "Ephemeral test accounts ONLY — never a production account. Sets force_destroy on the audit bucket so `terraform destroy` removes the delivered trail with it. See docs/decisions/0005-test-mode.md."
  type        = bool
  default     = false
}

variable "tags" {
  description = "Tags applied to everything."
  type        = map(string)
  default = {
    managed-by = "terraform"
    stack      = "account-baseline"
  }
}
