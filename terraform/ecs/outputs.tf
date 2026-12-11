output "alb_dns_name" {
  description = "The load balancer's DNS name: point your DNS record for the public URL's host at it."
  value       = aws_lb.this.dns_name
}

output "alb_zone_id" {
  description = "The load balancer's hosted zone id, for a Route 53 alias record."
  value       = aws_lb.this.zone_id
}

output "cluster_arn" {
  description = "The ECS cluster."
  value       = local.cluster_arn
}

output "security_group_ids" {
  description = "Security groups of each part, for your own rules."
  value = {
    alb       = aws_security_group.alb.id
    foxtrail  = aws_security_group.foxtrail.id
    devlake   = aws_security_group.devlake.id
    efs       = aws_security_group.efs.id
    collector = var.collector_enabled ? aws_security_group.collector[0].id : null
  }
}

output "efs_file_system_id" {
  description = "The EFS file system holding /data."
  value       = aws_efs_file_system.data.id
}

output "log_groups" {
  description = "CloudWatch log groups."
  value = {
    foxtrail  = aws_cloudwatch_log_group.foxtrail.name
    devlake   = aws_cloudwatch_log_group.devlake.name
    collector = var.collector_enabled ? aws_cloudwatch_log_group.collector[0].name : null
  }
}

output "collector_otlp_http_endpoint" {
  description = "Where agents in the VPC send OTLP over HTTP, when the Collector runs."
  value       = var.collector_enabled ? "http://collector.${local.namespace}:4318" : null
}
