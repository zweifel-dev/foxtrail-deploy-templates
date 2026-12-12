# The Container Apps environment in the VNet, with one Dedicated workload
# profile both apps run on, and the NFS share registered for mounting.

resource "azurerm_log_analytics_workspace" "this" {
  name                = "${var.name}-logs"
  resource_group_name = local.resource_group
  location            = var.location
  sku                 = "PerGB2018"
  retention_in_days   = 30
  tags                = var.tags
}

resource "azurerm_container_app_environment" "this" {
  name                       = "${var.name}-env"
  resource_group_name        = local.resource_group
  location                   = var.location
  infrastructure_subnet_id   = local.apps_subnet_id
  logs_destination           = "log-analytics"
  log_analytics_workspace_id = azurerm_log_analytics_workspace.this.id
  tags                       = var.tags

  # Azure adds the Consumption profile to every workload profile
  # environment; declaring it keeps plans clean. Nothing runs on it.
  workload_profile {
    name                  = "Consumption"
    workload_profile_type = "Consumption"
  }

  workload_profile {
    name                  = "foxtrail"
    workload_profile_type = local.workload_profile_type
    minimum_count         = 1
    maximum_count         = 1
  }
}

resource "azurerm_container_app_environment_storage" "data" {
  name                         = "data"
  container_app_environment_id = azurerm_container_app_environment.this.id
  nfs_server_url               = "${azurerm_storage_account.data.name}.file.core.windows.net"
  share_name                   = "/${azurerm_storage_account.data.name}/${azurerm_storage_share.data.name}"
  access_mode                  = "ReadWrite"
}
