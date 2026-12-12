# Inputs of the Foxtrail Compute Engine VM template. terraform.tfvars.example
# has the few you fill in; everything else has a default. Your license key and
# GitHub App key are never variables: Terraform makes empty Secret Manager
# secrets, you add their values with gcloud (output put_secrets), and the VM
# picks them up.

variable "project_id" {
  description = "The Google Cloud project to create everything in."
  type        = string
}

variable "region" {
  description = "Region of the VM, its address and the database."
  type        = string
  default     = "us-central1"
}

variable "zone" {
  description = "Zone of the VM and its disks. null: <region>-a."
  type        = string
  default     = null
}

variable "size" {
  description = "small (5 to 50 seats) or medium (50 to 250). large is not offered on one VM. Sets the machine type, the data disk and the database default; SIZES.md has the table."
  type        = string
  default     = "small"

  validation {
    condition     = contains(["small", "medium"], var.size)
    error_message = "size must be small or medium. large (250 to 1,000 seats) needs more than one machine: use gcp/gke (GKE Autopilot) instead."
  }
}

variable "public_url" {
  description = "The https:// address people and MCP clients use, such as https://foxtrail.acme.example.com. Its DNS record must point at the VM's address (output public_ip)."
  type        = string

  validation {
    condition     = can(regex("^https://[^/:]+/?$", var.public_url))
    error_message = "public_url must be an https:// address with no path or port, such as https://foxtrail.acme.example.com."
  }
}

variable "github_app_id" {
  description = "Your GitHub App's id."
  type        = string

  validation {
    condition     = can(regex("^[0-9]+$", var.github_app_id))
    error_message = "github_app_id is a number, such as \"123456\"."
  }
}

variable "initial_admin_email" {
  description = "The first administrator's email address."
  type        = string

  validation {
    condition     = can(regex("^[^@\\s]+@[^@\\s]+$", var.initial_admin_email))
    error_message = "initial_admin_email must be an email address."
  }
}

variable "database" {
  description = "on_vm: PostgreSQL 16 in Docker on the VM, dumped nightly. managed: Cloud SQL for PostgreSQL 16 with a private IP. null: on_vm for small, managed for medium."
  type        = string
  default     = null

  validation {
    condition     = var.database == null || contains(["on_vm", "managed"], coalesce(var.database, "on_vm"))
    error_message = "database must be on_vm or managed."
  }
}

variable "allowed_cidrs" {
  description = "Address ranges allowed to reach ports 80 and 443. The default lets anyone reach the sign-in page, which Let's Encrypt and GitHub webhooks need; narrow it only if you use --tls internal or a certificate from elsewhere."
  type        = list(string)
  default     = ["0.0.0.0/0"]
}

# Network

variable "create_network" {
  description = "true: create a VPC network and one subnet for the VM. false: use network and subnetwork."
  type        = bool
  default     = true
}

variable "subnet_cidr" {
  description = "The created subnet's range, with create_network."
  type        = string
  default     = "10.20.0.0/24"
}

variable "network" {
  description = "With create_network = false: your VPC network (self-link or id)."
  type        = string
  default     = null

  validation {
    condition     = var.create_network || var.network != null
    error_message = "create_network = false needs network."
  }
}

variable "subnetwork" {
  description = "With create_network = false: the subnet for the VM (self-link or id), in region."
  type        = string
  default     = null

  validation {
    condition     = var.create_network || var.subnetwork != null
    error_message = "create_network = false needs subnetwork."
  }
}

variable "create_private_service_access" {
  description = "With database = managed: reserve a range and connect the network to Google's service producer network, which a Cloud SQL private IP needs. null: true with create_network, false otherwise (on an existing network that already has it, creating it again replaces its ranges)."
  type        = bool
  default     = null
}

variable "private_service_access_prefix_length" {
  description = "Size of the range reserved for private services access."
  type        = number
  default     = 20
}

# Overrides of what size sets. null: from size.

variable "machine_type" {
  description = "The VM's machine type. null: e2-standard-4 (small) or e2-standard-8 (medium)."
  type        = string
  default     = null
}

variable "data_disk_size_gb" {
  description = "The data disk at /var/lib/docker, in GB: Docker's images and volumes (/data, and the database when on_vm). It can grow later, not shrink. null: 150 (small) or 350 (medium)."
  type        = number
  default     = null
}

variable "boot_disk_size_gb" {
  description = "The boot disk, in GB."
  type        = number
  default     = 30
}

variable "database_tier" {
  description = "With database = managed: the Cloud SQL tier. null: db-custom-2-4096 (small) or db-custom-2-8192 (medium)."
  type        = string
  default     = null
}

variable "database_availability_type" {
  description = "With database = managed: ZONAL or REGIONAL (a standby in a second zone). null: ZONAL for small, REGIONAL for medium."
  type        = string
  default     = null

  validation {
    condition     = var.database_availability_type == null || contains(["ZONAL", "REGIONAL"], coalesce(var.database_availability_type, "ZONAL"))
    error_message = "database_availability_type must be ZONAL or REGIONAL."
  }
}

variable "database_disk_size_gb" {
  description = "With database = managed: the Cloud SQL disk in GB at creation; it grows by itself. null: 50 (small) or 100 (medium)."
  type        = number
  default     = null
}

# Everything else

variable "name" {
  description = "Prefix of every resource name, and the VM's name. The default gives secrets foxtrail-license-key and foxtrail-github-app-key."
  type        = string
  default     = "foxtrail"

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{0,19}$", var.name))
    error_message = "name must start with a letter and have at most 20 lower-case letters, digits and hyphens."
  }
}

variable "templates_ref" {
  description = "The release tag of foxtrail-deploy-templates the VM checks out into /opt/foxtrail on its first start."
  type        = string
  default     = "v0.2.0"
}

variable "snapshot_retention_days" {
  description = "Days the daily disk snapshots are kept."
  type        = number
  default     = 7
}

variable "labels" {
  description = "Labels added to every resource that takes them."
  type        = map(string)
  default     = {}
}

variable "enable_apis" {
  description = "Turn on the Compute Engine, Secret Manager and (with database = managed) Cloud SQL Admin and Service Networking APIs. They stay on after terraform destroy."
  type        = bool
  default     = true
}

variable "deletion_protection" {
  description = "Protects the VM and the Cloud SQL instance from deletion. Set false and apply before terraform destroy."
  type        = bool
  default     = true
}
