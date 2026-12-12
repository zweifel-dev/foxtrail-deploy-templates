output "public_url" {
  description = "Foxtrail's address."
  value       = trimsuffix(var.public_url, "/")
}

output "put_secrets" {
  description = "Run in the folder holding license.key and github-app.pem (needs the AWS CLI and jq): puts the two values you bring into the empty secret, then starts Foxtrail and, once its database-init has run, DevLake again."
  value       = <<-EOT
    jq -n --arg license "$(cat license.key)" --rawfile app github-app.pem \
      '{FOXTRAIL_LICENSE_KEY: $license, FOXTRAIL_GITHUB_APP_PRIVATE_KEY: $app}' \
      | aws secretsmanager put-secret-value --region ${var.region} \
          --secret-id ${aws_secretsmanager_secret.provided.arn} --secret-string file:///dev/stdin
    aws ecs update-service --region ${var.region} --cluster ${module.foxtrail.cluster_name} \
      --service ${module.foxtrail.service_names.foxtrail} --force-new-deployment --query service.serviceName --output text
    aws ecs wait services-stable --region ${var.region} --cluster ${module.foxtrail.cluster_name} \
      --services ${module.foxtrail.service_names.foxtrail}
    aws ecs update-service --region ${var.region} --cluster ${module.foxtrail.cluster_name} \
      --service ${module.foxtrail.service_names.devlake} --force-new-deployment --query service.serviceName --output text
  EOT
}

output "dns_record" {
  description = "The record that sends public_url's host to the load balancer: a CNAME (or a Route 53 alias A record) to this name. With route53_zone_id, Terraform made it."
  value = {
    name    = local.host
    type    = "CNAME"
    value   = module.foxtrail.alb_dns_name
    created = var.route53_zone_id != null
  }
}

output "certificate_validation" {
  description = "The CNAME record that proves to ACM that you own the host. Add it at your DNS provider unless route53_zone_id is set. Empty with certificate_arn."
  value = var.certificate_arn != null ? [] : [
    for option in aws_acm_certificate.this[0].domain_validation_options : {
      name  = option.resource_record_name
      type  = option.resource_record_type
      value = option.resource_record_value
    }
  ]
}

output "certificate_arn" {
  description = "The certificate the load balancer serves."
  value       = var.certificate_arn != null ? var.certificate_arn : aws_acm_certificate.this[0].arn
}

output "alb_dns_name" {
  description = "The load balancer's DNS name."
  value       = module.foxtrail.alb_dns_name
}

output "alb_zone_id" {
  description = "The load balancer's hosted zone id, for a Route 53 alias record."
  value       = module.foxtrail.alb_zone_id
}

output "initial_admin_email" {
  description = "Sign in with this address the first time."
  value       = var.initial_admin_email
}

output "initial_admin_password" {
  description = "The first administrator's generated password: terraform output -raw initial_admin_password."
  value       = random_password.initial_admin.result
  sensitive   = true
}

output "database_endpoint" {
  description = "The RDS instance's host name (private)."
  value       = aws_db_instance.this.address
}

output "database_admin_user" {
  description = "The RDS master user. Its password is DATABASE_ADMIN_URL in the generated secret."
  value       = var.database_admin_user
}

output "generated_secret_arn" {
  description = "The Secrets Manager secret with the generated values."
  value       = aws_secretsmanager_secret.generated.arn
}

output "provided_secret_arn" {
  description = "The Secrets Manager secret for the license key and the GitHub App's private key (put_secrets fills it)."
  value       = aws_secretsmanager_secret.provided.arn
}

output "cluster_name" {
  description = "The ECS cluster."
  value       = module.foxtrail.cluster_name
}

output "service_names" {
  description = "The ECS services."
  value       = module.foxtrail.service_names
}

output "sizes" {
  description = "What the size (and any override) picked."
  value = {
    size              = var.size
    tasks             = module.foxtrail.task_sizes
    instance_type     = module.foxtrail.instance_type
    database_class    = aws_db_instance.this.instance_class
    database_gb       = aws_db_instance.this.allocated_storage
    database_multi_az = aws_db_instance.this.multi_az
  }
}

output "autoscaling_group_name" {
  description = "aws/ecs-ec2 only: the Auto Scaling group of the ECS instances."
  value       = module.foxtrail.autoscaling_group_name
}

output "log_groups" {
  description = "CloudWatch log groups. database-init logs to the foxtrail group under the stream prefix database-init."
  value       = module.foxtrail.log_groups
}
