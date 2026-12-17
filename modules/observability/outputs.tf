output "sns_topic_arn" {
  description = "The security alert topic — subscribe your paging/chat integrations here."
  # format() marks the value as known to be non-null even before apply, so
  # a block that gates count on "this input != null" (backup, secrets) can
  # plan when the topic/function is created in the same apply.
  value = format("%s", aws_sns_topic.alerts.arn)
}

output "trail_log_group_arn" {
  description = "CloudWatch log group for trail events — wire into baseline's cloudtrail_cloudwatch_logs_group_arn."
  value       = aws_cloudwatch_log_group.trail.arn
}

output "trail_log_group_name" {
  description = "Name of the trail log group."
  value       = aws_cloudwatch_log_group.trail.name
}

output "trail_logs_role_arn" {
  description = "IAM role CloudTrail assumes to deliver events — wire into baseline's cloudtrail_cloudwatch_logs_role_arn."
  value       = aws_iam_role.trail.arn
}
