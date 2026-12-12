# Foxtrail on an existing AKS cluster with the application routing add-on.
# Terraform makes what the cluster doesn't have: PostgreSQL 16 with private
# access in the cluster's VNet, and a Key Vault for the TLS certificate and
# the two secrets you bring. The Helm chart and generic/kubernetes/setup.sh
# do the rest.

locals {
  sizes = {
    small = {
      database_sku_name          = "B_Standard_B2ms"
      database_storage_mb        = 65536
      database_high_availability = false
    }
    medium = {
      database_sku_name          = "GP_Standard_D2ds_v5"
      database_storage_mb        = 131072
      database_high_availability = true
    }
    large = {
      database_sku_name          = "GP_Standard_D4ds_v5"
      database_storage_mb        = 262144
      database_high_availability = true
    }
  }

  database_sku_name          = coalesce(var.database_sku_name, local.sizes[var.size].database_sku_name)
  database_storage_mb        = coalesce(var.database_storage_mb, local.sizes[var.size].database_storage_mb)
  database_high_availability = var.database_high_availability != null ? var.database_high_availability : local.sizes[var.size].database_high_availability

  resource_group_name = coalesce(var.resource_group_name, "${var.name}-rg")
  resource_group      = var.create_resource_group ? azurerm_resource_group.this[0].name : local.resource_group_name

  # /subscriptions/<id>/resourceGroups/<group>/providers/Microsoft.Network/virtualNetworks/<name>
  vnet_parts               = split("/", var.vnet_id)
  vnet_resource_group_name = local.vnet_parts[4]
  vnet_name                = local.vnet_parts[8]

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

# The database's subnet, in the cluster's VNet, delegated to Flexible Server.
resource "azurerm_subnet" "database" {
  name                 = "${var.name}-postgres"
  resource_group_name  = local.vnet_resource_group_name
  virtual_network_name = local.vnet_name
  address_prefixes     = [var.database_subnet_cidr]

  delegation {
    name = "postgres"
    service_delegation {
      name    = "Microsoft.DBforPostgreSQL/flexibleServers"
      actions = ["Microsoft.Network/virtualNetworks/subnets/join/action"]
    }
  }
}

module "database" {
  source = "../../modules/azure-postgres"

  name                = "${var.name}-pg-${local.suffix}"
  resource_group_name = local.resource_group
  location            = var.location
  delegated_subnet_id = azurerm_subnet.database.id
  virtual_network_id  = var.vnet_id
  sku_name            = local.database_sku_name
  storage_mb          = local.database_storage_mb
  high_availability   = local.database_high_availability
  zone                = var.database_zone
  deletion_protection = var.deletion_protection
  tags                = var.tags
}

# The Key Vault: the TLS certificate the add-on reads, and the record copy of
# your license key and GitHub App key. Terraform never holds those two: you
# put them with the commands in the put_secrets output.
resource "azurerm_key_vault" "this" {
  name                       = "${var.name}-kv-${local.suffix}"
  resource_group_name        = local.resource_group
  location                   = var.location
  tenant_id                  = data.azurerm_client_config.current.tenant_id
  sku_name                   = "standard"
  rbac_authorization_enabled = true
  purge_protection_enabled   = true
  soft_delete_retention_days = 90
  tags                       = var.tags
}

# You (whoever runs Terraform) may put secrets and import certificates.
resource "azurerm_role_assignment" "caller" {
  for_each             = toset(["Key Vault Secrets Officer", "Key Vault Certificates Officer"])
  scope                = azurerm_key_vault.this.id
  role_definition_name = each.value
  principal_id         = data.azurerm_client_config.current.object_id
}
