# Inputs of the single-VM template. terraform.tfvars.example has the ones you
# fill in; everything else has a working default.

variable "size" {
  description = "small (5 to 50 seats) or medium (50 to 250). See SIZES.md. large is not offered on one VM."
  type        = string
  default     = "small"

  validation {
    condition     = contains(["small", "medium"], var.size)
    error_message = "One VM fits small or medium. For large (250 to 1,000 seats) use azure/container-apps or azure/aks."
  }
}

variable "name" {
  description = "Name prefix for every resource: lower-case letters, digits and hyphens, at most 12 characters."
  type        = string
  default     = "foxtrail"

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{1,11}$", var.name))
    error_message = "name is 2 to 12 lower-case letters, digits or hyphens, starting with a letter."
  }
}

variable "location" {
  description = "Azure region."
  type        = string
  default     = "eastus"
}

variable "resource_group_name" {
  description = "Resource group for everything. Null: <name>-rg."
  type        = string
  default     = null
}

variable "create_resource_group" {
  description = "true: create resource_group_name. false: it exists."
  type        = bool
  default     = true
}

variable "tags" {
  description = "Tags on every resource."
  type        = map(string)
  default     = {}
}

# Foxtrail

variable "public_url" {
  description = "The https:// address people use. Its host name needs a DNS record at the VM's public IP (the public_ip output)."
  type        = string

  validation {
    condition     = can(regex("^https://[^/]+/?$", var.public_url))
    error_message = "public_url must be an https:// address with no path, such as https://foxtrail.acme.example.com."
  }
}

variable "github_app_id" {
  description = "Your GitHub App's id."
  type        = string

  validation {
    condition     = can(regex("^[0-9]+$", var.github_app_id))
    error_message = "github_app_id is the GitHub App's numeric id."
  }
}

variable "initial_admin_email" {
  description = "The first administrator."
  type        = string
}

variable "templates_ref" {
  description = "The tag of this repository the VM checks out and installs from."
  type        = string
  default     = "v0.2.0"
}

variable "allowed_cidrs" {
  description = "Address ranges allowed on ports 80 and 443. The default lets everyone in, which Let's Encrypt and GitHub webhooks need."
  type        = list(string)
  default     = ["0.0.0.0/0"]
}

# The database

variable "database" {
  description = "on_vm: PostgreSQL in Docker on the VM, dumped nightly. managed: Azure Database for PostgreSQL Flexible Server. Null: on_vm for small, managed for medium."
  type        = string
  default     = null

  validation {
    condition     = var.database == null || contains(["on_vm", "managed"], coalesce(var.database, "on_vm"))
    error_message = "database is on_vm or managed."
  }
}

variable "database_sku_name" {
  description = "Flexible Server compute, with database = managed. Null: from size."
  type        = string
  default     = null
}

variable "database_storage_mb" {
  description = "Flexible Server storage in MiB (32768, 65536, 131072, 262144, ...). Null: from size. Can only grow."
  type        = number
  default     = null
}

variable "database_high_availability" {
  description = "A standby in a second availability zone. Null: from size."
  type        = bool
  default     = null

  validation {
    # small's default SKU is Burstable, which has no standby.
    condition     = var.database_high_availability != true || !startswith(coalesce(var.database_sku_name, var.size == "small" ? "B_" : "GP_"), "B_")
    error_message = "Burstable (B_) servers have no high availability. Set database_sku_name to a General Purpose SKU, such as GP_Standard_D2ds_v5."
  }
}

variable "database_zone" {
  description = "Availability zone of the managed database. Null in a region without zones (then turn high availability off)."
  type        = string
  default     = "1"
}

variable "deletion_protection" {
  description = "A CanNotDelete lock on the managed database server. Set false and apply before terraform destroy."
  type        = bool
  default     = true
}

# The machine. Null: from size.

variable "vm_size" {
  description = "VM size, such as Standard_D4s_v5. Null: from size."
  type        = string
  default     = null
}

variable "data_disk_gib" {
  description = "Premium SSD at /var/lib/docker, in GiB. Null: from size. Can only grow."
  type        = number
  default     = null
}

variable "zone" {
  description = "Availability zone of the VM, its disk and IP. Null: none."
  type        = string
  default     = null
}

variable "admin_ssh_public_key" {
  description = "An SSH public key for the admin user foxtrail. Null: a generated password, kept in Terraform state. Port 22 is closed to the internet either way."
  type        = string
  default     = null
}

variable "backup_time" {
  description = "When the daily backup of the VM runs (UTC, HH:MM)."
  type        = string
  default     = "02:00"
}

# Network

variable "create_network" {
  description = "true: create a VNet with a subnet for the VM and, with database = managed, one for the database. false: give vm_subnet_id (and vnet_id and database_subnet_id for a managed database)."
  type        = bool
  default     = true
}

variable "vnet_address_space" {
  description = "The new VNet's range, with create_network."
  type        = string
  default     = "10.41.0.0/16"

  validation {
    condition     = can(cidrhost(var.vnet_address_space, 0)) && tonumber(split("/", var.vnet_address_space)[1]) <= 23
    error_message = "vnet_address_space is a CIDR range of /23 or larger."
  }
}

variable "vnet_id" {
  description = "An existing VNet, without create_network and with database = managed (its private DNS zone is linked there)."
  type        = string
  default     = null
}

variable "vm_subnet_id" {
  description = "An existing subnet for the VM, without create_network."
  type        = string
  default     = null

  validation {
    condition     = var.create_network || var.vm_subnet_id != null
    error_message = "With create_network = false, give vm_subnet_id."
  }
}

variable "database_subnet_id" {
  description = "An empty subnet delegated to Microsoft.DBforPostgreSQL/flexibleServers, without create_network and with database = managed."
  type        = string
  default     = null

  validation {
    condition     = var.create_network || coalesce(var.database, var.size == "small" ? "on_vm" : "managed") == "on_vm" || (var.vnet_id != null && var.database_subnet_id != null)
    error_message = "With create_network = false and a managed database, give vnet_id and database_subnet_id."
  }
}
