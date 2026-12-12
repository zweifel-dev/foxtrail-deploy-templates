# The VM: Ubuntu 24.04 LTS on amd64, Docker's data on its own disk, a static
# address, and a startup script that installs Foxtrail once the two secrets
# have values.

resource "google_service_account" "vm" {
  account_id   = "${var.name}-vm"
  display_name = "Foxtrail VM"
  description  = "Reads Foxtrail's secrets in Secret Manager; writes logs and metrics."

  depends_on = [google_project_service.apis]
}

# For the Ops Agent, if you install it.
resource "google_project_iam_member" "vm" {
  for_each = toset(["roles/logging.logWriter", "roles/monitoring.metricWriter"])

  project = var.project_id
  role    = each.value
  member  = "serviceAccount:${google_service_account.vm.email}"
}

resource "google_compute_address" "vm" {
  name         = var.name
  region       = var.region
  address_type = "EXTERNAL"
  labels       = local.labels

  depends_on = [google_project_service.apis]
}

# Docker's images and volumes: /data and, when on_vm, the database.
resource "google_compute_disk" "data" {
  name   = "${var.name}-data"
  zone   = local.zone
  type   = "pd-balanced"
  size   = local.data_disk_gb
  labels = local.labels

  # A last snapshot if Terraform ever deletes the disk.
  create_snapshot_before_destroy = true

  depends_on = [google_project_service.apis]
}

# Daily snapshots of both disks, kept snapshot_retention_days, and kept
# after a disk is deleted.
resource "google_compute_resource_policy" "snapshots" {
  name   = "${var.name}-daily"
  region = var.region

  snapshot_schedule_policy {
    schedule {
      daily_schedule {
        days_in_cycle = 1
        start_time    = "04:00"
      }
    }

    retention_policy {
      max_retention_days    = var.snapshot_retention_days
      on_source_disk_delete = "KEEP_AUTO_SNAPSHOTS"
    }

    snapshot_properties {
      labels            = local.labels
      storage_locations = [var.region]
    }
  }

  depends_on = [google_project_service.apis]
}

resource "google_compute_disk_resource_policy_attachment" "data" {
  name = google_compute_resource_policy.snapshots.name
  disk = google_compute_disk.data.name
  zone = local.zone
}

# The boot disk holds /opt/foxtrail (with .env) and the nightly database dumps
# in /var/backups/foxtrail.
resource "google_compute_disk_resource_policy_attachment" "boot" {
  name = google_compute_resource_policy.snapshots.name
  disk = google_compute_instance.foxtrail.name
  zone = local.zone
}

resource "google_compute_instance" "foxtrail" {
  name                      = var.name
  zone                      = local.zone
  machine_type              = local.machine_type
  tags                      = [var.name]
  labels                    = local.labels
  deletion_protection       = var.deletion_protection
  allow_stopping_for_update = true

  boot_disk {
    initialize_params {
      image = "ubuntu-os-cloud/ubuntu-2404-lts-amd64"
      size  = var.boot_disk_size_gb
      type  = "pd-balanced"
    }
  }

  # Seen in the VM as /dev/disk/by-id/google-foxtrail-data.
  attached_disk {
    source      = google_compute_disk.data.id
    device_name = "foxtrail-data"
  }

  network_interface {
    subnetwork = local.subnetwork

    access_config {
      nat_ip = google_compute_address.vm.address
    }
  }

  service_account {
    email  = google_service_account.vm.email
    scopes = ["cloud-platform"]
  }

  shielded_instance_config {
    enable_secure_boot          = true
    enable_vtpm                 = true
    enable_integrity_monitoring = true
  }

  metadata = {
    enable-oslogin = "TRUE"
    startup-script = local.startup_script
  }

  # A new image in the Ubuntu family must not replace the VM.
  lifecycle {
    ignore_changes = [boot_disk[0].initialize_params[0].image]
  }

  depends_on = [
    google_secret_manager_secret_iam_member.vm,
    google_secret_manager_secret_version.settings,
  ]
}

locals {
  startup_script = templatefile("${path.module}/startup.sh.tftpl", {
    bootstrap = file("${path.module}/bootstrap.sh")
    config = {
      PROJECT             = var.project_id
      LICENSE_SECRET      = local.secret_shells.license_key
      GITHUB_APP_SECRET   = local.secret_shells.github_app_key
      SETTINGS_SECRET     = local.settings_secret
      TEMPLATES_REF       = var.templates_ref
      HOST                = local.host
      GITHUB_APP_ID       = var.github_app_id
      ADMIN_EMAIL         = var.initial_admin_email
      DATABASE_HOST       = local.managed_database ? google_sql_database_instance.foxtrail[0].private_ip_address : ""
      DATABASE_ADMIN_USER = local.managed_database ? google_sql_user.admin[0].name : ""
    }
  })
}
