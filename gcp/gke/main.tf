# Cloud SQL for PostgreSQL 16 with a private IP, a static IP for the GKE
# Ingress, and empty Secret Manager secrets for the license key and the
# GitHub App key. The cluster, the chart and its Kubernetes Secrets are not
# Terraform's: setup.sh and helm make them (output next_steps).

locals {
  sizes = {
    small = {
      database_tier         = "db-custom-2-4096"
      database_availability = "ZONAL"
      database_disk_gb      = 50
    }
    medium = {
      database_tier         = "db-custom-2-8192"
      database_availability = "REGIONAL"
      database_disk_gb      = 100
    }
    large = {
      database_tier         = "db-custom-4-16384"
      database_availability = "REGIONAL"
      database_disk_gb      = 200
    }
  }

  database_tier         = coalesce(var.database_tier, local.sizes[var.size].database_tier)
  database_availability = coalesce(var.database_availability_type, local.sizes[var.size].database_availability)
  database_disk_gb      = coalesce(var.database_disk_size_gb, local.sizes[var.size].database_disk_gb)

  labels = merge({ app = "foxtrail" }, var.labels)

  # The two values you bring. Terraform makes the secrets empty.
  secret_shells = {
    license_key    = "${var.name}-license-key"
    github_app_key = "${var.name}-github-app-key"
  }

  static_ip_name = "${var.name}-ingress"
}

resource "google_project_service" "apis" {
  for_each = var.enable_apis ? toset([
    "compute.googleapis.com",
    "secretmanager.googleapis.com",
    "servicenetworking.googleapis.com",
    "sqladmin.googleapis.com",
  ]) : toset([])

  service            = each.value
  disable_on_destroy = false
}

# Private services access: Cloud SQL's private IP comes from this range.

resource "google_compute_global_address" "private_service_access" {
  count = var.create_private_service_access ? 1 : 0

  name          = "${var.name}-private-service-access"
  purpose       = "VPC_PEERING"
  address_type  = "INTERNAL"
  prefix_length = var.private_service_access_prefix_length
  network       = var.network

  depends_on = [google_project_service.apis]
}

resource "google_service_networking_connection" "private_service_access" {
  count = var.create_private_service_access ? 1 : 0

  network                 = var.network
  service                 = "servicenetworking.googleapis.com"
  reserved_peering_ranges = [google_compute_global_address.private_service_access[0].name]
}

# PostgreSQL 16

# Cloud SQL keeps a deleted instance's name for up to a week, so each
# instance gets a new suffix.
resource "random_id" "database" {
  byte_length = 3
}

resource "google_sql_database_instance" "foxtrail" {
  name                = "${var.name}-${random_id.database.hex}"
  database_version    = "POSTGRES_16"
  region              = var.region
  deletion_protection = var.deletion_protection

  settings {
    edition                     = "ENTERPRISE"
    tier                        = local.database_tier
    availability_type           = local.database_availability
    disk_type                   = "PD_SSD"
    disk_size                   = local.database_disk_gb
    disk_autoresize             = true
    deletion_protection_enabled = var.deletion_protection
    user_labels                 = local.labels

    ip_configuration {
      ipv4_enabled    = false
      private_network = var.network
      ssl_mode        = "ENCRYPTED_ONLY"
    }

    backup_configuration {
      enabled                        = true
      start_time                     = "03:00"
      point_in_time_recovery_enabled = true
      transaction_log_retention_days = min(var.database_backup_retention, 7)

      backup_retention_settings {
        retained_backups = var.database_backup_retention
        retention_unit   = "COUNT"
      }
    }

    # A last backup when the instance is deleted, kept 30 days.
    final_backup_config {
      enabled        = true
      retention_days = 30
    }

    maintenance_window {
      day          = 7
      hour         = 4
      update_track = "stable"
    }
  }

  depends_on = [
    google_project_service.apis,
    google_service_networking_connection.private_service_access,
  ]
}

resource "random_password" "database_admin" {
  length  = 32
  special = false
}

# Cloud SQL's built-in administrator. setup.sh gives it to the chart's
# databaseInit, which creates the foxtrail database and its two roles.
resource "google_sql_user" "admin" {
  instance = google_sql_database_instance.foxtrail.name
  name     = "postgres"
  password = random_password.database_admin.result
}

# The Ingress's address: global for an internet-facing load balancer,
# regional and internal for an internal one.

resource "google_compute_global_address" "ingress" {
  count = var.internal ? 0 : 1

  name   = local.static_ip_name
  labels = local.labels

  depends_on = [google_project_service.apis]
}

resource "google_compute_address" "ingress" {
  count = var.internal ? 1 : 0

  name         = local.static_ip_name
  region       = var.region
  address_type = "INTERNAL"
  subnetwork   = var.subnetwork
  # Lets the HTTPS and HTTP forwarding rules share the address.
  purpose = "SHARED_LOADBALANCER_VIP"
  labels  = local.labels

  depends_on = [google_project_service.apis]
}

# Empty secrets for the license key and the GitHub App key. Their values are
# added with gcloud (output put_secrets), never through Terraform, so they
# stay out of its state.
resource "google_secret_manager_secret" "shell" {
  for_each = local.secret_shells

  secret_id = each.value
  labels    = local.labels

  replication {
    auto {}
  }

  depends_on = [google_project_service.apis]
}
