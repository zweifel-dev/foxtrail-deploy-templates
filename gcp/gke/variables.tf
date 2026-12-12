# Inputs of the Foxtrail GKE template. terraform.tfvars.example has the few
# you fill in; everything else has a default. Your license key and GitHub App
# key are never variables: Terraform makes empty Secret Manager secrets and
# you add their values with gcloud (output put_secrets).

variable "project_id" {
  description = "The Google Cloud project of your GKE cluster."
  type        = string
}

variable "region" {
  description = "The cluster's region. Cloud SQL and, with internal = true, the static IP are made here."
  type        = string
  default     = "us-central1"
}

variable "size" {
  description = "small (5 to 50 seats), medium (50 to 250) or large (250 to 1,000). Sets the Cloud SQL tier, availability and disk; SIZES.md has the table."
  type        = string
  default     = "small"

  validation {
    condition     = contains(["small", "medium", "large"], var.size)
    error_message = "size must be small, medium or large."
  }
}

variable "network" {
  description = "The cluster's VPC network, as a self-link or id, such as projects/acme-prod/global/networks/default. Cloud SQL gets a private IP on it."
  type        = string
}

variable "create_private_service_access" {
  description = "true: reserve a range and connect the network to Google's service producer network (private services access), which a Cloud SQL private IP needs. Leave false when the network already has it (gcloud services vpc-peerings list --network <name>): this replaces the connection's ranges."
  type        = bool
  default     = false
}

variable "private_service_access_prefix_length" {
  description = "Size of the range reserved for private services access, with create_private_service_access."
  type        = number
  default     = 20
}

variable "internal" {
  description = "false: an internet-facing load balancer with a global static IP and a Google-managed certificate. true: an internal Application Load Balancer with a regional internal IP from subnetwork; you bring the certificate (README) and GitHub cannot deliver webhooks."
  type        = bool
  default     = false
}

variable "subnetwork" {
  description = "With internal = true: the cluster's subnet (self-link or id), where the internal static IP is reserved."
  type        = string
  default     = null

  validation {
    condition     = !var.internal || var.subnetwork != null
    error_message = "internal = true needs subnetwork, the subnet the internal IP comes from."
  }
}

variable "name" {
  description = "Prefix of every resource name. The default gives secrets foxtrail-license-key and foxtrail-github-app-key and the address foxtrail-ingress."
  type        = string
  default     = "foxtrail"

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{0,19}$", var.name))
    error_message = "name must start with a letter and have at most 20 lower-case letters, digits and hyphens."
  }
}

variable "labels" {
  description = "Labels added to every resource that takes them."
  type        = map(string)
  default     = {}
}

variable "enable_apis" {
  description = "Turn on the Compute Engine, Cloud SQL Admin, Service Networking and Secret Manager APIs in the project. They stay on after terraform destroy."
  type        = bool
  default     = true
}

variable "deletion_protection" {
  description = "Protects the Cloud SQL instance from deletion, in Terraform and in Google Cloud. Set false and apply before terraform destroy."
  type        = bool
  default     = true
}

# Overrides of what size sets. null: from size.

variable "database_tier" {
  description = "Cloud SQL machine tier, such as db-custom-4-16384. null: from size."
  type        = string
  default     = null
}

variable "database_availability_type" {
  description = "ZONAL or REGIONAL (a standby in a second zone). null: from size."
  type        = string
  default     = null

  validation {
    condition     = var.database_availability_type == null || contains(["ZONAL", "REGIONAL"], coalesce(var.database_availability_type, "ZONAL"))
    error_message = "database_availability_type must be ZONAL or REGIONAL."
  }
}

variable "database_disk_size_gb" {
  description = "Cloud SQL disk in GB at creation. It grows by itself after that. null: from size."
  type        = number
  default     = null
}

variable "database_backup_retention" {
  description = "Daily backups kept, and days of point-in-time recovery logs (at most 7 for logs)."
  type        = number
  default     = 7
}
