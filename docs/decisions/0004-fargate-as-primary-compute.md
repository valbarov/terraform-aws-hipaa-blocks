# ADR-0004: ECS Fargate as the primary compute block

**Status:** accepted · **Date:** 2026-08-06

## Context

The compute substrate decides how much of §164.308(a)(5) (protection from malicious
software, patch discipline) and §164.310 (device controls) lands on the consumer's desk.
Candidates: EC2/ASG, EKS, ECS on EC2, ECS Fargate, Lambda.

- **EC2 / ECS-on-EC2 / EKS node groups**: the consumer owns AMI patching, kernel CVEs, node
  hardening, SSH/SSM access policy — a standing operational burden and the part of every
  audit where evidence is hardest to produce.
- **Lambda**: eliminates nodes entirely but fits event-driven shapes; long-lived API
  services (Shape A, the dominant shape) contort into it.
- **EKS**: defensible and popular, but the compliance surface triples (IRSA, admission
  control, add-on lifecycle, node OS) and every piece needs its own mapping.

## Decision

`ecs-app` (Fargate) is the primary and only v0.1 compute block: serverless containers, tasks
in private subnets without public IPs, per-service least-privilege roles, secrets injected
from Secrets Manager ARNs, logs encrypted with retention. `lambda-app` is planned as a v0.3
alternative block for worker/event shapes; EKS is out of scope until someone needs the
mapping badly enough to maintain it.

## Consequences

- ✚ No instances to patch: node-level §164.308(a)(5) surface shifts to AWS under the BAA,
  and the consumer's audit story shrinks accordingly.
- ✚ One substrate covers Shape A APIs and Shape B workers (same block, no ALB for workers).
- ✚ Task roles give unique service identity (§164.312(a)(2)(i), (d)) without instance
  profile sharing.
- ▬ Fargate costs more per vCPU-hour than well-utilized EC2. Accepted: the delta is small
  against the operational cost of compliant node management.
- ▬ No GPU support and cold-start constraints for some ML workloads. Out of scope for v0.1;
  revisit alongside the analytics story.
- ▬ Kubernetes-standardized shops get no EKS block. Acknowledged, deferred.
