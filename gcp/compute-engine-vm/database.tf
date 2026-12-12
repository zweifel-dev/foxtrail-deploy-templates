# Cloud SQL for PostgreSQL 16, with database = managed. install.sh creates the
# foxtrail database and its two roles there with the administrator below.

# Cloud SQL keeps a deleted instance's name for up to a week, so each
# instance gets a new suffix.
resource "random_id" "database" {
  count = local.managed_database ? 1 : 0

  byte_length = 3
}

resource "google_sql_database_instance" "foxtrail" {
  count = local.managed_database ? 1 : 0

  name                = "${var.name}-${random_id.database[0].hex}"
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

    # The primary in the VM's zone.
    location_preference {
      zone = local.zone
    }

    ip_configuration {
      ipv4_enabled    = false
      private_network = local.network
      ssl_mode        = "ENCRYPTED_ONLY"
    }

    backup_configuration {
      enabled                        = true
      start_time                     = "03:00"
      point_in_time_recovery_enabled = true
      transaction_log_retention_days = 7

      backup_retention_settings {
        retained_backups = 7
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
  count = local.managed_database ? 1 : 0

  length  = 32
  special = false
}

resource "google_sql_user" "admin" {
  count = local.managed_database ? 1 : 0

  instance = google_sql_database_instance.foxtrail[0].name
  name     = "postgres"
  password = random_password.database_admin[0].result
}
