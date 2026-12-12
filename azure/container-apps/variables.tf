# Inputs of the Azure Container Apps template. terraform.tfvars.example has
# the ones you fill in; everything else has a working default.

variable "size" {
  description = "small (5 to 50 seats), medium (50 to 250) or large (250 to 1,000). See SIZES.md."
  type        = string
  default     = "small"

  validation {
    condition     = contains(["small", "medium", "large"], var.size)
    error_message = "size is small, medium or large."
  }
}

variable "secrets_ready" {
  description = "false on the first apply: everything but the two container apps. Set true once the license key and GitHub App key are in the Key Vault (the put_secrets output), and apply again."
  type        = bool
  default     = false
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
  description = "FOXTRAIL_PUBLIC_URL: the https:// address people and MCP clients use."
  type        = string

  validation {
    condition     = can(regex("^https://[^/]+/?$", var.public_url))
    error_message = "public_url must be an https:// address with no path, such as https://foxtrail.acme.example.com."
  }
}

variable "github_app_id" {
  description = "FOXTRAIL_GITHUB_APP_ID: your GitHub App's id."
  type        = string

  validation {
    condition     = can(regex("^[0-9]+$", var.github_app_id))
    error_message = "github_app_id is the GitHub App's numeric id."
  }
}

variable "initial_admin_email" {
  description = "FOXTRAIL_INITIAL_ADMIN_EMAIL: the first administrator."
  type        = string
}

variable "image_tag" {
  description = "Foxtrail image tag (ghcr.io/zweifel-dev/foxtrail)."
  type        = string
  default     = "0.2.0"

  validation {
    condition     = var.image_tag != "" && var.image_tag != "latest"
    error_message = "Pin image_tag to a release; latest is not allowed."
  }
}

variable "environment" {
  description = "Any other FOXTRAIL_* settings, as plain values."
  type        = map(string)
  default     = {}
}

variable "allowed_cidrs" {
  description = "Address ranges allowed to reach Foxtrail. The default lets everyone in, which the managed certificate (DigiCert's validation) and GitHub webhooks need."
  type        = list(string)
  default     = ["0.0.0.0/0"]
}

# Network

variable "create_network" {
  description = "true: create a VNet with a subnet for the Container Apps environment and one for the database. false: give vnet_id, apps_subnet_id and database_subnet_id."
  type        = bool
  default     = true
}

variable "vnet_address_space" {
  description = "The new VNet's range, with create_network. The first /23 holds the environment, the next /24 the database."
  type        = string
  default     = "10.40.0.0/16"

  validation {
    condition     = can(cidrhost(var.vnet_address_space, 0)) && tonumber(split("/", var.vnet_address_space)[1]) <= 22
    error_message = "vnet_address_space is a CIDR range of /22 or larger."
  }
}

variable "vnet_id" {
  description = "An existing VNet, without create_network."
  type        = string
  default     = null
}

variable "apps_subnet_id" {
  description = "Without create_network: an empty subnet of /27 or larger, delegated to Microsoft.App/environments, with the Microsoft.Storage service endpoint."
  type        = string
  default     = null
}

variable "database_subnet_id" {
  description = "Without create_network: an empty subnet delegated to Microsoft.DBforPostgreSQL/flexibleServers."
  type        = string
  default     = null

  validation {
    condition     = var.create_network || (var.vnet_id != null && var.apps_subnet_id != null && var.database_subnet_id != null)
    error_message = "With create_network = false, give vnet_id, apps_subnet_id and database_subnet_id."
  }
}

# Sizing. Null: from size.

variable "workload_profile_type" {
  description = "The Dedicated workload profile both apps run on: D4, D8, D16 or D32. Null: from size."
  type        = string
  default     = null

  validation {
    condition     = var.workload_profile_type == null || contains(["D4", "D8", "D16", "D32", "E4", "E8", "E16", "E32"], coalesce(var.workload_profile_type, "D4"))
    error_message = "workload_profile_type is D4, D8, D16, D32, E4, E8, E16 or E32."
  }
}

variable "foxtrail_cpu" {
  description = "Foxtrail's vCPU. Null: from size."
  type        = number
  default     = null
}

variable "foxtrail_memory" {
  description = "Foxtrail's memory, such as 6Gi. Null: from size."
  type        = string
  default     = null
}

variable "zoekt_cpu" {
  description = "The search sidecar's vCPU. Null: from size."
  type        = number
  default     = null
}

variable "zoekt_memory" {
  description = "The search sidecar's memory, such as 2Gi. Null: from size."
  type        = string
  default     = null
}

variable "devlake_cpu" {
  description = "DevLake's vCPU. Null: from size."
  type        = number
  default     = null
}

variable "devlake_memory" {
  description = "DevLake's memory, such as 2Gi. Null: from size."
  type        = string
  default     = null
}

variable "data_share_gib" {
  description = "Size of the /data share (Premium Azure Files, NFS), in GiB, more than 100. Null: from size."
  type        = number
  default     = null

  validation {
    condition     = var.data_share_gib == null || coalesce(var.data_share_gib, 128) > 100
    error_message = "A premium file share is larger than 100 GiB."
  }
}

# The database. Null: from size.

variable "database_sku_name" {
  description = "Flexible Server compute, such as GP_Standard_D4ds_v5. Null: from size."
  type        = string
  default     = null
}

variable "database_storage_mb" {
  description = "Storage in MiB (32768, 65536, 131072, 262144, 524288, ...). Null: from size. Can only grow."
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
  description = "Availability zone of the database. Null in a region without zones (then turn high availability off)."
  type        = string
  default     = "1"
}

variable "deletion_protection" {
  description = "A CanNotDelete lock on the database server. Set false and apply before terraform destroy."
  type        = bool
  default     = true
}
