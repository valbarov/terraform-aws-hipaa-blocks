# Architecture: from common parts to blocks

*Step 3 of the method: the [survey](common-shapes.md) showed five universal needs and three
shape-dependent ones. This document turns that split into the block architecture and records
the load-bearing design decisions.*

## The extraction

Two observations drive everything:

1. **Account concerns and workload concerns have different lifecycles.** CloudTrail,
   GuardDuty, Config, and Security Hub are deployed once per AWS account and owned by
   whoever owns the account; VPCs, databases, and services are deployed per application and
   owned by the team shipping it. Reference architectures that mix these into one stack
   produce templates nobody can actually apply twice. So the first cut is horizontal:
   a **foundation layer** (`kms`, `baseline`) and a **workload layer** (everything else).
2. **The universal needs become blocks you always deploy; the shape-dependent needs become
   blocks you opt into.** That is the entire "pluggable" mechanism — no feature flags, no
   conditional sub-stacks. A block you don't need is a block you don't instantiate.

## The blocks

```mermaid
flowchart TB
    subgraph foundation ["Foundation (once per account)"]
        kms["kms\npurpose-scoped CMKs"]
        baseline["baseline\nCloudTrail · Config · GuardDuty · Security Hub"]
        obs["observability\nalarms · alert topic · findings routing"]
    end
    subgraph workload ["Workload (per application)"]
        network["network\nVPC · 3 subnet tiers · endpoints · flow logs"]
        alb["alb\nTLS edge · WAF (opt)"]
        ecs["ecs-app\nFargate · secret injection"]
        rds["rds-postgres\nencrypted · forced TLS"]
        s3["s3-phi-bucket\n(shape-dependent)"]
        backup["backup\nvault · plans"]
    end
    kms -- "logs key" --> baseline
    kms -- "logs key" --> obs
    obs -- "log group · delivery role" --> baseline
    kms -- "logs key" --> network
    kms -- "data / logs keys" --> rds & s3 & ecs
    kms -- "backup key" --> backup
    network -- "subnets · SGs" --> alb & ecs & rds
    alb -- "target group" --> ecs
    rds -- "secret ARN" --> ecs
```

The blocks added after v0.4 (`secrets`, `dynamodb`, `elasticache-valkey`, `lambda-app`)
wire the same way: keys from `kms`, subnets and security groups from `network`, secret
ARNs into the compute blocks. The diagram keeps to the core set.

Arrows are **root-module wiring** (outputs passed to inputs by *you*), not hidden module
calls — see the flat-wiring rule in [conventions.md](conventions.md).

| Block | Layer | Always? | Why it's a separate block |
|---|---|---|---|
| `kms` | Foundation | yes | Keys must exist before anything that encrypts; purpose-scoping (data/logs/backup) is a policy boundary, not just an alias |
| `baseline` | Foundation | yes | Account-lifecycle controls; deploying it per-app would create duplicate trails and recorder conflicts |
| `observability` | Foundation | yes | Evidence without alerting is decoration: turns trail events and findings into pages; separate from `baseline` so detection tooling and alert routing evolve independently |
| `network` | Workload | yes | Every shape needs isolation; the 3-tier subnet design (public/private/data) encodes "no route from data to the internet" structurally |
| `rds-postgres` | Workload | shapes A/B/E | The dominant PHI store; separable because Shape C/D systems may be object-storage-only |
| `s3-phi-bucket` | Workload | shapes B/C/D | Bucket hardening is a dense, self-contained control set; teams without object PHI shouldn't carry it |
| `ecs-app` | Workload | most shapes | One compute substrate (Fargate) covers API and worker patterns alike (ADR-0004) |
| `alb` | Workload | shapes A/C/E | Only externally-reachable services need an edge; workers don't |
| `backup` | Workload | yes | Cross-cutting by design: tag-based selection lets one plan cover resources from any other block |
| `secrets` | Workload | most shapes | Credentials other than the RDS master secret (API keys, partner tokens, app users) need a home with the same key boundary and no values in state |
| `dynamodb` | Workload | shape-dependent | A key-value PHI store for apps that do not want a relational database, or for metadata next to object storage (Shape C) |
| `elasticache-valkey` | Workload | shape A | Caches hold copies of PHI (sessions, hot lookups); separate because many apps run without one |
| `lambda-app` | Workload | shapes B/C | Event-driven and short work (S3 events, queue consumers, secret rotation) where a long-lived Fargate service is the wrong shape; Fargate stays the default compute (ADR-0004) |

## Decisions with teeth

Full reasoning lives in the ADRs; the one-line versions:

- **[ADR-0001](decisions/0001-pluggable-blocks-not-monolith.md)** — pluggable blocks with
  flat wiring, not a monolithic "HIPAA stack" module. Composition happens in the consumer's
  root module where `terraform plan` can show all of it.
- **[ADR-0002](decisions/0002-hardcoded-compliance-invariants.md)** — controls the Security
  Rule requires are hardcoded, not variables. The absence of a toggle *is* the control.
- **[ADR-0003](decisions/0003-no-community-module-dependencies.md)** — zero third-party
  module dependencies. Every resource auditable in place.
- **[ADR-0004](decisions/0004-fargate-as-primary-compute.md)** — ECS Fargate as the primary
  compute block: no instances to patch means an entire class of §164.308(a)(5) surface
  (patch management on nodes) shifts to AWS under the BAA.

## Boundaries of the current set

Added after v0.4: the `secrets`, `dynamodb`, `elasticache-valkey` (Valkey only: it is the
engine where IAM authentication works without a passwordful `default` user), and
`lambda-app` blocks; the `doc-intake` and `cross-region-dr` examples; and
[FHIR / HealthLake guidance](fhir-healthlake.md) in place of a block, because the
`hashicorp/aws` provider has no HealthLake resource.

Still deliberately absent, so each release stays reviewable:

- **Queues as a block** (Shape B): SQS is one resource once KMS exists; `lambda-app`
  shows the pattern for its dead-letter queue.
- **De-identification boundary patterns** for Shape D analytics.
- **Partner connectivity** (Shape E's VPN/PrivateLink), which is engagement-specific.

---

*Next: [conventions.md](conventions.md) — the contract every block obeys.*
