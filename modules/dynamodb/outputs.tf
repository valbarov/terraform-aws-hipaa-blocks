output "table_name" {
  description = "Name of the table."
  value       = aws_dynamodb_table.this.name
}

output "table_arn" {
  description = "ARN of the table — scope your application role's dynamodb:* grants to this (and \"<arn>/index/*\" for index queries)."
  value       = aws_dynamodb_table.this.arn
}

output "stream_arn" {
  description = "ARN of the table's stream, or null when streams are off."
  value       = var.stream_view_type != null ? aws_dynamodb_table.this.stream_arn : null
}
