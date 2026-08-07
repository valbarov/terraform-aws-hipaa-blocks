# alb

The TLS edge: an internet-facing Application Load Balancer where the TLS 1.2 floor
(1.3 preferred, `ELBSecurityPolicy-TLS13-1-2-2021-06`) is hardcoded, port 80 exists only
to 301 clients to 443, invalid headers are dropped, and every request lands in an
access-log bucket with six-year default retention. Optional WAFv2 with the AWS Common and
KnownBadInputs managed rule groups (`enable_waf` — defense-in-depth, not a Security Rule
requirement; the mapping table is honest about that).

The access-log bucket uses SSE-S3 because ELB log delivery does not support customer-managed
KMS keys — documented in the checkov suppression. Access logs carry client IPs/paths/user
agents (audit metadata); request payloads never leave TLS.

**Termination note, honestly:** TLS terminates here; ALB→task traffic is HTTP inside the
private tier. Within a VPC this is a common, defensible posture — but if your risk analysis
requires encryption on every internal hop, run TLS in the container and switch the target
group protocol to HTTPS. That decision is yours; the mapping table lists it as remaining
work rather than pretending the hop doesn't exist.

## Usage

```hcl
module "alb" {
  source            = "github.com/valbarov/hipaa-aws-blocks//modules/alb?ref=v0.1.0"
  name_prefix       = "myapp"
  vpc_id            = module.network.vpc_id
  vpc_cidr          = module.network.vpc_cidr
  public_subnet_ids = module.network.public_subnet_ids
  certificate_arn   = "arn:aws:acm:us-east-1:123456789012:certificate/..."
  target_port       = 8080
  enable_waf        = true
}
```

<!-- BEGIN_TF_DOCS -->
<!-- END_TF_DOCS -->

## HIPAA control mapping

| Citation | Safeguard | Type | How this module addresses it | What remains yours |
|---|---|---|---|---|
| 164.312(e)(1) | Transmission security | Required | HTTPS-only service (80 is a 301), TLS 1.2 floor hardcoded, egress scoped to in-VPC targets | The ALB→task hop is HTTP inside the private tier — add in-container TLS if your risk analysis requires every-hop encryption; certificate lifecycle (ACM renewal is automatic, but the domain is yours) |
| 164.312(e)(2)(ii) | Encryption in transit | Addressable (treated as required) | Modern cipher policy; no downgrade path exposed as a variable | Client-side TLS verification; HSTS headers are an application concern |
| 164.312(b) | Audit controls | Required | Access logging always on, six-year default retention, TLS-only log bucket | Reviewing the logs; shipping them into your SIEM if you have one |
| 164.312(a)(1) | Access control | Required | Only 443/80 admitted; egress only to the target port inside the VPC; drop_invalid_header_fields hardcoded | AuthN/AuthZ of requests is the application's job (or add OIDC listener auth in a fork of this block) |
