output "alb_dns_name" {
  description = "Point your domain's alias record here."
  value       = module.alb.alb_dns_name
}

output "app_task_role_name" {
  description = "Attach your app's least-privilege IAM policies to this role."
  value       = module.app.task_role_name
}

output "db_endpoint" {
  description = "PostgreSQL endpoint (private; reachable only from the app's security group)."
  value       = module.db.endpoint
}

output "backup_vault_arn" {
  description = "Where the recovery points live."
  value       = module.backup.vault_arn
}
