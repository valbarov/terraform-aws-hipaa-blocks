output "primary_endpoint_address" {
  description = "Primary endpoint hostname. Connect with TLS on port 6379 as app_user_name, using an IAM auth token as the password."
  value       = aws_elasticache_replication_group.this.primary_endpoint_address
}

output "reader_endpoint_address" {
  description = "Reader endpoint hostname (spreads reads across replicas)."
  value       = aws_elasticache_replication_group.this.reader_endpoint_address
}

output "port" {
  description = "Port the cache listens on."
  value       = aws_elasticache_replication_group.this.port
}

output "replication_group_id" {
  description = "Replication group ID (the IAM auth token is signed for this name)."
  value       = aws_elasticache_replication_group.this.id
}

output "app_user_name" {
  description = "Name of the IAM-authenticated user the application connects as."
  value       = aws_elasticache_user.app.user_name
}

output "security_group_id" {
  description = "Security group protecting the cache."
  value       = aws_security_group.this.id
}

output "connect_policy_json" {
  description = "IAM policy JSON allowing elasticache:Connect as the app user. Attach it to the client's role in your root module (e.g. aws_iam_role_policy on ecs-app's task_role_name)."
  value       = local.connect_policy
}
