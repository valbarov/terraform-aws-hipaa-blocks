output "vault_arn" {
  description = "ARN of the backup vault — also usable as another region's cross_region_destination_vault_arn."
  value       = aws_backup_vault.this.arn
}

output "vault_name" {
  description = "Name of the backup vault."
  value       = aws_backup_vault.this.name
}

output "plan_id" {
  description = "ID of the backup plan."
  value       = aws_backup_plan.this.id
}

output "backup_role_arn" {
  description = "ARN of the IAM role AWS Backup assumes."
  value       = aws_iam_role.backup.arn
}
