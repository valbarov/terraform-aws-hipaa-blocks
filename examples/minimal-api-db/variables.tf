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
  description = "CIDR for this app's VPC."
  type        = string
  default     = "10.20.0.0/16"
}

variable "certificate_arn" {
  description = "ACM certificate ARN for the HTTPS listener (issue/validate it for your domain first)."
  type        = string
}

variable "container_image" {
  description = "Your application's container image URI."
  type        = string
}

variable "container_port" {
  description = "Port the application listens on."
  type        = number
  default     = 8080
}

variable "test_mode" {
  description = "Ephemeral test runs ONLY — never with real PHI. Lets `terraform destroy` remove the whole stack cleanly: RDS deletion protection and final snapshot off, buckets and backup vault force-destroyed. See docs/decisions/0005-test-mode.md."
  type        = bool
  default     = false
}

variable "tags" {
  description = "Tags applied to everything."
  type        = map(string)
  default = {
    managed-by = "terraform"
    stack      = "minimal-api-db"
  }
}
