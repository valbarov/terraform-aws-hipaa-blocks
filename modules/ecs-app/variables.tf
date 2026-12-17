variable "name_prefix" {
  description = "Prefix for all resource names."
  type        = string
}

variable "vpc_id" {
  description = "VPC to place the service in (from the network block)."
  type        = string
}

variable "private_subnet_ids" {
  description = "Private-tier subnet IDs (from the network block). Tasks get no public IP — that is not a variable."
  type        = list(string)

  validation {
    condition     = length(var.private_subnet_ids) >= 2
    error_message = "Run tasks across at least two AZs (the 164.308(a)(7) DR floor)."
  }
}

variable "container_image" {
  description = "Container image URI (ECR recommended — the network block's ecr.* endpoints keep pulls private)."
  type        = string
}

variable "container_port" {
  description = "Port the application listens on."
  type        = number
  default     = 8080
}

variable "cpu" {
  description = "Task CPU units (Fargate sizes: 256, 512, 1024, ...)."
  type        = number
  default     = 512
}

variable "memory" {
  description = "Task memory in MiB (must pair with a valid Fargate CPU size)."
  type        = number
  default     = 1024
}

variable "desired_count" {
  description = "Number of task replicas. The floor of 2 keeps the service alive through single-AZ impairment and deployments."
  type        = number
  default     = 2

  validation {
    condition     = var.desired_count >= 2
    error_message = "Run at least 2 replicas; a single task cannot honor the availability posture the rest of the stack assumes. (For dev stacks, weigh the saving against the drift from production shape.)"
  }
}

variable "environment" {
  description = "Plain environment variables (name => value). NEVER put secrets here — env vars appear in DescribeTaskDefinition output and console; use `secrets` instead."
  type        = map(string)
  default     = {}
}

variable "secrets" {
  description = "Secret environment variables (name => Secrets Manager secret ARN). Injected by ECS at start; values never appear in the task definition, state, or console. Wire rds-postgres's master_user_secret_arn here."
  type        = map(string)
  default     = {}
}

variable "secrets_kms_key_arn" {
  description = "ARN of the CMK encrypting the referenced secrets (the data key, for RDS-managed secrets), so the execution role can decrypt them. Required when `secrets` is non-empty."
  type        = string
  default     = null
}

variable "logs_kms_key_arn" {
  description = "ARN of the logs-purpose CMK (from the kms block) encrypting the container log group."
  type        = string
}

variable "log_retention_days" {
  description = "Retention for container logs. Defaults to six years — the documentation-retention convention (see docs/hipaa-principles.md §3)."
  type        = number
  default     = 2192

  validation {
    condition     = contains([365, 400, 545, 731, 1096, 1827, 2192, 2557, 2922, 3288, 3653], var.log_retention_days)
    error_message = "Container logs are 164.312(b) audit evidence; retention below one year is not defensible, and CloudWatch only accepts specific values. Use one of: 365, 400, 545, 731, 1096, 1827, 2192, 2557, 2922, 3288, 3653."
  }
}

variable "target_group_arn" {
  description = "ALB target group to register tasks with (from the alb block). Null for services without an edge (workers)."
  type        = string
  default     = null
}

variable "ingress_security_group_ids" {
  description = "Security groups allowed to reach container_port (e.g. [module.alb.alb_security_group_id]). Empty for workers, which accept no inbound traffic at all."
  type        = list(string)
  default     = []
}

variable "ingress_security_group_id" {
  description = "Deprecated: use ingress_security_group_ids. Works only when the security group already exists at plan time; an ID created in the same apply (the alb block's) fails with \"Invalid count argument\"."
  type        = string
  default     = null
}

variable "read_only_root_filesystem" {
  description = "Mount the container root filesystem read-only. Strong hardening default; disable only if the app must write outside a mounted volume, and prefer fixing the app."
  type        = bool
  default     = true
}

variable "enable_execute_command" {
  description = "Allow `aws ecs execute-command` shells into tasks. Off by default: an interactive shell in a PHI-handling container is an access event. When enabled, this block records it — session I/O goes to a CMK-encrypted log group (/ecs/<name_prefix>/exec) and the session channel is encrypted under the same key — and grants the task role the SSM messaging permissions the feature needs. What remains yours: deciding who may use it (an IAM condition on ecs:ExecuteCommand) and reading the sessions."
  type        = bool
  default     = false
}

variable "tags" {
  description = "Tags merged into every taggable resource."
  type        = map(string)
  default     = {}
}
