# Foxtrail on Azure Container Apps. Two apps in one environment on a
# Dedicated workload profile: Foxtrail with its zoekt search sidecar sharing
# /data on an NFS Azure Files share, and DevLake with internal ingress only.
# PostgreSQL 16 is private in the same VNet; secrets come from Key Vault
# through a user-assigned identity.

locals {
  sizes = {
    small = {
      workload_profile_type      = "D4"
      foxtrail_cpu               = 1.5
      foxtrail_memory            = "6Gi"
      zoekt_cpu                  = 0.5
      zoekt_memory               = "2Gi"
      devlake_cpu                = 0.5
      devlake_memory             = "2Gi"
      data_share_gib             = 128
      database_sku_name          = "B_Standard_B2ms"
      database_storage_mb        = 65536
      database_high_availability = false
    }
    medium = {
      workload_profile_type      = "D8"
      foxtrail_cpu               = 3
      foxtrail_memory            = "12Gi"
      zoekt_cpu                  = 1
      zoekt_memory               = "4Gi"
      devlake_cpu                = 1
      devlake_memory             = "4Gi"
      data_share_gib             = 256
      database_sku_name          = "GP_Standard_D2ds_v5"
      database_storage_mb        = 131072
      database_high_availability = true
    }
    large = {
      workload_profile_type      = "D16"
      foxtrail_cpu               = 6
      foxtrail_memory            = "24Gi"
      zoekt_cpu                  = 2
      zoekt_memory               = "8Gi"
      devlake_cpu                = 2
      devlake_memory             = "8Gi"
      data_share_gib             = 512
      database_sku_name          = "GP_Standard_D4ds_v5"
      database_storage_mb        = 262144
      database_high_availability = true
    }
  }
  s = local.sizes[var.size]

  workload_profile_type      = coalesce(var.workload_profile_type, local.s.workload_profile_type)
  foxtrail_cpu               = coalesce(var.foxtrail_cpu, local.s.foxtrail_cpu)
  foxtrail_memory            = coalesce(var.foxtrail_memory, local.s.foxtrail_memory)
  zoekt_cpu                  = coalesce(var.zoekt_cpu, local.s.zoekt_cpu)
  zoekt_memory               = coalesce(var.zoekt_memory, local.s.zoekt_memory)
  devlake_cpu                = coalesce(var.devlake_cpu, local.s.devlake_cpu)
  devlake_memory             = coalesce(var.devlake_memory, local.s.devlake_memory)
  data_share_gib             = coalesce(var.data_share_gib, local.s.data_share_gib)
  database_sku_name          = coalesce(var.database_sku_name, local.s.database_sku_name)
  database_storage_mb        = coalesce(var.database_storage_mb, local.s.database_storage_mb)
  database_high_availability = var.database_high_availability != null ? var.database_high_availability : local.s.database_high_availability

  resource_group_name = coalesce(var.resource_group_name, "${var.name}-rg")
  resource_group      = var.create_resource_group ? azurerm_resource_group.this[0].name : local.resource_group_name

  public_url  = trimsuffix(var.public_url, "/")
  public_host = regex("^https://([^/]+)", var.public_url)[0]

  suffix = random_string.suffix.result
}

data "azurerm_client_config" "current" {}

resource "random_string" "suffix" {
  length  = 6
  upper   = false
  special = false
}

resource "azurerm_resource_group" "this" {
  count    = var.create_resource_group ? 1 : 0
  name     = local.resource_group_name
  location = var.location
  tags     = var.tags
}
