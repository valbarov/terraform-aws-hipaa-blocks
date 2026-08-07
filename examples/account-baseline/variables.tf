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

variable "tags" {
  description = "Tags applied to everything."
  type        = map(string)
  default = {
    managed-by = "terraform"
    stack      = "account-baseline"
  }
}
