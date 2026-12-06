output "secret_arns" {
  description = "Map of key => secret ARN. Wire entries into ecs-app's secrets input (name => ARN) to inject values without plaintext."
  value       = { for k, s in aws_secretsmanager_secret.this : k => s.arn }
}

output "secret_names" {
  description = "Map of key => secret name (<name_prefix>/<key>), for setting the first value out of band."
  value       = { for k, s in aws_secretsmanager_secret.this : k => s.name }
}

output "rotation_function_policy_json" {
  description = "IAM policy JSON the rotation function's role needs: read, write, and restage exactly the rotated secrets, plus use of the secrets' key. Attach it to the function role in your root module (for a lambda-app function: aws_iam_role_policy on its role_name). Null when no secret has a rotation function."
  value       = local.rotation_function_policy
}
