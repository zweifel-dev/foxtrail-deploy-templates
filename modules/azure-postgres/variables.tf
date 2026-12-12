# Inputs of the shared PostgreSQL module. The Azure templates call it; you
# don't use it on its own.

variable "name" {
  description = "The server's name. Unique across Azure."
  type        = string
}

variable "resource_group_name" {
  description = "Resource group for the server and its private DNS zone."
  type        = string
}

variable "location" {
  description = "Azure region."
  type        = string
}

variable "delegated_subnet_id" {
  description = "An empty subnet delegated to Microsoft.DBforPostgreSQL/flexibleServers."
  type        = string
}

variable "virtual_network_id" {
  description = "The VNet the private DNS zone is linked to: the one Foxtrail runs in."
  type        = string
}

variable "sku_name" {
  description = "Compute tier and size, such as GP_Standard_D2ds_v5."
  type        = string
}

variable "storage_mb" {
  description = "Storage in MiB: one of the Premium SSD sizes (32768, 65536, 131072, 262144, ...)."
  type        = number

  validation {
    condition     = contains([32768, 65536, 131072, 262144, 524288, 1048576, 2097152, 4193280, 4194304, 8388608, 16777216, 33553408], var.storage_mb)
    error_message = "storage_mb must be a Premium SSD size: 32768, 65536, 131072, 262144, 524288, 1048576 or larger."
  }
}

variable "high_availability" {
  description = "A standby in a second availability zone."
  type        = bool
}

variable "zone" {
  description = "Availability zone of the primary. Null where the region has none (then high_availability must be false)."
  type        = string
  default     = "1"
}

variable "standby_zone" {
  description = "Availability zone of the standby."
  type        = string
  default     = "2"
}

variable "administrator_login" {
  description = "The administrator's user name."
  type        = string
  default     = "foxtrailadmin"
}

variable "backup_retention_days" {
  description = "Days of automated backups (point-in-time restore)."
  type        = number
  default     = 7
}

variable "deletion_protection" {
  description = "A CanNotDelete lock on the server."
  type        = bool
  default     = true
}

variable "tags" {
  description = "Tags on every resource."
  type        = map(string)
  default     = {}
}
