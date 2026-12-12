# One Compute Engine VM running Foxtrail with Docker Compose
# (generic/docker-vm/install.sh), its data disk with daily snapshots, a static
# address, firewall rules, Secret Manager secrets and, optionally, Cloud SQL.

locals {
  sizes = {
    small = {
      machine_type          = "e2-standard-4"
      data_disk_gb          = 150
      database              = "on_vm"
      database_tier         = "db-custom-2-4096"
      database_availability = "ZONAL"
      database_disk_gb      = 50
    }
    medium = {
      machine_type          = "e2-standard-8"
      data_disk_gb          = 350
      database              = "managed"
      database_tier         = "db-custom-2-8192"
      database_availability = "REGIONAL"
      database_disk_gb      = 100
    }
  }

  size = local.sizes[var.size]

  zone                  = coalesce(var.zone, "${var.region}-a")
  machine_type          = coalesce(var.machine_type, local.size.machine_type)
  data_disk_gb          = coalesce(var.data_disk_size_gb, local.size.data_disk_gb)
  database              = coalesce(var.database, local.size.database)
  managed_database      = local.database == "managed"
  database_tier         = coalesce(var.database_tier, local.size.database_tier)
  database_availability = coalesce(var.database_availability_type, local.size.database_availability)
  database_disk_gb      = coalesce(var.database_disk_size_gb, local.size.database_disk_gb)

  host   = regex("^https://([^/:]+)", var.public_url)[0]
  labels = merge({ app = "foxtrail" }, var.labels)

  network    = var.create_network ? google_compute_network.foxtrail[0].id : var.network
  subnetwork = var.create_network ? google_compute_subnetwork.foxtrail[0].id : var.subnetwork

  create_private_service_access = local.managed_database && coalesce(var.create_private_service_access, var.create_network)
}

resource "google_project_service" "apis" {
  for_each = var.enable_apis ? toset(concat(
    ["compute.googleapis.com", "secretmanager.googleapis.com"],
    local.managed_database ? ["sqladmin.googleapis.com", "servicenetworking.googleapis.com"] : [],
  )) : toset([])

  service            = each.value
  disable_on_destroy = false
}

# Network

resource "google_compute_network" "foxtrail" {
  count = var.create_network ? 1 : 0

  name                    = var.name
  auto_create_subnetworks = false

  depends_on = [google_project_service.apis]
}

resource "google_compute_subnetwork" "foxtrail" {
  count = var.create_network ? 1 : 0

  name                     = var.name
  region                   = var.region
  network                  = google_compute_network.foxtrail[0].id
  ip_cidr_range            = var.subnet_cidr
  private_ip_google_access = true
}

# The sign-in page and Let's Encrypt's HTTP challenge. DevLake (8080) and
# PostgreSQL stay on the VM's Docker network and are never opened.
resource "google_compute_firewall" "web" {
  name          = "${var.name}-web"
  network       = local.network
  direction     = "INGRESS"
  source_ranges = var.allowed_cidrs
  target_tags   = [var.name]

  allow {
    protocol = "tcp"
    ports    = ["80", "443"]
  }

  depends_on = [google_project_service.apis]
}

# SSH only through Identity-Aware Proxy's TCP forwarding range:
# gcloud compute ssh --tunnel-through-iap.
resource "google_compute_firewall" "iap_ssh" {
  name          = "${var.name}-iap-ssh"
  network       = local.network
  direction     = "INGRESS"
  source_ranges = ["35.235.240.0/20"]
  target_tags   = [var.name]

  allow {
    protocol = "tcp"
    ports    = ["22"]
  }

  depends_on = [google_project_service.apis]
}

# Private services access, for Cloud SQL's private IP.

resource "google_compute_global_address" "private_service_access" {
  count = local.create_private_service_access ? 1 : 0

  name          = "${var.name}-private-service-access"
  purpose       = "VPC_PEERING"
  address_type  = "INTERNAL"
  prefix_length = var.private_service_access_prefix_length
  network       = local.network
}

resource "google_service_networking_connection" "private_service_access" {
  count = local.create_private_service_access ? 1 : 0

  network                 = local.network
  service                 = "servicenetworking.googleapis.com"
  reserved_peering_ranges = [google_compute_global_address.private_service_access[0].name]

  depends_on = [google_project_service.apis]
}
