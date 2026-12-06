variable "name_prefix" {
  description = "Prefix for all resource names."
  type        = string
}

variable "vpc_cidr" {
  description = "CIDR block for the VPC. Must be at least a /20 so the three subnet tiers can be carved."
  type        = string
  default     = "10.0.0.0/16"

  validation {
    condition     = can(cidrhost(var.vpc_cidr, 0)) && tonumber(split("/", var.vpc_cidr)[1]) <= 20
    error_message = "vpc_cidr must be a valid IPv4 CIDR of /20 or larger."
  }
}

variable "az_count" {
  description = "Number of availability zones to span when availability_zones is not set. The floor of 2 exists because a single-AZ deployment cannot honor the 164.308(a)(7)(ii)(B) disaster recovery expectation for infrastructure that is trivially multi-AZ-able."
  type        = number
  default     = 2

  validation {
    condition     = var.az_count >= 2 && var.az_count <= 4
    error_message = "az_count must be between 2 (the DR floor) and 4."
  }
}

variable "availability_zones" {
  description = "Exact availability zone names to span, in order (e.g. [\"us-east-1a\", \"us-east-1b\"]). When set, these zones are used as given, their number is the AZ count, and az_count is ignored. Empty (the default) picks the first az_count zones the region reports as available - convenient for a first deploy, but that pick can move when the list changes (a zone added, or one impaired at plan time), and a moved pick replans every subnet. Pin the zones for any stack that will hold PHI."
  type        = list(string)
  default     = []

  validation {
    condition     = length(var.availability_zones) == 0 || (length(var.availability_zones) >= 2 && length(var.availability_zones) <= 4)
    error_message = "availability_zones must be empty or name between 2 (the DR floor) and 4 zones."
  }

  validation {
    condition     = length(distinct(var.availability_zones)) == length(var.availability_zones)
    error_message = "availability_zones must not name the same zone twice: a repeated zone would pass the 2-AZ floor on paper while spanning one zone."
  }
}

variable "enable_nat_gateway" {
  description = "Provision NAT for private-subnet egress. Disable only for fully endpoint-served workloads with no internet egress at all — which is also the strongest posture."
  type        = bool
  default     = true
}

variable "nat_gateway_per_az" {
  description = "One NAT gateway per AZ (higher availability) instead of a single shared one (lower cost). Egress availability is an operational choice, not a compliance one."
  type        = bool
  default     = false
}

variable "interface_endpoints" {
  description = "AWS services to reach via private interface endpoints instead of public endpoints over NAT. The default set covers what the other blocks need; add e.g. \"sqs\" or \"events\" as your app requires."
  type        = set(string)
  default     = ["ecr.api", "ecr.dkr", "logs", "secretsmanager", "kms", "ssm"]
}

variable "restrict_s3_endpoint_to_account_buckets" {
  description = "Additionally deny, at the S3 gateway endpoint, any request for a bucket outside this account — closing the private-path exfiltration route a compromised task would otherwise have (164.312(a)(1)). Off by default because it can break legitimate reads of AWS- or vendor-owned buckets: ECR's image-layer bucket is carved out automatically, but package mirrors, SSM agent downloads, or third-party data feeds served from S3 are not. Turn it on, then add carve-outs as your image needs them."
  type        = bool
  default     = false
}

variable "enable_dynamodb_endpoint" {
  description = "Add a DynamoDB gateway endpoint (no charge) on the private and data route tables, with the same this-account-only policy as the other endpoints. Turn it on when you use the dynamodb block, so table traffic stays on the AWS backbone and works without NAT."
  type        = bool
  default     = false
}

variable "flow_logs_kms_key_arn" {
  description = "ARN of the logs-purpose CMK (from the kms block) encrypting the flow-log group."
  type        = string
}

variable "log_retention_days" {
  description = "Retention for VPC flow logs. Defaults to six years — the documentation-retention convention, not a literal HIPAA log mandate (see docs/hipaa-principles.md §3)."
  type        = number
  default     = 2192

  validation {
    condition     = contains([365, 400, 545, 731, 1096, 1827, 2192, 2557, 2922, 3288, 3653], var.log_retention_days)
    error_message = "Flow logs are 164.312(b) audit evidence; retention below one year is not defensible, and CloudWatch only accepts specific values. Use one of: 365, 400, 545, 731, 1096, 1827, 2192, 2557, 2922, 3288, 3653."
  }
}

variable "tags" {
  description = "Tags merged into every taggable resource."
  type        = map(string)
  default     = {}
}
