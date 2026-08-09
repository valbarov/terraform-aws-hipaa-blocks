# Invariant tests for the alb block.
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
  name_prefix       = "test"
  vpc_id            = "vpc-00000000000000000"
  vpc_cidr          = "10.0.0.0/16"
  public_subnet_ids = ["subnet-00000000000000001", "subnet-00000000000000002"]
  certificate_arn   = "arn:aws:acm:us-east-1:123456789012:certificate/11111111-1111-1111-1111-111111111111"
}

# The edge is the one place ePHI meets the public internet. TLS 1.2 is the
# floor (164.312(e)(2)(ii)); this policy sets it with 1.3 preferred.
run "the_tls_floor_is_not_negotiable" {
  command = plan

  assert {
    condition     = aws_lb_listener.https.ssl_policy == "ELBSecurityPolicy-TLS13-1-2-2021-06"
    error_message = "The HTTPS listener's SSL policy is hardcoded to a TLS 1.2 floor with 1.3 preferred. Weakening it breaks 164.312(e)(2)(ii)."
  }

  assert {
    condition     = aws_lb_listener.https.protocol == "HTTPS" && aws_lb_listener.https.port == 443
    error_message = "The serving listener must be HTTPS on 443."
  }
}

# Port 80 exists only to redirect. Nothing may ever be served on it.
run "port_80_only_redirects" {
  command = plan

  assert {
    condition = alltrue([
      for a in aws_lb_listener.http_redirect.default_action : a.type == "redirect"
    ])
    error_message = "The port-80 listener must do nothing but redirect; serving content there would carry ePHI in plaintext (164.312(e)(1))."
  }

  assert {
    condition = alltrue([
      for a in aws_lb_listener.http_redirect.default_action :
      alltrue([for r in a.redirect : r.protocol == "HTTPS" && r.status_code == "HTTP_301"])
    ])
    error_message = "The redirect must send clients to HTTPS with a 301."
  }
}

run "the_edge_is_hardened_and_audited" {
  command = plan

  assert {
    condition     = aws_lb.this.drop_invalid_header_fields
    error_message = "drop_invalid_header_fields is hardcoded: malformed-header smuggling is not a feature."
  }

  assert {
    condition = alltrue([
      for l in aws_lb.this.access_logs : l.enabled
    ])
    error_message = "ALB access logs are the 164.312(b) edge audit trail and must stay enabled."
  }

  assert {
    condition = alltrue([
      for b in [aws_s3_bucket_public_access_block.access_logs] :
      b.block_public_acls && b.block_public_policy && b.ignore_public_acls && b.restrict_public_buckets
    ])
    error_message = "The ALB access-log bucket must have all four public-access-block settings on; it holds client IPs and request paths."
  }
}

# Not asserted here: the access-log bucket policy's grant to
# logdelivery.elasticloadbalancing.amazonaws.com (rather than the deprecated
# per-region ELB account) and its DenyInsecureTransport statement. That policy
# document interpolates the bucket ARN, so Terraform defers the read to apply
# and the JSON is unknowable at plan time — these tests stay credential-free.
# The regression is at least loud rather than silent: aws_elb_service_account
# errors outright in regions launched after August 2022, so reintroducing it
# fails the apply rather than quietly dropping the audit trail.

run "the_edge_takes_two_steps_to_delete" {
  command = plan

  assert {
    condition     = var.enable_deletion_protection
    error_message = "Deletion protection defaults on: deleting the edge of a PHI service should take two deliberate steps."
  }

  assert {
    condition     = var.test_mode == false && !aws_s3_bucket.access_logs.force_destroy && aws_lb.this.enable_deletion_protection
    error_message = "Destroy friction (deletion protection, access-log retention) must hold outside test_mode (ADR-0005)."
  }
}

# ADR-0005: test_mode must override enable_deletion_protection too — otherwise
# a test stack with the (compliant) default still blocks destroy.
run "test_mode_makes_destroy_clean" {
  command = plan

  variables {
    test_mode = true
  }

  assert {
    condition     = !aws_lb.this.enable_deletion_protection && aws_s3_bucket.access_logs.force_destroy
    error_message = "test_mode must disable deletion protection and force-destroy the access-log bucket together; a partial unlock still blocks destroy (ADR-0005)."
  }
}

# WAF is optional, but when it is on its decisions are 164.312(b) evidence and
# must land somewhere durable.
run "waf_when_enabled_is_logged" {
  command = plan

  variables {
    enable_waf           = true
    waf_logs_kms_key_arn = "arn:aws:kms:us-east-1:123456789012:key/22222222-2222-2222-2222-222222222222"
  }

  assert {
    condition     = length(aws_wafv2_web_acl_logging_configuration.this) == 1
    error_message = "An enabled WAF must have a logging configuration attached."
  }

  assert {
    condition     = aws_cloudwatch_log_group.waf[0].kms_key_id == "arn:aws:kms:us-east-1:123456789012:key/22222222-2222-2222-2222-222222222222"
    error_message = "The WAF log group must honour the supplied CMK."
  }

  assert {
    condition     = length(aws_wafv2_web_acl.this[0].rule) == 2
    error_message = "The Common and KnownBadInputs managed rule groups are both expected; dropping one narrows the protection silently."
  }
}
