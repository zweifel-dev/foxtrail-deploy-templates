# Azure Database for PostgreSQL Flexible Server 16 with private access only:
# it lives in a delegated subnet and resolves through a private DNS zone
# linked to Foxtrail's VNet. TLS is required (require_secure_transport is on
# by default).

resource "random_password" "admin" {
  length      = 32
  special     = false
  min_upper   = 1
  min_lower   = 1
  min_numeric = 1
}

resource "azurerm_private_dns_zone" "this" {
  # Must end in .postgres.database.azure.com.
  name                = "${var.name}.private.postgres.database.azure.com"
  resource_group_name = var.resource_group_name
  tags                = var.tags
}

resource "azurerm_private_dns_zone_virtual_network_link" "this" {
  name                = "${var.name}-link"
  private_dns_zone_id = azurerm_private_dns_zone.this.id
  virtual_network_id  = var.virtual_network_id
  tags                = var.tags
}

resource "azurerm_postgresql_flexible_server" "this" {
  name                          = var.name
  resource_group_name           = var.resource_group_name
  location                      = var.location
  version                       = "16"
  sku_name                      = var.sku_name
  storage_mb                    = var.storage_mb
  delegated_subnet_id           = var.delegated_subnet_id
  private_dns_zone_id           = azurerm_private_dns_zone.this.id
  public_network_access_enabled = false
  administrator_login           = var.administrator_login
  administrator_password        = random_password.admin.result
  backup_retention_days         = var.backup_retention_days
  zone                          = var.zone

  dynamic "high_availability" {
    for_each = var.high_availability ? [1] : []
    content {
      mode                      = "ZoneRedundant"
      standby_availability_zone = var.standby_zone
    }
  }

  tags = var.tags

  lifecycle {
    # After a failover the primary and standby swap zones; don't fail back.
    ignore_changes = [zone, high_availability[0].standby_availability_zone]

    precondition {
      condition     = !var.high_availability || !startswith(var.sku_name, "B_")
      error_message = "Burstable (B_) servers have no high availability. Use a General Purpose SKU or set high availability off."
    }
  }

  depends_on = [azurerm_private_dns_zone_virtual_network_link.this]
}

# Deleting the server deletes its backups too. Remove the lock (set
# deletion_protection = false and apply) before terraform destroy.
resource "azurerm_management_lock" "this" {
  count      = var.deletion_protection ? 1 : 0
  name       = "${var.name}-no-delete"
  scope      = azurerm_postgresql_flexible_server.this.id
  lock_level = "CanNotDelete"
  notes      = "Foxtrail's database. Set deletion_protection = false and apply before deleting."
}
