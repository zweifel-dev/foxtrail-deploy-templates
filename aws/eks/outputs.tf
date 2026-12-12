output "database_host" {
  description = "The RDS endpoint's host name, for setup.sh --database-host."
  value       = aws_db_instance.this.address
}

output "database_admin_user" {
  description = "The database administrator, for setup.sh --database-admin-user."
  value       = aws_db_instance.this.username
}

output "database_admin_password" {
  description = "The database administrator's password, for setup.sh (DATABASE_ADMIN_PASSWORD). Read it with terraform output -raw database_admin_password."
  value       = random_password.database_admin.result
  sensitive   = true
}

output "database_security_group_id" {
  description = "The database's security group, to admit more clients."
  value       = aws_security_group.database.id
}

output "certificate_arn" {
  description = "The ACM certificate for public_url's host: ingress.certificateArn in values.yaml."
  value       = local.certificate_arn
}

output "certificate_validation_record" {
  description = "The DNS record ACM needs before it issues the certificate. null when you gave certificate_arn or route53_zone_id."
  value = var.certificate_arn == null && var.route53_zone_id == null ? {
    name  = local.validation_option.resource_record_name
    type  = local.validation_option.resource_record_type
    value = local.validation_option.resource_record_value
  } : null
}

output "next_steps" {
  description = "The commands that finish the install, run from this folder."
  value       = <<-EOT
    %{if var.certificate_arn == null && var.route53_zone_id == null~}
    0. Add this DNS record so ACM issues the certificate (terraform output certificate_validation_record):
         ${local.validation_option.resource_record_name} ${local.validation_option.resource_record_type} ${local.validation_option.resource_record_value}

    %{endif~}
    1. Point kubectl at the cluster:
         %{if var.cluster_name != null}aws eks update-kubeconfig --region ${var.region} --name ${var.cluster_name}%{else}aws eks update-kubeconfig --region ${var.region} --name <your cluster>%{endif}

    2. Create the Secrets, with license.key and github-app.pem in this folder:
         DATABASE_ADMIN_PASSWORD="$(terraform output -raw database_admin_password)" \
           ../../generic/kubernetes/setup.sh \
           --license-key license.key --github-app-key github-app.pem \
           --database-host ${aws_db_instance.this.address} --database-admin-user ${aws_db_instance.this.username}

    3. In values.yaml, set size: ${var.size} and ingress.certificateArn: ${local.certificate_arn}
       Then install:
         helm install foxtrail ../../charts/foxtrail -n foxtrail -f values.yaml

    4. Point a DNS record for ${local.host} at the load balancer:
         kubectl get ingress -n foxtrail foxtrail
  EOT
}
