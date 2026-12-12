# Plan-only tests with mocked providers: no Google Cloud project needed.
# Run from gcp/compute-engine-vm:  terraform init -backend=false && terraform test

mock_provider "google" {
  override_during = plan

  mock_resource "google_sql_database_instance" {
    defaults = { private_ip_address = "10.30.0.3" }
  }
  mock_resource "google_compute_address" {
    defaults = { address = "203.0.113.20" }
  }
  mock_resource "google_service_account" {
    defaults = { email = "foxtrail-vm@example.com" }
  }
  mock_resource "google_compute_network" {
    defaults = { id = "projects/acme-prod/global/networks/foxtrail" }
  }
  mock_resource "google_compute_subnetwork" {
    defaults = { id = "projects/acme-prod/regions/us-central1/subnetworks/foxtrail" }
  }
}

mock_provider "random" {}

variables {
  project_id          = "acme-prod"
  public_url          = "https://foxtrail.acme.example.com"
  github_app_id       = "123456"
  initial_admin_email = "platform-admin@acme.example.com"
}

run "small" {
  command = plan

  override_resource {
    override_during = plan
    target          = google_secret_manager_secret.settings
    values          = { id = "projects/acme-prod/secrets/foxtrail-settings" }
  }
  override_resource {
    override_during = plan
    target          = google_secret_manager_secret.shell["license_key"]
    values          = { id = "projects/acme-prod/secrets/foxtrail-license-key" }
  }
  override_resource {
    override_during = plan
    target          = google_secret_manager_secret.shell["github_app_key"]
    values          = { id = "projects/acme-prod/secrets/foxtrail-github-app-key" }
  }

  assert {
    condition     = google_compute_instance.foxtrail.machine_type == "e2-standard-4" && google_compute_instance.foxtrail.zone == "us-central1-a"
    error_message = "small: e2-standard-4 in <region>-a."
  }

  assert {
    condition = (
      google_compute_instance.foxtrail.boot_disk[0].initialize_params[0].image == "ubuntu-os-cloud/ubuntu-2404-lts-amd64" &&
      google_compute_instance.foxtrail.boot_disk[0].initialize_params[0].size == 30
    )
    error_message = "Ubuntu 24.04 LTS amd64 on a 30 GB boot disk."
  }

  assert {
    condition = (
      google_compute_disk.data.size == 150 &&
      google_compute_disk.data.type == "pd-balanced" &&
      google_compute_instance.foxtrail.attached_disk[0].device_name == "foxtrail-data"
    )
    error_message = "small: a 150 GB pd-balanced data disk, attached as foxtrail-data."
  }

  assert {
    condition = (
      google_compute_resource_policy.snapshots.snapshot_schedule_policy[0].schedule[0].daily_schedule[0].days_in_cycle == 1 &&
      google_compute_resource_policy.snapshots.snapshot_schedule_policy[0].retention_policy[0].max_retention_days == 7 &&
      google_compute_disk_resource_policy_attachment.data.disk == google_compute_disk.data.name &&
      google_compute_disk_resource_policy_attachment.boot.disk == google_compute_instance.foxtrail.name
    )
    error_message = "Daily snapshots of the data and boot disks, 7 kept."
  }

  assert {
    condition = (
      strcontains(local.startup_script, "/var/lib/docker ext4") &&
      strcontains(local.startup_script, "systemctl enable foxtrail-bootstrap.service") &&
      strcontains(local.startup_script, "HOST='foxtrail.acme.example.com'") &&
      strcontains(local.startup_script, "TEMPLATES_REF='v0.2.0'") &&
      strcontains(local.startup_script, "DATABASE_HOST=''") &&
      strcontains(local.startup_script, "generic/docker-vm/install.sh")
    )
    error_message = "The startup script mounts the data disk at /var/lib/docker and starts foxtrail-bootstrap with the right settings."
  }

  assert {
    condition = (
      strcontains(local.startup_script, "secretmanager.googleapis.com/v1/projects/$PROJECT/secrets/$1/versions/latest:access") &&
      strcontains(local.startup_script, "computeMetadata/v1/instance/service-accounts/default/token")
    )
    error_message = "The VM reads the secrets through the metadata server's token and Secret Manager's REST API."
  }

  assert {
    condition = (
      length(google_sql_database_instance.foxtrail) == 0 &&
      length(google_service_networking_connection.private_service_access) == 0 &&
      output.database == "on_vm"
    )
    error_message = "small: the database runs on the VM; no Cloud SQL."
  }

  assert {
    condition = (
      google_compute_address.vm.address_type == "EXTERNAL" &&
      google_compute_instance.foxtrail.network_interface[0].access_config[0].nat_ip == "203.0.113.20"
    )
    error_message = "A static external address on the VM."
  }

  assert {
    condition = (
      google_compute_firewall.web.source_ranges == toset(["0.0.0.0/0"]) &&
      toset(flatten([for a in google_compute_firewall.web.allow : a.ports])) == toset(["80", "443"]) &&
      google_compute_firewall.iap_ssh.source_ranges == toset(["35.235.240.0/20"]) &&
      toset(flatten([for a in google_compute_firewall.iap_ssh.allow : a.ports])) == toset(["22"])
    )
    error_message = "80 and 443 from allowed_cidrs; 22 only from IAP's range."
  }

  assert {
    condition = (
      toset([for s in google_secret_manager_secret.shell : s.secret_id]) == toset(["foxtrail-license-key", "foxtrail-github-app-key"])
    )
    error_message = "Two secret shells: foxtrail-license-key and foxtrail-github-app-key."
  }

  assert {
    condition = (
      google_secret_manager_secret_version.settings.secret == google_secret_manager_secret.settings.id &&
      !contains([for s in google_secret_manager_secret.shell : s.id], google_secret_manager_secret_version.settings.secret)
    )
    error_message = "The only secret version is the generated settings; the two shells have none."
  }

  assert {
    condition = (
      length(google_secret_manager_secret_iam_member.vm) == 3 &&
      alltrue([for m in google_secret_manager_secret_iam_member.vm : m.role == "roles/secretmanager.secretAccessor" && m.member == "serviceAccount:foxtrail-vm@example.com"])
    )
    error_message = "The VM's service account may read exactly the three secrets."
  }

  assert {
    condition     = google_compute_instance.foxtrail.service_account[0].email == "foxtrail-vm@example.com"
    error_message = "The VM runs as its own service account."
  }

  assert {
    condition = (
      random_password.devlake_encryption.length == 128 &&
      random_password.devlake_encryption.upper && !random_password.devlake_encryption.lower &&
      !random_password.devlake_encryption.numeric && !random_password.devlake_encryption.special
    )
    error_message = "DevLake's encryption secret: 128 upper-case letters."
  }

  assert {
    condition     = google_compute_network.foxtrail[0].auto_create_subnetworks == false && google_compute_subnetwork.foxtrail[0].ip_cidr_range == "10.20.0.0/24"
    error_message = "create_network makes a custom-mode VPC with one subnet."
  }

  assert {
    condition     = google_compute_instance.foxtrail.deletion_protection
    error_message = "The VM is protected from deletion by default."
  }
}

run "medium" {
  command = plan

  variables {
    size = "medium"
  }

  assert {
    condition     = google_compute_instance.foxtrail.machine_type == "e2-standard-8" && google_compute_disk.data.size == 350
    error_message = "medium: e2-standard-8 with a 350 GB data disk."
  }

  assert {
    condition = (
      output.database == "managed" &&
      google_sql_database_instance.foxtrail[0].settings[0].tier == "db-custom-2-8192" &&
      google_sql_database_instance.foxtrail[0].settings[0].availability_type == "REGIONAL" &&
      google_sql_database_instance.foxtrail[0].settings[0].disk_size == 100 &&
      google_sql_database_instance.foxtrail[0].settings[0].edition == "ENTERPRISE" &&
      google_sql_database_instance.foxtrail[0].database_version == "POSTGRES_16"
    )
    error_message = "medium: Cloud SQL PostgreSQL 16, db-custom-2-8192, REGIONAL, 100 GB."
  }

  assert {
    condition = (
      !google_sql_database_instance.foxtrail[0].settings[0].ip_configuration[0].ipv4_enabled &&
      google_sql_database_instance.foxtrail[0].settings[0].ip_configuration[0].ssl_mode == "ENCRYPTED_ONLY" &&
      google_sql_database_instance.foxtrail[0].settings[0].backup_configuration[0].point_in_time_recovery_enabled &&
      google_sql_database_instance.foxtrail[0].settings[0].backup_configuration[0].backup_retention_settings[0].retained_backups == 7 &&
      google_sql_database_instance.foxtrail[0].deletion_protection
    )
    error_message = "Cloud SQL: private IP only, TLS, 7 days of backups with PITR, deletion protection."
  }

  assert {
    condition     = length(google_service_networking_connection.private_service_access) == 1
    error_message = "A created network gets private services access for Cloud SQL."
  }

  assert {
    condition = (
      strcontains(local.startup_script, "DATABASE_HOST='10.30.0.3'") &&
      strcontains(local.startup_script, "DATABASE_ADMIN_USER='postgres'")
    )
    error_message = "medium: install.sh gets --database-host and --database-admin-user."
  }
}

run "small_with_cloud_sql" {
  command = plan

  variables {
    size     = "small"
    database = "managed"
  }

  assert {
    condition = (
      google_compute_instance.foxtrail.machine_type == "e2-standard-4" &&
      google_sql_database_instance.foxtrail[0].settings[0].tier == "db-custom-2-4096" &&
      google_sql_database_instance.foxtrail[0].settings[0].availability_type == "ZONAL" &&
      google_sql_database_instance.foxtrail[0].settings[0].disk_size == 50
    )
    error_message = "small with database = managed: db-custom-2-4096, ZONAL, 50 GB."
  }
}

run "medium_on_vm" {
  command = plan

  variables {
    size     = "medium"
    database = "on_vm"
  }

  assert {
    condition     = length(google_sql_database_instance.foxtrail) == 0 && google_compute_instance.foxtrail.machine_type == "e2-standard-8"
    error_message = "medium with database = on_vm: no Cloud SQL."
  }
}

run "existing_network" {
  command = plan

  variables {
    size           = "medium"
    create_network = false
    network        = "projects/acme-prod/global/networks/shared"
    subnetwork     = "projects/acme-prod/regions/us-central1/subnetworks/apps"
  }

  assert {
    condition = (
      length(google_compute_network.foxtrail) == 0 &&
      google_compute_instance.foxtrail.network_interface[0].subnetwork == var.subnetwork &&
      google_compute_firewall.web.network == var.network &&
      length(google_service_networking_connection.private_service_access) == 0
    )
    error_message = "An existing network is used as given, without touching its private services access."
  }
}

run "override_one_number" {
  command = plan

  variables {
    data_disk_size_gb = 300
  }

  assert {
    condition     = google_compute_disk.data.size == 300 && google_compute_instance.foxtrail.machine_type == "e2-standard-4"
    error_message = "An override changes only its own number."
  }
}

run "large_is_rejected" {
  command = plan

  variables {
    size = "large"
  }

  expect_failures = [var.size]
}

run "existing_network_needs_ids" {
  command = plan

  variables {
    create_network = false
  }

  expect_failures = [var.network, var.subnetwork]
}
