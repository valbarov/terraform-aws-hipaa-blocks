# Invariant tests for the rds-postgres block.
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

run "storage_encryption_is_not_optional" {
  command = plan

  assert {
    condition     = aws_db_instance.this.storage_encrypted
    error_message = "storage_encrypted is a hardcoded invariant (164.312(a)(2)(iv)). There is no unencrypted variant of this block."
  }

  assert {
    condition     = aws_db_instance.this.kms_key_id == var.kms_key_arn
    error_message = "The instance must be encrypted with the caller's CMK, not an AWS-managed key — key access is itself the auditable, revocable control."
  }
}

run "there_is_no_public_path_to_phi" {
  command = plan

  assert {
    condition     = aws_db_instance.this.publicly_accessible == false
    error_message = "publicly_accessible is a hardcoded false (164.312(a)(1)). Never expose it as a variable."
  }
}

run "deletion_takes_two_deliberate_steps" {
  command = plan

  assert {
    condition     = aws_db_instance.this.deletion_protection
    error_message = "deletion_protection is a hardcoded invariant (164.312(c)(1))."
  }

  assert {
    condition     = aws_db_instance.this.skip_final_snapshot == false
    error_message = "A final snapshot must be taken on destroy; skipping it makes deletion unrecoverable."
  }

  assert {
    condition     = aws_db_instance.this.delete_automated_backups == false
    error_message = "Automated backups must survive instance deletion (164.308(a)(7)(ii)(A))."
  }

  assert {
    condition     = var.test_mode == false
    error_message = "test_mode must default to false: destroy friction is the production default (ADR-0005)."
  }
}

# ADR-0005: the single sanctioned escape hatch. It must invert all three
# deletion frictions at once — a flag that removes only part of them leaves
# destroy blocked anyway, and gets worked around by hand-editing state or the
# console, which is worse than the flag existing.
run "test_mode_makes_destroy_clean" {
  command = plan

  variables {
    test_mode = true
  }

  assert {
    condition = (
      aws_db_instance.this.deletion_protection == false &&
      aws_db_instance.this.skip_final_snapshot == true &&
      aws_db_instance.this.delete_automated_backups == true
    )
    error_message = "test_mode must remove all three deletion frictions together (ADR-0005); a partial unlock still blocks destroy."
  }
}

run "engines_stay_patched" {
  command = plan

  assert {
    condition     = aws_db_instance.this.auto_minor_version_upgrade
    error_message = "auto_minor_version_upgrade is hardcoded: unpatched engines are 164.308(a)(5) findings."
  }
}

run "credentials_are_managed_and_never_in_state" {
  command = plan

  assert {
    condition     = aws_db_instance.this.manage_master_user_password == true
    error_message = "The master credential must be RDS-managed (164.312(d)) so it never lands in state, code, or tfvars."
  }

  assert {
    condition     = aws_db_instance.this.master_user_secret_kms_key_id == var.kms_key_arn
    error_message = "The managed master secret must be encrypted with the caller's CMK."
  }
}

run "plaintext_connections_are_refused_at_the_engine" {
  command = plan

  assert {
    condition = anytrue([
      for p in aws_db_parameter_group.this.parameter :
      p.name == "rds.force_ssl" && p.value == "1"
    ])
    error_message = "rds.force_ssl = 1 is the 164.312(e)(1) control that does not depend on every client remembering sslmode=require."
  }

  assert {
    condition = alltrue([
      for name in ["log_connections", "log_disconnections"] :
      anytrue([for p in aws_db_parameter_group.this.parameter : p.name == name && p.value == "1"])
    ])
    error_message = "Connection and disconnection logging are the 164.312(b) connection-level audit trail."
  }
}

# Regression guard: every exported log stream needs a log group created here.
# Any stream RDS has to create for itself arrives with AWS-owned encryption and
# "Never expire" retention — outside the CMK boundary and outside the retention
# convention. This is exactly how the `upgrade` stream was missed.
run "every_exported_log_stream_has_a_managed_group" {
  command = plan

  assert {
    condition = length(setsubtract(
      toset(aws_db_instance.this.enabled_cloudwatch_logs_exports),
      toset([
        reverse(split("/", aws_cloudwatch_log_group.postgresql.name))[0],
        reverse(split("/", aws_cloudwatch_log_group.upgrade.name))[0],
      ])
    )) == 0
    error_message = "An exported log stream has no pre-created log group, so RDS will create it unencrypted with infinite retention. Add an aws_cloudwatch_log_group for it."
  }

  assert {
    condition = alltrue([
      for g in [aws_cloudwatch_log_group.postgresql, aws_cloudwatch_log_group.upgrade] :
      g.kms_key_id == var.logs_kms_key_arn && g.retention_in_days == var.log_retention_days
    ])
    error_message = "Both exported log groups must carry the logs CMK and the configured retention."
  }
}

# Access is deny-by-default and identity-attached: there is no CIDR option on
# purpose (164.312(a)(1)). A CIDR rule appearing here means someone added one.
run "database_ingress_is_security_group_scoped_only" {
  command = plan

  assert {
    condition = alltrue([
      for r in aws_vpc_security_group_ingress_rule.clients :
      r.referenced_security_group_id != null && r.cidr_ipv4 == null && r.cidr_ipv6 == null
    ])
    error_message = "PostgreSQL ingress must reference client security groups, never CIDR ranges."
  }

  assert {
    condition = alltrue([
      for r in aws_vpc_security_group_ingress_rule.clients :
      r.from_port == 5432 && r.to_port == 5432
    ])
    error_message = "Ingress must be scoped to the PostgreSQL port alone."
  }
}

run "monitoring_role_trust_is_scoped_to_this_account" {
  command = plan

  assert {
    condition     = strcontains(data.aws_iam_policy_document.monitoring_assume.json, "aws:SourceAccount")
    error_message = "The RDS monitoring role's trust policy needs an aws:SourceAccount condition (confused-deputy guard)."
  }
}
