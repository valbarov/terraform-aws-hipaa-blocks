output "alb_dns_name" {
  description = "Point your domain's alias record here."
  value       = module.alb.alb_dns_name
}

output "documents_bucket" {
  description = "The PHI documents bucket."
  value       = module.documents.bucket_id
}

output "app_task_role_name" {
  description = "The app's IAM role — documents access is already attached; add the rest of your app's policies here."
  value       = module.app.task_role_name
}

output "db_endpoint" {
  description = "PostgreSQL endpoint (private)."
  value       = module.db.endpoint
}

output "waf_web_acl_arn" {
  description = "The WAF in front of the ALB."
  value       = module.alb.waf_web_acl_arn
}
