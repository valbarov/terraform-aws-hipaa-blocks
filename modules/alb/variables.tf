variable "name_prefix" {
  description = "Prefix for all resource names."
  type        = string
}

variable "vpc_id" {
  description = "VPC to place the load balancer in (from the network block)."
  type        = string
}

variable "vpc_cidr" {
  description = "VPC CIDR (from the network block) — scopes the ALB's egress to targets inside the VPC only."
  type        = string
}

variable "public_subnet_ids" {
  description = "Public-tier subnet IDs (from the network block)."
  type        = list(string)

  validation {
    condition     = length(var.public_subnet_ids) >= 2
    error_message = "ALBs require subnets in at least two AZs."
  }
}

variable "certificate_arn" {
  description = "ACM certificate ARN for the HTTPS listener. Certificate issuance/DNS validation is deliberately outside this module — it belongs to your domain, not your stack."
  type        = string
}

variable "target_port" {
  description = "Port the target application listens on (ecs-app's container_port)."
  type        = number
  default     = 8080
}

variable "end_to_end_tls" {
  description = "Speak HTTPS to targets as well, so TLS covers the ALB->task hop inside the private tier. Requires the application container to terminate TLS on target_port (a self-signed certificate works — ALB does not validate target certificates). Off by default because it imposes a requirement on the app image the infrastructure cannot meet for it."
  type        = bool
  default     = false
}

variable "health_check_path" {
  description = "HTTP path for target health checks. Make sure it needs no auth and touches no PHI."
  type        = string
  default     = "/health"
}

variable "enable_waf" {
  description = "Attach a WAFv2 web ACL with the AWS Common and KnownBadInputs managed rule groups. Not a Security Rule requirement — defense-in-depth for internet-facing PHI APIs, recommended and ~$10+/mo."
  type        = bool
  default     = false
}

variable "waf_logs_kms_key_arn" {
  description = "ARN of the logs-purpose CMK encrypting the WAF log group (used only when enable_waf = true). Null leaves the group CloudWatch-default encrypted."
  type        = string
  default     = null
}

variable "waf_log_retention_days" {
  description = "Retention for WAF logs (used only when enable_waf = true). Defaults to six years — the documentation-retention convention (see docs/hipaa-principles.md §3)."
  type        = number
  default     = 2192

  validation {
    condition     = contains([365, 400, 545, 731, 1096, 1827, 2192, 2557, 2922, 3288, 3653], var.waf_log_retention_days)
    error_message = "WAF logs are 164.312(b) audit evidence; retention below one year is not defensible, and CloudWatch only accepts specific values. Use one of: 365, 400, 545, 731, 1096, 1827, 2192, 2557, 2922, 3288, 3653."
  }
}

variable "enable_deletion_protection" {
  description = "Protect the ALB from deletion. Default true: deleting the edge of a PHI service should take two steps. Set false for disposable environments."
  type        = bool
  default     = true
}

variable "access_logs_expiration_days" {
  description = "Days before ALB access-log objects expire. Defaults to six years — the documentation-retention convention (see docs/hipaa-principles.md §3)."
  type        = number
  default     = 2192

  validation {
    condition     = var.access_logs_expiration_days >= 365
    error_message = "ALB access logs are 164.312(b) audit evidence; retaining less than one year is not defensible."
  }
}

variable "test_mode" {
  description = "Ephemeral test stacks ONLY — never production. Turns deletion protection off regardless of enable_deletion_protection and sets force_destroy on the access-log bucket, so `terraform destroy` removes the edge and its 164.312(b) access logs cleanly and unrecoverably (ADR-0005)."
  type        = bool
  default     = false
}

variable "tags" {
  description = "Tags merged into every taggable resource."
  type        = map(string)
  default     = {}
}
