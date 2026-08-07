# network

A VPC whose *structure* is the access control: three subnet tiers where the routing table,
not policy, decides what can ever reach the internet.

- **public** — load balancers and NAT gateways only; the only tier with an IGW route.
- **private** — application compute; outbound-only internet via NAT (or none at all with
  `enable_nat_gateway = false`, the strongest posture for endpoint-served workloads).
- **data** — databases and caches; a route table with only the local route. A database
  here cannot reach or be reached from the internet even if its security group is wrong —
  defense in depth against the misconfiguration class, not just the misconfiguration.

Plus: interface endpoints (ECR, CloudWatch Logs, Secrets Manager, KMS, SSM by default) and
an S3 gateway endpoint so PHI flowing to AWS services rides the AWS backbone rather than
public internet paths; VPC flow logs (`ALL` traffic, hardcoded) to a KMS-encrypted log
group; and the default security group stripped of every rule.

## Usage

```hcl
module "network" {
  source                = "github.com/valbarov/hipaa-aws-blocks//modules/network?ref=v0.1.0"
  name_prefix           = "myapp"
  vpc_cidr              = "10.20.0.0/16"
  az_count              = 2
  flow_logs_kms_key_arn = module.kms.key_arns["logs"]
}
```

Wire `private_subnet_ids` into `ecs-app`, `data_subnet_ids` into `rds-postgres`, and
`public_subnet_ids` into `alb`.

<!-- BEGIN_TF_DOCS -->
<!-- END_TF_DOCS -->

## HIPAA control mapping

| Citation | Safeguard | Type | How this module addresses it | What remains yours |
|---|---|---|---|---|
| 164.312(a)(1) | Access control | Required | Tiered routing makes "database reachable from internet" structurally impossible; default SG stripped so nothing launches into allow-all | Security groups on your workloads (the workload blocks manage theirs); human network access (VPN/SSM) policy |
| 164.312(e)(1) | Transmission security | Required | Interface + gateway endpoints keep AWS-API traffic (S3, KMS, secrets) off public internet paths; endpoint SG admits TLS only | TLS *inside* connections (the data/edge blocks enforce their own); any non-AWS egress destinations you allow via NAT |
| 164.312(b) | Audit controls | Required | Flow logs capture ALL traffic verdicts to a KMS-encrypted group, six-year default retention | Reviewing flow logs / wiring them into detection (GuardDuty consumes them automatically when enabled) |
| 164.308(a)(7)(ii)(B) | Disaster recovery plan | Required | Two-AZ floor is enforced by validation — a single-AZ network cannot honor multi-AZ recovery | The actual DR plan: RTO/RPO targets, failover procedures, restore testing |
