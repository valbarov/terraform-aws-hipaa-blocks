output "cloudtrail_arn" {
  description = "The account audit trail."
  value       = module.baseline.cloudtrail_arn
}

output "audit_bucket" {
  description = "Where CloudTrail and Config deliver."
  value       = module.baseline.audit_bucket_id
}

output "logs_key_arn" {
  description = "The logs CMK, if workload stacks in this account want to share it."
  value       = module.kms.key_arns["logs"]
}
