#!/usr/bin/env bash
# Companion to `terraform destroy` for test deployments of these blocks.
#
# PREFER test_mode INSTEAD: deploying with `test_mode = true` (ADR-0005) makes
# `terraform destroy` clean on its own — this script then has nothing to do
# except the optional RDSOSMetrics deletion in `post`. It remains for stacks
# deployed WITHOUT test_mode, where the hardcoded HIPAA invariants (RDS and
# DynamoDB deletion protection, final snapshots, no force_destroy on buckets or
# the vault) deliberately make destruction a two-step act.
#
# Usage:
#   ./destroy-cleanup.sh pre  <prefix> [region]   # run BEFORE terraform destroy
#   ./destroy-cleanup.sh post <prefix> [region]   # run AFTER terraform destroy
set -euo pipefail

MODE="${1:?usage: destroy-cleanup.sh pre|post <prefix> [region]}"
PREFIX="${2:?usage: destroy-cleanup.sh pre|post <prefix> [region]}"
REGION="${3:-$(aws configure get region)}"
ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)

empty_bucket() {
  local bucket="$1"
  aws s3api head-bucket --bucket "$bucket" 2>/dev/null || { echo "  $bucket: absent, skipping"; return 0; }
  echo "  emptying $bucket (all versions and delete markers)..."
  while : ; do
    local batch
    batch=$(aws s3api list-object-versions --bucket "$bucket" --max-items 500 \
      --query '{Objects: [][Versions, DeleteMarkers][][].{Key: Key, VersionId: VersionId}, Quiet: `true`}' \
      --output json)
    [ "$(echo "$batch" | python -c 'import json,sys; print(len(json.load(sys.stdin)["Objects"] or []))')" = "0" ] && break
    aws s3api delete-objects --bucket "$bucket" --delete "$batch" > /dev/null
  done
}

if [ "$MODE" = "pre" ]; then
  echo "== 1/4 RDS: disabling deletion protection on ${PREFIX}-db (if present)"
  if aws rds describe-db-instances --db-instance-identifier "${PREFIX}-db" --region "$REGION" > /dev/null 2>&1; then
    aws rds modify-db-instance --db-instance-identifier "${PREFIX}-db" \
      --no-deletion-protection --apply-immediately --region "$REGION" > /dev/null
    echo "  done"
  else
    echo "  ${PREFIX}-db: absent, skipping"
  fi

  echo "== 2/4 Backup vault: deleting recovery points in ${PREFIX}-vault (if any)"
  if aws backup describe-backup-vault --backup-vault-name "${PREFIX}-vault" --region "$REGION" > /dev/null 2>&1; then
    for rp in $(aws backup list-recovery-points-by-backup-vault \
        --backup-vault-name "${PREFIX}-vault" --region "$REGION" \
        --query 'RecoveryPoints[].RecoveryPointArn' --output text); do
      echo "  deleting $rp"
      aws backup delete-recovery-point --backup-vault-name "${PREFIX}-vault" \
        --recovery-point-arn "$rp" --region "$REGION"
    done
  else
    echo "  ${PREFIX}-vault: absent, skipping"
  fi

  echo "== 3/4 DynamoDB: disabling deletion protection on ${PREFIX}-* tables (if any)"
  for table in $(aws dynamodb list-tables --region "$REGION" \
      --query "TableNames[?starts_with(@, '${PREFIX}-')]" --output text); do
    aws dynamodb update-table --table-name "$table" \
      --no-deletion-protection-enabled --region "$REGION" > /dev/null
    echo "  $table: done"
  done

  echo "== 4/4 S3: emptying versioned project buckets"
  for suffix in "audit-${ACCOUNT_ID}" "alb-logs-${ACCOUNT_ID}" \
                "documents-${ACCOUNT_ID}" "documents-${ACCOUNT_ID}-access-logs" \
                "intake-${ACCOUNT_ID}" "intake-${ACCOUNT_ID}-access-logs"; do
    empty_bucket "${PREFIX}-${suffix}"
  done
  echo "Now run: terraform destroy"

elif [ "$MODE" = "post" ]; then
  echo "== 1/3 RDS: deleting the final snapshot ${PREFIX}-db-final (created by destroy)"
  aws rds delete-db-snapshot --db-snapshot-identifier "${PREFIX}-db-final" --region "$REGION" > /dev/null 2>&1 \
    && echo "  deleted" || echo "  absent, skipping"

  echo "== 2/3 RDS: deleting retained automated backups (delete_automated_backups=false keeps them)"
  for arn in $(aws rds describe-db-instance-automated-backups --region "$REGION" \
      --query "DBInstanceAutomatedBackups[?DBInstanceIdentifier=='${PREFIX}-db'].DBInstanceAutomatedBackupsArn" \
      --output text); do
    echo "  deleting $arn"
    aws rds delete-db-instance-automated-backup --db-instance-automated-backups-arn "$arn" --region "$REGION" > /dev/null
  done

  echo "== 3/3 CloudWatch Logs: log groups AWS created outside Terraform state"
  aws logs delete-log-group --log-group-name "/aws/ecs/containerinsights/${PREFIX}-cluster/performance" --region "$REGION" 2>/dev/null \
    && echo "  deleted containerinsights performance group" || echo "  containerinsights group absent, skipping"
  # RDSOSMetrics is account-wide and shared across all instances with enhanced
  # monitoring; delete it only if nothing else in the account uses it:
  #   aws logs delete-log-group --log-group-name RDSOSMetrics --region "$REGION"

  echo "Done. Remaining by design: KMS keys in PendingDeletion (until the window"
  echo "elapses; not billed) and AWS service-linked roles (account-wide, free)."
fi
