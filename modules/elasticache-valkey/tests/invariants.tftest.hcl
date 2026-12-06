# Invariant tests for the elasticache-valkey block.
# See modules/kms/tests/invariants.tftest.hcl for why these exist.

provider "aws" {
  region                      = "us-east-1"
  access_key                  = "mock"
  secret_key                  = "mock"
  skip_credentials_validation = true
  skip_requesting_account_id  = true
  skip_metadata_api_check     = true
}

override_data {
  target = data.aws_caller_identity.current
  values = {
    account_id = "123456789012"
  }
}

variables {
  name_prefix                = "test"
  vpc_id                     = "vpc-00000000000000000"
  data_subnet_ids            = ["subnet-00000000000000001", "subnet-00000000000000002"]
  allowed_security_group_ids = ["sg-00000000000000001"]
  kms_key_arn                = "arn:aws:kms:us-east-1:123456789012:key/11111111-1111-1111-1111-111111111111"
  logs_kms_key_arn           = "arn:aws:kms:us-east-1:123456789012:key/22222222-2222-2222-2222-222222222222"
}

run "encryption_at_rest_and_in_transit_is_not_optional" {
  command = plan

  assert {
    condition     = aws_elasticache_replication_group.this.at_rest_encryption_enabled && aws_elasticache_replication_group.this.kms_key_id == var.kms_key_arn
    error_message = "At-rest encryption with the caller's CMK is hardcoded (164.312(a)(2)(iv))."
  }

  assert {
    condition     = aws_elasticache_replication_group.this.transit_encryption_enabled && aws_elasticache_replication_group.this.transit_encryption_mode == "required"
    error_message = "TLS is hardcoded and required, with no preferred-mode plaintext fallback (164.312(e)(1))."
  }
}

run "clients_authenticate_with_iam_not_a_shared_password" {
  command = plan

  assert {
    condition     = aws_elasticache_user.app.authentication_mode[0].type == "iam"
    error_message = "The application user authenticates with IAM (164.312(d)); a password would sit in state."
  }

  assert {
    condition     = aws_elasticache_replication_group.this.auth_token == null
    error_message = "No shared AUTH token: identity comes from the IAM-auth user group."
  }

  assert {
    condition     = length(aws_elasticache_replication_group.this.user_group_ids) == 1
    error_message = "The replication group must enforce the RBAC user group."
  }
}

run "engines_stay_patched" {
  command = plan

  assert {
    condition     = aws_elasticache_replication_group.this.auto_minor_version_upgrade == "true"
    error_message = "auto_minor_version_upgrade is hardcoded: unpatched engines are 164.308(a)(5) findings."
  }
}

run "logs_are_encrypted_and_retained" {
  command = plan

  assert {
    condition = alltrue([
      for g in [aws_cloudwatch_log_group.slow, aws_cloudwatch_log_group.engine] :
      g.kms_key_id == var.logs_kms_key_arn && g.retention_in_days == var.log_retention_days
    ])
    error_message = "Both cache log groups must carry the logs CMK and the configured retention."
  }

  assert {
    condition     = length(aws_elasticache_replication_group.this.log_delivery_configuration) == 2
    error_message = "Slow and engine logs must both be delivered to the managed groups."
  }
}

run "cache_ingress_is_security_group_scoped_only" {
  command = plan

  assert {
    condition = alltrue([
      for r in aws_vpc_security_group_ingress_rule.clients :
      r.referenced_security_group_id != null && r.cidr_ipv4 == null && r.cidr_ipv6 == null && r.from_port == 6379 && r.to_port == 6379
    ])
    error_message = "Cache ingress must reference client security groups on 6379 only, never CIDR ranges."
  }
}

run "replicas_bring_failover" {
  command = plan

  assert {
    condition     = aws_elasticache_replication_group.this.automatic_failover_enabled && aws_elasticache_replication_group.this.multi_az_enabled
    error_message = "With the default two nodes, automatic failover and Multi-AZ are on."
  }
}

run "engines_without_iam_auth_are_refused" {
  command = plan

  variables {
    engine_version = "7.1"
  }

  expect_failures = [var.engine_version]
}
