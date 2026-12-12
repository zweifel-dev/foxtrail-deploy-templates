# Plan-only tests with a mocked Azure provider: no Azure account needed.
# Run from azure/vm:  terraform init -backend=false && terraform test

mock_provider "azurerm" {
  mock_data "azurerm_client_config" {
    defaults = {
      tenant_id       = "11111111-2222-3333-4444-bbbbbbbbbbbb"
      object_id       = "11111111-2222-3333-4444-cccccccccccc"
      subscription_id = "11111111-2222-3333-4444-aaaaaaaaaaaa"
    }
  }
}

mock_provider "random" {}

# Known at plan time, so the cloud-init text can be checked.
override_resource {
  target          = azurerm_key_vault.this
  override_during = plan
  values = {
    id        = "/subscriptions/11111111-2222-3333-4444-aaaaaaaaaaaa/resourceGroups/foxtrail-rg/providers/Microsoft.KeyVault/vaults/foxtrail-kv-a1b2c3"
    vault_uri = "https://foxtrail-kv-a1b2c3.vault.azure.net/"
  }
}

variables {
  public_url          = "https://foxtrail.acme.example.com"
  github_app_id       = "123456"
  initial_admin_email = "platform-admin@acme.example.com"
}

run "small" {
  command = plan

  variables {
    size = "small"
  }

  assert {
    condition     = azurerm_linux_virtual_machine.this.size == "Standard_D4s_v5"
    error_message = "small: Standard_D4s_v5 (4 vCPU, 16 GiB)."
  }

  assert {
    condition     = azurerm_managed_disk.data.disk_size_gb == 256 && azurerm_managed_disk.data.storage_account_type == "Premium_LRS"
    error_message = "small: a 256 GiB Premium SSD data disk."
  }

  assert {
    condition     = length(module.database) == 0 && length(azurerm_key_vault_secret.database_admin_password) == 0
    error_message = "small: PostgreSQL on the VM by default, no managed database."
  }

  assert {
    condition = (
      azurerm_linux_virtual_machine.this.source_image_reference[0].publisher == "Canonical" &&
      azurerm_linux_virtual_machine.this.source_image_reference[0].offer == "ubuntu-24_04-lts" &&
      azurerm_linux_virtual_machine.this.source_image_reference[0].sku == "server"
    )
    error_message = "Ubuntu 24.04 LTS on amd64."
  }

  assert {
    condition     = azurerm_virtual_machine_data_disk_attachment.data.lun == 0
    error_message = "The data disk is LUN 0, where bootstrap.sh looks for it."
  }

  assert {
    condition = alltrue([
      for r in azurerm_network_security_group.this.security_rule :
      !contains(r.destination_port_ranges, "22") && r.destination_port_range != "22"
    ]) && toset(one(azurerm_network_security_group.this.security_rule).destination_port_ranges) == toset(["80", "443"])
    error_message = "Only 80 and 443 are open; no SSH from the internet."
  }

  assert {
    condition     = azurerm_public_ip.this.allocation_method == "Static"
    error_message = "The public IP is static."
  }

  assert {
    condition     = azurerm_backup_policy_vm.daily.backup[0].frequency == "Daily" && azurerm_backup_policy_vm.daily.retention_daily[0].count == 7
    error_message = "A daily backup, seven kept."
  }

  assert {
    condition     = strcontains(local.custom_data, "FOXTRAIL_VAULT_URI=https://foxtrail-kv-a1b2c3.vault.azure.net/") && strcontains(local.custom_data, "FOXTRAIL_TEMPLATES_REF=v0.2.0") && strcontains(local.custom_data, "FOXTRAIL_HOST=foxtrail.acme.example.com") && strcontains(local.custom_data, "FOXTRAIL_DATABASE_HOST=\n")
    error_message = "cloud-init passes the templates tag and host, and no database host for on_vm."
  }

  assert {
    condition     = strcontains(local.custom_data, "generic/docker-vm/install.sh") && strcontains(local.custom_data, "foxtrail-bootstrap.service")
    error_message = "cloud-init installs the bootstrap service that runs install.sh."
  }
}

run "medium" {
  command = plan

  variables {
    size = "medium"
  }

  assert {
    condition     = azurerm_linux_virtual_machine.this.size == "Standard_D8s_v5" && azurerm_managed_disk.data.disk_size_gb == 512
    error_message = "medium: Standard_D8s_v5 (8 vCPU, 32 GiB) and a 512 GiB data disk."
  }

  assert {
    condition     = length(module.database) == 1 && module.database[0].sku_name == "GP_Standard_D2ds_v5" && module.database[0].high_availability
    error_message = "medium: a managed General Purpose D2ds_v5 with a zone-redundant standby by default."
  }

  assert {
    condition     = length(azurerm_key_vault_secret.database_admin_password) == 1
    error_message = "medium: the database administrator's password goes to Key Vault for the VM."
  }
}

run "small_managed" {
  command = plan

  variables {
    size     = "small"
    database = "managed"
  }

  assert {
    condition     = module.database[0].sku_name == "B_Standard_B2ms" && !module.database[0].high_availability
    error_message = "small with database = managed: Burstable B2ms, no standby."
  }
}

run "large_rejected" {
  command = plan

  variables {
    size = "large"
  }

  expect_failures = [var.size]
}
