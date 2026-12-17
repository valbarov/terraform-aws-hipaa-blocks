# Invariant tests for the ecs-app block.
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
  name_prefix        = "test"
  vpc_id             = "vpc-00000000000000000"
  private_subnet_ids = ["subnet-00000000000000001", "subnet-00000000000000002"]
  container_image    = "123456789012.dkr.ecr.us-east-1.amazonaws.com/app:v1"
  logs_kms_key_arn   = "arn:aws:kms:us-east-1:123456789012:key/11111111-1111-1111-1111-111111111111"
}

run "tasks_never_get_a_public_address" {
  command = plan

  assert {
    condition     = one(aws_ecs_service.this.network_configuration).assign_public_ip == false
    error_message = "assign_public_ip is hardcoded false: tasks live behind the edge, never on it (164.312(a)(1))."
  }
}

run "container_logs_are_cmk_encrypted_and_retained" {
  command = plan

  assert {
    condition     = aws_cloudwatch_log_group.app.kms_key_id == var.logs_kms_key_arn
    error_message = "Container logs can contain PHI the app wrote; the group must carry the logs CMK."
  }

  assert {
    condition     = aws_cloudwatch_log_group.app.retention_in_days >= 365
    error_message = "Container logs are 164.312(b) audit evidence; retention below one year is not defensible."
  }
}

# Regression guard, same shape as rds-postgres: any log group an AWS feature
# creates for itself arrives with AWS-owned encryption, its own retention, and
# no state entry — so it survives destroy as a leftover. Container Insights is
# the one such producer in this block, and its group name is AWS's fixed
# convention tied to the cluster name.
run "container_insights_group_is_managed_not_improvised" {
  command = plan

  assert {
    condition     = aws_cloudwatch_log_group.container_insights.name == "/aws/ecs/containerinsights/${aws_ecs_cluster.this.name}/performance"
    error_message = "The pre-created Container Insights group must match AWS's fixed naming for the cluster, or the feature creates its own outside the CMK boundary and outside state."
  }

  assert {
    condition = (
      aws_cloudwatch_log_group.container_insights.kms_key_id == var.logs_kms_key_arn &&
      aws_cloudwatch_log_group.container_insights.retention_in_days == var.log_retention_days
    )
    error_message = "The Container Insights group must carry the logs CMK and the configured retention, like every other log group in this repo."
  }
}

# The execution role is ECS-the-service; the task role is the application.
# Collapsing them would let the app read its own injected secrets directly.
run "execution_and_task_identities_stay_separate" {
  command = plan

  assert {
    condition     = aws_iam_role.execution.name != aws_iam_role.task.name
    error_message = "The execution and task roles must remain distinct identities (164.312(a)(2)(i))."
  }

  # Role ARNs are unknown at plan; the distinct names above are the assertable
  # form of the same invariant.
  assert {
    condition     = endswith(aws_iam_role.execution.name, "-execution") && endswith(aws_iam_role.task.name, "-task")
    error_message = "The two roles must stay separately named so the execution/task split is legible in IAM."
  }
}

run "service_trust_is_scoped_to_this_account" {
  command = plan

  assert {
    condition     = strcontains(data.aws_iam_policy_document.tasks_assume.json, "aws:SourceAccount")
    error_message = "The ecs-tasks trust policy needs an aws:SourceAccount condition (confused-deputy guard)."
  }
}

run "hardening_defaults_hold" {
  command = plan

  assert {
    condition     = var.read_only_root_filesystem
    error_message = "The container root filesystem defaults to read-only; flipping the default weakens every consumer at once."
  }

  assert {
    condition     = var.enable_execute_command == false
    error_message = "ECS Exec must stay off by default — an interactive shell into a PHI container is opt-in, never inherited."
  }

  assert {
    condition = (
      one(aws_ecs_service.this.deployment_circuit_breaker).enable &&
      one(aws_ecs_service.this.deployment_circuit_breaker).rollback
    )
    error_message = "The deployment circuit breaker with rollback keeps a bad deploy from taking PHI access down."
  }
}

# With ECS Exec off there must be no exec log group and no SSM grant on the
# task role: the task role ships empty by design.
run "exec_off_leaves_no_exec_surface" {
  command = plan

  assert {
    condition     = length(aws_cloudwatch_log_group.exec) == 0
    error_message = "No exec log group should exist when ECS Exec is disabled."
  }

  assert {
    condition     = length(aws_iam_role_policy.task_exec) == 0
    error_message = "The task role must stay empty when ECS Exec is disabled."
  }
}

# Regression guard for the audit gap: enabling ECS Exec must also turn on
# session logging and channel encryption. AWS's default does neither, leaving
# only the ExecuteCommand API call in CloudTrail and no record of the session.
run "exec_on_is_logged_and_encrypted" {
  command = plan

  variables {
    enable_execute_command = true
  }

  assert {
    condition     = length(aws_cloudwatch_log_group.exec) == 1
    error_message = "Enabling ECS Exec must create the session log group."
  }

  assert {
    condition     = aws_cloudwatch_log_group.exec[0].kms_key_id == var.logs_kms_key_arn
    error_message = "The exec session log group must be CMK-encrypted."
  }

  assert {
    condition     = one(one(aws_ecs_cluster.this.configuration).execute_command_configuration).logging == "OVERRIDE"
    error_message = "ECS Exec sessions must log to the configured group, not AWS's best-effort DEFAULT (164.312(b))."
  }

  assert {
    condition     = one(one(aws_ecs_cluster.this.configuration).execute_command_configuration).kms_key_id == var.logs_kms_key_arn
    error_message = "The ECS Exec session channel must be encrypted with the logs CMK."
  }

  assert {
    condition     = one(one(one(aws_ecs_cluster.this.configuration).execute_command_configuration).log_configuration).cloud_watch_encryption_enabled
    error_message = "ECS Exec CloudWatch delivery must be encrypted."
  }

  assert {
    condition     = length(aws_iam_role_policy.task_exec) == 1
    error_message = "Enabling ECS Exec must grant the task role its SSM messaging permissions, or the feature fails at connect time and looks enabled."
  }
}

# Regression guard: the edge rule count must come from a list length, which is
# known at plan time even when the ALB security group is created in the same
# apply. A "!= null" test on one ID failed every first plan of the examples
# with "Invalid count argument" (found by the moto smoke test).
run "edge_ingress_is_one_sg_referenced_rule_per_listed_group" {
  command = plan

  variables {
    ingress_security_group_ids = ["sg-00000000000000011"]
  }

  assert {
    condition     = length(aws_vpc_security_group_ingress_rule.edge) == 1
    error_message = "Each listed edge security group gets exactly one ingress rule."
  }

  assert {
    condition = alltrue([
      for r in aws_vpc_security_group_ingress_rule.edge :
      r.referenced_security_group_id == "sg-00000000000000011" && r.cidr_ipv4 == null && r.from_port == var.container_port
    ])
    error_message = "Edge ingress references the edge security group on the container port, never a CIDR range."
  }
}

run "workers_accept_no_inbound_traffic" {
  command = plan

  assert {
    condition     = length(aws_vpc_security_group_ingress_rule.edge) == 0
    error_message = "With no edge security group, the service has no ingress rule at all."
  }
}
