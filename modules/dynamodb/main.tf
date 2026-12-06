locals {
  # Every attribute named in a key must be declared, and DynamoDB rejects
  # declared attributes that no key uses — so the declarations are derived
  # from the keys instead of being a second input to keep in step.
  key_attribute_names = distinct(compact(concat(
    [var.hash_key.name, try(var.range_key.name, null)],
    flatten([for g in var.global_secondary_indexes : [g.hash_key.name, try(g.range_key.name, null)]]),
  )))

  key_attribute_types = merge(
    { (var.hash_key.name) = var.hash_key.type },
    var.range_key != null ? { (var.range_key.name) = var.range_key.type } : {},
    merge([for g in var.global_secondary_indexes : merge(
      { (g.hash_key.name) = g.hash_key.type },
      g.range_key != null ? { (g.range_key.name) = g.range_key.type } : {},
    )]...),
  )
}

resource "aws_dynamodb_table" "this" {
  #checkov:skip=CKV2_AWS_16: on-demand capacity (hardcoded below) has no provisioned throughput to autoscale
  name = "${var.name_prefix}-${var.table_purpose}"

  # On-demand only: sizing is operational, not compliance, and a provisioned
  # table that throttles under load drops writes the application may not retry.
  billing_mode = "PAY_PER_REQUEST"

  hash_key  = var.hash_key.name
  range_key = try(var.range_key.name, null)

  dynamic "attribute" {
    for_each = local.key_attribute_names

    content {
      name = attribute.value
      type = local.key_attribute_types[attribute.value]
    }
  }

  # hash_key / range_key inside the index are deprecated in later 6.x provider
  # releases in favour of key_schema blocks, which earlier 6.x releases do not
  # have. The deprecated form is kept so the block works across the whole
  # "~> 6.0" range it declares.
  dynamic "global_secondary_index" {
    for_each = var.global_secondary_indexes

    content {
      name               = global_secondary_index.value.name
      hash_key           = global_secondary_index.value.hash_key.name
      range_key          = try(global_secondary_index.value.range_key.name, null)
      projection_type    = global_secondary_index.value.projection_type
      non_key_attributes = global_secondary_index.value.projection_type == "INCLUDE" ? global_secondary_index.value.non_key_attributes : null
    }
  }

  # 164.312(a)(2)(iv): the caller's CMK, not the AWS-owned default key DynamoDB
  # otherwise uses — with that one, key access is neither auditable nor revocable.
  server_side_encryption {
    enabled     = true # not a variable
    kms_key_arn = var.kms_key_arn
  }

  # 164.308(a)(7)(ii)(A) / 164.312(c)(1): continuous backups with per-second
  # restore inside the window. Not a variable.
  point_in_time_recovery {
    enabled                 = true
    recovery_period_in_days = var.point_in_time_recovery_days
  }

  # Deleting the table takes two deliberate steps; test_mode (ADR-0005) is the
  # single sanctioned exception.
  deletion_protection_enabled = !var.test_mode

  dynamic "ttl" {
    for_each = var.ttl_attribute != null ? [1] : []

    content {
      enabled        = true
      attribute_name = var.ttl_attribute
    }
  }

  stream_enabled   = var.stream_view_type != null
  stream_view_type = var.stream_view_type

  tags = merge(var.tags, {
    Name   = "${var.name_prefix}-${var.table_purpose}"
    backup = "true" # picked up by the backup block's tag-based selection
  })
}
