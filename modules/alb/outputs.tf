output "alb_arn" {
  description = "ARN of the load balancer."
  value       = aws_lb.this.arn
}

output "alb_dns_name" {
  description = "DNS name of the load balancer — point your domain's alias record here."
  value       = aws_lb.this.dns_name
}

output "alb_zone_id" {
  description = "Route 53 zone ID of the load balancer, for alias records."
  value       = aws_lb.this.zone_id
}

output "alb_security_group_id" {
  description = "Security group of the ALB — wire into ecs-app's ingress_security_group_ids."
  value       = aws_security_group.alb.id
}

output "target_group_arn" {
  description = "Target group ARN — wire into ecs-app's target_group_arn."
  value       = aws_lb_target_group.this.arn
}

output "waf_web_acl_arn" {
  description = "ARN of the WAF web ACL, or null when enable_waf = false."
  value       = var.enable_waf ? aws_wafv2_web_acl.this[0].arn : null
}
