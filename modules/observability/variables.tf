variable "name_prefix" {
  description = "Prefix for all resource names."
  type        = string
}

variable "logs_kms_key_arn" {
  description = "ARN of the logs-purpose CMK (from the kms block) encrypting the trail log group and the SNS alert topic."
  type        = string
}

variable "log_retention_days" {
  description = "Retention for the CloudTrail CloudWatch log group. The metric filters only need recent events, but the group is still 164.312(b) audit evidence; defaults to six years like every other log surface (see docs/hipaa-principles.md §3)."
  type        = number
  default     = 2192

  validation {
    condition     = contains([365, 400, 545, 731, 1096, 1827, 2192, 2557, 2922, 3288, 3653], var.log_retention_days)
    error_message = "Retention below one year is not defensible for audit evidence, and CloudWatch only accepts specific values. Use one of: 365, 400, 545, 731, 1096, 1827, 2192, 2557, 2922, 3288, 3653."
  }
}

variable "alert_email" {
  description = "Email address subscribed to the alert topic (confirmation email must be accepted). Null skips the subscription — wire your own subscriber (PagerDuty, Slack via HTTPS, Lambda) to sns_topic_arn instead. An alarm nobody receives satisfies nothing."
  type        = string
  default     = null
}

variable "enable_guardduty_alerts" {
  description = "Route GuardDuty findings at or above the severity threshold to the alert topic via EventBridge."
  type        = bool
  default     = true
}

variable "guardduty_severity_threshold" {
  description = "Minimum GuardDuty finding severity routed to the alert topic (GuardDuty scale: 4 = medium, 7 = high, 8 = critical)."
  type        = number
  default     = 7

  validation {
    condition     = var.guardduty_severity_threshold >= 4 && var.guardduty_severity_threshold <= 8
    error_message = "Use a threshold between 4 (medium) and 8 (critical); alerting on low-severity findings trains people to ignore the topic."
  }
}

variable "enable_securityhub_alerts" {
  description = "Route CRITICAL and HIGH Security Hub findings to the alert topic via EventBridge."
  type        = bool
  default     = true
}

variable "tags" {
  description = "Tags merged into every taggable resource."
  type        = map(string)
  default     = {}
}
