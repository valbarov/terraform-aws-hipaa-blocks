# Invariant tests for the network block.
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

override_data {
  target = data.aws_availability_zones.available
  values = {
    names = ["us-east-1a", "us-east-1b", "us-east-1c", "us-east-1d"]
  }
}

variables {
  name_prefix           = "test"
  flow_logs_kms_key_arn = "arn:aws:kms:us-east-1:123456789012:key/11111111-1111-1111-1111-111111111111"
}

# The tier design IS the access control: the data tier's route table carries
# only the implicit local route, so a database there cannot reach the internet
# even with a wrong security group or a stolen credential.
#
# Route-table IDs are unknown until apply, so these assert on shape instead:
# exactly one egress route per private table and none anywhere else. A new
# route aimed at the data tier would have to arrive as an extra resource, and
# the counts below are what would move.
run "the_data_tier_routes_nowhere_but_the_vpc" {
  command = plan

  assert {
    condition     = length(aws_route.private_nat) == (var.enable_nat_gateway ? var.az_count : 0)
    error_message = "Egress routes must exist only for the private tier, one per AZ. A change here means a tier boundary moved (164.312(a)(1))."
  }

  assert {
    condition     = length(aws_route_table_association.data) == var.az_count
    error_message = "Every data subnet must be associated with the data route table, which carries only the implicit local route."
  }
}

run "no_subnet_auto_assigns_public_addresses" {
  command = plan

  assert {
    condition = alltrue(concat(
      [for s in aws_subnet.public : s.map_public_ip_on_launch == false],
      [for s in aws_subnet.private : s.map_public_ip_on_launch == false],
      [for s in aws_subnet.data : s.map_public_ip_on_launch == false],
    ))
    error_message = "map_public_ip_on_launch must stay false in every tier; the public tier hosts load balancers and NAT, not instances."
  }
}

run "flow_logs_capture_the_whole_picture" {
  command = plan

  assert {
    condition     = aws_flow_log.this.traffic_type == "ALL"
    error_message = "traffic_type = ALL is hardcoded: accepted-only or rejected-only halves the 164.312(b) network audit trail."
  }

  assert {
    condition     = aws_cloudwatch_log_group.flow_logs.kms_key_id == var.flow_logs_kms_key_arn
    error_message = "The flow-log group must be CMK-encrypted."
  }

  assert {
    condition     = strcontains(data.aws_iam_policy_document.flow_logs_assume.json, "aws:SourceAccount")
    error_message = "The flow-logs delivery role trust policy needs its aws:SourceAccount condition."
  }
}

# The endpoint security group is the only door into the interface endpoints,
# and PHI reaches S3, KMS, and Secrets Manager through them. TLS only, from
# inside the VPC only.
run "the_endpoint_security_group_admits_tls_from_the_vpc_only" {
  command = plan

  assert {
    condition = alltrue([
      for r in aws_security_group.vpc_endpoints.ingress :
      r.from_port == 443 && r.to_port == 443 && r.protocol == "tcp"
    ])
    error_message = "Interface endpoints must accept 443/tcp only (164.312(e)(1))."
  }

  assert {
    condition = alltrue([
      for r in aws_security_group.vpc_endpoints.ingress :
      r.cidr_blocks == tolist([var.vpc_cidr])
    ])
    error_message = "Endpoint ingress must come from the VPC CIDR alone, never a wider range."
  }
}

# An endpoint with no policy is open to any principal, any action, any
# resource — and endpoint traffic is invisible to the tier routing that
# constrains everything else.
run "every_endpoint_is_scoped_to_this_account" {
  command = plan

  assert {
    condition = alltrue([
      for e in aws_vpc_endpoint.interface : e.policy != null && e.policy != ""
    ])
    error_message = "Every interface endpoint must carry a policy; the default is any-principal/any-action/any-resource."
  }

  assert {
    condition     = aws_vpc_endpoint.s3_gateway.policy != null && aws_vpc_endpoint.s3_gateway.policy != ""
    error_message = "The S3 gateway endpoint must carry a policy."
  }

  assert {
    condition     = strcontains(data.aws_iam_policy_document.endpoint.json, "aws:PrincipalAccount")
    error_message = "The endpoint policy's account restriction is the control; without the condition the statement is a blanket allow."
  }
}

run "the_dynamodb_endpoint_is_opt_in_and_scoped" {
  command = plan

  assert {
    condition     = length(aws_vpc_endpoint.dynamodb_gateway) == 0
    error_message = "The DynamoDB endpoint is opt-in: existing stacks must see no change."
  }
}

run "the_dynamodb_endpoint_carries_the_account_policy" {
  command = plan

  variables {
    enable_dynamodb_endpoint = true
  }

  assert {
    condition     = jsondecode(aws_vpc_endpoint.dynamodb_gateway[0].policy) == jsondecode(data.aws_iam_policy_document.endpoint.json)
    error_message = "The DynamoDB gateway endpoint must carry the this-account-only endpoint policy."
  }
}

run "endpoints_reach_the_services_the_other_blocks_depend_on" {
  command = plan

  assert {
    condition = alltrue([
      for required in ["ecr.api", "ecr.dkr", "logs", "secretsmanager", "kms"] :
      contains(var.interface_endpoints, required)
    ])
    error_message = "Dropping one of these endpoints silently pushes that service's traffic (including PHI to S3/KMS/Secrets Manager) back onto NAT and public paths."
  }
}

run "the_az_floor_holds" {
  command = plan

  assert {
    condition     = length(aws_subnet.data) >= 2 && length(aws_subnet.private) >= 2
    error_message = "Two AZs is the 164.308(a)(7)(ii)(B) disaster-recovery floor for infrastructure this trivially multi-AZ-able."
  }
}

# availability_zones is the pin: the block must use exactly the zones it is
# given, in the order given, and must not fall back to whatever the region
# reports. The override above offers a/b/c/d; a pinned stack that still read
# that list would land in a and b.
run "pinned_zones_are_used_exactly_as_given" {
  command = plan

  variables {
    availability_zones = ["us-east-1d", "us-east-1b", "us-east-1c"]
  }

  assert {
    condition     = [for s in aws_subnet.data : s.availability_zone] == ["us-east-1d", "us-east-1b", "us-east-1c"]
    error_message = "Pinned zones must be used as given, in order. A reordered or rediscovered list replans subnets under a running stack."
  }

  assert {
    condition     = length(aws_subnet.public) == 3 && length(aws_subnet.private) == 3 && length(aws_subnet.data) == 3
    error_message = "With pinned zones, the number of zones is the AZ count in every tier; az_count must not apply."
  }

  assert {
    condition     = length(data.aws_availability_zones.available) == 0
    error_message = "A pinned stack must not read the region's zone list at all."
  }
}

# The new input must not become a way around the 2-AZ floor.
run "pinned_zones_cannot_go_below_the_az_floor" {
  command = plan

  variables {
    availability_zones = ["us-east-1a"]
  }

  expect_failures = [var.availability_zones]
}

run "pinned_zones_cannot_repeat_a_zone" {
  command = plan

  variables {
    availability_zones = ["us-east-1a", "us-east-1a"]
  }

  expect_failures = [var.availability_zones]
}
