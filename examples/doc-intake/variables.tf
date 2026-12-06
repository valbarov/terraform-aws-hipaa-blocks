variable "region" {
  description = "AWS region."
  type        = string
  default     = "us-east-1"
}

variable "name_prefix" {
  description = "Prefix for all resource names, e.g. your app slug."
  type        = string
  default     = "myapp"
}

variable "vpc_cidr" {
  description = "CIDR for this stack's VPC."
  type        = string
  default     = "10.40.0.0/16"
}

variable "processor_image" {
  description = "Container image URI (ECR) of the document processor function."
  type        = string
}

variable "test_mode" {
  description = "Ephemeral test runs ONLY — never with real PHI. Lets `terraform destroy` remove the whole stack cleanly: bucket and backup vault force-destroyed, table deletion protection off. See docs/decisions/0005-test-mode.md."
  type        = bool
  default     = false
}

variable "tags" {
  description = "Tags applied to everything."
  type        = map(string)
  default = {
    managed-by = "terraform"
    stack      = "doc-intake"
  }
}
