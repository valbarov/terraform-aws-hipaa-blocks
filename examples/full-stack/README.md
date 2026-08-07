# full-stack example

Everything in [minimal-api-db](../minimal-api-db/) plus:

- **`s3-phi-bucket`** for document intake (Shape C), wired to the same data CMK.
- **WAF enabled** on the ALB (managed Common + KnownBadInputs rule groups).
- **The access grant the blocks refuse to write for you** — an explicit task-role policy
  scoping the app to exactly its documents bucket and the key use those objects need.
  This is the "minimum necessary is your call" boundary made concrete: the bucket block
  grants nothing; the root module grants precisely enough, in one visible place.

```bash
cp ../minimal-api-db/terraform.tfvars.example terraform.tfvars   # same inputs
terraform init
terraform plan
terraform apply
```

Same prerequisites as minimal-api-db (account-baseline deployed, BAA accepted, ACM cert,
ECR image).
