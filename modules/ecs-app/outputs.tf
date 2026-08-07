output "cluster_name" {
  description = "Name of the ECS cluster."
  value       = aws_ecs_cluster.this.name
}

output "cluster_arn" {
  description = "ARN of the ECS cluster."
  value       = aws_ecs_cluster.this.arn
}

output "service_name" {
  description = "Name of the ECS service."
  value       = aws_ecs_service.this.name
}

output "service_security_group_id" {
  description = "Security group of the tasks — wire into rds-postgres's allowed_security_group_ids."
  value       = aws_security_group.service.id
}

output "task_role_name" {
  description = "Name of the application task role — attach your app's least-privilege policies to it in your root module."
  value       = aws_iam_role.task.name
}

output "task_role_arn" {
  description = "ARN of the application task role."
  value       = aws_iam_role.task.arn
}

output "log_group_name" {
  description = "Container log group name."
  value       = aws_cloudwatch_log_group.app.name
}
