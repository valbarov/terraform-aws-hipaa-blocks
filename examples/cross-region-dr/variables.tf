variable "region" {
  description = "Primary AWS region."
  type        = string
  default     = "us-east-1"
}

variable "dr_region" {
  description = "Recovery region. Pick one your BAA covers and your data-residency analysis allows; copies of PHI land there."
  type        = string
  default     = "us-west-2"

  validation {
    condition     = var.dr_region != var.region
    error_message = "The recovery region must differ from the primary region."
  }
}

variable "name_prefix" {
  description = "Prefix for all resource names, e.g. your app slug. DR-region resources use <name_prefix>-dr."
  type        = string
  default     = "myapp"
}

variable "vpc_cidr" {
  description = "CIDR for the primary region's VPC."
  type        = string
  default     = "10.50.0.0/16"
}

variable "test_mode" {
  description = "Ephemeral test runs ONLY — never with real PHI. Lets `terraform destroy` remove both regions cleanly (RDS deletion protection and final snapshot off, bucket and both vaults force-destroyed, DR vault lock not applied). See docs/decisions/0005-test-mode.md."
  type        = bool
  default     = false
}

variable "tags" {
  description = "Tags applied to everything."
  type        = map(string)
  default = {
    managed-by = "terraform"
    stack      = "cross-region-dr"
  }
}
