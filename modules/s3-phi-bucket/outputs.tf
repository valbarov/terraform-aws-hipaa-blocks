output "bucket_id" {
  description = "Name of the PHI bucket."
  value       = aws_s3_bucket.this.id
}

output "bucket_arn" {
  description = "ARN of the PHI bucket — scope your application role's s3:GetObject/PutObject to this."
  value       = aws_s3_bucket.this.arn
}

output "bucket_domain_name" {
  description = "Regional domain name of the PHI bucket."
  value       = aws_s3_bucket.this.bucket_regional_domain_name
}

output "access_logs_bucket_id" {
  description = "Name of the server-access-log bucket."
  value       = aws_s3_bucket.access_logs.id
}
