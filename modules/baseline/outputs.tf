output "cloudtrail_arn" {
  description = "ARN of the account audit trail."
  value       = aws_cloudtrail.this.arn
}

output "audit_bucket_id" {
  description = "Name of the audit-log bucket (CloudTrail + Config delivery)."
  value       = aws_s3_bucket.audit.id
}

output "audit_bucket_arn" {
  description = "ARN of the audit-log bucket."
  value       = aws_s3_bucket.audit.arn
}

output "config_recorder_id" {
  description = "ID of the AWS Config configuration recorder."
  value       = aws_config_configuration_recorder.this.id
}

output "guardduty_detector_id" {
  description = "ID of the GuardDuty detector, or null when enable_guardduty = false."
  value       = var.enable_guardduty ? aws_guardduty_detector.this[0].id : null
}
