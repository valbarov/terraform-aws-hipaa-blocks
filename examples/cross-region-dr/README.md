# cross-region-dr example

Disaster recovery across regions for the data tier — the worked example of
§164.308(a)(7)(ii)(B) that the `backup` block's cross-region copy option was built for.

The same blocks are called twice, once per region:

| Region | Blocks | Role |
|---|---|---|
| primary (`region`) | `kms`, `network`, `rds-postgres`, `s3-phi-bucket`, `secrets`, `backup` | The running data tier |
| recovery (`dr_region`) | `kms` (`data` + `backup` keys), `backup` | Keys and a locked vault that receive copies; nothing else runs |

- **Every recovery point is copied.** The primary `backup` block's daily and weekly rules
  copy each recovery point (the database and the versioned bucket, through the
  `backup = "true"` tag) into the DR vault, where it is re-encrypted under the DR region's
  own backup key. Copies keep the same retention as the originals.
- **The DR vault is locked** (Vault Lock, governance mode) outside `test_mode`: it holds
  the copy that has to survive a regional loss *and* a bad day in the primary account.
  Read the [backup README](../../modules/backup/) before upgrading to compliance mode.
- **Secrets are replicated** to the recovery region under its own data key, so the
  restored stack starts with its credentials in place.
- Keys never cross regions: each region's data is encrypted under keys that live there.

This is the backup-and-restore DR tier: the cheapest one, with recovery measured in
hours. It gives you a recovery *point*, not a running standby.

```bash
cp terraform.tfvars.example terraform.tfvars
terraform init
terraform plan
terraform apply
```

Prerequisites: the [account-baseline](../account-baseline/) stack deployed, the AWS BAA
accepted, and a recovery region that your BAA covers and your data-residency analysis
allows — copies of PHI land there.

## What this gives you, in numbers you have to own

| | With this example as written | To do better |
|---|---|---|
| **RPO** (data you can lose) | Up to 24 hours: the newest copy is last night's 03:00 UTC daily | RDS cross-region automated backup replication or a read replica in the DR region; S3 replication (a risk-analysis decision, see the s3-phi-bucket block) |
| **RTO** (time to be back) | Hours: build the network, restore the database and bucket, deploy the app | Pre-build the DR network and app stack (pilot light), and rehearse |

Write the numbers your organization accepts into the contingency plan;
§164.308(a)(7) asks for the plan, and the plan is not this code.

## Restore runbook (outline)

Rehearse it — a restore that has never been run is a hypothesis.

1. **Declare** the regional event under your incident procedure (§164.308(a)(6)); the
   decision to fail over is organizational.
2. **Build the landing zone in the DR region**: apply `network` (and `kms` if the
   application stack needs its `logs` key) with the `aws.dr` provider, from this same
   repository.
3. **Restore the database** from the newest recovery point in the DR vault
   (`aws backup list-recovery-points-by-backup-vault --region <dr_region> ...`, then
   `aws backup start-restore-job`) into the DR network's data subnets, encrypted with
   `dr_data_key_arn`. Re-enable `rds.force_ssl` by attaching a parameter group from the
   `rds-postgres` block, or restore into a fresh `rds-postgres` instance: a restored
   instance does not inherit everything the block hardcodes, so check it against the
   block's README.
4. **Restore the bucket** from its recovery point into a bucket created by
   `s3-phi-bucket` in the DR region, so the TLS-only policy, encryption, and logging come
   back with it.
5. **Point the application** at the restored resources; the replicated secrets are
   already in the DR region under the same names.
6. **Record** what happened, how long each step took, and the data lost (§164.308(a)(7)(ii)(B),
   §164.316(b)).

The DR region's `backup` block also has a plan selecting `backup = "true"`, so restored
resources created by these blocks are backed up there from their first night.

## Not covered

- The application tier and the edge (ALB, DNS failover): see `minimal-api-db` and
  `full-stack`; the recovery stack is the same composition with the `aws.dr` provider.
- The account-baseline controls in the DR region (CloudTrail is multi-region already;
  GuardDuty, Config, and Security Hub are per region and need enabling there).
- Cross-account copies, which protect against a compromised account rather than a lost
  region: a separate design, with the destination vault in another account.
