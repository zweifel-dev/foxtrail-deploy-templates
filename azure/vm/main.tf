# Foxtrail on one Azure VM with Docker (generic/docker-vm/install.sh). The
# VM fetches your license key and GitHub App key from Key Vault with its own
# identity, then installs. Its data disk holds every Docker volume and is
# backed up daily.

locals {
  sizes = {
    small = {
      vm_size                    = "Standard_D4s_v5"
      data_disk_gib              = 256
      database                   = "on_vm"
      database_sku_name          = "B_Standard_B2ms"
      database_storage_mb        = 65536
      database_high_availability = false
    }
    medium = {
      vm_size                    = "Standard_D8s_v5"
      data_disk_gib              = 512
      database                   = "managed"
      database_sku_name          = "GP_Standard_D2ds_v5"
      database_storage_mb        = 131072
      database_high_availability = true
    }
  }
  s = local.sizes[var.size]

  vm_size                    = coalesce(var.vm_size, local.s.vm_size)
  data_disk_gib              = coalesce(var.data_disk_gib, local.s.data_disk_gib)
  database                   = coalesce(var.database, local.s.database)
  managed_database           = local.database == "managed"
  database_sku_name          = coalesce(var.database_sku_name, local.s.database_sku_name)
  database_storage_mb        = coalesce(var.database_storage_mb, local.s.database_storage_mb)
  database_high_availability = var.database_high_availability != null ? var.database_high_availability : local.s.database_high_availability

  resource_group_name = coalesce(var.resource_group_name, "${var.name}-rg")
  resource_group      = var.create_resource_group ? azurerm_resource_group.this[0].name : local.resource_group_name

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

# Network: a VNet with a subnet for the VM and, for a managed database, a
# delegated one for it. Or your own, with create_network = false.

resource "azurerm_virtual_network" "this" {
  count               = var.create_network ? 1 : 0
  name                = "${var.name}-vnet"
  resource_group_name = local.resource_group
  location            = var.location
  address_space       = [var.vnet_address_space]
  tags                = var.tags
}

resource "azurerm_subnet" "vm" {
  count                = var.create_network ? 1 : 0
  name                 = "${var.name}-vm"
  resource_group_name  = local.resource_group
  virtual_network_name = azurerm_virtual_network.this[0].name
  address_prefixes     = [cidrsubnet(var.vnet_address_space, 24 - tonumber(split("/", var.vnet_address_space)[1]), 0)]
}

resource "azurerm_subnet" "database" {
  count                = var.create_network && local.managed_database ? 1 : 0
  name                 = "${var.name}-postgres"
  resource_group_name  = local.resource_group
  virtual_network_name = azurerm_virtual_network.this[0].name
  address_prefixes     = [cidrsubnet(var.vnet_address_space, 24 - tonumber(split("/", var.vnet_address_space)[1]), 1)]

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
  vm_subnet_id       = var.create_network ? azurerm_subnet.vm[0].id : var.vm_subnet_id
  database_subnet_id = var.create_network ? try(azurerm_subnet.database[0].id, null) : var.database_subnet_id
}

module "database" {
  count  = local.managed_database ? 1 : 0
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

# The Key Vault holds only this installation's secrets: your license key and
# GitHub App key (put by you, the put_secrets output) and, for a managed
# database, its administrator's password. So the VM's identity may read the
# whole vault.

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

resource "azurerm_role_assignment" "caller" {
  scope                = azurerm_key_vault.this.id
  role_definition_name = "Key Vault Secrets Officer"
  principal_id         = data.azurerm_client_config.current.object_id
}

resource "azurerm_role_assignment" "vm" {
  scope                = azurerm_key_vault.this.id
  role_definition_name = "Key Vault Secrets User"
  principal_id         = azurerm_linux_virtual_machine.this.identity[0].principal_id
}

# A new role assignment takes a minute or two to reach Key Vault. If the
# first apply stops with 403 ForbiddenByRbac here, run apply again.
resource "azurerm_key_vault_secret" "database_admin_password" {
  count        = local.managed_database ? 1 : 0
  name         = "database-admin-password"
  value        = module.database[0].administrator_password
  key_vault_id = azurerm_key_vault.this.id
  tags         = var.tags

  depends_on = [azurerm_role_assignment.caller]
}
