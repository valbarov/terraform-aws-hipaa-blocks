output "key_arns" {
  description = "Map of purpose => key ARN. Wire these into every block that encrypts: data stores take key_arns[\"data\"], log-emitting blocks take key_arns[\"logs\"], the backup block takes key_arns[\"backup\"]."
  value       = { for purpose, key in aws_kms_key.this : purpose => key.arn }
}

output "key_ids" {
  description = "Map of purpose => key ID."
  value       = { for purpose, key in aws_kms_key.this : purpose => key.key_id }
}

output "alias_names" {
  description = "Map of purpose => key alias name."
  value       = { for purpose, alias in aws_kms_alias.this : purpose => alias.name }
}
