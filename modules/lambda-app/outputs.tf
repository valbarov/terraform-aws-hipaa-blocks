output "function_name" {
  description = "Name of the function."
  value       = aws_lambda_function.this.function_name
}

output "function_arn" {
  description = "ARN of the function — e.g. a secrets block's rotation_lambda_arn, or the target of an S3 notification or event source mapping."
  # format() marks the value as known to be non-null even before apply, so
  # a block that gates count on "this input != null" (backup, secrets) can
  # plan when the topic/function is created in the same apply.
  value = format("%s", aws_lambda_function.this.arn)
}

output "invoke_arn" {
  description = "Invoke ARN, for API Gateway integrations."
  value       = aws_lambda_function.this.invoke_arn
}

output "role_name" {
  description = "Name of the function's execution role. It carries only logging, VPC, DLQ, key, and listed-secret grants; attach your function's own data access here in your root module."
  value       = aws_iam_role.this.name
}

output "role_arn" {
  description = "ARN of the function's execution role (e.g. for a secrets block's reader_principal_arns)."
  value       = aws_iam_role.this.arn
}

output "security_group_id" {
  description = "Security group of the function — list it in rds-postgres or elasticache-valkey allowed_security_group_ids."
  value       = aws_security_group.this.id
}

output "dead_letter_queue_arn" {
  description = "ARN of the CMK-encrypted dead-letter queue for failed asynchronous invocations."
  value       = aws_sqs_queue.dlq.arn
}
