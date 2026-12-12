# A daily backup of the whole VM (its OS disk with /opt/foxtrail and the data
# disk with every Docker volume), seven kept, in a Recovery Services vault.

resource "azurerm_recovery_services_vault" "this" {
  name                = "${var.name}-backup"
  resource_group_name = local.resource_group
  location            = var.location
  sku                 = "Standard"
  storage_mode_type   = "LocallyRedundant"
  tags                = var.tags
}

resource "azurerm_backup_policy_vm" "daily" {
  name                           = "${var.name}-daily"
  resource_group_name            = local.resource_group
  recovery_vault_name            = azurerm_recovery_services_vault.this.name
  timezone                       = "UTC"
  instant_restore_retention_days = 2

  backup {
    frequency = "Daily"
    time      = var.backup_time
  }

  retention_daily {
    count = 7
  }
}

resource "azurerm_backup_protected_vm" "this" {
  resource_group_name = local.resource_group
  recovery_vault_name = azurerm_recovery_services_vault.this.name
  source_vm_id        = azurerm_linux_virtual_machine.this.id
  backup_policy_id    = azurerm_backup_policy_vm.daily.id

  depends_on = [azurerm_virtual_machine_data_disk_attachment.data]
}
