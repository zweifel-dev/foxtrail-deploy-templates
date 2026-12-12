# Plan-only tests with a mocked Azure provider: no Azure account needed.
# Run from azure/aks:  terraform init -backend=false && terraform test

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

variables {
  aks_cluster_name        = "acme-aks"
  aks_resource_group_name = "acme-aks-rg"
  vnet_id                 = "/subscriptions/11111111-2222-3333-4444-aaaaaaaaaaaa/resourceGroups/acme-network-rg/providers/Microsoft.Network/virtualNetworks/acme-aks-vnet"
  database_subnet_cidr    = "10.224.8.0/28"
}

run "small" {
  command = plan

  variables {
    size = "small"
  }

  assert {
    condition     = module.database.sku_name == "B_Standard_B2ms" && module.database.storage_mb == 65536 && !module.database.high_availability
    error_message = "small: Burstable B2ms, 64 GiB, no standby."
  }

  assert {
    condition     = azurerm_subnet.database.resource_group_name == "acme-network-rg" && azurerm_subnet.database.virtual_network_name == "acme-aks-vnet"
    error_message = "The database subnet goes in the cluster's VNet."
  }

  assert {
    condition     = one(azurerm_subnet.database.delegation[0].service_delegation).name == "Microsoft.DBforPostgreSQL/flexibleServers"
    error_message = "The database subnet must be delegated to Flexible Server."
  }

  assert {
    condition     = azurerm_key_vault.this.rbac_authorization_enabled && azurerm_key_vault.this.purge_protection_enabled
    error_message = "The Key Vault uses RBAC and purge protection."
  }
}

run "medium" {
  command = plan

  variables {
    size = "medium"
  }

  assert {
    condition     = module.database.sku_name == "GP_Standard_D2ds_v5" && module.database.storage_mb == 131072 && module.database.high_availability
    error_message = "medium: General Purpose D2ds_v5, 128 GiB, zone-redundant standby."
  }
}

run "large" {
  command = plan

  variables {
    size = "large"
  }

  assert {
    condition     = module.database.sku_name == "GP_Standard_D4ds_v5" && module.database.storage_mb == 262144 && module.database.high_availability
    error_message = "large: General Purpose D4ds_v5, 256 GiB, zone-redundant standby."
  }
}

run "override_one_number" {
  command = plan

  variables {
    size                = "small"
    database_storage_mb = 131072
  }

  assert {
    condition     = module.database.sku_name == "B_Standard_B2ms" && module.database.storage_mb == 131072
    error_message = "database_storage_mb overrides only the storage."
  }
}

run "burstable_has_no_standby" {
  command = plan

  variables {
    size                       = "small"
    database_high_availability = true
  }

  expect_failures = [var.database_high_availability]
}

run "bad_size" {
  command = plan

  variables {
    size = "huge"
  }

  expect_failures = [var.size]
}
