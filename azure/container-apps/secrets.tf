# The Key Vault and every secret Foxtrail and DevLake read. Terraform
# generates and stores all of them except two: the license key and the
# GitHub App private key, which you put yourself (the put_secrets output) and
# Terraform never sees. Key Vault has no empty secrets, so the apps that read
# them are created only with secrets_ready = true.

resource "random_password" "foxtrail_db" {
  length  = 48
  special = false
}

resource "random_password" "devlake_db" {
  length  = 48
  special = false
}

resource "random_password" "session" {
  length  = 64
  special = false
}

# DevLake wants 128 upper-case letters.
resource "random_password" "devlake_encryption" {
  length  = 128
  special = false
  lower   = false
  numeric = false
  upper   = true
}

resource "random_password" "initial_admin" {
  length  = 24
  special = false
}

locals {
  database_host = module.database.fqdn

  # The secrets Terraform writes, by Key Vault name.
  generated_secret_names = [
    "foxtrail-database-url",
    "foxtrail-session-secret",
    "foxtrail-initial-admin-password",
    "devlake-database-url",
    "devlake-encryption-secret",
    "database-admin-url",
    "foxtrail-db-password",
    "devlake-db-password",
  ]
  generated_secrets = {
    "foxtrail-database-url"           = "postgresql://foxtrail:${random_password.foxtrail_db.result}@${local.database_host}:5432/foxtrail?sslmode=require"
    "foxtrail-session-secret"         = random_password.session.result
    "foxtrail-initial-admin-password" = random_password.initial_admin.result
    "devlake-database-url"            = "postgres://foxtrail_devlake:${random_password.devlake_db.result}@${local.database_host}:5432/foxtrail?sslmode=require&search_path=devlake"
    "devlake-encryption-secret"       = random_password.devlake_encryption.result
    "database-admin-url"              = "postgresql://${module.database.administrator_login}:${module.database.administrator_password}@${local.database_host}:5432/postgres?sslmode=require"
    "foxtrail-db-password"            = random_password.foxtrail_db.result
    "devlake-db-password"             = random_password.devlake_db.result
  }

  # The two you put. Terraform only names them.
  customer_secret_names = ["foxtrail-license-key", "foxtrail-github-app-private-key"]
}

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

# You (whoever runs Terraform) write the generated secrets and put the two
# of yours.
resource "azurerm_role_assignment" "caller" {
  scope                = azurerm_key_vault.this.id
  role_definition_name = "Key Vault Secrets Officer"
  principal_id         = data.azurerm_client_config.current.object_id
}

# A new role assignment takes a minute or two to reach Key Vault. If the
# first apply stops with 403 ForbiddenByRbac here, run apply again.
resource "azurerm_key_vault_secret" "generated" {
  for_each     = toset(local.generated_secret_names)
  name         = each.key
  value        = local.generated_secrets[each.key]
  key_vault_id = azurerm_key_vault.this.id
  tags         = var.tags

  depends_on = [azurerm_role_assignment.caller]
}

# The apps read every secret with this identity.
resource "azurerm_user_assigned_identity" "apps" {
  name                = "${var.name}-apps"
  resource_group_name = local.resource_group
  location            = var.location
  tags                = var.tags
}

resource "azurerm_role_assignment" "apps" {
  scope                = azurerm_key_vault.this.id
  role_definition_name = "Key Vault Secrets User"
  principal_id         = azurerm_user_assigned_identity.apps.principal_id
}

# With secrets_ready, checks that your two secrets are there before the apps
# are created. Lists names only: the values never reach Terraform.
data "azurerm_key_vault_secrets" "present" {
  count        = var.secrets_ready ? 1 : 0
  key_vault_id = azurerm_key_vault.this.id

  depends_on = [azurerm_role_assignment.caller]
}
