output "public_ip" {
  description = "The VM's Elastic IP: point an A record for public_url's host at it."
  value       = aws_eip.vm.public_ip
}

output "dns_record" {
  description = "The DNS record to add."
  value       = "${local.host}. A ${aws_eip.vm.public_ip}"
}

output "instance_id" {
  description = "The VM, for Session Manager: aws ssm start-session --target <id>."
  value       = aws_instance.vm.id
}

output "put_secrets" {
  description = "Commands that put your license key and the GitHub App's private key into Secrets Manager, from the files license.key and github-app.pem. The VM picks them up within a minute."
  value       = <<-EOT
    aws secretsmanager put-secret-value --region ${var.region} \
      --secret-id ${aws_secretsmanager_secret.license_key.arn} \
      --secret-string file://license.key
    aws secretsmanager put-secret-value --region ${var.region} \
      --secret-id ${aws_secretsmanager_secret.github_app_key.arn} \
      --secret-string file://github-app.pem
  EOT
}

output "database_host" {
  description = "The RDS endpoint's host name (database = managed), or null."
  value       = one(aws_db_instance.this[*].address)
}

output "database_admin_user" {
  description = "The RDS administrator (database = managed), or null."
  value       = local.managed_db ? var.database_admin_user : null
}

output "database_admin_password" {
  description = "The RDS administrator's password (database = managed), or null. Also in Secrets Manager, where the VM reads it."
  value       = one(random_password.database_admin[*].result)
  sensitive   = true
}

output "next_steps" {
  description = "What to do after terraform apply."
  value       = <<-EOT
    1. Put the two secrets (terraform output -raw put_secrets shows the commands):
         aws secretsmanager put-secret-value --region ${var.region} --secret-id ${aws_secretsmanager_secret.license_key.arn} --secret-string file://license.key
         aws secretsmanager put-secret-value --region ${var.region} --secret-id ${aws_secretsmanager_secret.github_app_key.arn} --secret-string file://github-app.pem

    2. Add a DNS record: ${local.host}. A ${aws_eip.vm.public_ip}

    3. Follow the install on the VM, then read the first administrator's one-time password:
         aws ssm start-session --region ${var.region} --target ${aws_instance.vm.id}
         sudo journalctl -fu foxtrail-bootstrap
         sudo grep FOXTRAIL_INITIAL_ADMIN_PASSWORD /opt/foxtrail/compose/.env

    4. Open ${trimsuffix(var.public_url, "/")} and sign in as ${var.initial_admin_email}.
  EOT
}
