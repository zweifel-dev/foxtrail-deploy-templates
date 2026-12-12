# Secret Manager: two empty secrets for the values you bring, and one with
# the values Terraform generates. Only the VM's service account can read them
# (besides you).

locals {
  secret_shells = {
    license_key    = "${var.name}-license-key"
    github_app_key = "${var.name}-github-app-key"
  }
  settings_secret = "${var.name}-settings"
}

# Your license key and GitHub App key. Their values are added with gcloud
# (output put_secrets), never through Terraform, so they stay out of its
# state. The VM waits until both have a value.
resource "google_secret_manager_secret" "shell" {
  for_each = local.secret_shells

  secret_id = each.value
  labels    = local.labels

  replication {
    auto {}
  }

  depends_on = [google_project_service.apis]
}

# Generated once and kept in Terraform state. The VM writes them into
# /opt/foxtrail/compose/.env before install.sh runs, so a rebuilt VM keeps the
# same passwords and secrets (install.sh never changes a value .env has).

resource "random_password" "postgres" {
  length  = 32
  special = false
}

resource "random_password" "foxtrail_db" {
  length  = 32
  special = false
}

resource "random_password" "devlake_db" {
  length  = 32
  special = false
}

resource "random_password" "session" {
  length  = 64
  special = false
}

# DevLake wants 128 upper-case letters.
resource "random_password" "devlake_encryption" {
  length  = 128
  special = false
  lower   = false
  numeric = false
  upper   = true
}

resource "random_password" "initial_admin" {
  length  = 24
  special = false
}

resource "google_secret_manager_secret" "settings" {
  secret_id = local.settings_secret
  labels    = local.labels

  replication {
    auto {}
  }

  depends_on = [google_project_service.apis]
}

resource "google_secret_manager_secret_version" "settings" {
  secret = google_secret_manager_secret.settings.id
  secret_data = join("", [for k, v in merge(
    {
      POSTGRES_PASSWORD               = random_password.postgres.result
      FOXTRAIL_DB_PASSWORD            = random_password.foxtrail_db.result
      DEVLAKE_DB_PASSWORD             = random_password.devlake_db.result
      FOXTRAIL_SESSION_SECRET         = random_password.session.result
      DEVLAKE_ENCRYPTION_SECRET       = random_password.devlake_encryption.result
      FOXTRAIL_INITIAL_ADMIN_PASSWORD = random_password.initial_admin.result
    },
    local.managed_database ? { DATABASE_ADMIN_PASSWORD = random_password.database_admin[0].result } : {},
  ) : "${k}=${v}\n"])
}

resource "google_secret_manager_secret_iam_member" "vm" {
  for_each = merge(local.secret_shells, { settings = local.settings_secret })

  secret_id = each.key == "settings" ? google_secret_manager_secret.settings.id : google_secret_manager_secret.shell[each.key].id
  role      = "roles/secretmanager.secretAccessor"
  member    = "serviceAccount:${google_service_account.vm.email}"
}
