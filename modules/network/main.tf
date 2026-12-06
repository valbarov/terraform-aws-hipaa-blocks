# Fallback zone discovery, read only when the consumer has not pinned
# var.availability_zones. Pinned stacks never call it.
data "aws_availability_zones" "available" {
  #checkov:skip=CKV_AWS_394: fallback path only - a zone-name filter needs names no module can know for every region. The pin this check asks for is the availability_zones input; when it is set this data source is not read at all.
  count = length(var.availability_zones) == 0 ? 1 : 0

  state = "available"
}

data "aws_region" "current" {}
data "aws_caller_identity" "current" {}
data "aws_partition" "current" {}

locals {
  account_id = data.aws_caller_identity.current.account_id
  partition  = data.aws_partition.current.partition
  region     = data.aws_region.current.region

  # Pinned zones win, in the order given, and their number is the AZ count.
  # Otherwise the first az_count zones the region reports as available - a pick
  # that can move when that list changes (a zone added, or one impaired at plan
  # time), which replans every subnet. See var.availability_zones.
  pinned_azs = length(var.availability_zones) > 0
  az_count   = local.pinned_azs ? length(var.availability_zones) : var.az_count
  azs        = local.pinned_azs ? var.availability_zones : slice(data.aws_availability_zones.available[0].names, 0, var.az_count)

  # Deterministic /own-tier carving: with the default /16, each subnet is a /20.
  # Offsets leave room to grow each tier to 4 AZs without renumbering.
  public_cidrs  = [for i in range(local.az_count) : cidrsubnet(var.vpc_cidr, 4, i)]
  private_cidrs = [for i in range(local.az_count) : cidrsubnet(var.vpc_cidr, 4, i + 4)]
  data_cidrs    = [for i in range(local.az_count) : cidrsubnet(var.vpc_cidr, 4, i + 8)]

  nat_count = var.enable_nat_gateway ? (var.nat_gateway_per_az ? local.az_count : 1) : 0
}

resource "aws_vpc" "this" {
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true # required for interface endpoint private DNS

  tags = merge(var.tags, { Name = "${var.name_prefix}-vpc" })
}

# The default security group is stripped of every rule so nothing can silently
# launch into an allow-all group: 164.312(a)(1) by structural elimination.
resource "aws_default_security_group" "this" {
  vpc_id = aws_vpc.this.id

  tags = merge(var.tags, { Name = "${var.name_prefix}-default-DO-NOT-USE" })
}

# ---------------------------------------------------------------------------
# Subnet tiers. The tier design is the control: public has the only IGW route,
# private reaches the internet outbound-only via NAT, data routes nowhere but
# the VPC. A database in the data tier cannot be exfiltrated directly to the
# internet even by a compromised credential with network access.
# ---------------------------------------------------------------------------

resource "aws_internet_gateway" "this" {
  vpc_id = aws_vpc.this.id

  tags = merge(var.tags, { Name = "${var.name_prefix}-igw" })
}

resource "aws_subnet" "public" {
  count = local.az_count

  vpc_id                  = aws_vpc.this.id
  cidr_block              = local.public_cidrs[count.index]
  availability_zone       = local.azs[count.index]
  map_public_ip_on_launch = false # public tier hosts load balancers and NAT, not instances

  tags = merge(var.tags, {
    Name = "${var.name_prefix}-public-${local.azs[count.index]}"
    Tier = "public"
  })
}

resource "aws_subnet" "private" {
  count = local.az_count

  vpc_id            = aws_vpc.this.id
  cidr_block        = local.private_cidrs[count.index]
  availability_zone = local.azs[count.index]

  tags = merge(var.tags, {
    Name = "${var.name_prefix}-private-${local.azs[count.index]}"
    Tier = "private"
  })
}

resource "aws_subnet" "data" {
  count = local.az_count

  vpc_id            = aws_vpc.this.id
  cidr_block        = local.data_cidrs[count.index]
  availability_zone = local.azs[count.index]

  tags = merge(var.tags, {
    Name = "${var.name_prefix}-data-${local.azs[count.index]}"
    Tier = "data"
  })
}

# ---------------------------------------------------------------------------
# Routing
# ---------------------------------------------------------------------------

resource "aws_route_table" "public" {
  vpc_id = aws_vpc.this.id

  tags = merge(var.tags, { Name = "${var.name_prefix}-public" })
}

resource "aws_route" "public_internet" {
  route_table_id         = aws_route_table.public.id
  destination_cidr_block = "0.0.0.0/0"
  gateway_id             = aws_internet_gateway.this.id
}

resource "aws_route_table_association" "public" {
  count = local.az_count

  subnet_id      = aws_subnet.public[count.index].id
  route_table_id = aws_route_table.public.id
}

resource "aws_eip" "nat" {
  count = local.nat_count

  domain = "vpc"

  tags = merge(var.tags, { Name = "${var.name_prefix}-nat-${count.index}" })

  depends_on = [aws_internet_gateway.this]
}

resource "aws_nat_gateway" "this" {
  count = local.nat_count

  allocation_id = aws_eip.nat[count.index].id
  subnet_id     = aws_subnet.public[count.index].id

  tags = merge(var.tags, { Name = "${var.name_prefix}-nat-${count.index}" })

  depends_on = [aws_internet_gateway.this]
}

resource "aws_route_table" "private" {
  count = local.az_count

  vpc_id = aws_vpc.this.id

  tags = merge(var.tags, { Name = "${var.name_prefix}-private-${local.azs[count.index]}" })
}

resource "aws_route" "private_nat" {
  count = var.enable_nat_gateway ? local.az_count : 0

  route_table_id         = aws_route_table.private[count.index].id
  destination_cidr_block = "0.0.0.0/0"
  nat_gateway_id         = aws_nat_gateway.this[var.nat_gateway_per_az ? count.index : 0].id
}

resource "aws_route_table_association" "private" {
  count = local.az_count

  subnet_id      = aws_subnet.private[count.index].id
  route_table_id = aws_route_table.private[count.index].id
}

# Data tier: a route table with only the implicit local route — no IGW, no NAT.
resource "aws_route_table" "data" {
  vpc_id = aws_vpc.this.id

  tags = merge(var.tags, { Name = "${var.name_prefix}-data" })
}

resource "aws_route_table_association" "data" {
  count = local.az_count

  subnet_id      = aws_subnet.data[count.index].id
  route_table_id = aws_route_table.data.id
}

# ---------------------------------------------------------------------------
# VPC endpoints: traffic to AWS APIs (including PHI flowing to S3/KMS/Secrets
# Manager) stays on the AWS backbone instead of transiting NAT and the public
# internet — 164.312(e)(1) by path, complementing TLS.
# ---------------------------------------------------------------------------

resource "aws_security_group" "vpc_endpoints" {
  name        = "${var.name_prefix}-vpc-endpoints"
  description = "HTTPS from inside the VPC to interface endpoints"
  vpc_id      = aws_vpc.this.id

  ingress {
    description = "TLS from VPC"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = [var.vpc_cidr]
  }

  tags = merge(var.tags, { Name = "${var.name_prefix}-vpc-endpoints" })
}

# Without an explicit policy an endpoint defaults to "any principal, any action,
# any resource" and the only control left is IAM on the calling role. These
# policies add the second wall: a credential stolen from inside the VPC cannot
# use the private path to reach a *different account's* resources. That matters
# more here than it looks — endpoint traffic never crosses NAT, and flow logs
# record the connection to the service prefix list, not which bucket or key it
# touched, so exfiltration over an open endpoint is not distinguishable from
# ordinary use.
data "aws_iam_policy_document" "endpoint" {
  #checkov:skip=CKV_AWS_1: not an IAM policy — a VPC endpoint policy grants nothing on its own, it intersects with the caller's IAM. "*" is the permissive half; the aws:PrincipalAccount condition is the control, and narrowing the actions here would break every service reached through the endpoint.
  #checkov:skip=CKV_AWS_49: same — "*" actions are the required form for an endpoint policy whose purpose is an account boundary, not an action allowlist
  statement {
    sid       = "ThisAccountsPrincipalsOnly"
    actions   = ["*"]
    resources = ["*"]

    principals {
      type        = "AWS"
      identifiers = ["*"]
    }

    condition {
      test     = "StringEquals"
      variable = "aws:PrincipalAccount"
      values   = [local.account_id]
    }
  }
}

resource "aws_vpc_endpoint" "interface" {
  for_each = var.interface_endpoints

  vpc_id              = aws_vpc.this.id
  service_name        = "com.amazonaws.${local.region}.${each.key}"
  vpc_endpoint_type   = "Interface"
  subnet_ids          = aws_subnet.private[*].id
  security_group_ids  = [aws_security_group.vpc_endpoints.id]
  private_dns_enabled = true
  policy              = data.aws_iam_policy_document.endpoint.json

  tags = merge(var.tags, { Name = "${var.name_prefix}-${replace(each.key, ".", "-")}" })
}

# The S3 endpoint gets the same principal restriction, plus an optional deny on
# buckets outside this account — the direct answer to "a compromised task writes
# PHI to a bucket the attacker owns". It is opt-in because S3 is where several
# AWS services keep their own artifacts: ECR stores image layers in an
# AWS-owned bucket, carved out below, and package mirrors or SSM agent
# downloads may need their own carve-outs depending on the image.
data "aws_iam_policy_document" "s3_endpoint" {
  source_policy_documents = [data.aws_iam_policy_document.endpoint.json]

  dynamic "statement" {
    for_each = var.restrict_s3_endpoint_to_account_buckets ? [1] : []

    content {
      sid     = "DenyBucketsOutsideThisAccount"
      effect  = "Deny"
      actions = ["s3:*"]

      not_resources = [
        "arn:${local.partition}:s3:::prod-${local.region}-starport-layer-bucket",
        "arn:${local.partition}:s3:::prod-${local.region}-starport-layer-bucket/*",
      ]

      principals {
        type        = "AWS"
        identifiers = ["*"]
      }

      condition {
        test     = "StringNotEquals"
        variable = "aws:ResourceAccount"
        values   = [local.account_id]
      }
    }
  }
}

resource "aws_vpc_endpoint" "s3_gateway" {
  vpc_id            = aws_vpc.this.id
  service_name      = "com.amazonaws.${local.region}.s3"
  vpc_endpoint_type = "Gateway"
  route_table_ids   = concat(aws_route_table.private[*].id, [aws_route_table.data.id])
  policy            = data.aws_iam_policy_document.s3_endpoint.json

  tags = merge(var.tags, { Name = "${var.name_prefix}-s3" })
}

# DynamoDB is the other service AWS reaches through a (free) gateway endpoint.
# Opt-in so existing stacks see no change; turn it on with the dynamodb block,
# especially for functions or tasks running without NAT.
resource "aws_vpc_endpoint" "dynamodb_gateway" {
  count = var.enable_dynamodb_endpoint ? 1 : 0

  vpc_id            = aws_vpc.this.id
  service_name      = "com.amazonaws.${local.region}.dynamodb"
  vpc_endpoint_type = "Gateway"
  route_table_ids   = concat(aws_route_table.private[*].id, [aws_route_table.data.id])
  policy            = data.aws_iam_policy_document.endpoint.json

  tags = merge(var.tags, { Name = "${var.name_prefix}-dynamodb" })
}

# ---------------------------------------------------------------------------
# Flow logs — network-layer audit trail (164.312(b))
# ---------------------------------------------------------------------------

resource "aws_cloudwatch_log_group" "flow_logs" {
  name              = "/vpc/${var.name_prefix}/flow-logs"
  retention_in_days = var.log_retention_days
  kms_key_id        = var.flow_logs_kms_key_arn

  tags = var.tags
}

data "aws_iam_policy_document" "flow_logs_assume" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["vpc-flow-logs.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [data.aws_caller_identity.current.account_id]
    }
  }
}

resource "aws_iam_role" "flow_logs" {
  name               = "${var.name_prefix}-vpc-flow-logs"
  assume_role_policy = data.aws_iam_policy_document.flow_logs_assume.json

  tags = var.tags
}

data "aws_iam_policy_document" "flow_logs" {
  statement {
    actions = [
      "logs:CreateLogStream",
      "logs:DescribeLogGroups",
      "logs:DescribeLogStreams",
      "logs:PutLogEvents",
    ]
    resources = ["${aws_cloudwatch_log_group.flow_logs.arn}:*"]
  }
}

resource "aws_iam_role_policy" "flow_logs" {
  name   = "deliver-flow-logs"
  role   = aws_iam_role.flow_logs.id
  policy = data.aws_iam_policy_document.flow_logs.json
}

resource "aws_flow_log" "this" {
  vpc_id                   = aws_vpc.this.id
  traffic_type             = "ALL" # not a variable: accepted-only or rejected-only halves the audit trail
  log_destination_type     = "cloud-watch-logs"
  log_destination          = aws_cloudwatch_log_group.flow_logs.arn
  iam_role_arn             = aws_iam_role.flow_logs.arn
  max_aggregation_interval = 60

  tags = merge(var.tags, { Name = "${var.name_prefix}-flow-logs" })
}
