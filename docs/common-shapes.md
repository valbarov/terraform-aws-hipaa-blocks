# Common shapes: what HIPAA-bound applications actually look like

*Step 2 of the method: before extracting reusable blocks, survey the application
architectures that need them. The shapes below cover the overwhelming majority of
PHI-handling systems a health-tech team ships on AWS.*

## Shape A — The API + database core

*Patient portals, telehealth backends, care-coordination apps, EHR-adjacent services,
provider dashboards.*

```
client → TLS edge (LB / WAF) → stateless API containers → relational DB
                                        ↓
                                  cache (often)
```

The workhorse. Long-lived HTTP service, PHI in a relational database (PostgreSQL far more
often than not), sessions or hot lookups in a cache, secrets for DB credentials and
third-party API keys. Nearly every health-tech company runs at least one of these.

**PHI touchpoints:** database, cache contents, application logs (the classic leak), request
bodies in transit, secrets granting access to all of the above.

## Shape B — Async workers and pipelines

*Claims processing, HL7v2/FHIR ingestion, notification fan-out, report generation,
ML inference on clinical data.*

```
API / schedule / feed → queue → worker containers → DB and/or object storage
```

Same compute substrate as Shape A (containers), plus a queue and often object storage for
intermediate artifacts. Frequently deployed *alongside* Shape A rather than instead of it —
which is exactly the argument for pluggable blocks over a fixed reference stack.

**PHI touchpoints:** queue message bodies, worker logs, intermediate files, dead-letter
queues (PHI stuck in a DLQ is still PHI).

## Shape C — Document and media intake

*Patient uploads, referral documents, faxes-turned-PDFs, lab reports, consent forms,
lightweight imaging.*

```
client → API (presigned URL) → object storage → processing workers → DB (metadata)
```

Object storage is the system of record here, which raises the stakes on bucket controls:
public-access mistakes, missing encryption, and unlogged access are the canonical
healthcare-breach headlines.

**PHI touchpoints:** the objects themselves, object keys/names (often contain patient
identifiers — a design smell this repo's docs call out), access logs.

## Shape D — Analytics and reporting

*Population-health dashboards, quality-measure reporting, operational BI.*

```
operational DB / events → ETL → warehouse or lake (object storage) → BI layer
```

Two compliant strategies exist: keep PHI and apply the full safeguard set to the analytics
tier, or **de-identify at the boundary** (per §164.514) so the analytics tier leaves HIPAA
scope entirely. The second is architecturally cheaper and often clinically sufficient;
choosing it is an organizational decision this repo can't make for you.

**PHI touchpoints (if not de-identified):** the lake/warehouse, ETL intermediates, query
result caches, BI extracts.

## Shape E — Integration edges

*FHIR APIs exposed to partners, HL7v2 feeds from hospital interface engines, payer EDI.*

Structurally Shape A or B with stricter identity requirements at the edge (mTLS or OAuth2
flows mandated by the partner) and almost always VPN/PrivateLink/site-to-site plumbing.
The *infrastructure* substrate is unchanged — which is the observation that matters for
this repository.

## What every shape needs (the extraction input)

Reading A–E as columns, the common rows fall out:

| Need | A | B | C | D | E |
|---|---|---|---|---|---|
| Account-level audit trail, threat detection, config compliance | ● | ● | ● | ● | ● |
| Isolated network: private subnets, controlled egress, private paths to AWS APIs | ● | ● | ● | ● | ● |
| Customer-managed encryption keys with separated admin/use | ● | ● | ● | ● | ● |
| Encrypted relational store, no public path, forced TLS | ● | ● | ○ | ○ | ● |
| Hardened PHI object storage | ○ | ● | ● | ● | ○ |
| Container compute, least-privilege roles, secret injection, encrypted logs | ● | ● | ● | ○ | ● |
| TLS edge with managed policy floor | ● | ○ | ● | ○ | ● |
| Automated, immutable-capable backup | ● | ● | ● | ● | ● |

● required in virtually every instance ○ shape-dependent

Five needs are universal (rows 1–3 and the last), three are shape-dependent — precisely the
split between "you will always deploy these" and "pick what your app needs" that the block
architecture in [architecture.md](architecture.md) formalizes.

Deliberately out of scope, with reasoning in [architecture.md](architecture.md): queues
(Shape B's SQS is one resource once KMS exists), warehouses (Shape D usually starts as S3 +
a query engine, covered by `s3-phi-bucket`), and partner connectivity (Shape E's
VPN/PrivateLink is engagement-specific plumbing that resists templating). Shape C has a
worked example ([`examples/doc-intake`](../examples/doc-intake/)), and Shape E's FHIR
question has its own page ([fhir-healthlake.md](fhir-healthlake.md)).

---

*Next: [architecture.md](architecture.md) — turning the common rows into blocks.*
