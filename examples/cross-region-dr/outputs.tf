output "primary_vault_arn" {
  description = "Backup vault in the primary region."
  value       = module.backup.vault_arn
}

output "dr_vault_arn" {
  description = "Backup vault in the recovery region — where restores start after a regional loss."
  value       = module.backup_dr.vault_arn
}

output "dr_data_key_arn" {
  description = "Data CMK in the recovery region, for the restored database and buckets."
  value       = module.kms_dr.key_arns["data"]
}

output "db_endpoint" {
  description = "PostgreSQL endpoint (private) in the primary region."
  value       = module.db.endpoint
}

output "app_security_group_id" {
  description = "Attach to the application tasks allowed to reach the database."
  value       = aws_security_group.app.id
}
