# Inputs of the AKS template. terraform.tfvars.example has the ones you fill
# in; everything else has a working default.

variable "size" {
  description = "small (5 to 50 seats), medium (50 to 250) or large (250 to 1,000). See SIZES.md."
  type        = string
  default     = "small"

  validation {
    condition     = contains(["small", "medium", "large"], var.size)
    error_message = "size is small, medium or large."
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
  description = "Azure region. Use the cluster's region."
  type        = string
  default     = "eastus"
}

variable "resource_group_name" {
  description = "Resource group for the database and the Key Vault. Null: <name>-rg."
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

# The cluster

variable "aks_cluster_name" {
  description = "Your AKS cluster. Used only in the commands the outputs print."
  type        = string
}

variable "aks_resource_group_name" {
  description = "The cluster's resource group. Used only in the commands the outputs print."
  type        = string
}

variable "vnet_id" {
  description = "Resource id of the cluster's VNet. Terraform adds the database's subnet to it and links the database's private DNS zone to it."
  type        = string

  validation {
    condition     = can(regex("^/subscriptions/[^/]+/resourceGroups/[^/]+/providers/Microsoft.Network/virtualNetworks/[^/]+$", var.vnet_id))
    error_message = "vnet_id is a VNet's resource id: /subscriptions/<id>/resourceGroups/<group>/providers/Microsoft.Network/virtualNetworks/<name>."
  }
}

variable "database_subnet_cidr" {
  description = "A free range in the VNet for the database's delegated subnet, /28 or larger, such as 10.224.8.0/28."
  type        = string

  validation {
    condition     = can(cidrhost(var.database_subnet_cidr, 0)) && tonumber(split("/", var.database_subnet_cidr)[1]) <= 28
    error_message = "database_subnet_cidr is a CIDR range of /28 or larger."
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
