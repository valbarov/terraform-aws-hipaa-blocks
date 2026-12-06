output "intake_bucket" {
  description = "The PHI intake bucket. Uploads go under uploads/."
  value       = module.intake.bucket_id
}

output "documents_table" {
  description = "The metadata table."
  value       = module.documents.table_name
}

output "processor_function_name" {
  description = "The processing function."
  value       = module.processor.function_name
}

output "processor_dead_letter_queue_arn" {
  description = "Failed processing events land here (CMK-encrypted, 14 days)."
  value       = module.processor.dead_letter_queue_arn
}

output "uploader_policy_json" {
  description = "Attach to the role that issues presigned upload URLs (e.g. your API's task role)."
  value       = data.aws_iam_policy_document.uploader.json
}
