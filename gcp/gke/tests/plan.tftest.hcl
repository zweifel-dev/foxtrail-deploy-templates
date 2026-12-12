# Plan-only tests with mocked providers: no Google Cloud project needed.
# Run from gcp/gke:  terraform init -backend=false && terraform test

mock_provider "google" {
  override_during = plan

  mock_resource "google_sql_database_instance" {
    defaults = { private_ip_address = "10.30.0.3" }
  }
  mock_resource "google_compute_global_address" {
    defaults = { address = "203.0.113.10" }
  }
  mock_resource "google_compute_address" {
    defaults = { address = "10.10.0.50" }
  }
}

mock_provider "random" {}

variables {
  project_id = "acme-prod"
  network    = "projects/acme-prod/global/networks/default"
}

run "small" {
  command = plan

  assert {
    condition = (
      google_sql_database_instance.foxtrail.settings[0].tier == "db-custom-2-4096" &&
      google_sql_database_instance.foxtrail.settings[0].availability_type == "ZONAL" &&
      google_sql_database_instance.foxtrail.settings[0].disk_size == 50
    )
    error_message = "small: db-custom-2-4096, ZONAL, 50 GB."
  }

  assert {
    condition = (
      google_sql_database_instance.foxtrail.database_version == "POSTGRES_16" &&
      google_sql_database_instance.foxtrail.settings[0].edition == "ENTERPRISE" &&
      google_sql_database_instance.foxtrail.settings[0].disk_type == "PD_SSD" &&
      google_sql_database_instance.foxtrail.settings[0].disk_autoresize
    )
    error_message = "PostgreSQL 16, Enterprise edition, SSD that grows by itself."
  }

  assert {
    condition = (
      !google_sql_database_instance.foxtrail.settings[0].ip_configuration[0].ipv4_enabled &&
      google_sql_database_instance.foxtrail.settings[0].ip_configuration[0].private_network == var.network &&
      google_sql_database_instance.foxtrail.settings[0].ip_configuration[0].ssl_mode == "ENCRYPTED_ONLY"
    )
    error_message = "Private IP only, on the given network, TLS required."
  }

  assert {
    condition = (
      google_sql_database_instance.foxtrail.settings[0].backup_configuration[0].enabled &&
      google_sql_database_instance.foxtrail.settings[0].backup_configuration[0].point_in_time_recovery_enabled &&
      google_sql_database_instance.foxtrail.settings[0].backup_configuration[0].backup_retention_settings[0].retained_backups == 7 &&
      google_sql_database_instance.foxtrail.settings[0].backup_configuration[0].transaction_log_retention_days == 7
    )
    error_message = "Daily backups, 7 kept, with point-in-time recovery."
  }

  assert {
    condition = (
      google_sql_database_instance.foxtrail.deletion_protection &&
      google_sql_database_instance.foxtrail.settings[0].deletion_protection_enabled
    )
    error_message = "The database is protected from deletion by default."
  }

  assert {
    condition = (
      google_sql_database_instance.foxtrail.settings[0].final_backup_config[0].enabled &&
      google_sql_database_instance.foxtrail.settings[0].final_backup_config[0].retention_days == 30
    )
    error_message = "A final backup, kept 30 days, when the instance is deleted."
  }

  assert {
    condition     = length(google_compute_global_address.ingress) == 1 && length(google_compute_address.ingress) == 0
    error_message = "Internet-facing: one global static IP, no regional one."
  }

  assert {
    condition     = output.static_ip_name == "foxtrail-ingress" && output.static_ip_address == "203.0.113.10"
    error_message = "static_ip_name must match values.yaml's ingress.gke.staticIpName."
  }

  assert {
    condition     = length(google_compute_global_address.private_service_access) == 0 && length(google_service_networking_connection.private_service_access) == 0
    error_message = "Private services access is made only when asked."
  }

  assert {
    condition = (
      toset([for s in google_secret_manager_secret.shell : s.secret_id]) == toset(["foxtrail-license-key", "foxtrail-github-app-key"])
    )
    error_message = "Two secret shells: foxtrail-license-key and foxtrail-github-app-key."
  }

  # This template declares no google_secret_manager_secret_version at all:
  # the shells stay empty until put_secrets adds the values.
  assert {
    condition = (
      strcontains(output.put_secrets, "gcloud secrets versions add foxtrail-license-key --project acme-prod --data-file license.key") &&
      strcontains(output.put_secrets, "gcloud secrets versions add foxtrail-github-app-key --project acme-prod --data-file github-app.pem")
    )
    error_message = "put_secrets must give the gcloud command for each secret."
  }

  assert {
    condition = (
      strcontains(output.next_steps, "--database-host 10.30.0.3 --database-admin-user postgres") &&
      strcontains(output.next_steps, "helm install foxtrail ../../charts/foxtrail -n foxtrail -f values.yaml")
    )
    error_message = "next_steps must give the setup.sh and helm commands."
  }

  assert {
    condition     = random_password.database_admin.length >= 32 && !random_password.database_admin.special
    error_message = "The administrator's password is generated: 32 characters, no specials."
  }
}

run "medium" {
  command = plan

  variables {
    size = "medium"
  }

  assert {
    condition = (
      google_sql_database_instance.foxtrail.settings[0].tier == "db-custom-2-8192" &&
      google_sql_database_instance.foxtrail.settings[0].availability_type == "REGIONAL" &&
      google_sql_database_instance.foxtrail.settings[0].disk_size == 100
    )
    error_message = "medium: db-custom-2-8192, REGIONAL, 100 GB."
  }
}

run "large" {
  command = plan

  variables {
    size = "large"
  }

  assert {
    condition = (
      google_sql_database_instance.foxtrail.settings[0].tier == "db-custom-4-16384" &&
      google_sql_database_instance.foxtrail.settings[0].availability_type == "REGIONAL" &&
      google_sql_database_instance.foxtrail.settings[0].disk_size == 200
    )
    error_message = "large: db-custom-4-16384, REGIONAL, 200 GB."
  }
}

run "override_one_number" {
  command = plan

  variables {
    size                  = "small"
    database_disk_size_gb = 120
  }

  assert {
    condition = (
      google_sql_database_instance.foxtrail.settings[0].disk_size == 120 &&
      google_sql_database_instance.foxtrail.settings[0].tier == "db-custom-2-4096"
    )
    error_message = "An override changes only its own number."
  }
}

run "private_service_access" {
  command = plan

  variables {
    create_private_service_access = true
  }

  assert {
    condition = (
      google_compute_global_address.private_service_access[0].purpose == "VPC_PEERING" &&
      google_compute_global_address.private_service_access[0].prefix_length == 20 &&
      google_service_networking_connection.private_service_access[0].service == "servicenetworking.googleapis.com"
    )
    error_message = "create_private_service_access reserves a VPC_PEERING range and connects it."
  }
}

run "internal" {
  command = plan

  variables {
    internal   = true
    subnetwork = "projects/acme-prod/regions/us-central1/subnetworks/gke"
  }

  assert {
    condition = (
      length(google_compute_global_address.ingress) == 0 &&
      google_compute_address.ingress[0].address_type == "INTERNAL" &&
      google_compute_address.ingress[0].subnetwork == var.subnetwork &&
      google_compute_address.ingress[0].region == "us-central1"
    )
    error_message = "internal: a regional internal address in the subnet, no global one."
  }
}

run "internal_needs_subnetwork" {
  command = plan

  variables {
    internal = true
  }

  expect_failures = [var.subnetwork]
}

run "size_is_checked" {
  command = plan

  variables {
    size = "huge"
  }

  expect_failures = [var.size]
}
