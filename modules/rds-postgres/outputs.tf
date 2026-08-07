output "endpoint" {
  description = "Connection endpoint (host:port)."
  value       = aws_db_instance.this.endpoint
}

output "address" {
  description = "Hostname of the instance."
  value       = aws_db_instance.this.address
}

output "port" {
  description = "PostgreSQL port."
  value       = aws_db_instance.this.port
}

output "db_name" {
  description = "Name of the initial database."
  value       = aws_db_instance.this.db_name
}

output "security_group_id" {
  description = "Security group protecting the instance."
  value       = aws_security_group.this.id
}

output "master_user_secret_arn" {
  description = "ARN of the RDS-managed master secret in Secrets Manager — wire into ecs-app's secrets to inject credentials without plaintext."
  value       = aws_db_instance.this.master_user_secret[0].secret_arn
}

output "db_instance_arn" {
  description = "ARN of the instance (tagged backup=true for the backup block's selection)."
  value       = aws_db_instance.this.arn
}
