# A VNet with two subnets: one delegated to the Container Apps environment
# (workload profiles need /27 or larger; NFS mounts need a custom VNet), one
# delegated to the database. Or your own, with create_network = false.

resource "azurerm_virtual_network" "this" {
  count               = var.create_network ? 1 : 0
  name                = "${var.name}-vnet"
  resource_group_name = local.resource_group
  location            = var.location
  address_space       = [var.vnet_address_space]
  tags                = var.tags
}

resource "azurerm_subnet" "apps" {
  count                = var.create_network ? 1 : 0
  name                 = "${var.name}-apps"
  resource_group_name  = local.resource_group
  virtual_network_name = azurerm_virtual_network.this[0].name
  address_prefixes     = [cidrsubnet(var.vnet_address_space, 23 - tonumber(split("/", var.vnet_address_space)[1]), 0)]

  # The storage account admits this subnet for the NFS share.
  service_endpoint {
    service = "Microsoft.Storage"
  }

  delegation {
    name = "containerapps"
    service_delegation {
      name    = "Microsoft.App/environments"
      actions = ["Microsoft.Network/virtualNetworks/subnets/join/action"]
    }
  }
}

resource "azurerm_subnet" "database" {
  count                = var.create_network ? 1 : 0
  name                 = "${var.name}-postgres"
  resource_group_name  = local.resource_group
  virtual_network_name = azurerm_virtual_network.this[0].name
  address_prefixes     = [cidrsubnet(var.vnet_address_space, 24 - tonumber(split("/", var.vnet_address_space)[1]), 2)]

  delegation {
    name = "postgres"
    service_delegation {
      name    = "Microsoft.DBforPostgreSQL/flexibleServers"
      actions = ["Microsoft.Network/virtualNetworks/subnets/join/action"]
    }
  }
}

locals {
  vnet_id            = var.create_network ? azurerm_virtual_network.this[0].id : var.vnet_id
  apps_subnet_id     = var.create_network ? azurerm_subnet.apps[0].id : var.apps_subnet_id
  database_subnet_id = var.create_network ? azurerm_subnet.database[0].id : var.database_subnet_id
}

module "database" {
  source = "../../modules/azure-postgres"

  name                = "${var.name}-pg-${local.suffix}"
  resource_group_name = local.resource_group
  location            = var.location
  delegated_subnet_id = local.database_subnet_id
  virtual_network_id  = local.vnet_id
  sku_name            = local.database_sku_name
  storage_mb          = local.database_storage_mb
  high_availability   = local.database_high_availability
  zone                = var.database_zone
  deletion_protection = var.deletion_protection
  tags                = var.tags
}
