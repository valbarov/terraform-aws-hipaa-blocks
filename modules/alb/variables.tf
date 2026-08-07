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

variable "tags" {
  description = "Tags merged into every taggable resource."
  type        = map(string)
  default     = {}
}
