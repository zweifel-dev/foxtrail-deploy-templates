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

output "cluster_name" {
  description = "The ECS cluster's name, for aws ecs commands."
  value       = element(split("/", local.cluster_arn), 1)
}

output "service_names" {
  description = "The ECS services, for aws ecs update-service."
  value = {
    foxtrail  = aws_ecs_service.foxtrail.name
    devlake   = aws_ecs_service.devlake.name
    collector = var.collector_enabled ? aws_ecs_service.collector[0].name : null
  }
}

output "task_sizes" {
  description = "CPU units and memory (MiB) of the Foxtrail and DevLake tasks, from size and the overrides."
  value = {
    foxtrail = { cpu = local.foxtrail_cpu, memory = local.foxtrail_memory }
    devlake  = { cpu = local.devlake_cpu, memory = local.devlake_memory }
  }
}

output "autoscaling_group_name" {
  description = "With capacity ec2, the Auto Scaling group of the ECS instances."
  value       = local.fargate ? null : aws_autoscaling_group.ec2[0].name
}

output "instance_type" {
  description = "With capacity ec2, the instance type."
  value       = local.fargate ? null : local.instance_type
}
