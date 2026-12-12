locals {
  static_ip_address = var.internal ? google_compute_address.ingress[0].address : google_compute_global_address.ingress[0].address
}

output "database_host" {
  description = "Cloud SQL's private IP: setup.sh --database-host."
  value       = google_sql_database_instance.foxtrail.private_ip_address
}

output "database_admin_user" {
  description = "Cloud SQL's administrator: setup.sh --database-admin-user."
  value       = google_sql_user.admin.name
}

output "database_admin_password" {
  description = "The administrator's password: DATABASE_ADMIN_PASSWORD for setup.sh. terraform output -raw database_admin_password"
  value       = random_password.database_admin.result
  sensitive   = true
}

output "database_instance" {
  description = "The Cloud SQL instance's name."
  value       = google_sql_database_instance.foxtrail.name
}

output "static_ip_name" {
  description = "The reserved address's name: ingress.gke.staticIpName in values.yaml."
  value       = local.static_ip_name
}

output "static_ip_address" {
  description = "The reserved address: point your DNS record at it."
  value       = local.static_ip_address
}

output "secret_names" {
  description = "The Secret Manager secrets for the license key and the GitHub App key."
  value       = { for k, s in google_secret_manager_secret.shell : k => s.secret_id }
}

output "put_secrets" {
  description = "Adds your license key and GitHub App key to Secret Manager, from license.key and github-app.pem in the current folder."
  value       = <<-EOT
    gcloud secrets versions add ${local.secret_shells.license_key} --project ${var.project_id} --data-file license.key
    gcloud secrets versions add ${local.secret_shells.github_app_key} --project ${var.project_id} --data-file github-app.pem
  EOT
}

output "next_steps" {
  description = "The commands that put the secrets in the cluster and install the chart, run from this folder with kubectl pointed at the cluster."
  value       = <<-EOT
    # 1. Copy the two secrets from Secret Manager into files (removed after step 2).
    gcloud secrets versions access latest --secret ${local.secret_shells.license_key} --project ${var.project_id} --out-file license.key
    gcloud secrets versions access latest --secret ${local.secret_shells.github_app_key} --project ${var.project_id} --out-file github-app.pem

    # 2. Create the Kubernetes Secrets (namespace foxtrail).
    DATABASE_ADMIN_PASSWORD="$(terraform output -raw database_admin_password)" ../../generic/kubernetes/setup.sh \
      --license-key license.key --github-app-key github-app.pem \
      --database-host ${google_sql_database_instance.foxtrail.private_ip_address} --database-admin-user ${google_sql_user.admin.name}
    rm license.key github-app.pem

    # 3. Install. values.yaml has ingress.gke.staticIpName: ${local.static_ip_name}.
    helm install foxtrail ../../charts/foxtrail -n foxtrail -f values.yaml

    # 4. Point DNS for your host at ${local.static_ip_address}.
  EOT
}
