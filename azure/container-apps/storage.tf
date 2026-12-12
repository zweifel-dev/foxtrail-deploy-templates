# /data: a Premium Azure Files share over NFS 4.1, shared by Foxtrail and
# zoekt. Container Apps can't encrypt NFS traffic, so secure transfer is off
# on this account; only the environment's subnet may reach it (a service
# endpoint), and nothing on it is secret (git mirrors and the search index).

resource "azurerm_storage_account" "data" {
  # 3 to 24 lower-case letters and digits, unique across Azure.
  name                       = substr("${replace(var.name, "-", "")}data${local.suffix}", 0, 24)
  resource_group_name        = local.resource_group
  location                   = var.location
  account_kind               = "FileStorage"
  account_tier               = "Premium"
  account_replication_type   = "LRS"
  https_traffic_only_enabled = false
  min_tls_version            = "TLS1_2"
  tags                       = var.tags

  network_rules {
    default_action             = "Deny"
    bypass                     = ["AzureServices"]
    virtual_network_subnet_ids = [local.apps_subnet_id]
  }
}

resource "azurerm_storage_share" "data" {
  name               = "data"
  storage_account_id = azurerm_storage_account.data.id
  enabled_protocol   = "NFS"
  quota              = local.data_share_gib
}
