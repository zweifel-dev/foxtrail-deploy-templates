# Inputs of the Foxtrail EC2 VM template. terraform.tfvars.example has the
# few you set; everything else has a default. Secrets are never variables.

variable "region" {
  description = "AWS Region, such as us-east-1."
  type        = string
}

variable "size" {
  description = "small (5 to 50 seats) or medium (50 to 250). See SIZES.md."
  type        = string
  default     = "small"

  validation {
    condition     = var.size != "large"
    error_message = "large is not offered on one VM. Use the EKS template (aws/eks) or a container-service template for 250 seats and more."
  }

  validation {
    condition     = contains(["small", "medium", "large"], var.size)
    error_message = "size must be small or medium."
  }
}

variable "name" {
  description = "Name prefix for every resource, such as acme-foxtrail."
  type        = string
  default     = "foxtrail"

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{0,39}$", var.name))
    error_message = "name must start with a letter and hold only lower-case letters, digits and hyphens (at most 40)."
  }
}

variable "tags" {
  description = "Tags added to every resource that takes them."
  type        = map(string)
  default     = {}
}

# Foxtrail

variable "public_url" {
  description = "The https:// address people and MCP clients use, such as https://foxtrail.acme.example.com. Point its DNS record at output public_ip."
  type        = string

  validation {
    condition     = can(regex("^https://[^/:]+/?$", var.public_url))
    error_message = "public_url must be an https:// address with no path or port, such as https://foxtrail.acme.example.com."
  }
}

variable "github_app_id" {
  description = "Your GitHub App's id (the App's settings page, \"App ID\")."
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

variable "tls" {
  description = "acme: Caddy gets a Let's Encrypt certificate, which needs ports 80 and 443 open to the internet (allowed_cidrs 0.0.0.0/0). internal: Caddy's own certificate authority, for a private name; your browsers must trust it."
  type        = string
  default     = "acme"

  validation {
    condition     = contains(["acme", "internal"], var.tls)
    error_message = "tls must be acme or internal."
  }
}

variable "templates_ref" {
  description = "The release tag of foxtrail-deploy-templates the VM checks out into /opt/foxtrail at first start."
  type        = string
  default     = "v0.2.0"
}

# Database

variable "database" {
  description = "on_vm: PostgreSQL 16 runs on the VM with a nightly dump. managed: Amazon RDS for PostgreSQL 16. Default from size: on_vm for small, managed for medium."
  type        = string
  default     = null

  validation {
    condition     = var.database == null || contains(["on_vm", "managed"], coalesce(var.database, "on_vm"))
    error_message = "database must be on_vm or managed."
  }
}

variable "database_instance_class" {
  description = "RDS instance class (database = managed). Default from size: small db.t4g.medium, medium db.m7g.large."
  type        = string
  default     = null
}

variable "database_storage_gb" {
  description = "RDS storage in GB, gp3 (database = managed). Default from size: small 50, medium 100."
  type        = number
  default     = null
}

variable "database_multi_az" {
  description = "A standby in a second Availability Zone (database = managed). Default from size: false for small, true for medium."
  type        = bool
  default     = null
}

variable "database_engine_version" {
  description = "PostgreSQL version on RDS. 16 takes RDS's default minor version; minor upgrades then apply in the maintenance window."
  type        = string
  default     = "16"

  validation {
    condition     = can(regex("^16(\\.[0-9]+)?$", var.database_engine_version))
    error_message = "Foxtrail runs on PostgreSQL 16: give 16 or 16.<minor>."
  }
}

variable "database_admin_user" {
  description = "The RDS administrator's user name. The VM uses it to create Foxtrail's database and roles."
  type        = string
  default     = "foxtrail_admin"
}

variable "database_backup_retention_days" {
  description = "Days of RDS automated backups (point-in-time restore)."
  type        = number
  default     = 7

  validation {
    condition     = var.database_backup_retention_days >= 1 && var.database_backup_retention_days <= 35
    error_message = "RDS keeps 1 to 35 days of automated backups."
  }
}

variable "database_apply_immediately" {
  description = "Apply RDS changes (such as a new instance class) now instead of in the next maintenance window."
  type        = bool
  default     = false
}

# The machine. Every value below defaults to the size's.

variable "instance_type" {
  description = "EC2 instance type, amd64 with NVMe disks (Nitro). Default from size: small m7i.xlarge (4 vCPU, 16 GiB), medium m7i.2xlarge (8 vCPU, 32 GiB)."
  type        = string
  default     = null
}

variable "data_volume_gb" {
  description = "The data disk mounted at /var/lib/docker (every Docker volume, the local database included). Default from size: small 150, medium 350."
  type        = number
  default     = null
}

variable "root_volume_gb" {
  description = "The system disk."
  type        = number
  default     = 30
}

variable "snapshot_time" {
  description = "When the daily snapshot of the data disk starts, hh:mm in UTC. Default after the local database's 03:30 dump."
  type        = string
  default     = "04:30"

  validation {
    condition     = can(regex("^([01][0-9]|2[0-3]):[0-5][0-9]$", var.snapshot_time))
    error_message = "snapshot_time is hh:mm in UTC, such as 04:30."
  }
}

variable "snapshot_retention" {
  description = "How many daily snapshots of the data disk to keep."
  type        = number
  default     = 7
}

variable "deletion_protection" {
  description = "Protects the VM (termination protection) and the RDS database from deletion. Set false and apply before terraform destroy."
  type        = bool
  default     = true
}

# Network

variable "allowed_cidrs" {
  description = "Address ranges allowed to reach Foxtrail on 80 and 443. With tls = acme, keep 0.0.0.0/0 so Let's Encrypt can reach the VM."
  type        = list(string)
  default     = ["0.0.0.0/0"]
}

variable "create_network" {
  description = "true: make a small VPC (one public subnet for the VM, and two private ones for RDS with database = managed; no NAT gateway). false: give vpc_id, subnet_id and, for RDS, database_subnet_ids."
  type        = bool
  default     = true

  validation {
    condition     = var.create_network || (var.vpc_id != null && var.subnet_id != null)
    error_message = "With create_network = false, give vpc_id and subnet_id (and database_subnet_ids for database = managed)."
  }
}

variable "vpc_cidr" {
  description = "The new VPC's address range (create_network = true)."
  type        = string
  default     = "10.42.0.0/16"
}

variable "vpc_id" {
  description = "An existing VPC (create_network = false)."
  type        = string
  default     = null
}

variable "subnet_id" {
  description = "An existing public subnet for the VM, with a route to an internet gateway (create_network = false)."
  type        = string
  default     = null
}

variable "database_subnet_ids" {
  description = "Existing private subnets for RDS in at least two Availability Zones (create_network = false, database = managed)."
  type        = list(string)
  default     = null
}
