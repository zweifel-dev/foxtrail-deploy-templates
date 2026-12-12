output "public_ip" {
  description = "The VM's static address: point your DNS record for public_url's host at it."
  value       = google_compute_address.vm.address
}

output "instance_name" {
  description = "The VM's name."
  value       = google_compute_instance.foxtrail.name
}

output "zone" {
  description = "The VM's zone."
  value       = local.zone
}

output "database" {
  description = "on_vm or managed."
  value       = local.database
}

output "database_host" {
  description = "With database = managed: Cloud SQL's private IP. Empty when the database runs on the VM."
  value       = local.managed_database ? google_sql_database_instance.foxtrail[0].private_ip_address : ""
}

output "database_admin_user" {
  description = "With database = managed: Cloud SQL's administrator."
  value       = local.managed_database ? google_sql_user.admin[0].name : ""
}

output "database_admin_password" {
  description = "With database = managed: the administrator's password."
  value       = local.managed_database ? random_password.database_admin[0].result : ""
  sensitive   = true
}

output "initial_admin_password" {
  description = "The first administrator's one-time password: terraform output -raw initial_admin_password"
  value       = random_password.initial_admin.result
  sensitive   = true
}

output "secret_names" {
  description = "The Secret Manager secrets: your two values, and the one with the generated values."
  value       = merge({ for k, s in google_secret_manager_secret.shell : k => s.secret_id }, { settings = google_secret_manager_secret.settings.secret_id })
}

output "put_secrets" {
  description = "Adds your license key and GitHub App key to Secret Manager, from license.key and github-app.pem in the current folder. The VM installs Foxtrail within a minute or two of the second one."
  value       = <<-EOT
    gcloud secrets versions add ${local.secret_shells.license_key} --project ${var.project_id} --data-file license.key
    gcloud secrets versions add ${local.secret_shells.github_app_key} --project ${var.project_id} --data-file github-app.pem
  EOT
}

output "ssh_command" {
  description = "SSH to the VM through Identity-Aware Proxy."
  value       = "gcloud compute ssh ${google_compute_instance.foxtrail.name} --project ${var.project_id} --zone ${local.zone} --tunnel-through-iap"
}

output "next_steps" {
  description = "What to do after terraform apply."
  value       = <<-EOT
    # 1. Add your two secrets (from license.key and github-app.pem in this folder).
    gcloud secrets versions add ${local.secret_shells.license_key} --project ${var.project_id} --data-file license.key
    gcloud secrets versions add ${local.secret_shells.github_app_key} --project ${var.project_id} --data-file github-app.pem

    # 2. Point an A record for ${local.host} at ${google_compute_address.vm.address}.

    # 3. Follow the install (up to 15 minutes for the first start).
    gcloud compute ssh ${google_compute_instance.foxtrail.name} --project ${var.project_id} --zone ${local.zone} --tunnel-through-iap -- sudo journalctl -fu foxtrail-bootstrap

    # 4. Sign in at ${trimsuffix(var.public_url, "/")} as ${var.initial_admin_email}, with:
    terraform output -raw initial_admin_password
  EOT
}
