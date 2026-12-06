output "vpc_id" {
  description = "ID of the VPC."
  value       = aws_vpc.this.id
}

output "vpc_cidr" {
  description = "CIDR block of the VPC."
  value       = aws_vpc.this.cidr_block
}

output "availability_zones" {
  description = "Availability zones the tiers span."
  value       = local.azs
}

output "public_subnet_ids" {
  description = "Public-tier subnet IDs — load balancers and NAT only."
  value       = aws_subnet.public[*].id
}

output "private_subnet_ids" {
  description = "Private-tier subnet IDs — compute lives here (outbound-only internet via NAT)."
  value       = aws_subnet.private[*].id
}

output "data_subnet_ids" {
  description = "Data-tier subnet IDs — databases live here; no route to the internet in either direction."
  value       = aws_subnet.data[*].id
}

output "vpc_endpoint_sg_id" {
  description = "Security group attached to the interface endpoints."
  value       = aws_security_group.vpc_endpoints.id
}

output "nat_public_ips" {
  description = "Public IPs of the NAT gateways (empty when NAT is disabled) — for allowlisting with third parties."
  value       = aws_eip.nat[*].public_ip
}

output "dynamodb_endpoint_id" {
  description = "ID of the DynamoDB gateway endpoint, or null when enable_dynamodb_endpoint is off."
  value       = var.enable_dynamodb_endpoint ? aws_vpc_endpoint.dynamodb_gateway[0].id : null
}
