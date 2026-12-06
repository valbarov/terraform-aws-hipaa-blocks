variable "name_prefix" {
  description = "Prefix for all resource names. The function is named <name_prefix>-<function_purpose>."
  type        = string
}

variable "function_purpose" {
  description = "Short slug for what the function does (e.g. \"intake\", \"rotator\"). Keep PHI out of it."
  type        = string
  default     = "fn"
}

variable "description" {
  description = "Function description."
  type        = string
  default     = null
}

variable "vpc_id" {
  description = "VPC the function runs in (from the network block)."
  type        = string
}

variable "private_subnet_ids" {
  description = "Private-tier subnet IDs (from the network block). VPC placement is not a variable: it is how the function reaches the data tier, and it keeps its traffic under flow logs and endpoint policies."
  type        = list(string)

  validation {
    condition     = length(var.private_subnet_ids) >= 2
    error_message = "Provide private subnets in at least two AZs so the function survives an AZ outage."
  }
}

variable "image_uri" {
  description = "Container image URI (ECR). Set exactly one of image_uri, s3_bucket + s3_key, or filename."
  type        = string
  default     = null

  validation {
    condition = (
      (var.image_uri != null ? 1 : 0) +
      (var.s3_bucket != null ? 1 : 0) +
      (var.filename != null ? 1 : 0)
    ) == 1
    error_message = "Set exactly one code source: image_uri, s3_bucket (with s3_key), or filename."
  }
}

variable "s3_bucket" {
  description = "S3 bucket holding the deployment zip (with s3_key)."
  type        = string
  default     = null
}

variable "s3_key" {
  description = "S3 key of the deployment zip (with s3_bucket)."
  type        = string
  default     = null

  validation {
    condition     = (var.s3_bucket == null) == (var.s3_key == null)
    error_message = "s3_bucket and s3_key go together."
  }
}

variable "filename" {
  description = "Path to a local deployment zip."
  type        = string
  default     = null
}

variable "source_code_hash" {
  description = "Base64 SHA-256 of the package, so a changed zip redeploys (e.g. filebase64sha256(\"build/fn.zip\")). Not needed for images."
  type        = string
  default     = null
}

variable "handler" {
  description = "Handler for zip packages (e.g. \"app.handler\"). Ignored for images."
  type        = string
  default     = null

  validation {
    condition     = var.image_uri != null || var.handler != null
    error_message = "Zip packages need a handler."
  }
}

variable "runtime" {
  description = "Runtime for zip packages (e.g. \"python3.13\"). Ignored for images. Pick a runtime with time left before its deprecation date: a deprecated runtime stops receiving security patches (164.308(a)(5))."
  type        = string
  default     = null

  validation {
    condition     = var.image_uri != null || var.runtime != null
    error_message = "Zip packages need a runtime."
  }
}

variable "architecture" {
  description = "Instruction set: x86_64 or arm64."
  type        = string
  default     = "x86_64"

  validation {
    condition     = contains(["x86_64", "arm64"], var.architecture)
    error_message = "architecture must be x86_64 or arm64."
  }
}

variable "memory_size" {
  description = "Memory in MB. Sizing is operational, not compliance."
  type        = number
  default     = 512
}

variable "timeout" {
  description = "Timeout in seconds."
  type        = number
  default     = 30
}

variable "reserved_concurrent_executions" {
  description = "Concurrency reserved for (and capping) the function. Null leaves it unreserved."
  type        = number
  default     = null
}

variable "code_signing_config_arn" {
  description = "Code signing configuration ARN. When set, Lambda refuses packages not signed by your trusted profiles (164.312(c)(1) integrity of the code that handles PHI)."
  type        = string
  default     = null
}

variable "environment" {
  description = "Plain environment variables (name => value), encrypted at rest with kms_key_arn. NEVER put secret values here — they show in GetFunctionConfiguration output and the console; put the secret's ARN here and grant it through secret_arns."
  type        = map(string)
  default     = {}
}

variable "secret_arns" {
  description = "Secrets Manager secret ARNs the function may read at runtime (e.g. from the secrets or rds-postgres blocks). Lambda has no native secret injection, so the function fetches them itself."
  type        = list(string)
  default     = []
}

variable "secrets_kms_key_arn" {
  description = "CMK encrypting the secrets in secret_arns, when it is not kms_key_arn."
  type        = string
  default     = null
}

variable "kms_key_arn" {
  description = "ARN of the data-purpose CMK (from the kms block) encrypting environment variables and the dead-letter queue."
  type        = string
}

variable "logs_kms_key_arn" {
  description = "ARN of the logs-purpose CMK (from the kms block) encrypting the function's log group."
  type        = string
}

variable "log_retention_days" {
  description = "Retention for function logs. Defaults to six years — the documentation-retention convention (see docs/hipaa-principles.md §3)."
  type        = number
  default     = 2192

  validation {
    condition     = contains([365, 400, 545, 731, 1096, 1827, 2192, 2557, 2922, 3288, 3653], var.log_retention_days)
    error_message = "Function logs are 164.312(b) evidence; retention below one year is not defensible, and CloudWatch only accepts specific values. Use one of: 365, 400, 545, 731, 1096, 1827, 2192, 2557, 2922, 3288, 3653."
  }
}

variable "tags" {
  description = "Tags merged into every taggable resource."
  type        = map(string)
  default     = {}
}
