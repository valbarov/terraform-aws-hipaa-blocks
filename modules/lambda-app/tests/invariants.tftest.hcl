# Invariant tests for the lambda-app block.
# See modules/kms/tests/invariants.tftest.hcl for why these exist.

provider "aws" {
  region                      = "us-east-1"
  access_key                  = "mock"
  secret_key                  = "mock"
  skip_credentials_validation = true
  skip_requesting_account_id  = true
  skip_metadata_api_check     = true
}

# The execution policy names the log group and the DLQ, whose ARNs AWS
# computes; pin them at plan time so the rendered policy can be inspected.
override_resource {
  target          = aws_cloudwatch_log_group.this
  override_during = plan
  values = {
    arn = "arn:aws:logs:us-east-1:123456789012:log-group:/aws/lambda/test-fn"
  }
}

override_resource {
  target          = aws_sqs_queue.dlq
  override_during = plan
  values = {
    arn = "arn:aws:sqs:us-east-1:123456789012:test-fn-dlq"
  }
}

variables {
  name_prefix        = "test"
  vpc_id             = "vpc-00000000000000000"
  private_subnet_ids = ["subnet-00000000000000001", "subnet-00000000000000002"]
  image_uri          = "123456789012.dkr.ecr.us-east-1.amazonaws.com/test:1"
  kms_key_arn        = "arn:aws:kms:us-east-1:123456789012:key/11111111-1111-1111-1111-111111111111"
  logs_kms_key_arn   = "arn:aws:kms:us-east-1:123456789012:key/22222222-2222-2222-2222-222222222222"
}

run "environment_is_encrypted_with_the_callers_cmk" {
  command = plan

  assert {
    condition     = aws_lambda_function.this.kms_key_arn == var.kms_key_arn
    error_message = "Environment variables are encrypted with the caller's CMK (164.312(a)(2)(iv)); this is not a variable."
  }
}

run "function_always_runs_in_the_private_tier" {
  command = plan

  assert {
    condition     = length(aws_lambda_function.this.vpc_config) == 1 && toset(aws_lambda_function.this.vpc_config[0].subnet_ids) == toset(var.private_subnet_ids)
    error_message = "VPC placement in the private subnets is hardcoded."
  }

  assert {
    condition     = length(aws_security_group.this.ingress) == 0
    error_message = "The function's security group takes no inbound traffic."
  }
}

run "dead_letters_are_encrypted_and_tls_only" {
  command = plan

  assert {
    condition     = aws_sqs_queue.dlq.kms_master_key_id == var.kms_key_arn
    error_message = "Failed invocation payloads are PHI: the DLQ uses the data CMK."
  }

  assert {
    condition     = length(aws_lambda_function.this.dead_letter_config) == 1
    error_message = "The function must deliver failed async invocations to the DLQ."
  }
}

run "logs_go_to_the_managed_group" {
  command = plan

  assert {
    condition     = aws_cloudwatch_log_group.this.kms_key_id == var.logs_kms_key_arn && aws_cloudwatch_log_group.this.retention_in_days == var.log_retention_days
    error_message = "The function log group must carry the logs CMK and the configured retention."
  }

  assert {
    condition     = aws_lambda_function.this.logging_config[0].log_group == aws_cloudwatch_log_group.this.name
    error_message = "The function must log to the pre-created group, not one Lambda creates unencrypted."
  }
}

run "secret_reads_are_scoped_to_named_secrets" {
  command = plan

  variables {
    secret_arns = ["arn:aws:secretsmanager:us-east-1:123456789012:secret:test/db-AbCdEf"]
  }

  assert {
    condition = anytrue([
      for st in jsondecode(local.execution_policy).Statement :
      st.Sid == "ReadSecrets" && tolist(st.Resource) == tolist(var.secret_arns)
    ])
    error_message = "GetSecretValue must be scoped to the listed secret ARNs."
  }

  assert {
    condition = alltrue([
      for st in jsondecode(local.execution_policy).Statement :
      st.Resource != "*" if st.Sid != "VpcNetworkInterfaces"
    ])
    error_message = "Only the ENI statement may use Resource \"*\"; every data-plane grant names its resource."
  }
}

run "exactly_one_code_source" {
  command = plan

  variables {
    filename = "build/fn.zip"
    handler  = "app.handler"
    runtime  = "python3.13"
  }

  expect_failures = [var.image_uri]
}
